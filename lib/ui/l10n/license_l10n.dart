import '../../core/license_kind.dart';
import '../../l10n/app_localizations.dart';

/// Подписи типов лицензий и служебных заголовков каталога.
///
/// Сами тексты лицензий и названия пакетов не переводятся: это данные.
extension LicenseKindL10n on LicenseKind {
  String localizedLabel(AppLocalizations l10n) {
    return this == LicenseKind.other ? l10n.licenseUnknown : label;
  }
}

String localizedLicenseTitle(AppLocalizations l10n, String title) {
  return switch (title) {
    'Third-party notices' => l10n.licenseThirdPartyNotices,
    'Modified-version notice' => l10n.licenseModifiedNotice,
    _ => title,
  };
}
