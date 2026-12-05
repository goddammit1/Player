// lib/ui/pages/player/player_title_scroller.dart
//
// Бегущая строка заголовка трека (marquee), если текст шире доступной ширины.
// Вынесена из player_page.dart (декомпозиция монолита, план §1.3).

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:marquee/marquee.dart';

import '../../../core/mobile_player/player_layout.dart';
import '../../../core/providers/global_theme_provider.dart';
import '../../effects/motion.dart';
import 'layout/player_layout_elements.dart';

class PlayerTitleScroller extends StatelessWidget {
  const PlayerTitleScroller({
    super.key,
    required this.text,
    required this.colors,
  });
  final String text;
  final AppColors colors;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = Motion.reduced(context);
    final style = playerTitleStyle(
      PlayerElementVariants.titleLargeCenter,
    ).copyWith(color: colors.textPrimary);
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final textWidth = painter.width;
    final height = math.max(playerTitleMinimumHeight, painter.height);
    painter.dispose();

    return SizedBox(
      height: height,
      child: LayoutBuilder(
        builder: (_, c) {
          if (textWidth <= c.maxWidth || reduceMotion) {
            return Center(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style,
              ),
            );
          }
          return Marquee(
            text: text,
            style: style,
            scrollAxis: Axis.horizontal,
            blankSpace: 60,
            velocity: 30,
            pauseAfterRound: const Duration(seconds: 2),
            startPadding: 0,
            accelerationDuration: Motion.duration(
              context,
              MotionDurations.long,
            ),
            accelerationCurve: Curves.easeOut,
            decelerationDuration: Motion.duration(
              context,
              MotionDurations.long,
            ),
            decelerationCurve: Curves.easeIn,
            fadingEdgeStartFraction: 0.06,
            fadingEdgeEndFraction: 0.06,
          );
        },
      ),
    );
  }
}
