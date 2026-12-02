import '../l10n/app_localizations.dart';
import 'source_failure.dart';

/// Локализованные подписи причины отказа источника.
///
/// Сам [SourceFailure] остаётся платформенно-независимой моделью и не знает
/// о Flutter; текст собирается на границе UI.
extension SourceFailureL10n on SourceFailure {
  /// Короткая подпись для чипа и семантики.
  String shortLabel(AppLocalizations l10n) {
    return switch (kind) {
      SourceFailureKind.timeout => l10n.sourceTimedOut,
      SourceFailureKind.network => l10n.sourceNetworkError,
      SourceFailureKind.http => l10n.sourceHttpCode(
        statusCode?.toString() ?? 'error',
      ),
      SourceFailureKind.init => l10n.sourceInitError,
    };
  }

  /// Объяснение для tooltip чипа.
  String tooltip(AppLocalizations l10n) {
    return l10n.sourceFailureTooltip(shortLabel(l10n));
  }

  /// Текст пустого экрана выбранного источника.
  String emptyMessage(AppLocalizations l10n) {
    return switch (kind) {
      SourceFailureKind.timeout => l10n.sourceFailureTimeoutEmpty,
      SourceFailureKind.network => l10n.sourceFailureNetworkEmpty,
      SourceFailureKind.http => l10n.sourceFailureHttpEmpty(
        statusCode?.toString() ?? 'error',
      ),
      SourceFailureKind.init => l10n.sourceFailureInitEmpty,
    };
  }
}
