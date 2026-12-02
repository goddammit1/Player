import 'package:flutter/widgets.dart';

import '../../l10n/l10n.dart';

/// Десятичный разделитель для уже разрешённой локали интерфейса.
String decimalSeparatorFor(Locale locale) =>
    locale.languageCode == 'ru' ? ',' : '.';

String _withSeparator(String value, String separator) {
  if (separator == '.') return value;
  return value.replaceAll('.', separator);
}

/// Форматирование размеров, скоростей и чисел в локали виджета.
///
/// [Localizations.localeOf] — это уже разрешённая локаль `MaterialApp`,
/// поэтому при `System` формат совпадает с языком интерфейса, даже если
/// первый язык платформы не поддерживается.
extension LocalizedUnits on BuildContext {
  String get decimalSeparator =>
      decimalSeparatorFor(Localizations.localeOf(this));

  /// Форматирует размер: <812 B>, <4.2 MB>, <1.37 GB>.
  String formatBytes(int bytes) {
    final separator = decimalSeparator;
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${_withSeparator((bytes / 1024).toStringAsFixed(1), separator)} KB';
    }
    if (bytes < 1024 * 1024 * 1024) {
      return '${_withSeparator((bytes / (1024 * 1024)).toStringAsFixed(1), separator)} MB';
    }
    return '${_withSeparator((bytes / (1024 * 1024 * 1024)).toStringAsFixed(2), separator)} GB';
  }

  /// Компактный размер для прогресса загрузки: <0 B>, <812 B>, <4.2 MB>,
  /// <120 MB> (от 100 единиц — без дробной части).
  String humanBytes(int bytes) {
    final separator = decimalSeparator;
    if (bytes <= 0) return '0 B';
    const units = ['B', 'KB', 'MB', 'GB'];
    var size = bytes.toDouble();
    var unit = 0;
    while (size >= 1024 && unit < units.length - 1) {
      size /= 1024;
      unit++;
    }
    if (unit == 0) return '$bytes B';
    return '${_withSeparator(size.toStringAsFixed(size >= 100 ? 0 : 1), separator)} ${units[unit]}';
  }

  /// Скорость передачи: <1.2 MB/s> или <1,2 MB/с>.
  String formatSpeed(int bytesPerSecond) =>
      '${humanBytes(bytesPerSecond)}/${l10n.secondsShort}';

  /// Десятичное число с разделителем текущего языка.
  String localizedDecimal(String value) =>
      _withSeparator(value, decimalSeparator);
}
