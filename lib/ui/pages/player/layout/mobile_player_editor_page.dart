// lib/ui/pages/player/layout/mobile_player_editor_page.dart
//
// Редактор раскладки мобильного плеера: сцена из зон.
//
// Тап по зоне открывает фокус-оверлей с размытым фоном для детальной
// настройки всех вариантов элементов внутри зоны, удаления и перехода в
// режим изменения размера (интерактивный угловой грип + сетка 8 dp /
// направляющие). Long-press перетаскивание зон с живым переливом соседей
// сохранено как в редакторе сцен.

import 'dart:async';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show DeviceOrientation, SystemChrome;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart' show LoopMode;

import '../../../../core/artwork_image_provider.dart';
import '../../../../core/lyrics/lyrics_providers.dart';
import '../../../../core/mobile_player/player_layout.dart';
import '../../../../core/mobile_player/player_layout_library.dart';
import '../../../../core/mobile_player/player_zone_layout.dart';
import '../../../../core/platform/haptic_helper.dart';
import '../../../../core/player_conversions.dart';
import '../../../../core/providers.dart';
import '../../../../core/providers/mobile_player_layout_provider.dart';
import '../../../../core/repositories/history_repository.dart';
import '../../../../l10n/l10n.dart';
import '../../../widgets/queue_sheet.dart';
import '../../../widgets/snack.dart';
import '../player_background.dart';
import '../player_lyrics_panel.dart';
import 'editor/player_editor_focus_overlay.dart';
import 'editor/player_editor_pill.dart';
import 'editor/player_editor_scene.dart';
import 'editor/player_editor_sheets.dart';
import 'player_layout_canvas.dart';
import 'player_layout_playback.dart';

const _kSampleDuration = Duration(minutes: 2, seconds: 15);

MediaItem _sampleItem(BuildContext context) => MediaItem(
  id: 'layout-sample',
  title: context.l10n.playerEditorSampleTitle,
  artist: context.l10n.playerEditorSampleArtist,
  duration: _kSampleDuration,
);

class MobilePlayerEditorPage extends ConsumerStatefulWidget {
  const MobilePlayerEditorPage({
    super.key,
    required this.initialLayout,
    this.initialConfigId,
    this.previewItem,
  });

  final MobilePlayerLayout initialLayout;
  final String? initialConfigId;
  final MediaItem? previewItem;

  @override
  ConsumerState<MobilePlayerEditorPage> createState() =>
      MobilePlayerEditorPageState();
}

class MobilePlayerEditorPageState extends ConsumerState<MobilePlayerEditorPage>
    with TickerProviderStateMixin {
  late PlayerZoneState _normalZones;
  late PlayerZoneState _lyricsZones;

  late PlayerZoneState _savedNormal;
  late PlayerZoneState _savedLyrics;
  late String _configId;
  late final QueueSheetController _queueCtrl;

  late String _savedConfigId;
  late MobilePlayerLayout _savedBaseNormal;
  late MobilePlayerLayout _savedBaseLyrics;

  late PlayerZoneState _loadedNormal;
  late PlayerZoneState _loadedLyrics;

  late MobilePlayerLayout _baseNormal;
  late MobilePlayerLayout _baseLyrics;

  bool _lyricsScene = false;
  bool _saving = false;
  bool _snapToGrid = true;
  PlayerZone? _selected;
  PlayerZone? _focusedZone;

  /// Общий ValueNotifier для предпросмотра (без утечки при каждом build).
  final ValueNotifier<double?> _previewDragFraction = ValueNotifier<double?>(
    null,
  );

  /// Постоянный ключ для поля текста, чтобы drag/resize/undo не пересоздавали
  /// поиск текстов (`725137b`).
  final GlobalKey _lyricsFieldKey = GlobalKey();

  final _undo = <_EditorSnapshot>[];
  final _redo = <_EditorSnapshot>[];

  double _contentWidth = 0;
  double _availableHeight = 0;

  final Map<String, Map<MobilePlayerElementId, double>> _textHeightCache = {};

  PlayerZoneComposition? _lastComposition;

  Offset? _pillPosition;

  PlayerZone? _dragZone;
  Rect? _dragStartRect;
  MobilePlayerLayout? _dragStartLayout;
  Offset _dragOffset = Offset.zero;
  List<PlayerZone>? _dragOriginalOrder;
  Map<PlayerZone, Rect> _dragFrames = const {};
  Map<PlayerZone, Rect> _dragContentFrames = const {};
  int? _dragTargetIndex;
  Rect? _dragLandingRect;
  _EditorSnapshot? _dragStartSnapshot;

  PlayerZone? _resizingZone;
  Rect? _resizeStartContent;
  double? _resizePinnedStartY;
  Offset _resizeAccum = Offset.zero;
  _EditorSnapshot? _resizeStartSnapshot;

  _EditorSnapshot? _elementResizeStartSnapshot;

  PlayerZoneState get _activeZones =>
      _lyricsScene ? _lyricsZones : _normalZones;

  List<PlayerZone> get _addableZones {
    final canonical = _lyricsScene
        ? PlayerZoneState.lyricsOrder
        : PlayerZoneState.normalOrder;
    return [
      for (final zone in canonical)
        if (!_activeZones.order.contains(zone)) zone,
    ];
  }

  void _setActiveZones(PlayerZoneState state) {
    if (_lyricsScene) {
      _lyricsZones = state;
    } else {
      _normalZones = state;
    }
  }

  /// Применяет новое состояние активной сцены и при необходимости синхронно
  /// переносит общие зоны/порядок во вторую сцену (двусторонняя связь
  /// «Плеер ↔ С текстом песни»).
  void _commitZones(
    PlayerZoneState updated, {
    bool syncOrder = false,
    bool syncShared = false,
    bool syncSharedPresence = false,
  }) {
    _setActiveZones(updated);
    if (!syncOrder && !syncShared && !syncSharedPresence) return;
    final other = _lyricsScene ? _normalZones : _lyricsZones;
    final synced = other.withSharedFrom(
      updated,
      sourceLyrics: _lyricsScene,
      targetLyrics: !_lyricsScene,
      syncOrder: syncOrder,
      syncSharedPresence: syncSharedPresence,
    );
    if (_lyricsScene) {
      _normalZones = synced;
    } else {
      _lyricsZones = synced;
    }
  }

  bool get _dirty =>
      _configId != _savedConfigId ||
      _normalZones != _loadedNormal ||
      _lyricsZones != _loadedLyrics;

  @override
  void initState() {
    super.initState();
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    final library = ref.read(mobilePlayerLayoutProvider);
    final requested = widget.initialConfigId == null
        ? null
        : library.byId(widget.initialConfigId!);
    final config = requested ?? library.activeConfig;
    _configId = config.id;
    _baseNormal = requested?.layout ?? widget.initialLayout;
    _baseLyrics = config.lyricsLayout ?? MobilePlayerLayoutTemplates.lyrics();
    _savedNormal =
        _baseNormal.zones?.normalized(
          lyrics: false,
          fillMissing: false,
          requireLyricsPanel: false,
        ) ??
        PlayerZoneState.fromLayout(_baseNormal, lyrics: false);
    final rawLyrics =
        config.lyricsLayout?.zones?.normalized(
          lyrics: true,
          fillMissing: false,
        ) ??
        PlayerZoneState.fromLayout(_baseLyrics, lyrics: true);
    _savedLyrics = config.lyricsLayout == null
        ? rawLyrics.withSharedFrom(
            _savedNormal,
            sourceLyrics: false,
            targetLyrics: true,
            syncOrder: true,
            syncSharedPresence: true,
          )
        : rawLyrics;
    _normalZones = _savedNormal;
    _lyricsZones = _savedLyrics;
    _savedConfigId = config.id;
    _savedBaseNormal = _baseNormal;
    _savedBaseLyrics = _baseLyrics;
    _loadedNormal = _savedNormal;
    _loadedLyrics = _savedLyrics;
    _queueCtrl = QueueSheetController(vsync: this);
    unawaited(_loadPillPosition());
  }

  @override
  void dispose() {
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    _previewDragFraction.dispose();
    _queueCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadPillPosition() async {
    final store = ref.read(playerEditorPillStoreProvider);
    final stored = await store.load();
    if (!mounted || stored == null) return;
    setState(() => _pillPosition = Offset(stored.dx, stored.dy));
  }

  // ─────────────────────────────────────────────────────────────────────
  //  История
  // ─────────────────────────────────────────────────────────────────────

  _EditorSnapshot get _snapshot => _EditorSnapshot(
    normal: _normalZones,
    lyrics: _lyricsZones,
    scene: _lyricsScene,
    selected: _selected,
    configId: _configId,
    baseNormal: _baseNormal,
    baseLyrics: _baseLyrics,
    loadedNormal: _loadedNormal,
    loadedLyrics: _loadedLyrics,
  );

  void _rememberUndo(_EditorSnapshot snapshot) {
    _undo.add(snapshot);
    if (_undo.length > 60) _undo.removeAt(0);
    _redo.clear();
  }

  void _pushUndo() => _rememberUndo(_snapshot);

  void _applySnapshot(_EditorSnapshot snapshot) {
    _normalZones = snapshot.normal;
    _lyricsZones = snapshot.lyrics;
    _lyricsScene = snapshot.scene;
    _selected = snapshot.selected;
    _configId = snapshot.configId;
    _baseNormal = snapshot.baseNormal;
    _baseLyrics = snapshot.baseLyrics;
    _loadedNormal = snapshot.loadedNormal;
    _loadedLyrics = snapshot.loadedLyrics;
    if (_focusedZone != null &&
        !_activeZones.order.contains(_focusedZone)) {
      _focusedZone = null;
    }
  }

  void _undoDraft() {
    if (_undo.isEmpty || _saving || _dragZone != null || _resizingZone != null) {
      return;
    }
    final previous = _undo.removeLast();
    final current = _snapshot;
    setState(() {
      _redo.add(current);
      _applySnapshot(previous);
    });
  }

  void _redoDraft() {
    if (_redo.isEmpty || _saving || _dragZone != null || _resizingZone != null) {
      return;
    }
    final next = _redo.removeLast();
    final current = _snapshot;
    setState(() {
      _undo.add(current);
      if (_undo.length > 60) _undo.removeAt(0);
      _applySnapshot(next);
    });
  }

  void _discardAll() {
    if (_saving || !_dirty) return;
    setState(() {
      _redo
        ..clear()
        ..add(_snapshot);
      _undo.clear();
      _configId = _savedConfigId;
      _baseNormal = _savedBaseNormal;
      _baseLyrics = _savedBaseLyrics;
      _normalZones = _savedNormal;
      _lyricsZones = _savedLyrics;
      _loadedNormal = _savedNormal;
      _loadedLyrics = _savedLyrics;
      _selected = null;
      _focusedZone = null;
    });
    showSuccessSnack(context, context.l10n.playerEditorAllUndone);
  }

  // ─────────────────────────────────────────────────────────────────────
  //  Выбор (два тапа), фокус-оверлей, пресеты, элементы внутри зоны
  // ─────────────────────────────────────────────────────────────────────

  /// Первый тап по зоне выбирает её (показывает рамку, точки, крестик и
  /// уголок размера); второй тап по уже выбранной зоне открывает её меню.
  void _handleZoneTap(PlayerZone zone) {
    if (_saving || _dragZone != null || _resizingZone != null) return;
    if (_selected == zone) {
      _openZoneFocus(zone);
      return;
    }
    HapticHelper.light(ref: ref);
    setState(() {
      _selected = zone;
      _focusedZone = null;
    });
  }

  void _openZoneFocus(PlayerZone zone) {
    if (_saving || _dragZone != null || _resizingZone != null) return;
    HapticHelper.light(ref: ref);
    setState(() {
      _selected = null;
      _focusedZone = zone;
    });
  }

  void _closeZoneFocus() {
    final zone = _focusedZone;
    if (zone == null) return;
    HapticHelper.weak(ref: ref);
    setState(() {
      if (_activeZones.elementsIn(zone, lyrics: _lyricsScene)
              .every((id) => id == MobilePlayerElementId.marker) &&
          !PlayerZoneState.isMandatory(zone, lyrics: _lyricsScene)) {
        _commitZones(
          _activeZones.without(zone, lyrics: _lyricsScene),
          syncOrder: PlayerZoneState.sharedZones.contains(zone),
          syncShared: PlayerZoneState.sharedZones.contains(zone),
          syncSharedPresence: PlayerZoneState.sharedZones.contains(zone),
        );
      }
      _focusedZone = null;
      _selected = null;
    });
  }

  void _enterResizeMode(PlayerZone zone) {
    if (_saving || _dragZone != null) return;
    HapticHelper.light(ref: ref);
    setState(() {
      _focusedZone = null;
      _selected = zone;
    });
  }

  void _clearSelection() {
    if (_saving || _dragZone != null || _resizingZone != null) return;
    if (_selected == null) return;
    HapticHelper.weak(ref: ref);
    setState(() => _selected = null);
  }

  void _setScene(bool lyrics) {
    if (_saving || _dragZone != null || _resizingZone != null) return;
    if (_lyricsScene == lyrics) return;
    HapticHelper.light(ref: ref);
    setState(() {
      _lyricsScene = lyrics;
      _selected = null;
      _focusedZone = null;
    });
  }

  void _toggleScene() => _setScene(!_lyricsScene);

  void _toggleGrid() {
    if (_saving) return;
    setState(() => _snapToGrid = !_snapToGrid);
  }

  void _selectPreset(PlayerZone zone, int index) {
    if (_saving || _dragZone != null || _resizingZone != null) return;
    final state = _activeZones;
    final count = PlayerZoneComposer.presetCountFor(
      zone,
      lyrics: _lyricsScene,
    );
    final next = ((index % count) + count) % count;
    final updated = state.withPreset(zone, next, lyrics: _lyricsScene);
    if (updated == state) return;
    _pushUndo();
    HapticHelper.microTick(ref: ref);
    setState(() {
      _commitZones(
        updated,
        syncShared: PlayerZoneState.sharedZones.contains(zone),
      );
      if (_focusedZone == null) _selected = zone;
    });
  }

  void _changePreset(PlayerZone zone, int delta) {
    final current = _activeZones.preset[zone] ?? 0;
    _selectPreset(zone, current + delta);
  }

  void _cycleElementVariant(
    PlayerZone zone,
    MobilePlayerElementId id,
    int delta,
  ) {
    if (_saving || _dragZone != null || _resizingZone != null) return;
    final variants = PlayerZoneComposer.swipeVariantsFor(id);
    if (variants.length <= 1) return;
    final current = _activeZones.effectiveStyle(
      zone,
      id,
      lyrics: _lyricsScene,
    );
    final idx = math.max(0, variants.indexOf(current.variant));
    final nextIdx = ((idx + delta) % variants.length + variants.length) %
        variants.length;
    final nextVariant = variants[nextIdx];
    final nextTimeMode = id == MobilePlayerElementId.remaining &&
            nextVariant != PlayerElementVariants.timePill
        ? (nextVariant == PlayerElementVariants.timeRemaining
              ? PlayerElementVariants.timeRemaining
              : PlayerElementVariants.timeDuration)
        : current.timeMode;
    _setZoneElementStyle(
      zone,
      id,
      current.copyWith(variant: nextVariant, timeMode: nextTimeMode),
    );
  }

  void _setZoneElementStyle(
    PlayerZone zone,
    MobilePlayerElementId id,
    ZoneElementStyle style,
  ) {
    if (_saving || _dragZone != null || _resizingZone != null) return;
    final state = _activeZones;
    final current = state.effectiveStyle(zone, id, lyrics: _lyricsScene);
    if (current == style) return;
    _pushUndo();
    HapticHelper.microTick(ref: ref);
    setState(
      () => _commitZones(
        state.withElementStyle(id, style),
        syncShared: PlayerZoneState.sharedZones.contains(zone),
      ),
    );
  }

  void _setZoneElementStyles(
    PlayerZone zone,
    Map<MobilePlayerElementId, ZoneElementStyle> styles,
  ) {
    if (_saving || _dragZone != null || _resizingZone != null) return;
    final state = _activeZones;
    var changed = false;
    for (final entry in styles.entries) {
      if (state.effectiveStyle(zone, entry.key, lyrics: _lyricsScene) !=
          entry.value) {
        changed = true;
        break;
      }
    }
    if (!changed) return;
    _pushUndo();
    HapticHelper.microTick(ref: ref);
    setState(
      () => _commitZones(
        state.withElementStyles(styles),
        syncShared: PlayerZoneState.sharedZones.contains(zone),
      ),
    );
  }

  void _removeElementFromZone(PlayerZone zone, MobilePlayerElementId id) {
    if (_saving || _dragZone != null || _resizingZone != null) return;
    if (zone == PlayerZone.lyricsPanel) return;
    if (zone == PlayerZone.artwork) {
      _deleteZone(zone);
      return;
    }
    final state = _activeZones;
    if (!state.elementsIn(zone, lyrics: _lyricsScene).contains(id)) return;
    _pushUndo();
    HapticHelper.medium(ref: ref);
    final isShared = PlayerZoneState.sharedZones.contains(zone);
    setState(
      () => _commitZones(
        state.removeElement(zone, id, lyrics: _lyricsScene),
        syncShared: isShared,
      ),
    );
  }

  void _addElementToZone(PlayerZone zone, MobilePlayerElementId id) {
    if (_saving || _dragZone != null || _resizingZone != null) return;
    final state = _activeZones;
    if (state.elementsIn(zone, lyrics: _lyricsScene).contains(id)) return;
    _pushUndo();
    HapticHelper.light(ref: ref);
    final isShared = PlayerZoneState.sharedZones.contains(zone);
    final content = _lastComposition?.contentOf(zone);
    final currentList = state.elementsIn(zone, lyrics: _lyricsScene);
    final hasBoxes = currentList.any((el) => state.elementBoxes.containsKey(el));

    ZoneElementBox? freeBox;
    if (hasBoxes &&
        content != null &&
        (zone == PlayerZone.controls || zone == PlayerZone.bottom)) {
      final zoneW = content.width;
      final zoneH = math.max(64.0, content.height);
      final minBtn = PlayerZoneComposer.minButtonWidth(_contentWidth);
      final placed = <Rect>[
        for (final el in currentList)
          if (_lastComposition!.visualElementRect(el) case final r)
            r.shift(-content.topLeft),
      ];
      const step = MobilePlayerBounds.gridStep;
      final preferredW = math.max(minBtn, math.min(64.0, zoneH));
      for (final tryW in [preferredW, if (preferredW > minBtn + 0.5) minBtn]) {
        for (var y = 0.0; y + 48 <= zoneH + 0.5 && freeBox == null; y += step) {
          for (var x = 0.0; x + tryW <= zoneW + 0.5; x += step) {
            final btnH = math.min(tryW, math.min(64.0, zoneH - y));
            final candidate = Rect.fromLTWH(x, y, tryW, btnH);
            final collides = placed.any(
              (other) =>
                  candidate.left < other.right - 0.5 &&
                  other.left < candidate.right - 0.5 &&
                  candidate.top < other.bottom - 0.5 &&
                  other.top < candidate.bottom - 0.5,
            );
            if (!collides) {
              freeBox = ZoneElementBox(
                x: x / zoneW,
                y: y,
                w: tryW / zoneW,
                h: btnH,
              );
              break;
            }
          }
        }
        if (freeBox != null) break;
      }
    }

    setState(
      () => _commitZones(
        state.addElement(
          zone,
          id,
          lyrics: _lyricsScene,
          box: freeBox,
          clearZoneBoxes: freeBox == null &&
              (zone == PlayerZone.controls || zone == PlayerZone.bottom),
        ),
        syncShared: isShared,
      ),
    );
  }

  void _moveElementInZone(
    PlayerZone zone,
    MobilePlayerElementId id,
    Rect targetLocalRect,
    Map<MobilePlayerElementId, Rect> currentLocalRects,
    MobilePlayerElementId? swapWith,
  ) {
    if (_saving || _dragZone != null || _resizingZone != null) return;
    final state = _activeZones;
    final content = _lastComposition?.contentOf(zone);
    if (content == null) return;
    final zoneW = math.max(1.0, content.width);
    final isShared = PlayerZoneState.sharedZones.contains(zone);
    final active = List<MobilePlayerElementId>.of(
      state.elementsIn(zone, lyrics: _lyricsScene),
    );

    if (swapWith != null && swapWith != id) {
      final a = active.indexOf(id);
      final b = active.indexOf(swapWith);
      if (a < 0 || b < 0) return;
      final fixedSlots = zone == PlayerZone.data || zone == PlayerZone.slider;
      // The artwork and seek bar cannot occupy a label's slot.
      if (fixedSlots &&
          (id == MobilePlayerElementId.artwork ||
              swapWith == MobilePlayerElementId.artwork ||
              id == MobilePlayerElementId.track ||
              swapWith == MobilePlayerElementId.track)) {
        return;
      }
      _pushUndo();
      HapticHelper.light(ref: ref);
      active[a] = swapWith;
      active[b] = id;
      final hasBoxes = fixedSlots || active.any(state.elementBoxes.containsKey);
      final nextBoxes = <MobilePlayerElementId, ZoneElementBox>{};
      if (hasBoxes &&
          currentLocalRects.containsKey(id) &&
          currentLocalRects.containsKey(swapWith)) {
        for (final entry in currentLocalRects.entries) {
          var r = entry.key == id
              ? currentLocalRects[swapWith]!
              : (entry.key == swapWith ? currentLocalRects[id]! : entry.value);
          if (fixedSlots && (entry.key == id || entry.key == swapWith)) {
            // Stacked labels trade positions, keeping their own line heights.
            final original = entry.value;
            if (r.bottom <= original.top + 0.5 || original.bottom <= r.top + 0.5) {
              final top = r.top < original.top ? r.top : r.bottom - original.height;
              r = Rect.fromLTWH(r.left, top, r.width, original.height);
            }
          }
          nextBoxes[entry.key] = ZoneElementBox(
            x: (r.left / zoneW).clamp(0.0, 1.0),
            y: math.max(0.0, r.top),
            w: (r.width / zoneW).clamp(0.05, 1.0),
            h: math.max(specFor(entry.key).minHeight, r.height),
          );
        }
      }
      setState(
        () => _commitZones(
          state.withZoneElements(
            zone,
            active,
            lyrics: _lyricsScene,
            boxes: hasBoxes ? nextBoxes : null,
            clearBoxesForZone: !hasBoxes,
          ),
          syncShared: isShared,
        ),
      );
      return;
    }

    // Проверяем пересечение с соседями в свободном месте.
    final collides = currentLocalRects.entries.any((entry) {
      if (entry.key == id) return false;
      final other = entry.value;
      return targetLocalRect.left < other.right - 1 &&
          other.left < targetLocalRect.right - 1 &&
          targetLocalRect.top < other.bottom - 1 &&
          other.top < targetLocalRect.bottom - 1;
    });
    if (collides) return;

    _pushUndo();
    HapticHelper.light(ref: ref);
    final boxes = <MobilePlayerElementId, ZoneElementBox>{};
    for (final entry in currentLocalRects.entries) {
      final r = entry.key == id ? targetLocalRect : entry.value;
      boxes[entry.key] = ZoneElementBox(
        x: (r.left / zoneW).clamp(0.0, 1.0),
        y: math.max(0.0, r.top),
        w: (r.width / zoneW).clamp(0.05, 1.0),
        h: math.max(specFor(entry.key).minHeight, r.height),
      );
    }
    setState(
      () => _commitZones(
        state.withElementBoxes(boxes),
        syncShared: isShared,
      ),
    );
  }

  void _startElementResize(
    PlayerZone zone,
    MobilePlayerElementId id,
    Map<MobilePlayerElementId, Rect> currentLocalRects,
  ) {
    _elementResizeStartSnapshot = _snapshot;
    final content = _lastComposition?.contentOf(zone);
    if (content == null) return;
    final zoneW = math.max(1.0, content.width);
    final active = _activeZones.elementsIn(zone, lyrics: _lyricsScene);
    final hasAllBoxes = active
        .where((el) => el != MobilePlayerElementId.marker)
        .every((el) => _activeZones.elementBoxes.containsKey(el));
    if (!hasAllBoxes) {
      final snapshotBoxes = <MobilePlayerElementId, ZoneElementBox>{};
      for (final entry in currentLocalRects.entries) {
        final r = entry.value;
        snapshotBoxes[entry.key] = ZoneElementBox(
          x: (r.left / zoneW).clamp(0.0, 1.0),
          y: math.max(0.0, r.top),
          w: (r.width / zoneW).clamp(0.05, 1.0),
          h: math.max(specFor(entry.key).minHeight, r.height),
        );
      }
      setState(
        () => _commitZones(
          _activeZones.withElementBoxes(snapshotBoxes),
          syncShared: PlayerZoneState.sharedZones.contains(zone),
        ),
      );
    }
  }

  void _updateElementResize(
    PlayerZone zone,
    MobilePlayerElementId id,
    Size newSize,
    Rect startLocalRect,
    Map<MobilePlayerElementId, Rect> currentLocalRects,
  ) {
    final content = _lastComposition?.contentOf(zone);
    if (content == null) return;
    final zoneW = math.max(1.0, content.width);
    final spec = specFor(id);
    final minW = (zone == PlayerZone.controls || zone == PlayerZone.bottom)
        ? PlayerZoneComposer.minButtonWidth(_contentWidth)
        : spec.minWidth;
    final maxW = math.max(minW, zoneW - startLocalRect.left);
    var targetW = _snapToGrid ? _snapToGridValue(newSize.width) : newSize.width;
    var targetH = _snapToGrid
        ? _snapToGridValue(newSize.height)
        : newSize.height;
    targetW = targetW.clamp(minW, maxW).toDouble();
    targetH = targetH.clamp(spec.minHeight, 240.0).toDouble();

    // Не даём элементу наползти на соседа справа.
    for (final entry in currentLocalRects.entries) {
      if (entry.key == id) continue;
      final other = entry.value;
      final vertOverlap =
          startLocalRect.top < other.bottom - 1 &&
          other.top < startLocalRect.top + targetH - 1;
      if (vertOverlap && other.left >= startLocalRect.right - 2) {
        final limit = other.left - startLocalRect.left - 4;
        if (limit >= minW) {
          targetW = math.min(targetW, limit);
        }
      }
    }

    final box = ZoneElementBox(
      x: (startLocalRect.left / zoneW).clamp(0.0, 1.0),
      y: math.max(0.0, startLocalRect.top),
      w: (targetW / zoneW).clamp(0.05, 1.0),
      h: targetH,
    );
    final updates = {id: box};
    if (zone == PlayerZone.data || zone == PlayerZone.slider) {
      // Move the following line with the resized element. Use the drag-start
      // rectangles so reversing the gesture restores the original spacing.
      for (final entry in currentLocalRects.entries) {
        final other = entry.value;
        if (entry.key == id || other.top < startLocalRect.bottom - 0.5) continue;
        final sibling = _activeZones.elementBoxes[entry.key];
        if (sibling == null) continue;
        final overlapsX = other.left < startLocalRect.left + targetW - 0.5 &&
            startLocalRect.left < other.right - 0.5;
        final gap = other.top - startLocalRect.bottom;
        final bottom = startLocalRect.top + targetH;
        final top = !overlapsX
            ? other.top
            : gap <= 4
            ? bottom + math.max(0.0, gap)
            : math.max(other.top, bottom);
        updates[entry.key] = sibling.copyWith(y: top);
      }
    }
    var next = _activeZones.withElementBoxes(updates);
    if (zone == PlayerZone.data &&
        (id == MobilePlayerElementId.title ||
            id == MobilePlayerElementId.artist)) {
      final style = next.effectiveStyle(zone, id, lyrics: _lyricsScene);
      next = next.withElementStyle(id, style.copyWith(autoHeight: false));
    }
    setState(
      () => _commitZones(
        next,
        syncShared: PlayerZoneState.sharedZones.contains(zone),
      ),
    );
  }

  void _endElementResize({bool cancelled = false}) {
    final snapshot = _elementResizeStartSnapshot;
    _elementResizeStartSnapshot = null;
    if (snapshot == null) return;
    if (cancelled) {
      setState(() => _applySnapshot(snapshot));
      return;
    }
    final before = _lyricsScene ? snapshot.lyrics : snapshot.normal;
    if (_activeZones != before) {
      _rememberUndo(snapshot);
      HapticHelper.light(ref: ref);
    }
  }

  void _resetElementBoxes(PlayerZone zone) {
    if (_saving || _dragZone != null || _resizingZone != null) return;
    final state = _activeZones;
    final next = state.clearZoneElementBoxes(zone, lyrics: _lyricsScene);
    if (next == state) return;
    _pushUndo();
    HapticHelper.light(ref: ref);
    setState(
      () => _commitZones(
        next,
        syncShared: PlayerZoneState.sharedZones.contains(zone),
      ),
    );
  }

  void _moveZone(PlayerZone zone, int delta) {
    if (_saving || _dragZone != null || _resizingZone != null) return;
    final state = _activeZones;
    final order = List<PlayerZone>.of(state.order);
    final from = order.indexOf(zone);
    final to = from + delta;
    if (from < 0 || to < 0 || to >= order.length) return;
    _pushUndo();
    HapticHelper.light(ref: ref);
    order
      ..removeAt(from)
      ..insert(to, zone);
    setState(() {
      _commitZones(state.withOrder(order), syncOrder: true);
      _selected = zone;
    });
  }

  void _onSwipePreset(PlayerZone zone, double dx) {
    _changePreset(zone, dx < 0 ? 1 : -1);
  }

  void _deleteZone(PlayerZone zone) {
    if (_saving ||
        _dragZone != null ||
        _resizingZone != null ||
        PlayerZoneState.isMandatory(zone, lyrics: _lyricsScene)) {
      return;
    }
    final state = _activeZones;
    if (!state.order.contains(zone)) return;
    _pushUndo();
    HapticHelper.medium(ref: ref);
    final isShared = PlayerZoneState.sharedZones.contains(zone);
    setState(() {
      _commitZones(
        state.without(zone, lyrics: _lyricsScene),
        syncShared: isShared,
        syncSharedPresence: isShared,
      );
      if (_selected == zone) _selected = null;
      if (_focusedZone == zone) _focusedZone = null;
    });
  }

  void _addZone(PlayerZone zone) {
    if (_saving || _dragZone != null || _resizingZone != null) return;
    final state = _activeZones;
    if (state.order.contains(zone)) return;
    _pushUndo();
    HapticHelper.light(ref: ref);
    final isShared = PlayerZoneState.sharedZones.contains(zone);
    setState(() {
      _commitZones(
        state.withZone(zone, lyrics: _lyricsScene),
        syncOrder: isShared,
        syncShared: isShared,
        syncSharedPresence: isShared,
      );
      _selected = zone;
    });
  }

  void _clearAllZones() {
    if (_saving || _dragZone != null || _resizingZone != null) return;
    if (_activeZones.order.isEmpty) return;
    _pushUndo();
    HapticHelper.medium(ref: ref);
    setState(() {
      _commitZones(
        _activeZones.cleared(),
        syncSharedPresence: true,
      );
      _selected = null;
      _focusedZone = null;
    });
  }

  // ─────────────────────────────────────────────────────────────────────
  //  Изменение размера зоны (грип, шаг семантики, сброс)
  // ─────────────────────────────────────────────────────────────────────

  bool _changesGridPosition(double delta) =>
      delta.abs() >= MobilePlayerBounds.gridStep / 2;

  double _snapToGridValue(double value) =>
      (value / MobilePlayerBounds.gridStep).round() *
      MobilePlayerBounds.gridStep;

  void _startZoneResize(PlayerZone zone, Rect contentRect) {
    if (_saving || _dragZone != null) return;
    double? minTop;
    for (final frame
        in _lastComposition?.frames.values ?? const <ZoneFrame>[]) {
      if (minTop == null || frame.content.top < minTop) {
        minTop = frame.content.top;
      }
    }
    setState(() {
      _selected = zone;
      _resizingZone = zone;
      _resizeStartContent = contentRect;
      _resizePinnedStartY = minTop;
      _resizeAccum = Offset.zero;
      _resizeStartSnapshot = _snapshot;
    });
    HapticHelper.medium(ref: ref);
  }

  void _updateZoneResize(Offset delta) {
    final zone = _resizingZone;
    final start = _resizeStartContent;
    final snapshot = _resizeStartSnapshot;
    if (zone == null || start == null || snapshot == null) return;
    _resizeAccum += delta;
    final width = math.max(1.0, _contentWidth);
    final bounds = PlayerZoneComposer.boundsFor(
      zone,
      contentWidth: width,
      availableHeight: math.max(1.0, _availableHeight),
      lyrics: _lyricsScene,
      timeHeight: _lastTimeHeight(),
    );

    final baseState = _lyricsScene ? snapshot.lyrics : snapshot.normal;
    final currentSize = baseState.sizes[zone];
    final isShared = PlayerZoneState.sharedZones.contains(zone);
    PlayerZoneState next;
    if (bounds.square) {
      // Плавная 1:1 диагональ вместо скачущего dw = dx*2 vs dy.
      final dSide = (_resizeAccum.dx + _resizeAccum.dy) / 2;
      final rawSide = start.height + dSide;
      final side = (_snapToGrid
              ? (_changesGridPosition(dSide)
                    ? _snapToGridValue(rawSide)
                    : start.height)
              : rawSide)
          .clamp(bounds.minWidth, bounds.maxWidth)
          .toDouble();
      final isFull = side >= width - 1.0;
      final left = isFull
          ? 0.0
          : math.min(start.left, math.max(0.0, width - side)).toDouble();
      next = baseState.withSize(
        zone,
        PlayerZoneSize(
          widthFraction: isFull ? null : side / width,
          height: side,
          leftFraction: isFull || (left - (width - side) / 2).abs() <= 1.0
              ? null
              : left / width,
          top: currentSize?.top,
        ),
      );
    } else {
      // 1:1 следование правому нижнему углу за пальцем (без умножения dx на 2).
      final dx = _resizeAccum.dx;
      final dy = _resizeAccum.dy;
      final changeW = !_snapToGrid || _changesGridPosition(dx);
      final changeH = !_snapToGrid || _changesGridPosition(dy);
      final rawW = start.width + dx;
      final rawH = start.height + dy;
      final targetW = changeW
          ? (_snapToGrid ? _snapToGridValue(rawW) : rawW)
          : start.width;
      final targetH = changeH
          ? (_snapToGrid ? _snapToGridValue(rawH) : rawH)
          : start.height;
      final clampedW = targetW
          .clamp(bounds.minWidth, bounds.maxWidth)
          .toDouble();
      final clampedH = targetH
          .clamp(bounds.minHeight, bounds.maxHeight)
          .toDouble();
      final isFullW = clampedW >= width - 1.0;
      final left = isFullW
          ? 0.0
          : math.min(start.left, math.max(0.0, width - clampedW)).toDouble();
      final widthFraction = changeW
          ? (isFullW ? null : clampedW / width)
          : currentSize?.widthFraction;
      final leftFraction = changeW
          ? (isFullW || (left - (width - clampedW) / 2).abs() <= 1.0
                ? null
                : left / width)
          : currentSize?.leftFraction;
      final height = changeH ? clampedH : currentSize?.height;
      next = baseState.withSize(
        zone,
        PlayerZoneSize(
          widthFraction: widthFraction,
          height: height,
          leftFraction: leftFraction,
          top: currentSize?.top,
        ),
      );
      if (zone == PlayerZone.data && changeH) {
        final title = next.effectiveStyle(
          PlayerZone.data,
          MobilePlayerElementId.title,
          lyrics: _lyricsScene,
        );
        final artist = next.effectiveStyle(
          PlayerZone.data,
          MobilePlayerElementId.artist,
          lyrics: _lyricsScene,
        );
        next = next.withElementStyles({
          MobilePlayerElementId.title: title.copyWith(autoHeight: false),
          MobilePlayerElementId.artist: artist.copyWith(autoHeight: false),
        });
      }
    }

    setState(() => _commitZones(next, syncShared: isShared));
  }

  void _endZoneResize({bool cancelled = false}) {
    final zone = _resizingZone;
    final snapshot = _resizeStartSnapshot;
    if (zone == null || snapshot == null) {
      _clearResizeState();
      return;
    }
    if (cancelled) {
      setState(() => _applySnapshot(snapshot));
      _clearResizeState();
      return;
    }

    // Free mode: магнитное доведение правого края / ширины к соседним зонам.
    if (!_snapToGrid && _lastComposition != null) {
      final comp = _lastComposition!;
      final currentContent = comp.contentOf(zone);
      final currentSize = _activeZones.sizes[zone];
      if (currentContent != null && currentSize?.widthFraction != null) {
        final cw = math.max(1.0, _contentWidth);
        const threshold = MobilePlayerBounds.snapThreshold;
        double? snappedW;
        if ((currentContent.width - cw).abs() <= threshold) {
          snappedW = cw;
        } else {
          for (final frame in comp.frames.values) {
            if (frame.zone == zone) continue;
            if ((currentContent.width - frame.content.width).abs() <=
                threshold) {
              snappedW = frame.content.width;
              break;
            }
          }
        }
        if (snappedW != null) {
          final isFull = (snappedW - cw).abs() <= 1.0;
          final nextSize = currentSize!.copyWith(
            widthFraction: isFull ? null : snappedW / cw,
            clearWidth: isFull,
            clearLeft: isFull,
            height: zone == PlayerZone.artwork ? snappedW : null,
          );
          _commitZones(
            _activeZones.withSize(zone, nextSize),
            syncShared: PlayerZoneState.sharedZones.contains(zone),
          );
        }
      }
    }

    final before = _lyricsScene ? snapshot.lyrics : snapshot.normal;
    if (_activeZones != before) {
      _rememberUndo(snapshot);
      HapticHelper.light(ref: ref);
    }
    _clearResizeState();
  }

  void _clearResizeState() {
    if (!mounted) return;
    setState(() {
      _resizingZone = null;
      _resizeStartContent = null;
      _resizePinnedStartY = null;
      _resizeAccum = Offset.zero;
      _resizeStartSnapshot = null;
    });
  }

  void _stepZoneResize(PlayerZone zone, double dw, double dh) {
    if (_saving || _dragZone != null || _resizingZone != null) return;
    final content = _lastComposition?.contentOf(zone);
    if (content == null) return;
    final cw = math.max(1.0, _contentWidth);
    final bounds = PlayerZoneComposer.boundsFor(
      zone,
      contentWidth: cw,
      availableHeight: math.max(1.0, _availableHeight),
      lyrics: _lyricsScene,
      timeHeight: _lastTimeHeight(),
    );
    var next = _activeZones;
    if (bounds.square) {
      final dSide = dw != 0 ? dw : dh;
      final side = (content.height + dSide)
          .clamp(bounds.minWidth, bounds.maxWidth)
          .toDouble();
      next = next.withSize(zone, PlayerZoneSize(height: side));
    } else {
      final w = (content.width + dw)
          .clamp(bounds.minWidth, bounds.maxWidth)
          .toDouble();
      final h = (content.height + dh)
          .clamp(bounds.minHeight, bounds.maxHeight)
          .toDouble();
      final widthFraction = dw != 0
          ? ((w - cw).abs() <= 1.0 ? null : w / cw)
          : next.sizes[zone]?.widthFraction;
      final height = dh != 0 ? h : next.sizes[zone]?.height;
      next = next.withSize(
        zone,
        PlayerZoneSize(widthFraction: widthFraction, height: height),
      );
      if (zone == PlayerZone.data && dh != 0) {
        final title = next.effectiveStyle(
          PlayerZone.data,
          MobilePlayerElementId.title,
          lyrics: _lyricsScene,
        );
        final artist = next.effectiveStyle(
          PlayerZone.data,
          MobilePlayerElementId.artist,
          lyrics: _lyricsScene,
        );
        next = next.withElementStyles({
          MobilePlayerElementId.title: title.copyWith(autoHeight: false),
          MobilePlayerElementId.artist: artist.copyWith(autoHeight: false),
        });
      }
    }
    if (next == _activeZones) return;
    _pushUndo();
    HapticHelper.microTick(ref: ref);
    setState(
      () => _commitZones(
        next,
        syncShared: PlayerZoneState.sharedZones.contains(zone),
      ),
    );
  }

  void _resetZoneSize(PlayerZone zone) {
    if (_saving || _dragZone != null || _resizingZone != null) return;
    final state = _activeZones;
    final hasBoxes = state
        .elementsIn(zone, lyrics: _lyricsScene)
        .any((id) => state.elementBoxes.containsKey(id));
    if (!state.sizes.containsKey(zone) && !hasBoxes) return;
    _pushUndo();
    HapticHelper.light(ref: ref);
    var next = state.withSize(zone, null).clearZoneElementBoxes(
      zone,
      lyrics: _lyricsScene,
    );
    if (zone == PlayerZone.data) {
      final title = next.effectiveStyle(
        PlayerZone.data,
        MobilePlayerElementId.title,
        lyrics: _lyricsScene,
      );
      final artist = next.effectiveStyle(
        PlayerZone.data,
        MobilePlayerElementId.artist,
        lyrics: _lyricsScene,
      );
      next = next.withElementStyles({
        MobilePlayerElementId.title: title.copyWith(autoHeight: true),
        MobilePlayerElementId.artist: artist.copyWith(autoHeight: true),
      });
    }
    setState(
      () => _commitZones(
        next,
        syncShared: PlayerZoneState.sharedZones.contains(zone),
      ),
    );
  }

  double? _lastTimeHeight() =>
      _lastComposition?.layout[MobilePlayerElementId.elapsed].h;

  // ─────────────────────────────────────────────────────────────────────
  //  Перенос зон (сохранено как в текущем редакторе)
  // ─────────────────────────────────────────────────────────────────────

  void _startZoneDrag(PlayerZone zone, Rect rect) {
    if (_saving || _resizingZone != null) return;
    final frames = <PlayerZone, Rect>{
      for (final frame
          in _lastComposition?.frames.values ?? const <ZoneFrame>[])
        frame.zone: frame.rect,
    };
    final contentFrames = <PlayerZone, Rect>{
      for (final frame
          in _lastComposition?.frames.values ?? const <ZoneFrame>[])
        frame.zone: frame.content,
    };
    final order = List<PlayerZone>.of(_activeZones.order)
      ..sort(
        (a, b) =>
            (contentFrames[a]?.top ?? 0).compareTo(contentFrames[b]?.top ?? 0),
      );
    setState(() {
      _selected = zone;
      _focusedZone = null;
      _dragZone = zone;
      _dragStartRect = rect;
      _dragStartLayout = _lastComposition?.layout;
      _dragOffset = Offset.zero;
      _dragOriginalOrder = order;
      _dragTargetIndex = order.indexOf(zone);
      _dragLandingRect = null;
      _dragFrames = frames;
      _dragContentFrames = contentFrames;
      _dragStartSnapshot = _snapshot;
    });
    HapticHelper.medium(ref: ref);
  }

  Rect _rawZoneDragRect(
    Rect start,
    Offset offset,
    Map<PlayerZone, Rect> siblings,
  ) {
    final cw = math.max(1.0, _contentWidth);
    final ah = math.max(1.0, _availableHeight);
    final maxL = math.max(0.0, cw - start.width);
    final maxT = math.max(0.0, ah - start.height);
    var left = start.left + offset.dx;
    var top = start.top + offset.dy;
    if (_snapToGrid) {
      left = _snapToGridValue(left);
      top = _snapToGridValue(top);
    } else {
      const th = MobilePlayerBounds.snapThreshold;
      final center = (cw - start.width) / 2;
      if (left.abs() <= th) left = 0;
      if ((left - center).abs() <= th) left = center;
      if ((left - maxL).abs() <= th) left = maxL;
      for (final other in siblings.values) {
        if ((top - other.top).abs() <= th) top = other.top;
        if ((top + start.height - other.bottom).abs() <= th) {
          top = other.bottom - start.height;
        }
      }
    }
    return Rect.fromLTWH(
      left.clamp(0.0, maxL).toDouble(),
      top.clamp(0.0, maxT).toDouble(),
      start.width,
      start.height,
    );
  }

  bool _overlapsAnySibling(
    PlayerZone zone,
    Rect rect,
    Map<PlayerZone, Rect> siblings,
  ) {
    for (final entry in siblings.entries) {
      if (entry.key == zone) continue;
      final other = entry.value;
      final horizOverlap =
          rect.left < other.right - 0.5 && other.left < rect.right - 0.5;
      final vertOverlap =
          rect.top < other.bottom - 0.5 && other.top < rect.bottom - 0.5;
      if (horizOverlap && vertOverlap) return true;
    }
    return false;
  }

  PlayerZoneState _reorderedFreeZones(
    PlayerZoneState baseState,
    List<PlayerZone> original,
    PlayerZone zone,
    int targetIndex,
  ) {
    final originalIndex = original.indexOf(zone);
    if (originalIndex < 0) return baseState;
    final nextOrder = [...original]
      ..remove(zone)
      ..insert(targetIndex, zone);
    final lo = math.min(originalIndex, targetIndex);
    final hi = math.max(originalIndex, targetIndex);
    final startTop = _dragContentFrames[original[lo]]?.top ?? 0.0;
    final endLimit = hi + 1 < original.length
        ? _dragContentFrames[original[hi + 1]]?.top
        : null;
    final heights = <PlayerZone, double>{
      for (final z in nextOrder) z: _dragContentFrames[z]?.height ?? 0.0,
    };
    var spanHeight = 0.0;
    for (var i = lo; i <= hi; i++) {
      spanHeight += heights[nextOrder[i]]!;
    }
    final count = hi - lo;
    var gap = PlayerZoneComposer.gapZone;
    if (endLimit != null && count > 0) {
      final avail = endLimit - startTop - spanHeight;
      gap = avail >= 0 ? math.min(gap, avail / count) : 0.0;
    }
    final updates = <PlayerZone, PlayerZoneSize?>{};
    for (final z in nextOrder) {
      final frame = _dragContentFrames[z];
      final existing = baseState.sizes[z] ?? const PlayerZoneSize();
      if (frame != null && existing.top == null) {
        updates[z] = existing.copyWith(top: frame.top);
      }
    }
    var cursor = startTop;
    for (var i = lo; i <= hi; i++) {
      final z = nextOrder[i];
      final existing =
          updates[z] ?? baseState.sizes[z] ?? const PlayerZoneSize();
      updates[z] = existing.copyWith(top: math.max(0.0, cursor));
      cursor += heights[z]! + gap;
    }
    return baseState.withOrder(nextOrder).withSizes(updates);
  }

  Rect _computeZoneLandingRect(
    PlayerZone zone,
    Rect start,
    Offset offset,
    Map<PlayerZone, Rect> siblings,
  ) {
    final cw = math.max(1.0, _contentWidth);
    final ah = math.max(1.0, _availableHeight);
    final maxL = math.max(0.0, cw - start.width);
    final maxT = math.max(0.0, ah - start.height);
    final raw = _rawZoneDragRect(start, offset, siblings);
    final left = raw.left;
    var top = raw.top;

    // Если зона немного задевает соседа по вертикали (без перестановки),
    // прижимаем её к краю соседа, чтобы небольшой сдвиг не откатывался назад.
    for (final entry in siblings.entries) {
      if (entry.key == zone) continue;
      final other = entry.value;
      final horizOverlap =
          left < other.right - 0.5 && other.left < left + start.width - 0.5;
      final vertOverlap =
          top < other.bottom - 0.5 && other.top < top + start.height - 0.5;
      if (horizOverlap && vertOverlap) {
        if (offset.dy < 0 && other.bottom <= start.top + 1) {
          top = other.bottom;
        } else if (offset.dy > 0 && other.top >= start.bottom - 1) {
          top = other.top - start.height;
        } else {
          final up = other.top - start.height;
          final down = other.bottom;
          if ((top - up).abs() < (top - down).abs() && up >= 0) {
            top = up;
          } else if (down <= maxT) {
            top = down;
          } else {
            top = start.top;
          }
        }
      }
    }
    return Rect.fromLTWH(
      left.clamp(0.0, maxL).toDouble(),
      top.clamp(0.0, maxT).toDouble(),
      start.width,
      start.height,
    );
  }

  void _updateZoneDrag(Offset offset) {
    final zone = _dragZone;
    final original = _dragOriginalOrder;
    final startContent = _dragStartRect;
    final snapshot = _dragStartSnapshot;
    if (zone == null || original == null || startContent == null) return;
    final startFrame = _dragFrames[zone] ?? startContent;
    final startState = _lyricsScene
        ? (snapshot?.lyrics ?? _activeZones)
        : (snapshot?.normal ?? _activeZones);
    final freeMode = startState.hasCustomPositions;
    final siblings = {
      for (final entry in _dragContentFrames.entries)
        if (entry.key != zone) entry.key: entry.value,
    };
    final rawRect = _rawZoneDragRect(startContent, offset, siblings);
    final rawOverlapsSibling = _overlapsAnySibling(zone, rawRect, siblings);

    final centerY = startFrame.center.dy + offset.dy;
    var targetIndex = 0;
    for (final other in original) {
      if (other == zone) continue;
      final rect = _dragFrames[other] ?? _dragContentFrames[other];
      if (rect != null && rect.center.dy < centerY) targetIndex++;
    }
    final originalIndex = original.indexOf(zone);
    final movedEnough =
        (rawRect.top - startContent.top).abs() >= 4 ||
        (rawRect.left - startContent.left).abs() >= 4;

    if (!rawOverlapsSibling && (freeMode || targetIndex == originalIndex)) {
      // Case 1: Свободное размещение в пустом месте / зазоре без пересечения.
      final reverted = _dragTargetIndex != originalIndex;
      setState(() {
        _dragOffset = offset;
        if (reverted) {
          _dragTargetIndex = originalIndex;
          _setActiveZones(startState);
        }
        _dragLandingRect = movedEnough ? rawRect : null;
      });
      return;
    }

    if (targetIndex != originalIndex) {
      // Case 2: Перестановка через центр соседа (работает и в обычном, и в freeMode).
      final reordered = targetIndex != _dragTargetIndex;
      setState(() {
        _dragOffset = offset;
        if (reordered) {
          _dragTargetIndex = targetIndex;
          if (!freeMode) {
            final next = [...original]
              ..remove(zone)
              ..insert(targetIndex, zone);
            _setActiveZones(startState.withOrder(next));
          } else {
            _setActiveZones(
              _reorderedFreeZones(startState, original, zone, targetIndex),
            );
          }
        }
        _dragLandingRect = null;
      });
      if (reordered) HapticHelper.microTick(ref: ref);
      return;
    }

    // Case 3: Небольшой сдвиг к краю соседа без пересечения центра.
    final landing = _computeZoneLandingRect(
      zone,
      startContent,
      offset,
      siblings,
    );
    final landingMoved =
        (landing.top - startContent.top).abs() >= 4 ||
        (landing.left - startContent.left).abs() >= 4;
    setState(() {
      _dragOffset = offset;
      if (_dragTargetIndex != originalIndex) {
        _dragTargetIndex = originalIndex;
        _setActiveZones(startState);
      }
      _dragLandingRect = landingMoved ? landing : null;
    });
  }

  void _endZoneDrag(Offset offset) {
    final zone = _dragZone;
    final original = _dragOriginalOrder;
    final start = _dragStartRect;
    final snapshot = _dragStartSnapshot;
    if (zone == null || original == null || start == null) {
      _resetDrag();
      return;
    }
    final composition = _lastComposition;
    final moved = start.translate(offset.dx, offset.dy);
    final inside =
        composition == null ||
        (moved.center.dx >= 0 &&
            moved.center.dx <= composition.contentWidth &&
            moved.center.dy >= 0 &&
            moved.center.dy <= composition.availableHeight);
    final startState = _lyricsScene
        ? (snapshot?.lyrics ?? _activeZones)
        : (snapshot?.normal ?? _activeZones);
    final cw = math.max(1.0, _contentWidth);
    final isShared = PlayerZoneState.sharedZones.contains(zone);

    if (!inside) {
      setState(() {
        if (snapshot != null) {
          _applySnapshot(snapshot);
        } else {
          _setActiveZones(_activeZones.withOrder(original));
        }
        _selected = zone;
      });
      HapticHelper.weak(ref: ref);
      _resetDrag();
      return;
    }

    final reordered = !listEquals(_activeZones.order, original);
    if (reordered) {
      var next = _activeZones;
      // Для суженных зон сохраняем горизонтальный сдвиг при перестановке.
      if (start.width < cw - 1.0 && offset.dx.abs() >= 8) {
        var left = (start.left + offset.dx)
            .clamp(0.0, math.max(0.0, cw - start.width))
            .toDouble();
        final center = (cw - start.width) / 2;
        if ((left - center).abs() <= 14) left = center;
        if (left <= 14) left = 0;
        if ((left - (cw - start.width)).abs() <= 14) left = cw - start.width;
        final existing = next.sizes[zone] ?? const PlayerZoneSize();
        next = next.withSize(
          zone,
          existing.copyWith(
            leftFraction: (left - center).abs() <= 1.0 ? null : left / cw,
            clearLeft: (left - center).abs() <= 1.0,
          ),
        );
      }
      if (snapshot != null) _rememberUndo(snapshot);
      setState(() {
        _commitZones(next, syncOrder: true, syncShared: isShared);
        _selected = zone;
      });
      HapticHelper.light(ref: ref);
      _resetDrag();
      return;
    }

    // Небольшой сдвиг или свободное перетаскивание без смены порядка:
    // сохраняем точные координаты вместо отката назад!
    final siblings = {
      for (final entry in _dragContentFrames.entries)
        if (entry.key != zone) entry.key: entry.value,
    };
    final rawRect = _rawZoneDragRect(start, offset, siblings);
    final rawOverlaps = _overlapsAnySibling(zone, rawRect, siblings);
    final landing = rawOverlaps
        ? _computeZoneLandingRect(zone, start, offset, siblings)
        : rawRect;
    final movedY = (landing.top - start.top).abs() >= 4;
    final movedX = start.width < cw - 1.0 && (landing.left - start.left).abs() >= 4;

    if (movedY || movedX) {
      final sizeUpdates = <PlayerZone, PlayerZoneSize?>{};
      if (movedY) {
        for (final z in startState.order) {
          final frame = _dragContentFrames[z];
          if (frame == null) continue;
          final existing = startState.sizes[z] ?? const PlayerZoneSize();
          if (z != zone && existing.top == null) {
            sizeUpdates[z] = existing.copyWith(top: frame.top);
          }
        }
      }
      final existing = startState.sizes[zone] ?? const PlayerZoneSize();
      final center = (cw - start.width) / 2;
      final keepCentered =
          !movedX && existing.leftFraction == null ||
          (movedX && (landing.left - center).abs() <= 1.0);
      sizeUpdates[zone] = existing.copyWith(
        top: movedY ? landing.top : existing.top,
        leftFraction: keepCentered ? null : landing.left / cw,
        clearLeft: keepCentered,
      );
      var next = startState.withSizes(sizeUpdates);
      if (movedY) {
        // Держим порядок синхронизированным с вертикальным положением зон.
        final nextOrder = List<PlayerZone>.of(next.order)
          ..sort((a, b) {
            final ay = a == zone
                ? landing.top
                : (next.sizes[a]?.top ?? _dragContentFrames[a]?.top ?? 0);
            final by = b == zone
                ? landing.top
                : (next.sizes[b]?.top ?? _dragContentFrames[b]?.top ?? 0);
            return ay.compareTo(by);
          });
        next = next.withOrder(nextOrder);
      }
      if (snapshot != null) _rememberUndo(snapshot);
      setState(() {
        _commitZones(next, syncOrder: movedY, syncShared: isShared);
        _selected = zone;
      });
      HapticHelper.light(ref: ref);
    }
    _resetDrag();
  }

  void _resetDrag() {
    if (!mounted) return;
    setState(() {
      _dragZone = null;
      _dragStartRect = null;
      _dragStartLayout = null;
      _dragOffset = Offset.zero;
      _dragOriginalOrder = null;
      _dragFrames = const {};
      _dragContentFrames = const {};
      _dragTargetIndex = null;
      _dragLandingRect = null;
      _dragStartSnapshot = null;
    });
  }

  // ─────────────────────────────────────────────────────────────────────
  //  Пилюля
  // ─────────────────────────────────────────────────────────────────────

  void _startPillDrag(Size scene) {
    _pillPosition = clampPlayerEditorPill(
      _pillPosition ?? defaultPlayerEditorPillPosition(scene),
      scene,
    );
    HapticHelper.medium(ref: ref);
  }

  void _updatePillDrag(Offset delta, Size scene) {
    final current = _pillPosition;
    if (current == null) return;
    setState(() {
      _pillPosition = clampPlayerEditorPill(current + delta, scene);
    });
  }

  void _endPillDrag() {
    final position = _pillPosition;
    if (position == null) return;
    final store = ref.read(playerEditorPillStoreProvider);
    unawaited(
      store
          .save(PlayerEditorPillPosition(dx: position.dx, dy: position.dy))
          .catchError((Object error) {
            debugPrint('PlayerEditorPill: write failed: $error');
          }),
    );
  }

  // ─────────────────────────────────────────────────────────────────────
  //  Сохранение и выход
  // ─────────────────────────────────────────────────────────────────────

  bool _validateBeforeSave() {
    final l = context.l10n;
    if (!_normalZones
            .appliedElements(lyrics: false)
            .contains(MobilePlayerElementId.playPause) ||
        !_lyricsZones
            .appliedElements(lyrics: true)
            .contains(MobilePlayerElementId.playPause)) {
      showErrorSnack(context, l.playerEditorMissingPlayPause);
      return false;
    }
    if (!_lyricsZones.order.contains(PlayerZone.lyricsPanel)) {
      showErrorSnack(context, l.playerEditorMissingLyricsPanel);
      return false;
    }
    return true;
  }

  Future<void> _save() async {
    if (_saving) return;
    final normalChanged = _normalZones != _loadedNormal;
    final lyricsChanged = _lyricsZones != _loadedLyrics;
    final themeChanged = _configId != _savedConfigId;
    if (!normalChanged && !lyricsChanged && !themeChanged) return;
    if ((normalChanged || lyricsChanged) && !_validateBeforeSave()) return;
    final item = _itemFor(ref.read(listenHistoryProvider));
    setState(() => _saving = true);
    try {
      final notifier = ref.read(mobilePlayerLayoutProvider.notifier);
      final normal = normalChanged
          ? _composeScene(item: item, lyrics: false).layout
          : _baseNormal;
      final lyrics = lyricsChanged
          ? _composeScene(item: item, lyrics: true, zones: _lyricsZones).layout
          : _baseLyrics;
      if (normalChanged || lyricsChanged) {
        await notifier.applyToConfig(_configId, normal, lyricsLayout: lyrics);
      } else if (_configId == MobilePlayerLayoutConfig.initialId) {
        await notifier.resetToInitial();
      } else {
        await notifier.activateConfig(_configId);
      }
      if (!mounted) return;
      final active = ref.read(mobilePlayerLayoutProvider).activeConfig;
      setState(() {
        _saving = false;
        _configId = active.id;
        _savedConfigId = active.id;
        _baseNormal = normal;
        _baseLyrics = lyrics;
        _savedBaseNormal = normal;
        _savedBaseLyrics = lyrics;
        _savedNormal = _normalZones;
        _savedLyrics = _lyricsZones;
        _loadedNormal = _normalZones;
        _loadedLyrics = _lyricsZones;
        _undo.clear();
        _redo.clear();
      });
      showSuccessSnack(context, context.l10n.playerLayoutSaved);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      showErrorSnack(context, context.l10n.playerLayoutSaveFailed);
    }
  }

  Future<bool> _saveAsNew(String name) async {
    if (_saving) return false;
    if (!_validateBeforeSave()) return false;
    final item = _itemFor(ref.read(listenHistoryProvider));
    setState(() => _saving = true);
    try {
      final notifier = ref.read(mobilePlayerLayoutProvider.notifier);
      final normal = _composeScene(item: item, lyrics: false).layout;
      final lyrics = _composeScene(
        item: item,
        lyrics: true,
        zones: _lyricsZones,
      ).layout;
      final newId = await notifier.saveAsNew(
        name,
        normal,
        activate: true,
        lyricsLayout: lyrics,
      );
      if (!mounted) return false;
      setState(() {
        _saving = false;
        _configId = newId;
        _savedConfigId = newId;
        _baseNormal = normal;
        _baseLyrics = lyrics;
        _savedBaseNormal = normal;
        _savedBaseLyrics = lyrics;
        _savedNormal = _normalZones;
        _savedLyrics = _lyricsZones;
        _loadedNormal = _normalZones;
        _loadedLyrics = _lyricsZones;
        _undo.clear();
        _redo.clear();
      });
      showSuccessSnack(context, context.l10n.playerLayoutSaved);
      return true;
    } catch (_) {
      if (!mounted) return false;
      setState(() => _saving = false);
      showErrorSnack(context, context.l10n.playerLayoutSaveFailed);
      return false;
    }
  }

  PlayerZoneComposition _composeScene({
    required MediaItem item,
    required bool lyrics,
    PlayerZoneState? zones,
    double? pinnedStartY,
    bool requireLyricsPanel = true,
  }) {
    final sceneZones = zones ?? (lyrics ? _lyricsZones : _normalZones);
    final contentWidth = math.max(1.0, _contentWidth);
    final availableHeight = math.max(1.0, _availableHeight);
    final probe = PlayerZoneComposer.compose(
      sceneZones,
      PlayerZoneMetrics(
        contentWidth: contentWidth,
        availableHeight: availableHeight,
        dataHeight: lyrics ? PlayerZoneComposer.lyricsDataHeight : 0,
      ),
      lyrics: lyrics,
      requireLyricsPanel: requireLyricsPanel,
      pinnedStartY: pinnedStartY,
    );
    final heights = _textHeights(item: item, layout: probe.layout, lyrics: lyrics);
    PlayerZoneComposition compose(double height) => PlayerZoneComposer.compose(
      sceneZones,
      _sceneMetrics(contentWidth, height, heights, lyrics: lyrics),
      lyrics: lyrics,
      requireLyricsPanel: requireLyricsPanel,
      pinnedStartY: pinnedStartY,
    );

    final scene = compose(availableHeight);
    final requiredHeight = scene.frames.values.fold(
      availableHeight,
      (height, frame) => math.max(height, frame.rect.bottom),
    );
    return requiredHeight > availableHeight ? compose(requiredHeight) : scene;
  }

  Map<MobilePlayerElementId, double> _textHeights({
    required MediaItem item,
    required MobilePlayerLayout layout,
    required bool lyrics,
  }) {
    final width = math.max(1.0, _contentWidth);
    String part(MobilePlayerElementId id) {
      final p = layout[id];
      return '${p.variant}:${p.w.toStringAsFixed(4)}:${p.h.toStringAsFixed(1)}:${p.align}:${p.overflow}:${p.timeMode}:${p.autoHeight}';
    }

    final key = [
      lyrics ? 'L' : 'N',
      width.toStringAsFixed(2),
      MediaQuery.textScalerOf(context).scale(14).toStringAsFixed(2),
      item.id,
      item.title,
      item.artist ?? '',
      part(MobilePlayerElementId.title),
      part(MobilePlayerElementId.artist),
      part(MobilePlayerElementId.elapsed),
      part(MobilePlayerElementId.remaining),
    ].join('|');
    final cached = _textHeightCache[key];
    if (cached != null) return cached;
    final measured = measurePlayerLayoutTextHeights(
      context: context,
      layout: layout,
      item: item,
      contentWidth: width,
    );
    if (_textHeightCache.length >= 32) _textHeightCache.clear();
    _textHeightCache[key] = measured;
    return measured;
  }

  Future<bool> _applySavedConfig(MobilePlayerLayoutConfig config) async {
    if (_saving) return false;
    final normal =
        config.layout.zones?.normalized(
          lyrics: false,
          fillMissing: false,
          requireLyricsPanel: false,
        ) ??
        PlayerZoneState.fromLayout(config.layout, lyrics: false);
    final lyricsLayout =
        config.lyricsLayout ?? MobilePlayerLayoutTemplates.lyrics();
    final rawLyrics =
        config.lyricsLayout?.zones?.normalized(
          lyrics: true,
          fillMissing: false,
        ) ??
        PlayerZoneState.fromLayout(lyricsLayout, lyrics: true);
    final lyrics = config.lyricsLayout == null
        ? rawLyrics.withSharedFrom(
            normal,
            sourceLyrics: false,
            targetLyrics: true,
            syncOrder: true,
            syncSharedPresence: true,
          )
        : rawLyrics;
    setState(() {
      _configId = config.id;
      _baseNormal = config.layout;
      _baseLyrics = lyricsLayout;
      _loadedNormal = normal;
      _normalZones = normal;
      _loadedLyrics = lyrics;
      _lyricsZones = lyrics;
      _undo.clear();
      _redo.clear();
      _selected = null;
      _focusedZone = null;
    });
    return true;
  }

  Future<bool> _confirmDiscard() async {
    final colors = ref.read(animatedPaletteProvider);
    final l = context.l10n;
    final discard = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: colors.elevated,
        title: Text(
          l.playerEditorDiscardTitle,
          style: TextStyle(color: colors.textPrimary, fontSize: 16),
        ),
        content: Text(
          l.playerEditorDiscardBody,
          style: TextStyle(color: colors.textSecondary, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: Text(
              l.playerEditorKeepEditing,
              style: TextStyle(color: colors.textSecondary),
            ),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            style: FilledButton.styleFrom(backgroundColor: colors.accent),
            child: Text(
              l.playerEditorCancelAll,
              style: TextStyle(color: colors.textPrimary),
            ),
          ),
        ],
      ),
    );
    return discard ?? false;
  }

  Future<void> _requestClose() async {
    if (_saving) return;
    if (_focusedZone != null) {
      _closeZoneFocus();
      return;
    }
    if (_dirty && !await _confirmDiscard()) return;
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  void _back() {
    unawaited(_requestClose());
  }

  // ─────────────────────────────────────────────────────────────────────
  //  Данные, уведомления и подписи
  // ─────────────────────────────────────────────────────────────────────

  MediaItem _itemFor(AsyncValue<List<HistoryEntry>> history) {
    final preview = widget.previewItem;
    if (preview != null) return preview;
    final entries = history.valueOrNull;
    if (entries != null && entries.isNotEmpty) {
      return PlayerConversions.toMediaItem(entries.first.track);
    }
    return _sampleItem(context);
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

  PlayerZoneMetrics _sceneMetrics(
    double contentWidth,
    double availableHeight,
    Map<MobilePlayerElementId, double> heights, {
    bool lyrics = false,
  }) {
    final titleHeight = heights[MobilePlayerElementId.title] ?? 0;
    final artistHeight = heights[MobilePlayerElementId.artist] ?? 0;
    return PlayerZoneMetrics(
      contentWidth: contentWidth,
      availableHeight: availableHeight,
      dataHeight: lyrics
          ? math.max(PlayerZoneComposer.lyricsDataHeight, titleHeight + artistHeight + 6)
          : titleHeight + artistHeight,
      titleHeight: titleHeight,
      artistHeight: artistHeight,
      timeHeight: heights[MobilePlayerElementId.elapsed],
    );
  }

  String _presetLabel(PlayerZone zone, int preset) {
    final l = context.l10n;
    if (zone == PlayerZone.bottom) {
      return switch (preset) {
        1 => l.playerEditorPresetCircles,
        2 => l.playerEditorPresetIconOnly,
        3 => l.playerEditorPresetPills,
        4 => l.playerEditorPresetOutline,
        _ => l.playerEditorDefaultLayout,
      };
    }
    final spec = PlayerZoneComposer.specForZone(zone, lyrics: _lyricsScene);
    final id = switch (zone) {
      PlayerZone.artwork => MobilePlayerElementId.artwork,
      PlayerZone.data => MobilePlayerElementId.title,
      PlayerZone.controls => MobilePlayerElementId.playPause,
      PlayerZone.slider => MobilePlayerElementId.track,
      PlayerZone.bottom => MobilePlayerElementId.repeat,
      PlayerZone.lyricsPanel => MobilePlayerElementId.lyricsPanel,
    };
    final variant = spec.preset(preset).styles[id]?.variant ?? '';
    return _variantLabel(context, id, variant);
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(animatedPaletteProvider);
    final player = ref.watch(playerServiceProvider);
    final history = ref.watch(listenHistoryProvider);
    final library = ref.watch(mobilePlayerLayoutProvider);
    final notice = _noticeText(library);
    final item = _itemFor(history);
    final background = ref.watch(
      appThemeModeProvider.select((mode) => mode.playerBackground),
    );
    final artworkUrl = item.artUri?.toString();

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        unawaited(_requestClose());
      },
      child: Scaffold(
        backgroundColor: colors.background,
        // The naming dialog owns the keyboard. Save the full player viewport.
        resizeToAvoidBottomInset: false,
        body: SafeArea(
          top: true,
          bottom: true,
          maintainBottomViewPadding: true,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final size = Size(constraints.maxWidth, constraints.maxHeight);
              final contentWidth = math.max(
                1.0,
                math.min(
                  size.width - MobilePlayerBounds.contentPadding * 2,
                  480.0,
                ),
              );
              final availableHeight = math.max(
                1.0,
                size.height -
                    PlayerZoneComposer.sceneTopInset -
                    PlayerZoneComposer.sceneBottomInset,
              );
              _contentWidth = contentWidth;
              _availableHeight = availableHeight;
              final composition = _composeScene(
                item: item,
                lyrics: _lyricsScene,
                requireLyricsPanel: false,
                pinnedStartY: _resizingZone != null ? _resizePinnedStartY : null,
              );
              _lastComposition = composition;
              final sceneLeft = (size.width - contentWidth) / 2;
              final sceneTop = PlayerZoneComposer.sceneTopInset;
              final sceneHeight =
                  composition.availableHeight +
                  sceneTop +
                  PlayerZoneComposer.sceneBottomInset;
              final scale = size.height / sceneHeight;
              final selected = _selected;
              final focused = _focusedZone;
              final deleteFrame =
                  focused != null ||
                      selected == null ||
                      PlayerZoneState.isMandatory(
                        selected,
                        lyrics: _lyricsScene,
                      ) ||
                      _dragZone != null ||
                      _resizingZone != null
                  ? null
                  : composition.frameOf(selected);
              final deleteCenter = deleteFrame == null
                  ? null
                  : Offset(
                      math.min(
                        size.width / 2 +
                            (deleteFrame.right - contentWidth / 2) * scale,
                        size.width -
                            PlayerEditorZoneDeleteBadge.badgeSize / 2,
                      ),
                      math.max(
                        (sceneTop + deleteFrame.top) * scale,
                        PlayerEditorZoneDeleteBadge.badgeSize / 2,
                      ),
                    );
              final duration = item.duration ?? _kSampleDuration;
              final playback = PlayerLayoutPlayback.preview(
                playing: false,
                loading: false,
                position: Duration(
                  milliseconds: (duration.inMilliseconds * 0.36).round(),
                ),
                duration: duration,
                loopMode: LoopMode.off,
                dragFraction: _previewDragFraction,
                previewPeaks: PlayerLayoutPlayback.samplePeaks,
                previewTouchMarker: true,
              );
              final pillSize = PlayerEditorPillMetrics.sizeFor(size);
              final pillPosition = clampPlayerEditorPill(
                _pillPosition ?? defaultPlayerEditorPillPosition(size),
                size,
              );
              final pill = pillPosition & pillSize;
              final pillHorizontal =
                  pillSize.height == PlayerEditorPillMetrics.width;
              final hintBelow = pill.center.dy <= size.height / 2;
              final hintOnRight = pill.center.dx <= size.width / 2;
              final lyricsChild = _lyricsScene
                  ? IgnorePointer(
                      child: KeyedSubtree(
                        key: _lyricsFieldKey,
                        child: PlayerLyricsField(
                          colors: colors,
                          item: item,
                          player: player,
                          service: ref.read(lyricsServiceProvider),
                          compact:
                              composition
                                  .layout[MobilePlayerElementId.lyricsPanel]
                                  .variant ==
                              PlayerElementVariants.lyricsPanelCompact,
                        ),
                      ),
                    )
                  : null;
              final bannerText =
                  focused == null && !_dirty && _selected == null
                  ? (notice ?? context.l10n.playerEditorGestureHint)
                  : (focused == null ? notice : null);

              return Stack(
                children: [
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
                      artworkOpacity: _lyricsScene ? 0 : 1,
                      timingOffset: ref.watch(
                        lyricsTimingProvider.select((s) => s.offset),
                      ),
                      child: const SizedBox.expand(),
                    ),
                  ),
                  Positioned.fill(
                    child: ExcludeSemantics(
                      excluding: focused != null,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: SizedBox(
                          width: size.width,
                          height: sceneHeight,
                          child: PlayerEditorScene(
                            composition: composition,
                            emptyStateInsets: EdgeInsets.only(
                              left: !pillHorizontal && hintOnRight ? pill.right + 12 : 0,
                              right: !pillHorizontal && !hintOnRight ? size.width - pill.left + 12 : 0,
                              top: pillHorizontal && hintBelow ? pill.bottom + 12 : 0,
                              bottom: pillHorizontal && !hintBelow ? size.height - pill.top + 12 : 0,
                            ),
                            sceneLeft: sceneLeft,
                            sceneTop: sceneTop,
                            colors: colors,
                            item: item,
                            player: player,
                            playback: playback,
                            queueCtrl: _queueCtrl,
                            lyricsScene: _lyricsScene,
                            lyricsChild: lyricsChild,
                            selected: focused == null ? _selected : null,
                            dragZone: _dragZone,
                            dragOffset: _dragOffset,
                            dragStartRect: _dragStartRect,
                            dragLayout: _dragStartLayout,
                            dragLandingRect: _dragLandingRect,
                            snapToGrid: _snapToGrid,
                            resizingZone: _resizingZone,
                            onResizeStart: _startZoneResize,
                            onResizeUpdate: (d) => _updateZoneResize(d / scale),
                            onResizeEnd: _endZoneResize,
                            onResizeStep: _stepZoneResize,
                            onResetSize: _resetZoneSize,
                            onOpenZonesSheet: () => showPlayerEditorZonesSheet(
                              context,
                              zones: _addableZones,
                              onAdd: _addZone,
                              lyricsScene: _lyricsScene,
                              onSelectScene: _setScene,
                            ),
                            onSelect: _handleZoneTap,
                            onClearSelection: _clearSelection,
                            onLyricsTap: _toggleScene,
                            onZoneLongPressStart: _startZoneDrag,
                            onZoneLongPressMove: (d) =>
                                _updateZoneDrag(d / scale),
                            onZoneLongPressEnd: (d) => _endZoneDrag(d / scale),
                            onSwipePreset: _onSwipePreset,
                            onMoveZone: _moveZone,
                            zoneLabel: (zone) =>
                                playerEditorZoneLabel(context, zone),
                            presetLabel: _presetLabel,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (bannerText != null)
                    Positioned(
                      left: pillHorizontal
                          ? 12
                          : (hintOnRight ? pill.right + 12 : 12),
                      right: pillHorizontal
                          ? 12
                          : (hintOnRight ? 12 : size.width - pill.left + 12),
                      top: pillHorizontal
                          ? (hintBelow ? pill.bottom + 8 : null)
                          : PlayerZoneComposer.sceneTopInset + 4,
                      bottom: pillHorizontal && !hintBelow
                          ? size.height - pill.top + 8
                          : null,
                      child: IgnorePointer(
                        child: Container(
                          key: notice != null
                              ? const Key('player_layout_notice')
                              : null,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: colors.elevated.withValues(alpha: 0.9),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            bannerText,
                            style: TextStyle(
                              color: notice != null
                                  ? colors.accent
                                  : colors.textSecondary,
                              fontSize: 11,
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (focused == null)
                    Positioned(
                      left: pillPosition.dx - PlayerEditorPillMetrics.grabMargin,
                      top: pillPosition.dy - PlayerEditorPillMetrics.grabMargin,
                      child: GestureDetector(
                        key: const Key('player_editor_pill_drag'),
                        behavior: HitTestBehavior.opaque,
                        dragStartBehavior: DragStartBehavior.down,
                        onPanStart: (_) => _startPillDrag(size),
                        onPanUpdate: (details) =>
                            _updatePillDrag(details.delta, size),
                        onPanEnd: (_) => _endPillDrag(),
                        onPanCancel: _endPillDrag,
                        child: Padding(
                          padding: const EdgeInsets.all(
                            PlayerEditorPillMetrics.grabMargin,
                          ),
                          child: PlayerEditorPill(
                            colors: colors,
                            size: pillSize,
                            canUndo: _undo.isNotEmpty,
                            canRedo: _redo.isNotEmpty,
                            dirty: _dirty,
                            saving: _saving,
                            snapToGrid: _snapToGrid,
                            canClear: _activeZones.order.isNotEmpty,
                            onUndo: _undoDraft,
                            onRedo: _redoDraft,
                            onUndoAll: _discardAll,
                            onToggleGrid: _toggleGrid,
                            onClearAll: _clearAllZones,
                            onAdd: () => showPlayerEditorZonesSheet(
                              context,
                              zones: _addableZones,
                              onAdd: _addZone,
                              lyricsScene: _lyricsScene,
                              onSelectScene: _setScene,
                            ),
                            onThemes: () => showPlayerEditorThemesSheet(
                              context,
                              currentConfigId: _configId,
                              onApply: _applySavedConfig,
                              onSaveAsNew: _saveAsNew,
                            ),
                            onDone: _save,
                            onBack: _back,
                          ),
                        ),
                      ),
                    ),
                  if (deleteCenter != null)
                    Positioned(
                      left:
                          deleteCenter.dx -
                          PlayerEditorZoneDeleteBadge.hitSize / 2,
                      top:
                          deleteCenter.dy -
                          PlayerEditorZoneDeleteBadge.hitSize / 2,
                      child: PlayerEditorZoneDeleteBadge(
                        colors: colors,
                        label: context.l10n.playerEditorDeleteZone,
                        onDelete: () => _deleteZone(_selected!),
                      ),
                    ),
                  if (focused != null)
                    PlayerEditorFocusOverlay(
                      zone: focused,
                      zoneState: _activeZones,
                      composition: composition,
                      colors: colors,
                      item: item,
                      player: player,
                      playback: playback,
                      queueCtrl: _queueCtrl,
                      lyricsScene: _lyricsScene,
                      snapToGrid: _snapToGrid,
                      canRemoveZone: !PlayerZoneState.isMandatory(
                        focused,
                        lyrics: _lyricsScene,
                      ),
                      onClose: _closeZoneFocus,
                      onRemoveElement: (id) =>
                          _removeElementFromZone(focused, id),
                      onAddElement: (id) => _addElementToZone(focused, id),
                      onResizeZone: () => _enterResizeMode(focused),
                      onResetSize: () => _resetZoneSize(focused),
                      onResetElementBoxes: () => _resetElementBoxes(focused),
                      onCycleElementVariant: (id, delta) =>
                          _cycleElementVariant(focused, id, delta),
                      onSetElementStyle: (id, style) =>
                          _setZoneElementStyle(focused, id, style),
                      onSetElementStyles: (styles) =>
                          _setZoneElementStyles(focused, styles),
                      onMoveElement: (id, targetRect, currentRects, swapWith) =>
                          _moveElementInZone(
                            focused,
                            id,
                            targetRect,
                            currentRects,
                            swapWith,
                          ),
                      onResizeElementStart: (id, currentRects) =>
                          _startElementResize(focused, id, currentRects),
                      onResizeElementUpdate:
                          (id, newSize, startRect, currentRects) =>
                              _updateElementResize(
                                focused,
                                id,
                                newSize,
                                startRect,
                                currentRects,
                              ),
                      onResizeElementEnd: _endElementResize,
                      elementLabel: (id) => _elementLabel(context, id),
                      variantLabel: (id, variant) =>
                          _variantLabel(context, id, variant),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

@immutable
class _EditorSnapshot {
  const _EditorSnapshot({
    required this.normal,
    required this.lyrics,
    required this.scene,
    required this.selected,
    required this.configId,
    required this.baseNormal,
    required this.baseLyrics,
    required this.loadedNormal,
    required this.loadedLyrics,
  });

  final PlayerZoneState normal;
  final PlayerZoneState lyrics;
  final bool scene;
  final PlayerZone? selected;
  final String configId;
  final MobilePlayerLayout baseNormal;
  final MobilePlayerLayout baseLyrics;
  final PlayerZoneState loadedNormal;
  final PlayerZoneState loadedLyrics;
}

String _elementLabel(BuildContext context, MobilePlayerElementId id) {
  final l = context.l10n;
  return switch (id) {
    MobilePlayerElementId.artwork => l.layoutElementArtwork,
    MobilePlayerElementId.title => l.layoutElementTitle,
    MobilePlayerElementId.artist => l.layoutElementArtist,
    MobilePlayerElementId.previous => l.layoutElementPrevious,
    MobilePlayerElementId.playPause => l.layoutElementPlayPause,
    MobilePlayerElementId.next => l.layoutElementNext,
    MobilePlayerElementId.repeat => l.layoutElementRepeat,
    MobilePlayerElementId.lyrics => l.layoutElementLyrics,
    MobilePlayerElementId.queue => l.layoutElementQueue,
    MobilePlayerElementId.more => l.layoutElementMore,
    MobilePlayerElementId.track => l.layoutElementTrack,
    MobilePlayerElementId.marker => l.layoutElementMarker,
    MobilePlayerElementId.elapsed => l.layoutElementElapsed,
    MobilePlayerElementId.remaining => l.layoutElementRemaining,
    MobilePlayerElementId.lyricsPanel => l.playerLayoutLyricsPanel,
    MobilePlayerElementId.shuffle => l.layoutElementShuffle,
    MobilePlayerElementId.sleepTimer => l.layoutElementSleepTimer,
    MobilePlayerElementId.details => l.layoutElementDetails,
    MobilePlayerElementId.addToPlaylist => l.layoutElementAddToPlaylist,
    MobilePlayerElementId.editLyrics => l.layoutElementEditLyrics,
    MobilePlayerElementId.download => l.layoutElementDownload,
  };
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
    case MobilePlayerElementId.shuffle:
    case MobilePlayerElementId.sleepTimer:
    case MobilePlayerElementId.details:
    case MobilePlayerElementId.addToPlaylist:
    case MobilePlayerElementId.editLyrics:
    case MobilePlayerElementId.download:
      return switch (variant) {
        PlayerElementVariants.actionCircle => l.layoutActionCircle,
        PlayerElementVariants.actionOutlineSquare =>
          l.layoutActionOutlineSquare,
        PlayerElementVariants.actionPill => l.layoutActionPill,
        PlayerElementVariants.controlIconOnly => l.layoutControlIconOnly,
        _ => variant,
      };
  }
}
