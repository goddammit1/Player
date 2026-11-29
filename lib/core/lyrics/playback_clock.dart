// lib/core/lyrics/playback_clock.dart
//
// Позиция плеера с экстраполяцией между emission'ами positionStream.
//
// Вынесено из player_lyrics_panel.dart, чтобы часовcould пользоваться и
// редактор ручной синхронизации. Метод [rawPosition] добавляет position +
// min(2000 мс, время с момента emission), пока трек играет.

import 'dart:math' as math;

import 'package:flutter/foundation.dart';

class PlaybackClock extends ChangeNotifier {
  final Stopwatch _stopwatch = Stopwatch();
  Duration _base = Duration.zero;
  bool _playing = false;

  /// Сдвиг таймингов строк (беспроводной вывод + будущая ручная правка).
  /// Применяется здесь — один раз для всех потребителей позиции: поиск
  /// активной строки и градиент заливки.
  Duration offset = Duration.zero;

  bool get playing => _playing;

  /// Сырая позиция плеера без [offset] и без клампа к нулю.
  ///
  /// Используется ручной синхронизацией: штамп считается от реальной
  /// позиции воспроизведения, а не от позиции с учётом задержки вывода.
  Duration get rawPosition {
    final raw = _playing
        ? _base +
              Duration(
                milliseconds: math.min(2000, _stopwatch.elapsedMilliseconds),
              )
        : _base;
    return raw < Duration.zero ? Duration.zero : raw;
  }

  /// Позиция, с которой сравниваются тайминги строк.
  /// Отрицательная (в начале трека с большим сдвигом) прижимается к нулю.
  Duration get position {
    final corrected = rawPosition - offset;
    return corrected < Duration.zero ? Duration.zero : corrected;
  }

  void setPosition(Duration value) {
    _base = value < Duration.zero ? Duration.zero : value;
    _stopwatch
      ..reset()
      ..start();
    notifyListeners();
  }

  void setPlaying(bool value) {
    if (_playing == value) return;
    if (value) {
      _stopwatch
        ..reset()
        ..start();
    } else {
      // Не замораживаем экстраполированную позицию в _base: она может быть
      // на сотни мс впереди реальной. Оставляем последнюю позицию из стрима,
      // иначе после паузы активная строка отскакивает назад при первом же
      // событии positionStream.
      _stopwatch.stop();
    }
    _playing = value;
    notifyListeners();
  }

  @override
  void dispose() {
    _stopwatch.stop();
    super.dispose();
  }
}
