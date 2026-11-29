// lib/ui/pages/player/play_pause_geometry.dart
//
// Геометрия иконки play ↔ pause.
//
// Иконка состоит из двух зеркальных половинок. Каждая половинка —
// пятиугольник со скруглёнными углами, верхняя грань — прямая.
// Форма меняется по опорным кадрам; между ними координаты
// интерполируются линейно. Никаких SVG-строк и внешних ассетов.

import 'dart:ui' show Offset, Path;

import 'package:flutter/animation.dart' show Curves;

class PlayPauseGeometry {
  const PlayPauseGeometry();

  /// Первый и последний опорные кадры формы.
  static const double _firstFrame = 0.332;
  static const double _lastFrame = 0.766;
  /// Кадр, к которому нижние углы уже становятся круглыми.
  static const double _lateFrame = 0.534;

  /// Поворот canvas в градусах для прогресса [p] (0 = play, 1 = pause).
  static double rotationDegrees(double p) {
    final ms = 500.0 * p.clamp(0.0, 1.0);
    if (ms < 100) return -5 * _ease(ms / 100.0);
    if (ms < 484) return -5 + 95 * _ease((ms - 100.0) / 384.0);
    return 90;
  }

  static double _ease(double u) => Curves.ease.transform(u.clamp(0.0, 1.0));

  static double _lerp(double a, double b, double t) => a + (b - a) * t;

  /// Нормированный вектор. Для нулевой длины возвращает (0, 0).
  static Offset _dir(Offset v) {
    final length = v.distance;
    return length == 0 ? Offset.zero : v / length;
  }

  /// Строит путь верхней половины иконки в переданный [out].
  ///
  /// [size] — визуальный размер иконки, [p] — прогресс 0..1.
  /// Путь переиспользуется: внутри вызывается [Path.reset].
  void buildHalfPath(Path out, double size, double p) {
    final t = p.clamp(0.0, 1.0);

    // Выбираем соседние опорные кадры и коэффициент между ними.
    late _Keyframe a;
    late _Keyframe b;
    if (t <= _keys.first.t) {
      a = _keys.first;
      b = _keys.first;
    } else if (t >= _keys.last.t) {
      a = _keys.last;
      b = _keys.last;
    } else {
      a = _keys.first;
      b = _keys.last;
      for (var i = 0; i < _keys.length - 1; i++) {
        if (t >= _keys[i].t && t <= _keys[i + 1].t) {
          a = _keys[i];
          b = _keys[i + 1];
          break;
        }
      }
    }
    final span = b.t - a.t;
    final u = span <= 0 ? 0.0 : ((t - a.t) / span).clamp(0.0, 1.0);

    Offset point(Offset from, Offset to) => Offset(
          _lerp(from.dx, to.dx, u),
          _lerp(from.dy, to.dy, u),
        ) * size;

    final p0 = point(a.p0, b.p0);
    final p1 = point(a.p1, b.p1);
    final p2 = point(a.p2, b.p2);
    final p3 = point(a.p3, b.p3);
    final p4 = point(a.p4, b.p4);

    final uMain = ((t - _firstFrame) / (_lastFrame - _firstFrame))
        .clamp(0.0, 1.0);
    final uLate = ((t - _firstFrame) / (_lateFrame - _firstFrame))
        .clamp(0.0, 1.0);
    final r0 = _lerp(0.045, 0.061, uMain) * size;
    final r2 = _lerp(0.050, 0.061, uMain) * size;
    final r3 = _lerp(0.020, 0.061, uLate) * size;
    final r4 = _lerp(0.030, 0.061, uLate) * size;

    final in0 = _dir(p0 - p4);
    final out0 = _dir(p1 - p0);
    final in2 = _dir(p2 - p1);
    final out2 = _dir(p3 - p2);
    final in3 = _dir(p3 - p2);
    final out3 = _dir(p4 - p3);
    final in4 = _dir(p4 - p3);
    final out4 = _dir(p0 - p4);
    final start = p0 - in0 * r0;

    out
      ..reset()
      ..moveTo(start.dx, start.dy);
    _corner(out, p0, r0, out0);
    out.quadraticBezierTo(
      p1.dx,
      p1.dy,
      p2.dx - in2.dx * r2,
      p2.dy - in2.dy * r2,
    );
    _corner(out, p2, r2, out2);
    out.lineTo(p3.dx - in3.dx * r3, p3.dy - in3.dy * r3);
    _corner(out, p3, r3, out3);
    out.lineTo(p4.dx - in4.dx * r4, p4.dy - in4.dy * r4);
    _corner(out, p4, r4, out4);
    out
      ..lineTo(start.dx, start.dy)
      ..close();
  }

  /// Скругление угла: дуга касается входящего и исходящего ребра.
  static void _corner(Path out, Offset vertex, double r, Offset outDir) {
    if (r <= 0) {
      out.lineTo(vertex.dx, vertex.dy);
      return;
    }
    out.quadraticBezierTo(
      vertex.dx,
      vertex.dy,
      vertex.dx + outDir.dx * r,
      vertex.dy + outDir.dy * r,
    );
  }

  // Опорные кадры. P1 — контрольная точка верхней грани; в кадре play
  // она лежит на середине отрезка P0–P2, поэтому сторона прямая.
  // Координаты — доли от размера иконки, начало — центр, ось Y вниз.
  static const List<_Keyframe> _keys = [
    _Keyframe(
      0.332,
      p0: Offset(-0.364, -0.433),
      p1: Offset(-0.003, -0.233),
      p2: Offset(0.358, -0.033),
      p3: Offset(0.307, 0.031),
      p4: Offset(-0.364, 0.031),
    ),
    _Keyframe(
      0.400,
      p0: Offset(-0.363, -0.425),
      p1: Offset(-0.045, -0.334),
      p2: Offset(0.360, -0.032),
      p3: Offset(0.309, 0.031),
      p4: Offset(-0.364, 0.031),
    ),
    _Keyframe(
      0.434,
      p0: Offset(-0.363, -0.410),
      p1: Offset(-0.040, -0.328),
      p2: Offset(0.362, -0.030),
      p3: Offset(0.309, 0.031),
      p4: Offset(-0.364, 0.031),
    ),
    _Keyframe(
      0.468,
      p0: Offset(-0.363, -0.390),
      p1: Offset(-0.034, -0.325),
      p2: Offset(0.364, -0.030),
      p3: Offset(0.310, 0.031),
      p4: Offset(-0.364, 0.031),
    ),
    _Keyframe(
      0.534,
      p0: Offset(-0.379, -0.330),
      p1: Offset(-0.030, -0.300),
      p2: Offset(0.375, -0.030),
      p3: Offset(0.320, 0.031),
      p4: Offset(-0.379, 0.031),
    ),
    _Keyframe(
      0.600,
      p0: Offset(-0.379, -0.320),
      p1: Offset(-0.020, -0.280),
      p2: Offset(0.380, -0.078),
      p3: Offset(0.323, -0.016),
      p4: Offset(-0.379, -0.016),
    ),
    _Keyframe(
      0.766,
      p0: Offset(-0.395, -0.330),
      p1: Offset(0.000, -0.330),
      p2: Offset(0.395, -0.330),
      p3: Offset(0.395, -0.078),
      p4: Offset(-0.395, -0.078),
    ),
  ];
}

class _Keyframe {
  const _Keyframe(
    this.t, {
    required this.p0,
    required this.p1,
    required this.p2,
    required this.p3,
    required this.p4,
  });

  final double t;
  final Offset p0;
  final Offset p1;
  final Offset p2;
  final Offset p3;
  final Offset p4;
}
