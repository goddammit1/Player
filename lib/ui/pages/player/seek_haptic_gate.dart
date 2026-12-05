// lib/ui/pages/player/seek_haptic_gate.dart
//
// Частота тактильных откликов при перемотке. Вынесена из State, чтобы
// проверять порог и cooldown unit-тестами.

class SeekHapticGate {
  SeekHapticGate({
    this.step = 0.02,
    this.cooldown = const Duration(milliseconds: 60),
  });

  /// Минимальное изменение доли трека между откликами.
  final double step;

  /// Минимальное время между откликами.
  final Duration cooldown;

  double _lastFraction = -1;
  DateTime? _lastTime;

  bool shouldFire(double fraction, DateTime now) {
    if (_lastTime != null && now.difference(_lastTime!) < cooldown) {
      return false;
    }
    if (_lastFraction >= 0 && (fraction - _lastFraction).abs() < step) {
      return false;
    }
    _lastFraction = fraction;
    _lastTime = now;
    return true;
  }

  void reset() {
    _lastFraction = -1;
    _lastTime = null;
  }
}
