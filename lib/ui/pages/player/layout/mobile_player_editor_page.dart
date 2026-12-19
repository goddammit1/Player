// lib/ui/pages/player/layout/mobile_player_editor_page.dart
//
// Редактор раскладки мобильного плеера: сцена из пяти зон.
//
// Пользователь не двигает элементы по одному: он меняет порядок зон и
// пресет каждой зоны, а геометрию считает `PlayerZoneComposer`. Черновик
// живёт в состоянии страницы; done пишет обе сцены одной операцией через
// провайдер, back просто закрывает страницу.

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
import 'editor/player_editor_pill.dart';
import 'editor/player_editor_scene.dart';
import 'editor/player_editor_sheets.dart';
import 'player_layout_canvas.dart';
import 'player_layout_playback.dart';

const _kSampleDuration = Duration(minutes: 2, seconds: 15);

/// Пример трека для пустой истории. Подписи локализованы, чтобы редактор не
/// показывал английский текст в русском интерфейсе.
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
  late PlayerZoneState _normalZones;
  late PlayerZoneState _lyricsZones;

  /// Зоны, которые сейчас лежат в хранилище. Нужны, чтобы «отменить всё»
  /// возвращало именно сохранённое состояние, включая выбранную тему.
  late PlayerZoneState _savedNormal;
  late PlayerZoneState _savedLyrics;
  late String _configId;
  late final QueueSheetController _queueCtrl;

  late String _savedConfigId;
  late MobilePlayerLayout _savedBaseNormal;
  late MobilePlayerLayout _savedBaseLyrics;

  /// Зоны конфига, загруженного в черновик. Пользовательская правка — это
  /// отличие от них, а не от сохранённой сцены: выбор темы сам по себе
  /// меняет зоны и не должен пересобирать выбранный конфиг.
  late PlayerZoneState _loadedNormal;
  late PlayerZoneState _loadedLyrics;

  /// Раскладки выбранного в черновике конфига: неизменённую сцену `done`
  /// записывает как есть, не пересобирая её композером.
  late MobilePlayerLayout _baseNormal;
  late MobilePlayerLayout _baseLyrics;

  bool _lyricsScene = false;
  bool _saving = false;
  PlayerZone? _selected;

  final _undo = <_EditorSnapshot>[];
  final _redo = <_EditorSnapshot>[];

  /// Размер сцены последнего кадра: `done` досчитывает неактивную сцену.
  double _contentWidth = 0;
  double _availableHeight = 0;

  /// Высоты текста по (ширина, шрифт, трек, варианты): drag не должен
  /// заново измерять текст каждый кадр.
  final Map<String, Map<MobilePlayerElementId, double>> _textHeightCache = {};

  PlayerZoneComposition? _lastComposition;

  Offset? _pillPosition;

  PlayerZone? _dragZone;
  Rect? _dragStartRect;
  MobilePlayerLayout? _dragStartLayout;
  Offset _dragOffset = Offset.zero;
  List<PlayerZone>? _dragOriginalOrder;
  Map<PlayerZone, Rect> _dragFrames = const {};
  int? _dragTargetIndex;
  _EditorSnapshot? _dragStartSnapshot;

  PlayerZoneState get _activeZones =>
      _lyricsScene ? _lyricsZones : _normalZones;

  /// Зоны, которых нет в текущей сцене: только их показывает шит «+».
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
        _baseNormal.zones ??
        PlayerZoneState.fromLayout(_baseNormal, lyrics: false);
    _savedLyrics =
        config.lyricsLayout?.zones ??
        PlayerZoneState.fromLayout(_baseLyrics, lyrics: true);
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
  }

  void _undoDraft() {
    if (_undo.isEmpty || _saving || _dragZone != null) return;
    final previous = _undo.removeLast();
    final current = _snapshot;
    setState(() {
      _redo.add(current);
      _applySnapshot(previous);
    });
  }

  void _redoDraft() {
    if (_redo.isEmpty || _saving || _dragZone != null) return;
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
      // Отменённый черновик остаётся доступен только через redo: undo после
      // «отменить всё» не должен возвращать промежуточные состояния.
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
    });
    showSuccessSnack(context, context.l10n.playerEditorAllUndone);
  }

  // ─────────────────────────────────────────────────────────────────────
  //  Выбор, пресеты, перенос
  // ─────────────────────────────────────────────────────────────────────

  void _selectZone(PlayerZone zone) {
    if (_saving || _dragZone != null) return;
    if (_selected != zone) HapticHelper.light(ref: ref);
    setState(() => _selected = zone);
  }

  void _clearSelection() {
    if (_saving || _dragZone != null) return;
    if (_selected == null) return;
    HapticHelper.weak(ref: ref);
    setState(() => _selected = null);
  }

  void _toggleScene() {
    if (_saving || _dragZone != null) return;
    HapticHelper.light(ref: ref);
    setState(() {
      _lyricsScene = !_lyricsScene;
      _selected = null;
    });
  }

  void _changePreset(PlayerZone zone, int delta) {
    if (_saving || _dragZone != null) return;
    final state = _activeZones;
    final current = state.preset[zone] ?? 0;
    final count = PlayerZoneComposer.presetCountFor(
      zone,
      lyrics: _lyricsScene,
    );
    final next = ((current + delta) % count + count) % count;
    if (next == current) return;
    _pushUndo();
    HapticHelper.microTick(ref: ref);
    setState(() {
      _setActiveZones(state.withPreset(zone, next));
      _selected = zone;
    });
  }

  /// Переносит зону на одну позицию вверх/вниз. Нужен экранному диктору:
  /// long-press-перенос ему недоступен.
  void _moveZone(PlayerZone zone, int delta) {
    if (_saving || _dragZone != null) return;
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
      _setActiveZones(state.withOrder(order));
      _selected = zone;
    });
  }

  void _onSwipePreset(PlayerZone zone, double dx) {
    _changePreset(zone, dx < 0 ? 1 : -1);
  }

  /// Крестик на рамке. Controls не удаляется: без транспорта плеером нельзя
  /// управлять, поэтому зона остаётся на сцене всегда.
  void _deleteZone(PlayerZone zone) {
    if (_saving || _dragZone != null || zone == PlayerZone.controls) return;
    final state = _activeZones;
    if (!state.order.contains(zone)) return;
    _pushUndo();
    HapticHelper.medium(ref: ref);
    setState(() {
      _setActiveZones(state.without(zone));
      if (_selected == zone) _selected = null;
    });
  }

  /// Возврат удалённой зоны из шита «+». Новая зона встаёт в конец сцены.
  void _addZone(PlayerZone zone) {
    if (_saving || _dragZone != null) return;
    final state = _activeZones;
    if (state.order.contains(zone)) return;
    _pushUndo();
    HapticHelper.light(ref: ref);
    setState(() {
      _setActiveZones(state.withZone(zone));
      _selected = zone;
    });
  }

  void _startZoneDrag(PlayerZone zone, Rect rect) {
    if (_saving) return;
    final order = _activeZones.order;
    final frames = <PlayerZone, Rect>{
      for (final frame
          in _lastComposition?.frames.values ?? const <ZoneFrame>[])
        frame.zone: frame.rect,
    };
    setState(() {
      _selected = zone;
      _dragZone = zone;
      _dragStartRect = rect;
      _dragStartLayout = _lastComposition?.layout;
      _dragOffset = Offset.zero;
      _dragOriginalOrder = List<PlayerZone>.of(order);
      _dragTargetIndex = order.indexOf(zone);
      _dragFrames = frames;
      _dragStartSnapshot = _snapshot;
    });
    HapticHelper.medium(ref: ref);
  }

  void _updateZoneDrag(Offset offset) {
    final zone = _dragZone;
    final original = _dragOriginalOrder;
    if (zone == null || original == null) return;
    final start = _dragFrames[zone];
    if (start == null) return;
    final centerY = start.center.dy + offset.dy;
    var index = 0;
    for (final other in original) {
      if (other == zone) continue;
      final rect = _dragFrames[other];
      if (rect != null && rect.center.dy < centerY) index++;
    }
    final reordered = index != _dragTargetIndex;
    setState(() {
      _dragOffset = offset;
      if (index != _dragTargetIndex) {
        _dragTargetIndex = index;
        final next = [...original]..remove(zone);
        next.insert(index, zone);
        _setActiveZones(_activeZones.withOrder(next));
      }
    });
    if (reordered) HapticHelper.microTick(ref: ref);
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
    final changed = !listEquals(_activeZones.order, original);
    if (!inside) {
      setState(() {
        _setActiveZones(_activeZones.withOrder(original));
        _selected = zone;
      });
      HapticHelper.weak(ref: ref);
    } else if (changed && snapshot != null) {
      _rememberUndo(snapshot);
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
      _dragTargetIndex = null;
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

  /// [delta] — смещение пальца с прошлого кадра, поэтому позиция
  /// накапливается от текущей, а не от начала жеста.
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

  Future<void> _save() async {
    if (_saving) return;
    final normalChanged = _normalZones != _loadedNormal;
    final lyricsChanged = _lyricsZones != _loadedLyrics;
    final themeChanged = _configId != _savedConfigId;
    if (!normalChanged && !lyricsChanged && !themeChanged) return;
    final item = _itemFor(ref.read(listenHistoryProvider));
    setState(() => _saving = true);
    try {
      final notifier = ref.read(mobilePlayerLayoutProvider.notifier);
      // Пишем только изменённую сцену. Общие зоны (controls/slider/bottom)
      // оформляет обычная сцена: при её изменении переносим их пресеты в
      // lyrics-черновик и пересобираем lyrics — иначе сохранённая вторая
      // сцена продолжала бы рисовать старые кнопки (стили расходились бы
      // при переключении плеер ↔ lyrics). data/artwork остаются из lyrics.
      final normal = normalChanged
          ? _composeScene(item: item, lyrics: false).layout
          : _baseNormal;
      final syncedLyricsZones = normalChanged
          ? _lyricsZones.withSharedPresetsFrom(_normalZones)
          : _lyricsZones;
      final lyrics = normalChanged || lyricsChanged
          ? _composeScene(
              item: item,
              lyrics: true,
              zones: syncedLyricsZones,
            ).layout
          : _baseLyrics;
      if (normalChanged || lyricsChanged) {
        await notifier.applyToConfig(_configId, normal, lyricsLayout: lyrics);
      } else if (_configId == MobilePlayerLayoutConfig.initialId) {
        // Выбрана «Исходная», но зоны не менялись: достаточно переключить
        // активный конфиг, не создавая копию стандартной раскладки.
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
        _savedLyrics = syncedLyricsZones;
        _loadedNormal = _normalZones;
        // Черновик lyrics тоже получает перенесённые пресеты — иначе
        // последующий undo вернул бы старые стили общих зон.
        _lyricsZones = syncedLyricsZones;
        _loadedLyrics = syncedLyricsZones;
        // После записи начинается новая база: старые снимки ссылаются на
        // прежний конфиг и не должны откатывать черновик в чужую тему.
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

  /// Собирает сцену из зон: пробный проход даёт варианты текста для замера,
  /// окончательный — геометрию с учётом измеренных высот.
  PlayerZoneComposition _composeScene({
    required MediaItem item,
    required bool lyrics,
    PlayerZoneState? zones,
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
    );
    final heights = _textHeights(item: item, layout: probe.layout);
    PlayerZoneComposition compose(double height) => PlayerZoneComposer.compose(
      sceneZones,
      _sceneMetrics(contentWidth, height, heights, lyrics: lyrics),
      lyrics: lyrics,
      visibility: _hiddenElements(lyrics: lyrics),
    );

    final scene = compose(availableHeight);
    // The minimum heights of all five zones can exceed a short viewport.
    // Keep one coordinate system for the preview, drag targets and handles.
    final requiredHeight = scene.frames.values.fold(
      availableHeight,
      (height, frame) => math.max(height, frame.rect.bottom),
    );
    return requiredHeight > availableHeight ? compose(requiredHeight) : scene;
  }

  /// Скрытые элементы исходной раскладки. Редактор не умеет скрывать зоны,
  /// но и не должен возвращать то, что пользователь спрятал раньше.
  Map<MobilePlayerElementId, bool> _hiddenElements({required bool lyrics}) {
    final layout = lyrics ? _baseLyrics : _baseNormal;
    return {
      for (final entry in layout.elements.entries)
        if (!entry.value.visible) entry.key: false,
    };
  }

  /// Высоты текста кэшируются по ширине, масштабу шрифта, треку и вариантам:
  /// без этого drag пересчитывал бы текст дважды за кадр.
  Map<MobilePlayerElementId, double> _textHeights({
    required MediaItem item,
    required MobilePlayerLayout layout,
  }) {
    final width = math.max(1.0, _contentWidth);
    final key = [
      width.toStringAsFixed(2),
      MediaQuery.textScalerOf(context).scale(14).toStringAsFixed(2),
      item.id,
      item.title,
      item.artist ?? '',
      layout[MobilePlayerElementId.title].variant,
      layout[MobilePlayerElementId.title].w.toStringAsFixed(4),
      layout[MobilePlayerElementId.artist].variant,
      layout[MobilePlayerElementId.artist].w.toStringAsFixed(4),
      layout[MobilePlayerElementId.elapsed].variant,
      layout[MobilePlayerElementId.remaining].variant,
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

  /// Загружает сохранённый конфиг в черновик, ничего не записывая: выбор
  /// темы — такая же правка черновика, как пресет зоны, и `back` её
  /// отменяет. В хранилище конфиг попадает только через `done`.
  Future<bool> _applySavedConfig(MobilePlayerLayoutConfig config) async {
    if (_saving) return false;
    final normal =
        config.layout.zones ??
        PlayerZoneState.fromLayout(config.layout, lyrics: false);
    final lyricsLayout =
        config.lyricsLayout ?? MobilePlayerLayoutTemplates.lyrics();
    final lyrics =
        config.lyricsLayout?.zones ??
        PlayerZoneState.fromLayout(lyricsLayout, lyrics: true);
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

  /// Выход без записи. Черновик спрашивает подтверждение, чтобы системный
  /// back не терял правки молча.
  Future<void> _requestClose() async {
    if (_saving) return;
    if (_dirty && !await _confirmDiscard()) return;
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  void _back() {
    unawaited(_requestClose());
  }

  // ─────────────────────────────────────────────────────────────────────
  //  Данные и подписи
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
          ? PlayerZoneComposer.lyricsDataHeight
          : titleHeight + artistHeight,
      titleHeight: titleHeight,
      artistHeight: artistHeight,
      timeHeight: heights[MobilePlayerElementId.elapsed],
    );
  }

  String _presetLabel(PlayerZone zone, int preset) {
    final spec = PlayerZoneComposer.specForZone(zone, lyrics: _lyricsScene);
    final id = switch (zone) {
      PlayerZone.artwork => MobilePlayerElementId.artwork,
      PlayerZone.data => MobilePlayerElementId.title,
      PlayerZone.controls => MobilePlayerElementId.playPause,
      PlayerZone.slider => MobilePlayerElementId.track,
      PlayerZone.bottom => MobilePlayerElementId.repeat,
    };
    final variant = spec.preset(preset).styles[id]?.variant ?? '';
    if (zone == PlayerZone.bottom && preset == 2) {
      return context.l10n.playerEditorPresetIconOnly;
    }
    return _variantLabel(context, id, variant);
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(animatedPaletteProvider);
    final player = ref.watch(playerServiceProvider);
    final history = ref.watch(listenHistoryProvider);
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
        body: SafeArea(
          top: true,
          bottom: true,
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
              // Собираем только видимую сцену; вторая досчитывается в `done`,
              // если её действительно меняли.
              final composition = _composeScene(
                item: item,
                lyrics: _lyricsScene,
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
              final deleteFrame =
                  selected == null ||
                      selected == PlayerZone.controls ||
                      _dragZone != null
                  ? null
                  : composition.frameOf(selected);
              // Видимый крестик центрирован на правом верхнем углу рамки,
              // поэтому его круг должен остаться на экране: у самой верхней
              // зоны рамка может начинаться на `sceneTopInset = 8`, а у
              // широкого экрана — упираться в правый край.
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
              );
              final pillSize = PlayerEditorPillMetrics.sizeFor(size);
              final pillPosition = clampPlayerEditorPill(
                _pillPosition ?? defaultPlayerEditorPillPosition(size),
                size,
              );
              final pill = pillPosition & pillSize;
              final hintOnRight = pill.center.dx <= size.width / 2;
              final lyricsChild = _lyricsScene
                  ? IgnorePointer(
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
                    )
                  : null;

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
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: SizedBox(
                        width: size.width,
                        height: sceneHeight,
                        child: PlayerEditorScene(
                          composition: composition,
                          sceneLeft: sceneLeft,
                          sceneTop: sceneTop,
                          colors: colors,
                          item: item,
                          player: player,
                          playback: playback,
                          queueCtrl: _queueCtrl,
                          lyricsScene: _lyricsScene,
                          lyricsChild: lyricsChild,
                          selected: _selected,
                          dragZone: _dragZone,
                          dragOffset: _dragOffset,
                          dragStartRect: _dragStartRect,
                          dragLayout: _dragStartLayout,
                          onSelect: _selectZone,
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
                  if (!_dirty && _selected == null)
                    Positioned(
                      left: hintOnRight ? pill.right + 12 : 12,
                      right: hintOnRight ? 12 : size.width - pill.left + 12,
                      top: PlayerZoneComposer.sceneTopInset + 4,
                      child: IgnorePointer(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: colors.elevated.withValues(alpha: 0.9),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            context.l10n.playerEditorGestureHint,
                            style: TextStyle(
                              color: colors.textSecondary,
                              fontSize: 11,
                            ),
                          ),
                        ),
                      ),
                    ),
                  Positioned(
                    left: pillPosition.dx - PlayerEditorPillMetrics.grabMargin,
                    top: pillPosition.dy - PlayerEditorPillMetrics.grabMargin,
                    child: GestureDetector(
                      key: const Key('player_editor_pill_drag'),
                      // Вся группа вместе с невидимым полем — зацеп: обычный
                      // drag двигает пилюлю, тап по кнопке остаётся тапом.
                      behavior: HitTestBehavior.opaque,
                      // `down`, а не `start`: пилюля должна догнать палец
                      // на пороге жеста и дальше идти ровно под ним.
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
                          onUndo: _undoDraft,
                          onRedo: _redoDraft,
                          onUndoAll: _discardAll,
                          onAdd: () => showPlayerEditorZonesSheet(
                            context,
                            zones: _addableZones,
                            onAdd: _addZone,
                          ),
                          onThemes: () => showPlayerEditorThemesSheet(
                            context,
                            currentConfigId: _configId,
                            onApply: _applySavedConfig,
                          ),
                          onDone: _save,
                          onBack: _back,
                        ),
                      ),
                    ),
                  ),
                  // Крестик рисуется выше пилюли: даже если пользователь
                  // утащит пилюлю в правый верх, X остаётся видимым и рабочим.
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
