// lib/ui/pages/player/player_lyrics_panel.dart
//
// Слои lyrics-режима вертикальной раскладки плеера: поле текста на месте
// большой обложки, малый ряд [обложка 64×64 + title/artist] на уровне текста
// плеера.
//
// Что внутри поля:
//  • состояния loading / not found / error / instrumental;
//  • synced-LRC: активная строка с градиентной заливкой по прогрессу,
//    свечением, scale 1.05, opacity past/future, blur по удалённости;
//  • пустые строки — интерлюдии с тремя «дышащими» точками;
//  • авто-скролл к активной строке с паузой после ручного скролла (750 мс);
//  • тап по synced-строке — seek на её время;
//  • plain-текст — статичный прокручиваемый список без ложной синхронизации;
//  • fade-края сверху/снизу.
//
// Прозрачности и сдвиги слоёв задаёт сцена (player_page); это поле живёт
// внутри существующей геометрии и не вмешивается в морф-полёты.

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/lyrics/lyrics.dart';
import '../../../core/lyrics/lyrics_draft.dart';
import '../../../core/lyrics/lyrics_providers.dart';
import '../../../core/lyrics/lyrics_query.dart';
import '../../../core/lyrics/lyrics_service.dart';
import '../../../core/lyrics/playback_clock.dart';
import '../../../core/mobile_player/player_layout.dart';
import '../../../core/mobile_player/player_layout_metrics.dart';
import '../../../core/platform/haptic_helper.dart';
import '../../../core/player_conversions.dart';
import '../../../core/player_service_interface.dart';
import '../../../core/providers/appearance_provider.dart';
import '../../../core/providers/global_theme_provider.dart';
import '../../../l10n/l10n.dart';
import '../../effects/motion.dart';
import '../../lyrics_constants.dart';
import '../../widgets/lyrics_editor_sheet.dart';
import 'layout/player_layout_elements.dart';

/// Габарит малой обложки (совпадает с малым рядом макета).
const double kLyricsSmallArtSize = 64;

/// Радиус малой обложки.
const double kLyricsSmallArtRadius = playerLyricsArtworkRadius;

// ── Размеры и кривые текста ──────────────────────────────────────────────────
const double _kSyncedFontSize = 24;
const double _kPlainFontSize = kLyricsPlainFontSize;
const double _kLineHeight = kLyricsLineHeight;
const double _kSyncedPad = 10;
const double _kPlainPad = 6;
const double _kActiveScale = 1.05;
const double _kPastOpacity = 0.5;
const double _kFutureOpacity = 0.51;
const int _kMaxBlurLines = 4;
const double _kBlurPerLine = 1.25;
const int _kFollowResumeMs = 750;
const double _kFadeTop = 32;
const double _kFadeBottom = 40;

/// Поле текста песни в lyrics-режиме.
///
/// Занимает место большой обложки (Positioned.fill в сцене player_page),
/// поэтому получает готовые габариты и не меняет родительскую раскладку.
class PlayerLyricsField extends ConsumerStatefulWidget {
  const PlayerLyricsField({
    super.key,
    required this.colors,
    required this.item,
    required this.player,
    required this.service,
    this.compact = false,
    this.syncRequest = 0,
    this.seekIgnoreWindow = const Duration(milliseconds: 250),
  });

  final AppColors colors;
  final MediaItem item;
  final PlayerServiceInterface player;
  final LyricsRepository service;
  final bool compact;

  /// Увеличивается после «Save & sync»: панель входит в sync после загрузки.
  final int syncRequest;

  /// Окно, в котором позиция после seek игнорируется. В тестах можно
  /// обнулить, чтобы не ждать реальные 250 мс.
  final Duration seekIgnoreWindow;

  @override
  ConsumerState<PlayerLyricsField> createState() => _PlayerLyricsFieldState();
}

class _PlayerLyricsFieldState extends ConsumerState<PlayerLyricsField> {
  late final PlaybackClock _clock;
  late LyricsRepository _service;

  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<bool>? _playingSub;
  StreamSubscription<String>? _overrideSub;
  Timer? _resumeTimer;
  Timer? _syncButtonHideTimer;
  final ScrollController _scroll = ScrollController();

  /// Короткое окно после seek: positionStream ещё может доставить позицию,
  /// оставшуюся от старого места воспроизведения. Такие события надо
  /// игнорировать, иначе активная строка дёргается назад до прихода новой
  /// позиции (seek асинхронный — unawaited в [_seekTo]).
  DateTime? _ignorePositionUntil;

  Lyrics? _lyrics;
  LyricsFetchStatus _status = LyricsFetchStatus.loading;
  String? _queryKey;

  // ── Ручная синхронизация ────────────────────────────────────────────────
  bool _syncMode = false;

  /// Ссылку на notifier держим заранее: в dispose обращаться к `ref` нельзя.
  StateController<bool>? _syncModeController;
  LyricsDraft? _draft;

  /// Индекс «текущей» строки: последней заштампованной. -1 — перед первой.
  int _syncCurrent = -1;

  /// Стабильный view драфта для sync-режима. Держим его неизменным, чтобы
  /// пересчёт раскладки и автоматический scroll не дёргали список на каждом тапе.
  Lyrics? _syncView;

  /// [rewindTo] — время, к которому возвращаемся при отмене штампа.
  final List<({String lineId, Duration? previous, Duration rewindTo})>
  _syncUndo = <({String lineId, Duration? previous, Duration rewindTo})>[];

  // ── Вход в редактор из «Save & sync» ────────────────────────────────────
  late final int _lastSyncRequest;
  bool _pendingSync = false;

  /// Synced-текст: кнопка прозрачна до прокрутки.
  bool _syncButtonRevealed = false;

  /// globalId текущего загруженного текста. Двух треков с одинаковым
  /// artist/title/duration поисковый ключ может быть одним и тем же.
  String? _loadedGlobalId;
  int _generation = 0;
  int _active = -1;

  bool _userScrolled = false;
  bool _userDragging = false;

  double _topPadding = 108;
  double _bottomPadding = 240;
  double _layoutWidth = -1;
  double _layoutHeight = -1;
  TextScaler _textScaler = TextScaler.noScaling;
  TextDirection _textDirection = TextDirection.ltr;
  TextStyle? _layoutBaseStyle;
  double? _layoutLinePadding;
  Lyrics? _layoutLyrics;
  List<double> _lineHeights = const <double>[];
  List<double> _lineOffsets = const <double>[];
  final Map<int, GlobalKey> _lineKeys = <int, GlobalKey>{};
  bool _scrollScheduled = false;

  bool get _isFollowing => !_userDragging && !_userScrolled;

  @override
  void initState() {
    super.initState();
    _clock = PlaybackClock();
    _service = widget.service;
    _subscribe();
    _overrideSub = ref
        .read(lyricsOverridesProvider)
        .changes
        .listen(_onOverrideChanged);
    _lastSyncRequest = widget.syncRequest;
    _pendingSync = widget.syncRequest > 0;
    _loadLyrics(initial: true);
  }

  /// Наши собственные штампы приходят сюда же. Игнорируем их по отпечатку,
  /// чтобы не сбрасывать sync-режим; внешнюю правку текста — перезагружаем.
  Future<void> _onOverrideChanged(String globalId) async {
    if (!mounted || globalId != widget.item.id) return;
    if (_syncMode) {
      LyricsDraft? stored;
      try {
        stored = await ref.read(lyricsOverridesProvider).load(globalId);
      } catch (error) {
        debugPrint('Lyrics: override reload failed: $error');
      }
      if (!mounted) return;
      if (stored != null &&
          _draft != null &&
          stored.fingerprint == _draft!.fingerprint) {
        return;
      }
      _exitSyncMode();
    }
    _loadLyrics(initial: false, force: true);
  }

  @override
  void didUpdateWidget(covariant PlayerLyricsField oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (widget.player != oldWidget.player) {
      _positionSub?.cancel();
      _playingSub?.cancel();
      _subscribe();
    }

    if (widget.service != oldWidget.service) {
      _service = widget.service;
      _queryKey = null;
      _loadedGlobalId = null;
    }

    if (widget.item.id != oldWidget.item.id && _syncMode) {
      _exitSyncMode();
    }

    if (widget.syncRequest > _lastSyncRequest) {
      _lastSyncRequest = widget.syncRequest;
      _pendingSync = true;
      if (_status == LyricsFetchStatus.ok && _lyrics != null) {
        _enterSyncMode();
      }
    }

    if (_queryFor(widget.item).key != _queryKey ||
        widget.item.id != _loadedGlobalId) {
      _loadLyrics(initial: false);
    }
  }

  @override
  void dispose() {
    _syncModeController?.state = false;
    _positionSub?.cancel();
    _playingSub?.cancel();
    _overrideSub?.cancel();
    _resumeTimer?.cancel();
    _syncButtonHideTimer?.cancel();
    _scroll.dispose();
    _clock.dispose();
    super.dispose();
  }

  void _subscribe() {
    _positionSub = widget.player.positionStream.listen(
      _onPosition,
      onError: (Object error) =>
          debugPrint('Lyrics: position stream error: $error'),
    );
    _playingSub = widget.player.playingStream.listen(
      _onPlaying,
      onError: (Object error) =>
          debugPrint('Lyrics: playing stream error: $error'),
    );
  }

  LyricsQuery _queryFor(MediaItem item) {
    return LyricsQuery(
      artist: item.artist,
      title: item.title,
      album: item.album,
      duration: item.duration,
    );
  }

  Future<void> _loadLyrics({required bool initial, bool force = false}) async {
    final query = _queryFor(widget.item);
    if (!force && query.key == _queryKey && widget.item.id == _loadedGlobalId) {
      return;
    }

    _queryKey = query.key;
    _loadedGlobalId = widget.item.id;
    final generation = ++_generation;

    _resumeTimer?.cancel();
    _ignorePositionUntil = null;
    _userScrolled = false;
    _userDragging = false;
    _active = -1;
    _lyrics = null;
    _status = LyricsFetchStatus.loading;
    _lineHeights = const <double>[];
    _lineOffsets = const <double>[];
    _layoutLyrics = null;
    _layoutWidth = -1;

    if (!initial) setState(() {});
    if (_scroll.hasClients) _scroll.jumpTo(0);

    // Правки пользователя имеют приоритет над сетью и работают даже для
    // трека без artist/title (query может быть невалидным).
    LyricsDraft? override;
    try {
      override = await ref.read(lyricsOverridesProvider).load(widget.item.id);
    } catch (error) {
      debugPrint('Lyrics: override load failed: $error');
    }

    if (!mounted || generation != _generation) return;

    final overridden = override?.toLyrics();
    if (overridden != null) {
      setState(() {
        _status = LyricsFetchStatus.ok;
        _lyrics = overridden;
        _draft = override;
        _active = overridden.indexAt(_clock.position);
      });
      _consumePendingSync();
      return;
    }

    _draft = null;
    if (!query.valid) {
      if (!mounted) return;
      setState(() => _status = LyricsFetchStatus.notFound);
      return;
    }

    LyricsFetchResult result;
    try {
      result = await _service.fetch(query);
    } catch (error) {
      debugPrint('Lyrics: fetch failed: $error');
      result = const LyricsFetchResult.error();
    }

    if (!mounted || generation != _generation) return;

    setState(() {
      _status = result.status;
      _lyrics = result.lyrics;
      _active = result.lyrics?.indexAt(_clock.position) ?? -1;
    });
    _consumePendingSync();
  }

  void _consumePendingSync() {
    if (!_pendingSync || !mounted) return;
    _enterSyncMode();
  }

  void _onPosition(Duration position) {
    if (!mounted) return;
    final ignoreUntil = _ignorePositionUntil;
    if (ignoreUntil != null && DateTime.now().isBefore(ignoreUntil)) return;
    _clock.setPosition(position);
    _updateActive();
  }

  void _onPlaying(bool playing) {
    if (!mounted) return;
    _clock.setPlaying(playing);
  }

  void _updateActive() {
    // В sync-режиме «текущая» строка определяется тапами, а не часами.
    if (_syncMode) return;
    final lyrics = _lyrics;
    if (lyrics == null || !lyrics.synced) return;

    final index = lyrics.indexAt(_clock.position);
    if (index == _active) return;

    final old = _active;
    setState(() => _active = index);
    if (_isFollowing) {
      _scrollToActive(animate: old >= 0 && (index - old).abs() <= 3);
    }
  }

  void _scrollToActive({required bool animate}) {
    final lyrics = _lyrics;
    if (lyrics == null || !lyrics.synced) return;
    _scrollToLine(_active < 0 ? 0 : _active, animate: animate);
  }

  void _scrollToLine(int target, {required bool animate}) {
    if (!_scroll.hasClients || _lineOffsets.isEmpty) return;
    if (target < 0 || target >= _lineOffsets.length) return;

    final max = _scroll.position.maxScrollExtent;
    final lineTop = _topPadding + _lineOffsets[target];
    final lineHeight = target < _lineHeights.length ? _lineHeights[target] : 0;
    final viewport = _scroll.position.viewportDimension;
    final offset = (lineTop + lineHeight / 2 - viewport / 2)
        .clamp(0.0, max)
        .toDouble();
    final distance = (offset - _scroll.offset).abs();
    final duration = Duration(
      milliseconds: (distance * 2.2).clamp(520, 900).round(),
    );

    // Центрируем строку внутри списка. Scrollable.ensureVisible также
    // прокручивает родительские области, включая холст редактора.
    final line = _lineKeys[target]?.currentContext?.findRenderObject();
    if (line != null && line.attached) {
      _scroll.position.ensureVisible(
        line,
        alignment: 0.5,
        duration: animate ? duration : Duration.zero,
        curve: Curves.easeInOutCubic,
      );
      return;
    }

    if (animate) {
      if (distance < 1) return;
      _scroll.animateTo(
        offset,
        duration: duration,
        curve: Curves.easeInOutCubic,
      );
    } else {
      _scroll.jumpTo(offset);
    }
  }

  void _scheduleScroll({required bool animate}) {
    if (_scrollScheduled) return;
    _scrollScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Два кадра: сначала ListView пересчитывает высоты строк (например,
      // после смены размера текста), затем мы берём актуальный maxScrollExtent.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _scrollScheduled = false;
        if (!mounted) return;
        if (_syncMode) {
          _scrollToLine(_syncCurrent < 0 ? 0 : _syncCurrent, animate: animate);
        } else {
          _scrollToActive(animate: animate);
        }
      });
    });
  }

  bool _onScrollNotification(ScrollNotification notification) {
    if (notification is ScrollStartNotification &&
        notification.dragDetails != null) {
      _markUserScroll(dragging: true);
      _revealSyncButton();
    } else if (notification is ScrollEndNotification) {
      _userDragging = false;
      if (_userScrolled) _scheduleResume();
    }
    return false;
  }

  void _markUserScroll({required bool dragging}) {
    _resumeTimer?.cancel();
    final wasFollowing = _isFollowing;
    _userDragging = dragging;
    _userScrolled = true;
    if (wasFollowing) setState(() {});
  }

  void _scheduleResume() {
    _resumeTimer?.cancel();
    _resumeTimer = Timer(const Duration(milliseconds: _kFollowResumeMs), () {
      if (!mounted) return;
      setState(() {
        _userScrolled = false;
        _userDragging = false;
      });
      _scrollToActive(animate: true);
    });
  }

  void _seekTo(int index) {
    final lyrics = _lyrics;
    if (lyrics == null || !lyrics.synced) return;
    if (index < 0 || index >= lyrics.lines.length) return;

    _resumeTimer?.cancel();
    final wasFollowing = _isFollowing;
    _userScrolled = false;
    _userDragging = false;
    if (!wasFollowing) setState(() {});

    final time = lyrics.lines[index].time;
    _ignorePositionUntil = DateTime.now().add(
      const Duration(milliseconds: 250),
    );
    unawaited(widget.player.seek(time));
    // Плеер ищет реальное время строки; часы смещены на задержку вывода,
    // поэтому компенсируем её, чтобы тап сразу активировал нужную строку.
    _clock.setPosition(time + _clock.offset);
    _updateActive();
  }

  double _blurFor(int index, {required bool enabled}) {
    if (_syncMode) {
      // Цель всегда в блюре — это главный визуальный указатель, даже если
      // пользователь выключил блюр в настройках.
      final center = _syncCurrent;
      if (center < 0) return 0;
      final distance = (index - center).abs();
      if (distance == 0) return 0;
      return _kBlurPerLine * math.min(distance, _kMaxBlurLines);
    }
    final lyrics = _lyrics;
    if (!enabled ||
        lyrics == null ||
        !lyrics.synced ||
        _active < 0 ||
        !_isFollowing) {
      return 0;
    }
    final distance = (index - _active).abs();
    if (distance == 0) return 0;
    return _kBlurPerLine * math.min(distance, _kMaxBlurLines);
  }

  _LyricsLineRole _roleFor(int index) {
    if (_syncMode) {
      if (index == _syncCurrent) return _LyricsLineRole.active;
      return index < _syncCurrent
          ? _LyricsLineRole.past
          : _LyricsLineRole.future;
    }
    final lyrics = _lyrics;
    if (lyrics == null || !lyrics.synced) return _LyricsLineRole.plain;
    if (index == _active) return _LyricsLineRole.active;
    return index < _active ? _LyricsLineRole.past : _LyricsLineRole.future;
  }

  Duration _lineEnd(Lyrics lyrics, int index) {
    if (index + 1 < lyrics.lines.length) {
      return lyrics.lines[index + 1].time;
    }
    return lyrics.lines[index].time + const Duration(seconds: 4);
  }

  // ── Ручная синхронизация ────────────────────────────────────────────────

  /// Список строк для sync-режима: берём драфт напрямую, потому что
  /// [LyricsDraft.toLyrics] обрезает пустые строки по краям.
  Lyrics _syncLyricsView(LyricsDraft draft) {
    return Lyrics(
      lines: <LyricsLine>[
        for (final line in draft.lines)
          LyricsLine(time: line.time ?? Duration.zero, text: line.text),
      ],
      synced: false,
    );
  }

  void _enterSyncMode() {
    if (_syncMode) return;
    final lyrics = _lyrics;
    if (_status != LyricsFetchStatus.ok || lyrics == null || lyrics.isEmpty) {
      return;
    }

    final draft = _draft ?? LyricsDraft.fromLyrics(lyrics);
    _draft = draft;
    _syncView = _syncLyricsView(draft);

    // Текущая — строка перед первой неразмеченной. Пустые строки-интерлюдии
    // тоже штампуются: пользователь видит три точки и тапает их как строки.
    // Если всё размечено — начинаем с первой (повторная выверка).
    var firstUntimed = -1;
    for (var index = 0; index < draft.lines.length; index++) {
      if (draft.lines[index].time == null) {
        firstUntimed = index;
        break;
      }
    }
    _syncCurrent = firstUntimed > 0 ? firstUntimed - 1 : -1;
    _syncUndo.clear();
    _pendingSync = false;

    _syncModeController = ref.read(lyricsSyncModeProvider.notifier);
    _syncModeController!.state = true;
    setState(() => _syncMode = true);

    final from = _syncCurrent >= 0 ? draft.lines[_syncCurrent].time : null;
    _seekForSync(from ?? Duration.zero);
    _scrollToLine(_syncCurrent < 0 ? 0 : _syncCurrent, animate: false);
  }

  void _exitSyncMode() {
    if (!_syncMode) return;
    _syncButtonHideTimer?.cancel();
    _syncButtonRevealed = false;
    setState(() {
      _syncMode = false;
      _syncView = null;
      _syncUndo.clear();
      _active = _lyrics?.indexAt(_clock.position) ?? -1;
    });
    _syncModeController?.state = false;
    _syncModeController = null;
    if (_isFollowing) _scheduleScroll(animate: false);
  }

  void _seekForSync(Duration target) {
    final clamped = target < Duration.zero ? Duration.zero : target;
    _ignorePositionUntil = DateTime.now().add(widget.seekIgnoreWindow);
    _clock.setPosition(clamped);
    unawaited(widget.player.seek(clamped));
  }

  Future<void> _saveDraft(LyricsDraft draft) async {
    try {
      await ref.read(lyricsOverridesProvider).save(widget.item.id, draft);
    } catch (error) {
      debugPrint('Lyrics: sync save failed: $error');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.l10n.lyricsSaveFailed(error.toString())),
          ),
        );
      }
    }
  }

  void _syncStamp() {
    final draft = _draft;
    if (draft == null) return;
    final index = _syncCurrent + 1;
    if (index < 0 || index >= draft.lines.length) return;
    final line = draft.lines[index];

    var stamp =
        _clock.rawPosition -
        Duration(milliseconds: ref.read(lyricsSyncReactionProvider)) -
        ref.read(lyricsTimingProvider).outputDelay;
    if (stamp < Duration.zero) stamp = Duration.zero;

    final previous = _syncCurrent >= 0 ? draft.lines[_syncCurrent].time : null;
    if (previous != null && stamp <= previous) {
      stamp = previous + const Duration(milliseconds: 1);
    }
    final limit = widget.item.duration;
    if (limit != null && stamp > limit) stamp = limit;

    final updated = draft.copyWith(
      lines: <LyricsDraftLine>[
        for (var k = 0; k < draft.lines.length; k++)
          k == index ? line.copyWith(time: stamp) : draft.lines[k],
      ],
    );

    setState(() {
      _draft = updated;
      _syncCurrent = index;
      _lyrics = updated.toLyrics();
      _syncUndo.add((
        lineId: line.id,
        previous: line.time,
        rewindTo: previous ?? Duration.zero,
      ));
    });
    unawaited(_saveDraft(updated));
    unawaited(HapticHelper.medium(ref: ref));
    _scrollToLine(index, animate: true);
  }

  void _syncUndoStamp() {
    final draft = _draft;
    if (draft == null || _syncUndo.isEmpty) return;
    final entry = _syncUndo.removeLast();
    final index = draft.lines.indexWhere((line) => line.id == entry.lineId);
    if (index < 0) return;

    final updated = draft.copyWith(
      lines: <LyricsDraftLine>[
        for (var k = 0; k < draft.lines.length; k++)
          k == index
              ? draft.lines[k].copyWith(
                  time: entry.previous,
                  clearTime: entry.previous == null,
                )
              : draft.lines[k],
      ],
    );

    setState(() {
      _draft = updated;
      _syncCurrent = index - 1;
      _lyrics = updated.toLyrics();
    });
    // Возвращаем не только подсветку, но и позицию воспроизведения.
    _seekForSync(entry.rewindTo);
    unawaited(_saveDraft(updated));
    unawaited(HapticHelper.weak(ref: ref));
    _scrollToLine(index < 0 ? 0 : index, animate: true);
  }

  void _revealSyncButton() {
    if (!_syncButtonRevealed && mounted) {
      setState(() => _syncButtonRevealed = true);
    }
    _syncButtonHideTimer?.cancel();
    _syncButtonHideTimer = Timer(const Duration(milliseconds: 1600), () {
      if (!mounted) return;
      if (_syncMode || _lyrics?.synced != true) return;
      setState(() => _syncButtonRevealed = false);
    });
  }

  Future<void> _openTextEditor() async {
    final result = await showLyricsEditorSheet(
      context,
      track: PlayerConversions.trackFromExtras(widget.item),
      globalId: widget.item.id,
      canSync: true,
      initialLyrics: _lyrics,
    );
    if (!mounted || result == LyricsEditorResult.cancelled) return;
    _pendingSync = result == LyricsEditorResult.savedAndSync;
    _loadLyrics(initial: false, force: true);
  }

  void _onActionButtonTap() {
    if (_syncMode) {
      _exitSyncMode();
      return;
    }
    if (_status == LyricsFetchStatus.ok && _lyrics != null) {
      _enterSyncMode();
      return;
    }
    _openTextEditor();
  }

  bool get _hasLyrics =>
      _status == LyricsFetchStatus.ok &&
      _lyrics != null &&
      !_lyrics!.instrumental &&
      !_lyrics!.isEmpty;

  bool get _showActionButton {
    if (_status == LyricsFetchStatus.loading) return false;
    if (_lyrics?.instrumental == true) return false;
    if (_syncMode) return true;
    return _hasLyrics ||
        _status == LyricsFetchStatus.notFound ||
        _status == LyricsFetchStatus.error;
  }

  bool get _actionButtonVisible {
    if (!_showActionButton) return false;
    if (_syncMode) return true;
    if (_status != LyricsFetchStatus.ok || _lyrics == null) return true;
    if (_lyrics!.synced) return _syncButtonRevealed;
    return true;
  }

  void _prepareLayout(
    Lyrics lyrics,
    double width,
    double height,
    TextScaler scaler,
    TextDirection direction,
    TextStyle baseStyle,
    double linePadding,
    bool compact,
  ) {
    final top = compact
        ? math.min(32.0, height * 0.2)
        : math.min(108.0, height * 0.3);
    final bottom = math.max(0.0, height - top - (compact ? 92.0 : 72.0));
    final paddingChanged =
        (top - _topPadding).abs() > 0.5 ||
        (bottom - _bottomPadding).abs() > 0.5;
    _topPadding = top;
    _bottomPadding = bottom;

    final layoutChanged =
        !identical(_layoutLyrics, lyrics) ||
        (_layoutWidth - width).abs() > 0.5 ||
        (_layoutHeight - height).abs() > 0.5 ||
        _textScaler != scaler ||
        _textDirection != direction ||
        _layoutBaseStyle != baseStyle ||
        _layoutLinePadding != linePadding;

    if (layoutChanged) {
      _layoutLyrics = lyrics;
      _layoutWidth = width;
      _layoutHeight = height;
      _textScaler = scaler;
      _textDirection = direction;
      _layoutBaseStyle = baseStyle;
      _layoutLinePadding = linePadding;

      final heights = List<double>.filled(lyrics.lines.length, 0);
      final offsets = List<double>.filled(lyrics.lines.length, 0);
      var cumulative = 0.0;
      for (var i = 0; i < lyrics.lines.length; i++) {
        offsets[i] = cumulative;
        final lineHeight = _measureLineHeight(
          lyrics.lines[i].text,
          width,
          plain: !lyrics.synced,
          scaler: scaler,
          direction: direction,
          baseStyle: baseStyle,
          pad: linePadding,
        );
        heights[i] = lineHeight;
        cumulative += lineHeight;
      }
      _lineHeights = heights;
      _lineOffsets = offsets;
      _lineKeys
        ..clear()
        ..addEntries(
          List<MapEntry<int, GlobalKey>>.generate(
            lyrics.lines.length,
            (i) => MapEntry<int, GlobalKey>(i, GlobalKey()),
          ),
        );

      if (lyrics.synced || _syncMode) _scheduleScroll(animate: false);
    } else if (paddingChanged && lyrics.synced && _isFollowing) {
      _scheduleScroll(animate: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final total = _draft?.lines.length ?? 0;
    final done = _syncCurrent >= 0 ? _syncCurrent + 1 : 0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 220;
        final inset = compact ? 4.0 : 12.0;
        final showUndo = !compact || constraints.maxWidth >= 100;
        return Stack(
          children: [
            Positioned.fill(child: _buildBody()),
            if (_showActionButton)
              Positioned(
                right: inset,
                bottom: inset,
                child: AnimatedOpacity(
                  opacity: _actionButtonVisible ? 1 : 0,
                  duration: Motion.duration(context, MotionDurations.standard),
                  child: IgnorePointer(
                    key: const Key('lyrics_action_gate'),
                    ignoring: !_actionButtonVisible,
                    child: _PillButton(
                      colors: colors,
                      keyValue: 'lyrics_action_button',
                      iconOnly: compact,
                      label: _syncMode
                          ? context.l10n.lyricsDone
                          : (_status != LyricsFetchStatus.ok || _lyrics == null)
                          ? context.l10n.lyricsAdd
                          : (_lyrics!.synced
                                ? context.l10n.lyricsResync
                                : context.l10n.lyricsSync),
                      icon: _syncMode
                          ? Icons.check_rounded
                          : (_status != LyricsFetchStatus.ok || _lyrics == null)
                          ? Icons.edit_note_rounded
                          : Icons.sync_rounded,
                      onTap: _onActionButtonTap,
                    ),
                  ),
                ),
              ),
            if (_syncMode) ...[
              if (showUndo)
                Positioned(
                  left: inset,
                  bottom: inset,
                  child: _PillButton(
                    colors: colors,
                    keyValue: 'lyrics_sync_undo_button',
                    iconOnly: compact,
                    label: context.l10n.undo,
                    icon: Icons.undo_rounded,
                    semanticsLabel: context.l10n.undoStamp,
                    enabled: _syncUndo.isNotEmpty,
                    onTap: _syncUndoStamp,
                  ),
                ),
              if (!compact)
                Positioned(
                  left: 96,
                  right: 96,
                  bottom: 12,
                  child: Center(
                    child: _PillLabel(
                      colors: colors,
                      keyValue: 'lyrics_sync_progress',
                      text: '$done / $total',
                    ),
                  ),
                ),
            ],
          ],
        );
      },
    );
  }

  Widget _buildBody() {
    final gradientEnabled = ref.watch(lyricsGradientEnabledProvider);
    final blurEnabled = ref.watch(lyricsBlurEnabledProvider);
    final textSize = ref.watch(lyricsTextSizeProvider).fontSize;
    final textWeight = ref.watch(lyricsTextWeightProvider).fontWeight;
    final timingOffset = ref.watch(
      lyricsTimingProvider.select((s) => s.offset),
    );
    if (_clock.offset != timingOffset) {
      _clock.offset = timingOffset;
      // Смена сдвига меняет активную строку даже без новых событий позиции
      // (например, на паузе) — пересчитываем после текущего кадра.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _updateActive();
      });
    }
    final lyrics = _syncMode ? (_syncView ?? _lyrics) : _lyrics;
    if (_status != LyricsFetchStatus.ok ||
        lyrics == null ||
        lyrics.instrumental ||
        lyrics.isEmpty) {
      return _buildEmptyState();
    }

    final compact = widget.compact && !_syncMode;
    final linePadding = compact
        ? 3.0
        : (lyrics.synced ? _kSyncedPad : _kPlainPad);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : 420.0;
        if (width <= 0 || height <= 0) return const SizedBox.shrink();

        final baseStyle = _lyricsTextStyle(
          context,
          plain: !lyrics.synced,
          fontSize: textSize,
          fontWeight: textWeight,
        );
        final scaler = MediaQuery.textScalerOf(context);
        final direction = Directionality.of(context);
        _prepareLayout(
          lyrics,
          width,
          height,
          scaler,
          direction,
          baseStyle,
          linePadding,
          compact,
        );

        final heights = _lineHeights.length == lyrics.lines.length
            ? _lineHeights
            : List<double>.filled(lyrics.lines.length, 60);
        final padding = lyrics.synced || _syncMode
            ? EdgeInsets.only(top: _topPadding, bottom: _bottomPadding)
            : const EdgeInsets.only(top: 8, bottom: 24);

        final list = Listener(
          onPointerSignal: (event) {
            if (event is PointerScrollEvent) {
              _markUserScroll(dragging: false);
              _scheduleResume();
              _revealSyncButton();
            }
          },
          child: NotificationListener<ScrollNotification>(
            onNotification: _onScrollNotification,
            child: ListView.builder(
              controller: _scroll,
              padding: padding,
              physics: const ClampingScrollPhysics(),
              itemCount: lyrics.lines.length,
              itemBuilder: (context, index) {
                final line = lyrics.lines[index];
                final blur = _blurFor(index, enabled: blurEnabled && !compact);
                final current = _syncMode && index == _syncCurrent;
                final target = _syncMode && index == _syncCurrent + 1;
                // Пустая строка-интерлюдия рисует три точки даже в sync-режиме,
                // чтобы было видно, куда тыкать.
                final interlude = _syncMode && line.text.trim().isEmpty;

                return SizedBox(
                  height: heights[index],
                  child: _LyricsLineView(
                    key: _lineKeys[index] ?? ValueKey('$index'),
                    text: line.text,
                    plain: !lyrics.synced && !interlude,
                    role: _roleFor(index),
                    active: _syncMode
                        ? current
                        : (lyrics.synced && index == _active),
                    highlight: current,
                    target: target,
                    color: widget.colors.textPrimary,
                    inactiveColor: widget.colors.textSecondary,
                    gradientEnabled: gradientEnabled && !compact,
                    pad: interlude && !compact ? _kSyncedPad : linePadding,
                    blurSigma: blur,
                    baseStyle: baseStyle,
                    textScaler: scaler,
                    textDirection: direction,
                    clock: _clock,
                    start: line.time,
                    end: _lineEnd(lyrics, index),
                    onTap: _syncMode
                        ? (target ? _syncStamp : null)
                        : (lyrics.synced ? () => _seekTo(index) : null),
                  ),
                );
              },
            ),
          ),
        );

        return ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (rect) {
            final h = rect.height <= 0 ? 1.0 : rect.height;
            final topStop = (_kFadeTop / h).clamp(0.0, 0.5).toDouble();
            final bottomStop = (1 - _kFadeBottom / h)
                .clamp(topStop, 1.0)
                .toDouble();
            return LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: const [
                Colors.transparent,
                Colors.white,
                Colors.white,
                Colors.transparent,
              ],
              stops: [0.0, topStop, bottomStop, 1.0],
            ).createShader(rect);
          },
          child: list,
        );
      },
    );
  }

  Widget _buildEmptyState() {
    final colors = widget.colors;

    if (_status == LyricsFetchStatus.loading) {
      return _LyricsEmptyLayout(
        children: [
          SizedBox(
            width: 48,
            height: 48,
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: colors.accent,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            context.l10n.lyricsSearching,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 14,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      );
    }

    if (_lyrics?.instrumental == true) {
      return _message(
        title: context.l10n.lyricsInstrumentalTitle,
        text: context.l10n.lyricsInstrumentalBody,
      );
    }

    if (_status == LyricsFetchStatus.error) {
      return _message(
        title: context.l10n.lyricsLoadFailedTitle,
        text: context.l10n.lyricsCheckConnection,
        action: context.l10n.retry,
        onAction: () => _loadLyrics(initial: false, force: true),
      );
    }

    return _message(
      title: context.l10n.lyricsNotFoundTitle,
      text: context.l10n.lyricsNotFoundBody,
    );
  }

  Widget _message({
    required String title,
    required String text,
    String? action,
    VoidCallback? onAction,
  }) {
    final colors = widget.colors;
    return _LyricsEmptyLayout(
      children: [
        Container(
          width: 64,
          height: 64,
          decoration: BoxDecoration(
            color: colors.elevated,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Icon(
            Icons.music_note_rounded,
            color: colors.textSecondary,
            size: 32,
          ),
        ),
        const SizedBox(height: 16),
        Text(
          title,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 24,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 280),
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 14,
              height: 1.3,
            ),
          ),
        ),
        if (action != null) ...[
          const SizedBox(height: 16),
          OutlinedButton(
            onPressed: onAction,
            style: OutlinedButton.styleFrom(
              foregroundColor: colors.accent,
              side: BorderSide(color: colors.outline),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(22),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              minimumSize: const Size(0, 44),
              textStyle: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            child: Text(action),
          ),
        ],
      ],
    );
  }
}

/// Компактная pill-кнопка у нижнего края lyrics-поля.
/// Одинакового размера для Sync / Done / Undo. Лежит вне ShaderMask.
class _PillButton extends StatelessWidget {
  const _PillButton({
    required this.colors,
    required this.keyValue,
    required this.label,
    required this.icon,
    required this.onTap,
    this.semanticsLabel,
    this.enabled = true,
    this.iconOnly = false,
  });

  final AppColors colors;
  final String keyValue;
  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final String? semanticsLabel;
  final bool enabled;
  final bool iconOnly;

  @override
  Widget build(BuildContext context) {
    final color = enabled ? colors.textPrimary : colors.textTertiary;
    return Semantics(
      button: true,
      enabled: enabled,
      label: semanticsLabel ?? label,
      child: Tooltip(
        message: semanticsLabel ?? label,
        child: Material(
          color: colors.elevated.withValues(alpha: enabled ? 0.92 : 0.55),
          borderRadius: BorderRadius.circular(22),
          child: InkWell(
            key: Key(keyValue),
            borderRadius: BorderRadius.circular(22),
            onTap: enabled ? onTap : null,
            child: Container(
              constraints: const BoxConstraints(minHeight: 44),
              padding: iconOnly
                  ? const EdgeInsets.all(10)
                  : const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 18, color: color),
                  if (!iconOnly) ...[
                    const SizedBox(width: 5),
                    Text(
                      label,
                      style: TextStyle(
                        color: color,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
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

/// Pill с прогрессом «N / M» по центру нижнего края.
class _PillLabel extends StatelessWidget {
  const _PillLabel({
    required this.colors,
    required this.keyValue,
    required this.text,
  });

  final AppColors colors;
  final String keyValue;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: text,
      child: Container(
        key: Key(keyValue),
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: colors.elevated.withValues(alpha: 0.9),
          borderRadius: BorderRadius.circular(22),
        ),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 12,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }
}

// ── Пружинная интерполяция ──────────────────────────────────────────────────

class _MotionSpring {
  _MotionSpring({
    required this.stiffness,
    required double value,
    required double dampingRatio,
    required this.epsilon,
  }) : _value = value,
       _target = value {
    _damping = 2 * dampingRatio * math.sqrt(stiffness);
  }

  final double stiffness;
  final double epsilon;
  late final double _damping;

  double _value;
  double _target;
  double _velocity = 0;

  double get value => _value;

  set target(double value) => _target = value;

  void snap(double value) {
    _value = value;
    _target = value;
    _velocity = 0;
  }

  bool get _settled =>
      (_value - _target).abs() < epsilon && _velocity.abs() < epsilon * 10;

  bool step(double dt) {
    if (_settled) {
      _value = _target;
      _velocity = 0;
      return false;
    }

    var remaining = math.min(dt, 1 / 30);
    const slice = 1 / 120;
    while (remaining > 0) {
      final step = math.min(remaining, slice);
      final acceleration =
          -stiffness * (_value - _target) - _damping * _velocity;
      _velocity += acceleration * step;
      _value += _velocity * step;
      remaining -= step;
    }

    if (_settled) {
      _value = _target;
      _velocity = 0;
      return false;
    }
    return true;
  }
}

class _LineRepaint extends ChangeNotifier {
  void mark() => notifyListeners();
}

enum _LyricsLineRole { past, active, future, plain }

// ── Строка текста ──────────────────────────────────────────────────────────

class _LyricsLineView extends StatefulWidget {
  const _LyricsLineView({
    super.key,
    required this.text,
    required this.plain,
    required this.role,
    required this.active,
    this.highlight = false,
    this.target = false,
    required this.color,
    required this.inactiveColor,
    required this.gradientEnabled,
    required this.pad,
    required this.blurSigma,
    required this.baseStyle,
    required this.textScaler,
    required this.textDirection,
    required this.clock,
    required this.start,
    required this.end,
    required this.onTap,
  });

  final String text;
  final bool plain;
  final _LyricsLineRole role;
  final bool active;

  /// Текущая строка в sync-режиме: полный цвет без заливки и блюра.
  final bool highlight;

  /// Следующая за текущей: подсказка «тапните, когда начнётся».
  final bool target;
  final Color color;
  final Color inactiveColor;
  final bool gradientEnabled;
  final double pad;
  final double blurSigma;
  final TextStyle baseStyle;
  final TextScaler textScaler;
  final TextDirection textDirection;
  final PlaybackClock clock;
  final Duration start;
  final Duration end;
  final VoidCallback? onTap;

  @override
  State<_LyricsLineView> createState() => _LyricsLineViewState();
}

class _LyricsLineViewState extends State<_LyricsLineView>
    with SingleTickerProviderStateMixin {
  late final _MotionSpring _opacity;
  late final _MotionSpring _scale;
  late final _LineRepaint _repaint;
  late final Ticker _ticker;
  Duration? _lastElapsed;

  /// Слушатель для painter'а: создаётся один раз и обновляется только при
  /// смене [widget.active] или [widget.clock], а не на каждом rebuild.
  late Listenable _repaintScope;

  final Paint _fillPaint = Paint()..isAntiAlias = true;
  TextPainter? _fillPainter;

  double _paintWidth = -1;
  double _paintMaxWidth = -1;
  String? _paintText;
  bool? _paintPlain;
  TextStyle? _paintBaseStyle;
  TextScaler? _paintTextScaler;
  TextDirection? _paintTextDirection;

  @override
  void initState() {
    super.initState();
    _opacity = _MotionSpring(
      value: _targetOpacity(widget.role),
      stiffness: 190,
      dampingRatio: 1,
      epsilon: 0.002,
    );
    _scale = _MotionSpring(
      value: _targetScale(widget.role),
      stiffness: 210,
      dampingRatio: 1,
      epsilon: 0.0005,
    );
    _repaint = _LineRepaint();
    _ticker = createTicker(_onTick);
    _repaintScope = _resolveRepaintScope();

    if (widget.active) widget.clock.addListener(_onClock);
    if (widget.active && widget.clock.playing && !widget.plain) {
      _ensureTicker();
    }
  }

  @override
  void didUpdateWidget(covariant _LyricsLineView oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.clock != widget.clock) {
      if (oldWidget.active) oldWidget.clock.removeListener(_onClock);
      if (widget.active) widget.clock.addListener(_onClock);
    } else if (oldWidget.active != widget.active) {
      if (widget.active) {
        widget.clock.addListener(_onClock);
      } else {
        widget.clock.removeListener(_onClock);
      }
    }
    if (oldWidget.clock != widget.clock || oldWidget.active != widget.active) {
      _repaintScope = _resolveRepaintScope();
    }

    if (oldWidget.role != widget.role) {
      _applyRole(widget.role, animate: true);
    }

    if (widget.active && widget.clock.playing && !widget.plain) {
      _ensureTicker();
    }

    if (oldWidget.text != widget.text ||
        oldWidget.plain != widget.plain ||
        oldWidget.highlight != widget.highlight ||
        oldWidget.baseStyle != widget.baseStyle ||
        oldWidget.textScaler != widget.textScaler ||
        oldWidget.textDirection != widget.textDirection) {
      _invalidatePainters();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    if (widget.active) widget.clock.removeListener(_onClock);
    _repaint.dispose();
    super.dispose();
  }

  double _targetOpacity(_LyricsLineRole role) {
    switch (role) {
      case _LyricsLineRole.past:
        return _kPastOpacity;
      case _LyricsLineRole.future:
        return _kFutureOpacity;
      case _LyricsLineRole.active:
      case _LyricsLineRole.plain:
        return 1.0;
    }
  }

  double _targetScale(_LyricsLineRole role) {
    return role == _LyricsLineRole.active ? _kActiveScale : 1.0;
  }

  void _applyRole(_LyricsLineRole role, {required bool animate}) {
    final opacity = _targetOpacity(role);
    final scale = _targetScale(role);
    if (animate) {
      _opacity.target = opacity;
      _scale.target = scale;
      _ensureTicker();
    } else {
      _opacity.snap(opacity);
      _scale.snap(scale);
      _repaint.mark();
    }
  }

  void _ensureTicker() {
    if (_ticker.isActive) return;
    _lastElapsed = null;
    _ticker.start();
  }

  void _onTick(Duration elapsed) {
    final dt = _lastElapsed == null
        ? 0.016
        : (elapsed - _lastElapsed!).inMicroseconds / 1000000.0;
    _lastElapsed = elapsed;

    final step = dt.clamp(0.0, 0.064).toDouble();
    var animating = _opacity.step(step);
    animating = _scale.step(step) || animating;
    _repaint.mark();

    final live = widget.active && widget.clock.playing && !widget.plain;
    if (!animating && !live) {
      _ticker.stop();
      _lastElapsed = null;
    }
  }

  void _onClock() {
    if (widget.active && widget.clock.playing && !widget.plain) {
      _ensureTicker();
    }
    _repaint.mark();
  }

  void _invalidatePainters() {
    _fillPainter = null;
    _paintWidth = -1;
    _repaint.mark();
  }

  void _ensurePainters(
    double width,
    TextStyle baseStyle,
    TextScaler scaler,
    TextDirection direction,
  ) {
    // Интерлюдия (пустая synced-строка) рисует точки, текстовый painter не
    // нужен. Plain-строка с пустым текстом сюда не попадает (парсер их
    // схлопывает), но painter для неё всё равно безопасен.
    if (!widget.plain && widget.text.isEmpty) return;

    if (_fillPainter != null &&
        (_paintWidth - width).abs() < 0.5 &&
        _paintText == widget.text &&
        _paintPlain == widget.plain &&
        _paintBaseStyle == baseStyle &&
        _paintTextScaler == scaler &&
        _paintTextDirection == direction) {
      return;
    }

    _paintWidth = width;
    _paintText = widget.text;
    _paintPlain = widget.plain;
    _paintBaseStyle = baseStyle;
    _paintTextScaler = scaler;
    _paintTextDirection = direction;

    // Ширина делится на ACTIVE_SCALE: активная строка масштабируется
    // вокруг левого края и не вылезает за границы поля.
    final maxWidth = math.max(1.0, width / _kActiveScale);
    _paintMaxWidth = maxWidth;

    // Foreground Paint сериализуется в paragraph во время layout(), поэтому
    // корректный цвет должен быть выставлен ДО создания TextPainter.
    final initial = (widget.active && !widget.plain) || widget.highlight
        ? widget.color
        : widget.inactiveColor;
    _fillPaint
      ..shader = null
      ..maskFilter = null
      ..color = initial.withValues(alpha: initial.a);

    _rebuildFillPainter();
  }

  /// Создаёт заново painter: foreground Paint сериализуется в paragraph при
  /// layout(), поэтому после смены цвета/шейдера painter надо пересоздать.
  void _rebuildFillPainter() {
    final base = _paintBaseStyle;
    if (base == null) return;
    _fillPainter = TextPainter(
      text: TextSpan(
        text: widget.text,
        style: base.copyWith(foreground: _fillPaint),
      ),
      textAlign: TextAlign.left,
      textDirection: widget.textDirection,
      textScaler: widget.textScaler,
    )..layout(maxWidth: _paintMaxWidth);
  }

  TextPainter? get currentFillPainter => _fillPainter;

  Listenable _resolveRepaintScope() =>
      widget.active ? Listenable.merge([_repaint, widget.clock]) : _repaint;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      // Пустая synced-строка — интерлюдия. Без подписи скринридер
      // announce'ит пустой узел, чего пользователь не поймёт.
      label: widget.target
          ? context.l10n.lyricsSyncSemantics(
              widget.text.isEmpty
                  ? context.l10n.instrumentalBreak
                  : widget.text,
            )
          : widget.text.isEmpty && !widget.plain
          ? context.l10n.instrumentalBreak
          : widget.text,
      selected: widget.active,
      button: widget.onTap != null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final height = constraints.maxHeight.isFinite
                ? constraints.maxHeight
                : 0.0;
            if (width <= 0 || height <= 0) {
              return const SizedBox.shrink();
            }

            _ensurePainters(
              width,
              widget.baseStyle,
              widget.textScaler,
              widget.textDirection,
            );

            final repaint = _repaintScope;

            return CustomPaint(
              size: Size(width, height),
              painter: _LyricsLinePainter(
                getFillPainter: () => currentFillPainter,
                refreshFillPainter: _rebuildFillPainter,
                fillPaint: _fillPaint,
                opacity: _opacity,
                scale: _scale,
                color: widget.color,
                inactiveColor: widget.inactiveColor,
                gradientEnabled: widget.gradientEnabled,
                pad: widget.pad,
                blurSigma: widget.blurSigma,
                plain: widget.plain,
                active: widget.active,
                highlight: widget.highlight,
                start: widget.start,
                end: widget.end,
                clock: widget.clock,
                textScaler: widget.textScaler,
                fontSize: widget.baseStyle.fontSize ?? _kSyncedFontSize,
                repaint: repaint,
              ),
            );
          },
        ),
      ),
    );
  }
}

// ── Painter строки ─────────────────────────────────────────────────────────

class _LyricsLinePainter extends CustomPainter {
  _LyricsLinePainter({
    required this.getFillPainter,
    required this.refreshFillPainter,
    required this.fillPaint,
    required this.opacity,
    required this.scale,
    required this.color,
    required this.inactiveColor,
    required this.gradientEnabled,
    required this.pad,
    required this.blurSigma,
    required this.plain,
    required this.active,
    required this.highlight,
    required this.start,
    required this.end,
    required this.clock,
    required this.textScaler,
    required this.fontSize,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final TextPainter? Function() getFillPainter;
  final VoidCallback refreshFillPainter;
  final Paint fillPaint;
  final _MotionSpring opacity;
  final _MotionSpring scale;
  final Color color;
  final Color inactiveColor;
  final bool gradientEnabled;
  final double pad;
  final double blurSigma;
  final bool plain;
  final bool active;
  final bool highlight;
  final Duration start;
  final Duration end;
  final PlaybackClock clock;
  final TextScaler textScaler;
  final double fontSize;

  @override
  void paint(Canvas canvas, Size size) {
    final alpha = opacity.value.clamp(0.0, 1.0).toDouble();
    final currentScale = scale.value;
    final contentHeight = math.max(0.0, size.height - pad * 2);

    canvas.save();
    canvas.translate(0, pad);
    canvas.translate(0, contentHeight / 2);
    canvas.scale(currentScale, currentScale);
    canvas.translate(0, -contentHeight / 2);

    if (!plain && getFillPainter() == null) {
      _paintInterlude(canvas, alpha);
    } else if (active && !plain) {
      _paintActive(canvas, alpha);
    } else {
      _paintStatic(canvas, alpha);
    }

    canvas.restore();
  }

  void _paintStatic(Canvas canvas, double alpha) {
    if (getFillPainter() == null) return;

    final base = highlight ? color : inactiveColor;
    fillPaint
      ..shader = null
      ..maskFilter = !highlight && blurSigma > 0.01
          ? ui.MaskFilter.blur(ui.BlurStyle.normal, blurSigma)
          : null
      ..color = base.withValues(alpha: base.a * alpha);
    refreshFillPainter();
    final painter = getFillPainter();
    painter?.paint(canvas, Offset.zero);
  }

  void _paintActive(Canvas canvas, double alpha) {
    if (getFillPainter() == null) return;

    if (!gradientEnabled) {
      fillPaint
        ..shader = null
        ..maskFilter = null
        ..color = color;
      refreshFillPainter();
      getFillPainter()?.paint(canvas, Offset.zero);
      return;
    }

    final progress = _lineProgress();
    final height = math.max(1.0, getFillPainter()!.height);
    final boundary = (progress * 1.2 - 0.2) * height;
    // Цвета берутся из палитры без умножения на пружинную прозрачность:
    // иначе в момент активации строка выглядит как tertiary → secondary.
    final filled = color;
    final unfilled = inactiveColor;

    // Градиентная «заливка» строки: полоса высотой 20% высоты текста
    // проезжает сверху вниз. Цвета — строго из палитры:
    // textPrimary (filled) → textSecondary (unfilled).
    // Paint.color модулирует шейдер в Skia: после неактивной строки в нём
    // остаётся приглушённый цвет, поэтому перед шейдером ставим непрозрачный
    // white — цвета градиента должны идти строго из палитры.
    fillPaint
      ..color = Colors.white
      ..maskFilter = null
      ..shader = ui.Gradient.linear(
        Offset(0, boundary),
        Offset(0, boundary + height * 0.2),
        <Color>[filled, unfilled],
        <double>[0.0, 1.0],
        ui.TileMode.clamp,
      );

    refreshFillPainter();
    getFillPainter()?.paint(canvas, Offset.zero);
    fillPaint
      ..shader = null
      ..color = color;
  }

  void _paintInterlude(Canvas canvas, double alpha) {
    final fontSize = textScaler.scale(this.fontSize);
    final dotSize = fontSize * 0.32;
    final gap = dotSize * 0.55;
    final centerY = fontSize * 0.45;

    canvas.save();

    final dotPaint = Paint()..isAntiAlias = true;
    if (active && gradientEnabled) {
      // Та же градиентная полоса, что и у обычной строки: все три точки
      // закрашиваются одновременно по мере прохода полосы сверху вниз.
      // Paint.color = white, чтобы цвета шейдера не модулировались Skia.
      final bandHeight = fontSize;
      final boundary = (_lineProgress() * 1.2 - 0.2) * bandHeight;
      dotPaint
        ..color = Colors.white
        ..shader = ui.Gradient.linear(
          Offset(0, boundary),
          Offset(0, boundary + bandHeight * 0.2),
          <Color>[color, inactiveColor],
          <double>[0.0, 1.0],
          ui.TileMode.clamp,
        );
    } else {
      final base = active ? color : inactiveColor;
      dotPaint
        ..color = base.withValues(alpha: base.a * alpha)
        ..maskFilter = !active && blurSigma > 0.01
            ? ui.MaskFilter.blur(ui.BlurStyle.normal, blurSigma)
            : null;
    }

    for (var i = 0; i < 3; i++) {
      canvas.drawCircle(
        Offset(dotSize / 2 + i * (dotSize + gap), centerY),
        dotSize / 2,
        dotPaint,
      );
    }

    canvas.restore();
  }

  double _lineProgress() {
    final startMs = start.inMilliseconds;
    final endMs = end.inMilliseconds;
    if (endMs <= startMs) return 1.0;
    final now = clock.position.inMilliseconds;
    return ((now - startMs) / (endMs - startMs)).clamp(0.0, 1.0).toDouble();
  }

  @override
  bool shouldRepaint(covariant _LyricsLinePainter oldDelegate) {
    return oldDelegate.opacity != opacity ||
        oldDelegate.scale != scale ||
        oldDelegate.color != color ||
        oldDelegate.inactiveColor != inactiveColor ||
        oldDelegate.gradientEnabled != gradientEnabled ||
        oldDelegate.pad != pad ||
        oldDelegate.blurSigma != blurSigma ||
        oldDelegate.plain != plain ||
        oldDelegate.active != active ||
        oldDelegate.highlight != highlight ||
        oldDelegate.start != start ||
        oldDelegate.end != end ||
        oldDelegate.clock != clock ||
        oldDelegate.textScaler != textScaler ||
        oldDelegate.fontSize != fontSize;
  }
}

// ── Пустые состояния ───────────────────────────────────────────────────────

class _LyricsEmptyLayout extends StatelessWidget {
  const _LyricsEmptyLayout({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final minHeight = constraints.maxHeight.isFinite
            ? math.max(0.0, constraints.maxHeight - 24)
            : 0.0;
        return SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: minHeight),
            child: Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: children),
            ),
          ),
        );
      },
    );
  }
}

// ── Общие helpers ──────────────────────────────────────────────────────────

TextStyle _lyricsTextStyle(
  BuildContext context, {
  required bool plain,
  required double fontSize,
  required FontWeight fontWeight,
}) {
  final base = Theme.of(context).textTheme.bodyMedium ?? const TextStyle();
  // Без color/foreground: painter сам выставляет Paint, а замеряющий
  // TextPainter добавляет временный цвет. Иначе copyWith(foreground:)
  // конфликтует с унаследованным color.
  return TextStyle(
    inherit: true,
    fontFamily: base.fontFamily,
    fontFamilyFallback: base.fontFamilyFallback,
    fontSize: plain ? _kPlainFontSize : fontSize,
    fontWeight: fontWeight,
    height: _kLineHeight,
    letterSpacing: base.letterSpacing,
    wordSpacing: base.wordSpacing,
    textBaseline: base.textBaseline,
    leadingDistribution: base.leadingDistribution,
  );
}

double _measureLineHeight(
  String text,
  double width, {
  required bool plain,
  required TextScaler scaler,
  required TextDirection direction,
  required TextStyle baseStyle,
  required double pad,
}) {
  if (!plain && text.isEmpty) {
    return scaler.scale(baseStyle.fontSize ?? _kSyncedFontSize) * 0.9 + pad * 2;
  }

  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: baseStyle.copyWith(color: const Color(0xFF000000)),
    ),
    textAlign: TextAlign.left,
    textDirection: direction,
    textScaler: scaler,
  )..layout(maxWidth: math.max(1.0, width / _kActiveScale));
  final height = painter.height + pad * 2;
  painter.dispose();
  return height;
}

/// Малый ряд lyrics-режима: обложка [kLyricsSmallArtSize]×
/// [kLyricsSmallArtSize] (радиус [kLyricsSmallArtRadius]) + название и
/// артист с выравниванием влево.
class PlayerLyricsTrackRow extends StatelessWidget {
  const PlayerLyricsTrackRow({
    super.key,
    required this.colors,
    required this.title,
    this.artist,
    this.artwork,
    this.smallArtKey,
    this.artOpacity = 1.0,
    this.textOpacity = 1.0,
    this.lyricsTextKey,
    this.titleKey,
    this.artistKey,
  });

  /// Ключ малого слота обложки — точка посадки морф-полёта (оверлей и
  /// переключение lyrics внутри плеера).
  final GlobalKey? smallArtKey;

  /// Ключ текстового блока ряда — точка посадки полёта текста морфа
  /// оверлея в lyrics-режиме. Блок — tight-рект глифов (Align centerLeft
  /// сжимает Column до естественной ширины текста): MorphTextFlight лерпит
  /// центр копии к ЦЕНТРУ слота, поэтому для выровненного влево текста
  /// слот обязан совпадать с глифами — иначе у коротких названий летящая
  /// копия и статика разъезжаются по горизонтали.
  final GlobalKey? lyricsTextKey;
  final Key? titleKey;
  final Key? artistKey;

  final AppColors colors;
  final String title;
  final String? artist;

  /// Тот же провайдер, что у большой обложки — один источник картинки,
  /// смена слоёв бесшовна.
  final ImageProvider? artwork;

  /// Прозрачность малой обложки: 0 на время полёта летящей копии
  /// (саму обложку рисует слой полёта), раскладка сохраняется.
  final double artOpacity;

  /// Прозрачность текстового блока: 0 на время полёта летящей текстовой
  /// копии морфа оверлея.
  final double textOpacity;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Opacity(
          opacity: artOpacity.clamp(0.0, 1.0),
          child: Semantics(
            image: true,
            label: context.l10n.playerLayoutMiniArtwork,
            child: Container(
              key: smallArtKey,
              width: kLyricsSmallArtSize,
              height: kLyricsSmallArtSize,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: colors.elevated,
                borderRadius: BorderRadius.circular(kLyricsSmallArtRadius),
              ),
              child: artwork == null
                  ? null
                  : Image(
                      image: artwork!,
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                    ),
            ),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          // Align ОСЛАБЛЯЕТ констрейнты Expanded: Column сжимается до
          // естественной ширины текста — замер lyricsTextKey даёт
          // tight-рект глифов (см. док у lyricsTextKey). Визуально ничего
          // не меняется: текст прижат влево и отцентрован по вертикали
          // ряда, как и раньше.
          child: Align(
            alignment: Alignment.centerLeft,
            child: KeyedSubtree(
              key: lyricsTextKey,
              child: Opacity(
                opacity: textOpacity.clamp(0.0, 1.0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      key: titleKey,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: playerTitleStyle(
                        PlayerElementVariants.titleCompactLeft,
                        lyrics: true,
                      ).copyWith(color: colors.textPrimary),
                    ),
                    Text(
                      artist ?? '',
                      key: artistKey,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: playerArtistStyle(
                        PlayerElementVariants.artistCompactLeft,
                        lyrics: true,
                      ).copyWith(color: colors.textSecondary),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
