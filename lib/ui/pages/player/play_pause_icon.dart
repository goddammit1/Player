// lib/ui/pages/player/play_pause_icon.dart
//
// Самодостаточная иконка play ↔ pause: свой контроллер, свой painter.
// ПокаPlaying перестраивает только иконку — родитель не участвует
// в анимации. Перерисовка идёт через repaint: controller.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../effects/motion.dart';
import 'play_pause_geometry.dart';

class PlayPauseIcon extends StatefulWidget {
  const PlayPauseIcon({
    super.key,
    required this.playing,
    required this.color,
    this.size = 24,
    this.duration = MotionDurations.playPause,
    this.curve = Curves.easeInOutCubic,
  });

  final bool playing;
  final Color color;
  final double size;
  final Duration duration;
  final Curve curve;

  @override
  State<PlayPauseIcon> createState() => _PlayPauseIconState();
}

class _PlayPauseIconState extends State<PlayPauseIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
    value: widget.playing ? 1.0 : 0.0,
  );

  @override
  void didUpdateWidget(covariant PlayPauseIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playing == widget.playing) return;

    final target = widget.playing ? 1.0 : 0.0;
    if (MediaQuery.maybeOf(context)?.disableAnimations ?? false) {
      _controller.value = target;
    } else {
      _controller.animateTo(
        target,
        duration: Motion.duration(context, widget.duration),
        curve: widget.curve,
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      // Запас на поворот и сдвиг во время морфа.
      dimension: widget.size * 1.5,
      child: CustomPaint(
        painter: _PlayPausePainter(
          progress: _controller,
          color: widget.color,
          iconSize: widget.size,
        ),
      ),
    );
  }
}

class _PlayPausePainter extends CustomPainter {
  _PlayPausePainter({
    required this.progress,
    required this.color,
    required this.iconSize,
  }) : super(repaint: progress);

  final Animation<double> progress;
  final Color color;
  final double iconSize;

  static const PlayPauseGeometry _geometry = PlayPauseGeometry();

  final Path _path = Path();
  final Paint _paint = Paint()
    ..style = PaintingStyle.fill
    ..isAntiAlias = true;

  @override
  void paint(Canvas canvas, Size size) {
    final p = progress.value.clamp(0.0, 1.0);
    final center = size.center(Offset.zero);

    _paint.color = color;
    canvas.save();
    canvas.translate(center.dx + (1.0 - p) * (iconSize / 28.0), center.dy);
    canvas.rotate(PlayPauseGeometry.rotationDegrees(p) * math.pi / 180.0);

    _geometry.buildHalfPath(_path, iconSize, p);
    canvas.drawPath(_path, _paint);
    // Зеркальная половинка: низ треугольника / вторая полоска.
    canvas.scale(1.0, -1.0);
    canvas.drawPath(_path, _paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _PlayPausePainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.iconSize != iconSize;
}
