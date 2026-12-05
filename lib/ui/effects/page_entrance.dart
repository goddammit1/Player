// lib/ui/effects/page_entrance.dart
//
// Единая анимация появления страницы. Заменяет восемь почти одинаковых
// приватных аниматоров. Уважает MotionScope: скорость и reduce motion.

import 'package:flutter/material.dart';

import 'motion.dart';

/// Сдвиг снизу + проявление страницы при открытии.
class PageEntrance extends StatefulWidget {
  const PageEntrance({
    super.key,
    required this.child,
    this.duration = MotionDurations.page,
    this.offset = 10,
    this.beginOpacity = 0.7,
  });

  final Widget child;
  final Duration duration;
  final double offset;
  final double beginOpacity;

  @override
  State<PageEntrance> createState() => _PageEntranceState();
}

class _PageEntranceState extends State<PageEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim;
  late final Animation<double> _slide;
  late final Animation<double> _fade;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(vsync: this, duration: widget.duration);
    _slide = Tween<double>(
      begin: widget.offset,
      end: 0,
    ).animate(CurvedAnimation(parent: _anim, curve: Curves.easeOutCubic));
    _fade = Tween<double>(
      begin: widget.beginOpacity,
      end: 1,
    ).animate(CurvedAnimation(parent: _anim, curve: Curves.easeOut));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !Motion.reduced(context)) _anim.forward();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _anim.duration = Motion.duration(context, widget.duration);
    if (Motion.reduced(context)) {
      _anim.stop();
    } else if (_anim.value == 0 && !_anim.isAnimating) {
      _anim.forward();
    }
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (Motion.reduced(context)) return widget.child;
    return AnimatedBuilder(
      animation: _anim,
      builder: (context, _) => Transform.translate(
        offset: Offset(0, _slide.value),
        child: Opacity(opacity: _fade.value, child: widget.child),
      ),
    );
  }
}
