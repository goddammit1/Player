// lib/core/mobile_player/player_layout_solver.dart
//
// Геометрия раскладки: переводит свободную геометрию профиля в пиксели.
//
// Единый расчёт используют и живой плеер, и редактор — поэтому редактор
// не может показать одно, а плеер нарисовать другое. Солвер учитывает,
// что обложка квадратная (её сторона равна ширине слота), а высота текста
// зависит от масштаба шрифта: при автоматической высоте элементы ниже
// сдвигаются, пересечения разрешаются в порядке чтения.
//
// В режиме редактора (`resolveCollisions: false`) рамки возвращаются ровно
// по сохранённым координатам: перетаскиваемый элемент следует за пальцем,
// а соседи остаются на месте до отпускания.

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'player_layout.dart';
import 'player_layout_metrics.dart';

/// Прямоугольник элемента в координатах контентной области (без
/// внешних паддингов и системных вставок).
@immutable
class PlayerElementFrame {
  const PlayerElementFrame({required this.rect, required this.rows});

  final Rect rect;

  /// Высота в восьмиdp-строках — для вспомогательной сетки редактора.
  final int rows;

  double get left => rect.left;
  double get top => rect.top;
  double get width => rect.width;
  double get height => rect.height;

  @override
  bool operator ==(Object other) =>
      other is PlayerElementFrame && other.rect == rect && other.rows == rows;

  @override
  int get hashCode => Object.hash(rect, rows);
}

/// Штатный нижний ряд, распознанный в раскладке: repeat / lyrics / queue
/// стоят с исходными размерами и зазорами, поэтому их можно рисовать
/// одной подложкой без потери выбранных вариантов. More входит в ряд
/// только пока он сам стоит на исходном месте; его можно двигать
/// независимо.
@immutable
class CanonicalBottomRow {
  const CanonicalBottomRow({
    required this.pill,
    required this.repeat,
    required this.lyrics,
    required this.queue,
    required this.includesMore,
    this.more,
  });

  /// Подложка вместе с её внутренними 8 dp по краям.
  final Rect pill;
  final Rect repeat;
  final Rect lyrics;
  final Rect queue;
  final bool includesMore;
  final Rect? more;

  double get width =>
      includesMore && more != null ? more!.right - pill.left : pill.width;

  Rect? buttonRect(MobilePlayerElementId id) {
    final slot = switch (id) {
      MobilePlayerElementId.repeat => repeat,
      MobilePlayerElementId.lyrics => lyrics,
      MobilePlayerElementId.queue => queue,
      MobilePlayerElementId.more => more,
      _ => null,
    };
    if (slot == null || id == MobilePlayerElementId.more) return slot;
    return Rect.fromCenter(
      center: slot.center,
      width: slot.width,
      height: PlayerBottomRowMetrics.buttonHeight,
    );
  }
}

/// Штатный нижний ряд: repeat / lyrics / queue стоят одной строкой с
/// исходными размерами и вариантами. Допускается общий сдвиг тройки и
/// независимое положение more. Любая правка размеров, варианта или
/// скрытие возвращает отдельные поверхности.
bool bottomRowIsStock(MobilePlayerLayout layout) {
  if (layout.independentActions) return false;
  final current = MobilePlayerLayoutTemplates.current();
  final repeat = layout[MobilePlayerElementId.repeat];
  for (final id in [
    MobilePlayerElementId.repeat,
    MobilePlayerElementId.lyrics,
    MobilePlayerElementId.queue,
  ]) {
    final placement = layout[id];
    final reference = current[id];
    if (!placement.visible || placement.variant != reference.variant) {
      return false;
    }
    if ((placement.w - reference.w).abs() > 0.001) return false;
    if ((placement.h - reference.h).abs() > 0.5) return false;
    if ((placement.y - repeat.y).abs() > 0.5) return false;
    if ((placement.x -
                repeat.x -
                (reference.x - current[MobilePlayerElementId.repeat].x))
            .abs() >
        0.001) {
      return false;
    }
  }
  return true;
}

CanonicalBottomRow? canonicalBottomRow(
  MobilePlayerLayout layout,
  double contentWidth,
) {
  if (!bottomRowIsStock(layout)) return null;
  final width = contentWidth <= 0 ? 1.0 : contentWidth;
  final repeat = layout[MobilePlayerElementId.repeat];
  final more = layout[MobilePlayerElementId.more];
  final pillLeft = repeat.x * width;
  const padding = PlayerBottomRowMetrics.substratePadding;
  final left = pillLeft + padding;
  const button = PlayerBottomRowMetrics.buttonHeight;
  final queueWidth = math.max(
    button,
    math.min(
          width -
              PlayerBottomRowMetrics.pillToMoreGap -
              PlayerBottomRowMetrics.moreSize,
          width - pillLeft,
        ) -
        PlayerBottomRowMetrics.queueLeftOffset -
        padding * 2,
  );
  final pill = Rect.fromLTRB(
    pillLeft,
    repeat.y,
    left + PlayerBottomRowMetrics.queueLeftOffset + queueWidth + padding,
    repeat.y + PlayerBottomRowMetrics.substrateHeight,
  );
  final repeatRect = Rect.fromLTWH(
    left,
    repeat.y,
    button,
    PlayerBottomRowMetrics.substrateHeight,
  );
  final lyricsRect = Rect.fromLTWH(
    left + PlayerBottomRowMetrics.lyricsLeftOffset,
    repeat.y,
    button,
    PlayerBottomRowMetrics.substrateHeight,
  );
  final queueRect = Rect.fromLTWH(
    left + PlayerBottomRowMetrics.queueLeftOffset,
    repeat.y,
    queueWidth,
    PlayerBottomRowMetrics.substrateHeight,
  );
  const tolerance = 0.001;
  final referenceMore =
      MobilePlayerLayoutTemplates.current()[MobilePlayerElementId.more];
  final stockMore =
      more.visible &&
      more.variant == referenceMore.variant &&
      (more.w - referenceMore.w).abs() <= tolerance &&
      (more.h - referenceMore.h).abs() <= 0.5;
  final includesMore =
      stockMore &&
      repeat.x.abs() <= tolerance &&
      (more.x - referenceMore.x).abs() <= tolerance &&
      (more.y - repeat.y).abs() <= 0.5;
  final moreRect = stockMore
      ? Rect.fromLTWH(
          (width -
                  PlayerBottomRowMetrics.moreSize +
                  (more.x - referenceMore.x) * width)
              .clamp(0.0, math.max(0, width - PlayerBottomRowMetrics.moreSize)),
          more.y,
          PlayerBottomRowMetrics.moreSize,
          PlayerBottomRowMetrics.moreSize,
        )
      : null;

  return CanonicalBottomRow(
    pill: pill,
    repeat: repeatRect,
    lyrics: lyricsRect,
    queue: queueRect,
    includesMore: includesMore,
    more: moreRect,
  );
}

/// Результат раскладки: видимые элементы, рабочий прямоугольник дорожки
/// и фактическая высота блока.

@immutable
class MobilePlayerLayoutGeometry {
  const MobilePlayerLayoutGeometry({
    required this.frames,
    required this.contentWidth,
    required this.contentHeight,
    required this.artworkRadius,
    required this.trackRect,
    required this.trackInset,
    required this.artworkCapped,
  });

  final Map<MobilePlayerElementId, PlayerElementFrame> frames;
  final double contentWidth;
  final double contentHeight;
  final double artworkRadius;

  /// Рабочая шкала дорожки (без горизонтальных отступов рисунка) —
  /// общая для painter'а, жестов и маркера.
  final Rect? trackRect;

  /// Горизонтальный отступ рисунка дорожки, применённый в этой геометрии.
  final double trackInset;

  /// Высота обложки ограничена доступной высотой (альбомная ориентация).
  final bool artworkCapped;

  PlayerElementFrame? frameOf(MobilePlayerElementId id) => frames[id];

  Rect? rectOf(MobilePlayerElementId id) => frames[id]?.rect;
}

abstract final class MobilePlayerLayoutSolver {
  /// Горизонтальный отступ рисунка дорожки по умолчанию: края рабочей
  /// шкалы совпадают с нарисованными краями при любой ширине, а жест
  /// использует те же координаты.
  static const double trackInset = 16;

  /// На узкой колонке отступ уменьшается, чтобы рабочая шкала осталась
  /// не короче 112 dp (320 dp: 136 − 2×12 = 112).
  static double trackInsetForWidth(double trackWidth) =>
      trackWidth < 160 ? 12 : 16;

  /// Масштаб обложки на паузе — как у штатной ветки (0.93).
  static const double artworkPausedScale = 0.93;

  static bool usesLyricsArtworkCard(MobilePlayerLayout layout) =>
      layout[MobilePlayerElementId.lyricsPanel].visible &&
      layout[MobilePlayerElementId.artwork].variant ==
          PlayerElementVariants.artworkCard;

  /// Радиус обложки по варианту. Ширина — фактическая ширина слота,
  /// чтобы круг оставался кругом на любой ширине экрана.
  static double artworkRadius(String variant, double width) {
    switch (variant) {
      case PlayerElementVariants.artworkCircle:
        return width / 2;
      case PlayerElementVariants.artworkFrame:
        return artworkFrameRadius;
      case PlayerElementVariants.artworkCard:
        return 15;
      case PlayerElementVariants.artworkSquare:
      default:
        return 4;
    }
  }

  /// Внешний радиус варианта «В рамке» и толщина самой рамки. Внутренний
  /// радиус повторяет внешний с учётом отступа.
  static const double artworkFrameRadius = 18;
  static const double artworkFrameInset = 5;

  /// Радиус на паузе: как в штатной ветке (15 → 30).
  static double pausedArtworkRadius(double radius) =>
      (radius * 2).clamp(0, 999).toDouble();

  static MobilePlayerLayoutGeometry solve({
    required MobilePlayerLayout layout,
    required double contentWidth,
    Map<MobilePlayerElementId, double> textHeights = const {},
    bool measureTexts = true,
    bool resolveCollisions = true,
    bool includeHidden = false,
    bool normalizeTop = true,
    double? maxContentHeight,
  }) {
    final width = contentWidth <= 0 ? 1.0 : contentWidth;
    final artwork = layout[MobilePlayerElementId.artwork];
    final naturalArtworkSize = artwork.w * width;

    Map<MobilePlayerElementId, PlayerElementFrame> place(double artworkSize) {
      final adjusted = artworkSize < naturalArtworkSize
          ? _shiftBelowArtwork(
              layout,
              artworkPlacement: artwork,
              oldArtworkHeight: artwork.h,
              newArtworkHeight: artworkSize,
            )
          : layout;
      return _placeFrames(
        adjusted,
        contentWidth: width,
        artworkSize: artworkSize,
        textHeights: textHeights,
        measureTexts: measureTexts,
        resolveCollisions: resolveCollisions,
        includeHidden: includeHidden,
      );
    }

    final naturalFrames = place(naturalArtworkSize);
    var artworkSize = naturalArtworkSize;
    var frames = naturalFrames;
    if (artwork.visible && maxContentHeight != null && maxContentHeight > 0) {
      // Меряем реальный низ транспорта после разрешения текста и
      // пересечений: номинальные dp не учитывают масштаб шрифта и
      // двухстрочное название.
      const minimumArtworkSize = 48.0;
      while (true) {
        final origin = normalizeTop && frames.isNotEmpty
            ? frames.values.map((frame) => frame.top).reduce(math.min)
            : 0.0;
        final transportBottom = _transport
            .map((id) => frames[id]?.rect.bottom ?? origin)
            .reduce(math.max);
        final overflow = transportBottom - origin - maxContentHeight;
        if (overflow <= 0.5) break;
        if (artworkSize <= minimumArtworkSize) {
          // Пользовательское размещение транспорта всё равно требует
          // прокрутки. Не уменьшаем обложку бесконечно.
          artworkSize = naturalArtworkSize;
          frames = naturalFrames;
          break;
        }
        artworkSize = math.max(
          minimumArtworkSize,
          artworkSize - math.max(overflow, 1),
        );
        frames = place(artworkSize);
      }
    }
    final artworkCapped = artworkSize < naturalArtworkSize - 0.5;
    final placed = frames.entries
        .where((entry) => layout[entry.key].visible)
        .map((entry) => entry.value);

    // Блок центрируется целиком: если обложка скрыта, пустое место над
    // первым видимым элементом не остаётся.
    var minTop = double.infinity;
    var maxBottom = 0.0;
    for (final frame in placed) {
      if (frame.rect.top < minTop) minTop = frame.rect.top;
      if (frame.rect.bottom > maxBottom) maxBottom = frame.rect.bottom;
    }
    if (!minTop.isFinite) minTop = 0;
    if (maxBottom < minTop) maxBottom = minTop;

    if (normalizeTop && minTop > 0) {
      final shifted = <MobilePlayerElementId, PlayerElementFrame>{};
      for (final entry in frames.entries) {
        shifted[entry.key] = PlayerElementFrame(
          rect: entry.value.rect.translate(0, -minTop),
          rows: entry.value.rows,
        );
      }
      frames
        ..clear()
        ..addAll(shifted);
      maxBottom -= minTop;
    }

    final artFrame = frames[MobilePlayerElementId.artwork];
    final artworkRadius = usesLyricsArtworkCard(layout)
        ? playerLyricsArtworkRadius
        : MobilePlayerLayoutSolver.artworkRadius(
            artwork.variant,
            artFrame?.width ?? 0,
          );

    final trackFrame = frames[MobilePlayerElementId.track];
    final inset = trackFrame == null
        ? trackInset
        : trackInsetForWidth(trackFrame.width);
    final trackRect = trackFrame == null
        ? null
        : Rect.fromLTWH(
            trackFrame.left + inset,
            trackFrame.top,
            (trackFrame.width - inset * 2).clamp(1.0, double.infinity),
            trackFrame.height,
          );

    return MobilePlayerLayoutGeometry(
      frames: Map.unmodifiable(frames),
      contentWidth: width,
      contentHeight: maxBottom,
      artworkRadius: artworkRadius,
      trackRect: trackRect,
      trackInset: inset,
      artworkCapped: artworkCapped,
    );
  }

  /// Разрешает пересечения и записывает новые `y` в раскладку. Элементы
  /// из [fixed] остаются на месте (перетаскиваемый элемент, изменение
  /// размера), остальные сдвигаются одним переходом. Возвращает `null`,
  /// если свободного места не хватает.
  static MobilePlayerLayout? resolveOverlaps({
    required MobilePlayerLayout layout,
    required double contentWidth,
    Map<MobilePlayerElementId, double> textHeights = const {},
    Set<MobilePlayerElementId> fixed = const {},
  }) {
    final width = contentWidth <= 0 ? 1.0 : contentWidth;
    final frames = _placeFrames(
      layout,
      contentWidth: width,
      artworkSize: layout[MobilePlayerElementId.artwork].w * width,
      textHeights: textHeights,
      measureTexts: true,
      resolveCollisions: false,
      includeHidden: false,
    );
    final canonical = canonicalBottomRow(layout, width);
    final groups = _placementGroups(layout, canonical);
    final grouped = <MobilePlayerElementId>{};
    for (final group in groups) {
      grouped.addAll(group);
    }
    final all =
        frames.keys
            .where((id) => specFor(id).kind != MobilePlayerElementKind.marker)
            .toList()
          ..sort((a, b) {
            final byY = frames[a]!.rect.top.compareTo(frames[b]!.rect.top);
            if (byY != 0) return byY;
            return frames[a]!.rect.left.compareTo(frames[b]!.rect.left);
          });

    final placed = <Rect>[];
    final changed = <MobilePlayerElementId, double>{};
    final processed = <MobilePlayerElementId>{};
    // Маркер не имеет собственной рамки: если он пришёл в fixed, его нельзя
    // ставить в очередь групп.
    final fixedIds = fixed.where(frames.containsKey).toSet();

    void placeGroup(List<MobilePlayerElementId> ids) {
      if (ids.isEmpty) return;
      final rects = [for (final id in ids) frames[id]!.rect];
      if (ids.any(fixedIds.contains)) {
        for (final rect in rects) {
          placed.add(rect);
        }
        return;
      }
      var offset = 0.0;
      var guard = 0;
      while (guard++ < all.length + 2) {
        var next = offset;
        for (final rect in rects) {
          for (final other in placed) {
            if (_intersects(rect.translate(0, offset), other)) {
              next = math.max(next, other.bottom - rect.top);
            }
          }
        }
        if (next == offset) break;
        offset = next;
      }
      var shifted = [for (final rect in rects) rect.translate(0, offset)];
      var overflow = shifted
          .map((rect) => rect.bottom)
          .fold<double>(0, math.max);
      if (overflow > MobilePlayerBounds.maxHeight) {
        final free = _firstFreeGroupTop(rects, placed);
        if (free == null) {
          throw const _NoFreeSpace();
        }
        offset = free - rects.first.top;
        shifted = [for (final rect in rects) rect.translate(0, offset)];
      }
      for (var i = 0; i < ids.length; i++) {
        if (offset != 0) changed[ids[i]] = frames[ids[i]]!.rect.top + offset;
        placed.add(shifted[i]);
      }
    }

    try {
      // Fixed elements занимают свои места первыми.
      final fixedGroups = <List<MobilePlayerElementId>>[];
      final rest = <List<MobilePlayerElementId>>[];
      for (final id in fixedIds) {
        if (grouped.contains(id)) continue;
        fixedGroups.add([id]);
        grouped.add(id);
      }
      for (final group in groups) {
        if (group.any(fixedIds.contains)) {
          if (canonical != null &&
              group.contains(MobilePlayerElementId.repeat)) {
            fixedGroups.add(group);
          } else {
            for (final id in group) {
              if (fixedIds.contains(id)) fixedGroups.add([id]);
            }
            rest.add(group.where((id) => !fixedIds.contains(id)).toList());
          }
        } else {
          rest.add(group);
        }
      }
      for (final group in fixedGroups) {
        placeGroup(group);
        processed.addAll(group);
      }
      for (final id in all) {
        if (!grouped.contains(id) && !fixedIds.contains(id)) rest.add([id]);
      }
      rest.sort((a, b) {
        final topA = a.map((id) => frames[id]!.rect.top).reduce(math.min);
        final topB = b.map((id) => frames[id]!.rect.top).reduce(math.min);
        return topA.compareTo(topB);
      });
      for (final group in rest) {
        if (group.isEmpty) continue;
        placeGroup(group);
        processed.addAll(group);
      }
    } on _NoFreeSpace {
      return null;
    }

    if (changed.isEmpty) return layout;
    final elements = Map<MobilePlayerElementId, PlayerElementPlacement>.of(
      layout.elements,
    );
    for (final entry in changed.entries) {
      final placement = elements[entry.key]!;
      elements[entry.key] = placement.copyWith(y: entry.value);
    }
    return MobilePlayerLayout(
      template: layout.template,
      elements: Map.unmodifiable(elements),
      version: layout.version,
      independentActions: layout.independentActions,
      zones: layout.zones,
    );
  }

  static double? _firstFreeGroupTop(List<Rect> rects, List<Rect> placed) {
    final maxTop = rects
        .map((rect) => MobilePlayerBounds.maxHeight - rect.height)
        .reduce(math.min);
    for (var top = 0.0; top <= maxTop; top += 1) {
      final offset = top - rects.first.top;
      final shifted = [for (final rect in rects) rect.translate(0, offset)];
      if (!shifted.any(
        (rect) => placed.any((other) => _intersects(rect, other)),
      )) {
        return top;
      }
    }
    return null;
  }

  static const _transport = [
    MobilePlayerElementId.previous,
    MobilePlayerElementId.playPause,
    MobilePlayerElementId.next,
  ];

  static Map<MobilePlayerElementId, PlayerElementFrame> _placeFrames(
    MobilePlayerLayout layout, {
    required double contentWidth,
    required double artworkSize,
    required Map<MobilePlayerElementId, double> textHeights,
    required bool measureTexts,
    required bool resolveCollisions,
    required bool includeHidden,
  }) {
    final visible =
        MobilePlayerElementId.values.where((id) {
          return id != MobilePlayerElementId.marker &&
              (id != MobilePlayerElementId.lyricsPanel || layout[id].visible) &&
              (!extraActionElementIds.contains(id) || layout[id].visible) &&
              (layout[id].visible || includeHidden);
        }).toList()..sort((a, b) {
          final byY = layout[a].y.compareTo(layout[b].y);
          if (byY != 0) return byY;
          final byX = layout[a].x.compareTo(layout[b].x);
          return byX != 0 ? byX : a.index.compareTo(b.index);
        });

    final remaining = visible.toSet();
    final frames = <MobilePlayerElementId, PlayerElementFrame>{};
    final placed = <Rect>[];
    final canonical = canonicalBottomRow(layout, contentWidth);
    final grouped = resolveCollisions
        ? _placementGroups(layout, canonical)
        : const <List<MobilePlayerElementId>>[];

    Rect rectFor(MobilePlayerElementId id, {double? artworkOverride}) {
      final placement = layout[id];
      final spec = specFor(id);
      // The stock transport row can be scaled down before the editor measures it.
      // Keep that measured size when the editor switches to the free layout.
      final stockNavigation =
          layout.usesStockNavigation(id) &&
          placement.w >= spec.minWidth / MobilePlayerBounds.referenceWidth;
      final minWidth = stockNavigation ? 1.0 : spec.minWidth;
      final minHeight = stockNavigation ? 1.0 : spec.minHeight;
      final slotWidth = math.max(placement.w * contentWidth, minWidth);
      final left = (placement.x * contentWidth)
          .clamp(0.0, math.max(0.0, contentWidth - slotWidth))
          .toDouble();
      if (id == MobilePlayerElementId.artwork) {
        final side = artworkOverride ?? artworkSize;
        return Rect.fromLTWH(
          left + (slotWidth - side) / 2,
          placement.y,
          side,
          side,
        );
      }
      if (canonical != null) {
        switch (id) {
          case MobilePlayerElementId.repeat:
            return canonical.repeat;
          case MobilePlayerElementId.lyrics:
            return canonical.lyrics;
          case MobilePlayerElementId.queue:
            return canonical.queue;
          case MobilePlayerElementId.more:
            final more = canonical.more;
            if (more != null) return more;
          default:
            break;
        }
      }
      final height = switch (spec.kind) {
        MobilePlayerElementKind.title ||
        MobilePlayerElementKind.artist ||
        MobilePlayerElementKind.time
            when measureTexts && placement.autoHeight =>
          (textHeights[id] ?? 0).clamp(
            spec.minHeight,
            MobilePlayerBounds.maxHeight,
          ),
        _ => placement.h.clamp(minHeight, MobilePlayerBounds.maxHeight),
      };
      return Rect.fromLTWH(left, placement.y, slotWidth, height.toDouble());
    }

    for (final id in visible) {
      if (!remaining.contains(id)) continue;
      final group = grouped.firstWhere(
        (members) => members.contains(id),
        orElse: () => [id],
      );
      remaining.removeAll(group);
      final rects = {for (final member in group) member: rectFor(member)};
      var offset = 0.0;
      if (resolveCollisions && layout[id].visible) {
        while (true) {
          var clearOffset = offset;
          for (final rect in rects.values) {
            for (final other in placed) {
              if (_intersects(rect.translate(0, offset), other)) {
                clearOffset = math.max(clearOffset, other.bottom - rect.top);
              }
            }
          }
          if (clearOffset == offset) break;
          offset = clearOffset;
        }
      }
      for (final entry in rects.entries) {
        final rect = entry.value.translate(0, offset);
        frames[entry.key] = PlayerElementFrame(
          rect: rect,
          rows: (rect.height / MobilePlayerBounds.gridStep).ceil(),
        );
        if (layout[entry.key].visible) placed.add(rect);
      }
    }
    return frames;
  }

  /// Группирует элементы, которые пользователь выровнял как единый блок
  /// (транспорт или нижний ряд), чтобы солвер не разъезжался при
  /// увеличении обложки. Группа должна быть видимой и не перекрываться
  /// по горизонтали.
  static List<List<MobilePlayerElementId>> _placementGroups(
    MobilePlayerLayout layout,
    CanonicalBottomRow? canonical,
  ) {
    final groups = <List<MobilePlayerElementId>>[];

    final transport = _transport;
    if (transport.every((id) => layout[id].visible)) {
      final previous = layout[MobilePlayerElementId.previous];
      final play = layout[MobilePlayerElementId.playPause];
      final next = layout[MobilePlayerElementId.next];
      final horizontalRow =
          _same(previous.y, play.y) &&
          _same(play.y, next.y) &&
          _noOverlap(layout, transport);
      final mosaicColumn =
          _same(play.y, previous.y) &&
          _same(play.bottom, next.bottom) &&
          previous.bottom < next.y &&
          _same(previous.x, next.x) &&
          _same(previous.w, next.w) &&
          (play.x >= previous.right || play.right <= previous.x);
      if (horizontalRow || mosaicColumn) groups.add(transport);
    }

    if (canonical != null) {
      groups.add([
        MobilePlayerElementId.repeat,
        MobilePlayerElementId.lyrics,
        MobilePlayerElementId.queue,
        if (canonical.includesMore) MobilePlayerElementId.more,
      ]);
      return groups;
    }
    if (layout.independentActions) return groups;
    final actions = playerBottomActionIds
        .where((id) => layout[id].visible)
        .toList();
    if (actions.length > 1 &&
        actions.every((id) => _same(layout[id].y, layout[actions.first].y)) &&
        _noOverlap(layout, actions)) {
      groups.add(actions);
    }
    return groups;
  }

  static bool _noOverlap(
    MobilePlayerLayout layout,
    List<MobilePlayerElementId> ids,
  ) {
    for (var i = 0; i < ids.length; i++) {
      for (var j = i + 1; j < ids.length; j++) {
        final a = layout[ids[i]];
        final b = layout[ids[j]];
        if (a.x < b.right &&
            b.x < a.right &&
            a.y < b.bottom &&
            b.y < a.bottom) {
          return false;
        }
      }
    }
    return true;
  }

  static bool _same(double a, double b) => (a - b).abs() < 0.5;

  /// Поднимает элементы ниже обложки на разницу между сохранённой и
  /// фактической высотой. Применяется только при уменьшении обложки.
  static MobilePlayerLayout _shiftBelowArtwork(
    MobilePlayerLayout layout, {
    required PlayerElementPlacement artworkPlacement,
    required double oldArtworkHeight,
    required double newArtworkHeight,
  }) {
    final delta = oldArtworkHeight - newArtworkHeight;
    if (delta <= 0.01) return layout;
    final artBottom = artworkPlacement.y + oldArtworkHeight;
    final elements = <MobilePlayerElementId, PlayerElementPlacement>{};
    for (final id in MobilePlayerElementId.values) {
      final placement = layout[id];
      if (id != MobilePlayerElementId.artwork && placement.y >= artBottom) {
        elements[id] = placement.copyWith(y: math.max(0, placement.y - delta));
      } else {
        elements[id] = placement;
      }
    }
    return MobilePlayerLayout(
      template: layout.template,
      elements: Map.unmodifiable(elements),
      version: layout.version,
      independentActions: layout.independentActions,
      zones: layout.zones,
    );
  }

  static bool _intersects(Rect a, Rect b) {
    const epsilon = 0.5;
    return a.left < b.right - epsilon &&
        b.left < a.right - epsilon &&
        a.top < b.bottom - epsilon &&
        b.top < a.bottom - epsilon;
  }
}

class _NoFreeSpace implements Exception {
  const _NoFreeSpace();
}

/// Измеряет высоту текста элемента тем же стилем, что и рендер, с
/// учётом системного масштаба шрифта. Нужна до раскладки, чтобы
/// разрешить конфликты и не дать строкам наехать друг на друга.
double measurePlayerTextHeight({
  required String text,
  required TextStyle style,
  required double maxWidth,
  required TextScaler textScaler,
  int? maxLines,
}) {
  final painter = TextPainter(
    text: TextSpan(text: text.isEmpty ? ' ' : text, style: style),
    textDirection: TextDirection.ltr,
    textScaler: textScaler,
    maxLines: maxLines ?? 1,
    ellipsis: maxLines == null ? null : '…',
  )..layout(maxWidth: maxWidth <= 0 ? 1 : maxWidth);
  final height = painter.height;
  painter.dispose();
  return height;
}
