// lib/ui/pages/player/transport_press.dart
//
// Общая анимация транспортной строки prev / play-pause / next.
//
// Нажатие «раскрывает» кнопку: play растягивается и поджимает боковые,
// боковая растягивается и поджимает play. Раньше логика жила только внутри
// `PlayerControls`; пользовательский холст рисовал те же кнопки без неё,
// поэтому любой нестандартный стиль зоны controls терял анимацию. Теперь
// контроллер один и используется обеими ветками.

import 'package:flutter/material.dart';

import '../../effects/motion.dart';

enum TransportPressTarget { previous, playPause, next }

class PlayerTransportPress {
  PlayerTransportPress({required TickerProvider vsync})
    : play = AnimationController(
        vsync: vsync,
        duration: _animDurationLong,
        value: 0,
      ),
      previous = AnimationController(
        vsync: vsync,
        duration: _animDurationShort,
        value: 0,
      ),
      next = AnimationController(
        vsync: vsync,
        duration: _animDurationShort,
        value: 0,
      ) {
    animation = Listenable.merge([play, previous, next]);
  }

  // --- Размеры штатного ряда, как в `PlayerControls` ---
  static const double sideBaseWidth = 56;
  static const double sideExpandedWidth = 24;
  static const double sideCompressedWidth = 20;
  static const double playBaseWidth = 170;
  static const double playExpandedWidth = 40;
  static const double playSideReduction = 30;

  // --- Длительности ---
  static const Duration _animDurationLong = MotionDurations.sheet;
  static const Duration _animDurationShort = MotionDurations.standard;
  static const Duration _pressDuration = MotionDurations.press;
  static const Duration _releaseDuration = MotionDurations.release;
  static const Duration _pressCompleteDuration = MotionDurations.micro;

  final AnimationController play;
  final AnimationController previous;
  final AnimationController next;

  /// Один слушатель для AnimatedBuilder: merge создаётся один раз.
  late final Listenable animation;

  final Set<TransportPressTarget> _pressed = {};

  Duration _scaledPress = _pressDuration;
  Duration _scaledRelease = _releaseDuration;
  Duration _scaledComplete = _pressCompleteDuration;

  double get previousWidth =>
      sideBaseWidth -
      sideCompressedWidth * play.value +
      sideExpandedWidth * previous.value;

  double get nextWidth =>
      sideBaseWidth -
      sideCompressedWidth * play.value +
      sideExpandedWidth * next.value;

  double get playWidth =>
      playBaseWidth +
      playExpandedWidth * play.value -
      playSideReduction * (previous.value + next.value);

  /// Длительности зависят от контекста (доступность/reduce motion).
  void configure(BuildContext context) {
    play.duration = Motion.duration(context, _animDurationLong);
    previous.duration = Motion.duration(context, _animDurationShort);
    next.duration = Motion.duration(context, _animDurationShort);
    _scaledPress = Motion.duration(context, _pressDuration);
    _scaledRelease = Motion.duration(context, _releaseDuration);
    _scaledComplete = Motion.duration(context, _pressCompleteDuration);
  }

  AnimationController _controller(TransportPressTarget target) {
    switch (target) {
      case TransportPressTarget.previous:
        return previous;
      case TransportPressTarget.playPause:
        return play;
      case TransportPressTarget.next:
        return next;
    }
  }

  bool isPressed(TransportPressTarget target) => _pressed.contains(target);

  void press(TransportPressTarget target) {
    if (!_pressed.add(target)) return;
    _controller(target).animateTo(
      1,
      duration: _scaledPress,
      curve: Curves.easeInOutQuart,
    );
  }

  void release(TransportPressTarget target) {
    if (!_pressed.remove(target)) return;
    final anim = _controller(target);
    if (anim.value >= 0.999) {
      anim.animateTo(
        0,
        duration: _scaledRelease,
        curve: Curves.easeOutBack,
      );
    } else {
      // Быстрый тап: фаза нажатия короче _pressDuration, контроллер не
      // доходит до expanded — доводим нажатие коротким рывком и откатываем.
      anim
          .animateTo(
            1.0,
            duration: _scaledComplete,
            curve: Curves.easeOutCubic,
          )
          .then((_) {
            if (!isPressed(target)) {
              anim.animateTo(
                0,
                duration: _scaledRelease,
                curve: Curves.easeOutBack,
              );
            }
          });
    }
  }

  void dispose() {
    play.dispose();
    previous.dispose();
    next.dispose();
  }
}
