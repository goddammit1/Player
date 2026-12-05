import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:marquee/marquee.dart';
import 'package:player/core/providers/global_theme_provider.dart';
import 'package:player/ui/pages/player/player_title_scroller.dart';

void main() {
  const longTitle = 'Очень длинное название трека, которое не помещается в строку';

  Widget wrap(bool reduce) => MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduce),
          child: Center(
            child: SizedBox(
              width: 120,
              child: PlayerTitleScroller(
                text: longTitle,
                colors: AppColors.fixed,
              ),
            ),
          ),
        ),
      );

  testWidgets('reduce motion: марки нет, текст обрезается', (tester) async {
    await tester.pumpWidget(wrap(true));

    expect(find.byType(Marquee), findsNothing);
    expect(find.text(longTitle), findsOneWidget);
  });

  testWidgets('короткий заголовок не использует марки', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 300,
            child: PlayerTitleScroller(
              text: 'Short',
              colors: AppColors.fixed,
            ),
          ),
        ),
      ),
    );

    expect(find.byType(Marquee), findsNothing);
    expect(find.text('Short'), findsOneWidget);
  });
}
