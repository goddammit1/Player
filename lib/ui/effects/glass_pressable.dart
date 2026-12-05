// lib/ui/effects/glass_pressable.dart
//
// Glass Touch: анимация нажатий.
//
// Скопированные настройки плагина (code.txt):
//   Taps → Motion: Jelly  (press_style = 2)
//   Taps → Tap strength: Strong (press_depth = 2, DEPTH_VALUES[2] = 0.14)
//
// Пресс:  scaleX = 1 + eff * 0.5, scaleY = 1 - eff, 110 мс, DecelerateInterpolator(1.6).
// Релиз:  OvershootInterpolator(4.5), 420 мс.
// Быстрый тап: пресс + релиз через TAP_PULSE_MS = 140 мс.
// Задержка перед «вдавливанием» — 70 мс; смещение > touch slop отменяет эффект.
//
// Обёртка не заменяет существующий InkWell/GestureDetector: Listener только
// слушает указатель и не участвует в gesture arena, поэтому ripple, long
// press, Dismissible, reorder и скролл работают как прежде.
//
// Пока настройка выключена, создаётся только child — без Listener,
// AnimationController и таймеров.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import 'motion.dart';

/// Интерполятор из code.txt: DecelerateInterpolator(1.6).
class _DecelerateCurve extends Curve {
  const _DecelerateCurve(this.factor);

  final double factor;

  @override
  double transformInternal(double t) =>
      1.0 - math.pow(1.0 - t, 2.0 * factor).toDouble();
}

/// Интерполятор из code.txt: OvershootInterpolator(tension).
/// Для Jelly используется tension = 4.5.
class _OvershootCurve extends Curve {
  const _OvershootCurve(this.tension);

  final double tension;

  @override
  double transformInternal(double t) {
    final x = t - 1.0;
    return (tension + 1.0) * x * x * x + tension * x * x + 1.0;
  }
}

/// Сила нажатия «Strong» из DEPTH_VALUES[2].
const double _kJellyDepth = 0.14;

/// Ограничение сжатия из code.txt: 16dp * (depth / 0.09).
/// В Flutter логические пиксели уже плотность-независимые, поэтому
/// коэффициент density не нужен.
const double _kStrongMaxShrinkPx = 16.0 * (_kJellyDepth / 0.09);

/// Направление движения анимации. Press/cancel используют decel, release — overshoot.
enum _Motion { press, release, cancel }

/// Плавное сжатие интерактивного элемента при нажатии.
///
/// По умолчанию используется «Jelly / Strong» из Glass Touch.
class GlassPressable extends ConsumerWidget {
  const GlassPressable({
    super.key,
    required this.child,
    this.depth = _kJellyDepth,
    this.maxShrinkPx = _kStrongMaxShrinkPx,
    this.enabled = true,
    this.pressDelay = MotionDurations.pressDelay,
    this.pressDuration = MotionDurations.press,
    this.releaseDuration = MotionDurations.release,
  });

  final Widget child;

  /// Доля сжатия по Y (0.14 = 14%). Ограничивается [maxShrinkPx].
  /// По X элемент, наоборот, растягивается на половину этой доли.
  final double depth;

  /// Максимальное сжатие в логических пикселях по большей стороне элемента.
  final double maxShrinkPx;

  /// Локальный выключатель (например, для disabled-кнопки).
  final bool enabled;

  /// Задержка перед сжатием: защищает от дёрганья в начале скролла.
  final Duration pressDelay;

  /// Длительность сжатия (Jelly): 110 мс в плагине.
  final Duration pressDuration;

  /// Длительность возврата с overshoot: 420 мс в плагине.
  final Duration releaseDuration;

  static const _pulseDelay = MotionDurations.tapPulse;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settingEnabled = ref.watch(tapAnimationEnabledProvider);
    final speed = ref.watch(animationSpeedProvider);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    if (!enabled || !settingEnabled || reduceMotion) {
      return child;
    }

    return _GlassPressableEffect(
      depth: depth,
      maxShrinkPx: maxShrinkPx,
      pressDelay: pressDelay,
      pressDuration: pressDuration,
      releaseDuration: releaseDuration,
      pulseDelay: _pulseDelay,
      speed: speed.multiplier,
      child: child,
    );
  }
}

class _GlassPressableEffect extends StatefulWidget {
  const _GlassPressableEffect({
    required this.child,
    required this.depth,
    required this.maxShrinkPx,
    required this.pressDelay,
    required this.pressDuration,
    required this.releaseDuration,
    required this.pulseDelay,
    required this.speed,
  });

  final Widget child;
  final double depth;
  final double maxShrinkPx;
  final Duration pressDelay;
  final Duration pressDuration;
  final Duration releaseDuration;
  final Duration pulseDelay;

  /// Множитель глобальной настройки Animation speed.
  final double speed;

  @override
  State<_GlassPressableEffect> createState() => _GlassPressableEffectState();
}

class _GlassPressableEffectState extends State<_GlassPressableEffect>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  Timer? _pressTimer;
  Timer? _pulseTimer;
  int? _activePointer;
  Offset? _downPosition;

  _Motion _motion = _Motion.press;
  double _motionFrom = 0;
  double _motionTo = 1;
  bool _pressApplied = false;

  static const _decelCurve = _DecelerateCurve(1.6);
  static const _overshootCurve = _OvershootCurve(4.5);

  /// Длительность с учётом глобальной скорости анимаций.
  Duration _scaled(Duration duration) =>
      Duration(milliseconds: (duration.inMilliseconds * widget.speed).round());

  /// Текущий «прогресс деформации»: 0 — покой, 1 — полностью нажато.
  /// Во время релиза overshoot уводит значение ниже нуля — это и есть
  /// желе-колебание (scaleY > 1, scaleX < 1 на пике).
  double get _progress {
    final curve = _motion == _Motion.release ? _overshootCurve : _decelCurve;
    final u = curve.transform(_controller.value);
    return _motionFrom + (_motionTo - _motionFrom) * u;
  }

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.pressDuration,
    );
  }

  @override
  void didUpdateWidget(covariant _GlassPressableEffect oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pressDuration != widget.pressDuration ||
        oldWidget.releaseDuration != widget.releaseDuration ||
        oldWidget.speed != widget.speed) {
      final base = _motion == _Motion.press
          ? widget.pressDuration
          : widget.releaseDuration;
      _controller.duration = _scaled(base);
    }
  }

  @override
  void dispose() {
    _pressTimer?.cancel();
    _pressTimer = null;
    _pulseTimer?.cancel();
    _pulseTimer = null;
    // Отменённый жест может прийти уже после dispose (например, в тесте).
    _clearPointer();
    _pressApplied = false;
    _controller.dispose();
    super.dispose();
  }

  void _clearPointer() {
    _activePointer = null;
    _downPosition = null;
  }

  void _reset() {
    _pressTimer?.cancel();
    _pressTimer = null;
    _pulseTimer?.cancel();
    _pulseTimer = null;
    _clearPointer();
    _pressApplied = false;
    _motion = _Motion.cancel;
    _motionFrom = 0;
    _motionTo = 0;
    _controller.stop();
    if (_controller.value != 0) _controller.value = 0;
  }

  /// Запускает новое движение из текущего прогресса (без скачка масштаба).
  void _startMotion(_Motion motion, double to, Duration duration) {
    if (!mounted) return;
    final from = _progress;
    _motion = motion;
    _motionFrom = from;
    _motionTo = to;
    _controller.duration = duration;
    _controller.forward(from: 0);
  }

  void _release() {
    _pulseTimer?.cancel();
    _pulseTimer = null;
    _startMotion(_Motion.release, 0, _scaled(widget.releaseDuration));
  }

  void _beginPress() {
    _pressTimer = null;
    if (_activePointer == null) return;
    _pressApplied = true;
    _startMotion(_Motion.press, 1, _scaled(widget.pressDuration));
  }

  /// Палец уведён с кнопки / отмена жеста: тот же желе-возврат с
  /// overshoot, что и при обычном отпускании, только из текущего
  /// состояния. Именно его видно, когда зажал и отвёл палец.
  void _cancelInteraction() {
    _pressTimer?.cancel();
    _pressTimer = null;
    _pulseTimer?.cancel();
    _pulseTimer = null;
    _clearPointer();
    _startMotion(_Motion.release, 0, _scaled(widget.releaseDuration));
  }

  void _onPointerDown(PointerDownEvent event) {
    if (_activePointer != null) return;
    _reset();
    _activePointer = event.pointer;
    _downPosition = event.position;
    _pressTimer = Timer(widget.pressDelay, _beginPress);
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (event.pointer != _activePointer) return;
    final down = _downPosition;
    if (down == null) return;
    if ((event.position - down).distance > kTouchSlop) {
      _cancelInteraction();
    }
  }

  void _onPointerUp(PointerUpEvent event) {
    if (event.pointer != _activePointer) return;
    _pressTimer?.cancel();
    _pressTimer = null;
    _clearPointer();

    if (_pressApplied) {
      _release();
      return;
    }

    // Быстрый тап: короткий импульс, как в плагине (_press + release через 140 мс).
    _pressApplied = true;
    _startMotion(_Motion.press, 1, _scaled(widget.pressDuration));
    _pulseTimer = Timer(widget.pulseDelay, _release);
  }

  void _onPointerCancel(PointerCancelEvent event) {
    if (event.pointer != _activePointer) return;
    _cancelInteraction();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxSide = math.max(constraints.maxWidth, constraints.maxHeight);
        final effectiveDepth = maxSide.isFinite && maxSide > 0
            ? math.min(widget.depth, widget.maxShrinkPx / maxSide)
            : widget.depth;

        return Listener(
          // opaque гарантирует, что обёртка получит указатель даже если
          // внутренний виджет сам не попал в hit test (например, прозрачный
          // Material). Ребёнка это не блокирует — жесты работают как прежде.
          behavior: HitTestBehavior.opaque,
          onPointerDown: _onPointerDown,
          onPointerMove: _onPointerMove,
          onPointerUp: _onPointerUp,
          onPointerCancel: _onPointerCancel,
          child: AnimatedBuilder(
            animation: _controller,
            child: widget.child,
            builder: (context, child) {
              final p = _progress;
              return Transform.scale(
                scaleX: 1.0 + effectiveDepth * 0.5 * p,
                scaleY: 1.0 - effectiveDepth * p,
                child: child,
              );
            },
          ),
        );
      },
    );
  }
}
