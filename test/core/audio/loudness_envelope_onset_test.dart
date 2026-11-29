import 'package:flutter_test/flutter_test.dart';
import 'package:player/core/audio/loudness_envelope.dart';

/// Огибающая 32 Гц: тихий фон 0.3, резкие удары каждые 16 точек (0.5 с).
LoudnessEnvelope _kicks({int count = 8}) {
  const pps = 32.0;
  final points = List<double>.filled(count * 16, 0.3);
  for (var k = 0; k < count; k++) {
    final i = k * 16 + 4;
    points[i] = 0.9;
    points[i + 1] = 0.6;
    points[i + 2] = 0.4;
  }
  return LoudnessEnvelope(pointsPerSecond: pps, points: points);
}

void main() {
  group('LoudnessEnvelope onsets', () {
    test('находит удары ровно в точках фронта', () {
      final env = _kicks();
      for (var k = 0; k < 8; k++) {
        expect(env.onsets[k * 16 + 4], greaterThan(0.5), reason: 'удар $k');
      }
      expect(env.onsets[0], 0);
      expect(env.onsets[k16(1) + 9], 0);
    });

    test('ровная огибающая не даёт ударов', () {
      final env = LoudnessEnvelope(
        pointsPerSecond: 32,
        points: List<double>.filled(200, 0.8),
      );
      expect(env.onsets.every((v) => v == 0), isTrue);
    });

    test('мелкий шум ниже порога не считается ударом', () {
      final env = LoudnessEnvelope(
        pointsPerSecond: 32,
        points: List<double>.generate(200, (i) => 0.5 + (i.isEven ? 0.01 : 0)),
      );
      expect(env.onsets.every((v) => v == 0), isTrue);
    });

    test('onsetBetween: стыкующиеся окна считают удар ровно один раз', () {
      final env = _kicks();
      // Удар в точке 4 → 125 мс. Режем 0..1 с на кадры по 16.7 мс.
      var hits = 0;
      var prev = Duration.zero;
      for (var ms = 17; ms <= 400; ms += 17) {
        final now = Duration(milliseconds: ms);
        if (env.onsetBetween(prev, now) > 0.5) hits++;
        prev = now;
      }
      expect(hits, 1);
    });

    test('onsetBetween: пустое и обратное окно — 0', () {
      final env = _kicks();
      const t = Duration(milliseconds: 130);
      expect(env.onsetBetween(t, t), 0);
      expect(env.onsetBetween(t, Duration.zero), 0);
    });

    test('рябь баса (±0.05, период 4 точки) не даёт ударов', () {
      const ripple = [0.8, 0.84, 0.8, 0.76];
      final env = LoudnessEnvelope(
        pointsPerSecond: 32,
        points: List<double>.generate(320, (i) => ripple[i % 4]),
      );
      expect(env.onsets.every((v) => v == 0), isTrue);
    });

    test('kick поверх ряби: каждый удар находится ровно один раз', () {
      const ripple = [0.8, 0.84, 0.8, 0.76];
      final points = List<double>.generate(320, (i) => ripple[i % 4]);
      for (var k = 0; k < 20; k++) {
        final i = k * 16 + 4;
        points[i] = 0.95;
        points[i + 1] = 0.6;
        points[i + 2] = 0.4;
      }
      final env = LoudnessEnvelope(pointsPerSecond: 32, points: points);
      final hits = [
        for (var i = 0; i < env.onsets.length; i++)
          if (env.onsets[i] > 0) i,
      ];
      expect(hits, [for (var k = 0; k < 20; k++) k * 16 + 4]);
    });

    test('два пика через 60 мс дают один удар (refractory)', () {
      final points = List<double>.filled(40, 0.3);
      points[10] = 0.9;
      points[11] = 0.5;
      points[12] = 0.9;
      final env = LoudnessEnvelope(pointsPerSecond: 32, points: points);
      expect(env.onsets[10], greaterThan(0));
      expect(env.onsets[12], 0);
    });

    test('плотная секция (>4.5 ударов/с) ослабляет удары', () {
      // Разреженный kick: 2 удара/с, одинаковой силы.
      final sparse = List<double>.filled(320, 0.3);
      for (var i = 0; i < 320; i += 16) {
        sparse[i] = 0.7;
      }
      // Плотный бас: ~5.3 удара/с, пики растут (каждый выше предыдущего).
      final dense = List<double>.filled(320, 0.3);
      for (var i = 0; i < 320; i += 6) {
        dense[i] = 0.6 + 0.002 * i;
      }
      final sp = LoudnessEnvelope(pointsPerSecond: 32, points: sparse);
      final dn = LoudnessEnvelope(pointsPerSecond: 32, points: dense);
      final spMax = sp.onsets.reduce((a, b) => a > b ? a : b);
      final dnMax = dn.onsets.reduce((a, b) => a > b ? a : b);
      expect(spMax, closeTo(1.0, 1e-9));
      expect(dnMax, greaterThan(0));
      expect(dnMax, lessThanOrEqualTo(0.36));
    });
  });
}

int k16(int k) => k * 16;
