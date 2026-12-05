// lib/ui/effects/motion.dart
//
// Единый слой motion: именованные длительности, глобальная скорость и
// системный reduce motion. Размещается один раз в MaterialApp.builder,
// поэтому доступен всем маршрутам, оверлеям и десктопной панели.

import 'package:flutter/material.dart';

/// Именованные длительности визуальных анимаций.
///
/// Значения зафиксированы по текущим ролям интерфейса; новые анимации
/// должны добавлять токен сюда, а не хардкодить `Duration(milliseconds: N)`.
abstract final class MotionDurations {
  static const progressThumb = Duration(milliseconds: 50);
  static const pressDelay = Duration(milliseconds: 70);
  static const micro = Duration(milliseconds: 80);
  static const fadeIn = Duration(milliseconds: 100);
  static const press = Duration(milliseconds: 110);
  static const faster = Duration(milliseconds: 120);
  static const snappy = Duration(milliseconds: 130);
  static const tapPulse = Duration(milliseconds: 140);
  static const quick = Duration(milliseconds: 160);
  static const short = Duration(milliseconds: 180);
  static const standard = Duration(milliseconds: 200);
  static const medium = Duration(milliseconds: 250);
  static const routeEnter = Duration(milliseconds: 280);
  static const routeExit = Duration(milliseconds: 220);
  static const routeLong = Duration(milliseconds: 350);
  static const page = Duration(milliseconds: 300);
  static const panel = Duration(milliseconds: 320);
  static const playPause = Duration(milliseconds: 360);

  /// Раскрытие мини-плеера → плеера. Дольше обычного перехода: пользователь
  /// должен видеть, как страница «доезжает» за обложкой.
  static const overlayFade = Duration(milliseconds: 520);
  static const overlayMorph = Duration(milliseconds: 620);
  static const long = Duration(milliseconds: 400);
  static const morph = Duration(milliseconds: 420);
  static const release = Duration(milliseconds: 450);
  static const sheet = Duration(milliseconds: 500);
  static const sheetPart = Duration(milliseconds: 280);
  static const sheetFull = Duration(milliseconds: 240);
  static const sheetClose = Duration(milliseconds: 220);
  static const slow = Duration(milliseconds: 600);
  static const equalizer = Duration(milliseconds: 900);
  static const crossFade = Duration(milliseconds: 1000);
}

/// Наследуемый слой с множителем скорости и системным reduce motion.
class MotionScope extends InheritedWidget {
  const MotionScope({
    super.key,
    required this.speed,
    required this.reduceMotion,
    required super.child,
  });

  /// Множитель `AnimationSpeed`: 0.7 / 1.0 / 1.5.
  final double speed;

  /// `MediaQuery.disableAnimations` на момент создания scope.
  final bool reduceMotion;

  static MotionScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MotionScope>();

  /// Длительность с учётом reduce motion и глобальной скорости.
  Duration duration(Duration base) {
    if (reduceMotion) return Duration.zero;
    if (speed == 1.0) return base;
    return Duration(
      microseconds: (base.inMicroseconds * speed).round(),
    );
  }

  @override
  bool updateShouldNotify(MotionScope oldWidget) =>
      speed != oldWidget.speed || reduceMotion != oldWidget.reduceMotion;
}

/// Доступ к motion-настройкам без Riverpod.
abstract final class Motion {
  /// Уважает и scope, и «голый» MediaQuery (в тестах без scope).
  static bool reduced(BuildContext context) {
    final scope = MotionScope.maybeOf(context);
    if (scope != null) return scope.reduceMotion;
    return MediaQuery.maybeOf(context)?.disableAnimations ?? false;
  }

  static double speedOf(BuildContext context) =>
      MotionScope.maybeOf(context)?.speed ?? 1.0;

  /// Возвращает `Duration.zero` при reduce motion, иначе масштабирует [base].
  static Duration duration(BuildContext context, Duration base) {
    final scope = MotionScope.maybeOf(context);
    if (scope != null) return scope.duration(base);
    return reduced(context) ? Duration.zero : base;
  }
}
