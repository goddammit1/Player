import 'dart:io';

import 'package:flutter/services.dart';

import '../providers/locale_provider.dart';

/// Передаёт выбранный язык нативным поверхностям Android
/// (уведомления Soulseek/распознавания, плитка, Toast).
class AppLocaleChannel {
  AppLocaleChannel._();

  static const MethodChannel _channel = MethodChannel('player/app_locale');

  /// Последнее успешно отправленное значение; повторные rebuild не спамят канал.
  static String? _sent;

  static Future<void> sync(AppLanguage language) async {
    if (!Platform.isAndroid) return;
    final code = language.locale?.languageCode ?? 'system';
    if (_sent == code) return;
    try {
      await _channel.invokeMethod<void>('setLanguage', {'language': code});
      _sent = code;
    } catch (_) {
      // Канал может быть недоступен в тестах или при инициализации;
      // следующая смена языка или rebuild попробует снова.
      _sent = null;
    }
  }
}
