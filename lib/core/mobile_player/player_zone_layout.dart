// lib/core/mobile_player/player_zone_layout.dart
//
// Сцена мобильного плеера из пяти зон.
//
// Редактор не двигает отдельные элементы: пользователь меняет порядок зон и
// пресет каждой зоны, а композер пересчитывает из этого обычную
// v2-раскладку. Композер — единственный источник правды: и сохранённая
// раскладка, и рамки выделения в редакторе считаются здесь, поэтому рамка не
// может разойтись с рендером.
//
// Модуль не знает о виджетах: высота текста приходит из UI готовым числом.

import 'dart:math' as math;
import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart';

import 'player_layout.dart';

/// Зона сцены. Порядок в enum — порядок по умолчанию.
enum PlayerZone {
  artwork('artwork'),
  data('data'),
  controls('controls'),
  slider('slider'),
  bottom('bottom');

  const PlayerZone(this.id);

  /// Стабильный идентификатор в JSON.
  final String id;

  static PlayerZone? fromId(String id) {
    for (final value in values) {
      if (value.id == id) return value;
    }
    return null;
  }
}

/// Оформление одного элемента внутри пресета зоны. Геометрию задаёт
/// композер, поэтому здесь только то, что выбирает пресет.
@immutable
class ZoneElementStyle {
  const ZoneElementStyle(
    this.variant, {
    this.align,
    this.overflow,
    this.timeMode,
    this.autoHeight = true,
  });

  final String variant;
  final String? align;
  final String? overflow;
  final String? timeMode;
  final bool autoHeight;
}

/// Набор оформления всех элементов зоны для одного пресета.
@immutable
class PlayerZonePreset {
  const PlayerZonePreset(this.styles);

  final Map<MobilePlayerElementId, ZoneElementStyle> styles;
}

/// Состав зоны и её пресеты.
@immutable
class PlayerZoneSpec {
  const PlayerZoneSpec({
    required this.zone,
    required this.elements,
    required this.presets,
    this.fixedHeight,
  });

  final PlayerZone zone;
  final List<MobilePlayerElementId> elements;
  final List<PlayerZonePreset> presets;

  /// Фиксированная высота зоны; `null` — высота считается (обложка, данные).
  final double? fixedHeight;

  int get presetCount => presets.length;

  PlayerZonePreset preset(int index) =>
      presets[index.clamp(0, presets.length - 1)];
}

/// Порядок зон и пресет каждой зоны. Хранится внутри раскладки в поле
/// `zones`; для обычной сцены в порядке пять зон, для сцены текста — четыре.
@immutable
class PlayerZoneState {
  const PlayerZoneState({required this.order, required this.preset});

  final List<PlayerZone> order;
  final Map<PlayerZone, int> preset;

  static const List<PlayerZone> normalOrder = [
    PlayerZone.artwork,
    PlayerZone.data,
    PlayerZone.controls,
    PlayerZone.slider,
    PlayerZone.bottom,
  ];

  static const List<PlayerZone> lyricsOrder = [
    PlayerZone.data,
    PlayerZone.controls,
    PlayerZone.slider,
    PlayerZone.bottom,
  ];

  static PlayerZoneState defaults({required bool lyrics}) {
    final order = lyrics ? lyricsOrder : normalOrder;
    return PlayerZoneState(
      order: List<PlayerZone>.unmodifiable(order),
      preset: Map<PlayerZone, int>.unmodifiable({
        for (final zone in order) zone: 0,
      }),
    );
  }

  PlayerZoneState withOrder(List<PlayerZone> next) =>
      PlayerZoneState(order: List.unmodifiable(next), preset: preset);

  PlayerZoneState withPreset(PlayerZone zone, int value) =>
      PlayerZoneState(order: order, preset: {...preset, zone: value});

  /// Зоны, которые у обычной и lyrics-сцены общие: их оформление выбирает
  /// пользователь один раз — в обычной сцене.
  static const Set<PlayerZone> sharedZones = {
    PlayerZone.controls,
    PlayerZone.slider,
    PlayerZone.bottom,
  };

  /// Копирует пресеты общих зон ([sharedZones]) из [source], сохраняя
  /// собственные пресеты остальных зон (в lyrics — `data` с мини-обложкой).
  /// Записи, которых нет в [source], остаются прежними.
  PlayerZoneState withSharedPresetsFrom(PlayerZoneState source) =>
      PlayerZoneState(
        order: order,
        preset: Map.unmodifiable({
          for (final zone in order)
            zone: sharedZones.contains(zone) && source.preset.containsKey(zone)
                ? source.preset[zone]!
                : (preset[zone] ?? 0),
        }),
      );

  /// Убирает зону из сцены. Её элементы композер пометит скрытыми, поэтому
  /// сцена может содержать только часть зон.
  PlayerZoneState without(PlayerZone zone) => PlayerZoneState(
    order: List.unmodifiable(order.where((value) => value != zone)),
    preset: Map.unmodifiable({
      for (final entry in preset.entries)
        if (entry.key != zone) entry.key: entry.value,
    }),
  );

  /// Добавляет зону в конец сцены с пресетом 0.
  PlayerZoneState withZone(PlayerZone zone) => PlayerZoneState(
    order: List.unmodifiable([...order.where((value) => value != zone), zone]),
    preset: Map.unmodifiable({...preset, zone: preset[zone] ?? 0}),
  );

  /// Приводит порядок к каноническому набору: убирает неизвестные и
  /// повторные зоны. При `fillMissing` недостающие зоны дописываются в
  /// конце (старые записи), иначе набор сохраняется как есть — так редактор
  /// хранит удалённые пользователем зоны. Пресеты зажимаются в диапазон
  /// существующих.
  PlayerZoneState normalized({required bool lyrics, bool fillMissing = true}) {
    final canonical = lyrics ? lyricsOrder : normalOrder;
    final seen = <PlayerZone>{};
    final result = <PlayerZone>[];
    for (final zone in order) {
      if (canonical.contains(zone) && seen.add(zone)) result.add(zone);
    }
    if (fillMissing) {
      for (final zone in canonical) {
        if (seen.add(zone)) result.add(zone);
      }
    }
    return PlayerZoneState(
      order: List.unmodifiable(result),
      preset: Map.unmodifiable({
        for (final zone in result)
          zone: (preset[zone] ?? 0)
              .clamp(
                0,
                PlayerZoneComposer.specForZone(
                      zone,
                      lyrics: lyrics,
                    ).presetCount -
                    1,
              )
              .toInt(),
      }),
    );
  }

  /// Порядок выводится из геометрии старой раскладки: зоны сортируются по
  /// верхней границе объединения своих видимых элементов. Пресет — 0,
  /// поэтому старые записи открываются в привычном виде.
  static PlayerZoneState fromLayout(
    MobilePlayerLayout layout, {
    required bool lyrics,
  }) {
    final canonical = lyrics ? lyricsOrder : normalOrder;
    final tops = <PlayerZone, double>{};
    for (final zone in canonical) {
      var top = double.infinity;
      for (final id in zoneElementIds(zone, lyrics: lyrics)) {
        // Координаты маркера не используются: его место считается из
        // позиции воспроизведения, поэтому в геометрию он не входит.
        if (specFor(id).kind == MobilePlayerElementKind.marker) continue;
        final placement = layout.elements[id];
        if (placement == null || !placement.visible) continue;
        if (placement.y < top) top = placement.y;
      }
      tops[zone] = top;
    }
    final order = [...canonical]
      ..sort((a, b) {
        final byTop = tops[a]!.compareTo(tops[b]!);
        if (byTop != 0) return byTop;
        return canonical.indexOf(a).compareTo(canonical.indexOf(b));
      });
    return PlayerZoneState(
      order: List.unmodifiable(order),
      preset: Map.unmodifiable({for (final zone in order) zone: 0}),
    );
  }

  Map<String, Object?> toJson() => {
    'order': [for (final zone in order) zone.id],
    'preset': {for (final zone in order) zone.id: preset[zone] ?? 0},
  };

  /// Читает блок `zones`. Мусор и неизвестные зоны отбрасываются; порядок
  /// дополняется в [normalized] по сцене.
  static PlayerZoneState? decode(Object? raw) {
    if (raw is! Map) return null;
    final rawOrder = raw['order'];
    final order = <PlayerZone>[];
    if (rawOrder is List) {
      for (final item in rawOrder) {
        final zone = PlayerZone.fromId('$item');
        if (zone != null) order.add(zone);
      }
    }
    final rawPreset = raw['preset'];
    final preset = <PlayerZone, int>{};
    if (rawPreset is Map) {
      for (final entry in rawPreset.entries) {
        final zone = PlayerZone.fromId('${entry.key}');
        final value = entry.value;
        if (zone != null && value is num) preset[zone] = value.toInt();
      }
    }
    if (order.isEmpty && preset.isEmpty) return null;
    return PlayerZoneState(order: order, preset: preset);
  }

  @override
  bool operator ==(Object other) =>
      other is PlayerZoneState &&
      listEquals(other.order, order) &&
      mapEquals(other.preset, preset);

  @override
  int get hashCode => Object.hash(
    Object.hashAll(order),
    Object.hashAll(
      preset.entries.map((entry) => Object.hash(entry.key, entry.value)),
    ),
  );
}

/// Элементы зоны. В сцене текста мини-обложка входит в зону данных.
List<MobilePlayerElementId> zoneElementIds(
  PlayerZone zone, {
  bool lyrics = false,
}) {
  switch (zone) {
    case PlayerZone.artwork:
      return const [MobilePlayerElementId.artwork];
    case PlayerZone.data:
      return lyrics
          ? const [
              MobilePlayerElementId.artwork,
              MobilePlayerElementId.title,
              MobilePlayerElementId.artist,
            ]
          : const [MobilePlayerElementId.title, MobilePlayerElementId.artist];
    case PlayerZone.controls:
      return const [
        MobilePlayerElementId.previous,
        MobilePlayerElementId.playPause,
        MobilePlayerElementId.next,
      ];
    case PlayerZone.slider:
      return const [
        MobilePlayerElementId.track,
        MobilePlayerElementId.marker,
        MobilePlayerElementId.elapsed,
        MobilePlayerElementId.remaining,
      ];
    case PlayerZone.bottom:
      return const [
        MobilePlayerElementId.repeat,
        MobilePlayerElementId.lyrics,
        MobilePlayerElementId.queue,
        MobilePlayerElementId.more,
      ];
  }
}

/// Входные размеры сцены. Высоты текста измеряет UI тем же `TextScaler`
/// и теми же стилями, что и рендер; ядро остаётся без виджетов.
///
/// `dataHeight` — высота блока данных целиком. Если UI передал
/// `titleHeight` и `artistHeight`, композер использует их напрямую и
/// ставит артиста вплотную под заголовком, как штатный плеер. Без них
/// работает прежний запасной расчёт от `dataHeight`.
@immutable
class PlayerZoneMetrics {
  const PlayerZoneMetrics({
    required this.contentWidth,
    required this.availableHeight,
    required this.dataHeight,
    this.titleHeight,
    this.artistHeight,
    this.timeHeight,
  });

  final double contentWidth;
  final double availableHeight;
  final double dataHeight;
  final double? titleHeight;
  final double? artistHeight;
  final double? timeHeight;
}

/// Прямоугольник зоны в координатах контентной области (без внешних
/// отступов).
///
/// [rect] — рамка для редактора: контентный [content] плюс половины зазоров
/// до соседей сверху и снизу. Поэтому рамки соседних зон соприкасаются, а
/// внутренние поля выглядят одинаково у всех зон. Сам контент остаётся в
/// [content], и композер раскладывает элементы по нему — зазор между
/// содержимым зон не меняется.
@immutable
class ZoneFrame {
  const ZoneFrame({required this.zone, required this.rect, Rect? content})
    : content = content ?? rect;

  final PlayerZone zone;
  final Rect rect;
  final Rect content;
}

/// Результат композера: готовая раскладка и рамки зон.
@immutable
class PlayerZoneComposition {
  const PlayerZoneComposition({
    required this.layout,
    required this.frames,
    required this.contentWidth,
    required this.availableHeight,
    this.lyricsPanelRect,
  });

  final MobilePlayerLayout layout;
  final Map<PlayerZone, ZoneFrame> frames;
  final double contentWidth;
  final double availableHeight;
  final Rect? lyricsPanelRect;

  Rect? frameOf(PlayerZone zone) => frames[zone]?.rect;

  /// Контентный прямоугольник зоны: без половин зазоров, по нему разложены
  /// элементы.
  Rect? contentOf(PlayerZone zone) => frames[zone]?.content;

  Rect elementRect(MobilePlayerElementId id) {
    final placement = layout[id];
    return Rect.fromLTWH(
      placement.x * contentWidth,
      placement.y,
      placement.w * contentWidth,
      placement.h,
    );
  }
}

/// Геометрия и пресеты зон. Пресет 0 каждой зоны повторяет штатный плеер
/// (`_buildStockLayout` в `player_page.dart`) по вариантам и горизонтальной
/// геометрии; по вертикали сцена использует единый зазор `gapZone` вместо
/// штатных 28/16/24, поэтому совпадает не пиксель в пиксель.
abstract final class PlayerZoneComposer {
  /// Вертикальные зазоры сцены. Между всеми соседними зонами один и тот же
  /// `gapZone` — и в обычной, и в lyrics-сцене: сумма зазоров не зависит от
  /// порядка, а переключение плеер ↔ lyrics не сдвигает элементы из-за
  /// другой сетки. Зазор панели текста до первой зоны — тоже `gapZone`.
  /// Рамка зоны (`ZoneFrame.rect`) включает половину зазора с каждой стороны,
  /// поэтому рамки соприкасаются, а сам зазор остаётся между содержимым зон.
  static const double gapZone = 24;

  /// Внешние отступы сцены, как `PlayerContent.contentInsets`: сверху 8,
  /// снизу 28 плюс системная вставка. По бокам — `contentPadding` (24).
  static const double sceneTopInset = 8;
  static const double sceneBottomInset = 28;

  static const double artworkMin = 64;
  static const double artworkMax = 420;
  static const double dataTwoLinesMin = 64;
  static const double controlsHeight = 64;
  static const double bottomHeight = 64;
  static const double lyricsDataHeight = 64;
  static const double lyricsPanelMin = 112;

  /// Запасные высоты текста, пока UI не передал измеренные значения.
  static const double titleHeightDefault = 32;
  static const double titleTwoLinesHeight = 40;
  static const double artistHeightDefault = 24;
  static const double timeHeightDefault = 17;

  /// Внутренняя геометрия полосы прогресса штатного плеера:
  /// padding сверху 30, дорожка 14, зазор 20, строка времени.
  static const double sliderTopPadding = 30;
  static const double sliderTrackHeight = 14;
  static const double sliderTrackGap = 20;
  static const double sliderTimeInset = 12;

  /// Высота слота дорожки: `specFor(track).minHeight`. Солвер не даёт
  /// дорожке быть ниже, поэтому центр рисуется посередине слота.
  static const double sliderTrackSlotHeight = 48;

  /// Минимальная высота строки времени в солвере.
  static const double sliderTimeMin = 16;

  /// Транспортная строка штатного плеера: кнопки 56/170/56, зазоры 10,
  /// внешние поля 5. На узкой колонке строка сжимается целиком.
  static const double transportEdge = 5;
  static const double transportSide = 56;
  static const double transportPlay = 170;
  static const double transportGap = 10;
  static const double transportBaseWidth = 312;

  /// Транспортная зона собрана штатным рядом `PlayerControls`:
  /// кнопки 56/170/56, зазоры 10, внешние поля 5. Такой ряд рисуется
  /// штатными поверхностями и в пользовательской раскладке, иначе круги
  /// 56×56 и иконка 23 px расходились бы с живым плеером.
  ///
  /// Проверяются пропорции ряда, а не абсолютные dp: в JSON хранятся доли
  /// ширины колонки, а штатный ряд на широкой колонке остаётся 312 dp и
  /// центрируется, поэтому доли зависят от ширины. Пропорции же одинаковы
  /// при любой ширине, включая поворот экрана.
  static bool usesStockTransport(MobilePlayerLayout layout) {
    final previous = layout[MobilePlayerElementId.previous];
    final play = layout[MobilePlayerElementId.playPause];
    final next = layout[MobilePlayerElementId.next];
    if (!previous.visible || !play.visible || !next.visible) return false;
    if (previous.variant != PlayerElementVariants.navDarkCircle ||
        next.variant != PlayerElementVariants.navDarkCircle ||
        play.variant != PlayerElementVariants.playCapsule) {
      return false;
    }
    final side = previous.w;
    if (side <= 0 || next.w <= 0) return false;
    bool near(double value, double expected) =>
        (value - expected).abs() <= 0.002;
    final gapLeft = play.x - previous.x - previous.w;
    final gapRight = next.x - play.x - play.w;
    return near(previous.w, next.w) &&
        near(play.w / side, transportPlay / transportSide) &&
        near(gapLeft / side, transportGap / transportSide) &&
        near(gapRight / side, transportGap / transportSide) &&
        (previous.y - play.y).abs() <= 0.01 &&
        (play.y - next.y).abs() <= 0.01;
  }

  static const int presetCount = 3;

  /// Сколько пресетов реально есть у зоны в текущей сцене.
  static int presetCountFor(PlayerZone zone, {required bool lyrics}) =>
      specForZone(zone, lyrics: lyrics).presetCount;

  static const PlayerZoneSpec _artworkSpec = PlayerZoneSpec(
    zone: PlayerZone.artwork,
    elements: [MobilePlayerElementId.artwork],
    presets: [
      PlayerZonePreset({
        MobilePlayerElementId.artwork: ZoneElementStyle(
          PlayerElementVariants.artworkCard,
        ),
      }),
      PlayerZonePreset({
        MobilePlayerElementId.artwork: ZoneElementStyle(
          PlayerElementVariants.artworkSquare,
        ),
      }),
      PlayerZonePreset({
        MobilePlayerElementId.artwork: ZoneElementStyle(
          PlayerElementVariants.artworkCircle,
        ),
      }),
    ],
  );

  static const PlayerZoneSpec _dataSpec = PlayerZoneSpec(
    zone: PlayerZone.data,
    elements: [MobilePlayerElementId.title, MobilePlayerElementId.artist],
    presets: [
      PlayerZonePreset({
        MobilePlayerElementId.title: ZoneElementStyle(
          PlayerElementVariants.titleLargeCenter,
          align: PlayerElementVariants.alignCenter,
          overflow: PlayerElementVariants.overflowScroll,
        ),
        MobilePlayerElementId.artist: ZoneElementStyle(
          PlayerElementVariants.artistCenter,
          align: PlayerElementVariants.alignCenter,
        ),
      }),
      PlayerZonePreset({
        MobilePlayerElementId.title: ZoneElementStyle(
          PlayerElementVariants.titleCompactLeft,
          align: PlayerElementVariants.alignLeft,
          overflow: PlayerElementVariants.overflowEllipsis,
        ),
        MobilePlayerElementId.artist: ZoneElementStyle(
          PlayerElementVariants.artistCompactLeft,
          align: PlayerElementVariants.alignLeft,
        ),
      }),
      PlayerZonePreset({
        MobilePlayerElementId.title: ZoneElementStyle(
          PlayerElementVariants.titleTwoLines,
          align: PlayerElementVariants.alignLeft,
          overflow: PlayerElementVariants.overflowEllipsis,
        ),
        MobilePlayerElementId.artist: ZoneElementStyle(
          PlayerElementVariants.artistSecondary,
          align: PlayerElementVariants.alignLeft,
        ),
      }),
    ],
  );

  static const PlayerZoneSpec _dataLyricsSpec = PlayerZoneSpec(
    zone: PlayerZone.data,
    elements: [
      MobilePlayerElementId.artwork,
      MobilePlayerElementId.title,
      MobilePlayerElementId.artist,
    ],
    fixedHeight: lyricsDataHeight,
    presets: [
      PlayerZonePreset({
        MobilePlayerElementId.artwork: ZoneElementStyle(
          PlayerElementVariants.artworkCard,
        ),
        MobilePlayerElementId.title: ZoneElementStyle(
          PlayerElementVariants.titleCompactLeft,
          align: PlayerElementVariants.alignLeft,
          overflow: PlayerElementVariants.overflowEllipsis,
        ),
        MobilePlayerElementId.artist: ZoneElementStyle(
          PlayerElementVariants.artistCompactLeft,
          align: PlayerElementVariants.alignLeft,
        ),
      }),
      PlayerZonePreset({
        MobilePlayerElementId.artwork: ZoneElementStyle(
          PlayerElementVariants.artworkCard,
        ),
        MobilePlayerElementId.title: ZoneElementStyle(
          PlayerElementVariants.titleTwoLines,
          align: PlayerElementVariants.alignLeft,
          overflow: PlayerElementVariants.overflowEllipsis,
        ),
        MobilePlayerElementId.artist: ZoneElementStyle(
          PlayerElementVariants.artistSecondary,
          align: PlayerElementVariants.alignLeft,
        ),
      }),
      PlayerZonePreset({
        MobilePlayerElementId.artwork: ZoneElementStyle(
          PlayerElementVariants.artworkCircle,
        ),
        MobilePlayerElementId.title: ZoneElementStyle(
          PlayerElementVariants.titleBadge,
          align: PlayerElementVariants.alignLeft,
          overflow: PlayerElementVariants.overflowEllipsis,
        ),
        MobilePlayerElementId.artist: ZoneElementStyle(
          PlayerElementVariants.artistSecondary,
          align: PlayerElementVariants.alignLeft,
        ),
      }),
    ],
  );

  static const PlayerZoneSpec _controlsSpec = PlayerZoneSpec(
    zone: PlayerZone.controls,
    elements: [
      MobilePlayerElementId.previous,
      MobilePlayerElementId.playPause,
      MobilePlayerElementId.next,
    ],
    fixedHeight: controlsHeight,
    presets: [
      PlayerZonePreset({
        MobilePlayerElementId.previous: ZoneElementStyle(
          PlayerElementVariants.navDarkCircle,
        ),
        MobilePlayerElementId.playPause: ZoneElementStyle(
          PlayerElementVariants.playCapsule,
        ),
        MobilePlayerElementId.next: ZoneElementStyle(
          PlayerElementVariants.navDarkCircle,
        ),
      }),
      PlayerZonePreset({
        MobilePlayerElementId.previous: ZoneElementStyle(
          PlayerElementVariants.navAccentSquare,
        ),
        MobilePlayerElementId.playPause: ZoneElementStyle(
          PlayerElementVariants.playAccentSquare,
        ),
        MobilePlayerElementId.next: ZoneElementStyle(
          PlayerElementVariants.navAccentSquare,
        ),
      }),
      PlayerZonePreset({
        MobilePlayerElementId.previous: ZoneElementStyle(
          PlayerElementVariants.navArrowBare,
        ),
        MobilePlayerElementId.playPause: ZoneElementStyle(
          PlayerElementVariants.playBare,
        ),
        MobilePlayerElementId.next: ZoneElementStyle(
          PlayerElementVariants.navArrowBare,
        ),
      }),
    ],
  );

  static const PlayerZoneSpec _sliderSpec = PlayerZoneSpec(
    zone: PlayerZone.slider,
    elements: [
      MobilePlayerElementId.track,
      MobilePlayerElementId.marker,
      MobilePlayerElementId.elapsed,
      MobilePlayerElementId.remaining,
    ],
    fixedHeight:
        sliderTopPadding +
        sliderTrackHeight +
        sliderTrackGap +
        timeHeightDefault,
    presets: [
      PlayerZonePreset({
        MobilePlayerElementId.track: ZoneElementStyle(
          PlayerElementVariants.trackSplitBar,
        ),
        MobilePlayerElementId.marker: ZoneElementStyle(
          PlayerElementVariants.markerBar,
        ),
        MobilePlayerElementId.elapsed: ZoneElementStyle(
          PlayerElementVariants.timeCompact,
          align: PlayerElementVariants.alignLeft,
        ),
        MobilePlayerElementId.remaining: ZoneElementStyle(
          PlayerElementVariants.timeDuration,
          align: PlayerElementVariants.alignRight,
          timeMode: PlayerElementVariants.timeDuration,
        ),
      }),
      PlayerZonePreset({
        MobilePlayerElementId.track: ZoneElementStyle(
          PlayerElementVariants.trackThinLine,
        ),
        MobilePlayerElementId.marker: ZoneElementStyle(
          PlayerElementVariants.markerDot,
        ),
        MobilePlayerElementId.elapsed: ZoneElementStyle(
          PlayerElementVariants.timeCompact,
          align: PlayerElementVariants.alignLeft,
        ),
        MobilePlayerElementId.remaining: ZoneElementStyle(
          PlayerElementVariants.timeDuration,
          align: PlayerElementVariants.alignRight,
          timeMode: PlayerElementVariants.timeDuration,
        ),
      }),
      PlayerZonePreset({
        MobilePlayerElementId.track: ZoneElementStyle(
          PlayerElementVariants.trackFilledCapsule,
        ),
        MobilePlayerElementId.marker: ZoneElementStyle(
          PlayerElementVariants.markerCapsule,
        ),
        MobilePlayerElementId.elapsed: ZoneElementStyle(
          PlayerElementVariants.timePill,
          align: PlayerElementVariants.alignLeft,
        ),
        MobilePlayerElementId.remaining: ZoneElementStyle(
          PlayerElementVariants.timePill,
          align: PlayerElementVariants.alignRight,
          timeMode: PlayerElementVariants.timeDuration,
        ),
      }),
    ],
  );

  static const PlayerZoneSpec _bottomSpec = PlayerZoneSpec(
    zone: PlayerZone.bottom,
    elements: [
      MobilePlayerElementId.repeat,
      MobilePlayerElementId.lyrics,
      MobilePlayerElementId.queue,
      MobilePlayerElementId.more,
    ],
    fixedHeight: bottomHeight,
    presets: [
      PlayerZonePreset({
        MobilePlayerElementId.repeat: ZoneElementStyle(
          PlayerElementVariants.repeatOutlineSquare,
        ),
        MobilePlayerElementId.lyrics: ZoneElementStyle(
          PlayerElementVariants.lyricsOutline,
        ),
        MobilePlayerElementId.queue: ZoneElementStyle(
          PlayerElementVariants.queueWidePill,
        ),
        MobilePlayerElementId.more: ZoneElementStyle(
          PlayerElementVariants.moreCircleDots,
        ),
      }),
      PlayerZonePreset({
        MobilePlayerElementId.repeat: ZoneElementStyle(
          PlayerElementVariants.repeatCircle,
        ),
        MobilePlayerElementId.lyrics: ZoneElementStyle(
          PlayerElementVariants.lyricsQuotesCircle,
        ),
        MobilePlayerElementId.queue: ZoneElementStyle(
          PlayerElementVariants.queueCompactCircle,
        ),
        MobilePlayerElementId.more: ZoneElementStyle(
          PlayerElementVariants.moreCircleDots,
        ),
      }),
      PlayerZonePreset({
        MobilePlayerElementId.repeat: ZoneElementStyle(
          PlayerElementVariants.controlIconOnly,
        ),
        MobilePlayerElementId.lyrics: ZoneElementStyle(
          PlayerElementVariants.controlIconOnly,
        ),
        MobilePlayerElementId.queue: ZoneElementStyle(
          PlayerElementVariants.controlIconOnly,
        ),
        MobilePlayerElementId.more: ZoneElementStyle(
          PlayerElementVariants.controlIconOnly,
        ),
      }),
    ],
  );

  static PlayerZoneSpec specForZone(PlayerZone zone, {required bool lyrics}) {
    switch (zone) {
      case PlayerZone.artwork:
        return _artworkSpec;
      case PlayerZone.data:
        return lyrics ? _dataLyricsSpec : _dataSpec;
      case PlayerZone.controls:
        return _controlsSpec;
      case PlayerZone.slider:
        return _sliderSpec;
      case PlayerZone.bottom:
        return _bottomSpec;
    }
  }

  /// Пресет 0 при порядке по умолчанию повторяет штатный плеер
  /// (`_buildStockLayout` в `player_page.dart`) по вариантам и горизонтальной
  /// геометрии. Вертикальные зазоры в сцене равномерные (`gapZone`), поэтому
  /// `y` зон после `data` отличаются от штатных.
  ///
  /// [visibility] переносит в собранную раскладку скрытые элементы исходного
  /// конфига: редактор не умеет скрывать зоны, но не должен терять прежний
  /// выбор пользователя.
  static PlayerZoneComposition compose(
    PlayerZoneState state,
    PlayerZoneMetrics metrics, {
    bool lyrics = false,
    Map<MobilePlayerElementId, bool> visibility = const {},
  }) {
    final normalized = state.normalized(lyrics: lyrics, fillMissing: false);
    final contentWidth = metrics.contentWidth <= 0 ? 1.0 : metrics.contentWidth;
    final available = math.max(0.0, metrics.availableHeight);
    final order = normalized.order;

    final dataPreset = normalized.preset[PlayerZone.data] ?? 0;
    final twoLines =
        specForZone(
          PlayerZone.data,
          lyrics: lyrics,
        ).preset(dataPreset).styles[MobilePlayerElementId.title]?.variant ==
        PlayerElementVariants.titleTwoLines;
    final titleHeight = lyrics
        ? 0.0
        : metrics.titleHeight ??
              (twoLines ? titleTwoLinesHeight : titleHeightDefault);
    final artistHeight = lyrics
        ? 0.0
        : metrics.artistHeight ?? artistHeightDefault;
    final timeHeight = math.max(
      metrics.timeHeight ?? timeHeightDefault,
      sliderTimeMin,
    );
    final sliderZoneHeight =
        sliderTopPadding + sliderTrackHeight + sliderTrackGap + timeHeight;
    final controls = _ControlsGeometry.forWidth(contentWidth);

    var dataHeight = lyrics
        ? lyricsDataHeight
        : math.max(metrics.dataHeight, titleHeight + artistHeight);
    if (twoLines && dataHeight < dataTwoLinesMin) {
      dataHeight = dataTwoLinesMin;
    }

    // Обложка — квадрат `min(contentWidth, 420)`, как в штатном плеере.
    // При нехватке высоты редактор сжимает её до 64, чтобы сцена осталась
    // целой; в портрете это не срабатывает. Удалённая зона обложки не
    // должна оставлять пустое место.
    var artwork = !lyrics && order.contains(PlayerZone.artwork)
        ? math.min(contentWidth, artworkMax)
        : 0.0;

    double zoneHeight(PlayerZone zone) {
      switch (zone) {
        case PlayerZone.artwork:
          return artwork;
        case PlayerZone.data:
          return dataHeight;
        case PlayerZone.controls:
          return controls.height;
        case PlayerZone.slider:
          return sliderZoneHeight;
        case PlayerZone.bottom:
          return bottomHeight;
      }
    }

    // Зазор одинаков для любой пары соседей: сумма зависит только от числа
    // зон, поэтому перестановка не двигает остальные зоны и всю сцену.
    // Lyrics-сцена использует ту же сетку, что и обычная.
    const gap = gapZone;

    double gaps() => gap * math.max(0, order.length - 1);

    double fixedSum() {
      var sum = gaps();
      for (final zone in order) {
        if (zone == PlayerZone.artwork) continue;
        sum += zoneHeight(zone);
      }
      return sum;
    }

    if (!lyrics && artwork + fixedSum() > available) {
      final fits = math.max(artworkMin, available - fixedSum());
      artwork = math.min(artwork, fits);
    }

    var total = fixedSum() + artwork;

    var panelHeight = 0.0;
    if (lyrics) {
      panelHeight = math.max(lyricsPanelMin, available - total - gap);
      total += gap + panelHeight;
    }
    final startY = math.max(0.0, available - total);

    final frames = <PlayerZone, ZoneFrame>{};
    final contentRects = <PlayerZone, Rect>{};
    final elements = <MobilePlayerElementId, PlayerElementPlacement>{};
    Rect? panelRect;
    var cursor = startY;
    if (lyrics) {
      panelRect = Rect.fromLTWH(0, cursor, contentWidth, panelHeight);
      cursor += panelHeight + gap;
    }
    for (var i = 0; i < order.length; i++) {
      final zone = order[i];
      final height = zoneHeight(zone);
      final rect = Rect.fromLTWH(0, cursor, contentWidth, height);
      contentRects[zone] = rect;
      _placeZone(
        zone: zone,
        rect: rect,
        preset: normalized.preset[zone] ?? 0,
        contentWidth: contentWidth,
        lyrics: lyrics,
        titleHeight: titleHeight,
        artistHeight: artistHeight,
        timeHeight: timeHeight,
        controls: controls,
        visibility: visibility,
        out: elements,
      );
      cursor += height;
      if (i < order.length - 1) {
        cursor += gap;
      }
    }

    // Рамка зоны включает половину зазора до соседа сверху и снизу, поэтому
    // соседние рамки соприкасаются. У первой зоны соседа сверху нет (в
    // lyrics-сцене там панель, и зазор делится с ней), у последней нет снизу —
    // крайние рамки расширяются только с одной стороны, и сцена остаётся
    // ровно такой же высоты.
    for (var i = 0; i < order.length; i++) {
      final zone = order[i];
      final content = contentRects[zone]!;
      frames[zone] = ZoneFrame(
        zone: zone,
        rect: Rect.fromLTRB(
          0,
          i > 0 || lyrics ? content.top - gap / 2 : content.top,
          contentWidth,
          i < order.length - 1 ? content.bottom + gap / 2 : content.bottom,
        ),
        content: content,
      );
    }

    // Удалённые зоны остаются в раскладке скрытыми: холст и солвер читают
    // `layout[id]` для любого элемента, а отсутствующий ключ — ошибка.
    final canonical = lyrics
        ? PlayerZoneState.lyricsOrder
        : PlayerZoneState.normalOrder;
    for (final zone in canonical) {
      if (frames.containsKey(zone)) continue;
      for (final id in zoneElementIds(zone, lyrics: lyrics)) {
        elements.putIfAbsent(
          id,
          () => PlayerElementPlacement(
            variant: specFor(id).defaultVariant,
            visible: false,
          ),
        );
      }
    }

    elements[MobilePlayerElementId.lyricsPanel] = PlayerElementPlacement(
      variant: 'panel',
      // В обычной сцене панель всегда скрыта; в lyrics-сцене она видима,
      // если пользователь не спрятал её в сохранённом конфиге.
      visible:
          lyrics && (visibility[MobilePlayerElementId.lyricsPanel] ?? true),
      x: 0,
      y: panelRect?.top ?? 0,
      w: 1,
      h: panelRect?.height ?? 280,
    );

    return PlayerZoneComposition(
      layout: MobilePlayerLayout(
        template: MobilePlayerLayoutTemplate.custom,
        elements: Map.unmodifiable(elements),
        independentActions: false,
        zones: normalized,
      ),
      frames: Map.unmodifiable(frames),
      contentWidth: contentWidth,
      availableHeight: available,
      lyricsPanelRect: panelRect,
    );
  }

  static void _placeZone({
    required PlayerZone zone,
    required Rect rect,
    required int preset,
    required double contentWidth,
    required bool lyrics,
    required double titleHeight,
    required double artistHeight,
    required double timeHeight,
    required _ControlsGeometry controls,
    required Map<MobilePlayerElementId, bool> visibility,
    required Map<MobilePlayerElementId, PlayerElementPlacement> out,
  }) {
    final styles = specForZone(zone, lyrics: lyrics).preset(preset).styles;

    PlayerElementPlacement place(
      MobilePlayerElementId id, {
      required double x,
      required double y,
      required double w,
      required double h,
    }) {
      final style = styles[id]!;
      final spec = specFor(id);
      return PlayerElementPlacement(
        variant: style.variant,
        visible: visibility[id] ?? true,
        x: x,
        y: y,
        w: w,
        h: h,
        align: spec.supportsAlign ? style.align : null,
        overflow: id == MobilePlayerElementId.title ? style.overflow : null,
        timeMode: spec.supportsTimeMode ? style.timeMode : null,
        autoHeight: style.autoHeight,
      );
    }

    switch (zone) {
      case PlayerZone.artwork:
        final side = rect.height.clamp(0.0, contentWidth);
        final width = contentWidth <= 0 ? 0.0 : side / contentWidth;
        out[MobilePlayerElementId.artwork] = place(
          MobilePlayerElementId.artwork,
          x: (1 - width) / 2,
          y: rect.top,
          w: width,
          h: side,
        );
      case PlayerZone.data:
        if (lyrics) {
          out[MobilePlayerElementId.artwork] = place(
            MobilePlayerElementId.artwork,
            x: 0,
            y: rect.top,
            w: 0.21,
            h: 64,
          );
          out[MobilePlayerElementId.title] = place(
            MobilePlayerElementId.title,
            x: 0.25,
            y: rect.top + 3,
            w: 0.75,
            h: 28,
          );
          out[MobilePlayerElementId.artist] = place(
            MobilePlayerElementId.artist,
            x: 0.25,
            y: rect.top + 34,
            w: 0.75,
            h: 24,
          );
          return;
        }
        final titleStyle = styles[MobilePlayerElementId.title]!;
        final blockTitleHeight = titleHeight > 0
            ? titleHeight
            : titleStyle.variant == PlayerElementVariants.titleTwoLines
            ? titleTwoLinesHeight
            : titleHeightDefault;
        out[MobilePlayerElementId.title] = place(
          MobilePlayerElementId.title,
          x: 0,
          y: rect.top,
          w: 1,
          h: blockTitleHeight,
        );
        out[MobilePlayerElementId.artist] = place(
          MobilePlayerElementId.artist,
          x: 0,
          y: rect.top + blockTitleHeight,
          w: 1,
          h: artistHeight,
        );
      case PlayerZone.controls:
        out[MobilePlayerElementId.previous] = place(
          MobilePlayerElementId.previous,
          x: controls.previousLeft / contentWidth,
          y: rect.top,
          w: controls.previousWidth / contentWidth,
          h: rect.height,
        );
        out[MobilePlayerElementId.playPause] = place(
          MobilePlayerElementId.playPause,
          x: controls.playLeft / contentWidth,
          y: rect.top,
          w: controls.playWidth / contentWidth,
          h: rect.height,
        );
        out[MobilePlayerElementId.next] = place(
          MobilePlayerElementId.next,
          x: controls.nextLeft / contentWidth,
          y: rect.top,
          w: controls.nextWidth / contentWidth,
          h: rect.height,
        );
      case PlayerZone.slider:
        // Солвер не даёт дорожке быть ниже 48 dp и рисует её посередине
        // слота, поэтому слот поднимается так, чтобы центр совпал с
        // центром дорожки штатного плеера (`top + 30 + 7`).
        final trackY =
            rect.top +
            sliderTopPadding +
            sliderTrackHeight / 2 -
            sliderTrackSlotHeight / 2;
        out[MobilePlayerElementId.track] = place(
          MobilePlayerElementId.track,
          x: 0,
          y: trackY,
          w: 1,
          h: sliderTrackSlotHeight,
        );
        // Координаты маркера не используются: его место считается из
        // позиции воспроизведения.
        out[MobilePlayerElementId.marker] = place(
          MobilePlayerElementId.marker,
          x: 0,
          y: 0,
          w: 0.05,
          h: 24,
        );
        final timeY =
            rect.top + sliderTopPadding + sliderTrackHeight + sliderTrackGap;
        const timeWidth = 0.25;
        final timeInset = contentWidth <= 0
            ? 0.0
            : sliderTimeInset / contentWidth;
        out[MobilePlayerElementId.elapsed] = place(
          MobilePlayerElementId.elapsed,
          x: timeInset,
          y: timeY,
          w: timeWidth,
          h: timeHeight,
        );
        out[MobilePlayerElementId.remaining] = place(
          MobilePlayerElementId.remaining,
          x: 1 - timeWidth - timeInset,
          y: timeY,
          w: timeWidth,
          h: timeHeight,
        );
      case PlayerZone.bottom:
        const ids = [
          MobilePlayerElementId.repeat,
          MobilePlayerElementId.lyrics,
          MobilePlayerElementId.queue,
          MobilePlayerElementId.more,
        ];
        for (var i = 0; i < ids.length; i++) {
          out[ids[i]] = place(
            ids[i],
            x: i * 0.25,
            y: rect.top,
            w: 0.25,
            h: rect.height,
          );
        }
    }
  }
}

/// Горизонтальная геометрия транспортной строки штатного плеера в dp:
/// кнопки 56/170/56, зазоры 10, внешние поля 5. На узкой колонке строка
/// сжимается целиком, как `FittedBox(scaleDown)` в `PlayerControls`.
@immutable
class _ControlsGeometry {
  const _ControlsGeometry({
    required this.height,
    required this.previousLeft,
    required this.previousWidth,
    required this.playLeft,
    required this.playWidth,
    required this.nextLeft,
    required this.nextWidth,
  });

  factory _ControlsGeometry.forWidth(double contentWidth) {
    final scale = contentWidth <= 0
        ? 0.0
        : math.min(1.0, contentWidth / PlayerZoneComposer.transportBaseWidth);
    final rowWidth = PlayerZoneComposer.transportBaseWidth * scale;
    final left = (contentWidth - rowWidth) / 2;
    final edge = PlayerZoneComposer.transportEdge * scale;
    final side = PlayerZoneComposer.transportSide * scale;
    final gap = PlayerZoneComposer.transportGap * scale;
    final play = PlayerZoneComposer.transportPlay * scale;
    return _ControlsGeometry(
      height: PlayerZoneComposer.controlsHeight * scale,
      previousLeft: left + edge,
      previousWidth: side,
      playLeft: left + edge + side + gap,
      playWidth: play,
      nextLeft: left + edge + side + gap + play + gap,
      nextWidth: side,
    );
  }

  final double height;
  final double previousLeft;
  final double previousWidth;
  final double playLeft;
  final double playWidth;
  final double nextLeft;
  final double nextWidth;
}
