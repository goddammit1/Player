// lib/core/app_licenses.dart
//
// Регистрация лицензий сторонних GPL-компонентов в общем реестре Flutter.
// Собственный экран Settings → About → Licenses читает LicenseRegistry:
// пакеты Dart регистрируются инструментами Flutter автоматически
// (NOTICES.Z), а нативные/вендорные компоненты добавляются здесь.
//
// Тексты лицензий лежат в репозитории и подключаются как assets
// (см. pubspec.yaml), чтобы не дублировать большие тексты в Dart-коде.

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

class AppLicenses {
  AppLicenses._();

  static const String licenseAsset = 'LICENSE';
  static const String noticesAsset = 'THIRD_PARTY_NOTICES.md';
  static const String soulseekLicenseAsset = 'soulseek-wrapper/LICENSE';
  static const String soulseekNoticeAsset = 'soulseek-wrapper/NOTICE';

  static const String appName = 'Player';
  static const String copyright = '© 2026 goddammit1';
  static const String sourceUrl = 'https://github.com/goddammit1/Player';
  static const String issuesUrl =
      'https://github.com/goddammit1/Player/issues/new';

  /// Ссылка на исходники именно той версии, которая распространяется.
  /// `version` — PackageInfo.version без build-суффикса (`4.1.0`).
  static String sourceUrlForVersion(String version) {
    var v = version.trim();
    if (v.isEmpty) return sourceUrl;
    final plus = v.indexOf('+');
    if (plus >= 0) v = v.substring(0, plus);
    final tag = v.startsWith('v') ? v : 'v$v';
    return '$sourceUrl/tree/$tag';
  }

  /// Регистрирует GPL-3.0 для приложения и сторонних компонентов.
  /// Идемпотентна: повторный вызов ничего не ломает, но и не нужен.
  static bool _registered = false;

  static void register() {
    if (_registered) return;
    _registered = true;

    LicenseRegistry.addLicense(() async* {
      final gpl = await _load(licenseAsset);
      if (gpl == null) return;
      yield LicenseEntryWithLineBreaks(
        const ['Player'],
        gpl,
      );
      yield LicenseEntryWithLineBreaks(
        const ['Vibra'],
        gpl,
      );
    });

    // Soulseek.NET распространяется с Additional Terms §7: в приложение
    // кладём полный LICENSE из soulseek-wrapper и обязательный NOTICE.
    LicenseRegistry.addLicense(() async* {
      final soulseek = await _load(soulseekLicenseAsset);
      if (soulseek != null) {
        yield LicenseEntryWithLineBreaks(
          const ['Soulseek.NET'],
          soulseek,
        );
      }
      final notice = await _load(soulseekNoticeAsset);
      if (notice != null) {
        yield LicenseEntryWithLineBreaks(
          const ['Soulseek.NET'],
          notice,
        );
      }
    });

    LicenseRegistry.addLicense(() async* {
      final notices = await _load(noticesAsset);
      if (notices == null) return;
      yield LicenseEntryWithLineBreaks(
        const ['Third-party notices'],
        notices,
      );
    });
  }

  static Future<String?> _load(String asset) async {
    try {
      final text = await rootBundle.loadString(asset);
      // LicenseEntryWithLineBreaks не понимает CRLF: \r остаётся внутри
      // абзацев и рисуется квадратами в моноширинном тексте.
      return text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    } catch (e) {
      // В тестах и при неполной сборке asset может отсутствовать — не
      // роняем приложение, экран лицензий просто покажет остальные записи.
      debugPrint('[AppLicenses] failed to load $asset: $e');
      return null;
    }
  }
}
