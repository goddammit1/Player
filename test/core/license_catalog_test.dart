// Тесты сборки каталога лицензий: группы, версии, прямые/транзитивные
// пакеты и порядок (Player/GPL первым).

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player/core/license_catalog.dart';
import 'package:player/core/license_kind.dart';

const _gpl = 'GNU GENERAL PUBLIC LICENSE\nVersion 3, 29 June 2007';
const _mit = 'MIT License\nPermission is hereby granted, free of charge, to any '
    'person obtaining a copy of this software';
const _bsd3 = 'Redistribution and use in source and binary forms, with or '
    'without modification, are permitted provided that the following '
    'conditions are met:\nNeither the name of the copyright holder';
const _apache = 'Apache License\nVersion 2.0, January 2004';

LicenseEntry _entry(List<String> packages, String text) =>
    LicenseEntryWithLineBreaks(packages, text);

void main() {
  test('Player всегда первый, GPL-3.0 и notices объединены', () {
    final catalog = LicenseCatalog.parse(
      pubspecText: 'dependencies:\n  flutter:\n    sdk: flutter\n  dio: ^5.0.0\n',
      lockText: 'packages:\n  dio:\n    version: "5.1.0"\n',
      entries: [
        // Notices раньше GPL — каталог обязан поставить GPL первым.
        _entry(['Third-party notices'], 'Third-party notices text'),
        _entry(['Player'], _gpl),
      ],
    );

    expect(catalog.project.name, 'Player');
    expect(catalog.project.primaryKind, LicenseKind.gpl3);
    expect(catalog.project.licenses, hasLength(2));
    expect(catalog.project.licenses.last.title, 'Third-party notices');
  });

  test('прямые, транзитивные и платформенные пакеты разложены по группам', () {
    final catalog = LicenseCatalog.parse(
      pubspecText: 'dependencies:\n  flutter:\n    sdk: flutter\n'
          '  dio: ^5.0.0\n',
      lockText: 'packages:\n  dio:\n    version: "5.1.0"\n'
          '  collect:\n    version: "1.18.0"\n',
      entries: [
        _entry(['Player'], _gpl),
        _entry(['dio'], _mit),
        _entry(['collect'], _bsd3),
        _entry(['abseil-cpp'], _apache),
        _entry(['flutter'], 'Copyright 2014 The Flutter Authors. '
            'Redistribution and use in source and binary forms, with or '
            'without modification, are permitted provided that the following '
            'conditions are met.'),
      ],
    );

    expect(catalog.appLibraries.map((p) => p.name), contains('dio'));
    expect(
      catalog.appLibraries.firstWhere((p) => p.name == 'dio').version,
      '5.1.0',
    );
    expect(
      catalog.appLibraries.firstWhere((p) => p.name == 'dio').primaryKind,
      LicenseKind.mit,
    );

    expect(catalog.transitive.map((p) => p.name), contains('collect'));
    expect(
      catalog.transitive.firstWhere((p) => p.name == 'collect').primaryKind,
      LicenseKind.bsd3,
    );

    expect(
      catalog.platform.map((p) => p.name),
      containsAll(['abseil-cpp', 'flutter']),
    );
    expect(
      catalog.platform.firstWhere((p) => p.name == 'abseil-cpp').primaryKind,
      LicenseKind.apache2,
    );
    // Прямой пакет не должен попадать в платформенную группу.
    expect(catalog.platform.map((p) => p.name), isNot(contains('dio')));
  });

  test('нативные компоненты попадают в библиотеки приложения', () {
    final catalog = LicenseCatalog.parse(
      pubspecText: 'dependencies:\n  flutter:\n    sdk: flutter\n',
      lockText: 'packages: {}\n',
      entries: [
        _entry(['Player'], _gpl),
        _entry(['Soulseek.NET'], _gpl),
        _entry(
          ['Soulseek.NET'],
          'This is a modified version of Soulseek.NET. It is not maintained '
          'by, endorsed by, or affiliated with the Soulseek.NET project.',
        ),
        _entry(['Vibra'], _gpl),
      ],
    );

    final names = catalog.appLibraries.map((p) => p.name).toList();
    expect(names, containsAll(['Soulseek.NET', 'Vibra']));
    expect(
      catalog.appLibraries.firstWhere((p) => p.name == 'Soulseek.NET').version,
      '10.0.2',
    );
    final soulseek =
        catalog.appLibraries.firstWhere((p) => p.name == 'Soulseek.NET');
    expect(soulseek.licenses, hasLength(2));
    expect(soulseek.licenses.last.title, 'Modified-version notice');
    // NOTICE не должен добавлять чип Other рядом с GPL-3.0.
    expect(soulseek.kinds, [LicenseKind.gpl3]);
    expect(
      catalog.appLibraries.firstWhere((p) => p.name == 'Vibra').primaryKind,
      LicenseKind.gpl3,
    );
  });

  test('пустой pubspec/lock не роняет каталог', () {
    final catalog = LicenseCatalog.parse(
      pubspecText: '',
      lockText: '',
      entries: [_entry(['Player'], _gpl)],
    );
    expect(catalog.appLibraries, isEmpty);
    expect(catalog.transitive, isEmpty);
    expect(catalog.platform, isEmpty);
  });

  test('CRLF в LICENSE не оставляет \\r (квадраты в моноширинном тексте)',
      () {
    final catalog = LicenseCatalog.parse(
      pubspecText: 'dependencies:\n  flutter:\n    sdk: flutter\n',
      lockText: 'packages: {}\n',
      entries: [
        _entry(['Player'], 'GNU GENERAL PUBLIC LICENSE\r\nVersion 3\r\n'),
      ],
    );
    final text = catalog.project.licenses.first.text;
    expect(text, isNot(contains('\r')));
    expect(text, contains('Version 3'));
  });

  test('пустые строки между абзацами сохраняются', () {
    final catalog = LicenseCatalog.parse(
      pubspecText: 'dependencies:\n  flutter:\n    sdk: flutter\n',
      lockText: 'packages: {}\n',
      entries: [
        _entry(
          ['Player'],
          'GNU GENERAL PUBLIC LICENSE\nVersion 3\n\nPreamble\n'
          'This is free software.',
        ),
      ],
    );
    final text = catalog.project.licenses.first.text;
    expect(text, contains('\n\nPreamble'));
    expect(text, isNot(contains('Version 3 Preamble')));
  });

  test('нет версии — пустая подпись, без тире', () {
    final catalog = LicenseCatalog.parse(
      pubspecText: 'dependencies:\n  flutter:\n    sdk: flutter\n',
      lockText: 'packages: {}\n',
      entries: [
        _entry(['Player'], _gpl),
        _entry(['Vibra'], _gpl),
      ],
    );
    final vibra = catalog.appLibraries.firstWhere((p) => p.name == 'Vibra');
    expect(vibra.versionLabel, '');
  });
}
