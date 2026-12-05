// lib/ui/effects/glass_scroll_item.dart
//
// Material-стиль: появление строки/карточки при входе в видимую область.
//
// Взято из MATERIAL-плагина:
//   Схема: Пружинистое  → OvershootInterpolator с заметным отскоком;
//   Скорость: Плавно    → отдельный от глобальной Animation speed множитель.
//
// Не трогаем ScrollPhysics и не вешаем NotificationListener: Flutter сам
// лениво строит элементы, когда они попадают в вьюпорт. На мобильных
// scrollCacheExtent = 0, поэтому анимация видна именно во время скролла.
// На десктопе обёртка — no-op.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../desktop/desktop_layout.dart';
import 'scroll_velocity_scope.dart';
import 'motion.dart';

/// Эффективные параметры пружины с учётом скорости скролла.
({double tension, double offset, double beginScale}) effectiveScrollSpring(
  ScrollSpringStrength strength,
  double velocity, {
  bool boost = true,
}) {
  final v = boost ? velocity.clamp(0.0, 1.0).toDouble() : 0.0;
  return (
    tension: strength.tension * (1.0 + 0.8 * v),
    offset: strength.offset * (1.0 + 0.6 * v),
    beginScale: 1.0 - (1.0 - strength.beginScale) * (1.0 + 0.6 * v),
  );
}

/// Overshoot-интерполятор, как в MATERIAL-плагине для «Пружинистого» motion.
class _SpringCurve extends Curve {
  const _SpringCurve(this.tension);

  final double tension;

  @override
  double transformInternal(double t) {
    final x = t - 1.0;
    return (tension + 1.0) * x * x * x + tension * x * x + 1.0;
  }
}

/// Оборачивает один элемент списка пружинной анимацией появления.
class GlassScrollItem extends ConsumerWidget {
  const GlassScrollItem({
    super.key,
    required this.child,
    this.beginOffset,
    this.beginOpacity = 0.3,
    this.beginScale,
    this.duration = MotionDurations.panel,
  });

  final Widget child;

  /// Сдвиг вниз. Если null — берётся из настройки силы пружины.
  final double? beginOffset;

  /// Начальная прозрачность.
  final double beginOpacity;

  /// Начальный масштаб. Если null — берётся из настройки силы пружины.
  final double? beginScale;

  /// Базовая длительность до умножения на Scroll entrance speed.
  final Duration duration;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(scrollEntranceEnabledProvider);
    final speed = ref.watch(scrollEntranceSpeedProvider);
    final strength = ref.watch(scrollSpringStrengthProvider);
    final motion = ref.watch(scrollEntranceMotionProvider);
    final boostEnabled = ref.watch(scrollVelocityBoostProvider);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    if (!enabled || reduceMotion || isDesktop) {
      return child;
    }

    final scaled = Duration(
      milliseconds: (duration.inMilliseconds * speed.multiplier).round(),
    );
    final effective = effectiveScrollSpring(
      strength,
      ScrollVelocityScope.velocityOf(context),
      boost: boostEnabled,
    );
    final startOffset = motion.isSpring
        ? (beginOffset ?? effective.offset)
        : 0.0;
    final startScale = beginScale ?? effective.beginScale;
    final curve = motion.isSpring
        ? _SpringCurve(effective.tension)
        : Curves.easeOutCubic;

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: scaled,
      curve: curve,
      child: child,
      builder: (context, t, child) {
        final progress = t.clamp(0.0, 1.0);
        return Opacity(
          opacity: beginOpacity + (1.0 - beginOpacity) * progress,
          child: Transform.translate(
            offset: Offset(0, startOffset * (1.0 - t)),
            child: Transform.scale(
              scale: 1.0 - (1.0 - startScale) * (1.0 - t),
              child: child,
            ),
          ),
        );
      },
    );
  }
}
