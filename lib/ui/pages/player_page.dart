// lib/ui/pages/player_page.dart

import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:audio_service/audio_service.dart'
    show AudioProcessingState, MediaItem, PlaybackState;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/artwork_helper.dart';
import '../../core/artwork_image_provider.dart';
import '../../core/lyrics/lyrics_providers.dart';
import '../../core/mobile_player/player_layout.dart';
import '../../core/mobile_player/player_layout_metrics.dart';
import '../../core/mobile_player/player_layout_solver.dart';
import '../../core/player_service_interface.dart';
import '../../core/providers.dart';
import '../../core/providers/mobile_player_layout_provider.dart';
import '../../l10n/l10n.dart';
import '../l10n/display_text.dart';
import '../desktop/desktop_layout.dart';
import '../effects/motion.dart';
import '../widgets/queue_sheet.dart';

import 'player/player_background.dart';
import 'player/player_bottom_actions.dart';
import 'player/player_controls.dart';
import 'player/player_interactive_artwork.dart';
import 'player/player_lyrics_panel.dart';
import 'player/player_morph.dart';
import 'player/player_progress_bar.dart';
import 'player/player_title_scroller.dart';
import 'player/layout/player_layout_canvas.dart';
import 'player/layout/player_layout_elements.dart';
import 'player/layout/player_layout_playback.dart';
import 'player/layout/player_layout_reference.dart';

class PlayerPage extends StatelessWidget {
  const PlayerPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: Color(0xFF000000),
      body: PlayerContent(),
    );
  }
}

/// Содержимое плеера.
///
/// Участвует в морфинге мини-плеера: во время полёта ([artworkHidden])
/// слот обложки остаётся в раскладке, но рисуется пустым — летящую
/// обложку рисует оверлей (см. player_morph.dart), и на посадке
/// (t = 1) они совпадают пиксель-в-пиксель. Слот замеряется после
/// раскладки и уходит наверх через [onArtSlotMeasured].
class PlayerContent extends ConsumerStatefulWidget {
  const PlayerContent({
    super.key,
    this.onClose,
    this.active = true,
    this.artworkHidden = false,
    this.titleInFlight = false,
    this.artistInFlight = false,
    this.flightT = 1.0,
    this.onArtSlotMeasured,
    this.onTitleSlotMeasured,
    this.onArtistSlotMeasured,
    this.onArtSlotMissing,
    this.onTitleSlotMissing,
    this.onArtistSlotMissing,
    this.onTextRowsSeparated,
    this.onLyricsModeChanged,
  });

  static const contentInsets = EdgeInsets.fromLTRB(
    MobilePlayerBounds.contentPadding,
    8,
    MobilePlayerBounds.contentPadding,
    28,
  );

  final VoidCallback? onClose;
  final bool active;

  /// Спрятать обложку (Opacity 0, раскладка сохраняется) на время
  /// полёта летящей копии.
  final bool artworkHidden;

  final bool titleInFlight;
  final bool artistInFlight;

  /// Прогресс полёта морфа оверлея [0..1] (сырой t контроллера). Нужен
  /// статичным слоям, которые скрыты на время полёта: вместо жёсткого
  /// появления на посадке они проявляются синхронно с растворением
  /// летящей копии (иначе — разрыв: копия исчезла, статика ещё нет).
  ///
  final double flightT;

  /// Слот обложки замерен (координаты; локальные, совпадающие с
  /// экранными при t = 1). Вызывается после кадра раскладки.
  final ValueChanged<Rect>? onArtSlotMeasured;

  /// Блок title+artist в раскладке замерен (те же координаты) — точка
  /// посадки полёта текста в морфинге (см. MorphTextFlight).
  final ValueChanged<Rect>? onTitleSlotMeasured;

  /// Отдельная строка исполнителя (пользовательская раскладка).
  final ValueChanged<Rect>? onArtistSlotMeasured;

  /// Целевого элемента нет в дереве (скрыт настройкой раскладки или
  /// отсутствует): оверлей должен погасить соответствующий полёт, а не
  /// сажать его в устаревшую точку.
  final VoidCallback? onArtSlotMissing;
  final VoidCallback? onTitleSlotMissing;
  final VoidCallback? onArtistSlotMissing;

  /// Название и исполнитель разнесены (или одна из строк скрыта) —
  /// оверлей летит двумя копиями, а не общим блоком.
  final ValueChanged<bool>? onTextRowsSeparated;

  /// Режим текста песни изменился. Оверлей использует явный флаг для
  /// посадки полётов вместо эвристики по ширине слота.
  final ValueChanged<bool>? onLyricsModeChanged;

  @override
  ConsumerState<PlayerContent> createState() => _PlayerContentState();
}

class _PlayerContentState extends ConsumerState<PlayerContent>
    with TickerProviderStateMixin {
  late final QueueSheetController _queueCtrl;

  String? _cachedArtworkUrl;
  ImageProvider? _cachedArtwork;

  // --- Константы раскладки ---
  static const double _wideBreakpoint = 1000;
  static const double _desktopMaxWidth = 600;
  static const double _mobileArtMaxSize = 420;
  static const double _artHeightFactor = 0.85;
  static const double _artPreferredMax = 480;
  static const double _artMinSize = 280;
  static const double _artMaxSize = 520;

  // --- Радиусы и тень обложки ---
  /// Базовый радиус обложки при воспроизведении (исходный размер).
  /// PlayerInteractiveArtwork / Artwork, чтобы вид совпадал.
  static const double _artworkRadiusPlaying = 15;

  /// Радиус в уменьшенной версии (на паузе) — углы скруглены сильнее.
  static const double _artworkRadiusPaused = 30;

  static const double _artworkShadowBlur = 10;
  static const double _artworkShadowSpread = 0;
  static const double _artworkShadowOffsetY = 0;
  static const double _artworkShadowOpacity = 0.15;

  // 28 instead of 30: at 360×793 the full-player column overflowed by 1.3 px.
  static const double _vSpaceLarge = 28;
  static const double _vSpaceMedium = 24;
  static const double _vSpaceSmall = 16;

  static const double _hArtToControls = 56;
  static const double _hTitleToArtist = 4;
  static const double _hArtistToControls = 32;
  static const double _hControlsToProgress = 20;
  static const double _hProgressToActions = 24;

  // --- Анимация обложки ---
  /// Масштаб обложки на паузе (уменьшена на 7%).
  static const double _artworkPausedScale = 0.93;

  /// Масштаб при воспроизведении (исходный размер).
  static const double _artworkPlayingScale = 1.0;
  static const Duration _artworkScaleDuration = MotionDurations.long;

  // --- Морфинг мини-плеера ---
  // Стартовые геометрия/радиус обложки мини-версии — в player_morph.dart
  // (MorphStart), поэтому здесь объявлений-дубликатов нет.

  /// Слот обложки в координатах корня PlayerContent. Координаты оверлея
  /// и контента совпадают: обе вершины — Positioned.fill в одном Stack.
  /// Измеряется после раскладки ([_measureArtSlot]).
  Rect? _artSlotRect;
  final GlobalKey _artKey = GlobalKey();

  /// Радиусы обложки обеих кастомных сцен на момент замера. `null` —
  /// сцена штатная: радиус берётся из констант штатной ветки.
  double? _artSlotRadius;
  double? _smallArtSlotRadius;

  /// Блок title+artist в вертикальной раскладке (см. [_buildVerticalLayout]).
  Rect? _titleSlotRect;
  final GlobalKey _titleBlockKey = GlobalKey();

  // При кроссфейде обе раскладки могут быть смонтированы одновременно.
  final _customPlayerSlots = (
    artwork: GlobalKey(),
    title: GlobalKey(),
    artist: GlobalKey(),
  );
  final _customLyricsSlots = (
    artwork: GlobalKey(),
    title: GlobalKey(),
    artist: GlobalKey(),
  );

  ({GlobalKey artwork, GlobalKey title, GlobalKey artist})
  get _activeCustomSlots =>
      _lyricsF >= 0.5 ? _customLyricsSlots : _customPlayerSlots;

  bool _morphMeasurementScheduled = false;

  /// Доля перемотки под пальцем — общая для дорожки и отметок времени
  /// пользовательской раскладки. Холст не перестраивается на каждый тик.
  final ValueNotifier<double?> _layoutDragFraction = ValueNotifier<double?>(
    null,
  );

  /// Последнее известное состояние воспроизведения для обложки. `null` —
  /// состояние ещё не приходило после монтирования (например, при раскрытии
  /// оверлея); первое значение применяется без анимации.
  bool? _lastPlaying;

  /// Активен ли пользовательский холст (а не штатная ветка «Как сейчас»
  /// или lyrics-сцена). Нужен замеру текста: в штатной ветке
  /// `_titleBlockKey` — общий блок названия и исполнителя.
  bool _customLayoutActive = false;

  /// Своя геометрия хотя бы у одной сцены: обе сцены участвуют в кроссфейде.
  bool _separateLyricsScenes = false;

  /// Какая из сцен кроссфейда рисуется пользовательским холстом.
  bool _customNormalActive = false;
  bool _customLyricsActive = false;

  /// На время полёта обложки (плеер → lyrics) статичные обложки обеих
  /// сцен спрятаны — их везёт летящая копия.
  bool _artFlightHidden = false;

  // --- Lyrics-режим (текст песни) ---
  // Только вертикальная раскладка; без сервисов поиска — фолбек «Not found».
  // Кроссфейд по референсу md3_player (PlayerSheet.setLyricsFraction):
  // группа A (обложка + title) — alpha 1 − f·1.6, lyrics-панель —
  // alpha (f − 0.35)/0.65. В отличие от md3 движение вниз: группа A
  // уходит вниз, панель въезжает сверху и опускается на место.
  static const Duration _lyricsDuration = MotionDurations.page;

  /// Вертикальный ход кроссфейда (как 24dp в PlayerSheet.md3).
  static const double _lyricsShift = 24;

  late final AnimationController _lyricsAnim = AnimationController(
    vsync: this,
    duration: _lyricsDuration,
  );

  /// Флаг lyrics-режима. Переживает сворачивание плеера (см.
  /// didUpdateWidget), но сбрасывается при переходе в wide-раскладку:
  /// lyrics-UI существует только в вертикальной, иначе режим застревает —
  /// без кнопки выхода и с фоном blur без обложки.
  bool _lyricsMode = false;
  bool _referenceLyrics = false;

  /// Счётчик запросов «Save & sync» из редактора текста.
  int _lyricsSyncRequest = 0;

  /// Актуальный признак wide-раскладки. Обновляется в LayoutBuilder'е
  /// build (в фазе раскладки, до post-frame callback'а) и читается там же
  /// для мгновенного сброса lyrics-режима (см. addPostFrameCallback).
  bool _isWideLayout = false;

  /// Прогресс lyrics-режима. Кривая СИММЕТРИЧНАЯ (easeInOutCubic):
  /// вперёд и назад — одинаковые время и форма. Раньше стояла
  /// easeInOutCubicEmphasized из md3 — у неё плоский хвост, и на
  /// реверсе (значение контроллера 1 → 0) анимация начиналась с
  /// «мёртвой зоны»: визуально обратное включение играло дольше.
  double get _lyricsF =>
      _referenceLyrics ? 1 : Curves.easeInOutCubic.transform(_lyricsAnim.value);

  double get _stockLyricsF =>
      _separateLyricsScenes ? (_lyricsF >= 0.5 ? 1.0 : 0.0) : _lyricsF;

  /// Группа A (обложка + большой title) растворяется на первых ~62%.
  double _playerAlpha(double fraction) => (1 - fraction * 1.6).clamp(0.0, 1.0);

  /// Lyrics-панель проявляется с ~35%.
  double _lyricsAlpha(double fraction) =>
      ((fraction - 0.35) / 0.65).clamp(0.0, 1.0);

  /// Ключ малой обложки lyrics-панели (слот ряда title/artist).
  final GlobalKey _smallArtKey = GlobalKey();

  /// Ключ текстового блока малого ряда — точка посадки полёта текста
  /// морфа оверлея в lyrics-режиме.
  final GlobalKey _lyricsTextKey = GlobalKey();

  /// Слот МАЛОЙ обложки (ряд lyrics) в локальных координатах корня —
  /// старт/посадка морф-полёта внутри плеера. Малый ряд теперь в дереве
  /// всегда (прозрачность управляет видимостью), поэтому слот измерим
  /// в любой фазе.
  Rect? _smallArtSlotRect;

  void _toggleLyrics() {
    setState(() => _lyricsMode = !_lyricsMode);
    _updateLyricsAnimation();
  }

  void _updateLyricsAnimation() {
    if (MediaQuery.disableAnimationsOf(context)) {
      _lyricsAnim.value = _lyricsMode ? 1 : 0;
      return;
    }
    if (_lyricsMode) {
      _lyricsAnim.forward();
    } else {
      _lyricsAnim.reverse();
    }
  }

  /// «Save & sync»: открыть lyrics-панель и войти в ручную синхронизацию.
  void _requestLyricsSync() {
    setState(() {
      _lyricsMode = true;
      _lyricsSyncRequest++;
    });
    if (!_lyricsAnim.isCompleted) _updateLyricsAnimation();
  }

  @override
  void initState() {
    super.initState();
    _queueCtrl = QueueSheetController(vsync: this);
    _lyricsAnim.addListener(_onLyricsTick);
  }

  /// Замер слотов следовал за полным rebuild страницы на каждом тике.
  /// Теперь страница не пересобирается, поэтому сохраняем замер лёгким
  /// post-frame колбэком без setState.
  void _onLyricsTick() {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _measureArtSlot();
      _measureTitleSlot();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _queueCtrl.scaleDuration = (duration) => Motion.duration(context, duration);
    _lyricsAnim.duration = Motion.duration(context, _lyricsDuration);
  }

  @override
  void dispose() {
    _queueCtrl.dispose();
    _lyricsAnim.removeListener(_onLyricsTick);
    _lyricsAnim.dispose();
    _layoutDragFraction.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(PlayerContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Lyrics-режим ПЕРЕЖИВАЕТ сворачивание: при разворачивании плеер
    // открывается в том же режиме. Целевой слот морфа оверлея следует
    // за режимом (см. _measureArtSlot/_measureTitleSlot), поэтому точка
    // посадки полёта всегда совпадает с видимой обложкой. Состояние
    // (и _lyricsAnim) живёт, пока контент смонтирован — оверлей держит
    // его в дереве и в свёрнутом состоянии.
    // При закрытии сброс не нужен: летящая копия оверлея и так прячет
    // слот на время полёта (artworkHidden).
    //
    // СТАРТ ПОЛЁТА МОРФА: если кроссфейд
    // lyrics не доехал (тоггл прямо перед сворачиванием/разворачиванием),
    // на первых кадрах полёта была видна середина кроссфейда — уходящее
    // состояние панели, «микро-появление предыдущей панели». Догоняем
    // переход мгновенно: к первому кадру полёта панель всегда
    // устоявшаяся (сам полёт морфа несёт визуальный переход).
    if (_isMorphing(widget.flightT) && !_isMorphing(oldWidget.flightT)) {
      final target = _lyricsMode ? 1.0 : 0.0;
      if (_lyricsAnim.value != target) {
        _lyricsAnim
          ..stop()
          ..value = target;
      }
    }
  }

  static bool _isMorphing(double progress) => progress > 0 && progress < 1;

  void _scheduleMorphSlotMeasurement() {
    if (_morphMeasurementScheduled) return;
    _morphMeasurementScheduled = true;
    final binding = WidgetsBinding.instance;
    binding.addPostFrameCallback((_) {
      _morphMeasurementScheduled = false;
      if (!mounted) return;
      _measureArtSlot();
      _measureTitleSlot();
      widget.onLyricsModeChanged?.call(_lyricsMode);
      // Wide-раскладка lyrics-UI не содержит (кнопка тоггла там
      // отключена), а режим, включённый в узком окне, иначе застревает.
      // Сброс МГНОВЕННЫЙ (fast-forward, а не reverse): reverse прогнал бы
      // _lyricsArtFlight по устаревшим вертикальным слотам. Один кадр со
      // спрятанной обложкой фона допустим — AnimatedSwitcher внутри
      // PlayerBackground вернёт её фейдом. Слоты морфа не чистим: wide
      // бывает только на десктопе, а мини-оверлей там не монтируется.
      if (_isWideLayout && (_lyricsMode || _lyricsAnim.value != 0)) {
        setState(() => _lyricsMode = false);
        widget.onLyricsModeChanged?.call(false);
        _lyricsAnim
          ..stop()
          ..value = 0.0;
      }
    });
    binding.ensureVisualUpdate();
  }

  Widget _belowQueue(Widget child) => AnimatedBuilder(
    animation: _queueCtrl,
    child: child,
    builder: (context, child) {
      // The scrim intercepts taps even when the sheet is only partly open.
      final covered = !_queueCtrl.isClosed;
      return ExcludeFocus(
        excluding: covered,
        child: ExcludeSemantics(excluding: covered, child: child),
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final player = ref.watch(playerServiceProvider);
    final reference = PlayerLayoutReference.maybeOf(context);
    _referenceLyrics = reference?.lyricsMode ?? false;
    // Полная перестройка контента на КАЖДЫЙ тик lyrics-анимации.
    //
    // Пропы ВНЕ кроссфейда сцены зависят от значения контроллера — прежде
    // всего artworkOpacity фона (1 − _lyricsF) и геометрия морф-полёта
    // lyrics (_lyricsArtFlight). Историческая причина та же: условие
    // видимости blur-фона («value <= 0») при тоггле фиксировалось со
    // СТАРЫМ значением до ближайшей сторонней перестройки — сворачивания,
    // где AnimatedSwitcher фона резко запускал фейд («микропоказ
    // предыдущего состояния»). Теперь фон гаснет синхронно с панелью
    // (artworkOpacity), но его прозрачность по-прежнему надо обновлять
    // КАЖДЫЙ тик: полный rebuild держит все пропы актуальными в том же
    // кадре, что и кроссфейд.
    return AnimatedBuilder(
      animation: _lyricsAnim,
      builder: (context, _) => StreamBuilder<MediaItem?>(
        stream: reference == null ? player.mediaItem : null,
        initialData: reference?.item,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting &&
              !snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return Center(
              child: Text(
                context.l10n.playbackError('${snap.error}'),
                style: const TextStyle(color: Colors.white),
              ),
            );
          }

          final item = snap.data;

          return Consumer(
            builder: (context, ref, _) {
              _scheduleMorphSlotMeasurement();
              final colors = ref.watch(animatedPaletteProvider);
              final background = ref.watch(
                appThemeModeProvider.select((mode) => mode.playerBackground),
              );
              // Стиль анимации оверлея управляет и переключением lyrics:
              // morphing — обложка летит между слотами (морф-полёт),
              // fade — кроссфейд со сдвигом.
              final morphAnim =
                  ref.watch(playerOverlayAnimationProvider) ==
                  PlayerOverlayAnimation.morphing;
              // Видимая доля контента при морфинге управляется оверлеем
              // (Opacity поверх скейлящегося слоя), здесь просто контент.
              Widget content = item == null
                  ? Center(
                      child: Text(
                        context.l10n.noTrack,
                        style: TextStyle(color: colors.textSecondary),
                      ),
                    )
                  : Stack(
                      children: [
                        _belowQueue(
                          LayoutBuilder(
                            builder: (context, c) {
                              final wide =
                                  isDesktop && c.maxWidth >= _wideBreakpoint;
                              // Для post-frame сброса lyrics: флаг обновляется
                              // в фазе раскладки, до колбэка (см. поле).
                              _isWideLayout = wide;
                              // Только вертикальная сцена зависит от хода
                              // lyrics. Остальная страница (потоки, Consumer,
                              // очередь) не должна пересобираться на кадр.
                              final layout = Padding(
                                padding: PlayerContent.contentInsets,
                                child: wide
                                    ? _buildHorizontalLayout(
                                        c,
                                        item,
                                        player,
                                        colors,
                                      )
                                    : AnimatedBuilder(
                                        animation: _lyricsAnim,
                                        builder: (context, _) =>
                                            _buildVerticalLayout(
                                          item,
                                          player,
                                          colors,
                                          morphAnim,
                                        ),
                                      ),
                              );
                              return layout;
                            },
                          ),
                        ),
                        if (reference == null)
                          QueueSheet(controller: _queueCtrl, player: player),
                      ],
                    );

              // Корневой Stack: морф-полёт lyrics (включение/выключение
              // режима при morphing-настройке) рисуется НАД контентом в
              // координатах корня [PlayerContent] — они совпадают с
              // координатами оверлея (обе вершины — Positioned.fill).
              // Прозрачность фона и полёт слушают _lyricsAnim локально:
              // StreamBuilder, Consumer и QueueSheet не пересобираются.
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: AnimatedBuilder(
                      animation: _lyricsAnim,
                      builder: (context, _) => PlayerBackground(
                        style: background,
                        colors: colors,
                        player: player,
                        loudnessGlow: ref.watch(ambientGlowEnabledProvider),
                        timingOffset: ref.watch(
                          lyricsTimingProvider.select((s) => s.offset),
                        ),
                        onAudioOutputProbe: () =>
                            ref.read(lyricsTimingProvider.notifier).refresh(),
                        artwork: background == PlayerBackgroundStyle.blur
                            ? _artworkFor(item)
                            : null,
                        artworkOpacity:
                            background == PlayerBackgroundStyle.blur
                                ? 1 - _lyricsF
                                : 1.0,
                        animate: widget.active,
                        child: SafeArea(child: content),
                      ),
                    ),
                  ),
                  if (item != null)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: AnimatedBuilder(
                          animation: _lyricsAnim,
                          builder: (context, _) =>
                              _lyricsArtFlight(item, morphAnim) ??
                              const SizedBox.shrink(),
                        ),
                      ),
                    ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  /// Источник обложки для фона. Кэшируется по URL, а не по id трека: у того
  /// же трека artUri меняется, когда обложка докачалась или её заменили.
  /// Ненайденный файл не кэшируется: обложка может докачаться позже.
  ImageProvider? _artworkFor(MediaItem? item) {
    final url = item?.artUri?.toString();
    if (url == null || url.isEmpty) return null;
    if (url != _cachedArtworkUrl || _cachedArtwork == null) {
      _cachedArtworkUrl = url;
      _cachedArtwork = artworkImageProvider(url);
    }
    return _cachedArtwork;
  }

  /// Обложка с анимацией масштаба, скругления и тенью.
  ///
  /// • На паузе: scale = [_artworkPausedScale], радиус углов = [_artworkRadiusPaused] (30).
  /// • При воспроизведении: scale = 1.0, радиус = [_artworkRadiusPlaying].
  /// • Тень рисуется внешним контейнером (без clipBehavior, чтобы не обрезалась),
  ///   а внутренний контейнер обрезает саму картинку по радиусу.
  Widget _buildArtwork({
    required MediaItem item,
    required double size,
    required PlayerServiceInterface player,
  }) {
    final preview = PlayerLayoutReference.maybeOf(context)?.playback;
    return StreamBuilder<PlaybackState>(
      stream: preview == null ? player.playbackState : preview.playbackStream,
      initialData: preview?.playback,
      builder: (context, snap) {
        // Сервис засеивает стрим пустым PlaybackState() (idle, playing =
        // false) ещё до старта трека, и это значение приходит при КАЖДОЙ
        // новой подписке. Если принять его за правду, обложка встаёт в
        // «паузу», а следующим кадром приходит реальное состояние и
        // запускается анимация — визуальный скачок при раскрытии плеера.
        // Поэтому состояния без трека (idle) игнорируем и держим прошлое
        // известное (до первого — считаем, что трек играет: исходный вид).
        final data = preview != null && preview.playbackStream == null
            ? preview.playback
            : snap.data;
        final known =
            data != null && data.processingState != AudioProcessingState.idle;
        final playing = known ? data.playing : (_lastPlaying ?? true);
        // Первое осмысленное состояние применяем без анимации: анимировать
        // не от чего, а «доезд» из паузы в воспроизведение и был дефектом.
        final instant = _lastPlaying == null;
        if (known) _lastPlaying = playing;
        final radius = playing ? _artworkRadiusPlaying : _artworkRadiusPaused;
        final duration = instant ? Duration.zero : _artworkScaleDuration;

        return AnimatedScale(
          scale: playing ? _artworkPlayingScale : _artworkPausedScale,
          duration: duration,
          curve: Curves.easeOutCubic,
          child: AnimatedContainer(
            duration: duration,
            curve: Curves.easeOutCubic,
            // Тень (рисуется снаружи, поэтому clipBehavior здесь НЕ задаём).
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: _artworkShadowOpacity),
                  blurRadius: _artworkShadowBlur,
                  spreadRadius: _artworkShadowSpread,
                  offset: const Offset(0, _artworkShadowOffsetY),
                ),
              ],
            ),
            child: AnimatedContainer(
              duration: duration,
              curve: Curves.easeOutCubic,
              // Обрезка самой обложки по радиусу (плавно анимируется).
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(radius),
              ),
              child: IgnorePointer(
                ignoring: preview != null,
                child: PlayerInteractiveArtwork(
                  item: item,
                  size: size,
                  aspectRatio: artAspectRatio(item),
                  player: player,
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _artistText(
    MediaItem? item,
    AppColors colors, {
    bool centered = false,
  }) {
    return Text(
      displayMediaArtist(context, item),
      textAlign: centered ? TextAlign.center : null,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: playerArtistStyle(
        PlayerElementVariants.artistCenter,
      ).copyWith(color: colors.textSecondary),
    );
  }

  Widget _buildVerticalLayout(
    MediaItem item,
    PlayerServiceInterface player,
    AppColors colors,
    bool morphAnim,
  ) {
    final config = ref.watch(mobilePlayerLayoutProvider).activeConfig;
    final f = _lyricsF;
    final useLyricsLayout = f >= 0.5;
    final allowCustom =
        PlayerLayoutReference.maybeOf(context) == null && !isDesktop;
    final customNormal = allowCustom && usesCustomGridLayout(config.layout);
    final customLyrics = allowCustom && config.lyricsLayout != null;
    _separateLyricsScenes = customNormal || customLyrics;
    _customNormalActive = customNormal;
    _customLyricsActive = customLyrics;
    _customLayoutActive = useLyricsLayout ? customLyrics : customNormal;
    // Полёт обложки идёт между большой обложкой обычной сцены и малой
    // обложкой lyrics-сцены. Статичные обложки обеих сцен на это время
    // прячутся, иначе на посадке видна вторая копия.
    final artFlight =
        morphAnim &&
        f > 0 &&
        f < 1 &&
        _artworkFor(item) != null &&
        _artSlotRect != null &&
        _smallArtSlotRect != null;
    _artFlightHidden = artFlight;
    if (!_separateLyricsScenes) {
      return _buildStockLayout(item, player, colors, morphAnim, f);
    }

    Widget scene(bool lyrics) {
      final interactive = lyrics == useLyricsLayout;
      final layout = lyrics
          ? config.lyricsLayout
          : (customNormal ? config.layout : null);
      return Opacity(
        key: ValueKey(lyrics),
        opacity: lyrics ? f : 1 - f,
        child: IgnorePointer(
          ignoring: !interactive,
          child: ExcludeSemantics(
            excluding: !interactive,
            child: layout == null
                ? _buildStockLayout(item, player, colors, false, lyrics ? 1 : 0)
                : _buildCustomLayout(
                    item,
                    player,
                    colors,
                    layout,
                    showLyrics: lyrics,
                  ),
          ),
        ),
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: [if (f < 1) scene(false), if (f > 0) scene(true)],
    );
  }

  Widget _buildStockLayout(
    MediaItem item,
    PlayerServiceInterface player,
    AppColors colors,
    bool morphAnim,
    double lyricsFraction,
  ) {
    return Align(
      alignment: Alignment.center,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: isDesktop ? _desktopMaxWidth : 480,
        ),
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            primary: false,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  _buildLyricsStage(
                    item,
                    player,
                    colors,
                    morphAnim,
                    lyricsFraction,
                  ),
                  const SizedBox(height: _vSpaceLarge),
                  PlayerControls(player: player, colors: colors),
                  const SizedBox(height: _vSpaceSmall),
                  PlayerProgressBar(
                    player: player,
                    colors: colors,
                    fallbackDuration: item.duration,
                  ),
                  const SizedBox(height: _vSpaceMedium),
                  PlayerBottomActions(
                    player: player,
                    item: item,
                    queueCtrl: _queueCtrl,
                    colors: colors,
                    lyricsActive: _lyricsMode || _referenceLyrics,
                    onLyricsToggle: _toggleLyrics,
                    onSyncLyrics: _requestLyricsSync,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Пользовательская раскладка: те же данные и команды, что у штатной
  /// ветки, но размещение и оформление берутся из профиля.
  Widget _buildCustomLayout(
    MediaItem item,
    PlayerServiceInterface player,
    AppColors colors,
    MobilePlayerLayout layout, {
    required bool showLyrics,
  }) {    final dismiss = widget.active ? widget.onClose : null;
    final slots = showLyrics ? _customLyricsSlots : _customPlayerSlots;
    final playback = PlayerLayoutPlayback(
      playback: PlaybackState(),
      position: Duration.zero,
      duration: item.duration,
      loopMode: player.loopMode,
      interactive: true,
      playbackStream: player.playbackState,
      positionStream: player.positionStream,
      durationStream: player.durationStream,
      loopModeStream: player.loopModeStream,
      dragFraction: _layoutDragFraction,
    );
    return LayoutBuilder(
      builder: (context, constraints) =>
          NotificationListener<ScrollUpdateNotification>(
            onNotification: (notification) {
              if (notification.depth == 0) _scheduleMorphSlotMeasurement();
              return false;
            },
            child: Semantics(
              onDismiss: dismiss,
              child: PlayerLayoutCanvas(
                layout: layout,
                item: item,
                player: player,
                colors: colors,
                playback: playback,
                queueCtrl: _queueCtrl,
                lyricsActive: _lyricsMode,
                lyricsFraction: showLyrics ? 1 : 0,
                lyricsChild: showLyrics
                    ? PlayerLyricsField(
                        colors: colors,
                        item: item,
                        player: player,
                        service: ref.read(lyricsServiceProvider),
                        syncRequest: _lyricsSyncRequest,
                        compact:
                            layout[MobilePlayerElementId.lyricsPanel].variant ==
                            PlayerElementVariants.lyricsPanelCompact,
                      )
                    : null,
                onLyricsToggle: _toggleLyrics,
                onSyncLyrics: _requestLyricsSync,
                onDismiss: dismiss,
                artworkKey: slots.artwork,
                titleKey: slots.title,
                artistKey: slots.artist,
                syncMode: ref.watch(lyricsSyncModeProvider),
                artworkHidden: widget.artworkHidden || _artFlightHidden,
                titleHidden:
                    widget.titleInFlight &&
                    widget.flightT < MorphTextFlight.fadeEnd,
                artistHidden:
                    widget.artistInFlight &&
                    widget.flightT < MorphTextFlight.fadeEnd,
                // По бокам от сетки можно прокрутить плеер мимо списка текста.
                virtualContentWidth: math.min(constraints.maxWidth, 480.0),
                padding: EdgeInsets.zero,
              ),
            ),
          ),
    );
  }

  /// Сцена lyrics-режима — две секции:
  ///
  /// 1) регион большой обложки: обложка ↔ поле текста;
  /// 2) уровень текста: большой title/artist ↔ малый ряд
  ///    (обложка `kLyricsSmallArtSize` (64) + название/артист), ряд
  ///    посажен `Positioned(bottom: 0)` в слот блока title — совпадение
  ///    с текстом плеера по построению.
  ///
  /// Оба слоя каждой секции присутствуют в дереве через Opacity (а не
  /// условно): слоты `_artKey`/`_titleBlockKey` не прыгают — замеры
  /// морфа оверлея живы в любой фазе. Переход — кроссфейд со сдвигом
  /// ВНИЗ (зеркально md3, где движение вверх): уходящие слои уезжают
  /// вниз, входящие опускаются на место сверху.
  ///
  /// При morphing-настройке обложка НЕ кроссфейдится: на время перехода
  /// обе статичные обложки прячутся, и её везёт слой полёта
  /// ([_lyricsArtFlight]) — от большого слота к малому и обратно.
  /// Текст при этом кроссфейдится как в fade-ветке.
  Widget _buildLyricsStage(
    MediaItem item,
    PlayerServiceInterface player,
    AppColors colors,
    bool morphAnim,
    double f,
  ) {
    // Тело строится внешним AnimatedBuilder'ом build на КАЖДЫЙ тик
    // _lyricsAnim (там полный rebuild контента — см. комментарий в build),
    // поэтому собственный AnimatedBuilder внутри сцены избыточен: он
    // заставлял строить её дважды за тик.
    final playerAlpha = _playerAlpha(f);
    final lyricsAlpha = _lyricsAlpha(f);
    final reference = PlayerLayoutReference.maybeOf(context);
    // Полёт обложки (морф оверлея или внутренний плеер → lyrics) прячет
    // статичные копии: иначе на посадке видна вторая обложка.
    final artworkHidden = widget.artworkHidden || _artFlightHidden;
    // Уходящие слои: вниз по ходу кроссфейда.
    final shiftOut = Offset(0, _lyricsShift * f);
    // Входящие слои: опускаются сверху на место (в md3 — зеркально,
    // снизу вверх).
    final shiftIn = Offset(0, -_lyricsShift * (1 - lyricsAlpha));
    final flyArtwork =
        morphAnim &&
        _artworkFor(item) != null &&
        _artSlotRect != null &&
        _smallArtSlotRect != null;
    // Морф-ветка: на время полёта большая обложка спрятана (её везёт
    // слой полёта); на краях фазы видимость определяют режим и
    // artworkHidden (полёт оверлея).
    final bigArtOpacity =
        (flyArtwork && f > 0 && f < 1 ? 0.0 : playerAlpha) *
        (artworkHidden ? 0 : 1);
    // Малая обложка: в morph-ветке видна только на устоявшемся
    // режиме (полёт рисует её копию); в fade-ветке прячется лишь на
    // полёт обложки.
    final rowArtOpacity = flyArtwork
        ? (f >= 1 ? 1.0 : 0.0) * (artworkHidden ? 0.0 : 1.0)
        : (artworkHidden ? 0.0 : 1.0);
    // Текст ряда на время полёта оверлея не просто прячется: летящая
    // копия растворяется к t = 0.6, и жёсткое появление статики на
    // посадке давало разрыв. Проявляем его в ТОМ ЖЕ окне, что и
    // растворение копии (MorphTextFlight.fadeStart..fadeEnd = 0.35..0.6):
    // статика доезжает до полной прозрачности ровно в момент смерти
    // копии — стык без просадки яркости. (Раньше окно было рукописным
    // дубликатом 0.35..0.65 и уже разошлось с копией.)
    final rowTextOpacity = widget.titleInFlight
        ? ((widget.flightT - MorphTextFlight.fadeStart) /
                  (MorphTextFlight.fadeEnd - MorphTextFlight.fadeStart))
              .clamp(0.0, 1.0)
        : 1.0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // --- Секция 1: обложка ↔ поле текста ---
        Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            IgnorePointer(
              // В lyrics-режиме интеракции обложки отдаются полю.
              ignoring: f > 0.5,
              child: Transform.translate(
                // Transform не влияет на раскладку — размер секции
                // (и высота сцены) стабильны.
                offset: shiftOut,
                child: Opacity(
                  // artworkHidden — полёт обложки морфа оверлея;
                  // в morph-ветке на время полёта lyrics спрятана и
                  // без него (её везёт слой полёта).
                  opacity: bigArtOpacity,
                  child: LayoutBuilder(
                    builder: (_, c) {
                      final size = c.maxWidth
                          .clamp(0, _mobileArtMaxSize)
                          .toDouble();
                      // Ключ на слоте: замер даёт точку посадки
                      // морфа оверлея. Обёртка присутствует всегда —
                      // иначе смена типа виджета пересоздавала бы
                      // поддерево обложки вместе с подпиской на
                      // playbackState.
                      return KeyedSubtree(
                        key: _artKey,
                        child: _referenceLyrics
                            ? _buildArtwork(
                                item: item,
                                size: size,
                                player: player,
                              )
                            : PlayerLayoutReference.slot(
                                context,
                                MobilePlayerElementId.artwork,
                                _buildArtwork(
                                  item: item,
                                  size: size,
                                  player: player,
                                ),
                              ),
                      );
                    },
                  ),
                ),
              ),
            ),
            if (f > 0)
              Positioned.fill(
                child: IgnorePointer(
                  ignoring: f < 0.5,
                  child: Transform.translate(
                    offset: shiftIn,
                    child: Opacity(
                      opacity: lyricsAlpha,
                      child: IgnorePointer(
                        ignoring: reference != null,
                        child: PlayerLayoutReference.slot(
                          context,
                          MobilePlayerElementId.lyricsPanel,
                          PlayerLyricsField(
                            colors: colors,
                            item: item,
                            player: player,
                            service: ref.read(lyricsServiceProvider),
                            syncRequest: _lyricsSyncRequest,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: _vSpaceLarge),
        // --- Секция 2: большой title ↔ малый ряд ---
        Stack(
          clipBehavior: Clip.none,
          children: [
            IgnorePointer(
              ignoring: f > 0.5,
              child: Transform.translate(
                offset: shiftOut,
                child: Opacity(
                  opacity: playerAlpha * rowTextOpacity,
                  // Ключ НАД обёрткой: замер даёт статичный слот —
                  // точка посадки летящего текста морфа оверлея
                  // не зависит от фазы.
                  child: KeyedSubtree(
                    key: _titleBlockKey,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_referenceLyrics)
                          PlayerTitleScroller(text: item.title, colors: colors)
                        else
                          PlayerLayoutReference.slot(
                            context,
                            MobilePlayerElementId.title,
                            PlayerTitleScroller(
                              text: item.title,
                              colors: colors,
                            ),
                          ),
                        if (_referenceLyrics)
                          _artistText(item, colors, centered: true)
                        else
                          PlayerLayoutReference.slot(
                            context,
                            MobilePlayerElementId.artist,
                            _artistText(item, colors, centered: true),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            // Малый ряд в дереве ВСЕГДА (не условно): слоты
            // `_smallArtKey`/`_lyricsTextKey` измеримы в любой фазе —
            // на них садятся морф-полёты (оверлей и lyrics-переключение).
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: IgnorePointer(
                ignoring: f < 0.5,
                child: Transform.translate(
                  offset: shiftIn,
                  child: Opacity(
                    opacity: lyricsAlpha,
                    child: PlayerLyricsTrackRow(
                      smallArtKey: _referenceLyrics
                          ? reference?.slots[MobilePlayerElementId.artwork]
                          : _smallArtKey,
                      titleKey: _referenceLyrics
                          ? reference?.slots[MobilePlayerElementId.title]
                          : null,
                      artistKey: _referenceLyrics
                          ? reference?.slots[MobilePlayerElementId.artist]
                          : null,
                      lyricsTextKey: _lyricsTextKey,
                      colors: colors,
                      title: item.title,
                      artist: item.artist,
                      artwork: _artworkFor(item),
                      artOpacity: rowArtOpacity,
                      textOpacity: rowTextOpacity,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// Морф-полёт обложки при переключении lyrics (только morphing-настройка):
  /// летящая копия везёт обложку между большим слотом и малым. Прогресс —
  /// тот же `_lyricsF`, что у кроссфейда сцены: одна анимация — синхронный
  /// переход, реверс — тот же путь в обратную сторону.
  ///
  /// Геометрия — прямая интерполяция прямоугольника (Rect.lerp) и радиуса
  /// углов: внутри плеера нет скейлящегося слоя морфа, поэтому точная
  /// посадка на оба слота достигается проще, чем картой scale (а пропорции
  /// 16:9 ↔ квадрат морфятся естественно). Пауза учтена на старте: живая
  /// большая обложка уменьшена (AnimatedScale 0.93), копия стартует ровно
  /// из её текущего вида. Статичные обложки на время полёта спрятаны
  /// (см. _buildLyricsStage); на краях фазы слой исчезает — его заменяет
  /// живая обложка слота пиксель-в-пиксель. Рисуется от нуля корня
  /// [PlayerContent] без Positioned-внутри-билдера.
  /// `null` — полёта нет: не morphing-настройка, краевая фаза, слоты ещё
  /// не измерены или у трека нет обложки (тогда остаётся кроссфейд).
  Widget? _lyricsArtFlight(MediaItem item, bool morphAnim) {
    if (!morphAnim) return null;
    final f = _lyricsF;
    if (f <= 0 || f >= 1) return null;
    final artwork = _artworkFor(item);
    if (artwork == null) return null;
    final from = _artSlotRect;
    final to = _smallArtSlotRect;
    if (from == null || to == null) return null;
    // Старт из текущего вида большой обложки: на паузе она уменьшена
    // внутри слота (AnimatedScale) — копия начинает с того же размера.
    final playing = _lastPlaying ?? true;
    final startRect = playing
        ? from
        : Rect.fromCenter(
            center: from.center,
            width: from.width * _artworkPausedScale,
            height: from.height * _artworkPausedScale,
          );
    final rect = Rect.lerp(startRect, to, f)!;
    // Радиусы берутся из вариантов кастомных сцен (`_artSlotRadius`), а
    // для штатных сцен — из прежних констант. Малая обложка lyrics не
    // масштабируется на паузе, поэтому её радиус не удваивается.
    final startRadius = _artSlotRadius == null
        ? (playing ? _artworkRadiusPlaying : _artworkRadiusPaused)
        : (playing
              ? _artSlotRadius!
              : MobilePlayerLayoutSolver.pausedArtworkRadius(_artSlotRadius!));
    final endRadius = _smallArtSlotRadius ?? kLyricsSmallArtRadius;
    final radius = lerpDouble(startRadius, endRadius, f)!;
    return Transform.translate(
      // Слой позиционируется от нуля корня [PlayerContent]. Слой —
      // Positioned.fill (tight-констрейнты на весь экран), поэтому
      // габарит полёта задаётся через Align: он ОСЛАБЛЯЕТ констрейнты,
      // и SizedBox получает размер ректа, а не весь слой (иначе копия
      // растягивается на экран целиком, как в баге «обложка в 3 раза»).
      offset: rect.topLeft,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          // Ключ на самой коробке полёта (не на Transform: тот растянут
          // на Positioned.fill): тесты сравнивают её с обоими слотами.
          key: const Key('player_lyrics_art_flight'),
          width: rect.width,
          height: rect.height,
          child: Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: _artworkShadowOpacity),
                  blurRadius: _artworkShadowBlur,
                  offset: Offset.zero,
                ),
              ],
            ),
            child: Image(
              image: artwork,
              fit: BoxFit.cover,
              gaplessPlayback: true,
            ),
          ),
        ),
      ),
    );
  }

  /// Замеряет слот обложки в локальных координатах [PlayerContent] и
  /// уходит в оверлей через [PlayerContent.onArtSlotMeasured].
  ///
  /// Целевой слот СЛЕДУЕТ ЗА РЕЖИМОМ: в lyrics-режиме полёт оверлея
  /// садится на малую обложку ряда (замер `_smallArtKey`), в обычном —
  /// на большую (`_artKey`). Оба слота кэшируются в стейте — морф-полёт
  /// lyrics внутри плеера летит между ними.
  ///
  /// ВАЖНО: слоты живут внутри `Transform.translate` кроссфейда сцены
  /// (уход вниз / въезд сверху). Transform не влияет на раскладку, но
  /// ВХОДИТ в localToGlobal — без коррекции замер, сделанный в фазе
  /// перехода, даёт сдвинутую точку: полёт садится выше слота и на
  /// посадке обложка дёргается. Поэтому сдвиг сцены в момент измерения
  /// вычитается — замер всегда даёт УСТОЯВШУЮСЯ геометрию слота.
  /// Системные Transform'ы морфинга живут НАД корнем, поэтому на них
  /// замер не влияет.
  void _measureArtSlot() {
    if (_separateLyricsScenes) {
      // Обе сцены на время кроссфейда в дереве: меряем обложки обеих,
      // чтобы внутренний полёт шёл между реальными слотами даже при
      // кастомных раскладках. Для штатной сцены остаются её ключи.
      final config = ref.read(mobilePlayerLayoutProvider).activeConfig;
      final normalFrame = _customNormalActive
          ? measureRect(
              _customPlayerSlots.artwork,
              context,
              requireUnclipped: true,
            )
          : measureRect(_artKey, context, requireUnclipped: true);
      final lyricsFrame = _customLyricsActive
          ? measureRect(
              _customLyricsSlots.artwork,
              context,
              requireUnclipped: true,
            )
          : measureRect(_smallArtKey, context, requireUnclipped: true);
      if (normalFrame != null) {
        _artSlotRect = _customNormalActive
            ? _artworkSquare(normalFrame)
            : normalFrame;
        _artSlotRadius = _customNormalActive
            ? _artworkSlotRadius(config.layout, _artSlotRect!.width)
            : null;
      } else if (_customNormalActive && _lyricsF < 1) {
        _artSlotRect = null;
        _artSlotRadius = null;
      }
      if (lyricsFrame != null) {
        _smallArtSlotRect = _customLyricsActive
            ? _artworkSquare(lyricsFrame)
            : lyricsFrame;
        _smallArtSlotRadius = _customLyricsActive
            ? _artworkSlotRadius(config.lyricsLayout, _smallArtSlotRect!.width)
            : null;
      } else if (_customLyricsActive && _lyricsF > 0) {
        _smallArtSlotRect = null;
        _smallArtSlotRadius = null;
      }
      final activeSlot = _lyricsF >= 0.5 ? _smallArtSlotRect : _artSlotRect;
      if (activeSlot == null) {
        widget.onArtSlotMissing?.call();
      } else {
        widget.onArtSlotMeasured?.call(activeSlot);
      }
      return;
    }
    _artSlotRadius = null;
    _smallArtSlotRadius = null;
    final f = _stockLyricsF;
    final big = measureRect(_artKey, context, requireUnclipped: true);
    final small = measureRect(_smallArtKey, context, requireUnclipped: true);
    // Большая обложка уезжает вниз, малый ряд въезжает сверху.
    _artSlotRect = big?.shift(Offset(0, -_lyricsShift * f));
    _smallArtSlotRect = small?.shift(
      Offset(0, _lyricsShift * (1 - _lyricsAlpha(f))),
    );
    final activeSlot = _lyricsMode ? _smallArtSlotRect : _artSlotRect;
    if (activeSlot == null) {
      widget.onArtSlotMissing?.call();
    } else {
      widget.onArtSlotMeasured?.call(activeSlot);
    }
  }

  /// Видимая часть обложки внутри слота: `PlayerLayoutArtwork` рисует
  /// квадрат `min(width, height)` по центру, поэтому полёт должен
  /// садиться на этот квадрат, а не на широкую полосу data-зоны.
  static Rect _artworkSquare(Rect frame) {
    final side = math.min(frame.width, frame.height);
    return Rect.fromCenter(center: frame.center, width: side, height: side);
  }

  /// Радиус обложки сцены по её варианту (как в солвере). `null` layout —
  /// сцена штатная, радиус берётся из констант штатной ветки.
  double _artworkSlotRadius(MobilePlayerLayout? layout, double width) {
    if (layout == null) return _artworkRadiusPlaying;
    if (MobilePlayerLayoutSolver.usesLyricsArtworkCard(layout)) {
      return playerLyricsArtworkRadius;
    }
    return MobilePlayerLayoutSolver.artworkRadius(
      layout[MobilePlayerElementId.artwork].variant,
      width,
    );
  }

  /// Замеряет посадочный слот текста (см. _buildVerticalLayout) в локальных
  /// координатах [PlayerContent] и уходит в оверлей через
  /// [PlayerContent.onTitleSlotMeasured]. В lyrics-режиме слот — текстовый
  /// блок малого ряда (`_lyricsTextKey`), в обычном — блок title+artist
  /// (`_titleBlockKey`). Коррекция на сдвиг сцены — та же, что в
  /// [_measureArtSlot] (Transform кроссфейда входит в localToGlobal).
  void _measureTitleSlot() {
    final f = _stockLyricsF;
    final showStockLyrics = _separateLyricsScenes ? f >= 0.5 : _lyricsMode;
    if (showStockLyrics && !_customLayoutActive) {
      final raw = measureRect(_lyricsTextKey, context, requireUnclipped: true);
      if (raw == null) {
        if (_titleSlotRect != null) {
          _titleSlotRect = null;
          widget.onTitleSlotMissing?.call();
        }
        widget.onArtistSlotMissing?.call();
        widget.onTextRowsSeparated?.call(false);
        return;
      }
      final settled = raw.shift(
        Offset(0, _lyricsShift * (1 - _lyricsAlpha(f))),
      );
      widget.onArtistSlotMissing?.call();
      widget.onTextRowsSeparated?.call(false);
      if (settled == _titleSlotRect) return;
      _titleSlotRect = settled;
      widget.onTitleSlotMeasured?.call(settled);
      return;
    }

    final titleRaw = measureRect(
      _customLayoutActive ? _activeCustomSlots.title : _titleBlockKey,
      context,
      requireUnclipped: true,
    );

    if (!_customLayoutActive) {
      if (titleRaw == null) {
        if (_titleSlotRect != null) {
          _titleSlotRect = null;
          widget.onTitleSlotMissing?.call();
        }
      } else {
        final settled = titleRaw.shift(Offset(0, -_lyricsShift * f));
        if (settled != _titleSlotRect) {
          _titleSlotRect = settled;
          widget.onTitleSlotMeasured?.call(settled);
        }
      }
      widget.onArtistSlotMissing?.call();
      widget.onTextRowsSeparated?.call(false);
      return;
    }

    final artistRaw = measureRect(
      _activeCustomSlots.artist,
      context,
      requireUnclipped: true,
    );
    if (titleRaw == null && artistRaw == null) {
      if (_titleSlotRect != null) {
        _titleSlotRect = null;
        widget.onTitleSlotMissing?.call();
      }
      widget.onArtistSlotMissing?.call();
      widget.onTextRowsSeparated?.call(true);
      return;
    }

    final both = titleRaw != null && artistRaw != null;
    final adjacent = both && _textRectsAdjacent(titleRaw, artistRaw);
    final separated = !adjacent;
    // Для соседних строк стандартной композиции сохраняем общий полёт:
    // точка посадки — объединение обеих строк.
    final titleTarget = both && adjacent
        ? titleRaw.expandToInclude(artistRaw)
        : titleRaw;
    final settled = titleTarget;

    if (settled == null) {
      if (_titleSlotRect != null) {
        _titleSlotRect = null;
        widget.onTitleSlotMissing?.call();
      }
    } else if (settled != _titleSlotRect) {
      _titleSlotRect = settled;
      widget.onTitleSlotMeasured?.call(settled);
    }

    if (artistRaw != null) {
      widget.onArtistSlotMeasured?.call(artistRaw);
    } else {
      widget.onArtistSlotMissing?.call();
    }
    widget.onTextRowsSeparated?.call(separated);
  }

  static bool _textRectsAdjacent(Rect title, Rect artist) {
    const maxGap = 32.0;
    final verticalGap = (artist.top - title.bottom).abs();
    final horizontalOverlap =
        title.left < artist.right && artist.left < title.right;
    return verticalGap <= maxGap && horizontalOverlap;
  }

  Widget _buildHorizontalLayout(
    BoxConstraints c,
    MediaItem item,
    PlayerServiceInterface player,
    AppColors colors,
  ) {
    // Wide-раскладка не использует кроссфейд кастомных сцен: сбрасываем
    // флаги, чтобы замеры после поворота экрана не искали несуществующие
    // ключи и не прятали обложку.
    _separateLyricsScenes = false;
    _artFlightHidden = false;
    final artworkSize = math
        .min(c.maxHeight * _artHeightFactor, _artPreferredMax)
        .clamp(_artMinSize, _artMaxSize)
        .toDouble();

    return Row(
      children: [
        // Анимированная обложка (увеличение при воспроизведении).
        _buildArtwork(item: item, size: artworkSize, player: player),
        const SizedBox(width: _hArtToControls),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PlayerTitleScroller(text: item.title, colors: colors),
              const SizedBox(height: _hTitleToArtist),
              _artistText(item, colors),
              const SizedBox(height: _hArtistToControls),
              Center(
                child: PlayerControls(player: player, colors: colors),
              ),
              const SizedBox(height: _hControlsToProgress),
              PlayerProgressBar(
                player: player,
                colors: colors,
                fallbackDuration: item.duration,
              ),
              const SizedBox(height: _hProgressToActions),
              PlayerBottomActions(
                player: player,
                item: item,
                queueCtrl: _queueCtrl,
                colors: colors,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
