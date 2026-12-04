// lib/ui/pages/player/layout/scroll_rail.dart
//
// Крупный вертикальный ползунок рядом с телефонным холстом редактора.
// Живёт в отдельном жёлобе, а не поверх элементов: жест ползунка не
// конкурирует с перемещением элементов, шторкой и дорожкой прокрутки.
//
// Дорожка, бегунок и зона касания — разные вещи: бегунок визуально
// крупный, а вся полоса шириной 48 dp принимает палец. Размер бегунка
// отражает долю видимой области; если холст помещается целиком, ползунок
// неактивен.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show KeyDownEvent, KeyRepeatEvent, LogicalKeyboardKey;

import '../../../../core/providers/global_theme_provider.dart';
import '../../../../l10n/l10n.dart';

class ScrollRail extends StatefulWidget {
  const ScrollRail({
    super.key,
    required this.controller,
    required this.colors,
    this.refresh,
    this.width = 48,
  });

  final ScrollController controller;
  final AppColors colors;

  /// Дополнительный сигнал пересчёта метрик (изменение высоты панели,
  /// поворот). Контроллер сам уведомляет только о прокрутке.
  final Listenable? refresh;
  final double width;

  @override
  State<ScrollRail> createState() => _ScrollRailState();
}

class _ScrollRailState extends State<ScrollRail> {
  static const double _trackWidth = 8;
  static const double _thumbWidth = 14;
  static const double _minThumb = 48;

  final FocusNode _focusNode = FocusNode(
    debugLabel: 'player_layout_scroll_rail',
  );
  final ValueNotifier<int> _tick = ValueNotifier<int>(0);

  ScrollPosition? get _position => widget.controller.positions.isEmpty
      ? null
      : widget.controller.positions.first;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_wake);
    // Позиция прокрутки подключается в фазе раскладки после первого
    // построения — перерисовываем ползунок после кадра.
    WidgetsBinding.instance.addPostFrameCallback((_) => _wake());
  }

  @override
  void didUpdateWidget(ScrollRail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _wake());
    }
  }

  @override
  void dispose() {
    _focusNode.removeListener(_wake);
    _focusNode.dispose();
    _tick.dispose();
    super.dispose();
  }

  void _wake() {
    if (!mounted) return;
    _tick.value++;
  }

  void _jumpToFraction(double fraction) {
    final position = _position;
    if (position == null || !position.hasContentDimensions) return;
    final target = (fraction.clamp(0.0, 1.0) * position.maxScrollExtent).clamp(
      0.0,
      position.maxScrollExtent,
    );
    position.jumpTo(target);
  }

  void _scrollByViewport(double direction) {
    final position = _position;
    if (position == null || !position.hasContentDimensions) return;
    final step = math.max(48.0, position.viewportDimension * 0.8);
    position.jumpTo(
      (position.pixels + step * direction).clamp(0.0, position.maxScrollExtent),
    );
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final position = _position;
    if (position == null || !position.hasContentDimensions) {
      return KeyEventResult.ignored;
    }
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowUp:
        _scrollByViewport(-0.25);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowDown:
        _scrollByViewport(0.25);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.pageUp:
        _scrollByViewport(-0.9);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.pageDown:
        _scrollByViewport(0.9);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.home:
        position.jumpTo(0);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.end:
        position.jumpTo(position.maxScrollExtent);
        return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([
        widget.controller,
        if (widget.refresh != null) widget.refresh!,
        _tick,
      ]),
      builder: (context, _) {
        final position = _position;
        final attached = position != null && position.hasContentDimensions;
        final maxExtent = attached ? position.maxScrollExtent : 0.0;
        final pixels = attached ? position.pixels : 0.0;
        final viewport = attached ? position.viewportDimension : 0.0;
        final content = attached ? position.maxScrollExtent + viewport : 0.0;
        final enabled = maxExtent > 0.5;
        final fraction = enabled ? (pixels / maxExtent).clamp(0.0, 1.0) : 0.0;
        final viewportFraction = content <= 0
            ? 1.0
            : (viewport / content).clamp(0.0, 1.0);
        final percent = (fraction * 100).round();

        return LayoutBuilder(
          builder: (context, constraints) {
            final height = constraints.maxHeight;
            final track = Rect.fromLTWH(
              (widget.width - _trackWidth) / 2,
              8,
              _trackWidth,
              math.max(0, height - 16),
            );
            final thumbHeight = track.height <= 0
                ? 0.0
                : math
                      .max(_minThumb, track.height * viewportFraction)
                      .clamp(0.0, track.height)
                      .toDouble();
            final thumbTop = track.height <= thumbHeight
                ? track.top
                : track.top + (track.height - thumbHeight) * fraction;
            final thumb = Rect.fromLTWH(
              (widget.width - _thumbWidth) / 2,
              thumbTop,
              _thumbWidth,
              thumbHeight,
            );

            return SizedBox(
              width: widget.width,
              height: height,
              child: Semantics(
                key: const Key('player_layout_scroll_rail'),
                container: true,
                enabled: enabled,
                label: context.l10n.playerLayoutScrollRail,
                value: enabled ? '$percent%' : null,
                increasedValue: enabled
                    ? context.l10n.playerLayoutScrollDown
                    : null,
                decreasedValue: enabled
                    ? context.l10n.playerLayoutScrollUp
                    : null,
                onIncrease: enabled ? () => _scrollByViewport(0.9) : null,
                onDecrease: enabled ? () => _scrollByViewport(-0.9) : null,
                child: Focus(
                  key: const Key('player_layout_scroll_rail_focus'),
                  focusNode: _focusNode,
                  onKeyEvent: _onKey,
                  onFocusChange: (_) => _wake(),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapUp: enabled
                        ? (details) {
                            _focusNode.requestFocus();
                            if (thumb.contains(details.localPosition)) {
                              return;
                            }
                            final local =
                                (details.localPosition.dy - track.top) /
                                math.max(1, track.height);
                            _jumpToFraction(local);
                          }
                        : null,
                    onVerticalDragStart: enabled
                        ? (details) {
                            _focusNode.requestFocus();
                            final local = details.localPosition.dy;
                            if (!thumb.contains(details.localPosition)) {
                              final center = local / math.max(1, track.height);
                              _jumpToFraction(center);
                            }
                            _dragStartY = local;
                            _dragStartPixels = _position?.pixels ?? 0;
                          }
                        : null,
                    onVerticalDragUpdate: enabled
                        ? (details) {
                            final position = _position;
                            if (position == null) return;
                            final travel = track.height - thumbHeight;
                            if (travel <= 0) return;
                            final delta =
                                details.localPosition.dy - _dragStartY;
                            final target =
                                (_dragStartPixels ?? 0) +
                                delta / travel * maxExtent;
                            position.jumpTo(
                              target.clamp(0.0, position.maxScrollExtent),
                            );
                          }
                        : null,
                    child: CustomPaint(
                      key: const Key('player_layout_scroll_rail_track'),
                      size: Size(widget.width, height),
                      painter: _RailPainter(
                        track: track,
                        thumb: thumb,
                        trackColor: widget.colors.elevated,
                        thumbColor: enabled
                            ? widget.colors.accent
                            : widget.colors.textTertiary.withValues(
                                alpha: 0.35,
                              ),
                        focused: _focusNode.hasFocus,
                        focusColor: widget.colors.accent,
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  double _dragStartY = 0;
  double? _dragStartPixels;
}

class _RailPainter extends CustomPainter {
  _RailPainter({
    required this.track,
    required this.thumb,
    required this.trackColor,
    required this.thumbColor,
    required this.focused,
    required this.focusColor,
  });

  final Rect track;
  final Rect thumb;
  final Color trackColor;
  final Color thumbColor;
  final bool focused;
  final Color focusColor;

  @override
  void paint(Canvas canvas, Size size) {
    final trackPaint = Paint()..color = trackColor;
    canvas.drawRRect(
      RRect.fromRectAndRadius(track, Radius.circular(track.width / 2)),
      trackPaint,
    );
    final thumbPaint = Paint()..color = thumbColor;
    canvas.drawRRect(
      RRect.fromRectAndRadius(thumb, Radius.circular(thumb.width / 2)),
      thumbPaint,
    );
    if (focused) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(4, 2, size.width - 8, size.height - 4),
          const Radius.circular(16),
        ),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = focusColor,
      );
    }
  }

  @override
  bool shouldRepaint(_RailPainter old) =>
      old.track != track ||
      old.thumb != thumb ||
      old.trackColor != trackColor ||
      old.thumbColor != thumbColor ||
      old.focused != focused ||
      old.focusColor != focusColor;
}
