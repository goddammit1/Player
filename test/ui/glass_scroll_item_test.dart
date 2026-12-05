// Тесты Material-анимации появления строк ( GlassScrollItem ).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player/core/providers.dart';
import 'package:player/ui/effects/glass_scroll_item.dart';

Widget _wrap({
  required bool enabled,
  required Widget child,
  bool reduceMotion = false,
  ScrollSpringStrength strength = ScrollSpringStrength.medium,
  ScrollEntranceMotion motion = ScrollEntranceMotion.spring,
  bool velocityBoost = true,
}) {
  return ProviderScope(
    key: ValueKey('$enabled-$reduceMotion-$strength-$motion-$velocityBoost'),
    overrides: [
      scrollEntranceEnabledProvider.overrideWith(
        (ref) => ScrollEntranceEnabledNotifier.seeded(enabled),
      ),
      scrollEntranceSpeedProvider.overrideWith(
        (ref) => ScrollEntranceSpeedNotifier.seeded(ScrollEntranceSpeed.slow),
      ),
      scrollSpringStrengthProvider.overrideWith(
        (ref) => ScrollSpringStrengthNotifier.seeded(strength),
      ),
      scrollEntranceMotionProvider.overrideWith(
        (ref) => ScrollEntranceMotionNotifier.seeded(motion),
      ),
      scrollVelocityBoostProvider.overrideWith(
        (ref) => ScrollVelocityBoostNotifier.seeded(velocityBoost),
      ),
      animationSpeedProvider.overrideWith(
        (ref) => AnimationSpeedNotifier.seeded(AnimationSpeed.fast),
      ),
    ],
    child: MediaQuery(
      data: MediaQueryData(disableAnimations: reduceMotion),
      child: Directionality(textDirection: TextDirection.ltr, child: child),
    ),
  );
}

double? _opacityOf(WidgetTester tester, GlobalKey key) {
  final finder = find.ancestor(
    of: find.byKey(key),
    matching: find.byType(Opacity),
  );
  if (finder.evaluate().isEmpty) return null;
  return tester.widget<Opacity>(finder.first).opacity;
}

double? _translateY(WidgetTester tester, GlobalKey key) {
  final finder = find.ancestor(
    of: find.byKey(key),
    matching: find.byType(Transform),
  );
  if (finder.evaluate().isEmpty) return null;
  // Внешний Transform отвечает за сдвиг, внутренний — за масштаб.
  return tester.widget<Transform>(finder.last).transform.storage[13];
}

double? _scaleOf(WidgetTester tester, GlobalKey key) {
  final finder = find.ancestor(
    of: find.byKey(key),
    matching: find.byType(Transform),
  );
  if (finder.evaluate().isEmpty) return null;
  return tester.widget<Transform>(finder.first).transform.storage[0];
}

void main() {
  test('быстрый скролл усиливает пружину, выключенный boost — нет', () {
    final base = effectiveScrollSpring(ScrollSpringStrength.medium, 0);
    final fast = effectiveScrollSpring(ScrollSpringStrength.medium, 1);
    final disabled = effectiveScrollSpring(
      ScrollSpringStrength.medium,
      1,
      boost: false,
    );

    expect(fast.tension, greaterThan(base.tension));
    expect(fast.offset, greaterThan(base.offset));
    expect(fast.beginScale, lessThan(base.beginScale));
    expect(disabled.tension, base.tension);
    expect(disabled.offset, base.offset);
  });

  testWidgets('строка проявляется и доезжает на место', (tester) async {
    final key = GlobalKey();
    await tester.pumpWidget(
      _wrap(
        enabled: true,
        child: GlassScrollItem(
          child: SizedBox(key: key, width: 100, height: 40),
        ),
      ),
    );
    await tester.pump();

    expect(_opacityOf(tester, key)!, lessThan(1.0));
    expect(_translateY(tester, key)!, greaterThan(0.0));

    await tester.pumpAndSettle();

    expect(_opacityOf(tester, key), 1.0);
    expect(_translateY(tester, key), 0.0);
  });

  testWidgets('выключенный тумблер убирает обёртку', (tester) async {
    final key = GlobalKey();
    await tester.pumpWidget(
      _wrap(
        enabled: false,
        child: GlassScrollItem(
          child: SizedBox(key: key, width: 100, height: 40),
        ),
      ),
    );

    expect(_opacityOf(tester, key), isNull);
    expect(_translateY(tester, key), isNull);
  });

  testWidgets('сила пружины меняет амплитуду', (tester) async {
    final lightKey = GlobalKey();
    await tester.pumpWidget(
      _wrap(
        enabled: true,
        strength: ScrollSpringStrength.light,
        child: GlassScrollItem(
          child: SizedBox(key: lightKey, width: 100, height: 40),
        ),
      ),
    );
    await tester.pump();
    final lightY = _translateY(tester, lightKey)!;

    final strongKey = GlobalKey();
    await tester.pumpWidget(
      _wrap(
        enabled: true,
        strength: ScrollSpringStrength.strong,
        child: GlassScrollItem(
          child: SizedBox(key: strongKey, width: 100, height: 40),
        ),
      ),
    );
    await tester.pump();
    final strongY = _translateY(tester, strongKey)!;

    expect(strongY, greaterThan(lightY));
  });

  testWidgets('Grow: только увеличение, без сдвига', (tester) async {
    final key = GlobalKey();
    await tester.pumpWidget(
      _wrap(
        enabled: true,
        motion: ScrollEntranceMotion.grow,
        child: GlassScrollItem(
          child: SizedBox(key: key, width: 100, height: 40),
        ),
      ),
    );
    await tester.pump();

    expect(_translateY(tester, key), 0.0);
    expect(_scaleOf(tester, key)!, lessThan(1.0));
    expect(_opacityOf(tester, key)!, lessThan(1.0));

    await tester.pumpAndSettle();
    expect(_scaleOf(tester, key), 1.0);
  });

  testWidgets('disableAnimations убирает обёртку', (tester) async {
    final key = GlobalKey();
    await tester.pumpWidget(
      _wrap(
        enabled: true,
        reduceMotion: true,
        child: GlassScrollItem(
          child: SizedBox(key: key, width: 100, height: 40),
        ),
      ),
    );

    expect(_opacityOf(tester, key), isNull);
    expect(_translateY(tester, key), isNull);
  });
}
