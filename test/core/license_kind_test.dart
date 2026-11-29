// Тесты детектора типов лицензий.

import 'package:flutter_test/flutter_test.dart';
import 'package:player/core/license_kind.dart';

void main() {
  group('LicenseKind.detect', () {
    test('GPL-3.0 и варианты copyleft', () {
      expect(
        LicenseKind.detect('GNU GENERAL PUBLIC LICENSE\nVersion 3, 29 June 2007'),
        LicenseKind.gpl3,
      );
      expect(
        LicenseKind.detect('GNU LESSER GENERAL PUBLIC LICENSE\nVersion 3'),
        LicenseKind.lgpl,
      );
      expect(
        LicenseKind.detect('GNU AFFERO GENERAL PUBLIC LICENSE\nVersion 3'),
        LicenseKind.agpl,
      );
      expect(
        LicenseKind.detect('GNU GENERAL PUBLIC LICENSE\nVersion 2, June 1991'),
        LicenseKind.gpl2,
      );
    });

    test('permissive-лицензии', () {
      const mit = 'MIT License\n\nPermission is hereby granted, free of charge, '
          'to any person obtaining a copy of this software';
      const bsd3 = 'Redistribution and use in source and binary forms, with '
          'or without modification, are permitted provided that the following '
          'conditions are met:\n\nNeither the name of the copyright holder';
      const bsd2 = 'Redistribution and use in source and binary forms, with '
          'or without modification, are permitted provided that the following '
          'conditions are met:';
      const apache = 'Apache License\nVersion 2.0, January 2004';
      const isc = 'Permission to use, copy, modify, and/or distribute this '
          'software for any purpose with or without fee is hereby granted';

      expect(LicenseKind.detect(mit), LicenseKind.mit);
      expect(LicenseKind.detect(bsd3), LicenseKind.bsd3);
      expect(LicenseKind.detect(bsd2), LicenseKind.bsd2);
      expect(LicenseKind.detect(apache), LicenseKind.apache2);
      expect(LicenseKind.detect(isc), LicenseKind.isc);
    });

    test('MPL, CC0, Unlicense, zlib, BSL', () {
      expect(
        LicenseKind.detect('Mozilla Public License Version 2.0'),
        LicenseKind.mpl2,
      );
      // В теле MPL 2.0 есть ссылка на AGPL — она не должна менять тип.
      expect(
        LicenseKind.detect('Mozilla Public License Version 2.0\n\n'
            '3.1 ... under version 3 of the GNU Affero General Public License'),
        LicenseKind.mpl2,
      );
      // А в теле GPLv3 есть раздел 13 про AGPL.
      expect(
        LicenseKind.detect('GNU GENERAL PUBLIC LICENSE\nVersion 3\n\n'
            '13. Use with the GNU Affero General Public License.'),
        LicenseKind.gpl3,
      );
      expect(
        LicenseKind.detect('CC0 1.0 Universal'),
        LicenseKind.cc0,
      );
      expect(
        LicenseKind.detect('This is free and unencumbered software released '
            'into the public domain.'),
        LicenseKind.unlicense,
      );
      expect(LicenseKind.detect('zlib License'), LicenseKind.zlib);
      expect(
        LicenseKind.detect('Boost Software License - Version 1.0'),
        LicenseKind.bsl,
      );
    });

    test('неизвестный текст — Other и требует проверки', () {
      final kind = LicenseKind.detect('All rights reserved. Proprietary.');
      expect(kind, LicenseKind.other);
      expect(kind.needsReview, isTrue);
      expect(LicenseKind.mit.isGplv3Compatible, isTrue);
      expect(LicenseKind.gpl3.isGplv3Compatible, isTrue);
      expect(LicenseKind.gpl2.isGplv3Compatible, isFalse);
      expect(LicenseKind.agpl.isGplv3Compatible, isFalse);
    });
  });
}
