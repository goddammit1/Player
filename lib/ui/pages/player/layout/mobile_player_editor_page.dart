// lib/ui/pages/player/layout/mobile_player_editor_page.dart
//
// Поэлементный редактор раскладки мобильного плеера.
//
// Черновик живёт в состоянии страницы: «Отмена» просто закрывает её,
// «Применить» пишет черновик одной операцией через провайдер. Ошибка
// записи оставляет черновик на месте для повтора.
//
// Перетаскивание и ручное изменение размера привязаны к сетке.
// Холст показывает позицию жеста до проверки и записи в черновик.

import 'dart:math' as math;

import 'package:audio_service/audio_service.dart'
    show AudioProcessingState, MediaItem, PlaybackState;
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart' show LoopMode;

import '../../../../core/artwork_image_provider.dart';
import '../../../../core/lyrics/lyrics_providers.dart';
import '../../../../core/mobile_player/player_layout.dart';
import '../../../../core/mobile_player/player_layout_library.dart';
import '../../../../core/mobile_player/player_layout_metrics.dart';
import '../../../../core/mobile_player/player_layout_solver.dart';
import '../../../../core/player_service_interface.dart';
import '../../../../core/providers.dart';
import '../../../../core/providers/mobile_player_layout_provider.dart';
import '../../../../l10n/l10n.dart';
import '../../../l10n/display_text.dart';
import '../../../widgets/queue_sheet.dart';
import '../../../widgets/snack.dart';
import '../../player_page.dart';
import '../player_background.dart';
import '../player_lyrics_panel.dart';
import 'player_layout_canvas.dart';
import 'player_layout_elements.dart';
import 'player_layout_playback.dart';
import 'player_layout_reference.dart';
import 'scroll_rail.dart';

const _kSamplePosition = Duration(seconds: 49);
const _kSampleDuration = Duration(minutes: 2, seconds: 15);

const MediaItem _kSampleItem = MediaItem(
  id: 'layout-sample',
  title: 'Midnight in the City (Extended Mix)',
  artist: 'The Paper Lights',
  album: 'Sample',
  duration: _kSampleDuration,
);

enum _PreviewMode { paused, playing, loading, seeking }

enum _PlacementIssue { overlap, outside }

enum _AlignAxis { horizontal, vertical }

enum _AlignEdge { start, center, end }

enum _ConfigAction { saveAsNew, rename, delete, reset }

class MobilePlayerEditorPage extends ConsumerStatefulWidget {
  const MobilePlayerEditorPage({
    super.key,
    required this.initialLayout,
    this.initialConfigId,
    this.previewItem,
  });

  final MobilePlayerLayout initialLayout;

  /// Какой сохранённый конфиг открыть выбранным. `null` — активный
  /// конфиг провайдера.
  final String? initialConfigId;

  /// Для тестов и превью без запущенного плеера.
  final MediaItem? previewItem;

  @override
  ConsumerState<MobilePlayerEditorPage> createState() =>
      MobilePlayerEditorPageState();
}

class MobilePlayerEditorPageState extends ConsumerState<MobilePlayerEditorPage>
    with TickerProviderStateMixin {
  late MobilePlayerLayout _normalDraft;
  final _defaultLyricsDraft = MobilePlayerLayoutTemplates.lyrics();
  MobilePlayerLayout? _lyricsDraft;
  bool _editLyrics = false;
  MobilePlayerLayout get _draft =>
      _editLyrics ? (_lyricsDraft ?? _defaultLyricsDraft) : _normalDraft;
  set _draft(MobilePlayerLayout layout) {
    if (_editLyrics) {
      _lyricsDraft = sameLayoutGeometry(layout, _defaultLyricsDraft)
          ? null
          : layout;
    } else {
      _normalDraft = layout;
    }
  }

  bool get _usesReference =>
      _placementPreview == null &&
      (_editLyrics
          ? _lyricsDraft == null
          : !usesCustomGridLayout(_normalDraft));
  late MobilePlayerLayout _gestureBase;
  late final QueueSheetController _queueCtrl;
  final ValueNotifier<double?> _previewFraction = ValueNotifier<double?>(null);
  final ScrollController _canvasScroll = ScrollController();
  final ValueNotifier<int> _canvasMetrics = ValueNotifier<int>(0);
  final _undoByMode = [<MobilePlayerLayout>[], <MobilePlayerLayout>[]];
  final _redoByMode = [<MobilePlayerLayout>[], <MobilePlayerLayout>[]];
  List<MobilePlayerLayout> get _undo => _undoByMode[_editLyrics ? 1 : 0];
  List<MobilePlayerLayout> get _redo => _redoByMode[_editLyrics ? 1 : 0];
  final _referenceKey = GlobalKey();
  final _referenceSlots = {
    for (final id in MobilePlayerElementId.values) id: GlobalKey(),
  };
  Map<MobilePlayerElementId, Rect> _referenceFrames = const {};
  (double, double, double, double)? _referenceDimensions;

  Set<MobilePlayerElementId> _selection = {MobilePlayerElementId.artwork};
  MobilePlayerElementId _primary = MobilePlayerElementId.artwork;
  Set<MobilePlayerElementId> _invalid = const {};
  MobilePlayerElementId? _gestureId;
  MobilePlayerLayout? _placementPreview;
  _PlacementIssue? _placementIssue;
  late String _selectedConfigId;
  bool _preview = false;
  bool _saving = false;
  bool _multiSelect = false;
  double _nudgeStep = MobilePlayerBounds.gridStep;
  double _panelExpansion = 0;
  bool _panelDragging = false;
  _PreviewMode _previewMode = _PreviewMode.paused;
  LoopMode _previewLoop = LoopMode.off;
  MediaItem? _editorItem;
  double _virtualContentWidth = 312;
  double _canvasViewportHeight = 0;
  double _canvasScale = 1;
  Duration _previewPosition = _kSamplePosition;

  MobilePlayerElementId get _selected => _primary;

  double _maxX(MobilePlayerElementId id, double width) => 1 - width;

  @override
  void initState() {
    super.initState();
    _draft = widget.initialLayout.sanitized();
    final library = ref.read(mobilePlayerLayoutProvider);
    _selectedConfigId = widget.initialConfigId ?? library.activeConfig.id;
    _lyricsDraft = library.byId(_selectedConfigId)?.lyricsLayout;
    if (library.byId(_selectedConfigId) == null) {
      _selectedConfigId = MobilePlayerLayoutConfig.initialId;
    }
    _queueCtrl = QueueSheetController(vsync: this);
  }

  @override
  void dispose() {
    _queueCtrl.dispose();
    _previewFraction.dispose();
    _canvasScroll.dispose();
    _canvasMetrics.dispose();
    super.dispose();
  }

  // ─────────────────────────────────────────────────────────────────────
  //  Выбор и история
  // ─────────────────────────────────────────────────────────────────────

  void _select(
    MobilePlayerElementId id, {
    bool reveal = true,
    bool toggle = true,
  }) {
    if (_preview || _gestureId != null) return;
    setState(() {
      if (_multiSelect) {
        if (toggle && _selection.contains(id) && _selection.length > 1) {
          _selection = {..._selection}..remove(id);
        } else {
          _selection = {..._selection, id};
        }
      } else {
        _selection = {id};
      }
      _primary = _selection.contains(id) ? id : _selection.last;
      _invalid = const {};
    });
    if (reveal) _scrollToElement(_primary);
  }

  void _selectForGesture(MobilePlayerElementId id) {
    ScaffoldMessenger.maybeOf(context)?.removeCurrentSnackBar();
    _select(id, reveal: false, toggle: false);
  }

  void _toggleMultiSelect() {
    setState(() {
      _multiSelect = !_multiSelect;
      if (!_multiSelect) {
        _selection = {_primary};
      }
    });
  }

  void _pushUndo(MobilePlayerLayout before) {
    _undo.add(before);
    if (_undo.length > 60) _undo.removeAt(0);
    _redo.clear();
  }

  void _undoDraft() {
    if (_undo.isEmpty || _preview || _gestureId != null) return;
    final previous = _undo.removeLast();
    setState(() {
      _redo.add(_draft);
      _draft = previous;
      _invalid = const {};
      _gestureId = null;
      _ensureSelectionExists();
    });
    _scrollToElement(_primary);
  }

  void _redoDraft() {
    if (_redo.isEmpty || _preview || _gestureId != null) return;
    final next = _redo.removeLast();
    setState(() {
      _undo.add(_draft);
      _draft = next;
      _invalid = const {};
      _gestureId = null;
      _ensureSelectionExists();
    });
    _scrollToElement(_primary);
  }

  void _ensureSelectionExists() {
    _selection = _selection
        .where((id) => _draft.elements.containsKey(id))
        .toSet();
    if (_selection.isEmpty) {
      _selection = {MobilePlayerElementId.artwork};
    }
    if (!_selection.contains(_primary)) {
      _primary = _selection.first;
    }
  }

  // ─────────────────────────────────────────────────────────────────────
  //  Геометрия
  // ─────────────────────────────────────────────────────────────────────

  MobilePlayerLayout _layoutForEditing({bool detachActions = false}) {
    final layout = _usesReference && _referenceFrames.isNotEmpty
        ? _layoutFromReference()
        : _draft;
    if (!detachActions) return layout;
    final width = _virtualContentWidth;
    final row = canonicalBottomRow(layout, width);
    if (row == null) return layout;
    final geometry = _geometry(layout, resolveCollisions: true);
    var independent = layout.copyWith(independentActions: true);
    for (final id in playerBottomActionIds) {
      final button = row.buttonRect(id);
      final slot = geometry.rectOf(id);
      if (button == null || slot == null) continue;
      final top = id == MobilePlayerElementId.more
          ? slot.top
          : slot.center.dy - button.height / 2;
      independent = independent.withElement(
        id,
        layout[id].copyWith(
          x: button.left / width,
          y: top,
          w: button.width / width,
          h: button.height,
        ),
      );
    }
    return independent;
  }

  Rect _timeReferenceRect(MobilePlayerElementId id, Rect rect, double width) {
    final spec = specFor(id);
    final placement = _draft[id];
    final editableWidth = math.max(
      spec.minWidth,
      spec.minWidth * width / MobilePlayerBounds.referenceWidth,
    );
    final slotWidth = math
        .max(rect.width, math.max(placement.w * width, editableWidth))
        .clamp(0.0, width)
        .toDouble();
    final left =
        (id == MobilePlayerElementId.elapsed
                ? rect.left
                : rect.right - slotWidth)
            .clamp(0.0, math.max(0.0, width - slotWidth))
            .toDouble();
    return Rect.fromLTWH(
      left,
      rect.top,
      slotWidth,
      math.max(rect.height, spec.minHeight),
    );
  }

  MobilePlayerLayout _layoutFromReference() {
    final width = _virtualContentWidth;
    var layout = _draft;
    for (final entry in _referenceFrames.entries) {
      final id = entry.key;
      final rect = entry.value.translate(0, -_referenceTop);
      final placement = _draft[id];
      var adjusted = placement.copyWith(y: rect.top);
      if (id == MobilePlayerElementId.previous ||
          id == MobilePlayerElementId.playPause ||
          id == MobilePlayerElementId.next) {
        final left = (rect.left - playerLayoutControlPadding).clamp(0.0, width);
        final right = (rect.right + playerLayoutControlPadding).clamp(
          left,
          width,
        );
        adjusted = adjusted.copyWith(
          x: left / width,
          w: (right - left) / width,
          h: rect.height,
        );
      } else if (id == MobilePlayerElementId.artist) {
        adjusted = adjusted.copyWith(
          x: rect.left / width,
          w: rect.width / width,
        );
      } else if (id == MobilePlayerElementId.artwork ||
          id == MobilePlayerElementId.lyricsPanel) {
        adjusted = adjusted.copyWith(
          x: (rect.left / width).clamp(0.0, 1.0),
          w: (rect.width / width).clamp(0.0, 1.0),
          h: rect.height,
        );
      } else if (specFor(id).kind == MobilePlayerElementKind.time) {
        final normalized = _timeReferenceRect(id, rect, width);
        adjusted = adjusted.copyWith(
          x: normalized.left / width,
          w: normalized.width / width,
        );
      } else if (_editLyrics && id == MobilePlayerElementId.title) {
        final x = (rect.left / width).clamp(0.0, 0.75);
        adjusted = adjusted.copyWith(x: x, w: 1 - x);
      }
      layout = layout.withElement(id, adjusted);
    }
    return layout;
  }

  double get _referenceTop => math.max(
    0,
    (_referenceFrames[_editLyrics
                    ? MobilePlayerElementId.lyricsPanel
                    : MobilePlayerElementId.artwork]
                ?.top ??
            0) -
        12,
  );

  void _measureReferenceSlots(double width) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_usesReference) return;
      final root = _referenceKey.currentContext?.findRenderObject();
      if (root is! RenderBox || !root.hasSize) return;
      final frames = <MobilePlayerElementId, Rect>{};
      for (final entry in _referenceSlots.entries) {
        final box = entry.value.currentContext?.findRenderObject();
        if (box is! RenderBox || !box.hasSize) continue;
        frames[entry.key] = MatrixUtils.transformRect(
          box.getTransformTo(root),
          Offset.zero & box.size,
        ).shift(const Offset(-MobilePlayerBounds.contentPadding, 0));
      }
      if (frames[MobilePlayerElementId.artist] case final artist?) {
        final minWidth = specFor(MobilePlayerElementId.artist).minWidth;
        final editableWidth = math.max(
          minWidth,
          minWidth * width / MobilePlayerBounds.referenceWidth,
        );
        final artistWidth = math.min(
          math.max(artist.width, editableWidth),
          width,
        );
        final left = _editLyrics
            ? artist.left
            : artist.center.dx - artistWidth / 2;
        frames[MobilePlayerElementId.artist] = Rect.fromLTWH(
          left.clamp(0, width - artistWidth),
          artist.top,
          artistWidth,
          math.max(artist.height, specFor(MobilePlayerElementId.artist).minHeight),
        );
      }
      if (frames[MobilePlayerElementId.title] case final title?) {
        final minHeight = specFor(MobilePlayerElementId.title).minHeight;
        if (_editLyrics) {
          final left = title.left.clamp(0.0, width * 0.75).toDouble();
          frames[MobilePlayerElementId.title] = Rect.fromLTWH(
            left,
            title.top,
            math.max(0.0, width - left),
            math.max(title.height, minHeight),
          );
        } else {
          frames[MobilePlayerElementId.title] = Rect.fromLTWH(
            title.left,
            title.top,
            title.width,
            math.max(title.height, minHeight),
          );
        }
      }
      for (final id in const [
        MobilePlayerElementId.elapsed,
        MobilePlayerElementId.remaining,
      ]) {
        if (frames[id] case final time?) {
          frames[id] = _timeReferenceRect(id, time, width);
        }
      }
      final row = canonicalBottomRow(_draft, width);
      final stockRow = frames.remove(MobilePlayerElementId.repeat);
      if (row != null && stockRow != null) {
        final offset = Offset(0, stockRow.top - row.repeat.top);
        frames.addAll({
          MobilePlayerElementId.repeat: row.repeat.shift(offset),
          MobilePlayerElementId.lyrics: row.lyrics.shift(offset),
          MobilePlayerElementId.queue: row.queue.shift(offset),
          MobilePlayerElementId.more: row.more!.shift(offset),
        });
      }
      final track = frames[MobilePlayerElementId.track];
      if (track != null) {
        frames[MobilePlayerElementId.track] = Rect.fromCenter(
          center: track.center,
          width: track.width,
          height: _draft[MobilePlayerElementId.track].h,
        );
      }
      if (!mapEquals(_referenceFrames, frames)) {
        setState(() => _referenceFrames = frames);
      }
    });
  }

  Map<MobilePlayerElementId, double> _measure(MobilePlayerLayout layout) {
    final item = _editorItem;
    if (item == null || _virtualContentWidth <= 0) {
      return const {};
    }
    return measurePlayerLayoutTextHeights(
      context: context,
      layout: layout,
      item: item,
      contentWidth: _virtualContentWidth,
    );
  }

  MobilePlayerLayoutGeometry _geometry(
    MobilePlayerLayout layout, {
    bool resolveCollisions = false,
  }) {
    return MobilePlayerLayoutSolver.solve(
      layout: layout,
      contentWidth: math.max(1, _virtualContentWidth),
      textHeights: _measure(layout),
      resolveCollisions: resolveCollisions,
      includeHidden: false,
      normalizeTop: false,
    );
  }

  Set<MobilePlayerElementId> _collisions(
    MobilePlayerLayout layout, {
    Set<MobilePlayerElementId>? involving,
  }) {
    if (_editorItem == null || _virtualContentWidth <= 0) return const {};
    final geometry = _geometry(layout);
    final ids = geometry.frames.keys
        .where((id) => specFor(id).kind != MobilePlayerElementKind.marker)
        .toList();
    final result = <MobilePlayerElementId>{};
    for (var i = 0; i < ids.length; i++) {
      final a = ids[i];
      final ra = geometry.rectOf(a);
      if (ra == null) continue;
      for (var j = i + 1; j < ids.length; j++) {
        final b = ids[j];
        if (involving != null &&
            !involving.contains(a) &&
            !involving.contains(b)) {
          continue;
        }
        final rb = geometry.rectOf(b);
        if (rb == null) continue;
        const tolerance = 0.001;
        if (ra.left < rb.right - tolerance &&
            rb.left < ra.right - tolerance &&
            ra.top < rb.bottom - tolerance &&
            rb.top < ra.bottom - tolerance) {
          result
            ..add(a)
            ..add(b);
        }
      }
    }
    return result;
  }

  MobilePlayerLayout? _resolve(
    MobilePlayerLayout candidate, {
    Set<MobilePlayerElementId> keep = const {},
  }) {
    if (_editorItem == null || _virtualContentWidth <= 0) return candidate;
    return MobilePlayerLayoutSolver.resolveOverlaps(
      layout: candidate,
      contentWidth: _virtualContentWidth,
      textHeights: _measure(candidate),
      fixed: keep,
    );
  }

  bool _commit(
    MobilePlayerLayout candidate, {
    Set<MobilePlayerElementId> keep = const {},
    bool record = true,
    bool resolve = true,
  }) {
    if (_gestureId != null) return false;
    if (candidate == _draft) {
      setState(() => _invalid = const {});
      return true;
    }
    final resolved = resolve ? _resolve(candidate, keep: keep) : candidate;
    if (resolved == null) {
      showErrorSnack(context, context.l10n.playerLayoutNoSpace);
      return false;
    }
    if (resolve && _collisions(resolved).isNotEmpty) {
      showErrorSnack(context, context.l10n.playerLayoutOverlap);
      return false;
    }
    if (record && resolved != _draft) _pushUndo(_draft);
    setState(() {
      _draft = resolved;
      _invalid = const {};
      _gestureId = null;
    });
    return true;
  }

  PlayerElementPlacement _displayedPlacement(
    MobilePlayerElementId id,
    PlayerElementPlacement stored,
    MobilePlayerLayoutGeometry geometry,
  ) {
    final frame = geometry.frameOf(id);
    if (frame == null) return stored;
    return stored.copyWith(
      x: frame.left / math.max(1, _virtualContentWidth),
      y: math.max(0, frame.top),
    );
  }

  // ─────────────────────────────────────────────────────────────────────
  //  Жесты: во время движения без разрешения пересечений
  // ─────────────────────────────────────────────────────────────────────

  double _snapToGrid(double value) =>
      (value / MobilePlayerBounds.gridStep).round() *
      MobilePlayerBounds.gridStep;

  String _placementMessage(_PlacementIssue issue) => switch (issue) {
    _PlacementIssue.overlap => context.l10n.playerLayoutOverlap,
    _PlacementIssue.outside => context.l10n.playerLayoutOutsideCanvas,
  };

  void _moveTo(MobilePlayerElementId id, double x, double y) {
    if (!specFor(id).draggable || (_gestureId != null && _gestureId != id)) {
      return;
    }
    if (_gestureId == null) {
      _gestureBase = _layoutForEditing(
        detachActions:
            playerBottomActionIds.contains(id) ||
            (_selection.contains(id) &&
                _selection.any(playerBottomActionIds.contains)),
      );
    }
    final ids = {
      if (_selection.contains(id) && _selection.length > 1)
        ..._selection.where(
          (other) => specFor(other).draggable && _gestureBase[other].visible,
        ),
      id,
    };
    final width = _virtualContentWidth;
    final geometry = _geometry(_gestureBase);
    final origin = _gestureBase[id];
    var minDx = double.negativeInfinity;
    var maxDx = double.infinity;
    var minDy = double.negativeInfinity;
    var maxDy = double.infinity;
    for (final other in ids) {
      final placement = _gestureBase[other];
      final frame = geometry.rectOf(other);
      final w =
          frame?.width ??
          math.max(placement.w * width, specFor(other).minWidth);
      final h = frame?.height ?? placement.h;
      final left = placement.x * width;
      // Старый слот может уже выходить за рабочую область на другом экране.
      // Движение к границе должно оставаться возможным и для такого слота.
      minDx = math.max(minDx, math.min(0.0, -left));
      maxDx = math.min(maxDx, math.max(0.0, width - left - w));
      minDy = math.max(minDy, math.min(0.0, -placement.y));
      maxDy = math.min(
        maxDy,
        math.max(0.0, MobilePlayerBounds.maxHeight - placement.y - h),
      );
    }
    final rawDx = (x - origin.x) * width;
    final rawDy = y - origin.y;
    // Обложка или дорожка во всю ширину двигается только по вертикали.
    // Боковое движение пальца в таком жесте не выводит рамку за край.
    final canMoveX = maxDx - minDx > 0.001;
    final canMoveY = maxDy - minDy > 0.001;
    final outside =
        (canMoveX && _outside(rawDx, minDx, maxDx, snap: true)) ||
        (canMoveY && _outside(rawDy, minDy, maxDy, snap: true));
    final dx = canMoveX && _changesGridPosition(rawDx)
        ? (_snapToGrid(x * width) - origin.x * width).clamp(minDx, maxDx)
        : 0.0;
    final dy = canMoveY && _changesGridPosition(rawDy)
        ? (_snapToGrid(y) - origin.y).clamp(minDy, maxDy)
        : 0.0;
    var candidate = _gestureBase;
    for (final other in ids) {
      final placement = _gestureBase[other];
      candidate = candidate.withElement(
        other,
        placement.copyWith(x: placement.x + dx / width, y: placement.y + dy),
      );
    }
    _showPlacement(id, candidate, ids, outside: outside);
  }

  bool _changesGridPosition(double delta) =>
      delta.abs() >= MobilePlayerBounds.gridStep / 2;

  bool _outside(double value, double min, double max, {bool snap = false}) {
    // Полшага за краем всё ещё попадает в граничную позицию после привязки.
    final tolerance = snap ? MobilePlayerBounds.gridStep / 2 : 0.001;
    return value < min - tolerance || value > max + tolerance;
  }

  void _resizeTo(
    MobilePlayerElementId id,
    double w,
    double h,
    bool lockTextHeight,
  ) {
    if (!specFor(id).resizable || (_gestureId != null && _gestureId != id)) {
      return;
    }
    if (_gestureId == null) {
      _gestureBase = _layoutForEditing(
        detachActions: playerBottomActionIds.contains(id),
      );
    }
    final current = _gestureBase[id];
    final frame = _geometry(_gestureBase).rectOf(id);
    final width = _virtualContentWidth;
    final startWidth = frame?.width ?? current.w * width;
    final startHeight = frame?.height ?? current.h;
    final changeHeight = _changesGridPosition(h - startHeight);
    final (candidate, outside) = _resizedPlacement(
      _gestureBase,
      id,
      w * width,
      h,
      changeWidth: _changesGridPosition(w * width - startWidth),
      changeHeight: changeHeight,
      lockTextHeight: lockTextHeight && changeHeight,
    );
    _showPlacement(id, candidate, {id}, outside: outside);
  }

  (MobilePlayerLayout, bool) _resizedPlacement(
    MobilePlayerLayout base,
    MobilePlayerElementId id,
    double w,
    double h, {
    required bool changeWidth,
    required bool changeHeight,
    required bool lockTextHeight,
    bool snap = true,
  }) {
    final current = base[id];
    final spec = specFor(id);
    final width = _virtualContentWidth;
    final left = current.x * width;
    final square = id == MobilePlayerElementId.artwork;
    final maxHeight = MobilePlayerBounds.maxHeight - current.y;
    final maxWidth = math.min(width - left, square ? maxHeight : width);
    final minimumStoredWidth =
        spec.minWidth * width / MobilePlayerBounds.referenceWidth;
    final minWidth = math.min(
      math.max(spec.minWidth, minimumStoredWidth),
      maxWidth,
    );
    final minHeight = math.min(spec.minHeight, maxHeight);
    var outside = false;
    var newWidth = current.w;
    var newHeight = current.h;
    if (changeWidth) {
      outside = _outside(w, 0, maxWidth, snap: snap);
      final desiredWidth = snap ? _snapToGrid(left + w) - left : w;
      newWidth = desiredWidth.clamp(minWidth, maxWidth) / width;
      if (square) newHeight = newWidth * width;
    }
    final autoHeight = current.autoHeight && !lockTextHeight;
    if (changeHeight && !square && (!spec.supportsAutoHeight || !autoHeight)) {
      outside = outside || _outside(h, 0, maxHeight, snap: snap);
      final desiredHeight = snap ? _snapToGrid(current.y + h) - current.y : h;
      newHeight = desiredHeight.clamp(minHeight, maxHeight);
    }
    return (
      base.withElement(
        id,
        current.copyWith(w: newWidth, h: newHeight, autoHeight: autoHeight),
      ),
      outside,
    );
  }

  (MobilePlayerLayout, Set<MobilePlayerElementId>) _validatePlacement(
    MobilePlayerLayout base,
    MobilePlayerLayout candidate,
    Set<MobilePlayerElementId> moved,
  ) {
    if (moved.isEmpty) return (candidate, const {});
    final conflicts = _collisions(candidate, involving: moved);
    if (conflicts.isNotEmpty) return (candidate, conflicts);

    final storedConflicts = _storedPlacementConflicts(base, candidate, moved);
    if (storedConflicts.isEmpty) return (candidate, storedConflicts);

    // Формат сохраняет резервную высоту и для автоматически измеряемых
    // строк. Если она больше фактической, сохраняем измеренную высоту.
    final measured = _withMeasuredTextHeights(candidate);
    if (measured == candidate) return (candidate, storedConflicts);
    final measuredConflicts = _storedPlacementConflicts(
      _withMeasuredTextHeights(base),
      measured,
      moved,
    );
    return (measured, measuredConflicts);
  }

  Set<MobilePlayerElementId> _storedPlacementConflicts(
    MobilePlayerLayout base,
    MobilePlayerLayout candidate,
    Set<MobilePlayerElementId> moved,
  ) {
    final beforeSave = base.sanitized();
    final afterSave = candidate.sanitized();
    final conflicts = <MobilePlayerElementId>{};
    for (final id in candidate.readingOrder) {
      final expected = moved.contains(id) ? candidate[id] : beforeSave[id];
      if ((afterSave[id].y - expected.y).abs() > 0.001) {
        conflicts.add(id);
      }
    }
    if (conflicts.isNotEmpty) conflicts.addAll(moved);
    return conflicts;
  }

  MobilePlayerLayout _withMeasuredTextHeights(MobilePlayerLayout layout) {
    var result = layout;
    for (final entry in _measure(layout).entries) {
      final placement = layout[entry.key];
      if (!placement.visible || !placement.autoHeight) continue;
      final height = math.max(specFor(entry.key).minHeight, entry.value);
      if (height < placement.h) {
        result = result.withElement(entry.key, placement.copyWith(h: height));
      }
    }
    return result;
  }

  void _showPlacement(
    MobilePlayerElementId id,
    MobilePlayerLayout candidate,
    Set<MobilePlayerElementId> ids, {
    required bool outside,
  }) {
    final (placement, collisions) = outside
        ? (candidate, const <MobilePlayerElementId>{})
        : _validatePlacement(_gestureBase, candidate, ids);
    final issue = outside
        ? _PlacementIssue.outside
        : collisions.isNotEmpty
        ? _PlacementIssue.overlap
        : null;
    setState(() {
      _gestureId = id;
      _placementPreview = placement;
      _placementIssue = issue;
      _invalid = switch (issue) {
        _PlacementIssue.outside => ids,
        _PlacementIssue.overlap => collisions,
        null => const {},
      };
    });
  }

  void _endGesture({bool cancelled = false}) {
    final candidate = _placementPreview;
    if (candidate == null) return;
    final issue = _placementIssue;
    setState(() {
      _gestureId = null;
      _placementPreview = null;
      _placementIssue = null;
      _invalid = const {};
      if (!cancelled && issue == null && candidate != _gestureBase) {
        _pushUndo(_draft);
        _draft = candidate;
      }
    });
    if (!cancelled && issue != null) {
      showErrorSnack(context, _placementMessage(issue));
    }
  }

  // ─────────────────────────────────────────────────────────────────────
  //  Точные шаги и операции панели
  // ─────────────────────────────────────────────────────────────────────

  void _nudge(MobilePlayerElementId id, double dxDp, double dyDp) {
    final ids = (_selection.contains(id) && _selection.length > 1)
        ? _selection.where((other) => specFor(other).draggable).toSet()
        : {id};
    if (ids.isEmpty) return;
    final base = _layoutForEditing(
      detachActions: ids.any(playerBottomActionIds.contains),
    );
    final geometry = _geometry(base, resolveCollisions: true);
    var candidate = base;
    var outside = false;
    for (final other in ids) {
      final placement = candidate[other];
      if (!placement.visible) continue;
      final displayed = _displayedPlacement(other, placement, geometry);
      final width = _virtualContentWidth;
      final x = displayed.x * width + dxDp;
      final y = displayed.y + dyDp;
      final maxX = math.max(0.0, width - displayed.w * width);
      final maxY = math.max(0.0, MobilePlayerBounds.maxHeight - displayed.h);
      outside = outside || _outside(x, 0, maxX) || _outside(y, 0, maxY);
      candidate = candidate.withElement(
        other,
        displayed.copyWith(
          x: x.clamp(0.0, maxX) / width,
          y: y.clamp(0.0, maxY),
        ),
      );
    }
    _commitPlacement(candidate, ids, base: base, outside: outside);
  }

  void _resizeStep(MobilePlayerElementId id, double dwDp, double dhDp) {
    final spec = specFor(id);
    if (!spec.resizable || _gestureId != null) return;
    final base = _layoutForEditing(
      detachActions: playerBottomActionIds.contains(id),
    );
    final current = base[id];
    final frame = _geometry(base).rectOf(id);
    final (candidate, outside) = _resizedPlacement(
      base,
      id,
      (frame?.width ?? current.w * _virtualContentWidth) + dwDp,
      (frame?.height ?? current.h) + dhDp,
      changeWidth: dwDp != 0,
      changeHeight: dhDp != 0,
      lockTextHeight: spec.supportsAutoHeight && dhDp != 0,
      snap: _nudgeStep == MobilePlayerBounds.gridStep,
    );
    _commitPlacement(candidate, {id}, base: base, outside: outside);
  }

  void _commitPlacement(
    MobilePlayerLayout candidate,
    Set<MobilePlayerElementId> ids, {
    MobilePlayerLayout? base,
    bool outside = false,
  }) {
    if (_gestureId != null) return;
    final original = base ?? _draft;
    final moved = ids.where((id) => candidate[id] != original[id]).toSet();
    if (moved.isEmpty && !outside) return;
    if (outside) {
      showErrorSnack(context, _placementMessage(_PlacementIssue.outside));
      return;
    }
    final (placement, conflicts) = _validatePlacement(
      original,
      candidate,
      moved,
    );
    if (conflicts.isNotEmpty) {
      showErrorSnack(context, _placementMessage(_PlacementIssue.overlap));
      return;
    }
    _commit(placement, resolve: false);
  }

  void _setVariant(MobilePlayerElementId id, String variant) {
    final base = _layoutForEditing(
      detachActions: playerBottomActionIds.contains(id),
    );
    var candidate = base[id].copyWith(variant: variant);
    if (id == MobilePlayerElementId.remaining &&
        variant != PlayerElementVariants.timePill) {
      candidate = candidate.copyWith(timeMode: variant);
    }
    if (candidate == base[id]) return;
    _commit(base.withElement(id, candidate), keep: {id});
  }

  void _setRemainingTimeMode(String mode) {
    const id = MobilePlayerElementId.remaining;
    final base = _layoutForEditing();
    final placement = base[id];
    if (placement.timeMode == mode) return;
    _commit(
      base.withElement(id, placement.copyWith(timeMode: mode)),
      resolve: false,
    );
  }

  void _toggleVisible(MobilePlayerElementId id) {
    // Воспроизведение и меню остаются доступны во всех шаблонах.
    if (id == MobilePlayerElementId.playPause ||
        id == MobilePlayerElementId.more ||
        id == MobilePlayerElementId.lyricsPanel) {
      return;
    }
    final base = _layoutForEditing(
      detachActions: playerBottomActionIds.contains(id),
    );
    final current = base[id];
    if (current.visible) {
      _commit(
        base.withElement(id, current.copyWith(visible: false)),
        resolve: false,
      );
      return;
    }
    final free = _freePlacementFor(id, current.copyWith(visible: true));
    if (free == null) {
      showErrorSnack(context, context.l10n.playerLayoutNoSpace);
      return;
    }
    _commit(_draft.withElement(id, free));
  }

  /// При возврате скрытого элемента сначала пробуем его прежнее место,
  /// затем ближайшую свободную позицию по вертикали.
  PlayerElementPlacement? _freePlacementFor(
    MobilePlayerElementId id,
    PlayerElementPlacement placement,
  ) {
    final maxY = MobilePlayerBounds.maxHeight - placement.h;
    for (var y = placement.y; y <= maxY; y += 1) {
      final candidate = placement.copyWith(y: y);
      final candidateLayout = _draft.withElement(id, candidate);
      if (_collisions(candidateLayout).isEmpty) return candidate;
    }
    return null;
  }

  void _resetElement(MobilePlayerElementId id) {
    var candidate = _editLyrics
        ? _draft.withElement(id, _defaultLyricsDraft[id])
        : _draft.resetElement(id);
    if (_draft.independentActions && playerBottomActionIds.contains(id)) {
      final baseline = _editLyrics
          ? _defaultLyricsDraft
          : MobilePlayerLayoutTemplates.current();
      final width = _virtualContentWidth;
      final button = canonicalBottomRow(baseline, width)?.buttonRect(id);
      if (button != null) {
        final peers = playerBottomActionIds.where(
          (other) => other != id && _draft[other].visible,
        );
        final peer = peers.firstOrNull;
        final y = peer == null
            ? button.top
            : _draft[peer].y +
                  (peer == MobilePlayerElementId.more
                      ? PlayerBottomRowMetrics.substratePadding
                      : 0) -
                  (id == MobilePlayerElementId.more
                      ? PlayerBottomRowMetrics.substratePadding
                      : 0);
        candidate = candidate.withElement(
          id,
          baseline[id].copyWith(
            x: button.left / width,
            y: y,
            w: button.width / width,
            h: button.height,
          ),
        );
      }
    }
    if (_collisions(candidate).isNotEmpty) {
      // Не ставим элемент в чужой слот: иначе нормализация передвинула бы
      // соседа.
      showErrorSnack(context, context.l10n.playerLayoutOverlap);
      return;
    }
    _commit(candidate, resolve: false);
  }

  MobilePlayerLayoutConfig get _selectedConfig {
    final state = ref.read(mobilePlayerLayoutProvider);
    return state.byId(_selectedConfigId) ?? state.initialConfig;
  }

  void _selectMode(bool lyrics) {
    if (_editLyrics == lyrics || _saving || _gestureId != null) return;
    setState(() {
      _editLyrics = lyrics;
      _referenceFrames = const {};
      _invalid = const {};
      _multiSelect = false;
      _primary = lyrics
          ? MobilePlayerElementId.lyricsPanel
          : MobilePlayerElementId.artwork;
      _selection = {_primary};
    });
    if (_canvasScroll.hasClients) _canvasScroll.jumpTo(0);
  }

  void _selectConfig(MobilePlayerLayoutConfig config) {
    if (_gestureId != null) return;
    if (_preview) return;
    final changed =
        !sameLayoutGeometry(_normalDraft, config.layout) ||
        _lyricsDraft != config.lyricsLayout;
    setState(() {
      _selectedConfigId = config.id;
      _normalDraft = config.layout.sanitized();
      _lyricsDraft = config.lyricsLayout;
      _invalid = const {};
      if (changed) {
        for (final history in [..._undoByMode, ..._redoByMode]) {
          history.clear();
        }
        _primary = _editLyrics
            ? MobilePlayerElementId.lyricsPanel
            : MobilePlayerElementId.artwork;
        _selection = {_primary};
        _multiSelect = false;
      }
    });
    _scrollToElement(_primary);
  }

  String _configLabel(MobilePlayerLayoutConfig config) {
    if (config.isInitial) return context.l10n.playerLayoutInitial;
    return config.name.isEmpty
        ? context.l10n.playerLayoutUntitled
        : config.name;
  }

  Future<String?> _showNameDialog({
    required String title,
    required String initial,
  }) async {
    return showDialog<String>(
      context: context,
      builder: (dialogContext) => _LayoutNameDialog(
        title: title,
        initial: initial,
        fieldLabel: context.l10n.playerLayoutConfigName,
        cancelLabel: context.l10n.cancel,
        saveLabel: context.l10n.save,
      ),
    );
  }

  Future<bool> _confirmDialog({
    required String title,
    required String body,
    required String action,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            key: const Key('player_layout_confirm_cancel'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(context.l10n.cancel),
          ),
          FilledButton(
            key: const Key('player_layout_confirm_ok'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(action),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  Future<void> _saveAsNewConfig() async {
    if (_preview || _gestureId != null) return;
    final untitled = context.l10n.playerLayoutUntitled;
    final selected = _selectedConfig;
    final name = await _showNameDialog(
      title: context.l10n.playerLayoutSaveAsNew,
      initial: selected.name.isEmpty ? untitled : selected.name,
    );
    if (name == null || !mounted) return;
    final stored = name.trim() == untitled ? '' : name.trim();
    try {
      final id = await ref
          .read(mobilePlayerLayoutProvider.notifier)
          .saveAsNew(stored, _normalDraft, lyricsLayout: _lyricsDraft);
      if (!mounted) return;
      setState(() => _selectedConfigId = id);
    } catch (_) {
      if (!mounted) return;
      showErrorSnack(context, context.l10n.playerLayoutSaveFailed);
    }
  }

  Future<void> _renameSelectedConfig() async {
    if (_preview) return;
    final selected = _selectedConfig;
    if (selected.isInitial) return;
    final untitled = context.l10n.playerLayoutUntitled;
    final name = await _showNameDialog(
      title: context.l10n.playerLayoutRenameConfig,
      initial: selected.name.isEmpty ? untitled : selected.name,
    );
    if (name == null || !mounted) return;
    final stored = name.trim() == untitled ? '' : name.trim();
    try {
      await ref
          .read(mobilePlayerLayoutProvider.notifier)
          .renameConfig(selected.id, stored);
      if (!mounted) return;
      showSuccessSnack(context, context.l10n.playerLayoutConfigRenamed);
    } catch (_) {
      if (!mounted) return;
      showErrorSnack(context, context.l10n.playerLayoutSaveFailed);
    }
  }

  Future<void> _deleteSelectedConfig() async {
    if (_preview) return;
    final selected = _selectedConfig;
    if (selected.isInitial) return;
    final confirmed = await _confirmDialog(
      title: context.l10n.playerLayoutDeleteTitle,
      body: context.l10n.playerLayoutDeleteBody,
      action: context.l10n.delete,
    );
    if (!confirmed || !mounted) return;
    try {
      await ref
          .read(mobilePlayerLayoutProvider.notifier)
          .deleteConfig(selected.id);
      if (!mounted) return;
      final state = ref.read(mobilePlayerLayoutProvider);
      _selectConfig(state.initialConfig);
      showSuccessSnack(context, context.l10n.playerLayoutConfigDeleted);
    } catch (_) {
      if (!mounted) return;
      showErrorSnack(context, context.l10n.playerLayoutSaveFailed);
    }
  }

  Future<void> _resetToInitial() async {
    if (_preview) return;
    final confirmed = await _confirmDialog(
      title: context.l10n.playerLayoutResetTitle,
      body: context.l10n.playerLayoutResetBody,
      action: context.l10n.playerLayoutResetToInitial,
    );
    if (!confirmed || !mounted) return;
    final state = ref.read(mobilePlayerLayoutProvider);
    _selectConfig(state.initialConfig);
  }

  void _setAlign(MobilePlayerElementId id, String align) {
    if (_draft[id].align == align) return;
    final base = _layoutForEditing();
    _commit(
      base.withElement(id, base[id].copyWith(align: align)),
      keep: {id},
      resolve: false,
    );
  }

  void _setOverflow(MobilePlayerElementId id, String overflow) {
    if (_draft[id].overflow == overflow) return;
    final base = _layoutForEditing();
    _commit(
      base.withElement(id, base[id].copyWith(overflow: overflow)),
      keep: {id},
      resolve: false,
    );
  }

  void _toggleAutoHeight(MobilePlayerElementId id) {
    final spec = specFor(id);
    if (!spec.supportsAutoHeight) return;
    final base = _layoutForEditing();
    final current = base[id];
    if (current.autoHeight) {
      final frame = _geometry(base, resolveCollisions: true).frameOf(id);
      _commit(
        base.withElement(
          id,
          current.copyWith(autoHeight: false, h: frame?.height ?? current.h),
        ),
        keep: {id},
      );
    } else {
      _commit(
        base.withElement(id, current.copyWith(autoHeight: true)),
        keep: {id},
      );
    }
  }

  void _alignGroup(_AlignAxis axis, _AlignEdge edge) {
    final base = _layoutForEditing(
      detachActions: _selection.any(playerBottomActionIds.contains),
    );
    final geometry = _geometry(base, resolveCollisions: true);
    final rects = <MobilePlayerElementId, Rect>{};
    for (final id in _selection) {
      if (specFor(id).kind == MobilePlayerElementKind.marker) continue;
      final rect = geometry.rectOf(id);
      if (rect != null && base[id].visible) rects[id] = rect;
    }
    if (rects.length < 2) return;
    double target;
    if (axis == _AlignAxis.horizontal) {
      target = switch (edge) {
        _AlignEdge.start => rects.values.map((r) => r.left).reduce(math.min),
        _AlignEdge.center =>
          rects.values.map((r) => r.center.dx).reduce((a, b) => a + b) /
              rects.length,
        _AlignEdge.end => rects.values.map((r) => r.right).reduce(math.max),
      };
    } else {
      target = switch (edge) {
        _AlignEdge.start => rects.values.map((r) => r.top).reduce(math.min),
        _AlignEdge.center =>
          rects.values.map((r) => r.center.dy).reduce((a, b) => a + b) /
              rects.length,
        _AlignEdge.end => rects.values.map((r) => r.bottom).reduce(math.max),
      };
    }
    var candidate = base;
    for (final entry in rects.entries) {
      final rect = entry.value;
      final placement = candidate[entry.key];
      if (axis == _AlignAxis.horizontal) {
        final left = switch (edge) {
          _AlignEdge.start => target,
          _AlignEdge.center => target - rect.width / 2,
          _AlignEdge.end => target - rect.width,
        };
        candidate = candidate.withElement(
          entry.key,
          placement.copyWith(
            x: (left / math.max(1, _virtualContentWidth)).clamp(
              0.0,
              _maxX(entry.key, placement.w),
            ),
          ),
        );
      } else {
        final top = switch (edge) {
          _AlignEdge.start => target,
          _AlignEdge.center => target - rect.height / 2,
          _AlignEdge.end => target - rect.height,
        };
        candidate = candidate.withElement(
          entry.key,
          placement.copyWith(
            y: top.clamp(0.0, MobilePlayerBounds.maxHeight - placement.h),
          ),
        );
      }
    }
    _commitPlacement(candidate, rects.keys.toSet(), base: base);
  }

  void _distributeGroup(_AlignAxis axis) {
    final base = _layoutForEditing(
      detachActions: _selection.any(playerBottomActionIds.contains),
    );
    final geometry = _geometry(base, resolveCollisions: true);
    final entries = <(MobilePlayerElementId, Rect)>[];
    for (final id in _selection) {
      if (specFor(id).kind == MobilePlayerElementKind.marker) continue;
      final rect = geometry.rectOf(id);
      if (rect != null && base[id].visible) entries.add((id, rect));
    }
    if (entries.length < 3) return;
    entries.sort(
      (a, b) => axis == _AlignAxis.horizontal
          ? a.$2.left.compareTo(b.$2.left)
          : a.$2.top.compareTo(b.$2.top),
    );
    final first = entries.first.$2;
    final last = entries.last.$2;
    final span = axis == _AlignAxis.horizontal
        ? last.right - first.left
        : last.bottom - first.top;
    final used = entries.fold<double>(
      0,
      (sum, entry) =>
          sum +
          (axis == _AlignAxis.horizontal ? entry.$2.width : entry.$2.height),
    );
    final gap = (span - used) / (entries.length - 1);
    var cursor = axis == _AlignAxis.horizontal ? first.left : first.top;
    var candidate = base;
    for (final (id, rect) in entries) {
      final placement = candidate[id];
      if (axis == _AlignAxis.horizontal) {
        candidate = candidate.withElement(
          id,
          placement.copyWith(
            x: (cursor / math.max(1, _virtualContentWidth)).clamp(
              0.0,
              _maxX(id, placement.w),
            ),
          ),
        );
        cursor += rect.width + gap;
      } else {
        candidate = candidate.withElement(
          id,
          placement.copyWith(
            y: cursor.clamp(0.0, MobilePlayerBounds.maxHeight - placement.h),
          ),
        );
        cursor += rect.height + gap;
      }
    }
    _commitPlacement(
      candidate,
      entries.map((entry) => entry.$1).toSet(),
      base: base,
    );
  }

  // ─────────────────────────────────────────────────────────────────────
  //  Прокрутка и сохранение
  // ─────────────────────────────────────────────────────────────────────

  void _scrollToElement(MobilePlayerElementId id) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_canvasScroll.hasClients) return;
      final geometry = _geometry(_draft, resolveCollisions: true);
      final rect =
          (_usesReference
              ? _referenceFrames[id]?.translate(0, -_referenceTop)
              : null) ??
          geometry.rectOf(id);
      if (rect == null) return;
      final position = _canvasScroll.position;
      if (!position.hasContentDimensions) return;
      final top = rect.top * _canvasScale;
      final bottom = rect.bottom * _canvasScale;
      final viewport = _canvasViewportHeight;
      var target = position.pixels;
      if (top < position.pixels + 8) {
        target = top - 8;
      } else if (bottom > position.pixels + viewport - 8) {
        target = bottom - viewport + 8;
      }
      target = target.clamp(0.0, position.maxScrollExtent);
      if ((target - position.pixels).abs() > 1) {
        _canvasScroll.animateTo(
          target,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  void _togglePanel() {
    setState(() {
      _panelExpansion = _panelExpansion > 0.5 ? 0 : 1;
    });
    _scrollToElement(_primary);
  }

  Future<void> _apply() async {
    if (_saving || _gestureId != null) return;
    setState(() => _saving = true);
    try {
      await ref
          .read(mobilePlayerLayoutProvider.notifier)
          .applyToConfig(
            _selectedConfig.id,
            _normalDraft.sanitized(),
            lyricsLayout: _lyricsDraft,
          );
      if (!mounted) return;
      showSuccessSnack(context, context.l10n.playerLayoutSaved);
      Navigator.of(context).pop();
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      showErrorSnack(context, context.l10n.playerLayoutSaveFailed);
    }
  }

  void _setPreviewMode(_PreviewMode mode) {
    if (_gestureId != null) return;
    setState(() {
      _previewMode = mode;
      _preview = true;
    });
    _previewFraction.value = mode == _PreviewMode.seeking
        ? _kSamplePosition.inSeconds / _kSampleDuration.inSeconds
        : null;
  }

  void _cyclePreviewLoop() {
    setState(() {
      _previewLoop = switch (_previewLoop) {
        LoopMode.off => LoopMode.all,
        LoopMode.all => LoopMode.one,
        LoopMode.one => LoopMode.off,
      };
    });
  }

  void _exitPreview() {
    setState(() => _preview = false);
    _previewFraction.value = null;
  }

  PlayerLayoutPlayback _playbackFor(
    MediaItem item,
    PlayerServiceInterface player,
    PlaybackState? playbackState,
  ) {
    if (!_preview && item.id != _kSampleItem.id) {
      return PlayerLayoutPlayback(
        playback: playbackState ?? PlaybackState(),
        position: Duration.zero,
        duration: item.duration,
        loopMode: player.loopMode,
        interactive: false,
        positionStream: player.positionStream,
        durationStream: player.durationStream,
        loopModeStream: player.loopModeStream,
        dragFraction: _previewFraction,
      );
    }
    final duration = item.duration ?? _kSampleDuration;
    final playing =
        _previewMode == _PreviewMode.playing ||
        _previewMode == _PreviewMode.seeking;
    final loading = _previewMode == _PreviewMode.loading;
    return PlayerLayoutPlayback(
      playback: PlaybackState(
        playing: playing,
        processingState: loading
            ? AudioProcessingState.loading
            : AudioProcessingState.ready,
      ),
      position: _previewPosition,
      duration: duration,
      loopMode: _previewLoop,
      interactive: false,
      onSeek: (position) async {
        if (!mounted) return;
        setState(() => _previewPosition = position);
      },
      dragFraction: _previewFraction,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(animatedPaletteProvider);
    final player = ref.watch(playerServiceProvider);
    final library = ref.watch(mobilePlayerLayoutProvider);
    final media = MediaQuery.of(context);
    final compactHeight =
        media.size.height - media.padding.vertical - kToolbarHeight < 420 &&
        media.size.width - media.padding.horizontal >= 520;
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        automaticallyImplyLeading: false,
        leadingWidth: 48,
        titleSpacing: 4,
        title: Text(
          context.l10n.playerLayoutTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
        leading: IconButton(
          tooltip: context.l10n.playerLayoutCancel,
          onPressed: _saving ? null : () => Navigator.of(context).maybePop(),
          icon: Icon(Icons.close_rounded, color: colors.textPrimary),
        ),
        actions: [
          if (!_preview)
            IconButton(
              tooltip: context.l10n.playerLayoutPreview,
              onPressed: _setPreviewModeSelected,
              icon: Icon(
                Icons.play_circle_outline_rounded,
                color: colors.textPrimary,
              ),
            ),
          if (_preview)
            TextButton(
              onPressed: _exitPreview,
              child: Text(
                context.l10n.playerLayoutPreview,
                style: TextStyle(color: colors.accent),
              ),
            ),
          const SizedBox(width: 4),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              onPressed: _saving ? null : _apply,
              style: FilledButton.styleFrom(
                backgroundColor: colors.elevated,
                foregroundColor: colors.textPrimary,
                minimumSize: const Size(44, 44),
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
              child: _saving
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colors.textPrimary,
                      ),
                    )
                  : SizedBox(
                      width: 64,
                      height: 24,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(context.l10n.playerLayoutApply),
                      ),
                    ),
            ),
          ),
        ],
      ),
      body: StreamBuilder<MediaItem?>(
        stream: player.mediaItem,
        initialData: widget.previewItem ?? player.mediaItemValue,
        builder: (context, snapshot) {
          final item = widget.previewItem ?? snapshot.data ?? _kSampleItem;
          final usingSample =
              widget.previewItem == null && snapshot.data == null;
          _editorItem = item;
          return SafeArea(
            top: false,
            bottom: false,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final bottomInset = MediaQuery.paddingOf(context).bottom;
                final configBar = Visibility(
                  visible: !_preview,
                  maintainState: true,
                  maintainAnimation: true,
                  maintainSize: false,
                  child: _buildConfigBar(
                    colors,
                    compact: compactHeight,
                    library: library,
                  ),
                );
                final canvas = Expanded(
                  key: const ValueKey('player_layout_canvas_viewport'),
                  child: _buildCanvasViewport(
                    context,
                    item: item,
                    player: player,
                    colors: colors,
                    layoutWidth: constraints.maxWidth,
                    media: media,
                  ),
                );
                final panel = _preview
                    ? _buildPreviewBar(colors)
                    : _buildEditorPanel(
                        colors,
                        usingSample: usingSample,
                        availableHeight: constraints.maxHeight,
                        compact: compactHeight,
                        bottomInset: bottomInset,
                        panelWidth: compactHeight
                            ? (constraints.maxWidth / 3).clamp(224.0, 320.0)
                            : constraints.maxWidth,
                      );
                if (compactHeight) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(bottom: bottomInset),
                          child: Column(
                            children: [
                              ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxHeight: constraints.maxHeight * 0.55,
                                ),
                                child: SingleChildScrollView(
                                  primary: false,
                                  child: configBar,
                                ),
                              ),
                              canvas,
                            ],
                          ),
                        ),
                      ),
                      SizedBox(
                        width: (constraints.maxWidth / 3).clamp(224.0, 320.0),
                        child: panel,
                      ),
                    ],
                  );
                }
                return Column(
                  children: [
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: constraints.maxHeight * 0.55,
                      ),
                      child: SingleChildScrollView(
                        primary: false,
                        child: configBar,
                      ),
                    ),
                    canvas,
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: constraints.maxHeight * 0.45,
                      ),
                      child: panel,
                    ),
                  ],
                );
              },
            ),
          );
        },
      ),
    );
  }

  void _setPreviewModeSelected() {
    _setPreviewMode(_PreviewMode.paused);
  }

  Widget _buildConfigDropdown(
    AppColors colors,
    MobilePlayerLayoutState library,
    MobilePlayerLayoutConfig selected, {
    required bool dirty,
  }) {
    return Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: colors.elevated,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.outline),
      ),
      child: Row(
        children: [
          if (dirty) ...[
            Tooltip(
              key: const Key('player_layout_modified'),
              message: context.l10n.playerLayoutModified,
              child: Icon(Icons.edit_rounded, size: 14, color: colors.accent),
            ),
            const SizedBox(width: 6),
          ],
          Expanded(
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                key: const Key('player_layout_config_selector'),
                value: selected.id,
                isExpanded: true,
                dropdownColor: colors.elevatedVariant,
                borderRadius: BorderRadius.circular(16),
                icon: Icon(
                  Icons.expand_more_rounded,
                  color: colors.textSecondary,
                ),
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
                items: [
                  for (final config in library.configs)
                    DropdownMenuItem<String>(
                      key: ValueKey('player_layout_config_item_${config.id}'),
                      value: config.id,
                      child: Row(
                        children: [
                          if (config.id == library.activeId) ...[
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: colors.accent,
                              ),
                            ),
                            const SizedBox(width: 6),
                          ],
                          Flexible(
                            child: Text(
                              _configLabel(config),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
                onChanged: (id) {
                  final config = library.byId(id ?? '');
                  if (config != null) _selectConfig(config);
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildConfigMenu(AppColors colors, MobilePlayerLayoutConfig selected) {
    return PopupMenuButton<_ConfigAction>(
      key: const Key('player_layout_config_menu'),
      tooltip: context.l10n.playerLayoutConfigs,
      icon: Icon(Icons.more_vert_rounded, color: colors.textPrimary),
      color: colors.elevatedVariant,
      onSelected: (action) {
        switch (action) {
          case _ConfigAction.saveAsNew:
            _saveAsNewConfig();
          case _ConfigAction.rename:
            _renameSelectedConfig();
          case _ConfigAction.delete:
            _deleteSelectedConfig();
          case _ConfigAction.reset:
            _resetToInitial();
        }
      },
      itemBuilder: (context) => [
        PopupMenuItem<_ConfigAction>(
          key: const Key('player_layout_menu_new'),
          value: _ConfigAction.saveAsNew,
          child: Text(context.l10n.playerLayoutSaveAsNew),
        ),
        PopupMenuItem<_ConfigAction>(
          key: const Key('player_layout_menu_rename'),
          value: _ConfigAction.rename,
          enabled: !selected.isInitial,
          child: Text(context.l10n.playerLayoutRenameConfig),
        ),
        PopupMenuItem<_ConfigAction>(
          key: const Key('player_layout_menu_delete'),
          value: _ConfigAction.delete,
          enabled: !selected.isInitial,
          child: Text(context.l10n.playerLayoutDeleteConfig),
        ),
        PopupMenuItem<_ConfigAction>(
          key: const Key('player_layout_menu_reset'),
          value: _ConfigAction.reset,
          child: Text(context.l10n.playerLayoutResetToInitial),
        ),
      ],
    );
  }

  Widget _buildConfigBar(
    AppColors colors, {
    required bool compact,
    required MobilePlayerLayoutState library,
  }) {
    final selected = library.byId(_selectedConfigId) ?? library.initialConfig;
    final dirty =
        !sameLayoutGeometry(_normalDraft, selected.layout) ||
        _lyricsDraft != selected.lyricsLayout;
    final notice = _noticeText(library);
    final noticeRow = notice == null
        ? null
        : Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              key: const Key('player_layout_notice'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  size: 16,
                  color: colors.accent,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    notice,
                    maxLines: compact ? 1 : 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 11,
                      height: 1.25,
                    ),
                  ),
                ),
              ],
            ),
          );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final iconModes =
                  constraints.maxWidth < 416 ||
                  MediaQuery.textScalerOf(context).scale(12) > 14;
              return Row(
                children: [
                  Expanded(
                    child: _buildConfigDropdown(
                      colors,
                      library,
                      selected,
                      dirty: dirty,
                    ),
                  ),
                  _buildConfigMenu(colors, selected),
                  const SizedBox(width: 6),
                  _ModeChip(
                    key: const Key('player_layout_mode_player'),
                    label: context.l10n.playerLayoutModePlayer,
                    icon: iconModes ? Icons.music_note_rounded : null,
                    selected: !_editLyrics,
                    colors: colors,
                    onTap: () => _selectMode(false),
                  ),
                  const SizedBox(width: 6),
                  _ModeChip(
                    key: const Key('player_layout_mode_lyrics'),
                    label: context.l10n.playerLayoutModeLyrics,
                    icon: iconModes ? Icons.format_quote_rounded : null,
                    selected: _editLyrics,
                    colors: colors,
                    onTap: () => _selectMode(true),
                  ),
                ],
              );
            },
          ),
          ?noticeRow,
        ],
      ),
    );
  }

  String? _noticeText(MobilePlayerLayoutState library) {
    final l = context.l10n;
    switch (library.notice) {
      case MobilePlayerLayoutNotice.damagedConfig:
        final name = library.noticeName?.trim() ?? '';
        return name.isEmpty
            ? l.playerLayoutDamagedNotice
            : l.playerLayoutDamagedNamed(name);
      case MobilePlayerLayoutNotice.missingActiveConfig:
        return l.playerLayoutMissingActiveNotice;
      case MobilePlayerLayoutNotice.unsupportedVersion:
        return l.playerLayoutUnsupportedVersion;
      case MobilePlayerLayoutNotice.readFailed:
        return l.playerLayoutReadFailedNotice;
      case null:
        return null;
    }
  }

  Widget _buildCanvasViewport(
    BuildContext context, {
    required MediaItem item,
    required PlayerServiceInterface player,
    required AppColors colors,
    required double layoutWidth,
    required MediaQueryData media,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const railWidth = 48.0;
        final availableWidth = math.max(0.0, constraints.maxWidth - railWidth);
        final phoneWidth = math.min(layoutWidth, 528.0);
        final presentedWidth = math.min(availableWidth, phoneWidth);
        final contentWidth = math.max(1.0, phoneWidth - 48.0);
        _virtualContentWidth = contentWidth;
        _editorItem = item;
        _canvasViewportHeight = constraints.maxHeight;
        _canvasScale = phoneWidth <= 0 ? 1 : presentedWidth / phoneWidth;
        final viewport = NotificationListener<ScrollMetricsNotification>(
          onNotification: (notification) {
            _canvasMetrics.value++;
            return false;
          },
          child: SingleChildScrollView(
            primary: false,
            controller: _canvasScroll,
            physics: const NeverScrollableScrollPhysics(),
            child: Align(
              alignment: Alignment.topCenter,
              child: SizedBox(
                width: presentedWidth,
                child: FittedBox(
                  fit: BoxFit.fitWidth,
                  alignment: Alignment.topCenter,
                  child: SizedBox(
                    width: phoneWidth,
                    child: StreamBuilder<PlaybackState>(
                      stream: player.playbackState,
                      builder: (context, snapshot) => _buildCanvasFrame(
                        context,
                        item: item,
                        player: player,
                        playbackState: snapshot.data,
                        colors: colors,
                        contentWidth: contentWidth,
                        media: media,
                        phoneWidth: phoneWidth,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  viewport,
                  if (_placementIssue case final issue?)
                    Positioned(
                      top: 8,
                      left: 8,
                      right: 8,
                      child: IgnorePointer(
                        child: Center(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: colors.background,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: playerLayoutInvalidColor,
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6,
                              ),
                              child: Semantics(
                                liveRegion: true,
                                child: Text(
                                  _placementMessage(issue),
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    color: playerLayoutInvalidColor,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            SizedBox(
              width: railWidth,
              child: ScrollRail(
                controller: _canvasScroll,
                colors: colors,
                refresh: _canvasMetrics,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildCanvasFrame(
    BuildContext context, {
    required MediaItem item,
    required PlayerServiceInterface player,
    required PlaybackState? playbackState,
    required AppColors colors,
    required double contentWidth,
    required MediaQueryData media,
    required double phoneWidth,
  }) {
    final playback = _playbackFor(item, player, playbackState);
    final isReference = _usesReference;
    final dimensions = (
      phoneWidth,
      media.size.height,
      media.padding.vertical,
      media.textScaler.scale(16),
    );
    if (_referenceDimensions != dimensions) {
      _referenceDimensions = dimensions;
      _referenceFrames = const {};
    }
    final referenceBottom =
        _referenceFrames[MobilePlayerElementId.more]?.bottom;
    final referenceHeight = math.max(
      media.size.height,
      referenceBottom == null
          ? math.min(420, contentWidth) + 360 + media.padding.vertical
          : (referenceBottom +
                    media.padding.bottom +
                    PlayerContent.contentInsets.bottom -
                    0.01)
                .ceilToDouble(),
    );
    final referenceMedia = media.copyWith(
      size: Size(phoneWidth, referenceHeight),
      padding: media.padding.copyWith(left: 0, right: 0),
    );
    final referenceTop = _referenceTop;
    final croppedHeight = referenceBottom == null
        ? referenceHeight
        : referenceBottom + 8 - referenceTop;
    Widget? reference;
    if (isReference) {
      _measureReferenceSlots(contentWidth);
      reference = OverflowBox(
        alignment: Alignment.topCenter,
        minHeight: referenceHeight,
        maxHeight: referenceHeight,
        child: Transform.translate(
          offset: Offset(0, -referenceTop),
          child: MediaQuery(
            data: referenceMedia,
            child: ValueListenableBuilder<double?>(
              valueListenable: _previewFraction,
              builder: (context, _, playerContent) => PlayerLayoutReference(
                item: item,
                playback: playback,
                slots: _referenceSlots,
                onRepeat: _preview ? _cyclePreviewLoop : null,
                lyricsMode: _editLyrics,
                child: IgnorePointer(ignoring: !_preview, child: playerContent),
              ),
              child: PlayerContent(key: _referenceKey),
            ),
          ),
        ),
      );
    }
    final background = ref.watch(
      appThemeModeProvider.select((mode) => mode.playerBackground),
    );
    final artworkUrl = item.artUri?.toString();
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Stack(
        children: [
          if (!isReference)
            Positioned.fill(
              child: PlayerBackground(
                colors: colors,
                style: background,
                artwork:
                    background == PlayerBackgroundStyle.blur &&
                        artworkUrl != null
                    ? artworkImageProvider(artworkUrl)
                    : null,
                player: player,
                loudnessGlow: ref.watch(ambientGlowEnabledProvider),
                artworkOpacity: _editLyrics ? 0 : 1,
                timingOffset: ref.watch(
                  lyricsTimingProvider.select((s) => s.offset),
                ),
                child: const SizedBox.expand(),
              ),
            ),
          PlayerLayoutCanvas(
            layout: _placementPreview ?? _draft,
            item: item,
            player: player,
            colors: colors,
            playback: playback,
            queueCtrl: _queueCtrl,
            lyricsActive: _editLyrics,
            lyricsFraction: _editLyrics ? 1 : 0,
            lyricsChild: _editLyrics && reference == null
                ? IgnorePointer(
                    child: KeyedSubtree(
                      // Reuse the field mounted by PlayerLayoutReference.slot.
                      key: _referenceSlots[MobilePlayerElementId.lyricsPanel],
                      child: PlayerLyricsField(
                        colors: colors,
                        item: item,
                        player: player,
                        service: ref.read(lyricsServiceProvider),
                        compact:
                            (_placementPreview ??
                                    _draft)[MobilePlayerElementId.lyricsPanel]
                                .variant ==
                            PlayerElementVariants.lyricsPanelCompact,
                      ),
                    ),
                  )
                : null,
            onLyricsToggle: () {},
            editable: !_preview,
            snapToGrid: true,
            selectedIds: _preview ? const {} : _selection,
            invalid: _invalid,
            onSelect: _select,
            onGestureSelect: _selectForGesture,
            elementLabel: _editorElementLabel,
            onMoveTo: _moveTo,
            onResizeTo: _resizeTo,
            onDragEnd: () => _endGesture(),
            onDragCancel: () => _endGesture(cancelled: true),
            virtualContentWidth: contentWidth,
            playerViewportHeight: math.max(
              0,
              media.size.height -
                  media.padding.vertical -
                  PlayerContent.contentInsets.vertical,
            ),
            bottomRowInteractive: _preview,
            onRepeatAction: _preview ? _cyclePreviewLoop : null,
            minHeight: isReference ? croppedHeight : 0,
            reference: reference,
            referenceFrames: isReference
                ? {
                    for (final entry in _referenceFrames.entries)
                      entry.key: entry.value.translate(0, -referenceTop),
                  }
                : const {},
            gestureLayout: isReference || bottomRowIsStock(_draft)
                ? _layoutForEditing(detachActions: true)
                : null,
            padding: const EdgeInsets.fromLTRB(
              MobilePlayerBounds.contentPadding,
              0,
              MobilePlayerBounds.contentPadding,
              8,
            ),
          ),
        ],
      ),
    );
  }

  bool _panelHandleTwoRows(BuildContext context, double width) {
    final scaler = MediaQuery.textScalerOf(context);
    return width < 380 || scaler.scale(14) > 19;
  }

  double _panelHandleHeight(
    BuildContext context,
    double width, {
    required bool twoRows,
  }) {
    if (!twoRows) return 56;
    final scaler = MediaQuery.textScalerOf(context);
    final label = scaler.scale(14) * 1.15 + scaler.scale(12) * 1.15 + 8;
    return math.max(56, label + 48 + 4);
  }

  Widget _buildEditorPanel(
    AppColors colors, {
    required bool usingSample,
    required double availableHeight,
    required bool compact,
    required double bottomInset,
    required double panelWidth,
  }) {
    final twoRows = _panelHandleTwoRows(context, panelWidth);
    final desiredHandleHeight = _panelHandleHeight(
      context,
      panelWidth,
      twoRows: twoRows,
    );
    final collapsed = desiredHandleHeight + bottomInset;
    final expandedTarget = math.min(availableHeight * 0.42, 340.0);
    final expanded = math.max(
      collapsed,
      math.min(expandedTarget, availableHeight),
    );
    final height = compact
        ? availableHeight
        : (collapsed + (expanded - collapsed) * _panelExpansion).clamp(
            0.0,
            availableHeight,
          );
    final expandedNow = _panelExpansion > 0.5 || compact;
    return AnimatedContainer(
      key: const Key('player_layout_editor_panel'),
      duration: _panelDragging
          ? Duration.zero
          : const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      height: height,
      clipBehavior: Clip.hardEdge,
      decoration: BoxDecoration(
        color: colors.elevatedVariant,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        border: Border(top: BorderSide(color: colors.outline)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final panelHeight = constraints.maxHeight;
          // Переходное ограничение (19 dp из лога) не должно вызывать
          // RenderFlex overflow: в такой высоте остаётся только ручка.
          if (panelHeight < 48) {
            return Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: colors.outline,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            );
          }
          final safeBottom = panelHeight >= 56 + bottomInset
              ? bottomInset
              : 0.0;
          final handleHeight = math.min(
            desiredHandleHeight,
            math.max(0.0, panelHeight - safeBottom),
          );
          return Padding(
            padding: EdgeInsets.only(bottom: safeBottom),
            child: Column(
              children: [
                _buildPanelHandle(
                  colors,
                  expanded: expandedNow,
                  handleHeight: handleHeight,
                  compact: compact,
                  twoRows: twoRows && handleHeight >= desiredHandleHeight - 0.5,
                ),
                if (expandedNow && panelHeight > 110)
                  Expanded(
                    child: SingleChildScrollView(
                      primary: false,
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                      child: _buildPanelContent(
                        colors,
                        usingSample: usingSample,
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildPanelHandle(
    AppColors colors, {
    required bool expanded,
    required double handleHeight,
    required bool compact,
    required bool twoRows,
  }) {
    final placement = _draft[_selected];
    if (handleHeight < 48) {
      return SizedBox(
        height: handleHeight,
        child: Center(
          child: Container(
            width: 36,
            height: 4,
            decoration: BoxDecoration(
              color: colors.outline,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
      );
    }
    final elementLabel = _editorElementLabel(_selected);
    final variantLabel = specFor(_selected).variants.length > 1
        ? _variantLabel(context, _selected, placement.variant)
        : null;
    final labelBlock = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          elementLabel,
          key: const Key('player_layout_handle_element'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 14,
            height: 1.15,
            fontWeight: FontWeight.w600,
          ),
        ),
        if (variantLabel != null)
          Text(
            variantLabel,
            key: const Key('player_layout_handle_variant'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 12,
              height: 1.15,
              fontWeight: FontWeight.w500,
            ),
          ),
      ],
    );
    final actions = <Widget>[
      _EditorIconAction(
        key: const Key('player_layout_multi_select'),
        tooltip: context.l10n.playerLayoutGroupSelect,
        icon: Icons.select_all_rounded,
        colors: colors,
        selected: _multiSelect,
        onTap: _toggleMultiSelect,
      ),
      _EditorIconAction(
        key: const Key('player_layout_undo'),
        tooltip: context.l10n.playerLayoutUndo,
        icon: Icons.undo_rounded,
        colors: colors,
        onTap: _undo.isEmpty ? () {} : _undoDraft,
        enabled: _undo.isNotEmpty,
      ),
      _EditorIconAction(
        key: const Key('player_layout_redo'),
        tooltip: context.l10n.playerLayoutRedo,
        icon: Icons.redo_rounded,
        colors: colors,
        onTap: _redo.isEmpty ? () {} : _redoDraft,
        enabled: _redo.isNotEmpty,
      ),
      IconButton(
        key: const Key('player_layout_panel_toggle'),
        onPressed: _togglePanel,
        icon: Icon(
          expanded
              ? Icons.keyboard_arrow_down_rounded
              : Icons.keyboard_arrow_up_rounded,
          color: colors.textSecondary,
        ),
      ),
    ];
    Widget labelArea() {
      return Semantics(
        key: const Key('player_layout_handle_label'),
        button: true,
        label: [
          elementLabel,
          ?variantLabel,
          expanded
              ? context.l10n.playerLayoutHide
              : context.l10n.playerLayoutShow,
        ].join(', '),
        child: InkWell(
          onTap: _togglePanel,
          child: LayoutBuilder(
            builder: (context, labelConstraints) {
              final showBar = labelConstraints.maxWidth >= 84;
              return Row(
                children: [
                  if (showBar) ...[
                    const SizedBox(width: 12),
                    Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: colors.outline,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(child: labelBlock),
                ],
              );
            },
          ),
        ),
      );
    }

    return GestureDetector(
      key: const Key('player_layout_panel_handle'),
      behavior: HitTestBehavior.opaque,
      onVerticalDragStart: compact
          ? null
          : (_) => setState(() => _panelDragging = true),
      onVerticalDragUpdate: compact
          ? null
          : (details) {
              setState(() {
                _panelExpansion = (_panelExpansion - details.delta.dy / 160)
                    .clamp(0.0, 1.0);
              });
            },
      onVerticalDragEnd: compact
          ? null
          : (_) {
              setState(() {
                _panelDragging = false;
                _panelExpansion = _panelExpansion > 0.5 ? 1 : 0;
              });
              _scrollToElement(_primary);
            },
      onVerticalDragCancel: compact
          ? null
          : () {
              setState(() {
                _panelDragging = false;
                _panelExpansion = _panelExpansion > 0.5 ? 1 : 0;
              });
            },
      child: SizedBox(
        height: handleHeight,
        child: twoRows
            ? Column(
                children: [
                  Expanded(child: labelArea()),
                  SizedBox(
                    height: 48,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: actions,
                    ),
                  ),
                ],
              )
            : Row(
                children: [
                  Expanded(child: labelArea()),
                  ...actions,
                ],
              ),
      ),
    );
  }

  String _editorElementLabel(MobilePlayerElementId id) =>
      _editLyrics && id == MobilePlayerElementId.artwork
      ? context.l10n.playerLayoutMiniArtwork
      : _elementLabel(context, id);

  Widget _buildPanelContent(AppColors colors, {required bool usingSample}) {
    final spec = specFor(_selected);
    final placement = _draft[_selected];
    final elements = [
      for (final id in MobilePlayerElementId.values)
        if (_editLyrics || id != MobilePlayerElementId.lyricsPanel) id,
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (usingSample)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              context.l10n.playerLayoutSampleTrack,
              style: TextStyle(color: colors.textTertiary, fontSize: 11),
            ),
          ),
        SizedBox(
          height: 48,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: elements.length,
            separatorBuilder: (_, _) => const SizedBox(width: 6),
            itemBuilder: (context, index) {
              final id = elements[index];
              return _ElementChip(
                id: id,
                label: _editorElementLabel(id),
                hidden: !_draft[id].visible,
                selected: _selection.contains(id),
                colors: colors,
                onTap: () => _select(id),
              );
            },
          ),
        ),
        if (_selection.length > 1) ...[
          const SizedBox(height: 8),
          Text(
            context.l10n.playerLayoutGroupAlign,
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          _buildGroupTools(colors),
        ],
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: Text(
                _editorElementLabel(_selected),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            _CanvasScrollPair(controller: _canvasScroll, colors: colors),
            _EditorIconAction(
              tooltip: context.l10n.playerLayoutResetElement,
              icon: Icons.restart_alt_rounded,
              colors: colors,
              onTap: () => _resetElement(_selected),
            ),
          ],
        ),
        if (spec.variants.length > 1) ...[
          const SizedBox(height: 2),
          Text(
            _variantLabel(context, _selected, placement.variant),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: colors.textSecondary, fontSize: 12),
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 116,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: spec.variants.length,
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (context, index) {
                final variant = spec.variants[index];
                return _VariantTile(
                  id: _selected,
                  variant: variant,
                  timeMode: placement.timeMode,
                  label: _variantLabel(context, _selected, variant),
                  selected: placement.variant == variant,
                  colors: colors,
                  onTap: () => _setVariant(_selected, variant),
                );
              },
            ),
          ),
          const SizedBox(height: 8),
        ],
        Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (_selected != MobilePlayerElementId.lyricsPanel)
              _EditorToggle(
                label: placement.visible
                    ? context.l10n.playerLayoutHide
                    : context.l10n.playerLayoutShow,
                icon: placement.visible
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
                colors: colors,
                enabled:
                    _selected != MobilePlayerElementId.playPause &&
                    _selected != MobilePlayerElementId.more,
                onTap: () => _toggleVisible(_selected),
              ),
            if (spec.supportsAlign)
              _AlignSelector(
                value: placement.align ?? spec.defaultAlign,
                colors: colors,
                onChanged: (align) => _setAlign(_selected, align),
              ),
            if (spec.supportsAutoHeight)
              _EditorToggle(
                label: placement.autoHeight
                    ? context.l10n.playerLayoutAutoHeight
                    : context.l10n.playerLayoutFixedHeight,
                icon: placement.autoHeight
                    ? Icons.height_rounded
                    : Icons.vertical_distribute_rounded,
                colors: colors,
                enabled: true,
                selected: !placement.autoHeight,
                onTap: () => _toggleAutoHeight(_selected),
              ),
            if (_selected == MobilePlayerElementId.track)
              _EditorToggle(
                key: const Key('player_layout_marker_settings'),
                label: context.l10n.playerLayoutMarkerSettings,
                icon: Icons.vertical_align_center_rounded,
                colors: colors,
                enabled: true,
                onTap: () => _select(MobilePlayerElementId.marker),
              ),
            if (_selected == MobilePlayerElementId.remaining &&
                placement.variant == PlayerElementVariants.timePill)
              for (final mode in [
                PlayerElementVariants.timeDuration,
                PlayerElementVariants.timeRemaining,
              ])
                _StepChip(
                  label: _variantLabel(context, _selected, mode),
                  selected: placement.timeMode == mode,
                  colors: colors,
                  onTap: () => _setRemainingTimeMode(mode),
                ),
            if (_selected == MobilePlayerElementId.title &&
                placement.variant != PlayerElementVariants.titleTwoLines) ...[
              _EditorToggle(
                label: context.l10n.layoutOverflowScroll,
                icon: Icons.swap_horiz_rounded,
                colors: colors,
                enabled: true,
                selected:
                    placement.overflow == PlayerElementVariants.overflowScroll,
                onTap: () => _setOverflow(
                  _selected,
                  PlayerElementVariants.overflowScroll,
                ),
              ),
              _EditorToggle(
                label: context.l10n.layoutOverflowEllipsis,
                icon: Icons.more_horiz_rounded,
                colors: colors,
                enabled: true,
                selected:
                    placement.overflow ==
                    PlayerElementVariants.overflowEllipsis,
                onTap: () => _setOverflow(
                  _selected,
                  PlayerElementVariants.overflowEllipsis,
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              context.l10n.playerLayoutStep,
              style: TextStyle(color: colors.textTertiary, fontSize: 11),
            ),
            _StepChip(
              label: '1 dp',
              selected: _nudgeStep == 1,
              colors: colors,
              onTap: () => setState(() => _nudgeStep = 1),
            ),
            _StepChip(
              label: '8 dp',
              selected: _nudgeStep == MobilePlayerBounds.gridStep,
              colors: colors,
              onTap: () =>
                  setState(() => _nudgeStep = MobilePlayerBounds.gridStep),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 2,
          runSpacing: 2,
          children: [
            if (spec.draggable) ...[
              _EditorIconAction(
                tooltip: context.l10n.playerLayoutMoveLeft,
                icon: Icons.arrow_back_rounded,
                colors: colors,
                onTap: () => _nudge(_selected, -_nudgeStep, 0),
              ),
              _EditorIconAction(
                tooltip: context.l10n.playerLayoutMoveRight,
                icon: Icons.arrow_forward_rounded,
                colors: colors,
                onTap: () => _nudge(_selected, _nudgeStep, 0),
              ),
              _EditorIconAction(
                tooltip: context.l10n.playerLayoutMoveUp,
                icon: Icons.arrow_upward_rounded,
                colors: colors,
                onTap: () => _nudge(_selected, 0, -_nudgeStep),
              ),
              _EditorIconAction(
                tooltip: context.l10n.playerLayoutMoveDown,
                icon: Icons.arrow_downward_rounded,
                colors: colors,
                onTap: () => _nudge(_selected, 0, _nudgeStep),
              ),
            ],
            if (spec.resizable) ...[
              _EditorIconAction(
                tooltip: context.l10n.playerLayoutGrowNarrow,
                icon: Icons.swap_horiz_rounded,
                colors: colors,
                onTap: () => _resizeStep(_selected, -_nudgeStep, 0),
              ),
              _EditorIconAction(
                tooltip: context.l10n.playerLayoutGrowWide,
                icon: Icons.swap_horiz_rounded,
                colors: colors,
                flipped: true,
                onTap: () => _resizeStep(_selected, _nudgeStep, 0),
              ),
              if (_selected != MobilePlayerElementId.artwork) ...[
                _EditorIconAction(
                  tooltip: context.l10n.playerLayoutGrowShort,
                  icon: Icons.swap_vert_rounded,
                  colors: colors,
                  onTap: () => _resizeStep(_selected, 0, -_nudgeStep),
                ),
                _EditorIconAction(
                  tooltip: context.l10n.playerLayoutGrowTall,
                  icon: Icons.swap_vert_rounded,
                  colors: colors,
                  flipped: true,
                  onTap: () => _resizeStep(_selected, 0, _nudgeStep),
                ),
              ],
            ],
          ],
        ),
      ],
    );
  }

  Widget _buildGroupTools(AppColors colors) {
    return Wrap(
      spacing: 2,
      runSpacing: 2,
      children: [
        _EditorIconAction(
          tooltip: context.l10n.layoutAlignLeft,
          icon: Icons.align_horizontal_left_rounded,
          colors: colors,
          onTap: () => _alignGroup(_AlignAxis.horizontal, _AlignEdge.start),
        ),
        _EditorIconAction(
          tooltip: context.l10n.layoutAlignCenter,
          icon: Icons.align_horizontal_center_rounded,
          colors: colors,
          onTap: () => _alignGroup(_AlignAxis.horizontal, _AlignEdge.center),
        ),
        _EditorIconAction(
          tooltip: context.l10n.layoutAlignRight,
          icon: Icons.align_horizontal_right_rounded,
          colors: colors,
          onTap: () => _alignGroup(_AlignAxis.horizontal, _AlignEdge.end),
        ),
        _EditorIconAction(
          tooltip: context.l10n.layoutAlignTop,
          icon: Icons.align_vertical_top_rounded,
          colors: colors,
          onTap: () => _alignGroup(_AlignAxis.vertical, _AlignEdge.start),
        ),
        _EditorIconAction(
          tooltip: context.l10n.layoutAlignMiddle,
          icon: Icons.align_vertical_center_rounded,
          colors: colors,
          onTap: () => _alignGroup(_AlignAxis.vertical, _AlignEdge.center),
        ),
        _EditorIconAction(
          tooltip: context.l10n.layoutAlignBottom,
          icon: Icons.align_vertical_bottom_rounded,
          colors: colors,
          onTap: () => _alignGroup(_AlignAxis.vertical, _AlignEdge.end),
        ),
        _EditorIconAction(
          tooltip: context.l10n.playerLayoutDistributeHorizontal,
          icon: Icons.horizontal_distribute_rounded,
          colors: colors,
          onTap: () => _distributeGroup(_AlignAxis.horizontal),
        ),
        _EditorIconAction(
          tooltip: context.l10n.playerLayoutDistributeVertical,
          icon: Icons.vertical_distribute_rounded,
          colors: colors,
          onTap: () => _distributeGroup(_AlignAxis.vertical),
        ),
      ],
    );
  }

  Widget _buildPreviewBar(AppColors colors) {
    return Container(
      decoration: BoxDecoration(
        color: colors.elevatedVariant,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        border: Border(top: BorderSide(color: colors.outline)),
      ),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              context.l10n.playerLayoutPreviewState,
              style: TextStyle(
                color: colors.textTertiary,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    primary: false,
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final mode in _PreviewMode.values)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: _PreviewChip(
                              label: _previewLabel(context, mode),
                              selected: _previewMode == mode,
                              colors: colors,
                              onTap: () => _setPreviewMode(mode),
                            ),
                          ),
                        _PreviewChip(
                          label: repeatModeLabel(context, _previewLoop),
                          selected: _previewLoop != LoopMode.off,
                          colors: colors,
                          onTap: _cyclePreviewLoop,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                _CanvasScrollPair(controller: _canvasScroll, colors: colors),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────
//  Диалог имени раскладки
// ─────────────────────────────────────────────────────────────────────────

class _LayoutNameDialog extends StatefulWidget {
  const _LayoutNameDialog({
    required this.title,
    required this.initial,
    required this.fieldLabel,
    required this.cancelLabel,
    required this.saveLabel,
  });

  final String title;
  final String initial;
  final String fieldLabel;
  final String cancelLabel;
  final String saveLabel;

  @override
  State<_LayoutNameDialog> createState() => _LayoutNameDialogState();
}

class _LayoutNameDialogState extends State<_LayoutNameDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() => Navigator.of(context).pop(_controller.text);

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        key: const Key('player_layout_name_field'),
        controller: _controller,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(labelText: widget.fieldLabel),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          key: const Key('player_layout_name_cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(widget.cancelLabel),
        ),
        FilledButton(
          key: const Key('player_layout_name_ok'),
          onPressed: _submit,
          child: Text(widget.saveLabel),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────
//  Подписи
// ─────────────────────────────────────────────────────────────────────────

String _elementLabel(BuildContext context, MobilePlayerElementId id) {
  final l = context.l10n;
  switch (id) {
    case MobilePlayerElementId.lyricsPanel:
      return l.playerLayoutLyricsPanel;
    case MobilePlayerElementId.artwork:
      return l.layoutElementArtwork;
    case MobilePlayerElementId.title:
      return l.layoutElementTitle;
    case MobilePlayerElementId.artist:
      return l.layoutElementArtist;
    case MobilePlayerElementId.previous:
      return l.layoutElementPrevious;
    case MobilePlayerElementId.playPause:
      return l.layoutElementPlayPause;
    case MobilePlayerElementId.next:
      return l.layoutElementNext;
    case MobilePlayerElementId.repeat:
      return l.layoutElementRepeat;
    case MobilePlayerElementId.lyrics:
      return l.layoutElementLyrics;
    case MobilePlayerElementId.queue:
      return l.layoutElementQueue;
    case MobilePlayerElementId.more:
      return l.layoutElementMore;
    case MobilePlayerElementId.track:
      return l.layoutElementTrack;
    case MobilePlayerElementId.marker:
      return l.layoutElementMarker;
    case MobilePlayerElementId.elapsed:
      return l.layoutElementElapsed;
    case MobilePlayerElementId.remaining:
      return l.layoutElementRemaining;
  }
}

String _variantLabel(
  BuildContext context,
  MobilePlayerElementId id,
  String variant,
) {
  final l = context.l10n;
  switch (id) {
    case MobilePlayerElementId.lyricsPanel:
      return variant == PlayerElementVariants.lyricsPanelCompact
          ? l.layoutLyricsPanelCompact
          : l.playerLayoutLyricsPanel;
    case MobilePlayerElementId.artwork:
      return switch (variant) {
        PlayerElementVariants.artworkSquare => l.layoutArtworkSquare,
        PlayerElementVariants.artworkFrame => l.layoutArtworkFrame,
        PlayerElementVariants.artworkCard => l.layoutArtworkCard,
        PlayerElementVariants.artworkCircle => l.layoutArtworkCircle,
        _ => variant,
      };
    case MobilePlayerElementId.title:
      return switch (variant) {
        PlayerElementVariants.titleLargeCenter => l.layoutTitleLargeCenter,
        PlayerElementVariants.titleCompactLeft => l.layoutTitleCompactLeft,
        PlayerElementVariants.titleTwoLines => l.layoutTitleTwoLines,
        PlayerElementVariants.titleBadge => l.layoutTitleBadge,
        _ => variant,
      };
    case MobilePlayerElementId.artist:
      return switch (variant) {
        PlayerElementVariants.artistCenter => l.layoutArtistCenter,
        PlayerElementVariants.artistCompactLeft => l.layoutArtistCompactLeft,
        PlayerElementVariants.artistSecondary => l.layoutArtistSecondary,
        _ => variant,
      };
    case MobilePlayerElementId.previous:
      return switch (variant) {
        PlayerElementVariants.navDarkCircle => l.layoutNavDarkCircle,
        PlayerElementVariants.navOutlineSquare => l.layoutNavOutlineSquare,
        PlayerElementVariants.navAccentSquare => l.layoutNavAccentSquare,
        PlayerElementVariants.navArrowBare => l.layoutNavArrowBare,
        _ => variant,
      };
    case MobilePlayerElementId.next:
      return switch (variant) {
        PlayerElementVariants.navDarkCircle => l.layoutNavDarkCircle,
        PlayerElementVariants.navFilledSquare => l.layoutNavFilledSquare,
        PlayerElementVariants.navOutlineSquare => l.layoutNavOutlineSquare,
        PlayerElementVariants.navAccentSquare => l.layoutNavAccentSquare,
        PlayerElementVariants.navArrowBare => l.layoutNavArrowBare,
        _ => variant,
      };
    case MobilePlayerElementId.playPause:
      return switch (variant) {
        PlayerElementVariants.playCapsule => l.layoutPlayCapsule,
        PlayerElementVariants.playCircle => l.layoutPlayCircle,
        PlayerElementVariants.playTallCapsule => l.layoutPlayTallCapsule,
        PlayerElementVariants.playBare => l.layoutPlayBare,
        PlayerElementVariants.playAccentSquare => l.layoutPlayAccentSquare,
        _ => variant,
      };
    case MobilePlayerElementId.repeat:
      return switch (variant) {
        PlayerElementVariants.repeatCircle => l.layoutRepeatCircle,
        PlayerElementVariants.repeatOutlineSquare =>
          l.layoutRepeatOutlineSquare,
        PlayerElementVariants.repeatPill => l.layoutRepeatPill,
        PlayerElementVariants.controlIconOnly => l.layoutControlIconOnly,
        _ => variant,
      };
    case MobilePlayerElementId.lyrics:
      return switch (variant) {
        PlayerElementVariants.lyricsQuotesCircle => l.layoutLyricsQuotesCircle,
        PlayerElementVariants.lyricsOutline => l.layoutLyricsOutline,
        PlayerElementVariants.lyricsPill => l.layoutLyricsPill,
        PlayerElementVariants.controlIconOnly => l.layoutControlIconOnly,
        _ => variant,
      };
    case MobilePlayerElementId.queue:
      return switch (variant) {
        PlayerElementVariants.queueWidePill => l.layoutQueueWidePill,
        PlayerElementVariants.queueCompactCircle => l.layoutQueueCompactCircle,
        PlayerElementVariants.queuePill => l.layoutQueuePill,
        PlayerElementVariants.controlIconOnly => l.layoutControlIconOnly,
        _ => variant,
      };
    case MobilePlayerElementId.more:
      return switch (variant) {
        PlayerElementVariants.moreCircleDots => l.layoutMoreCircleDots,
        PlayerElementVariants.moreOutlineSquare => l.layoutMoreOutlineSquare,
        PlayerElementVariants.morePill => l.layoutMorePill,
        PlayerElementVariants.controlIconOnly => l.layoutControlIconOnly,
        _ => variant,
      };
    case MobilePlayerElementId.track:
      return switch (variant) {
        PlayerElementVariants.trackSplitBar => l.layoutTrackSplitBar,
        PlayerElementVariants.trackThinLine => l.layoutTrackThinLine,
        PlayerElementVariants.trackFilledCapsule => l.layoutTrackFilledCapsule,
        PlayerElementVariants.trackSegments => l.layoutTrackSegments,
        PlayerElementVariants.trackWave => l.layoutTrackWave,
        PlayerElementVariants.trackTicks => l.layoutTrackTicks,
        PlayerElementVariants.trackAmplitude => l.layoutTrackAmplitude,
        _ => variant,
      };
    case MobilePlayerElementId.marker:
      return switch (variant) {
        PlayerElementVariants.markerBar => l.layoutMarkerBar,
        PlayerElementVariants.markerDot => l.layoutMarkerDot,
        PlayerElementVariants.markerRing => l.layoutMarkerRing,
        PlayerElementVariants.markerCapsule => l.layoutMarkerCapsule,
        PlayerElementVariants.markerTouchOnly => l.layoutMarkerTouchOnly,
        _ => variant,
      };
    case MobilePlayerElementId.elapsed:
      return switch (variant) {
        PlayerElementVariants.timeCompact => l.layoutTimeCompact,
        PlayerElementVariants.timeLabeled => l.layoutTimeLabeled,
        PlayerElementVariants.timePill => l.layoutTimePill,
        _ => variant,
      };
    case MobilePlayerElementId.remaining:
      return switch (variant) {
        PlayerElementVariants.timeDuration => l.layoutTimeDuration,
        PlayerElementVariants.timeRemaining => l.layoutTimeRemaining,
        PlayerElementVariants.timePill => l.layoutTimePill,
        _ => variant,
      };
  }
}

String _previewLabel(BuildContext context, _PreviewMode mode) {
  switch (mode) {
    case _PreviewMode.paused:
      return context.l10n.playerLayoutPreviewPaused;
    case _PreviewMode.playing:
      return context.l10n.playerLayoutPreviewPlaying;
    case _PreviewMode.loading:
      return context.l10n.playerLayoutPreviewLoading;
    case _PreviewMode.seeking:
      return context.l10n.playerLayoutPreviewSeeking;
  }
}

// ─────────────────────────────────────────────────────────────────────────
//  Мелкие виджеты панели
// ─────────────────────────────────────────────────────────────────────────

class _CanvasScrollPair extends StatelessWidget {
  const _CanvasScrollPair({required this.controller, required this.colors});

  final ScrollController controller;
  final AppColors colors;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final pos = controller.positions.isEmpty
            ? null
            : controller.positions.first;
        final attached = pos != null && pos.hasContentDimensions;
        final max = attached ? pos.maxScrollExtent : 0.0;
        final offset = attached ? pos.pixels : 0.0;
        final canUp = attached && offset > 0.5;
        final canDown = attached && offset < max - 0.5;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _ScrollAction(
              key: const Key('player_layout_scroll_up'),
              tooltip: context.l10n.playerLayoutScrollUp,
              icon: Icons.keyboard_arrow_up_rounded,
              enabled: canUp,
              colors: colors,
              onTap: () => _scrollBy(-180),
            ),
            const SizedBox(width: 2),
            _ScrollAction(
              key: const Key('player_layout_scroll_down'),
              tooltip: context.l10n.playerLayoutScrollDown,
              icon: Icons.keyboard_arrow_down_rounded,
              enabled: canDown,
              colors: colors,
              onTap: () => _scrollBy(180),
            ),
          ],
        );
      },
    );
  }

  void _scrollBy(double delta) {
    if (controller.positions.isEmpty) return;
    final pos = controller.positions.first;
    if (!pos.hasContentDimensions) return;
    final target = (pos.pixels + delta).clamp(0.0, pos.maxScrollExtent);
    pos.jumpTo(target);
  }
}

class _ScrollAction extends StatelessWidget {
  const _ScrollAction({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.enabled,
    required this.colors,
    required this.onTap,
  });

  final String tooltip;
  final IconData icon;
  final bool enabled;
  final AppColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        enabled: enabled,
        label: tooltip,
        child: Material(
          color: colors.elevated.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: enabled ? onTap : null,
            child: SizedBox(
              width: 48,
              height: 48,
              child: Icon(
                icon,
                color: enabled ? colors.textPrimary : colors.textTertiary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ModeChip extends StatelessWidget {
  const _ModeChip({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.colors,
    required this.onTap,
  });

  final String label;
  final IconData? icon;
  final bool selected;
  final AppColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final foreground = selected ? colors.background : colors.textPrimary;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: selected ? colors.elevatedHi : colors.elevated,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            child: Center(
              child: icon == null
                  ? Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Text(
                        label,
                        style: TextStyle(
                          color: foreground,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    )
                  : Tooltip(
                      message: label,
                      excludeFromSemantics: true,
                      child: Icon(icon, size: 20, color: foreground),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ElementChip extends StatelessWidget {
  const _ElementChip({
    required this.id,
    required this.label,
    required this.hidden,
    required this.selected,
    required this.colors,
    required this.onTap,
  });

  final MobilePlayerElementId id;
  final String label;
  final bool hidden;
  final bool selected;
  final AppColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: selected ? colors.elevatedHi : colors.elevated,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _elementIcon(id),
                    size: 16,
                    color: selected ? colors.background : colors.textPrimary,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: TextStyle(
                      color: selected ? colors.background : colors.textPrimary,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (hidden) ...[
                    const SizedBox(width: 4),
                    Icon(
                      Icons.visibility_off_outlined,
                      size: 12,
                      color: selected ? colors.background : colors.textTertiary,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _VariantTile extends StatelessWidget {
  const _VariantTile({
    required this.id,
    required this.variant,
    required this.timeMode,
    required this.label,
    required this.selected,
    required this.colors,
    required this.onTap,
  });

  final MobilePlayerElementId id;
  final String variant;
  final String? timeMode;
  final String label;
  final bool selected;
  final AppColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: selected ? colors.elevatedHi : colors.elevated,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: SizedBox(
            width: 100,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  height: 28,
                  child: Center(
                    child: _VariantPreview(
                      id: id,
                      variant: variant,
                      timeMode: timeMode,
                      colors: selected ? colors.background : colors.textPrimary,
                      background: selected
                          ? colors.elevatedHi
                          : colors.elevated,
                      palette: colors,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: Text(
                    label,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    softWrap: true,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: selected
                          ? colors.background
                          : colors.textSecondary,
                      fontSize: 9,
                      fontWeight: FontWeight.w600,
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

class _VariantPreview extends StatelessWidget {
  const _VariantPreview({
    required this.id,
    required this.variant,
    required this.timeMode,
    required this.colors,
    required this.background,
    required this.palette,
  });

  final MobilePlayerElementId id;
  final String variant;
  final String? timeMode;
  final Color colors;
  final Color background;
  final AppColors palette;

  Color get _backing => Color.lerp(background, colors, 0.30)!;

  @override
  Widget build(BuildContext context) {
    final spec = specFor(id);
    switch (spec.kind) {
      case MobilePlayerElementKind.panel:
        if (variant == PlayerElementVariants.lyricsPanelCompact) {
          return Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(width: 20, height: 2, color: _backing),
              const SizedBox(height: 3),
              Container(width: 32, height: 4, color: colors),
              const SizedBox(height: 3),
              Container(width: 25, height: 2, color: _backing),
            ],
          );
        }
        return Icon(Icons.lyrics_outlined, size: 22, color: colors);
      case MobilePlayerElementKind.artwork:
        if (variant == PlayerElementVariants.artworkFrame) {
          return Container(
            width: 28,
            height: 28,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              border: Border.all(color: colors, width: 1.2),
              borderRadius: BorderRadius.circular(8),
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colors,
                borderRadius: BorderRadius.circular(5),
              ),
            ),
          );
        }
        final radius = variant == PlayerElementVariants.artworkCircle
            ? 12.0
            : (variant == PlayerElementVariants.artworkCard ? 8.0 : 2.0);
        return Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            color: colors,
            borderRadius: BorderRadius.circular(radius),
          ),
        );
      case MobilePlayerElementKind.title:
        if (variant == PlayerElementVariants.titleTwoLines) {
          return Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(width: 34, height: 3, color: colors),
              const SizedBox(height: 3),
              Container(width: 22, height: 3, color: colors),
            ],
          );
        }
        final align = variant == PlayerElementVariants.titleCompactLeft
            ? Alignment.centerLeft
            : Alignment.center;
        return Align(
          alignment: align,
          child: variant == PlayerElementVariants.titleBadge
              ? DecoratedBox(
                  decoration: BoxDecoration(
                    color: _backing,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Container(width: 30, height: 4, color: colors),
                  ),
                )
              : Container(width: 30, height: 4, color: colors),
        );
      case MobilePlayerElementKind.artist:
        return Align(
          alignment: variant == PlayerElementVariants.artistCenter
              ? Alignment.center
              : Alignment.centerLeft,
          child: Container(width: 22, height: 2.5, color: colors),
        );
      case MobilePlayerElementKind.track:
        return _progressPreview(
          CustomPaint(
            size: const Size(52, 18),
            painter: _MiniTrackPainter(
              variant,
              palette.elevatedHi,
              palette.elevated.withValues(alpha: 0.5),
            ),
          ),
        );
      case MobilePlayerElementKind.marker:
        return _progressPreview(_markerPreview());
      case MobilePlayerElementKind.time:
        final mode = variant == PlayerElementVariants.timePill
            ? timeMode
            : variant;
        final String value;
        if (id == MobilePlayerElementId.elapsed) {
          value = formatPlayerTime(_kSamplePosition);
        } else if (mode == PlayerElementVariants.timeRemaining) {
          value = '-${formatPlayerTime(_kSampleDuration - _kSamplePosition)}';
        } else {
          value = formatPlayerTime(_kSampleDuration);
        }
        final time = Text(
          value,
          style: playerTimeLabelStyle.copyWith(
            color: colors,
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        );
        return variant == PlayerElementVariants.timePill
            ? DecoratedBox(
                decoration: BoxDecoration(
                  color: _backing,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: time,
                ),
              )
            : time;
      case MobilePlayerElementKind.control:
        return _controlPreview();
    }
  }

  Widget _controlPreview() {
    switch (id) {
      case MobilePlayerElementId.playPause:
        return _playPreview();
      case MobilePlayerElementId.repeat:
        return _iconButtonPreview(Icons.repeat_rounded);
      case MobilePlayerElementId.lyrics:
        return _iconButtonPreview(Icons.format_quote_rounded);
      case MobilePlayerElementId.queue:
        return _queuePreview();
      case MobilePlayerElementId.more:
        return _morePreview();
      case MobilePlayerElementId.previous:
        return _navPreview(forward: false);
      case MobilePlayerElementId.next:
        return _navPreview(forward: true);
      default:
        return const SizedBox.shrink();
    }
  }

  Widget _navPreview({required bool forward}) {
    final icon = forward
        ? Icons.skip_next_rounded
        : Icons.skip_previous_rounded;
    switch (variant) {
      case PlayerElementVariants.navOutlineSquare:
        return _outlinedIcon(icon, width: 22, height: 22, radius: 5);
      case PlayerElementVariants.navAccentSquare:
        return _filledIcon(
          icon,
          width: 22,
          height: 22,
          radius: 5,
          fill: palette.elevatedHi,
          foreground: palette.textPrimary,
          outline: palette.outline,
        );
      case PlayerElementVariants.navDarkCircle:
      case PlayerElementVariants.navFilledSquare:
        return _filledIcon(
          icon,
          width: 22,
          height: 22,
          radius: 11,
          fill: colors,
          foreground: background,
        );
      case PlayerElementVariants.navArrowBare:
      default:
        return Icon(icon, size: 22, color: colors);
    }
  }

  Widget _playPreview() {
    final icon = Icons.play_arrow_rounded;
    switch (variant) {
      case PlayerElementVariants.playCircle:
        return _filledIcon(
          icon,
          width: 22,
          height: 22,
          radius: 11,
          fill: colors,
          foreground: background,
        );
      case PlayerElementVariants.playTallCapsule:
        return _filledIcon(
          icon,
          width: 16,
          height: 32,
          radius: 8,
          fill: colors,
          foreground: background,
        );
      case PlayerElementVariants.playBare:
        return Icon(icon, size: 28, color: colors);
      case PlayerElementVariants.playAccentSquare:
        return _filledIcon(
          icon,
          width: 25,
          height: 25,
          radius: 7,
          fill: palette.elevatedHi,
          foreground: palette.textPrimary,
          outline: palette.outline,
        );
      case PlayerElementVariants.playCapsule:
      default:
        return _filledIcon(
          icon,
          width: 42,
          height: 20,
          radius: 10,
          fill: colors,
          foreground: background,
        );
    }
  }

  Widget _iconButtonPreview(IconData icon) {
    if (variant == PlayerElementVariants.controlIconOnly) {
      return Icon(icon, size: 22, color: colors);
    }
    if (variant.endsWith('circle')) {
      return _outlinedIcon(icon, width: 22, height: 22, radius: 11);
    }
    final square = variant.endsWith('square') || variant == 'outline';
    if (square) {
      return _outlinedIcon(icon, width: 22, height: 22, radius: 5);
    }
    return _outlinedIcon(icon, width: 40, height: 16, radius: 8);
  }

  Widget _queuePreview() {
    if (variant == PlayerElementVariants.controlIconOnly) {
      return Icon(Icons.queue_music_rounded, size: 22, color: colors);
    }
    if (variant == PlayerElementVariants.queueCompactCircle) {
      return Container(
        width: 22,
        height: 22,
        decoration: BoxDecoration(color: colors, shape: BoxShape.circle),
        child: Icon(Icons.queue_music_rounded, size: 14, color: background),
      );
    }
    final wide = variant == PlayerElementVariants.queueWidePill;
    return Container(
      width: wide ? 46 : 42,
      height: 18,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: colors,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.queue_music_rounded, size: 12, color: background),
          if (!wide) ...[
            const SizedBox(width: 3),
            Container(width: 16, height: 2, color: background),
          ],
        ],
      ),
    );
  }

  Widget _morePreview() {
    if (variant == PlayerElementVariants.controlIconOnly) {
      return Icon(Icons.more_horiz_rounded, size: 22, color: colors);
    }
    if (variant == PlayerElementVariants.morePill) {
      return _outlinedIcon(
        Icons.more_horiz_rounded,
        width: 40,
        height: 16,
        radius: 8,
      );
    }
    if (variant == PlayerElementVariants.moreOutlineSquare) {
      return _outlinedIcon(
        Icons.more_vert_rounded,
        width: 22,
        height: 22,
        radius: 5,
      );
    }
    return _outlinedIcon(
      Icons.more_horiz_rounded,
      width: 22,
      height: 22,
      radius: 11,
    );
  }

  Widget _progressPreview(Widget child) {
    return Container(
      alignment: Alignment.center,
      width: 60,
      height: 24,
      decoration: BoxDecoration(
        color: palette.background,
        borderRadius: BorderRadius.circular(5),
      ),
      child: child,
    );
  }

  Widget _markerPreview() {
    const width = 52.0;
    const height = 18.0;
    const left = 2.0;
    const right = width - 2;
    final x = left + (right - left) * 0.42;
    final marker = switch (variant) {
      PlayerElementVariants.markerDot => Container(
        key: const Key('marker_preview_dot'),
        width: 9,
        height: 9,
        decoration: BoxDecoration(
          color: palette.elevatedHi,
          shape: BoxShape.circle,
        ),
      ),
      PlayerElementVariants.markerRing => Container(
        key: const Key('marker_preview_ring'),
        width: 12,
        height: 12,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: palette.elevatedHi, width: 2),
        ),
      ),
      PlayerElementVariants.markerCapsule => Container(
        key: const Key('marker_preview_capsule'),
        width: 15,
        height: 7,
        decoration: BoxDecoration(
          color: palette.elevatedHi,
          borderRadius: BorderRadius.circular(3.5),
        ),
      ),
      PlayerElementVariants.markerTouchOnly => Container(
        key: const Key('marker_preview_touch'),
        width: 3,
        height: 14,
        decoration: BoxDecoration(
          color: palette.elevatedHi,
          borderRadius: BorderRadius.circular(1.5),
        ),
      ),
      PlayerElementVariants.markerBar => Container(
        key: const Key('marker_preview_bar'),
        width: 4,
        height: 16,
        decoration: BoxDecoration(
          color: palette.elevatedHi,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
      _ => const SizedBox.shrink(),
    };
    return SizedBox(
      width: width,
      height: height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: left,
            right: width - right,
            top: height / 2 - 1,
            child: Container(
              height: 2,
              decoration: BoxDecoration(
                color: palette.elevated.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(1),
              ),
            ),
          ),
          Positioned(
            left: x - 8,
            top: 0,
            width: 16,
            height: height,
            child: Center(child: marker),
          ),
        ],
      ),
    );
  }

  Widget _filledIcon(
    IconData icon, {
    required double width,
    required double height,
    required double radius,
    required Color fill,
    required Color foreground,
    Color? outline,
  }) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(radius),
        border: outline == null ? null : Border.all(color: outline),
      ),
      child: Icon(icon, size: height * 0.62, color: foreground),
    );
  }

  Widget _outlinedIcon(
    IconData icon, {
    required double width,
    required double height,
    required double radius,
  }) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        border: Border.all(color: colors, width: 1.2),
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Icon(icon, size: height * 0.62, color: colors),
    );
  }
}

class _MiniTrackPainter extends CustomPainter {
  _MiniTrackPainter(this.variant, this.foreground, this.background);

  final String variant;
  final Color foreground;
  final Color background;

  @override
  void paint(Canvas canvas, Size size) {
    final centerY = size.height / 2;
    final left = 2.0;
    final right = size.width - 2;
    final x = left + (right - left) * 0.42;
    switch (variant) {
      case PlayerElementVariants.trackThinLine:
        canvas.drawLine(
          Offset(left, centerY),
          Offset(right, centerY),
          Paint()
            ..color = background
            ..strokeWidth = 3
            ..strokeCap = StrokeCap.round,
        );
        canvas.drawLine(
          Offset(left, centerY),
          Offset(x, centerY),
          Paint()
            ..color = foreground
            ..strokeWidth = 3
            ..strokeCap = StrokeCap.round,
        );
        break;
      case PlayerElementVariants.trackFilledCapsule:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTRB(left, centerY - 5, right, centerY + 5),
            const Radius.circular(5),
          ),
          Paint()..color = background,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTRB(left, centerY - 5, x, centerY + 5),
            const Radius.circular(5),
          ),
          Paint()..color = foreground,
        );
        break;
      case PlayerElementVariants.trackSegments:
        const count = 8;
        final gap = 2.0;
        final width = (right - left - gap * (count - 1)) / count;
        for (var i = 0; i < count; i++) {
          final rect = Rect.fromLTWH(
            left + i * (width + gap),
            centerY - 3,
            width,
            6,
          );
          canvas.drawRRect(
            RRect.fromRectAndRadius(rect, const Radius.circular(1.5)),
            Paint()..color = i < 3 ? foreground : background,
          );
        }
        break;
      case PlayerElementVariants.trackWave:
        final span = x - left;
        canvas.drawLine(
          Offset(x, centerY),
          Offset(right, centerY),
          Paint()
            ..color = background
            ..strokeWidth = 2.5
            ..strokeCap = StrokeCap.round,
        );
        final path = Path()..moveTo(left, centerY);
        final fadeOut = math.min(4.0, span * 0.32);
        for (var dx = 0.5; dx < span; dx += 0.5) {
          final envelope = math.min(
            1.0,
            math.min(dx / 4.0, (span - dx) / fadeOut),
          );
          path.lineTo(
            left + dx,
            centerY + math.sin(dx / 7.0 * 2 * math.pi) * 2.4 * envelope,
          );
        }
        path.lineTo(x, centerY);
        canvas.drawPath(
          path,
          Paint()
            ..color = foreground
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.0
            ..strokeCap = StrokeCap.round,
        );
        break;
      case PlayerElementVariants.trackAmplitude:
        const heights = [4.0, 7.0, 13.0, 8.0, 12.0, 5.0, 9.0, 14.0, 7.0, 4.0];
        final step = (right - left) / heights.length;
        for (final (index, height) in heights.indexed) {
          final center = left + (index + 0.5) * step;
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(
                center: Offset(center, centerY),
                width: 2,
                height: height,
              ),
              const Radius.circular(1),
            ),
            Paint()..color = center <= x ? foreground : background,
          );
        }
        break;
      case PlayerElementVariants.trackTicks:
        canvas.drawLine(
          Offset(left, centerY),
          Offset(right, centerY),
          Paint()
            ..color = background
            ..strokeWidth = 2.5
            ..strokeCap = StrokeCap.round,
        );
        canvas.drawLine(
          Offset(left, centerY),
          Offset(x, centerY),
          Paint()
            ..color = foreground
            ..strokeWidth = 2.5
            ..strokeCap = StrokeCap.round,
        );
        for (var index = 0; index <= 4; index++) {
          final tickX = left + (right - left) * index / 4;
          final tickHeight = index == 0 || index == 4 ? 3.0 : 5.0;
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(
                tickX - 0.75,
                centerY - 4 - tickHeight,
                1.5,
                tickHeight,
              ),
              const Radius.circular(0.75),
            ),
            Paint()..color = index / 4 <= 0.42 ? foreground : background,
          );
        }
        break;
      default:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTRB(left, centerY - 5, x - 2, centerY + 5),
            const Radius.circular(5),
          ),
          Paint()..color = foreground,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTRB(x + 2, centerY - 5, right, centerY + 5),
            const Radius.circular(5),
          ),
          Paint()..color = background,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x - 2, centerY - 8, 4, 16),
            const Radius.circular(2),
          ),
          Paint()..color = foreground,
        );
    }
  }

  @override
  bool shouldRepaint(_MiniTrackPainter old) =>
      old.variant != variant ||
      old.foreground != foreground ||
      old.background != background;
}

class _EditorIconAction extends StatelessWidget {
  const _EditorIconAction({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.colors,
    required this.onTap,
    this.flipped = false,
    this.selected = false,
    this.enabled = true,
  });

  final String tooltip;
  final IconData icon;
  final AppColors colors;
  final VoidCallback onTap;
  final bool flipped;
  final bool selected;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final foreground = !enabled
        ? colors.textTertiary
        : (selected ? colors.background : colors.textPrimary);
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        enabled: enabled,
        selected: selected,
        label: tooltip,
        child: Material(
          color: selected && enabled ? colors.elevatedHi : colors.elevated,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: enabled ? onTap : null,
            child: SizedBox(
              width: 48,
              height: 48,
              child: Transform.flip(
                flipX: flipped,
                child: Icon(icon, size: 20, color: foreground),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EditorToggle extends StatelessWidget {
  const _EditorToggle({
    super.key,
    required this.label,
    required this.icon,
    required this.colors,
    required this.enabled,
    required this.onTap,
    this.selected = false,
  });

  final String label;
  final IconData icon;
  final AppColors colors;
  final bool enabled;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final foreground = !enabled
        ? colors.textTertiary
        : (selected ? colors.background : colors.textPrimary);
    return Semantics(
      button: true,
      enabled: enabled,
      selected: selected,
      label: label,
      child: Material(
        color: selected && enabled ? colors.elevatedHi : colors.elevated,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: enabled ? onTap : null,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 18, color: foreground),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: TextStyle(
                      color: foreground,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StepChip extends StatelessWidget {
  const _StepChip({
    required this.label,
    required this.selected,
    required this.colors,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final AppColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: selected ? colors.elevatedHi : colors.elevated,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Center(
                child: Text(
                  label,
                  style: TextStyle(
                    color: selected ? colors.background : colors.textSecondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AlignSelector extends StatelessWidget {
  const _AlignSelector({
    required this.value,
    required this.colors,
    required this.onChanged,
  });

  final String value;
  final AppColors colors;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    const options = [
      (PlayerElementVariants.alignLeft, Icons.format_align_left_rounded),
      (PlayerElementVariants.alignCenter, Icons.format_align_center_rounded),
      (PlayerElementVariants.alignRight, Icons.format_align_right_rounded),
    ];
    String labelFor(String align) {
      switch (align) {
        case PlayerElementVariants.alignLeft:
          return context.l10n.layoutAlignLeft;
        case PlayerElementVariants.alignRight:
          return context.l10n.layoutAlignRight;
        case PlayerElementVariants.alignCenter:
        default:
          return context.l10n.layoutAlignCenter;
      }
    }

    return Container(
      decoration: BoxDecoration(
        color: colors.elevated,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (align, icon) in options)
            Semantics(
              button: true,
              selected: value == align,
              label: labelFor(align),
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => onChanged(align),
                child: SizedBox(
                  width: 48,
                  height: 48,
                  child: Icon(
                    icon,
                    size: 18,
                    color: value == align
                        ? colors.textPrimary
                        : colors.textTertiary,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PreviewChip extends StatelessWidget {
  const _PreviewChip({
    required this.label,
    required this.selected,
    required this.colors,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final AppColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: selected ? colors.elevatedHi : colors.elevated,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Center(
                child: Text(
                  label,
                  style: TextStyle(
                    color: selected ? colors.background : colors.textPrimary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

IconData _elementIcon(MobilePlayerElementId id) {
  switch (id) {
    case MobilePlayerElementId.lyricsPanel:
      return Icons.lyrics_outlined;
    case MobilePlayerElementId.artwork:
      return Icons.image_rounded;
    case MobilePlayerElementId.title:
      return Icons.title_rounded;
    case MobilePlayerElementId.artist:
      return Icons.person_outline_rounded;
    case MobilePlayerElementId.previous:
      return Icons.skip_previous_rounded;
    case MobilePlayerElementId.playPause:
      return Icons.play_arrow_rounded;
    case MobilePlayerElementId.next:
      return Icons.skip_next_rounded;
    case MobilePlayerElementId.repeat:
      return Icons.repeat_rounded;
    case MobilePlayerElementId.lyrics:
      return Icons.format_quote_rounded;
    case MobilePlayerElementId.queue:
      return Icons.queue_music_rounded;
    case MobilePlayerElementId.more:
      return Icons.more_horiz_rounded;
    case MobilePlayerElementId.track:
      return Icons.linear_scale_rounded;
    case MobilePlayerElementId.marker:
      return Icons.vertical_align_center_rounded;
    case MobilePlayerElementId.elapsed:
      return Icons.play_circle_outline_rounded;
    case MobilePlayerElementId.remaining:
      return Icons.timer_outlined;
  }
}
