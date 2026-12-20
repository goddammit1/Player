// lib/ui/pages/player/layout/editor/player_editor_scene.dart
//
// Сцена редактора: холст в режиме предпросмотра, вспомогательная сетка 8 dp,
// направляющие выравнивания, слой жестов по зонам, рамка выделения с
// интерактивным грипом размера и поднятая зона во время переноса.
//
// Рамка считается композером (`PlayerZoneComposition`), поэтому она не
// может разойтись с рендером; во время переноса она едет вместе с поднятой
// копией.

import 'dart:math' as math;
import 'dart:ui' show ClipOp;

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;

import '../../../../../core/mobile_player/player_layout.dart';
import '../../../../../core/mobile_player/player_zone_layout.dart';
import '../../../../../core/player_service_interface.dart';
import '../../../../../core/providers/global_theme_provider.dart';
import '../../../../../l10n/l10n.dart';
import '../../../../widgets/queue_sheet.dart';
import '../player_layout_canvas.dart';
import '../player_layout_playback.dart';

class PlayerEditorScene extends StatefulWidget {
  const PlayerEditorScene({
    super.key,
    required this.composition,
    required this.sceneLeft,
    required this.sceneTop,
    required this.colors,
    required this.item,
    required this.player,
    required this.playback,
    required this.queueCtrl,
    required this.lyricsScene,
    required this.lyricsChild,
    required this.selected,
    required this.dragZone,
    required this.dragOffset,
    required this.dragStartRect,
    required this.dragLayout,
    this.dragLandingRect,
    this.snapToGrid = true,
    this.resizingZone,
    this.onResizeStart,
    this.onResizeUpdate,
    this.onResizeEnd,
    this.onResizeStep,
    this.onResetSize,
    this.onOpenZonesSheet,
    this.emptyStateInsets = EdgeInsets.zero,
    required this.onSelect,
    required this.onClearSelection,
    required this.onLyricsTap,
    required this.onZoneLongPressStart,
    required this.onZoneLongPressMove,
    required this.onZoneLongPressEnd,
    required this.onSwipePreset,
    required this.onMoveZone,
    required this.zoneLabel,
    required this.presetLabel,
  });

  final PlayerZoneComposition composition;
  final double sceneLeft;
  final double sceneTop;
  final AppColors colors;
  final MediaItem item;
  final PlayerServiceInterface player;
  final PlayerLayoutPlayback playback;
  final QueueSheetController queueCtrl;
  final bool lyricsScene;
  final Widget? lyricsChild;
  final PlayerZone? selected;
  final PlayerZone? dragZone;
  final Offset dragOffset;
  final Rect? dragStartRect;

  /// Раскладка на момент начала переноса: поднятая копия зоны рисуется по
  /// ней, поэтому содержимое не прыгает вместе с промежуточным порядком.
  final MobilePlayerLayout? dragLayout;

  /// Предварительная позиция приземления при свободном сдвиге зоны.
  final Rect? dragLandingRect;

  /// Включена ли привязка и отображение сетки 8 dp.
  final bool snapToGrid;

  /// Зона, размер которой прямо сейчас меняется через угловой грип.
  final PlayerZone? resizingZone;

  final void Function(PlayerZone zone, Rect contentRect)? onResizeStart;
  final ValueChanged<Offset>? onResizeUpdate;
  final void Function({bool cancelled})? onResizeEnd;
  final void Function(PlayerZone zone, double dw, double dh)? onResizeStep;
  final ValueChanged<PlayerZone>? onResetSize;
  final VoidCallback? onOpenZonesSheet;
  final EdgeInsets emptyStateInsets;

  final ValueChanged<PlayerZone> onSelect;
  final VoidCallback onClearSelection;
  final VoidCallback onLyricsTap;
  final void Function(PlayerZone zone, Rect rect) onZoneLongPressStart;
  final ValueChanged<Offset> onZoneLongPressMove;
  final ValueChanged<Offset> onZoneLongPressEnd;
  final void Function(PlayerZone zone, double dx) onSwipePreset;
  final void Function(PlayerZone zone, int delta) onMoveZone;
  final String Function(PlayerZone zone) zoneLabel;
  final String Function(PlayerZone zone, int preset) presetLabel;

  @override
  State<PlayerEditorScene> createState() => _PlayerEditorSceneState();
}

class _PlayerEditorSceneState extends State<PlayerEditorScene> {
  double _swipeDx = 0;
  Offset _longPressOffset = Offset.zero;

  /// Рамка перетаскиваемой зоны на момент начала жеста: композер во время
  /// переноса уже раскладывает зону в целевую позицию, поэтому его рамка
  /// прыгает по слотам, а не едет за пальцем.
  Rect? _longPressFrame;

  @override
  Widget build(BuildContext context) {
    final composition = widget.composition;
    final sceneLeft = widget.sceneLeft;
    final sceneTop = widget.sceneTop;
    final selected = widget.selected;
    final dragZone = widget.dragZone;
    final resizingZone = widget.resizingZone;
    final compositionRect = selected == null
        ? null
        : composition.frameOf(selected);
    final selectedContent = selected == null
        ? null
        : composition.contentOf(selected);
    // Во время переноса рамка (с грипом и индикатором) едет вместе с
    // поднятой копией: та же ширина/высота, что у рамки на старте, и то же
    // смещение от пальца. После броска рамка снова считается композером и
    // стоит на зоне в новом порядке.
    final flyingFrame = dragZone != null && dragZone == selected
        ? _longPressFrame
        : null;
    final selectedRect = flyingFrame != null
        ? flyingFrame.shift(widget.dragOffset)
        : compositionRect;
    final indicatorAbove =
        selectedRect != null &&
        (selectedRect.bottom + 24 > composition.availableHeight ||
            selectedRect.width < 184);
    final indicatorTopOffset =
        selectedRect != null && sceneTop + selectedRect.top < 10
        ? -math.max(0.0, sceneTop + selectedRect.top - 2)
        : -10.0;
    final presetIndex = selected == null
        ? 0
        : (composition.layout.zones?.preset[selected] ?? 0);
    final presetCount = selected == null
        ? 3
        : PlayerZoneComposer.presetCountFor(
            selected,
            lyrics: widget.lyricsScene,
          );
    final l = context.l10n;
    final lyricsPlacement = composition.layout[MobilePlayerElementId.lyrics];
    final lyricsVisible =
        lyricsPlacement.visible && dragZone == null && resizingZone == null;
    final lyricsRect = composition.visualElementRect(
      MobilePlayerElementId.lyrics,
    );
    final dragStart = widget.dragStartRect;
    final activeGuideZone = resizingZone ?? dragZone;
    final activeGuideRect = resizingZone != null
        ? selectedContent
        : (dragZone != null && dragStart != null
              ? dragStart.shift(widget.dragOffset)
              : null);
    final hiddenElements = dragZone == null
        ? const <MobilePlayerElementId>{}
        : (composition.layout.zones
                  ?.elementsIn(dragZone, lyrics: widget.lyricsScene)
                  .toSet() ??
              zoneElementIds(dragZone, lyrics: widget.lyricsScene).toSet());
    final sceneSize = Size(
      composition.contentWidth + sceneLeft * 2,
      composition.availableHeight +
          sceneTop +
          PlayerZoneComposer.sceneBottomInset,
    );

    final occupiedContent = [
      for (final frame in composition.frames.values) frame.content,
    ];

    return Stack(
      clipBehavior: Clip.hardEdge,
      children: [
        if (widget.snapToGrid)
          Positioned(
            key: const ValueKey('player_editor_grid_slot'),
            left: sceneLeft,
            top: sceneTop,
            width: composition.contentWidth,
            height: composition.availableHeight,
            child: IgnorePointer(
              child: CustomPaint(
                key: const Key('player_editor_grid'),
                painter: _ZoneGridPainter(
                  color: widget.colors.textSecondary.withValues(alpha: 0.14),
                  occupied: occupiedContent,
                ),
              ),
            ),
          ),
        Positioned(
          left: 0,
          right: 0,
          top: sceneTop,
          bottom: 0,
          child: IgnorePointer(
            child: ClipRect(
              child: PlayerLayoutCanvas(
                layout: composition.layout,
                item: widget.item,
                player: widget.player,
                colors: widget.colors,
                playback: widget.playback,
                queueCtrl: widget.queueCtrl,
                lyricsActive: widget.lyricsScene,
                // The editor only shows lyrics in an explicitly added panel.
                lyricsChild: widget.lyricsChild,
                onLyricsToggle: widget.onLyricsTap,
                editable: false,
                rawPositions: true,
                animateLayout: dragZone != null,
                hiddenElements: hiddenElements,
                virtualContentWidth: composition.contentWidth,
                padding: const EdgeInsets.fromLTRB(
                  MobilePlayerBounds.contentPadding,
                  0,
                  MobilePlayerBounds.contentPadding,
                  PlayerZoneComposer.sceneBottomInset,
                ),
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: GestureDetector(
            key: const Key('player_editor_scene_background'),
            behavior: HitTestBehavior.translucent,
            onTap: widget.onClearSelection,
          ),
        ),
        for (final frame in composition.frames.values)
          Positioned(
            key: ValueKey('player_editor_zone_slot_${frame.zone.id}'),
            left: sceneLeft + frame.rect.left,
            top: sceneTop + frame.rect.top,
            width: frame.rect.width,
            height: frame.rect.height,
            child: Semantics(
              button: true,
              label: widget.zoneLabel(frame.zone),
              customSemanticsActions: {
                CustomSemanticsAction(label: l.playerEditorNextPreset): () =>
                    widget.onSwipePreset(frame.zone, -1),
                CustomSemanticsAction(label: l.playerEditorPrevPreset): () =>
                    widget.onSwipePreset(frame.zone, 1),
                CustomSemanticsAction(label: l.playerEditorMoveUp): () =>
                    widget.onMoveZone(frame.zone, -1),
                CustomSemanticsAction(label: l.playerEditorMoveDown): () =>
                    widget.onMoveZone(frame.zone, 1),
              },
              child: GestureDetector(
                key: Key('player_editor_zone_${frame.zone.id}'),
                behavior: HitTestBehavior.opaque,
                onTap: () => widget.onSelect(frame.zone),
                onLongPressStart: (_) {
                  _longPressOffset = Offset.zero;
                  _longPressFrame = frame.rect;
                  widget.onZoneLongPressStart(frame.zone, frame.content);
                },
                onLongPressMoveUpdate: (details) {
                  _longPressOffset = details.offsetFromOrigin;
                  widget.onZoneLongPressMove(_longPressOffset);
                },
                onLongPressEnd: (_) =>
                    widget.onZoneLongPressEnd(_longPressOffset),
                onLongPressCancel: () =>
                    widget.onZoneLongPressEnd(_longPressOffset),
                onHorizontalDragStart: (_) => _swipeDx = 0,
                onHorizontalDragUpdate: (details) =>
                    _swipeDx += details.delta.dx,
                onHorizontalDragEnd: (details) {
                  final dx = _swipeDx;
                  final velocity = details.primaryVelocity ?? 0;
                  _swipeDx = 0;
                  final delta = dx != 0 ? dx : velocity;
                  if (delta != 0) widget.onSwipePreset(frame.zone, delta);
                },
                onHorizontalDragCancel: () => _swipeDx = 0,
              ),
            ),
          ),
        if (lyricsVisible)
          Positioned(
            left: sceneLeft + lyricsRect.left,
            top: sceneTop + lyricsRect.top,
            width: lyricsRect.width,
            height: lyricsRect.height,
            child: GestureDetector(
              key: const Key('player_editor_lyrics_target'),
              behavior: HitTestBehavior.opaque,
              onTap: widget.onLyricsTap,
            ),
          ),
        if (!widget.snapToGrid &&
            activeGuideZone != null &&
            activeGuideRect != null)
          Positioned(
            key: const ValueKey('player_editor_guides_slot'),
            left: sceneLeft,
            top: sceneTop,
            width: composition.contentWidth,
            height: composition.availableHeight,
            child: IgnorePointer(
              child: CustomPaint(
                key: const Key('player_editor_guides'),
                painter: _ZoneGuidesPainter(
                  selected: activeGuideRect,
                  others: [
                    for (final frame in composition.frames.values)
                      if (frame.zone != activeGuideZone) frame.content,
                  ],
                  contentWidth: composition.contentWidth,
                  color: widget.colors.textPrimary,
                ),
              ),
            ),
          ),
        if (dragZone != null && widget.dragLandingRect != null)
          Positioned(
            key: const ValueKey('player_editor_landing_slot'),
            left: sceneLeft + widget.dragLandingRect!.left,
            top: sceneTop + widget.dragLandingRect!.top,
            width: widget.dragLandingRect!.width,
            height: widget.dragLandingRect!.height,
            child: IgnorePointer(
              child: Container(
                key: const Key('player_editor_drag_landing'),
                decoration: BoxDecoration(
                  color: widget.colors.accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: widget.colors.accent.withValues(alpha: 0.75),
                    width: 1.5,
                  ),
                ),
              ),
            ),
          ),
        if (composition.frames.isEmpty)
          Positioned.fill(
            left: widget.emptyStateInsets.left,
            right: widget.emptyStateInsets.right,
            top: widget.emptyStateInsets.top,
            bottom: widget.emptyStateInsets.bottom,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Container(
                key: const Key('player_editor_empty_state'),
                constraints: const BoxConstraints(maxWidth: 300),
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 20,
                ),
                decoration: BoxDecoration(
                  color: widget.colors.elevated.withValues(alpha: 0.92),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: widget.colors.outline.withValues(alpha: 0.4),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.dashboard_customize_outlined,
                      size: 36,
                      color: widget.colors.textSecondary,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      l.playerEditorEmptyCanvas,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: widget.colors.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (widget.onOpenZonesSheet != null) ...[
                      const SizedBox(height: 14),
                      FilledButton.icon(
                        key: const Key('player_editor_empty_add'),
                        onPressed: widget.onOpenZonesSheet,
                        style: FilledButton.styleFrom(
                          backgroundColor: widget.colors.elevatedHi,
                          foregroundColor: widget.colors.textPrimary,
                        ),
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: Text(l.playerEditorAddZoneAction),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        if (dragZone != null && dragStart != null && widget.dragLayout != null)
          Positioned(
            key: const ValueKey('player_editor_lifted_slot'),
            left: sceneLeft + dragStart.left + widget.dragOffset.dx,
            top: sceneTop + dragStart.top + widget.dragOffset.dy,
            width: dragStart.width,
            height: dragStart.height,
            child: IgnorePointer(
              child: Transform.scale(
                scale: 1.03,
                child: ClipRect(
                  key: const Key('player_editor_lifted_zone'),
                  child: dragZone == PlayerZone.lyricsPanel
                      ? _LiftedLyricsPlaceholder(colors: widget.colors)
                      : Stack(
                          clipBehavior: Clip.hardEdge,
                          children: [
                            Positioned(
                              left: -(sceneLeft + dragStart.left),
                              top: -dragStart.top,
                              width: sceneSize.width,
                              height:
                                  composition.availableHeight +
                                  PlayerZoneComposer.sceneBottomInset,
                              child: PlayerLayoutCanvas(
                                layout: widget.dragLayout!,
                                item: widget.item,
                                player: widget.player,
                                colors: widget.colors,
                                playback: widget.playback,
                                queueCtrl: widget.queueCtrl,
                                lyricsActive: widget.lyricsScene,
                                // Never duplicate the live PlayerLyricsField:
                                // it shares a GlobalKey and would re-fetch.
                                lyricsChild: null,
                                onLyricsToggle: widget.onLyricsTap,
                                editable: false,
                                rawPositions: true,
                                virtualContentWidth: composition.contentWidth,
                                padding: const EdgeInsets.fromLTRB(
                                  MobilePlayerBounds.contentPadding,
                                  0,
                                  MobilePlayerBounds.contentPadding,
                                  PlayerZoneComposer.sceneBottomInset,
                                ),
                              ),
                            ),
                          ],
                        ),
                ),
              ),
            ),
          ),
        if (selectedRect != null && selected != null)
          Positioned(
            key: const ValueKey('player_editor_selection_slot'),
            left: sceneLeft + selectedRect.left,
            top: sceneTop + selectedRect.top,
            width: selectedRect.width,
            height: selectedRect.height,
            child: _SelectionOverlay(
              key: const Key('player_editor_selection_frame'),
              colors: widget.colors,
              label: widget.presetLabel(selected, presetIndex),
              presetIndex: presetIndex,
              presetCount: presetCount,
              indicatorAbove: indicatorAbove,
              indicatorTopOffset: indicatorTopOffset,
              dragActive: dragZone != null,
              resizing: resizingZone == selected,
              resizeReadout:
                  resizingZone == selected && selectedContent != null
                  ? '${selectedContent.width.round()} × ${selectedContent.height.round()}'
                  : null,
              onResizeStart:
                  widget.onResizeStart != null && selectedContent != null
                  ? () => widget.onResizeStart!(selected, selectedContent)
                  : null,
              onResizeUpdate: widget.onResizeUpdate,
              onResizeEnd: widget.onResizeEnd,
              onResizeStep: widget.onResizeStep != null
                  ? (dw, dh) => widget.onResizeStep!(selected, dw, dh)
                  : null,
              onResetSize: widget.onResetSize != null
                  ? () => widget.onResetSize!(selected)
                  : null,
            ),
          ),
      ],
    );
  }
}

class _LiftedLyricsPlaceholder extends StatelessWidget {
  const _LiftedLyricsPlaceholder({required this.colors});

  final AppColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: colors.elevated.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(16),
      ),
      alignment: Alignment.center,
      child: Icon(Icons.lyrics_outlined, color: colors.textSecondary, size: 32),
    );
  }
}

class _SelectionOverlay extends StatelessWidget {
  const _SelectionOverlay({
    super.key,
    required this.colors,
    required this.label,
    required this.presetIndex,
    required this.presetCount,
    required this.indicatorAbove,
    this.indicatorTopOffset = -10,
    required this.dragActive,
    required this.resizing,
    this.resizeReadout,
    this.onResizeStart,
    this.onResizeUpdate,
    this.onResizeEnd,
    this.onResizeStep,
    this.onResetSize,
  });

  final AppColors colors;
  final String label;
  final int presetIndex;
  final int presetCount;
  final bool indicatorAbove;
  final double indicatorTopOffset;
  final bool dragActive;
  final bool resizing;
  final String? resizeReadout;
  final VoidCallback? onResizeStart;
  final ValueChanged<Offset>? onResizeUpdate;
  final void Function({bool cancelled})? onResizeEnd;
  final void Function(double dw, double dh)? onResizeStep;
  final VoidCallback? onResetSize;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final gripSize = math.min(
          _CornerGrip.size,
          math.max(28.0, math.min(constraints.maxWidth, constraints.maxHeight) * 0.6),
        );
        return Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: ExcludeSemantics(
                  child: Container(
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: resizing ? colors.textPrimary : colors.elevatedHi,
                        width: resizing ? 2.5 : 2,
                      ),
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                ),
              ),
            ),
            if (resizeReadout != null)
              Positioned(
                key: const ValueKey('player_editor_resize_readout_slot'),
                left: 0,
                right: 0,
                top: indicatorAbove ? null : -12,
                bottom: indicatorAbove ? -12 : null,
                child: IgnorePointer(
                  child: Center(
                    child: Container(
                      key: const Key('player_editor_resize_readout'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: colors.elevatedHi,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: colors.textPrimary, width: 1),
                      ),
                      child: Text(
                        resizeReadout!,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            Positioned(
              key: const ValueKey('player_editor_preset_indicator_slot'),
              left: 0,
              right: 0,
              top: indicatorAbove ? indicatorTopOffset : null,
              bottom: indicatorAbove ? null : -10,
              child: IgnorePointer(
                child: Center(
                  child: PlayerEditorPresetIndicator(
                    key: const Key('player_editor_preset_indicator'),
                    colors: colors,
                    label: label,
                    index: presetIndex,
                    count: presetCount,
                  ),
                ),
              ),
            ),
            Positioned(
              key: const ValueKey('player_editor_resize_grip_slot'),
              right: 0,
              bottom: 0,
              width: gripSize,
              height: gripSize,
              child: IgnorePointer(
                ignoring: dragActive,
                child: _CornerGrip(
                  colors: colors,
                  onResizeStart: onResizeStart,
                  onResizeUpdate: onResizeUpdate,
                  onResizeEnd: onResizeEnd,
                  onResizeStep: onResizeStep,
                  onResetSize: onResetSize,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Крестик удаления зоны. Живёт отдельным слоем выше пилюли, чтобы
/// оставаться видимым и рабочим при любом её положении.
class PlayerEditorZoneDeleteBadge extends StatelessWidget {
  const PlayerEditorZoneDeleteBadge({
    super.key,
    required this.colors,
    required this.label,
    required this.onDelete,
  });

  static const double hitSize = 48;
  static const double badgeSize = 28;

  final AppColors colors;
  final String label;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        key: const Key('player_editor_zone_delete'),
        behavior: HitTestBehavior.opaque,
        onTap: onDelete,
        child: SizedBox(
          width: hitSize,
          height: hitSize,
          child: Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              SizedBox(
                key: const Key('player_editor_zone_delete_badge'),
                width: badgeSize,
                height: badgeSize,
                child: Container(
                  decoration: BoxDecoration(
                    color: colors.elevatedHi,
                    shape: BoxShape.circle,
                    border: Border.all(color: colors.textPrimary, width: 1),
                  ),
                  child: Icon(
                    Icons.close_rounded,
                    size: 16,
                    color: colors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Интерактивный грип изменения размера у правого нижнего угла рамки.
/// Потянуть — изменить ширину (центрированно) и высоту зоны; двойной тап —
/// сбросить размер зоны к исходному.
class _CornerGrip extends StatelessWidget {
  const _CornerGrip({
    required this.colors,
    this.onResizeStart,
    this.onResizeUpdate,
    this.onResizeEnd,
    this.onResizeStep,
    this.onResetSize,
  });

  static const double size = 58;
  static const double radius = 16;

  final AppColors colors;
  final VoidCallback? onResizeStart;
  final ValueChanged<Offset>? onResizeUpdate;
  final void Function({bool cancelled})? onResizeEnd;
  final void Function(double dw, double dh)? onResizeStep;
  final VoidCallback? onResetSize;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    const step = MobilePlayerBounds.gridStep;
    return Semantics(
      label: l.playerEditorResize,
      customSemanticsActions: {
        if (onResizeStep != null) ...{
          CustomSemanticsAction(label: l.playerEditorGrowWide): () =>
              onResizeStep!(step * 2, 0),
          CustomSemanticsAction(label: l.playerEditorGrowNarrow): () =>
              onResizeStep!(-step * 2, 0),
          CustomSemanticsAction(label: l.playerEditorGrowTall): () =>
              onResizeStep!(0, step),
          CustomSemanticsAction(label: l.playerEditorGrowShort): () =>
              onResizeStep!(0, -step),
        },
        CustomSemanticsAction(label: l.playerEditorResetSize): ?onResetSize,
      },
      child: GestureDetector(
        key: const Key('player_editor_zone_corner'),
        behavior: HitTestBehavior.opaque,
        dragStartBehavior: DragStartBehavior.down,
        onPanStart: onResizeStart == null ? null : (_) => onResizeStart!(),
        onPanUpdate: onResizeUpdate == null
            ? null
            : (details) => onResizeUpdate!(details.delta),
        onPanEnd: onResizeEnd == null ? null : (_) => onResizeEnd!(),
        onPanCancel: onResizeEnd == null
            ? null
            : () => onResizeEnd!(cancelled: true),
        onDoubleTap: onResetSize,
        child: CustomPaint(
          size: const Size.square(size),
          painter: _CornerGripPainter(
            body: colors.elevatedHi,
            core: colors.textPrimary,
          ),
        ),
      ),
    );
  }
}

class _CornerGripPainter extends CustomPainter {
  const _CornerGripPainter({required this.body, required this.core});

  final Color body;
  final Color core;

  static const double _arm = 30;
  static const double _thickness = 8;
  static const double _coreWidth = 2.5;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(
      size.width - _CornerGrip.radius,
      size.height - _CornerGrip.radius,
    );
    const r = _CornerGrip.radius;
    final arm = math.min(_arm, math.max(8.0, size.shortestSide - r - 4));
    final path = Path()
      ..moveTo(center.dx + r, center.dy - arm)
      ..lineTo(center.dx + r, center.dy)
      ..arcToPoint(
        Offset(center.dx, center.dy + r),
        radius: const Radius.circular(r),
        clockwise: true,
      )
      ..lineTo(center.dx - arm, center.dy + r);
    final bodyPaint = Paint()
      ..color = body
      ..style = PaintingStyle.stroke
      ..strokeWidth = _thickness
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    final corePaint = Paint()
      ..color = core
      ..style = PaintingStyle.stroke
      ..strokeWidth = _coreWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    canvas
      ..drawPath(path, bodyPaint)
      ..drawPath(path, corePaint);
  }

  @override
  bool shouldRepaint(_CornerGripPainter oldDelegate) =>
      oldDelegate.body != body || oldDelegate.core != core;
}

/// Точки пресетов. Активная точка всегда стоит в центре, остальные
/// сдвигаются вокруг неё анимацией. Для >5 пресетов показывается окно из 5
/// ближайших точек по кольцу, чтобы ни одна точка не выходила за капсулу.
class PlayerEditorPresetIndicator extends StatelessWidget {
  const PlayerEditorPresetIndicator({
    super.key,
    required this.colors,
    required this.label,
    required this.index,
    required this.count,
  });

  static const double _width = 60;
  static const double _height = 20;
  static const double _dotSize = 6;
  static const double _activeDotSize = 10;
  static const double _step = 12;

  final AppColors colors;
  final String label;
  final int index;
  final int count;

  @override
  Widget build(BuildContext context) {
    final center = _width / 2;
    return Semantics(
      label: label,
      child: SizedBox(
        width: _width,
        height: _height,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.elevatedHi,
            borderRadius: BorderRadius.circular(_height / 2),
            border: Border.all(color: colors.textPrimary),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(_height / 2),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                for (var i = 0; i < count; i++) _buildDot(i, center),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDot(int i, double center) {
    final active = i == index;
    final int offset;
    if (count <= 5) {
      offset = (i - index).clamp(-2, 2);
    } else {
      var diff = i - index;
      final half = count / 2;
      if (diff > half) diff -= count;
      if (diff < -half) diff += count;
      offset = diff.clamp(-2, 2);
    }
    final visible = count <= 5 || _isWithinWindow(i, index, count);
    final size = active ? _activeDotSize : _dotSize;
    return AnimatedPositioned(
      key: ValueKey('player_editor_preset_dot_$i'),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      left: center + offset * _step - size / 2,
      top: (_height - size) / 2,
      width: size,
      height: size,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 180),
        opacity: visible ? 1 : 0,
        child: Container(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: active ? colors.textPrimary : colors.background,
          ),
        ),
      ),
    );
  }

  bool _isWithinWindow(int i, int current, int total) {
    var diff = (i - current).abs();
    diff = math.min(diff, total - diff);
    return diff <= 2;
  }
}

class _ZoneGridPainter extends CustomPainter {
  const _ZoneGridPainter({required this.color, required this.occupied});

  final Color color;
  final List<Rect> occupied;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (final rect in occupied) {
      canvas.clipRect(rect, clipOp: ClipOp.difference);
    }
    final paint = Paint()..color = color;
    const step = MobilePlayerBounds.gridStep;
    for (var x = step; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (var y = step; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ZoneGridPainter old) =>
      old.color != color || !listEquals(old.occupied, occupied);
}

class _ZoneGuidesPainter extends CustomPainter {
  const _ZoneGuidesPainter({
    required this.selected,
    required this.others,
    required this.contentWidth,
    required this.color,
  });

  final Rect selected;
  final List<Rect> others;
  final double contentWidth;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const threshold = MobilePlayerBounds.snapThreshold;
    final xTargets = <double>[0, contentWidth / 2, contentWidth];
    final yTargets = <double>[0];
    for (final rect in others) {
      xTargets
        ..add(rect.left)
        ..add(rect.center.dx)
        ..add(rect.right);
      yTargets
        ..add(rect.top)
        ..add(rect.center.dy)
        ..add(rect.bottom);
    }
    final paint = Paint()
      ..color = color.withValues(alpha: 0.55)
      ..strokeWidth = 1;
    for (final edge in [selected.left, selected.center.dx, selected.right]) {
      for (final target in xTargets) {
        if ((target - edge).abs() <= threshold) {
          canvas.drawLine(Offset(target, 0), Offset(target, size.height), paint);
        }
      }
    }
    for (final edge in [selected.top, selected.center.dy, selected.bottom]) {
      for (final target in yTargets) {
        if ((target - edge).abs() <= threshold) {
          canvas.drawLine(Offset(0, target), Offset(contentWidth, target), paint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_ZoneGuidesPainter old) =>
      old.selected != selected ||
      old.contentWidth != contentWidth ||
      old.color != color ||
      !listEquals(old.others, others);
}
