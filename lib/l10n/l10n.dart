import 'package:flutter/widgets.dart';

import 'app_localizations.dart';
import 'app_localizations_en.dart';

AppLocalizations? _englishFallback;

/// Доступ к строкам интерфейса.
///
/// Виджетные тесты часто собирают страницу внутри голого `MaterialApp`
/// без делегатов локализации. В этом случае возвращаем английский набор,
/// чтобы такие тесты не падали и продолжали проверять текст по умолчанию.
extension AppLocalizationsContext on BuildContext {
  AppLocalizations get l10n {
    return AppLocalizations.of(this) ??
        (_englishFallback ??= AppLocalizationsEn());
  }
}
