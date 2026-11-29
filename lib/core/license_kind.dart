// lib/core/license_kind.dart
//
// Определение типа лицензии по тексту (SPDX-подобная метка для UI и
// юридической проверки зависимостей).
//
// Файл намеренно не импортирует Flutter: его использует и приложение,
// и консольный `tools/check_licenses.dart`.

enum LicenseKind {
  gpl3('GPL-3.0'),
  gpl2('GPL-2.0'),
  lgpl('LGPL'),
  agpl('AGPL-3.0'),
  apache2('Apache-2.0'),
  mit('MIT'),
  bsd3('BSD-3-Clause'),
  bsd2('BSD-2-Clause'),
  isc('ISC'),
  mpl2('MPL-2.0'),
  unlicense('Unlicense'),
  cc0('CC0-1.0'),
  zlib('Zlib'),
  bsl('BSL-1.0'),
  psf('PSF-2.0'),
  ccBy('CC-BY-4.0'),
  other('Unknown');

  const LicenseKind(this.label);

  /// Короткая метка для чипа.
  final String label;

  /// Разрешено смешивать с GPL-3.0 без дополнительных условий.
  bool get isGplv3Compatible => switch (this) {
        LicenseKind.gpl3 ||
        LicenseKind.lgpl ||
        LicenseKind.apache2 ||
        LicenseKind.mit ||
        LicenseKind.bsd3 ||
        LicenseKind.bsd2 ||
        LicenseKind.isc ||
        LicenseKind.mpl2 ||
        LicenseKind.unlicense ||
        LicenseKind.cc0 ||
        LicenseKind.zlib ||
        LicenseKind.bsl ||
        LicenseKind.psf ||
        LicenseKind.ccBy =>
          true,
        // GPL-2.0-only несовместим с GPLv3; GPL-2.0-or-later совместим,
        // но по тексту это не отличить — требует ручной проверки.
        LicenseKind.gpl2 || LicenseKind.agpl || LicenseKind.other => false,
      };

  /// Требует ручного просмотра (copyleft или неизвестная лицензия).
  bool get needsReview => !isGplv3Compatible;

  static LicenseKind detect(String text) {
    final t = text.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    // Заголовок лицензии — первые ~300 символов; в теле GPL/MPL есть
    // перекрёстные упоминания AGPL/LGPL, которые не должны менять тип.
    final title = t.substring(0, t.length < 300 ? t.length : 300);
    final head = t.substring(0, t.length < 900 ? t.length : 900);
    final start = t.trimLeft();

    // Самый надёжный случай — заголовок с первой строки файла.
    if (start.startsWith('gnu affero general public license')) {
      return LicenseKind.agpl;
    }
    if (start.startsWith('gnu lesser general public license') ||
        start.startsWith('gnu library general public license')) {
      return LicenseKind.lgpl;
    }
    if (start.startsWith('gnu general public license')) {
      if (start.startsWith('gnu general public license version 3') ||
          start.startsWith('gnu general public license version 3.0')) {
        return LicenseKind.gpl3;
      }
      if (start.startsWith('gnu general public license version 2') ||
          start.startsWith('gnu general public license version 2.0')) {
        return LicenseKind.gpl2;
      }
    }
    if (start.startsWith('mozilla public license')) {
      return LicenseKind.mpl2;
    }
    if (start.startsWith('apache license')) {
      return LicenseKind.apache2;
    }

    bool titleHas(String phrase) => title.contains(phrase);

    // Copyleft — по заголовку, чтобы «GNU General Public License» внутри
    // LGPL/AGPL не перехватил обычный GPL.
    if (titleHas('gnu affero general public license')) {
      return LicenseKind.agpl;
    }
    if (titleHas('gnu lesser general public license') ||
        titleHas('gnu library general public license')) {
      return LicenseKind.lgpl;
    }
    if (titleHas('gnu general public license')) {
      if (titleHas('version 3') || titleHas('version 3.0')) {
        return LicenseKind.gpl3;
      }
      if (titleHas('version 2') || titleHas('version 2.0')) {
        return LicenseKind.gpl2;
      }
    }

    if (titleHas('mozilla public license') && titleHas('2.0')) {
      return LicenseKind.mpl2;
    }
    if (titleHas('apache license') &&
        (titleHas('version 2') || titleHas('2.0'))) {
      return LicenseKind.apache2;
    }

    // Некоторые LICENSE-файлы начинаются с длинного копирайта —
    // повторяем проверку по первым 900 символам.
    if (head.contains('gnu affero general public license')) {
      return LicenseKind.agpl;
    }
    if (head.contains('gnu lesser general public license') ||
        head.contains('gnu library general public license')) {
      return LicenseKind.lgpl;
    }
    if (head.contains('gnu general public license') &&
        (head.contains('version 3') || head.contains('version 3.0'))) {
      return LicenseKind.gpl3;
    }
    if (head.contains('gnu general public license') &&
        (head.contains('version 2') || head.contains('version 2.0'))) {
      return LicenseKind.gpl2;
    }
    if (head.contains('mozilla public license') && head.contains('2.0')) {
      return LicenseKind.mpl2;
    }
    if (head.contains('apache license') && head.contains('version 2.0')) {
      return LicenseKind.apache2;
    }
    if (t.contains('cc0 1.0 universal') || t.contains('cc0-1.0')) {
      return LicenseKind.cc0;
    }
    if (t.contains('creative commons attribution 4.0')) {
      return LicenseKind.ccBy;
    }
    if (t.contains('this is free and unencumbered software released into '
        'the public domain')) {
      return LicenseKind.unlicense;
    }
    if (t.contains('boost software license') && t.contains('1.0')) {
      return LicenseKind.bsl;
    }
    if (t.contains('python software foundation license') &&
        t.contains('version 2')) {
      return LicenseKind.psf;
    }
    if (t.contains('zlib license')) return LicenseKind.zlib;
    if (t.contains('permission to use, copy, modify, and/or distribute this '
        'software for any purpose with or without fee')) {
      return LicenseKind.isc;
    }
    if (t.contains('redistribution and use in source and binary forms')) {
      if (t.contains('neither the name')) return LicenseKind.bsd3;
      return LicenseKind.bsd2;
    }
    if (t.contains('permission is hereby granted, free of charge, to any '
        'person obtaining a copy')) {
      return LicenseKind.mit;
    }

    return LicenseKind.other;
  }
}
