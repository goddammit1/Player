import '../../core/network/proxy_settings.dart';
import '../../l10n/app_localizations.dart';

/// Локализованные подписи типа прокси. Технические `HTTP` и `SOCKS5` не
/// переводятся; «Direct» показывается как «Напрямую» в русском UI.
extension ProxyTypeL10n on ProxyType {
  String localizedLabel(AppLocalizations l10n) {
    return switch (this) {
      ProxyType.direct => l10n.proxyTypeDirect,
      ProxyType.http => 'HTTP',
      ProxyType.socks5 => 'SOCKS5',
    };
  }
}

extension ProxySettingsL10n on ProxySettings {
  /// Короткое описание профиля для статуса подключения.
  String localizedDescription(AppLocalizations l10n) {
    if (isDirect) return l10n.proxyDirectConnection;
    return '${type.localizedLabel(l10n)} · $authority';
  }
}
