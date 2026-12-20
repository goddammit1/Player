import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rxdart/rxdart.dart';

import '../../core/providers.dart';
import '../../core/providers/mobile_player_layout_provider.dart';
import '../../core/mobile_player/player_layout.dart';
import '../../core/mobile_player/player_layout_solver.dart';
import '../../l10n/l10n.dart';
import '../l10n/display_text.dart';
import '../pages/player_page.dart';
import '../pages/player/player_lyrics_panel.dart' show kLyricsSmallArtRadius;
import '../pages/player/player_morph.dart';
import '../pages/player/layout/player_layout_elements.dart'
    show playerArtistStyle, playerTitleStyle;
import '../effects/motion.dart';
import 'artwork.dart';
import '../desktop/desktop_layout.dart';
import '../../core/artwork_helper.dart';

class NowPlayingOverlay extends ConsumerStatefulWidget {
  const NowPlayingOverlay({
    super.key,
    this.bottomOffset = 0,
    this.bottomLayer,
    this.pageContent,
  });

  /// Дополнительный нижний отступ (например, под плавающую навигационную
  /// пилюлю страницы «Внешний вид»). Сдвигает и мини-бар, и стартовую точку
  /// полёта обложки; на остальных страницах равен 0.
  final double bottomOffset;

  /// Слой страницы, который должен лежать поверх скрима, но под окном
  /// плеера (плавающая навигационная пилюля). Разворачивается на весь
  /// экран, позиционирует содержимое сам. Скрим при этом доходит до нижней
  /// кромки экрана, а не обрывается над пилюлей.
  final Widget? bottomLayer;

  /// Optional page below the overlay, kept in place while the player is open.
  final Widget? pageContent;

  static const double miniHeight = MorphStart.barHeight;

  /// Scroll past the entire mini-player, including its margins and the
  /// system navigation bar. Large text can make it taller than 64 dp.
  static double bottomSpace(BuildContext context) {
    final inset = MediaQuery.paddingOf(context).bottom;
    if (isDesktop) return inset;
    return inset +
        MorphStart.barLayerHeight(barHeight: MorphStart.barHeightFor(context));
  }

  @override
  ConsumerState<NowPlayingOverlay> createState() => _NowPlayingOverlayState();
}

class _NowPlayingOverlayState extends ConsumerState<NowPlayingOverlay>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;

  double _maxHeight = 0;
  double _dragStartY = 0;
  double _dragDistance = 0;
  bool _dragFromDeadZone = false;

  /// Длительность ветки «Fade»: заметно дольше прежних 320 мс, чтобы
  /// раскрытие/закрытие читалось как «страница доезжает вместе с обложкой».
  static const Duration _fadeDuration = MotionDurations.overlayFade;
  static const Curve _fadeCurve = Curves.easeOutCubic;

  /// Морф: как в md3_player, но удлинён — полёт обложки не должен
  /// заканчиваться раньше самой страницы.
  static const Duration _morphDuration = MotionDurations.overlayMorph;
  static const Curve _morphCurve = Cubic(0.2, 0.0, 0.0, 1.0);

  // Кэши замеров для полёта обложки (см. player_morph.dart).
  // Слот обложки в открытой раскладке (присылает PlayerContent);
  // обложка и визуальная поверхность мини-бара (замер на idle-кадрах
  // t == 0) по ключам ниже.
  Rect? _artSlotRect;
  Rect? _miniArtRect;
  Rect? _miniBarRect;

  /// Блок title+artist: слот в раскладке плеера (присылает
  /// PlayerContent) и блок мини-бара (замер на idle-кадрах t == 0) —
  /// для полёта текста в морфинге (см. MorphTextFlight).
  Rect? _titleSlotRect;
  Rect? _miniTextRect;

  /// Разнесённые строки: отдельные слоты и стили для названия и
  /// исполнителя. Если строки соседние (стандартная композиция), оверлей
  /// сохраняет общий полёт.
  Rect? _artistSlotRect;
  Rect? _miniTitleRect;
  Rect? _miniArtistRect;
  bool _textRowsSeparated = false;

  final GlobalKey _miniArtKey = GlobalKey();
  final GlobalKey _barKey = GlobalKey();
  final GlobalKey _miniTextKey = GlobalKey();
  final GlobalKey _miniTitleKey = GlobalKey();
  final GlobalKey _miniArtistKey = GlobalKey();

  /// Последнее осмысленное состояние воспроизведения. Стрим засеян пустым
  /// `PlaybackState()` (idle, playing = false), и это значение приходит при
  /// каждой новой подписке — принимать его за правду нельзя, иначе полёт
  /// обложки садится в масштаб паузы и на посадке был бы скачок размера.
  bool? _lastPlaying;

  /// Явный режим текста песни из PlayerContent. Ширина слота для этого
  /// больше не используется: маленькая обложка в пользовательской
  /// раскладке не должна притворяться lyrics-режимом.
  bool _lyricsMode = false;
  double? _reducedMotionDragProgress;

  static const double _bottomDeadZone = 40;
  static const double _maxSystemVelocity = 2500;
  static const double _minUserDistance = 60;

  @override
  void initState() {
    super.initState();
    // Создаём контроллер сразу, а не лениво: build() может выйти рано
    // (пустой плеер → SizedBox.shrink) и не коснуться _ctrl, но dispose()
    // обращается к нему всегда. Ленивая инициализация в dispose() падала
    // бы при размонтировании дерева. Тот же паттерн, что у аниматоров
    // остальных страниц.
    _ctrl = AnimationController(vsync: this, duration: _fadeDuration, value: 0);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _expand() {
    FocusManager.instance.primaryFocus?.unfocus();
    if (MediaQuery.disableAnimationsOf(context)) {
      _ctrl.value = 1;
      return;
    }
    final morphing =
        ref.read(playerOverlayAnimationProvider) ==
        PlayerOverlayAnimation.morphing;
    _ctrl.duration = Motion.duration(
      context,
      morphing ? _morphDuration : _fadeDuration,
    );
    _ctrl.animateTo(1, curve: morphing ? _morphCurve : _fadeCurve);
  }

  void _collapse() {
    if (MediaQuery.disableAnimationsOf(context)) {
      _ctrl.value = 0;
      return;
    }
    final morphing =
        ref.read(playerOverlayAnimationProvider) ==
        PlayerOverlayAnimation.morphing;
    _ctrl.duration = Motion.duration(
      context,
      morphing ? _morphDuration : _fadeDuration,
    );
    _ctrl.animateTo(0, curve: morphing ? _morphCurve : _fadeCurve);
  }

  void _onDragStart(DragStartDetails d) {
    _dragStartY = d.globalPosition.dy;
    _dragDistance = 0;
    _dragFromDeadZone = _dragStartY > _maxHeight - _bottomDeadZone;
    _reducedMotionDragProgress = MediaQuery.disableAnimationsOf(context)
        ? _ctrl.value
        : null;
  }

  void _onDragUpdate(DragUpdateDetails d) {
    if (_maxHeight <= 0) return;
    if (_dragFromDeadZone) return;

    final delta = d.primaryDelta!;
    _dragDistance += delta.abs();
    final reducedProgress = _reducedMotionDragProgress;
    if (reducedProgress == null) {
      _ctrl.value -= delta / _maxHeight;
    } else {
      _reducedMotionDragProgress = (reducedProgress - delta / _maxHeight).clamp(
        0.0,
        1.0,
      );
    }
  }

  void _onDragEnd(DragEndDetails d) {
    final v = d.primaryVelocity ?? 0;
    final progress = _reducedMotionDragProgress ?? _ctrl.value;
    _reducedMotionDragProgress = null;

    if (_dragFromDeadZone) {
      _dragFromDeadZone = false;
      return;
    }

    final isSystemGesture =
        v.abs() > _maxSystemVelocity && _dragDistance < _minUserDistance;
    if (isSystemGesture) return;

    const flingThreshold = 600;
    if (v < -flingThreshold) {
      _expand();
    } else if (v > flingThreshold) {
      _collapse();
    } else {
      progress > 0.5 ? _expand() : _collapse();
    }
  }

  Widget _withPageContent(Widget overlay, {required bool hasItem}) {
    final pageContent = widget.pageContent;
    if (pageContent == null) return overlay;
    return Stack(
      children: [
        AnimatedBuilder(
          animation: _ctrl,
          child: pageContent,
          builder: (context, child) {
            // The page can still be visible and usable mid-drag.
            final covered = hasItem && _ctrl.value == _ctrl.upperBound;
            return ExcludeFocus(
              excluding: covered,
              child: ExcludeSemantics(excluding: covered, child: child),
            );
          },
        ),
        overlay,
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    // Мобильный мини-плеер/оверлей не должен появляться на десктопе — там
    // свою панель рисует DesktopPlayerBar. Блокируем здесь глобально, а не
    // только флагами showNowPlayingOverlay на страницах: это закрывает все
    // пути рендера оверлея (например, страницы, открытые через Navigator).
    if (isDesktop) return widget.pageContent ?? const SizedBox.shrink();
    final player = ref.watch(playerServiceProvider);
    final colors = ref.watch(animatedPaletteProvider);
    final animStyle = ref.watch(playerOverlayAnimationProvider);

    final media = MediaQuery.of(context);
    _maxHeight = media.size.height;
    final bottomInset = media.padding.bottom + widget.bottomOffset;
    final barHeight = MorphStart.barHeightFor(context);

    return StreamBuilder<MediaItem?>(
      stream: player.mediaItem,
      builder: (context, snap) {
        final item = snap.data;
        if (item == null) {
          // Пилюля навигации не зависит от того, играет ли трек.
          final layer = widget.bottomLayer;
          return _withPageContent(
            layer == null
                ? const SizedBox.shrink()
                : Stack(children: [Positioned.fill(child: layer)]),
            hasItem: false,
          );
        }

        final overlay = AnimatedBuilder(
          animation: _ctrl,
          builder: (context, _) {
            final t = _ctrl.value.clamp(0.0, 1.0);
            final morphing = animStyle == PlayerOverlayAnimation.morphing;
            final miniOpacity = (1 - t / 0.55).clamp(0.0, 1.0);
            final contentFade = ((t - 0.15) / 0.5).clamp(0.0, 1.0);
            final collapsedBottom =
                MorphStart.barLayerHeight(barHeight: barHeight) + bottomInset;
            final slideOffset = (1 - t) * (_maxHeight - collapsedBottom);

            if (morphing) {
              return Positioned.fill(
                child: _buildMorphing(
                  t: t,
                  player: player,
                  item: item,
                  colors: colors,
                  screen: media.size,
                  bottomInset: bottomInset,
                  barHeight: barHeight,
                ),
              );
            }

            // Fade-ветка без глобального перехвата жестов: свайп работает
            // только над мини-баром (раскрытие) и открытым плеером
            // (закрытие); тапы страницы проходят мимо оверлея.
            final contentLayer = Positioned.fill(
              child: PlayerTransitionLayer(
                interactive: t >= 0.9,
                child: Opacity(
                  opacity: contentFade,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onVerticalDragStart: _onDragStart,
                    onVerticalDragUpdate: _onDragUpdate,
                    onVerticalDragEnd: _onDragEnd,
                    child: Material(
                      color: colors.background,
                      child: PlayerContent(onClose: _collapse, active: t > 0),
                    ),
                  ),
                ),
              ),
            );
            final barLayer = Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: MorphStart.barLayerHeight(barHeight: barHeight),
              child: PlayerTransitionLayer(
                interactive: t <= 0.1,
                child: Opacity(
                  opacity: miniOpacity,
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: isDesktop ? 720 : double.infinity,
                      ),
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onVerticalDragStart: _onDragStart,
                        onVerticalDragUpdate: _onDragUpdate,
                        onVerticalDragEnd: _onDragEnd,
                        child: _MiniBar(
                          player: player,
                          item: item,
                          onTap: _expand,
                          colors: colors,
                          height: barHeight,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );

            final bottomLayer = widget.bottomLayer;
            if (bottomLayer == null) {
              return Transform.translate(
                offset: Offset(0, slideOffset),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    contentLayer,
                    Positioned.fill(child: miniScrim(colors, miniOpacity)),
                    barLayer,
                  ],
                ),
              );
            }

            // Страница передала нижний слой (навигационную пилюлю). Скрим
            // живёт в экранных координатах и доходит до нижней кромки, а не
            // обрывается над пилюлей: пилюля рисуется поверх скрима, окно
            // плеера — поверх пилюли (и перекрывает её при раскрытии).
            return Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: 0,
                  right: 0,
                  top:
                      (1 - t) *
                      MorphStart.barLayerTop(
                        media.size,
                        bottomInset,
                        barHeight: barHeight,
                      ),
                  bottom: 0,
                  child: miniScrim(colors, miniOpacity, fadeEnd: 1),
                ),
                Positioned.fill(child: bottomLayer),
                Transform.translate(
                  offset: Offset(0, slideOffset),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [contentLayer, barLayer],
                  ),
                ),
              ],
            );
          },
        );
        return _withPageContent(overlay, hasItem: true);
      },
    );
  }

  /// Нижний скрим мини-состояния: сплошной цвет у низа экрана, к краю
  /// бара затухает (fade-ветка).
  ///
  /// [fadeEnd] — доля высоты, на которой скрим становится сплошным. По
  /// умолчанию затухание короткое (10 %): скрим тянется до низа экрана.
  /// Когда скрим ограничен высотой слоя бара, затухание занимает всю его
  /// высоту ([fadeEnd] = 1).
  Widget miniScrim(
    dynamic colors,
    double miniOpacity, {
    double fadeEnd = 0.1,
  }) => IgnorePointer(
    ignoring: true,
    child: Opacity(
      opacity: miniOpacity,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: [0.0, fadeEnd],
            colors: [
              colors.background.withValues(alpha: 0.0),
              colors.background,
            ],
          ),
        ),
      ),
    ),
  );

  /// Морф-ветка «как в md3_player»: мини-карточка разворачивается в
  /// окно целиком, обложка летит отдельным слоем из замеренного слота
  /// мини-бара в замеренный слот раскладки плеера. Стек снизу вверх:
  ///   1) dim страницы (сырой t) — страница видна, пока окно меньше;
  ///   2) PlayerMorphCard — растущее окно с поверхностью/мини-баром/
  ///      скейлящимся контентом/летящей обложкой.
  /// Жесты живут НА СЛОЯХ (как в fade-ветке): драг раскрытия — на
  /// мини-баре, драг закрытия — на контенте; внутренние распознаватели
  /// (шторка очереди, её кнопка) выигрывают арену у внешних — страница
  /// вне окна и не-вертикальные жесты свободны.
  /// Масштаб шрифта летящей копии для посадки в пользовательскую
  /// раскладку. Название важнее: если оно скрыто, слот измерен по
  /// исполнителю — масштаб берётся из его варианта.
  double _customTextEndScale(MobilePlayerLayout layout) {
    final title = layout[MobilePlayerElementId.title];
    return title.visible
        ? _titleEndScale(layout)
        : _artistEndScale(layout) * 0.75;
  }

  double _titleEndScale(MobilePlayerLayout layout) {
    final title = layout[MobilePlayerElementId.title];
    return (playerTitleStyle(
              title.variant,
              lyrics: layout[MobilePlayerElementId.lyricsPanel].visible,
            ).fontSize ??
            22) /
        16;
  }

  double _artistEndScale(MobilePlayerLayout layout) {
    final artist = layout[MobilePlayerElementId.artist];
    // Летящая строка исполнителя набрана 12 pt — масштаб до целевого.
    return (playerArtistStyle(
              artist.variant,
              lyrics: layout[MobilePlayerElementId.lyricsPanel].visible,
            ).fontSize ??
            16) /
        12;
  }

  Widget _textFlightCopy({
    required Offset center,
    required double scale,
    required double opacity,
    required Size box,
    required Widget child,
  }) {
    return Positioned.fromRect(
      rect: Rect.fromCenter(
        center: center,
        width: box.width,
        height: box.height,
      ),
      child: DefaultTextStyle(
        style: Theme.of(context).textTheme.bodyMedium!,
        child: Transform.scale(
          scale: scale,
          alignment: Alignment.center,
          child: Opacity(
            opacity: opacity,
            child: ExcludeSemantics(child: child),
          ),
        ),
      ),
    );
  }

  Widget _buildMorphing({
    required double t,
    required dynamic player,
    required MediaItem item,
    required dynamic colors,
    required Size screen,
    required double bottomInset,
    required double barHeight,
  }) {
    // Поверхность бара: замеренная визуальная, резерв — константа.
    // Замер убирает «обрезки»/зазоры по краям стартового окна: реальные
    // маржины _MiniBar сдвигают поверхность от идеализированного ректа.
    final bar =
        _miniBarRect ??
        MorphStart.bar(screen, bottomInset, barHeight: barHeight);

    // Замер слота мини-обложки и ректа поверхности бара. Точный только
    // при t == 0: слой мини-бара тогда в тождественном отображении. Кэш
    // живёт до следующего замера, поэтому полёт в дальнейшем идёт без
    // повторных замеров.
    if (t == 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final mini = measureRect(_miniArtKey, context);
        final surface = measureRect(_barKey, context);
        final text = measureRect(_miniTextKey, context);
        final miniTitle = measureRect(_miniTitleKey, context);
        final miniArtist = measureRect(_miniArtistKey, context);
        var changed = false;
        if (mini != null && mini != _miniArtRect) {
          _miniArtRect = mini;
          changed = true;
        }
        if (surface != null && surface != _miniBarRect) {
          _miniBarRect = surface;
          changed = true;
        }
        if (text != null && text != _miniTextRect) {
          _miniTextRect = text;
          changed = true;
        }
        if (miniTitle != null && miniTitle != _miniTitleRect) {
          _miniTitleRect = miniTitle;
          changed = true;
        }
        if (miniArtist != null && miniArtist != _miniArtistRect) {
          _miniArtistRect = miniArtist;
          changed = true;
        }
        if (changed) setState(() {});
      });
    }

    // Летящая обложка. Замер слота присылает PlayerContent
    // (onArtSlotMeasured); без обоих замеров полёт не рисуется —
    // обложка просто проявится на посадке.
    // Пользовательская раскладка определяет конечный радиус обложки и
    // масштаб шрифта заголовка: полёт обязан сесть в то, что рендерит
    // живой элемент, иначе на посадке будет скачок.
    final config = ref.watch(mobilePlayerLayoutProvider).activeConfig;
    final toLyrics = _lyricsMode && config.lyricsLayout == null;
    final customLayout = _lyricsMode
        ? config.lyricsLayout ?? MobilePlayerLayoutTemplates.lyrics()
        : config.layout;
    final lyricsArtworkCard =
        toLyrics ||
        MobilePlayerLayoutSolver.usesLyricsArtworkCard(customLayout);

    Widget? flight;
    final inFlight = t > 0 && t < 1;
    final slot = _artSlotRect;
    final artworkInFlight = inFlight && slot != null;
    // Lyrics-режим определяет посадку ОБОИХ полётов (слоты меняются
    // режимом синхронно): малая обложка ряда — ширина 64.
    final miniArt =
        _miniArtRect ??
        Rect.fromLTWH(
          bar.left + MorphStart.artworkInBar.left,
          bar.top + MorphStart.artworkInBar.top,
          MorphStart.artworkInBar.width,
          MorphStart.artworkInBar.height,
        );
    if (slot != null) {
      final to = slot;
      final from = miniArt;
      // Lyrics-режим: слот — малая обложка ряда (64, r=12, без паузного
      // масштаба) — посадка должна совпасть с тем, что рендерит ряд.
      // Конечное состояние = то, что рендерит живая обложка (пауза
      // уменьшает её: AnimatedScale 0.96 / увеличенный радиус), иначе на
      // посадке был бы скачок размера.
      final customRadius = MobilePlayerLayoutSolver.artworkRadius(
        customLayout[MobilePlayerElementId.artwork].variant,
        to.width,
      );
      final customPausedRadius = MobilePlayerLayoutSolver.pausedArtworkRadius(
        customRadius,
      );
      // Positioned — прямой ребёнок Stack в PlayerMorphCard, поэтому стоит
      // снаружи StreamBuilder (ParentDataWidget нельзя прятать внутрь билдера).
      flight = Positioned.fromRect(
        rect: to,
        child: StreamBuilder<PlaybackState>(
          stream: player.playbackState,
          builder: (context, snap) {
            final data = snap.data;
            final known =
                data != null &&
                data.processingState != AudioProcessingState.idle;
            final playing = known ? data.playing : (_lastPlaying ?? true);
            if (known) _lastPlaying = playing;
            if (!artworkInFlight) return const SizedBox.shrink();
            final f = MorphArtFlight.compute(
              from,
              to,
              t,
              endScale: _lyricsMode || playing
                  ? 1.0
                  : MobilePlayerLayoutSolver.artworkPausedScale,
              endRadius: lyricsArtworkCard
                  ? kLyricsSmallArtRadius
                  : (_lyricsMode || playing
                        ? customRadius
                        : customPausedRadius),
            );
            if (f == null) return const SizedBox.shrink();
            // Рендер и клип внутри масштабированного Transform: радиус
            // компенсируется делением (MorphArtFlight), тень — как у
            // обложки на раскладке, чтобы посадка была пиксель-в-пиксель.
            return Transform.translate(
              offset: f.offset,
              child: Transform.scale(
                scale: f.scale,
                alignment: Alignment.topLeft,
                child: Container(
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(f.innerRadius),
                    boxShadow: [
                      if (!lyricsArtworkCard)
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.15),
                          blurRadius: 10,
                        ),
                    ],
                  ),
                  child: ExcludeSemantics(
                    child: Artwork(
                      url: item.artUri?.toString(),
                      // Тот же trackId и ключ декода (600), что у обложки
                      // на раскладке (player_interactive_artwork.dart): поток
                      // уже прогрет скрытым слотом ещё до первого полёта —
                      // без плейсхолдера и фейда.
                      trackId: item.extras?['trackId'] as String? ?? item.id,
                      size: to.width,
                      aspectRatio: to.width / to.height,
                      borderRadius: 10,
                      memCacheSize: 600,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      );
    }

    // Летящий текстовый блок. Для соседних строк стандартной
    // композиции сохраняем общий полёт; для разнесённых (и если одна из
    // строк скрыта) летят две отдельные копии со своими стилями.
    Widget? textFlight;
    var titleInFlight = false;
    var artistInFlight = false;
    if (inFlight) {
      if (_textRowsSeparated && !toLyrics) {
        final flights = <Widget>[];
        final titleSlot = _titleSlotRect;
        final miniTitle = _miniTitleRect ?? _miniTextRect;
        if (titleSlot != null && miniTitle != null) {
          final f = MorphTextFlight.compute(
            miniTitle,
            titleSlot,
            t,
            endScale: _titleEndScale(customLayout),
          );
          if (f != null) {
            titleInFlight = true;
            flights.add(
              _textFlightCopy(
                center: f.center,
                scale: f.scale,
                opacity: f.opacity,
                box: miniTitle.size,
                child: _MiniTitleLine(item: item, colors: colors),
              ),
            );
          }
        }
        final artistSlot = _artistSlotRect;
        final miniArtist = _miniArtistRect ?? _miniTextRect;
        if (artistSlot != null && miniArtist != null) {
          final f = MorphTextFlight.compute(
            miniArtist,
            artistSlot,
            t,
            endScale: _artistEndScale(customLayout),
          );
          if (f != null) {
            artistInFlight = true;
            flights.add(
              _textFlightCopy(
                center: f.center,
                scale: f.scale,
                opacity: f.opacity,
                box: miniArtist.size,
                child: _MiniArtistLine(item: item, colors: colors),
              ),
            );
          }
        }
        if (flights.isNotEmpty) {
          textFlight = Positioned.fill(
            child: Stack(clipBehavior: Clip.none, children: flights),
          );
        }
      } else {
        final titleSlot = _titleSlotRect;
        if (titleSlot != null) {
          final miniText =
              _miniTextRect ??
              Rect.fromLTWH(
                bar.left + MorphStart.textInBar.left,
                bar.top + MorphStart.textInBar.top,
                MorphStart.textInBar.width,
                MorphStart.textInBar.height,
              );
          final f = MorphTextFlight.compute(
            miniText,
            titleSlot,
            t,
            // Lyrics-режим: посадка — текст малого ряда (20/16), а не
            // страничный заголовок (22/16). В пользовательской раскладке
            // масштаб берётся из варианта названия, а если название скрыто —
            // из варианта исполнителя (слот измерен по нему).
            endScale: toLyrics ? 20 / 16 : _customTextEndScale(customLayout),
          );
          if (f != null) {
            titleInFlight = true;
            artistInFlight = true;
            textFlight = _textFlightCopy(
              center: f.center,
              scale: f.scale,
              opacity: f.opacity,
              box: miniText.size,
              child: _MiniTextLines(item: item, colors: colors),
            );
          }
        }
      }
    }

    // Полный контент плеера. Прозрачный Material нужен InkWell'ам —
    // сам фон даёт поверхность окна (карточка) + PlayerBackground.
    // Драг закрытия — НА КОНТЕНТЕ (как в fade-ветке), а не отдельным
    // слоем-сиблингом над карточкой: тот стоит выше по стеку, первым
    // попадает в арену жестов и выигрывает её у распознавателей шторки
    // очереди и её кнопки (внутри PlayerContent) — свайп по шторке
    // сворачивал весь плеер вместо её закрытия. Вложенный детектор
    // (родитель контента) арену проигрывает внутренним — поведение
    // жестов совпадает с fade.
    final content = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragStart: _onDragStart,
      onVerticalDragUpdate: _onDragUpdate,
      onVerticalDragEnd: _onDragEnd,
      child: Material(
        color: Colors.transparent,
        child: PlayerContent(
          onClose: _collapse,
          active: t > 0,
          // Летящая копия прикрывает слот весь полёт; на посадке (t == 1)
          // сама прозрачность дропается — совпадает пиксель-в-пиксель.
          artworkHidden: artworkInFlight,
          titleInFlight: titleInFlight,
          artistInFlight: artistInFlight,
          // Прогресс полёта — статичным слоям, скрытым на время полёта
          // (текст ряда в lyrics), для синхронного проявления.
          flightT: t,
          onArtSlotMeasured: (rect) {
            if (rect != _artSlotRect && mounted) {
              // Перестройка полёта под изменившуюся геометрию
              // (поворот/ресайз).
              setState(() => _artSlotRect = rect);
            }
          },
          onTitleSlotMeasured: (rect) {
            if (rect != _titleSlotRect && mounted) {
              setState(() => _titleSlotRect = rect);
            }
          },
          onArtistSlotMeasured: (rect) {
            if (rect != _artistSlotRect && mounted) {
              setState(() => _artistSlotRect = rect);
            }
          },
          onTextRowsSeparated: (value) {
            if (value != _textRowsSeparated && mounted) {
              setState(() => _textRowsSeparated = value);
            }
          },
          onArtSlotMissing: () {
            if (_artSlotRect != null && mounted) {
              setState(() => _artSlotRect = null);
            }
          },
          onTitleSlotMissing: () {
            if (_titleSlotRect != null && mounted) {
              setState(() => _titleSlotRect = null);
            }
          },
          onArtistSlotMissing: () {
            if (_artistSlotRect != null && mounted) {
              setState(() => _artistSlotRect = null);
            }
          },
          onLyricsModeChanged: (value) {
            if (value != _lyricsMode && mounted) {
              setState(() => _lyricsMode = value);
            }
          },
        ),
      ),
    );

    return Stack(
      clipBehavior: Clip.none,
      children: [
        // Слой страницы (навигационная пилюля) — под dim, чтобы во время
        // раскрытия гаснуть вместе со страницей, как раньше.
        if (widget.bottomLayer != null)
          Positioned.fill(child: widget.bottomLayer!),
        // Dim страницы под окном (сырой t): тот же скрим, что у
        // fade-ветки — градиент прозрачный у верха экрана, сплошной
        // фон ниже (miniScrim).
        Positioned.fill(child: miniScrim(colors, t)),
        PlayerMorphCard(
          t: t,
          screen: screen,
          barRect: bar,
          surfaceStart: colors.elevated,
          surfaceEnd: colors.background,
          miniBar: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: 0,
                right: 0,
                // Естественное положение слоя мини-бара (низ прижат к
                // системному инсету); рект бокса берётся через barKey.
                top: MorphStart.barLayerTop(
                  screen,
                  bottomInset,
                  barHeight: barHeight,
                ),
                height: MorphStart.barLayerHeight(barHeight: barHeight),
                // Драг-раскрытие — на самом баре (как в fade-ветке):
                // внешний слой окна больше не перехватывает жесты.
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragStart: _onDragStart,
                  onVerticalDragUpdate: _onDragUpdate,
                  onVerticalDragEnd: _onDragEnd,
                  child: _MiniBar(
                    player: player,
                    item: item,
                    onTap: _expand,
                    colors: colors,
                    height: barHeight,
                    // Полёт рисует летящая копия со стартовой точки
                    // мини-версии — свою на время полёта прячем.
                    artOpacity: artworkInFlight ? 0 : 1,
                    artKey: _miniArtKey,
                    barKey: _barKey,
                    // Живой текст прячется на время полёта — его
                    // заменяет летящая копия (как у обложки).
                    titleOpacity: titleInFlight ? 0 : 1,
                    artistOpacity: artistInFlight ? 0 : 1,
                    textKey: _miniTextKey,
                    titleKey: _miniTitleKey,
                    artistKey: _miniArtistKey,
                    // Контур гаснет быстро (первые 12% пути), чтобы не
                    // спорить с обложкой, которая начинает движение.
                    strokeOpacity: (1 - t / 0.12).clamp(0.0, 1.0),
                  ),
                ),
              ),
            ],
          ),
          content: content,
          flightArtwork: flight,
          flightText: textFlight,
        ),
      ],
    );
  }
}

class _MiniBar extends StatelessWidget {
  const _MiniBar({
    required this.player,
    required this.item,
    required this.onTap,
    required this.colors,
    this.height = NowPlayingOverlay.miniHeight,
    this.artOpacity = 1.0,
    this.artKey,
    this.barKey,
    this.titleOpacity = 1.0,
    this.artistOpacity = 1.0,
    this.textKey,
    this.titleKey,
    this.artistKey,
    this.strokeOpacity = 1.0,
  });

  final dynamic player;
  final MediaItem item;
  final VoidCallback onTap;
  final dynamic colors;
  final double height;

  /// Прозрачность обложки (морфинг прячет её, пока летит полноэкранная).
  final double artOpacity;

  /// Ключ на Artwork: по нему оверлей замеряет стартовую точку полёта.
  final GlobalKey? artKey;

  /// Ключ на визуальную поверхность бара (Material): точный рект для
  /// стартового окна морфа — без «обрезок»/зазоров по краям.
  final GlobalKey? barKey;

  /// Строка исчезает из мини-бара, пока летит её копия.
  final double titleOpacity;
  final double artistOpacity;

  /// Ключ на текстовый блок (title+artist): стартовая точка полёта
  /// текста. Замер — tight-рект по глифам (см. Align в build).
  final GlobalKey? textKey;

  /// Ключи отдельных строк для раздельного полёта.
  final GlobalKey? titleKey;
  final GlobalKey? artistKey;

  /// Прозрачность обводки. Морф гасит её быстро, чтобы контур не спорил
  /// с летящей обложкой.
  final double strokeOpacity;

  /// Ширина обводки бара. Обводка — реальный Border контейнера:
  /// рисуется внутри бокса, ничем не клипается. Бокс вырастает на 2×
  /// обводки, поэтому контент (строка 80) не меняет размер/позицию.
  static const double stroke = MorphStart.barStroke;

  @override
  Widget build(BuildContext context) {
    // Маржин от бокса: (реальный отступ − stroke) — обводка занимает
    // "его" место, итоговая позиция контента не меняется. barKey стоит на
    // декорированном боксе ВНУТРИ маржина: иначе замер включал бы отступы
    // и стартовое окно морфа растягивалось бы до краёв экрана.
    return Padding(
      padding: EdgeInsets.fromLTRB(8 - stroke, 8 - stroke, 8 - stroke, 8),
      child: KeyedSubtree(
        key: barKey,
        child: Container(
          decoration: BoxDecoration(
            border: Border.all(
              color: (colors.elevatedHi as Color).withValues(
                alpha: strokeOpacity,
              ),
              width: stroke,
            ),
            borderRadius: BorderRadius.circular(15 + stroke),
          ),
          child: Material(
            color: colors.elevated,
            borderRadius: BorderRadius.circular(15),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: SizedBox(
                height: height,
                child: Stack(
                  children: [
                    _ProgressFill(player: player, item: item, colors: colors),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(5, 0, 10, 0),
                      child: Row(
                        children: [
                          Opacity(
                            opacity: artOpacity,
                            child: KeyedSubtree(
                              key: artKey,
                              child: Artwork(
                                url: item.artUri?.toString(),
                                size: 54,
                                borderRadius: 11,
                                memCacheSize: 112,
                                aspectRatio: artAspectRatio(item),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerLeft,
                              // Align снимает ширинные constraints:
                              // замер по textKey даёт tight-рект по
                              // глифам (ширина = ширине заголовка), а
                              // не всего Expanded — от него стартует
                              // и масштабируется полёт текста.
                              child: KeyedSubtree(
                                key: textKey,
                                child: _MiniTextLines(
                                  item: item,
                                  colors: colors,
                                  titleOpacity: titleOpacity,
                                  artistOpacity: artistOpacity,
                                  titleKey: titleKey,
                                  artistKey: artistKey,
                                ),
                              ),
                            ),
                          ),
                          _PlayPauseButton(player: player, colors: colors),
                          IconButton(
                            tooltip: context.l10n.nextTrack,
                            icon: Icon(
                              Icons.skip_next_rounded,
                              color: colors.textPrimary,
                            ),
                            onPressed: player.skipToNext,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Текстовый блок мини-бара (title + artist). Общий для живого бара и
/// летящей копии в морфинге: стили обязаны совпадать пиксель-в-пиксель,
/// иначе старт полёта был бы виден как скачок. Размер — по содержимому
/// (в баре центрируется Align'ом, в полёте заполняет tight-бокс).
class _MiniTextLines extends StatelessWidget {
  const _MiniTextLines({
    required this.item,
    required this.colors,
    this.titleOpacity = 1.0,
    this.artistOpacity = 1.0,
    this.titleKey,
    this.artistKey,
  });

  final MediaItem item;
  final dynamic colors;
  final GlobalKey? titleKey;
  final GlobalKey? artistKey;
  final double titleOpacity;
  final double artistOpacity;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Opacity(
          opacity: titleOpacity,
          child: KeyedSubtree(
            key: titleKey,
            child: _MiniTitleLine(item: item, colors: colors),
          ),
        ),
        const SizedBox(height: 2),
        Opacity(
          opacity: artistOpacity,
          child: KeyedSubtree(
            key: artistKey,
            child: _MiniArtistLine(item: item, colors: colors),
          ),
        ),
      ],
    );
  }
}

class _MiniTitleLine extends StatelessWidget {
  const _MiniTitleLine({required this.item, required this.colors});

  final MediaItem item;
  final dynamic colors;

  @override
  Widget build(BuildContext context) {
    return Text(
      item.title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: colors.textPrimary,
        fontWeight: FontWeight.w700,
        fontSize: 16,
        letterSpacing: 0,
      ),
    );
  }
}

class _MiniArtistLine extends StatelessWidget {
  const _MiniArtistLine({required this.item, required this.colors});

  final MediaItem item;
  final dynamic colors;

  @override
  Widget build(BuildContext context) {
    return Text(
      displayMediaArtist(context, item),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: colors.textSecondary,
        fontWeight: FontWeight.w600,
        fontSize: 12,
      ),
    );
  }
}

class _ProgressFill extends StatefulWidget {
  const _ProgressFill({
    required this.player,
    required this.item,
    required this.colors,
  });

  final dynamic player;
  final MediaItem item;
  final dynamic colors;

  @override
  State<_ProgressFill> createState() => _ProgressFillState();
}

class _ProgressFillState extends State<_ProgressFill> {
  /// Стримы живут в State и пересоздаются только при смене плеера.
  ///
  /// Раньше `throttleTime(...)` создавался прямо в build: мини-бар
  /// перестраивается на каждом кадре морфа, StreamBuilder видел новый stream,
  /// сбрасывал снимок к initialData и полоска мигала нулём. Заодно десятки
  /// раз в секунду переподписывало слушателей позиции и длительности.
  late Stream<Duration> _position;
  late Stream<Duration?> _duration;
  Duration _lastPosition = Duration.zero;
  Duration? _lastDuration;

  @override
  void initState() {
    super.initState();
    _bind(widget.player);
  }

  @override
  void didUpdateWidget(covariant _ProgressFill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.player, oldWidget.player)) {
      _bind(widget.player);
      _lastPosition = Duration.zero;
      _lastDuration = null;
    }
  }

  void _bind(dynamic player) {
    _position = (player.positionStream as Stream<Duration>)
        // Не motion-длительность: троттлинг позиции плеера.
        .throttleTime(const Duration(milliseconds: 100))
        .doOnData((value) => _lastPosition = value);
    _duration = (player.durationStream as Stream<Duration?>).doOnData(
      (value) => _lastDuration = value,
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Duration>(
      stream: _position,
      initialData: _lastPosition,
      builder: (context, posSnap) {
        return StreamBuilder<Duration?>(
          stream: _duration,
          initialData: _lastDuration,
          builder: (context, durSnap) {
            final pos = posSnap.data ?? Duration.zero;
            final dur = durSnap.data ?? widget.item.duration ?? Duration.zero;
            final f = dur.inMilliseconds > 0
                ? (pos.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0)
                : 0.0;
            return Align(
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: f,
                heightFactor: 1,
                child: Container(color: widget.colors.elevatedProgressBar),
              ),
            );
          },
        );
      },
    );
  }
}

class _PlayPauseButton extends StatelessWidget {
  const _PlayPauseButton({required this.player, required this.colors});
  final dynamic player;
  final dynamic colors;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<PlaybackState>(
      stream: player.playbackState as Stream<PlaybackState>,
      builder: (context, snap) {
        final st = snap.data;
        final loading =
            st != null &&
            (st.processingState == AudioProcessingState.loading ||
                st.processingState == AudioProcessingState.buffering);
        if (loading) {
          return Padding(
            padding: const EdgeInsets.all(14),
            child: SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: colors.textPrimary,
              ),
            ),
          );
        }
        final playing = st?.playing ?? false;
        return IconButton(
          tooltip: playing ? context.l10n.pause : context.l10n.play,
          icon: Icon(
            playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
            color: colors.textPrimary,
          ),
          onPressed: () => playing ? player.pause() : player.play(),
        );
      },
    );
  }
}
