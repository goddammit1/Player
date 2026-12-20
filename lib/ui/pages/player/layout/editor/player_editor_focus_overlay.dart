// lib/ui/pages/player/layout/editor/player_editor_focus_overlay.dart
//
// Полноэкранный фокус-оверлей выбранной зоны в стиле референса:
// размытый фон плеера, подсказка сверху, заголовок зоны, превью с
// индивидуальным выбором каждого элемента (рамка + точки вариантов +
// угловой грип размера), свайп стиля выбранного элемента, перенос в
// свободное место внутри зоны, кнопки Remove / Resize и нижняя карточка
// добавления неприменённых кнопок (или параметров выбранного элемента).

import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';

import '../../../../../core/mobile_player/player_layout.dart';
import '../../../../../core/mobile_player/player_layout_solver.dart';
import '../../../../../core/mobile_player/player_zone_layout.dart';
import '../../../../../core/player_service_interface.dart';
import '../../../../../core/providers/global_theme_provider.dart';
import '../../../../../l10n/l10n.dart';
import '../../../../widgets/queue_sheet.dart';
import '../player_layout_canvas.dart';
import '../player_layout_playback.dart';
import 'player_editor_scene.dart';
import 'player_editor_sheets.dart';

class PlayerEditorFocusOverlay extends StatefulWidget {
  const PlayerEditorFocusOverlay({
    super.key,
    required this.zone,
    required this.zoneState,
    required this.composition,
    required this.colors,
    required this.item,
    required this.player,
    required this.playback,
    required this.queueCtrl,
    required this.lyricsScene,
    required this.snapToGrid,
    required this.canRemoveZone,
    required this.onClose,
    required this.onRemoveElement,
    required this.onAddElement,
    required this.onResizeZone,
    required this.onResetSize,
    required this.onResetElementBoxes,
    required this.onCycleElementVariant,
    required this.onSetElementStyle,
    required this.onSetElementStyles,
    required this.onMoveElement,
    required this.onResizeElementStart,
    required this.onResizeElementUpdate,
    required this.onResizeElementEnd,
    required this.elementLabel,
    required this.variantLabel,
  });

  final PlayerZone zone;
  final PlayerZoneState zoneState;
  final PlayerZoneComposition composition;
  final AppColors colors;
  final MediaItem item;
  final PlayerServiceInterface player;
  final PlayerLayoutPlayback playback;
  final QueueSheetController queueCtrl;
  final bool lyricsScene;
  final bool snapToGrid;
  final bool canRemoveZone;

  final VoidCallback onClose;
  final ValueChanged<MobilePlayerElementId> onRemoveElement;
  final ValueChanged<MobilePlayerElementId> onAddElement;
  final VoidCallback onResizeZone;
  final VoidCallback onResetSize;
  final VoidCallback onResetElementBoxes;
  final void Function(MobilePlayerElementId id, int delta)
  onCycleElementVariant;
  final void Function(MobilePlayerElementId id, ZoneElementStyle style)
  onSetElementStyle;
  final ValueChanged<Map<MobilePlayerElementId, ZoneElementStyle>>
  onSetElementStyles;
  final void Function(
    MobilePlayerElementId id,
    Rect targetLocalRect,
    Map<MobilePlayerElementId, Rect> currentLocalRects,
    MobilePlayerElementId? swapWith,
  )
  onMoveElement;
  final void Function(
    MobilePlayerElementId id,
    Map<MobilePlayerElementId, Rect> currentLocalRects,
  )
  onResizeElementStart;
  final void Function(
    MobilePlayerElementId id,
    Size newSize,
    Rect startLocalRect,
    Map<MobilePlayerElementId, Rect> currentLocalRects,
  )
  onResizeElementUpdate;
  final void Function({bool cancelled}) onResizeElementEnd;
  final String Function(MobilePlayerElementId id) elementLabel;
  final String Function(MobilePlayerElementId id, String variant) variantLabel;

  @override
  State<PlayerEditorFocusOverlay> createState() =>
      _PlayerEditorFocusOverlayState();
}

class _PlayerEditorFocusOverlayState extends State<PlayerEditorFocusOverlay> {
  MobilePlayerElementId? _selectedElement;
  double _swipeDx = 0;

  MobilePlayerElementId? _dragElement;
  Rect? _dragStartLocal;
  Offset _dragLocalOffset = Offset.zero;
  Map<MobilePlayerElementId, Rect> _dragSnapshotRects = const {};

  MobilePlayerElementId? _resizeElement;
  Rect? _resizeStartLocal;
  Offset _resizeLocalAccum = Offset.zero;
  Map<MobilePlayerElementId, Rect> _resizeSnapshotRects = const {};

  List<MobilePlayerElementId> get _activeElements {
    final ids = widget.zoneState.elementsIn(widget.zone, lyrics: widget.lyricsScene);
    if (widget.zone != PlayerZone.slider || ids.contains(MobilePlayerElementId.track)) {
      return ids;
    }
    // Keep the marker style in the draft while its track is absent.
    return ids.where((id) => id != MobilePlayerElementId.marker).toList();
  }

  @override
  void initState() {
    super.initState();
    _selectedElement = _defaultElementFor(widget.zone, _activeElements);
  }

  @override
  void didUpdateWidget(PlayerEditorFocusOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    final active = _activeElements;
    if (oldWidget.zone != widget.zone) {
      _selectedElement = _defaultElementFor(widget.zone, active);
      _clearGestures();
    } else if (_selectedElement == null && active.isNotEmpty) {
      _selectedElement = _defaultElementFor(widget.zone, active);
    } else if (_selectedElement != null && !active.contains(_selectedElement)) {
      _selectedElement = active.isEmpty ? null : active.first;
    }
  }

  void _clearGestures() {
    _dragElement = null;
    _dragStartLocal = null;
    _dragLocalOffset = Offset.zero;
    _dragSnapshotRects = const {};
    _resizeElement = null;
    _resizeStartLocal = null;
    _resizeLocalAccum = Offset.zero;
    _resizeSnapshotRects = const {};
  }

  MobilePlayerElementId? _defaultElementFor(
    PlayerZone zone,
    List<MobilePlayerElementId> active,
  ) {
    if (active.isEmpty) return null;
    final preferred = switch (zone) {
      PlayerZone.artwork => MobilePlayerElementId.artwork,
      PlayerZone.data => MobilePlayerElementId.title,
      PlayerZone.controls => MobilePlayerElementId.playPause,
      PlayerZone.slider => MobilePlayerElementId.track,
      PlayerZone.bottom => MobilePlayerElementId.repeat,
      PlayerZone.lyricsPanel => MobilePlayerElementId.lyricsPanel,
    };
    return active.contains(preferred) ? preferred : active.first;
  }

  bool get _hasElementBoxes {
    final ids = _activeElements;
    return ids.any((id) => widget.zoneState.elementBoxes.containsKey(id));
  }

  bool get _hasCustomSize =>
      widget.zoneState.sizes.containsKey(widget.zone) || _hasElementBoxes;

  Map<MobilePlayerElementId, Rect> _localElementRects(Rect content) {
    final result = <MobilePlayerElementId, Rect>{};
    for (final id in _activeElements) {
      if (id == MobilePlayerElementId.marker) continue;
      final rect = widget.composition.visualElementRect(id);
      result[id] = rect.shift(-content.topLeft);
    }
    return result;
  }

  Rect _markerLocalHitRect(Rect track) {
    final inset = MobilePlayerLayoutSolver.trackInsetForWidth(track.width);
    final working = math.max(1.0, track.width - inset * 2);
    final cx = track.left + inset + 0.36 * working;
    final cy = track.center.dy;
    return Rect.fromCenter(center: Offset(cx, cy), width: 36, height: 44);
  }

  bool _canDragElement(MobilePlayerElementId id) =>
      specFor(id).draggable &&
      widget.zone != PlayerZone.artwork &&
      widget.zone != PlayerZone.lyricsPanel;

  bool _canRemoveSelected() {
    final sel = _selectedElement;
    if (sel == null) return false;
    if (widget.zone == PlayerZone.lyricsPanel) return false;
    if (widget.zone == PlayerZone.artwork) return widget.canRemoveZone;
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final colors = widget.colors;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final scrim = dark
        ? Colors.black.withValues(alpha: 0.45)
        : colors.background.withValues(alpha: 0.72);
    final zone = widget.zone;

    final bottomCard = _buildBottomCard(context);

    return Positioned.fill(
      key: const Key('player_editor_focus_overlay'),
      child: ClipRect(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: ColoredBox(
            color: scrim,
            child: GestureDetector(
              key: const Key('player_editor_focus_backdrop'),
              behavior: HitTestBehavior.opaque,
              onTap: widget.onClose,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          l.playerEditorFocusHint,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(height: 16),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            playerEditorZoneLabel(context, zone),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontSize: 28,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {},
                          child: _buildHeroPreview(context),
                        ),
                        const SizedBox(height: 14),
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {},
                          child: _buildActionRow(context),
                        ),
                        if (bottomCard != null) ...[
                          const SizedBox(height: 14),
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {},
                            child: bottomCard,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeroPreview(BuildContext context) {
    final colors = widget.colors;
    final zone = widget.zone;
    final content = widget.composition.contentOf(zone);
    final active = _activeElements;
    final maxPreviewHeight = switch (zone) {
      PlayerZone.artwork => 200.0,
      PlayerZone.lyricsPanel => 160.0,
      _ => 220.0,
    };

    return Container(
      key: const Key('player_editor_focus_preview'),
      padding: const EdgeInsets.fromLTRB(2, 6, 2, 14),
      decoration: BoxDecoration(
        color: colors.elevated.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(24),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          const chromePad = 14.0;
          final innerMaxW = math.max(120.0, constraints.maxWidth - chromePad * 2);
          if (zone == PlayerZone.lyricsPanel) {
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: chromePad),
              child: _buildLyricsPanelPreview(colors, innerMaxW),
            );
          }
          if (content == null || active.isEmpty) {
            return SizedBox(
              height: 88,
              child: Center(
                child: Text(
                  context.l10n.playerEditorEmptyCanvas,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: colors.textSecondary, fontSize: 13),
                ),
              ),
            );
          }

          final zoneW = math.max(1.0, content.width);
          final zoneH = math.max(48.0, content.height);
          final scaleW = innerMaxW / zoneW;
          final scaleH = maxPreviewHeight / zoneH;
          final scale = math.min(1.0, math.min(scaleW, scaleH));
          final scaledW = zoneW * scale;
          final scaledH = zoneH * scale;

          final sceneWidth =
              widget.composition.contentWidth +
              MobilePlayerBounds.contentPadding * 2;
          final sceneHeight =
              widget.composition.availableHeight +
              PlayerZoneComposer.sceneBottomInset;
          final localRects = _localElementRects(content);
          final markerHit =
              zone == PlayerZone.slider &&
                  active.contains(MobilePlayerElementId.marker)
              ? _markerLocalHitRect(localRects[MobilePlayerElementId.track]!)
              : null;

          final selected = _selectedElement;
          final selectedLocal = selected == null
              ? null
              : (selected == MobilePlayerElementId.marker
                    ? markerHit
                    : localRects[selected]);

          // Во время переноса элемента рамка и индикатор едут вместе с ним.
          final flyingSel =
              _dragElement != null && _dragElement == selected && _dragStartLocal != null
              ? _dragStartLocal!.shift(_dragLocalOffset)
              : null;
          final displaySelLocal = flyingSel ?? selectedLocal;

          final hidden = <MobilePlayerElementId>{?_dragElement};
          final sliceBleedBottom = widget.zone == PlayerZone.slider ? 8.0 : 0.0;
          final sliceHeight = zoneH + sliceBleedBottom;
          final scaledSliceH = sliceHeight * scale;

          Widget elementCanvasSlice(Set<MobilePlayerElementId> sliceHidden) =>
              IgnorePointer(
                child: SizedBox(
                  width: scaledW,
                  height: scaledSliceH,
                  child: ClipRect(
                    child: FittedBox(
                      fit: BoxFit.fill,
                      alignment: Alignment.topLeft,
                      child: SizedBox(
                        width: zoneW,
                        height: sliceHeight,
                        child: Stack(
                          clipBehavior: Clip.hardEdge,
                          children: [
                            Positioned(
                              left:
                                  -(MobilePlayerBounds.contentPadding +
                                      content.left),
                              top: -content.top,
                              width: sceneWidth,
                              height: sceneHeight,
                              child: PlayerLayoutCanvas(
                                layout: widget.composition.layout,
                                item: widget.item,
                                player: widget.player,
                                colors: colors,
                                playback: widget.playback,
                                queueCtrl: widget.queueCtrl,
                                lyricsActive: widget.lyricsScene,
                                lyricsChild: null,
                                onLyricsToggle: () {},
                                editable: false,
                                rawPositions: true,
                                hiddenElements: sliceHidden,
                                virtualContentWidth:
                                    widget.composition.contentWidth,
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
              );

          Rect scaleRect(Rect r) => Rect.fromLTWH(
            r.left * scale,
            r.top * scale,
            r.width * scale,
            r.height * scale,
          );

          final scaledSel = displaySelLocal == null
              ? null
              : scaleRect(displaySelLocal);
          final selectedResizable =
              selected != null &&
              specFor(selected).resizable &&
              widget.zone != PlayerZone.artwork &&
              widget.zone != PlayerZone.lyricsPanel;
          final allZoneIds = active.toSet();

          return Center(
            child: SizedBox(
              width: scaledW + chromePad * 2,
              height: scaledH + chromePad * 2,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    key: const ValueKey('player_editor_focus_canvas_slot'),
                    left: chromePad,
                    top: chromePad,
                    width: scaledW,
                    height: scaledSliceH,
                    child: elementCanvasSlice(hidden),
                  ),
                  if (_dragElement != null && _dragStartLocal != null)
                    Positioned.fromRect(
                      key: const ValueKey('player_editor_focus_drag_placeholder'),
                      rect: scaleRect(_dragStartLocal!).shift(
                        const Offset(chromePad, chromePad),
                      ),
                      child: IgnorePointer(
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: colors.outline.withValues(alpha: 0.6),
                              width: 1.5,
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (_dragElement != null && _dragStartLocal != null)
                    Positioned.fromRect(
                      key: const ValueKey('player_editor_focus_drag_ghost'),
                      rect: scaleRect(
                        _dragStartLocal!.shift(_dragLocalOffset),
                      ).shift(const Offset(chromePad, chromePad)),
                      child: IgnorePointer(
                        child: Transform.scale(
                          scale: 1.05,
                          child: ClipRect(
                            child: Stack(
                              clipBehavior: Clip.hardEdge,
                              children: [
                                Positioned(
                                  left: -_dragStartLocal!.left * scale,
                                  top: -_dragStartLocal!.top * scale,
                                  width: scaledW,
                                  height: scaledSliceH,
                                  child: elementCanvasSlice(
                                    allZoneIds.difference({_dragElement!}),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  // Интерактивные области всех элементов зоны (кроме marker, он сверху).
                  for (final id in active)
                    if (id != MobilePlayerElementId.marker)
                      if (localRects[id] case final local?)
                        Positioned.fromRect(
                          key: ValueKey('player_editor_focus_slot_${id.id}'),
                          rect: scaleRect(local).shift(
                            const Offset(chromePad, chromePad),
                          ),
                          child: _buildElementHitTarget(
                            id: id,
                            localRect: local,
                            scale: scale,
                            content: content,
                            localRects: localRects,
                          ),
                        ),
                  if (markerHit != null)
                    Positioned.fromRect(
                      key: const ValueKey('player_editor_focus_marker_slot'),
                      rect: scaleRect(markerHit).shift(
                        const Offset(chromePad, chromePad),
                      ),
                      child: _buildElementHitTarget(
                        id: MobilePlayerElementId.marker,
                        localRect: markerHit,
                        scale: scale,
                        content: content,
                        localRects: localRects,
                      ),
                    ),
                  if (selected != null &&
                      displaySelLocal != null &&
                      scaledSel != null)
                    _buildElementSelectionChrome(
                      id: selected,
                      scaledRect: scaledSel.shift(
                        const Offset(chromePad, chromePad),
                      ),
                      localRect: displaySelLocal,
                    ),
                  if (selected != null &&
                      displaySelLocal != null &&
                      scaledSel != null &&
                      selectedResizable)
                    Positioned(
                      key: const ValueKey('player_editor_focus_corner_slot'),
                      left: chromePad + scaledSel.right - 22,
                      top: chromePad + scaledSel.bottom - 22,
                      width: 36,
                      height: 36,
                      child: GestureDetector(
                        key: const Key('player_editor_focus_element_corner'),
                        behavior: HitTestBehavior.opaque,
                        dragStartBehavior: DragStartBehavior.down,
                        onPanStart: (_) {
                          final snapshot = Map<MobilePlayerElementId, Rect>.of(
                            localRects,
                          );
                          setState(() {
                            _resizeElement = selected;
                            _resizeStartLocal = displaySelLocal;
                            _resizeLocalAccum = Offset.zero;
                            _resizeSnapshotRects = snapshot;
                          });
                          widget.onResizeElementStart(selected, snapshot);
                        },
                        onPanUpdate: (d) {
                          final start = _resizeStartLocal;
                          if (start == null) return;
                          _resizeLocalAccum += d.delta / scale;
                          final rawW = start.width + _resizeLocalAccum.dx;
                          final rawH = start.height + _resizeLocalAccum.dy;
                          widget.onResizeElementUpdate(
                            selected,
                            Size(rawW, rawH),
                            start,
                            _resizeSnapshotRects,
                          );
                        },
                        onPanEnd: (_) {
                          setState(() {
                            _resizeElement = null;
                            _resizeStartLocal = null;
                            _resizeLocalAccum = Offset.zero;
                            _resizeSnapshotRects = const {};
                          });
                          widget.onResizeElementEnd();
                        },
                        onPanCancel: () {
                          setState(() {
                            _resizeElement = null;
                            _resizeStartLocal = null;
                            _resizeLocalAccum = Offset.zero;
                            _resizeSnapshotRects = const {};
                          });
                          widget.onResizeElementEnd(cancelled: true);
                        },
                        onDoubleTap: widget.onResetElementBoxes,
                        child: CustomPaint(
                          size: const Size.square(36),
                          painter: _MiniCornerGripPainter(
                            body: colors.textPrimary,
                            outline: colors.background,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildLyricsPanelPreview(AppColors colors, double maxWidth) {
    const id = MobilePlayerElementId.lyricsPanel;
    final variants = PlayerZoneComposer.swipeVariantsFor(id);
    final current = widget.zoneState
        .effectiveStyle(PlayerZone.lyricsPanel, id, lyrics: true)
        .variant;
    final index = math.max(0, variants.indexOf(current));
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth, minHeight: 100),
        child: GestureDetector(
          key: const Key('player_editor_focus_el_lyrics_panel'),
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (_) => _swipeDx = 0,
          onHorizontalDragUpdate: (d) => _swipeDx += d.delta.dx,
          onHorizontalDragEnd: (d) {
            final delta = _swipeDx != 0 ? _swipeDx : (d.primaryVelocity ?? 0);
            _swipeDx = 0;
            if (delta != 0) {
              widget.onCycleElementVariant(id, delta < 0 ? 1 : -1);
            }
          },
          onHorizontalDragCancel: () => _swipeDx = 0,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: colors.elevatedHi, width: 2),
                ),
                child: _buildSampleLyricsPreview(colors),
              ),
              Positioned(
                bottom: -10,
                child: PlayerEditorPresetIndicator(
                  key: const Key('player_editor_focus_element_indicator'),
                  colors: colors,
                  label: widget.variantLabel(id, current),
                  index: index,
                  count: variants.length,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildElementHitTarget({
    required MobilePlayerElementId id,
    required Rect localRect,
    required double scale,
    required Rect content,
    required Map<MobilePlayerElementId, Rect> localRects,
  }) {
    final canDrag = _canDragElement(id);
    return Semantics(
      button: true,
      selected: _selectedElement == id,
      label: widget.elementLabel(id),
      child: GestureDetector(
        key: ValueKey('player_editor_focus_el_${id.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _selectedElement = id),
        onHorizontalDragStart: (_) {
          _swipeDx = 0;
          if (_selectedElement != id) setState(() => _selectedElement = id);
        },
        onHorizontalDragUpdate: (d) => _swipeDx += d.delta.dx,
        onHorizontalDragEnd: (d) {
          final delta = _swipeDx != 0 ? _swipeDx : (d.primaryVelocity ?? 0);
          _swipeDx = 0;
          if (delta != 0) {
            widget.onCycleElementVariant(id, delta < 0 ? 1 : -1);
          }
        },
        onHorizontalDragCancel: () => _swipeDx = 0,
        onLongPressStart: canDrag
            ? (_) {
                setState(() {
                  _selectedElement = id;
                  _dragElement = id;
                  _dragStartLocal = localRect;
                  _dragLocalOffset = Offset.zero;
                  _dragSnapshotRects = Map.of(localRects);
                });
              }
            : null,
        onLongPressMoveUpdate: canDrag
            ? (d) {
                setState(() {
                  _dragLocalOffset = d.offsetFromOrigin / scale;
                });
              }
            : null,
        onLongPressEnd: canDrag
            ? (_) => _finishElementDrag(content)
            : null,
        onLongPressCancel: canDrag
            ? () => _finishElementDrag(content, cancelled: true)
            : null,
        child: const SizedBox.expand(),
      ),
    );
  }

  void _finishElementDrag(Rect content, {bool cancelled = false}) {
    final id = _dragElement;
    final start = _dragStartLocal;
    final snapshot = _dragSnapshotRects;
    final offset = _dragLocalOffset;
    setState(() {
      _dragElement = null;
      _dragStartLocal = null;
      _dragLocalOffset = Offset.zero;
      _dragSnapshotRects = const {};
    });
    if (cancelled || id == null || start == null || offset.distance < 4) return;

    final rawTarget = start.shift(offset);
    final zoneW = content.width;
    final zoneH = content.height;
    double snap(double v) => widget.snapToGrid
        ? (v / MobilePlayerBounds.gridStep).round() *
              MobilePlayerBounds.gridStep
        : v;
    final targetLeft = snap(rawTarget.left)
        .clamp(0.0, math.max(0.0, zoneW - start.width))
        .toDouble();
    final targetTop = snap(rawTarget.top)
        .clamp(0.0, math.max(0.0, zoneH + 64 - start.height))
        .toDouble();
    final targetRect = Rect.fromLTWH(
      targetLeft,
      targetTop,
      start.width,
      start.height,
    );

    MobilePlayerElementId? swapWith;
    final center = rawTarget.center;
    for (final entry in snapshot.entries) {
      if (entry.key == id) continue;
      if (entry.value.contains(center)) {
        swapWith = entry.key;
        break;
      }
    }
    widget.onMoveElement(id, targetRect, snapshot, swapWith);
  }

  Widget _buildElementSelectionChrome({
    required MobilePlayerElementId id,
    required Rect scaledRect,
    required Rect localRect,
  }) {
    final colors = widget.colors;
    final style = widget.zoneState.effectiveStyle(
      widget.zone,
      id,
      lyrics: widget.lyricsScene,
    );
    final variants = PlayerZoneComposer.swipeVariantsFor(id);
    final variantIndex = math.max(0, variants.indexOf(style.variant));
    final resizing = _resizeElement == id;
    final hasTextRows =
        widget.zone == PlayerZone.data || widget.zone == PlayerZone.slider;
    final indicatorAbove = hasTextRows
        ? localRect.center.dy <=
              widget.composition.contentOf(widget.zone)!.height / 2
        : scaledRect.width < 104;
    final indicatorOffset = hasTextRows ? -17.0 : -11.0;
    final borderRadius = widget.zone == PlayerZone.controls ||
            widget.zone == PlayerZone.bottom
        ? BorderRadius.circular(math.min(scaledRect.height / 2, 28))
        : BorderRadius.circular(12);

    return Positioned(
      key: const ValueKey('player_editor_focus_chrome_slot'),
      left: scaledRect.left - 3,
      top: scaledRect.top - 3,
      width: scaledRect.width + 6,
      height: scaledRect.height + 6,
      child: IgnorePointer(
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: Container(
                key: const Key('player_editor_focus_element_frame'),
                decoration: BoxDecoration(
                  borderRadius: borderRadius,
                  border: Border.all(
                    color: resizing ? colors.textPrimary : colors.elevatedHi,
                    width: resizing ? 2.5 : 2,
                  ),
                ),
              ),
            ),
            if (resizing)
              Positioned(
                left: -20,
                right: -20,
                top: indicatorAbove ? -34 : -22,
                child: Center(
                  child: Container(
                    key: const Key('player_editor_element_resize_readout'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: colors.elevatedHi,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: colors.textPrimary, width: 1),
                    ),
                    child: Text(
                      '${localRect.width.round()} × ${localRect.height.round()}',
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ),
            if (variants.length > 1)
              Positioned(
                left: -28,
                right: -28,
                top: indicatorAbove ? indicatorOffset : null,
                bottom: indicatorAbove ? null : indicatorOffset,
                child: Center(
                  child: PlayerEditorPresetIndicator(
                    key: const Key('player_editor_focus_element_indicator'),
                    colors: colors,
                    label: widget.variantLabel(id, style.variant),
                    index: variantIndex,
                    count: variants.length,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildSampleLyricsPreview(AppColors colors) {
    final compact =
        widget.zoneState
            .effectiveStyle(
              PlayerZone.lyricsPanel,
              MobilePlayerElementId.lyricsPanel,
              lyrics: true,
            )
            .variant ==
        PlayerElementVariants.lyricsPanelCompact;
    final primarySize = compact ? 15.0 : 18.0;
    final secondarySize = compact ? 12.0 : 14.0;
    return SizedBox(
      width: double.infinity,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: compact
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.start,
        children: [
          Text(
            widget.item.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colors.textSecondary.withValues(alpha: 0.55),
              fontSize: secondarySize,
            ),
          ),
          SizedBox(height: compact ? 4 : 8),
          Text(
            widget.item.artist ?? widget.item.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: primarySize,
              fontWeight: FontWeight.w700,
            ),
          ),
          SizedBox(height: compact ? 4 : 8),
          Text(
            '♪  ♪  ♪',
            maxLines: 1,
            style: TextStyle(
              color: colors.textSecondary.withValues(alpha: 0.45),
              fontSize: secondarySize,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionRow(BuildContext context) {
    final l = context.l10n;
    final colors = widget.colors;
    final canRemove = _canRemoveSelected();
    final removeBg = Color.lerp(
      colors.elevated,
      const Color(0xFFB71C1C),
      canRemove ? 0.42 : 0.15,
    )!;

    return Row(
      children: [
        Expanded(
          child: Semantics(
            button: true,
            enabled: canRemove,
            label: l.playerEditorRemove,
            child: Opacity(
              opacity: canRemove ? 1 : 0.45,
              child: Material(
                color: removeBg,
                borderRadius: BorderRadius.circular(28),
                child: InkWell(
                  key: const Key('player_editor_focus_remove'),
                  borderRadius: BorderRadius.circular(28),
                  onTap: canRemove && _selectedElement != null
                      ? () => widget.onRemoveElement(_selectedElement!)
                      : null,
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 50),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.close_rounded,
                          size: 20,
                          color: colors.textPrimary,
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              l.playerEditorRemove,
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontSize: 15,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Semantics(
            button: true,
            label: l.playerEditorResize,
            child: Material(
              color: colors.elevated,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(28),
                side: BorderSide(color: colors.elevatedHi, width: 1.5),
              ),
              child: InkWell(
                key: const Key('player_editor_focus_resize'),
                borderRadius: BorderRadius.circular(28),
                onTap: widget.onResizeZone,
                child: Container(
                  constraints: const BoxConstraints(minHeight: 50),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.crop_free_rounded,
                        size: 20,
                        color: colors.textPrimary,
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            l.playerEditorResize,
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontSize: 15,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget? _buildBottomCard(BuildContext context) {
    final l = context.l10n;
    final colors = widget.colors;
    final sections = <Widget>[];
    final available = widget.zoneState.availableElementsFor(
      widget.zone,
      lyrics: widget.lyricsScene,
    );

    if (widget.zone == PlayerZone.controls ||
        widget.zone == PlayerZone.bottom) {
      sections.add(
        _buildAddGrid(
          title: l.playerEditorAddNewButtons,
          emptyText: l.playerEditorAllButtonsAdded,
          items: available,
        ),
      );
    } else if (widget.zone == PlayerZone.data) {
      final sel = _selectedElement;
      if (available.isNotEmpty) {
        sections.add(
          _buildAddGrid(
            title: l.playerEditorAddElements,
            emptyText: null,
            items: available,
          ),
        );
      }
      if (sel == MobilePlayerElementId.title) {
        final title = widget.zoneState.effectiveStyle(
          PlayerZone.data,
          MobilePlayerElementId.title,
          lyrics: widget.lyricsScene,
        );
        final align = title.align ?? PlayerElementVariants.alignCenter;
        final overflow =
            title.overflow ?? PlayerElementVariants.overflowEllipsis;
        final autoHeight =
            !widget.zoneState.sizes.containsKey(PlayerZone.data) &&
            title.autoHeight;
        sections.add(
          _optionSection(
            title: l.playerEditorAlign,
            items: [
              _OptionItem(
                key: const Key('player_editor_opt_align_left'),
                label: l.layoutAlignLeft,
                icon: Icons.format_align_left_rounded,
                selected: align == PlayerElementVariants.alignLeft,
                onTap: () => widget.onSetElementStyle(
                  MobilePlayerElementId.title,
                  title.copyWith(align: PlayerElementVariants.alignLeft),
                ),
              ),
              _OptionItem(
                key: const Key('player_editor_opt_align_center'),
                label: l.layoutAlignCenter,
                icon: Icons.format_align_center_rounded,
                selected: align == PlayerElementVariants.alignCenter,
                onTap: () => widget.onSetElementStyle(
                  MobilePlayerElementId.title,
                  title.copyWith(align: PlayerElementVariants.alignCenter),
                ),
              ),
              _OptionItem(
                key: const Key('player_editor_opt_align_right'),
                label: l.layoutAlignRight,
                icon: Icons.format_align_right_rounded,
                selected: align == PlayerElementVariants.alignRight,
                onTap: () => widget.onSetElementStyle(
                  MobilePlayerElementId.title,
                  title.copyWith(align: PlayerElementVariants.alignRight),
                ),
              ),
            ],
          ),
        );
        if (title.variant != PlayerElementVariants.titleTwoLines) {
          sections.add(
            _optionSection(
              title: l.playerEditorOverflow,
              items: [
                _OptionItem(
                  key: const Key('player_editor_opt_overflow_scroll'),
                  label: l.layoutOverflowScroll,
                  icon: Icons.swap_horiz_rounded,
                  selected: overflow == PlayerElementVariants.overflowScroll,
                  onTap: () => widget.onSetElementStyle(
                    MobilePlayerElementId.title,
                    title.copyWith(
                      overflow: PlayerElementVariants.overflowScroll,
                    ),
                  ),
                ),
                _OptionItem(
                  key: const Key('player_editor_opt_overflow_ellipsis'),
                  label: l.layoutOverflowEllipsis,
                  icon: Icons.more_horiz_rounded,
                  selected: overflow == PlayerElementVariants.overflowEllipsis,
                  onTap: () => widget.onSetElementStyle(
                    MobilePlayerElementId.title,
                    title.copyWith(
                      overflow: PlayerElementVariants.overflowEllipsis,
                    ),
                  ),
                ),
              ],
            ),
          );
        }
        if (!widget.lyricsScene) {
          sections.add(
            _optionSection(
              title: l.playerEditorAutoHeight,
              items: [
                _OptionItem(
                  key: const Key('player_editor_opt_height_auto'),
                  label: l.playerEditorAutoHeight,
                  icon: Icons.unfold_more_rounded,
                  selected: autoHeight,
                  onTap: () {
                    widget.onResetSize();
                    widget.onSetElementStyle(
                      MobilePlayerElementId.title,
                      title.copyWith(autoHeight: true),
                    );
                  },
                ),
                _OptionItem(
                  key: const Key('player_editor_opt_height_fixed'),
                  label: l.playerEditorFixedHeight,
                  icon: Icons.height_rounded,
                  selected: !autoHeight,
                  onTap: () => widget.onSetElementStyle(
                    MobilePlayerElementId.title,
                    title.copyWith(autoHeight: false),
                  ),
                ),
              ],
            ),
          );
        }
      } else if (sel == MobilePlayerElementId.artist) {
        final artist = widget.zoneState.effectiveStyle(
          PlayerZone.data,
          MobilePlayerElementId.artist,
          lyrics: widget.lyricsScene,
        );
        final align = artist.align ?? PlayerElementVariants.alignCenter;
        sections.add(
          _optionSection(
            title: l.playerEditorAlign,
            items: [
              _OptionItem(
                key: const Key('player_editor_opt_align_left'),
                label: l.layoutAlignLeft,
                icon: Icons.format_align_left_rounded,
                selected: align == PlayerElementVariants.alignLeft,
                onTap: () => widget.onSetElementStyle(
                  MobilePlayerElementId.artist,
                  artist.copyWith(align: PlayerElementVariants.alignLeft),
                ),
              ),
              _OptionItem(
                key: const Key('player_editor_opt_align_center'),
                label: l.layoutAlignCenter,
                icon: Icons.format_align_center_rounded,
                selected: align == PlayerElementVariants.alignCenter,
                onTap: () => widget.onSetElementStyle(
                  MobilePlayerElementId.artist,
                  artist.copyWith(align: PlayerElementVariants.alignCenter),
                ),
              ),
              _OptionItem(
                key: const Key('player_editor_opt_align_right'),
                label: l.layoutAlignRight,
                icon: Icons.format_align_right_rounded,
                selected: align == PlayerElementVariants.alignRight,
                onTap: () => widget.onSetElementStyle(
                  MobilePlayerElementId.artist,
                  artist.copyWith(align: PlayerElementVariants.alignRight),
                ),
              ),
            ],
          ),
        );
      }
    } else if (widget.zone == PlayerZone.slider) {
      final active = _activeElements;
      if (!active.contains(MobilePlayerElementId.track)) {
        available.remove(MobilePlayerElementId.marker);
      }
      if (active.isNotEmpty) {
        sections.add(
          _optionSection(
            title: l.playerEditorZoneSlider,
            items: [
              for (final id in active)
                _OptionItem(
                  key: ValueKey('player_editor_select_el_${id.id}'),
                  label: widget.elementLabel(id),
                  icon: _elementIcon(id),
                  selected: _selectedElement == id,
                  onTap: () => setState(() => _selectedElement = id),
                ),
            ],
          ),
        );
      }
      if (_selectedElement == MobilePlayerElementId.remaining) {
        final remaining = widget.zoneState.effectiveStyle(
          PlayerZone.slider,
          MobilePlayerElementId.remaining,
          lyrics: widget.lyricsScene,
        );
        final timeMode =
            remaining.timeMode ??
            (remaining.variant == PlayerElementVariants.timeRemaining
                ? PlayerElementVariants.timeRemaining
                : PlayerElementVariants.timeDuration);
        sections.add(
          _optionSection(
            title: l.playerEditorTimeMode,
            items: [
              _OptionItem(
                key: const Key('player_editor_opt_time_mode_duration'),
                label: l.layoutTimeDuration,
                icon: Icons.timelapse_rounded,
                selected: timeMode == PlayerElementVariants.timeDuration,
                onTap: () => widget.onSetElementStyle(
                  MobilePlayerElementId.remaining,
                  remaining.copyWith(
                    variant: remaining.variant == PlayerElementVariants.timePill
                        ? PlayerElementVariants.timePill
                        : PlayerElementVariants.timeDuration,
                    timeMode: PlayerElementVariants.timeDuration,
                  ),
                ),
              ),
              _OptionItem(
                key: const Key('player_editor_opt_time_mode_remaining'),
                label: l.layoutTimeRemaining,
                icon: Icons.hourglass_bottom_rounded,
                selected: timeMode == PlayerElementVariants.timeRemaining,
                onTap: () => widget.onSetElementStyle(
                  MobilePlayerElementId.remaining,
                  remaining.copyWith(
                    variant: remaining.variant == PlayerElementVariants.timePill
                        ? PlayerElementVariants.timePill
                        : PlayerElementVariants.timeRemaining,
                    timeMode: PlayerElementVariants.timeRemaining,
                  ),
                ),
              ),
            ],
          ),
        );
      }
      if (available.isNotEmpty) {
        sections.add(
          _buildAddGrid(
            title: l.playerEditorAddElements,
            emptyText: null,
            items: available,
          ),
        );
      }
    }

    if (sections.isEmpty && !_hasCustomSize) return null;

    return Container(
      key: const Key('player_editor_focus_options'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.elevated.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_hasCustomSize)
            Padding(
              padding: EdgeInsets.only(bottom: sections.isEmpty ? 0 : 12),
              child: Align(
                alignment: Alignment.centerRight,
                child: Material(
                  color: colors.background.withValues(alpha: 0.55),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                    side: BorderSide(color: colors.outline, width: 1),
                  ),
                  child: InkWell(
                    key: const Key('player_editor_focus_reset_size'),
                    borderRadius: BorderRadius.circular(20),
                    onTap: widget.onResetSize,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.aspect_ratio_rounded,
                            size: 16,
                            color: colors.textPrimary,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                l.playerEditorResetSize,
                                style: TextStyle(
                                  color: colors.textPrimary,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          for (var i = 0; i < sections.length; i++) ...[
            if (i > 0) const SizedBox(height: 14),
            sections[i],
          ],
        ],
      ),
    );
  }

  Widget _buildAddGrid({
    required String title,
    required String? emptyText,
    required List<MobilePlayerElementId> items,
  }) {
    final colors = widget.colors;
    if (items.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w500,
            ),
          ),
          if (emptyText != null) ...[
            const SizedBox(height: 10),
            Text(
              emptyText,
              style: TextStyle(color: colors.textSecondary, fontSize: 13),
            ),
          ],
        ],
      );
    }
    return _optionSection(
      title: title,
      items: [
        for (final id in items)
          _OptionItem(
            key: ValueKey('player_editor_add_el_${id.id}'),
            label: widget.elementLabel(id),
            icon: _elementIcon(id),
            selected: false,
            onTap: () {
              widget.onAddElement(id);
              setState(() => _selectedElement = id);
            },
          ),
      ],
    );
  }

  Widget _optionSection({
    required String title,
    required List<_OptionItem> items,
  }) {
    final colors = widget.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 16,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            const spacing = 8.0;
            final scale = MediaQuery.textScalerOf(context).scale(13) / 13;
            final twoColumns = constraints.maxWidth >= 240 * scale;
            final cellWidth = twoColumns
                ? (constraints.maxWidth - spacing) / 2
                : constraints.maxWidth;
            return Wrap(
              spacing: spacing,
              runSpacing: spacing,
              children: [
                for (final item in items)
                  SizedBox(
                    width: cellWidth,
                    child: _OptionPill(item: item, colors: colors),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

IconData _elementIcon(MobilePlayerElementId id) => switch (id) {
  MobilePlayerElementId.artwork => Icons.image_outlined,
  MobilePlayerElementId.title => Icons.title_rounded,
  MobilePlayerElementId.artist => Icons.person_outline_rounded,
  MobilePlayerElementId.previous => Icons.skip_previous_rounded,
  MobilePlayerElementId.playPause => Icons.play_arrow_rounded,
  MobilePlayerElementId.next => Icons.skip_next_rounded,
  MobilePlayerElementId.repeat => Icons.repeat_rounded,
  MobilePlayerElementId.lyrics => Icons.format_quote_rounded,
  MobilePlayerElementId.queue => Icons.queue_music_rounded,
  MobilePlayerElementId.more => Icons.more_horiz_rounded,
  MobilePlayerElementId.track => Icons.linear_scale_rounded,
  MobilePlayerElementId.marker => Icons.radio_button_checked_rounded,
  MobilePlayerElementId.elapsed => Icons.schedule_rounded,
  MobilePlayerElementId.remaining => Icons.hourglass_bottom_rounded,
  MobilePlayerElementId.lyricsPanel => Icons.lyrics_outlined,
  MobilePlayerElementId.shuffle => Icons.shuffle_rounded,
  MobilePlayerElementId.sleepTimer => Icons.bedtime_outlined,
  MobilePlayerElementId.details => Icons.info_outline_rounded,
  MobilePlayerElementId.addToPlaylist => Icons.playlist_add_rounded,
  MobilePlayerElementId.editLyrics => Icons.edit_outlined,
  MobilePlayerElementId.download => Icons.download_rounded,
};

class _MiniCornerGripPainter extends CustomPainter {
  const _MiniCornerGripPainter({required this.body, required this.outline});

  final Color body;
  final Color outline;

  @override
  void paint(Canvas canvas, Size size) {
    final endX = size.width - 6;
    final endY = size.height - 6;
    const arm = 12.0;
    const r = 7.0;
    final path = Path()
      ..moveTo(endX, endY - arm)
      ..lineTo(endX, endY - r)
      ..arcToPoint(
        Offset(endX - r, endY),
        radius: const Radius.circular(r),
        clockwise: true,
      )
      ..lineTo(endX - arm, endY);
    final outlinePaint = Paint()
      ..color = outline
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final bodyPaint = Paint()
      ..color = body
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas
      ..drawPath(path, outlinePaint)
      ..drawPath(path, bodyPaint);
  }

  @override
  bool shouldRepaint(_MiniCornerGripPainter oldDelegate) =>
      oldDelegate.body != body || oldDelegate.outline != outline;
}

class _OptionItem {
  const _OptionItem({
    required this.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final Key key;
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
}

class _OptionPill extends StatelessWidget {
  const _OptionPill({required this.item, required this.colors});

  final _OptionItem item;
  final AppColors colors;

  @override
  Widget build(BuildContext context) {
    final selected = item.selected;
    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      child: Material(
        color: selected
            ? colors.elevatedHi
            : colors.background.withValues(alpha: 0.45),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(26),
          side: BorderSide(
            color: selected
                ? colors.textPrimary
                : colors.outline.withValues(alpha: 0.35),
            width: selected ? 1.5 : 1,
          ),
        ),
        child: InkWell(
          key: item.key,
          borderRadius: BorderRadius.circular(26),
          onTap: item.onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(item.icon, size: 18, color: colors.textPrimary),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    item.label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 13,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
