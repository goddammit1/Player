// lib/ui/effects/scroll_velocity_scope.dart
//
// Глобальный (для мобильного дерева) источник скорости скролла.
//
// Ставится один раз в MaterialApp.builder и ловит все ScrollNotification,
// которые всплывают из любого маршрута. Меняет только ValueNotifier — не
// пересобирает дерево на каждом кадре скролла. GlassScrollItem читает
// текущее значение в момент своего build (когда элемент вошёл во вьюпорт).

import 'package:flutter/material.dart';

/// Нормализация скорости: 2500 логических px/s принимается за максимум.
const double kScrollVelocityMax = 2500.0;

class ScrollVelocityScope extends StatefulWidget {
  const ScrollVelocityScope({super.key, required this.child});

  final Widget child;

  /// Текущая скорость 0..1. Возвращает 0, если scope отсутствует
  /// (например, в изолированном виджет-тесте).
  static double velocityOf(BuildContext context) {
    final data = context
        .dependOnInheritedWidgetOfExactType<_ScrollVelocityData>();
    return data?.notifier.value ?? 0.0;
  }

  @override
  State<ScrollVelocityScope> createState() => _ScrollVelocityScopeState();
}

class _ScrollVelocityScopeState extends State<ScrollVelocityScope> {
  final ValueNotifier<double> _velocity = ValueNotifier<double>(0.0);

  @override
  void dispose() {
    _velocity.dispose();
    super.dispose();
  }

  bool _onNotification(ScrollNotification notification) {
    if (notification is ScrollUpdateNotification) {
      // scrollDelta — пиксели за кадр. При ~60 fps это даёт px/s без
      // зависимости от того, drag это или инерционный полёт.
      final raw = (notification.scrollDelta?.abs() ?? 0.0) * 60.0;
      final normalized = (raw / kScrollVelocityMax).clamp(0.0, 1.0);
      _velocity.value = normalized.toDouble();
    } else if (notification is ScrollEndNotification) {
      _velocity.value = 0.0;
    }
    // Не поглощаем уведомление — остальные слушатели должны его получить.
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: _onNotification,
      child: _ScrollVelocityData(notifier: _velocity, child: widget.child),
    );
  }
}

class _ScrollVelocityData extends InheritedWidget {
  const _ScrollVelocityData({required this.notifier, required super.child});

  final ValueNotifier<double> notifier;

  // Обновление notifier не должно пересобирать поддерево.
  @override
  bool updateShouldNotify(covariant _ScrollVelocityData oldWidget) => false;
}
