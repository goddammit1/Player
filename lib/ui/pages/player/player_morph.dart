// lib/ui/pages/player/player_morph.dart
//
// Механика морфинга мини-плеера ↔ полноэкранного плеера (по образцу
// md3_player: plugins/md3_player/src/dev/rooni/player/PlayerSheet.java).
//
// Здесь живёт единый источник геометрии: стартовые прямоугольники мини-бара
// синхронизированы с раскладкой _MiniBar (now_playing_overlay.dart) — при
// любом изменении раскладки мини-бара изменения обязаны отразиться здесь.
//
// Все интерполяции идут от ОДНОГО сырого t [0..1]: кривую задаёт контроллер
// (кривая, подобная EMPHASIZED — резкий старт, мягкая посадка), поэтому
// мини-бар, окно и летящая обложка не могут разъехаться.

import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

/// Геометрия мини-плеера в координатах оверлея (экран без трансформаций).
abstract final class MorphStart {
  /// Радиус углов обложки в мини-версии (Artwork borderRadius в _MiniBar).
  static const double artworkRadius = 11.0;

  /// Радиус обложки открытого плеера при воспроизведении — точка посадки
  /// летящей обложки. Синхронизировано с PlayerContent._artworkRadiusPlaying.
  static const double artworkRadiusEnd = 15.0;

  /// Размер обложки мини-бара (квадрат).
  static const double artworkSize = 54.0;

  /// Ширина обводки мини-бара. Обводка — реальный Border, рисуемый ВНУТРИ
  /// бокса бара, поэтому не может обрезаться клипами ни в одной ветке
  /// анимации. Чтобы контент бара не сжался, бокс бара растёт на 2×
  /// [barStroke] («пара px»), контент остаётся прежнего размера/позиции.
  static const double barStroke = 1.0;

  /// Высота строки контента бара (обложка/название/кнопки).
  /// Совпадает с NowPlayingOverlay.miniHeight (высота строки _MiniBar).
  static const double barHeight = 64;

  /// Радиус углов внутренней поверхности бара (Material).
  static const double barRadius = 15.0;

  /// Радиус внешнего угла бара (бокса с обводкой) — стартовый радиус окна.
  static double get barOuterRadius => barRadius + barStroke;

  /// Резервный слот обложки ОТНОСИТЕЛЬНО БОКСА БАРА (включая обводку):
  /// применяется, только если замер реального слота не удался; замер важнее.
  static const Rect artworkInBar = Rect.fromLTWH(
    6,
    14,
    artworkSize,
    artworkSize,
  );

  /// Резервный рект текстового блока (title+artist) ОТНОСИТЕЛЬНО БОКСА
  /// БАРА: применяется, только если замер реального блока не удался
  /// (замер важнее). Левая кромка = stroke + 5 + 54 + 12, вертикально —
  /// центр строки; ширина приблизительная (фолбэк живёт один кадр).
  static const Rect textInBar = Rect.fromLTWH(72, 14, 160, 36);

  /// Высота строки контента бара для текущего масштаба текста:
  /// при 1.0× остаётся [barHeight] (64), при увеличенном шрифте
  /// расширяется под две строки (_MiniTitleLine + _MiniArtistLine).
  static double barHeightFor(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final bold = MediaQuery.boldTextOf(context);
    final direction = Directionality.of(context);
    final baseStyle =
        Theme.of(context).textTheme.bodyMedium ??
        DefaultTextStyle.of(context).style;
    final titlePainter = TextPainter(
      text: TextSpan(
        text: 'Ay',
        style: baseStyle.copyWith(
          fontSize: 16,
          fontWeight: bold ? FontWeight.bold : FontWeight.w700,
        ),
      ),
      textDirection: direction,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final artistPainter = TextPainter(
      text: TextSpan(
        text: 'Ay',
        style: baseStyle.copyWith(
          fontSize: 12,
          fontWeight: bold ? FontWeight.bold : FontWeight.w600,
        ),
      ),
      textDirection: direction,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final needed = titlePainter.height + 2.0 + artistPainter.height + 8.0;
    titlePainter.dispose();
    artistPainter.dispose();
    return math.max(barHeight, needed).ceilToDouble();
  }

  /// Верх Positioned-слоя бара: (8 − [barStroke]) — верхний маржин контейнера.
  static double barLayerTop(
    Size screen,
    double bottomInset, {
    double barHeight = MorphStart.barHeight,
  }) => screen.height - bottomInset - barLayerHeight(barHeight: barHeight);

  /// Высота Positioned-слоя бара: верхний маржин (8 − обводка) + бокс бара
  /// (контент + 2×обводки) + нижний маржин 8. Совпадает с margin _MiniBar,
  /// поэтому бокс с обводкой не сжимается в морфе и одинаков с fade-веткой.
  static double barLayerHeight({double barHeight = MorphStart.barHeight}) =>
      (8 - barStroke) + barHeight + 2 * barStroke + 8;

  /// Внешний бокс бара (с обводкой). ФОЛБЭК до первого замера: реальный
  /// рект меряется ключом (barKey в _MiniBar) — замер важнее, оценка здесь
  /// только на первый кадр.
  static Rect bar(
    Size screen,
    double bottomInset, {
    double barHeight = MorphStart.barHeight,
  }) {
    final top =
        barLayerTop(screen, bottomInset, barHeight: barHeight) +
        (8 - barStroke);
    return Rect.fromLTRB(
      8 - barStroke,
      top,
      screen.width - 8 + barStroke,
      top + barHeight + 2 * barStroke,
    );
  }

  /// Прямоугольник растущего окна для [t]: лerp от бокса бара [bar]
  /// (замеренного) до всего экрана. Единая формула для карточки и жестового
  /// слоя — граница жеста всегда совпадает с рисуемым окном.
  static Rect window(double t, Rect bar, Size screen) {
    final to = Offset.zero & screen;
    return Rect.fromPoints(
      Offset.lerp(bar.topLeft, to.topLeft, t)!,
      Offset.lerp(bar.bottomRight, to.bottomRight, t)!,
    );
  }
}

/// Замеряет прямоугольник виджета [key] относительно корня [rootContext].
/// При [requireUnclipped] частично обрезанный слот тоже недоступен для
/// полёта. Учитываются клипы между слотом и корнем, включая прокрутку,
/// но не внешний клип самого морфа.
Rect? measureRect(
  GlobalKey key,
  BuildContext rootContext, {
  bool requireUnclipped = false,
}) {
  final box = key.currentContext?.findRenderObject() as RenderBox?;
  final rootBox = rootContext.findRenderObject() as RenderBox?;
  if (box == null ||
      rootBox == null ||
      !box.attached ||
      !rootBox.attached ||
      !box.hasSize ||
      !rootBox.hasSize) {
    return null;
  }
  final rect = MatrixUtils.transformRect(
    box.getTransformTo(rootBox),
    Offset.zero & box.size,
  );
  if (!rect.isFinite || rect.isEmpty) return null;
  if (!requireUnclipped) return rect;

  // Допуск покрывает погрешности обратимых трансформаций при реверсе.
  const tolerance = 0.5;
  if (!_containsSlot((Offset.zero & rootBox.size).inflate(tolerance), rect)) {
    return null;
  }
  RenderObject child = box;
  for (var parent = child.parent; parent != null; parent = child.parent) {
    final clip = parent.describeApproximatePaintClip(child);
    if (clip != null) {
      final localClip = MatrixUtils.transformRect(
        parent.getTransformTo(rootBox),
        clip,
      );
      if (!_containsSlot(localClip.inflate(tolerance), rect)) return null;
    }
    if (parent == rootBox) break;
    child = parent;
  }
  return rect;
}

bool _containsSlot(Rect clip, Rect rect) =>
    clip.left <= rect.left &&
    clip.top <= rect.top &&
    clip.right >= rect.right &&
    clip.bottom >= rect.bottom;

/// Геометрия полёта обложки на кадре морфинга: замеренные ректы старта
/// (мини-обложка) и посадки (слот в раскладке плеера) + сырой t.
abstract final class MorphArtFlight {
  /// Смещение (в px) от угла слота и масштаб слоя обложки — карта
  /// drawMorphForeground: обложка интерполируется КАК ПРЯМОУГОЛЬНИК
  /// (потому слой рисуется необработанным через Transform ради точного
  /// положения), радиус углов компенсируется при масштабировании.
  /// Возвращает `null`, если ректы уже не замерены или t >= 1.
  ///
  /// [endScale]/[endRadius] — состояние живой обложки на посадке (пауза
  /// уменьшает её через AnimatedScale/AnimatedContainer): полёт приходит
  /// ровно в то, что рендерит слот, и смена слоя на посадке бесшовна
  /// пиксель-в-пиксель в обе стороны.
  static ({Offset offset, double scale, double innerRadius})? compute(
    Rect from,
    Rect to,
    double t, {
    double endScale = 1.0,
    double endRadius = MorphStart.artworkRadiusEnd,
  }) {
    if (to.width <= 0 || !to.height.isFinite || t >= 1.0) return null;
    final scale = lerpDouble(from.width, to.width * endScale, t)! / to.width;
    if (scale <= 0.0 || !scale.isFinite) return null;
    final topLeft = Offset.lerp(
      from.topLeft,
      to.topLeft + Offset(to.width, to.height) * ((1 - endScale) / 2),
      t,
    )!;
    final radius = lerpDouble(MorphStart.artworkRadius, endRadius, t)!;
    final innerRadius = (radius / scale)
        .clamp(0.0, math.min(to.width, to.height) / 2)
        .toDouble();
    return (
      offset: topLeft - to.topLeft,
      scale: scale,
      innerRadius: innerRadius,
    );
  }
}

/// Геометрия полёта текстового блока (title+artist) на кадре морфинга.
///
/// В отличие от [MorphArtFlight] текст НЕ обязан попадать в слот
/// пиксель-в-пиксель: он растворяется задолго до посадки (страничный
/// заголовок внутри скейлящегося контента въезжает снизу позже) —
/// стык читается как смена слоя, а не как «доехал и сел».
abstract final class MorphTextFlight {
  /// Итоговый масштаб: шрифт мини-бара (16, w700) → шрифт заголовка
  /// страницы (22, w700). Синхронизировано с _MiniTextLines /
  /// PlayerTitleScroller. Бокс летящей копии — tight-рект глифов
  /// (Align в _MiniBar), поэтому на конце пути ширина бокса × [endScale]
  /// = ширине страничного заголовка (та же строка): лево глифов
  /// совпадает с левом центрированного текста страницы.
  static const double endScale = 22 / 16;

  /// Окно растворения (сырой t): затухание РАНЬШЕ — к 0.6 текст уже
  /// исчез, а страничный заголовок (внутри скейлящегося контента)
  /// въезжает в кадр снизу только после ~0.75: двойного текста нет.
  static const double fadeStart = 0.35;
  static const double fadeEnd = 0.6;

  /// Центр блока, масштаб и альфа на кадре [t]. Оси летят с РАЗНОЙ
  /// крутизной (обе от одного t, потому реверс при сворачивании свободен):
  /// • горизонталь — крутой выезд (easeOutCubic): к моменту растворения
  ///   текст уже на месте страницы по x — не остаётся «левее»;
  /// • вертикаль — укороченный ход (easeInCubic): текст держится у бара
  ///   и не поднимается выше входящего снизу страничного заголовка.
  /// [endScale] — масштаб шрифта посадки (по умолчанию страничный
  /// заголовок 22/16; в lyrics-режиме слот — текст малого ряда 20/16, см.
  /// now_playing_overlay: endScale: toLyrics ? 20 / 16 — и слот там тоже
  /// tight-рект глифов текста ряда, PlayerLyricsTrackRow).
  /// `null` — пустые или незамеренные ректы.
  static ({Offset center, double scale, double opacity})? compute(
    Rect from,
    Rect to,
    double t, {
    double endScale = MorphTextFlight.endScale,
  }) {
    if (from.width <= 0 ||
        to.width <= 0 ||
        !from.height.isFinite ||
        !to.height.isFinite) {
      return null;
    }
    final horizontal = Curves.easeOutCubic.transform(t);
    final vertical = Curves.easeInCubic.transform(t);
    return (
      center: Offset(
        lerpDouble(from.center.dx, to.center.dx, horizontal)!,
        lerpDouble(from.center.dy, to.center.dy, vertical)!,
      ),
      scale: lerpDouble(1.0, endScale, t)!,
      opacity: 1 - ((t - fadeStart) / (fadeEnd - fadeStart)).clamp(0.0, 1.0),
    );
  }
}

/// Клиппер растущего окна: скруглённый прямоугольник, меняется каждый
/// кадр морфинга (значения в полях объекта).
class _CardClipper extends CustomClipper<Path> {
  const _CardClipper(this.rect, this.radius);

  final Rect rect;
  final double radius;

  @override
  Path getClip(Size size) =>
      Path()..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius)));

  @override
  bool shouldReclip(_CardClipper old) =>
      rect != old.rect || radius != old.radius;
}

/// Разворачивающаяся «карточка» морфинга — всё, что рисуется в кадре
/// раскрытия (аналог drawMorphBackground + drawMorphForeground):
///
///   1. поверхность окна: цвет lerp(поверхность бара → фон плеера) за
///      первые 50% пути, всё клипается растущим rounded-rect;
///   2. мини-бар «растягивается» из своего места в окно (Transform от
///      ректа бара к растущему ректу) и гасится за 30% пути;
///   3. контент плеера laid out на весь экран, СКЕЙЛИТСЯ от ректа бара
///      к full screen (pivot в topLeft, как applyMorph) и проявляется
///      с 35% пути;
///   4. сверху — летящая обложка [flightArtwork] (строятся в оверлее из
///      замеренных ректов, см. MorphArtFlight);
///   5. над ней — летящий текстовый блок [flightText] (MorphTextFlight):
///      едет из мини-бара к блоку раскладки и растворяется на отрезке
///      [MorphTextFlight.fadeStart]..[MorphTextFlight.fadeEnd].
///
/// Тень окна рисуется ВНЕ клипа (за его границей).
class PlayerMorphCard extends StatelessWidget {
  const PlayerMorphCard({
    super.key,
    required this.t,
    required this.screen,
    required this.barRect,
    required this.surfaceStart,
    required this.surfaceEnd,
    required this.miniBar,
    required this.content,
    required this.flightArtwork,
    required this.flightText,
  });

  /// Прогресс морфинга [0..1] — СЫРОЙ, без кривой (кривая в контроллере).
  final double t;

  final Size screen;

  /// Поверхность мини-бара — замеренный (или резервный) визуальный рект:
  /// точка старта окна и карта трансформации мини-слоя.
  final Rect barRect;

  /// Цвет поверхности на t=0 (mini-верс) — colors.elevated.
  final Color surfaceStart;

  /// Цвет поверхности на t=1 — цвета фона плеера.
  final Color surfaceEnd;

  /// Мини-контент для слоя 2 — виджет мини-бара в его idle-положении
  /// (обёрнутый снаружи в кнопку/жесты оверлеем).
  final Widget miniBar;

  /// Полный контент плеера (слой 3) — laid out на весь экран.
  final Widget content;

  /// Летящая обложка (слой 4), `null` — замер слота не удался (тогда
  /// обложка просто проявится вместе с контентом на посадке).
  final Widget? flightArtwork;

  /// Летящий текстовый блок (слой 5), `null` — замеры текста не удалы
  /// (тогда текст просто кроссфейдится слоями бара/раскладки).
  final Widget? flightText;

  static double _clamp01(double v) => v.clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    final bar = barRect;
    // База окна: от неё растут все слои и трансформации; бар на t=0
    // рендерится ровно 1:1 относительно своего бокса (включая обводку —
    // она реальный Border ВНУТРИ бокса, клип ей не угрожает).
    final rect = MorphStart.window(t, barRect, screen);
    final radius = MorphStart.barOuterRadius * (1 - _clamp01(t));

    // Поверхность (drawMorphBackground): blend бара → фон окна.
    final surfaceColor = Color.lerp(
      surfaceStart,
      surfaceEnd,
      _clamp01(t / 0.5),
    )!;

    final miniScale = rect.width / math.max(1.0, bar.width);
    final contentScale = rect.width / math.max(1.0, screen.width);

    return Positioned.fill(
      child: Stack(
        children: [
          // Всё содержимое окна клипается растущим rounded-rect.
          ClipPath(
            clipper: _CardClipper(rect, radius),
            child: Stack(
              children: [
                // Поверхность.
                Positioned.fill(child: ColoredBox(color: surfaceColor)),
                // Мини-бар: его прямоугольник карты растущего ректа, гаснет
                // за первые 30% (snapshot тут рисует тот же реальный виджет,
                // а не bitmap — рендер дешевле и без мерцающих снимков).
                PlayerTransitionLayer(
                  interactive: t <= 0.1,
                  child: Opacity(
                    opacity: 1 - _clamp01(t / 0.3),
                    child: Transform(
                      transform: Matrix4.identity()
                        ..translateByDouble(rect.left, rect.top, 0, 1)
                        ..scaleByDouble(miniScale, miniScale, 1, 1)
                        ..translateByDouble(-bar.left, -bar.top, 0, 1),
                      child: miniBar,
                    ),
                  ),
                ),
                // Контент плеера: весь лейаут скейлится от ректа бара
                // (pivot topLeft) — то, что делает applyMorph в md3.
                // Контент проявляется вместе с развитием морфа; элементы
                // внутри сами догорают своими фейдами к посадке.
                PlayerTransitionLayer(
                  interactive: t >= 0.9,
                  child: Opacity(
                    opacity: _clamp01((t - 0.35) / 0.65),
                    child: Transform(
                      transform: Matrix4.identity()
                        ..translateByDouble(rect.left, rect.top, 0, 1)
                        ..scaleByDouble(contentScale, contentScale, 1, 1),
                      child: content,
                    ),
                  ),
                ),
                // Летящая обложка — поверх всего, как в drawMorphForeground.
                ?flightArtwork,
                // Летящий текстовый блок — поверх обложки: траектория
                // пересекает её, текст должен читаться.
                ?flightText,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Во время перехода закрытая сторона не получает ввод и фокус.
class PlayerTransitionLayer extends StatelessWidget {
  const PlayerTransitionLayer({
    super.key,
    required this.interactive,
    required this.child,
  });

  final bool interactive;
  final Widget child;

  @override
  Widget build(BuildContext context) => ExcludeFocus(
    excluding: !interactive,
    child: ExcludeSemantics(
      excluding: !interactive,
      child: IgnorePointer(ignoring: !interactive, child: child),
    ),
  );
}
