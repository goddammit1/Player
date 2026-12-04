import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:player/ui/pages/player/player_morph.dart';

void main() {
  testWidgets('a clipped or off-screen slot is skipped until visible', (
    tester,
  ) async {
    final root = GlobalKey();
    final slot = GlobalKey();
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            key: root,
            width: 200,
            height: 200,
            child: Align(
              alignment: Alignment.topCenter,
              child: SizedBox(
                height: 100,
                child: SingleChildScrollView(
                  controller: scroll,
                  child: Column(
                    children: [
                      const SizedBox(height: 80),
                      SizedBox(key: slot, width: 50, height: 40),
                      const SizedBox(height: 180),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    Rect? measure({bool requireUnclipped = true}) => measureRect(
      slot,
      root.currentContext!,
      requireUnclipped: requireUnclipped,
    );

    expect(
      measure(requireUnclipped: false),
      const Rect.fromLTWH(75, 80, 50, 40),
    );
    expect(measure(), isNull);
    scroll.jumpTo(30);
    await tester.pump();
    expect(measure(), const Rect.fromLTWH(75, 50, 50, 40));
    scroll.jumpTo(130);
    await tester.pump();
    expect(measure(), isNull);
    scroll.jumpTo(30);
    await tester.pump();
    expect(measure(), const Rect.fromLTWH(75, 50, 50, 40));
  });

  testWidgets('clipping outside the player root does not hide a morph target', (
    tester,
  ) async {
    final root = GlobalKey();
    final slot = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 100,
            height: 50,
            child: ClipRect(
              child: OverflowBox(
                alignment: Alignment.topCenter,
                maxHeight: 100,
                child: SizedBox(
                  key: root,
                  height: 100,
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: SizedBox(key: slot, width: 40, height: 30),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    expect(
      measureRect(slot, root.currentContext!, requireUnclipped: true),
      const Rect.fromLTWH(30, 70, 40, 30),
    );
  });

  testWidgets('an inactive player layer is absent from focus and semantics', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final focus = FocusNode();
    addTearDown(focus.dispose);

    Future<void> pump(bool interactive) => tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: PlayerTransitionLayer(
            interactive: interactive,
            child: TextButton(
              focusNode: focus,
              onPressed: () {},
              child: const Text('Play track'),
            ),
          ),
        ),
      ),
    );

    try {
      await pump(false);
      expect(focus.canRequestFocus, isFalse);
      expect(find.bySemanticsLabel('Play track'), findsNothing);
      await pump(true);
      expect(focus.canRequestFocus, isTrue);
      expect(find.bySemanticsLabel('Play track'), findsOneWidget);
    } finally {
      semantics.dispose();
    }
  });
}
