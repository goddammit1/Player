import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rxdart/rxdart.dart';

import '../../core/providers.dart';
import '../../l10n/l10n.dart';
import '../l10n/display_text.dart';
import '../pages/player_page.dart';
import '../pages/player/player_lyrics_panel.dart'
    show kLyricsSmallArtRadius, kLyricsSmallArtSize;
import '../pages/player/player_morph.dart';
import 'artwork.dart';
import '../desktop/desktop_layout.dart';
import '../../core/artwork_helper.dart';

class NowPlayingOverlay extends ConsumerStatefulWidget {
  const NowPlayingOverlay({super.key});

  static const double miniHeight = 64;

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

  /// Длительность/кривая ветки «Fade» — как было.
  static const Duration _fadeDuration = Duration(milliseconds: 320);
  static const Curve _fadeCurve = Curves.easeOutCubic;

  /// Морф: как в md3_player — ~420 мс, интерполятор EMPHASIZED
  /// (резкий старт, мягкая посадка).
  static const Duration _morphDuration = Duration(milliseconds: 420);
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

  final GlobalKey _miniArtKey = GlobalKey();
  final GlobalKey _barKey = GlobalKey();
  final GlobalKey _miniTextKey = GlobalKey();

  /// Последнее осмысленное состояние воспроизведения. Стрим засеян пустым
  /// `PlaybackState()` (idle, playing = false), и это значение приходит при
  /// каждой новой подписке — принимать его за правду нельзя, иначе полёт
  /// обложки садится в масштаб паузы и на посадке был бы скачок размера.
  bool? _lastPlaying;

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
    final morphing =
        ref.read(playerOverlayAnimationProvider) ==
        PlayerOverlayAnimation.morphing;
    _ctrl.duration = morphing ? _morphDuration : _fadeDuration;
    _ctrl.animateTo(1, curve: morphing ? _morphCurve : _fadeCurve);
  }

  void _collapse() {
    final morphing =
        ref.read(playerOverlayAnimationProvider) ==
        PlayerOverlayAnimation.morphing;
    _ctrl.duration = morphing ? _morphDuration : _fadeDuration;
    _ctrl.animateTo(0, curve: morphing ? _morphCurve : _fadeCurve);
  }

  void _onDragStart(DragStartDetails d) {
    _dragStartY = d.globalPosition.dy;
    _dragDistance = 0;
    _dragFromDeadZone = _dragStartY > _maxHeight - _bottomDeadZone;
  }

  void _onDragUpdate(DragUpdateDetails d) {
    if (_maxHeight <= 0) return;
    if (_dragFromDeadZone) return;

    final delta = d.primaryDelta!;
    _dragDistance += delta.abs();
    _ctrl.value -= delta / _maxHeight;
  }

  void _onDragEnd(DragEndDetails d) {
    final v = d.primaryVelocity ?? 0;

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
      _ctrl.value > 0.5 ? _expand() : _collapse();
    }
  }

  @override
  Widget build(BuildContext context) {
    final player = ref.watch(playerServiceProvider);
    final colors = ref.watch(animatedPaletteProvider);
    final animStyle = ref.watch(playerOverlayAnimationProvider);

    // Мобильный мини-плеер/оверлей не должен появляться на десктопе — там
    // свою панель рисует DesktopPlayerBar. Блокируем здесь глобально, а не
    // только флагами showNowPlayingOverlay на страницах: это закрывает все
    // пути рендера оверлея (например, страницы, открытые через Navigator).
    if (isDesktop) return const SizedBox.shrink();

    final media = MediaQuery.of(context);
    _maxHeight = media.size.height;
    final bottomInset = media.padding.bottom;

    return StreamBuilder<MediaItem?>(
      stream: player.mediaItem,
      builder: (context, snap) {
        final item = snap.data;
        if (item == null) return const SizedBox.shrink();

        return AnimatedBuilder(
          animation: _ctrl,
          builder: (context, _) {
            final t = _ctrl.value.clamp(0.0, 1.0);
            final morphing = animStyle == PlayerOverlayAnimation.morphing;
            final miniOpacity = (1 - t / 0.55).clamp(0.0, 1.0);
            final contentFade = ((t - 0.15) / 0.5).clamp(0.0, 1.0);
            final collapsedBottom = MorphStart.barLayerHeight() + bottomInset;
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
                ),
              );
            }

            // Fade-ветка без глобального перехвата жестов: свайп работает
            // только над мини-баром (раскрытие) и открытым плеером
            // (закрытие); тапы страницы проходят мимо оверлея.
            return Transform.translate(
              offset: Offset(0, slideOffset),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: IgnorePointer(
                      ignoring: t < 0.9,
                      child: Opacity(
                        opacity: contentFade,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onVerticalDragStart: _onDragStart,
                          onVerticalDragUpdate: _onDragUpdate,
                          onVerticalDragEnd: _onDragEnd,
                          child: Material(
                            color: colors.background,
                            child: PlayerContent(
                              onClose: _collapse,
                              active: t > 0,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    bottom: 0,
                    child: miniScrim(colors, miniOpacity),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    height: MorphStart.barLayerHeight(),
                    child: IgnorePointer(
                      ignoring: t > 0.1,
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
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  /// Нижний скрим мини-состояния: сплошной цвет у низа экрана, к краю
  /// бара затухает (fade-ветка).
  Widget miniScrim(dynamic colors, double miniOpacity) => IgnorePointer(
    ignoring: true,
    child: Opacity(
      opacity: miniOpacity,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: [0.0, 0.1],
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
  Widget _buildMorphing({
    required double t,
    required dynamic player,
    required MediaItem item,
    required dynamic colors,
    required Size screen,
    required double bottomInset,
  }) {
    // Поверхность бара: замеренная визуальная, резерв — константа.
    // Замер убирает «обрезки»/зазоры по краям стартового окна: реальные
    // маржины _MiniBar сдвигают поверхность от идеализированного ректа.
    final bar = _miniBarRect ?? MorphStart.bar(screen, bottomInset);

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
        if (changed) setState(() {});
      });
    }

    // Летящая обложка. Замер слота присылает PlayerContent
    // (onArtSlotMeasured); без обоих замеров полёт не рисуется —
    // обложка просто проявится на посадке.
    Widget? flight;
    final slot = _artSlotRect;
    // Lyrics-режим определяет посадку ОБОИХ полётов (слоты меняются
    // режимом синхронно): малая обложка ряда — ширина 64, у большого
    // слота она заведомо больше.
    final toLyrics = slot != null && slot.width <= kLyricsSmallArtSize + 0.5;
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
      // уменьшает её: AnimatedScale 0.93 / радиус 30), иначе на посадке
      // был бы скачок размера. Константы синхронизированы с
      // PlayerContent._buildArtwork.
      const pausedScale = 0.93;
      const pausedRadius = 30.0;
      const playingRadius = 15.0;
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
            final f = MorphArtFlight.compute(
              from,
              to,
              t,
              endScale: toLyrics || playing ? 1.0 : pausedScale,
              endRadius: toLyrics
                  ? kLyricsSmallArtRadius
                  : (playing ? playingRadius : pausedRadius),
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
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.15),
                        blurRadius: 10,
                        offset: Offset.zero,
                      ),
                    ],
                  ),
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
            );
          },
        ),
      );
    }

    // Летящий текстовый блок (title+artist): центр мини-блока лерпится к
    // центру блока раскладки плеера, шрифт дорастает 16 → 22; текст
    // растворяется на отрезке MorphTextFlight.fadeStart..fadeEnd
    // (0.35..0.6) — до въезда страничного заголовка (кроссфейд).
    // Без обоих замеров полёта нет — текст
    // просто кроссфейдится слоями (как обложка без слота).
    Widget? textFlight;
    final titleSlot = _titleSlotRect;
    if (titleSlot != null && t > 0 && t < 1) {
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
        // страничный заголовок (22/16).
        endScale: toLyrics ? 20 / 16 : MorphTextFlight.endScale,
      );
      if (f != null) {
        // Бокс НЕ масштабирован: текст laid out в габаритах мини-блока
        // (левое выравнивание = оригиналу в баре), масштаб шрифта даёт
        // Transform.scale вокруг центра бокса (центр = точке лерпа).
        textFlight = Positioned.fromRect(
          rect: Rect.fromCenter(
            center: f.center,
            width: miniText.width,
            height: miniText.height,
          ),
          // Летящая копия не лежит под Material (в баре его даёт
          // _MiniBar → Material), поэтому без явного стиля Text берёт
          // fallback MaterialApp: monospace с жёлтым двойным
          // подчёркиванием (видны только decoration — color/size
          // перекрыты в _MiniTextLines). Тот же bodyMedium, что и в баре.
          child: DefaultTextStyle(
            style: Theme.of(context).textTheme.bodyMedium!,
            child: Transform.scale(
              scale: f.scale,
              alignment: Alignment.center,
              child: Opacity(
                opacity: f.opacity,
                child: _MiniTextLines(item: item, colors: colors),
              ),
            ),
          ),
        );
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
          artworkHidden: t > 0 && t < 1,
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
        ),
      ),
    );

    return Stack(
      clipBehavior: Clip.none,
      children: [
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
                top: MorphStart.barLayerTop(screen, bottomInset),
                height: MorphStart.barLayerHeight(),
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
                    // Полёт рисует летящая копия со стартовой точки
                    // мини-версии — свою на время полёта прячем.
                    artOpacity: t > 0 ? 0 : 1,
                    artKey: _miniArtKey,
                    barKey: _barKey,
                    // Живой текст прячется на время полёта — его
                    // заменяет летящая копия (как у обложки).
                    textOpacity: t > 0 ? 0 : 1,
                    textKey: _miniTextKey,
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
    this.artOpacity = 1.0,
    this.artKey,
    this.barKey,
    this.textOpacity = 1.0,
    this.textKey,
    this.strokeOpacity = 1.0,
  });

  final dynamic player;
  final MediaItem item;
  final VoidCallback onTap;
  final dynamic colors;

  /// Прозрачность обложки (морфинг прячет её, пока летит полноэкранная).
  final double artOpacity;

  /// Ключ на Artwork: по нему оверлей замеряет стартовую точку полёта.
  final GlobalKey? artKey;

  /// Ключ на визуальную поверхность бара (Material): точный рект для
  /// стартового окна морфа — без «обрезок»/зазоров по краям.
  final GlobalKey? barKey;

  /// Прозрачность текстового блока (морфинг прячет его, пока летит
  /// копия в раскладку плеера).
  final double textOpacity;

  /// Ключ на текстовый блок (title+artist): стартовая точка полёта
  /// текста. Замер — tight-рект по глифам (см. Align в build).
  final GlobalKey? textKey;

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
                height: NowPlayingOverlay.miniHeight,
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
                            child: Opacity(
                              opacity: textOpacity,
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
                                  ),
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
  const _MiniTextLines({required this.item, required this.colors});

  final MediaItem item;
  final dynamic colors;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          item.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: colors.textPrimary,
            fontWeight: FontWeight.w700,
            fontSize: 16,
            letterSpacing: 0,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          displayMediaArtist(context, item),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: colors.textSecondary,
            fontWeight: FontWeight.w600,
            fontSize: 12,
          ),
        ),
      ],
    );
  }
}

class _ProgressFill extends StatelessWidget {
  const _ProgressFill({
    required this.player,
    required this.item,
    required this.colors,
  });
  final dynamic player;
  final MediaItem item;
  final dynamic colors;

  @override
  Widget build(BuildContext context) {
    final positionThrottled = (player.positionStream as Stream<Duration>)
        .throttleTime(const Duration(milliseconds: 100));

    return StreamBuilder<Duration>(
      stream: positionThrottled,
      builder: (context, posSnap) {
        return StreamBuilder<Duration?>(
          stream: player.durationStream as Stream<Duration?>,
          builder: (context, durSnap) {
            final pos = posSnap.data ?? Duration.zero;
            final dur = durSnap.data ?? item.duration ?? Duration.zero;
            final f = dur.inMilliseconds > 0
                ? (pos.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0)
                : 0.0;
            return Align(
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: f,
                heightFactor: 1,
                child: Container(color: colors.elevatedProgressBar),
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
