import 'package:flutter_test/flutter_test.dart';
import 'package:player/core/audio/loudness_glow_dynamics.dart';

/// Шагает динамику [steps] кадров по 1/60 с с заданной огибающей.
void _run(
  LoudnessGlowDynamics d,
  int steps, {
  required double Function(int i) sample,
}) {
  for (var i = 0; i < steps; i++) {
    final s = sample(i);
    d.update(sample: s, previous: s, dtSeconds: 1 / 60);
  }
}

void main() {
  group('LoudnessGlowDynamics', () {
    test('тихая огибающая почти не светится', () {
      final d = LoudnessGlowDynamics();
      _run(d, 120, sample: (_) => 0.15);
      expect(d.body, lessThan(0.01));
      expect(d.punch, 0);
      expect(d.level, lessThan(0.01));
    });

    test('плотный фрагмент выводит body наверх', () {
      final d = LoudnessGlowDynamics();
      _run(d, 180, sample: (_) => 0.95);
      expect(d.body, greaterThan(0.7));
      expect(d.level, greaterThan(0.45));
    });

    test('вспышка в припеве не клампится: пик выше пола', () {
      final d = LoudnessGlowDynamics();
      _run(d, 180, sample: (_) => 0.95);
      final floor = d.level;
      d.update(sample: 0.95, previous: 0.95, dtSeconds: 1 / 60, onset: 1.0);
      expect(d.level, greaterThan(floor + 0.2));
      expect(d.level, lessThanOrEqualTo(1.0));
    });

    test('переданный onset заменяет фронт из sample/previous', () {
      final d = LoudnessGlowDynamics();
      d.update(sample: 0.9, previous: 0.1, dtSeconds: 1 / 60, onset: 0.0);
      expect(d.punch, 0);
      d.update(sample: 0.2, previous: 0.2, dtSeconds: 1 / 60, onset: 0.8);
      expect(d.punch, greaterThan(0.5));
    });

    test('удар даёт punch, но body остаётся низким', () {
      final d = LoudnessGlowDynamics();
      _run(d, 60, sample: (_) => 0.2);
      final before = d.level;

      // Одиночный удар: огибающая прыгает с 0.2 до 0.9.
      final after = d.update(sample: 0.9, previous: 0.2, dtSeconds: 1 / 60);

      expect(d.punch, greaterThan(0.3));
      expect(d.body, lessThan(0.2), reason: 'атака body не мгновенная');
      expect(after, greaterThan(before + 0.1));
    });

    test('punch затухает за ~0.3 с, body держится дольше', () {
      final d = LoudnessGlowDynamics();
      _run(d, 60, sample: (_) => 0.9);
      d.update(sample: 1.0, previous: 0.6, dtSeconds: 1 / 60);
      final punchPeak = d.punch;
      expect(punchPeak, greaterThan(0.3));

      _run(d, 18, sample: (_) => 0.9);
      expect(d.punch, lessThan(punchPeak * 0.5));
      expect(d.body, greaterThan(0.5));
    });

    test('сброс обнуляет состояние', () {
      final d = LoudnessGlowDynamics();
      _run(d, 60, sample: (_) => 0.95);
      d.reset();
      expect(d.level, 0);
      expect(d.body, 0);
      expect(d.punch, 0);
    });

    test('большой dt не даёт скачка уровня', () {
      final d = LoudnessGlowDynamics();
      d.update(sample: 1.0, previous: 1.0, dtSeconds: 5);
      expect(d.level, lessThanOrEqualTo(1.0));
      // dt ограничен 0.1 с, скорость body — 2.5 /с → шаг не больше 0.25.
      expect(d.body, closeTo(0.25, 0.001));
    });

    test('body не растёт быстрее slew-ограничения', () {
      final d = LoudnessGlowDynamics();
      d.update(sample: 1.0, previous: 1.0, dtSeconds: 1 / 60);
      expect(d.body, lessThanOrEqualTo(2.5 / 60 + 1e-9));
    });
  });

  group('envelopePosition (задержка вывода)', () {
    test('без сдвига позиция не меняется', () {
      final d = LoudnessGlowDynamics();
      expect(
        d.envelopePosition(const Duration(seconds: 10)),
        const Duration(seconds: 10),
      );
    });

    test('беспроводной вывод берёт огибательную на 200 мс раньше', () {
      final d = LoudnessGlowDynamics(
        timingOffset: const Duration(milliseconds: 200),
      );
      expect(
        d.envelopePosition(const Duration(milliseconds: 10000)),
        const Duration(milliseconds: 9800),
      );
    });

    test('в начале трека позиция прижимается к нулю', () {
      final d = LoudnessGlowDynamics(
        timingOffset: const Duration(milliseconds: 200),
      );
      expect(
        d.envelopePosition(const Duration(milliseconds: 100)),
        Duration.zero,
      );
    });

    test('сдвиг можно поменять на лету (смена устройства)', () {
      final d = LoudnessGlowDynamics();
      d.timingOffset = const Duration(milliseconds: 200);
      expect(
        d.envelopePosition(const Duration(seconds: 5)),
        const Duration(milliseconds: 4800),
      );
    });
  });
}
