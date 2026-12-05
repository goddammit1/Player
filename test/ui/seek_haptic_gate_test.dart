import 'package:flutter_test/flutter_test.dart';
import 'package:player/ui/pages/player/seek_haptic_gate.dart';

void main() {
  final t0 = DateTime(2026, 1, 1, 12, 0);

  test('первый шаг всегда проходит', () {
    final gate = SeekHapticGate();
    expect(gate.shouldFire(0.1, t0), isTrue);
  });

  test('cooldown блокирует частые тики', () {
    final gate = SeekHapticGate();
    expect(gate.shouldFire(0.1, t0), isTrue);
    expect(gate.shouldFire(0.5, t0.add(const Duration(milliseconds: 30))), isFalse);
    expect(gate.shouldFire(0.5, t0.add(const Duration(milliseconds: 60))), isTrue);
  });

  test('малый шаг после cooldown не даёт отклик', () {
    final gate = SeekHapticGate();
    expect(gate.shouldFire(0.10, t0), isTrue);
    expect(
      gate.shouldFire(0.115, t0.add(const Duration(milliseconds: 100))),
      isFalse,
    );
    expect(
      gate.shouldFire(0.13, t0.add(const Duration(milliseconds: 200))),
      isTrue,
    );
  });

  test('reset разрешает тот же шаг заново', () {
    final gate = SeekHapticGate();
    expect(gate.shouldFire(0.5, t0), isTrue);
    expect(gate.shouldFire(0.8, t0.add(const Duration(milliseconds: 100))), isTrue);
    gate.reset();
    expect(gate.shouldFire(0.8, t0.add(const Duration(milliseconds: 110))), isTrue);
  });
}
