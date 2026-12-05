// Виджет-тесты GlassPressable (Glass Touch: Jelly / Strong).
//
// Проверяем анизотропное желе (X растягивается, Y сжимается), отмену при
// скролле, короткий импульс на быстрый тап и уважение disableAnimations.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player/core/providers.dart';
import 'package:player/ui/effects/glass_pressable.dart';

Widget _wrap({
  required bool enabled,
  required Widget child,
  bool reduceMotion = false,
}) {
  return ProviderScope(
    overrides: [
      tapAnimationEnabledProvider.overrideWith(
        (ref) => TapAnimationEnabledNotifier.seeded(enabled),
      ),
      animationSpeedProvider.overrideWith(
        (ref) => AnimationSpeedNotifier.seeded(AnimationSpeed.fast),
      ),
      scrollEntranceEnabledProvider.overrideWith(
        (ref) => ScrollEntranceEnabledNotifier.seeded(true),
      ),
      scrollEntranceSpeedProvider.overrideWith(
        (ref) => ScrollEntranceSpeedNotifier.seeded(ScrollEntranceSpeed.slow),
      ),
      scrollSpringStrengthProvider.overrideWith(
        (ref) =>
            ScrollSpringStrengthNotifier.seeded(ScrollSpringStrength.medium),
      ),
      scrollEntranceMotionProvider.overrideWith(
        (ref) =>
            ScrollEntranceMotionNotifier.seeded(ScrollEntranceMotion.spring),
      ),
      scrollVelocityBoostProvider.overrideWith(
        (ref) => ScrollVelocityBoostNotifier.seeded(true),
      ),
    ],
    child: MediaQuery(
      data: MediaQueryData(disableAnimations: reduceMotion),
      child: Directionality(textDirection: TextDirection.ltr, child: child),
    ),
  );
}

({double x, double y})? _scalesOf(WidgetTester tester, GlobalKey key) {
  final finder = find.ancestor(
    of: find.byKey(key),
    matching: find.byType(Transform),
  );
  if (finder.evaluate().isEmpty) return null;
  // Transform.scale оставляет Z-масштаб равным 1, поэтому берём X и Y
  // непосредственно из матрицы.
  final m = tester.widget<Transform>(finder.first).transform.storage;
  return (x: m[0], y: m[5]);
}

void main() {
  testWidgets('Jelly/Strong: X растягивается, Y сжимается на 14%', (
    tester,
  ) async {
    final key = GlobalKey();
    await tester.pumpWidget(
      _wrap(
        enabled: true,
        child: GlassPressable(
          // Убираем px-ограничение, чтобы проверить именно силу 0.14.
          maxShrinkPx: 1000,
          child: SizedBox(key: key, width: 100, height: 100),
        ),
      ),
    );

    expect(_scalesOf(tester, key), (x: 1.0, y: 1.0));

    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(key)),
    );
    // Первый pump стартует тикер, второй доводит пресс до конца.
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pump(const Duration(milliseconds: 150));

    final pressed = _scalesOf(tester, key)!;
    expect(pressed.y, closeTo(0.86, 0.01)); // 1 - 0.14
    expect(pressed.x, closeTo(1.07, 0.01)); // 1 + 0.14 * 0.5

    await gesture.up();
    await tester.pumpAndSettle();
    expect(_scalesOf(tester, key), (x: 1.0, y: 1.0));
  });

  testWidgets('при выключенной настройке Transform не создаётся', (
    tester,
  ) async {
    final key = GlobalKey();
    await tester.pumpWidget(
      _wrap(
        enabled: false,
        child: GlassPressable(
          child: SizedBox(key: key, width: 100, height: 100),
        ),
      ),
    );

    expect(_scalesOf(tester, key), isNull);
  });

  testWidgets('сдвиг больше touch slop отменяет сжатие', (tester) async {
    final key = GlobalKey();
    await tester.pumpWidget(
      _wrap(
        enabled: true,
        child: GlassPressable(
          child: SizedBox(key: key, width: 100, height: 100),
        ),
      ),
    );

    final center = tester.getCenter(find.byKey(key));
    final gesture = await tester.startGesture(center);
    await gesture.moveTo(center + const Offset(30, 0));
    await tester.pump(const Duration(milliseconds: 120));

    expect(_scalesOf(tester, key), (x: 1.0, y: 1.0));
    await gesture.up();
  });

  testWidgets('отведение пальца запускает желе-возврат с overshoot', (
    tester,
  ) async {
    final key = GlobalKey();
    await tester.pumpWidget(
      _wrap(
        enabled: true,
        child: GlassPressable(
          maxShrinkPx: 1000,
          child: SizedBox(key: key, width: 100, height: 100),
        ),
      ),
    );

    final center = tester.getCenter(find.byKey(key));
    final gesture = await tester.startGesture(center);
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pump(const Duration(milliseconds: 150));
    expect(_scalesOf(tester, key)!.y, lessThan(1.0));

    // Палец ушёл дальше touch slop — должен идти видимый пружинный возврат.
    await gesture.moveTo(center + const Offset(30, 0));
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pump(const Duration(milliseconds: 40));

    expect(_scalesOf(tester, key)!.y, isNot(1.0));

    await tester.pumpAndSettle();
    expect(_scalesOf(tester, key), (x: 1.0, y: 1.0));
    await gesture.up();
  });

  testWidgets('disableAnimations отключает эффект', (tester) async {
    final key = GlobalKey();
    await tester.pumpWidget(
      _wrap(
        enabled: true,
        reduceMotion: true,
        child: GlassPressable(
          child: SizedBox(key: key, width: 100, height: 100),
        ),
      ),
    );

    expect(_scalesOf(tester, key), isNull);
  });

  testWidgets('быстрый тап даёт импульс 140 мс', (tester) async {
    final key = GlobalKey();
    await tester.pumpWidget(
      _wrap(
        enabled: true,
        child: GlassPressable(
          maxShrinkPx: 1000,
          child: SizedBox(key: key, width: 100, height: 100),
        ),
      ),
    );

    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(key)),
    );
    await gesture.up();
    // Пресс стартует сразу после up, тикер — на первом pump.
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pump(const Duration(milliseconds: 10));

    final pulsed = _scalesOf(tester, key)!;
    expect(pulsed.y, lessThan(1.0));
    expect(pulsed.x, greaterThan(1.0));

    await tester.pumpAndSettle();
    expect(_scalesOf(tester, key), (x: 1.0, y: 1.0));
  });

  testWidgets('удаление во время нажатия не оставляет таймеров', (
    tester,
  ) async {
    final key = GlobalKey();
    await tester.pumpWidget(
      _wrap(
        enabled: true,
        child: GlassPressable(
          child: SizedBox(key: key, width: 100, height: 100),
        ),
      ),
    );

    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(key)),
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await gesture.cancel();
    await tester.pump();
  });
}
