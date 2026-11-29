// Тесты ссылки на исходники конкретной версии (GPL: Corresponding Source).

import 'package:flutter_test/flutter_test.dart';
import 'package:player/core/app_licenses.dart';

void main() {
  group('AppLicenses.sourceUrlForVersion', () {
    test('ведёт на тег vX.Y.Z', () {
      expect(
        AppLicenses.sourceUrlForVersion('4.1.0'),
        '${AppLicenses.sourceUrl}/tree/v4.1.0',
      );
    });

    test('не дублирует v и отбрасывает build-суффикс', () {
      expect(
        AppLicenses.sourceUrlForVersion('v4.1.0'),
        '${AppLicenses.sourceUrl}/tree/v4.1.0',
      );
      expect(
        AppLicenses.sourceUrlForVersion('4.2.0-beta+12'),
        '${AppLicenses.sourceUrl}/tree/v4.2.0-beta',
      );
    });

    test('пустая версия — корень репозитория', () {
      expect(AppLicenses.sourceUrlForVersion(''), AppLicenses.sourceUrl);
      expect(AppLicenses.sourceUrlForVersion('   '), AppLicenses.sourceUrl);
    });
  });
}
