// Тесты геометрии иконки play ↔ pause.
//
// Проверяем опорные кадры формы, тайминг поворота и отсутствие
// зазора между зеркальными половинками в середине морфа.

import 'dart:ui' show Path, Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:player/ui/pages/player/play_pause_geometry.dart';

void main() {
  const geometry = PlayPauseGeometry();
  const size = 100.0;

  Rect boundsAt(double p) {
    final path = Path();
    geometry.buildHalfPath(path, size, p);
    return path.getBounds();
  }

  test('поворот: начало, наклон, конец', () {
    expect(PlayPauseGeometry.rotationDegrees(0), 0);
    expect(PlayPauseGeometry.rotationDegrees(0.2), closeTo(-5, 0.001));
    expect(PlayPauseGeometry.rotationDegrees(0.968), 90);
    expect(PlayPauseGeometry.rotationDegrees(1), 90);
  });

  test('до первого кадра форма не меняется', () {
    final start = boundsAt(0);
    final firstKey = boundsAt(0.332);
    expect(start.left, closeTo(firstKey.left, 0.001));
    expect(start.top, closeTo(firstKey.top, 0.001));
    expect(start.right, closeTo(firstKey.right, 0.001));
    expect(start.bottom, closeTo(firstKey.bottom, 0.001));
  });

  test('габариты кадра play', () {
    final b = boundsAt(0);
    expect(b.left, closeTo(-0.364 * size, 0.001));
    expect(b.top, closeTo(-0.433 * size, 0.001));
    expect(b.right, closeTo(0.358 * size, 0.001));
    expect(b.bottom, closeTo(0.031 * size, 0.001));
  });

  test('габариты кадра pause', () {
    final b = boundsAt(1);
    expect(b.left, closeTo(-0.395 * size, 0.001));
    expect(b.top, closeTo(-0.330 * size, 0.001));
    expect(b.right, closeTo(0.395 * size, 0.001));
    expect(b.bottom, closeTo(-0.078 * size, 0.001));
  });

  test('промежуточный кадр имеет конечные координаты', () {
    final b = boundsAt(0.5);
    expect(b.isFinite, isTrue);
    expect(b.width, greaterThan(0));
    expect(b.height, greaterThan(0));
  });

  test('половины не расходятся до конца морфа', () {
    // Пока нижняя граница половинки ниже центра, зеркальные половинки
    // перекрываются и зазора нет.
    expect(boundsAt(0.5).bottom, closeTo(0.031 * size, 0.001));
    expect(boundsAt(1).bottom, closeTo(-0.078 * size, 0.001));
  });
}
