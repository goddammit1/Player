// Тесты самодостаточной иконки play ↔ pause.
//
// Иконка сама владеет контроллером: смена playing запускает морф,
// а при disableAnimations состояние переключается мгновенно.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player/ui/pages/player/play_pause_icon.dart';

Widget _icon(bool playing, {bool reduceMotion = false}) {
  return MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: reduceMotion),
      child: Center(
        child: PlayPauseIcon(
          playing: playing,
          color: Colors.white,
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('смена playing запускает и завершает морф', (tester) async {
    await tester.pumpWidget(_icon(false));
    expect(find.byType(PlayPauseIcon), findsOneWidget);

    await tester.pumpWidget(_icon(true));
    await tester.pump();
    // Контроллер тикает во время анимации.
    expect(tester.binding.transientCallbackCount, greaterThan(0));

    await tester.pump(const Duration(milliseconds: 400));
    // После завершения морфа тикеров нет.
    expect(tester.binding.transientCallbackCount, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduced motion переключает без анимации', (tester) async {
    await tester.pumpWidget(_icon(false, reduceMotion: true));
    await tester.pumpWidget(_icon(true, reduceMotion: true));
    await tester.pump();

    expect(tester.binding.transientCallbackCount, 0);
    expect(tester.takeException(), isNull);
  });
}
