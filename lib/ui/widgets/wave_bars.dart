import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../effects/motion.dart';

const int _barCount = 5;
const double _barWidth = 3.0;
const double _barGap = 2.0;
const double _maxHeight = 20.0;
const double _minHeight = 4.0;

/// Ширина эквалайзера: 5 полос по 3 px и 4 зазора по 2 px.
const double _barsWidth = _barCount * _barWidth + (_barCount - 1) * _barGap;

/// Анимированный эквалайзер поверх обложки играющего трека
/// (плейлист, история, кэш).
///
/// Анимация идёт только пока [playing] == true: на паузе полосы замирают
/// в статичном положении и тикер не тратит кадры. Отрисовка — одним
/// [CustomPaint] с `repaint: controller`, чтобы не пересобирать пять
/// виджетов на каждый кадр.
class WaveBars extends StatefulWidget {
  const WaveBars({
    super.key,
    required this.color,
    required this.playing,
  });

  final Color color;

  /// Играет ли текущий трек. На паузе эквалайзер не «дышит».
  final bool playing;

  @override
  State<WaveBars> createState() => _WaveBarsState();
}

class _WaveBarsState extends State<WaveBars>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: MotionDurations.equalizer,
  );

  @override
  void initState() {
    super.initState();
    if (widget.playing && !Motion.reduced(context)) _ctrl.repeat();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _ctrl.duration = Motion.duration(context, MotionDurations.equalizer);
    if (Motion.reduced(context)) {
      _ctrl.stop();
      _ctrl.value = 0;
    } else if (widget.playing && !_ctrl.isAnimating) {
      _ctrl.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant WaveBars oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.playing == oldWidget.playing) return;
    if (widget.playing && !Motion.reduced(context)) {
      _ctrl.repeat();
    } else {
      _ctrl.stop();
      // Замораживаем полосы в стартовой фазе — на паузе виден статичный
      // эквалайзер, а не пустой тёмный оверлей поверх обложки.
      _ctrl.value = 0;
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: const Size(_barsWidth, _maxHeight),
      painter: _WaveBarsPainter(
        color: widget.color,
        animation: _ctrl,
        playing: widget.playing,
      ),
    );
  }
}

class _WaveBarsPainter extends CustomPainter {
  _WaveBarsPainter({
    required this.color,
    required this.animation,
    required this.playing,
  }) : super(repaint: animation);

  final Color color;
  final Animation<double> animation;
  final bool playing;

  @override
  void paint(Canvas canvas, Size size) {
    final t = animation.value;
    final paint = Paint()..color = color;

    for (var i = 0; i < _barCount; i++) {
      final phase = (i / _barCount) * 2 * math.pi;
      final wave =
          math.sin(t * 2 * math.pi + phase) * 0.5 +
          math.sin(t * 4 * math.pi + phase * 1.5) * 0.3;
      final height =
          _minHeight +
          (_maxHeight - _minHeight) * ((wave + 0.8) / 1.6).clamp(0.0, 1.0);

      final left = i * (_barWidth + _barGap);
      // Row в старой реализации центрировал полосы по вертикали.
      final top = (size.height - height) / 2;

      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(left, top, _barWidth, height),
          const Radius.circular(_barWidth / 2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_WaveBarsPainter old) =>
      old.color != color ||
      old.playing != playing ||
      old.animation != animation;
}
