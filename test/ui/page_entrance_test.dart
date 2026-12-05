import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player/ui/effects/motion.dart';
import 'package:player/ui/effects/page_entrance.dart';

void main() {
  final key = UniqueKey();

  Widget wrap(Widget child, {bool reduce = false, double? speed}) {
    return MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduce),
        child: speed == null
            ? child
            : MotionScope(speed: speed, reduceMotion: false, child: child),
      ),
    );
  }

  testWidgets('reduce motion: ребёнок сразу на месте, без Transform/Opacity', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrap(
        PageEntrance(child: KeyedSubtree(key: key, child: const Text('Page'))),
        reduce: true,
      ),
    );

    expect(find.text('Page'), findsOneWidget);
    expect(
      find.ancestor(
        of: find.byKey(key),
        matching: find.byType(Transform),
      ),
      findsNothing,
    );
    expect(
      find.ancestor(
        of: find.byKey(key),
        matching: find.byType(Opacity),
      ),
      findsNothing,
    );
  });

  testWidgets('обычный режим: анимация доезжает до opacity 1', (tester) async {
    await tester.pumpWidget(
      wrap(
        PageEntrance(child: KeyedSubtree(key: key, child: const Text('Page'))),
      ),
    );
    await tester.pumpAndSettle();

    final opacity = tester.widget<Opacity>(
      find.ancestor(
        of: find.byKey(key),
        matching: find.byType(Opacity),
      ).first,
    );
    expect(opacity.opacity, 1.0);
  });

  testWidgets('скорость 0.5 ускоряет появление вдвое', (tester) async {
    await tester.pumpWidget(
      wrap(
        PageEntrance(child: KeyedSubtree(key: key, child: const Text('Page'))),
        speed: 0.5,
      ),
    );
    // Первый кадр запускает контроллер, второй — доводит анимацию.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 170));

    final finder = find.ancestor(
      of: find.byKey(key),
      matching: find.byType(Opacity),
    );
    // К 170 мс вдвое меньшая длительность (300 × 0.5 = 150 мс) уже истекла.
    expect(tester.widget<Opacity>(finder.first).opacity, 1.0);
  });
}
