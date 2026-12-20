// lib/core/mobile_player/player_zone_layout.dart
//
// Сцена мобильного плеера из зон.
//
// Редактор меняет порядок зон, пресеты, индивидуальные стили элементов и
// размеры зон, а композер пересчитывает из этого обычную v2-раскладку.
// Композер — единственный источник правды: и сохранённая раскладка, и рамки
// выделения в редакторе считаются здесь, поэтому рамка не может разойтись
// с рендером.
//
// Модуль не знает о виджетах: высота текста приходит из UI готовым числом.

import 'dart:math' as math;
import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart';

import 'player_layout.dart';
import 'player_layout_solver.dart';

/// Зона сцены. Порядок в enum — порядок по умолчанию (обычная сцена, а
/// [lyricsPanel] — верхняя зона в lyrics-сцене).
enum PlayerZone {
  artwork('artwork'),
  data('data'),
  controls('controls'),
  slider('slider'),
  bottom('bottom'),
  lyricsPanel('lyrics_panel');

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

/// Пользовательский размер и позиция зоны. `widthFraction` — доля ширины
/// контентной области, `height` — высота в dp, `leftFraction` — левый край
/// как доля ширины контентной области (если `null` — центрируется), `top` —
/// смещение от верхнего края сцены в dp (если `null` — стопка снизу).
@immutable
class PlayerZoneSize {
  const PlayerZoneSize({
    this.widthFraction,
    this.height,
    this.leftFraction,
    this.top,
  });

  final double? widthFraction;
  final double? height;
  final double? leftFraction;
  final double? top;

  bool get isEmpty =>
      widthFraction == null &&
      height == null &&
      leftFraction == null &&
      top == null;

  PlayerZoneSize copyWith({
    double? widthFraction,
    double? height,
    double? leftFraction,
    double? top,
    bool clearWidth = false,
    bool clearHeight = false,
    bool clearLeft = false,
    bool clearTop = false,
  }) => PlayerZoneSize(
    widthFraction: clearWidth ? null : (widthFraction ?? this.widthFraction),
    height: clearHeight ? null : (height ?? this.height),
    leftFraction: clearLeft ? null : (leftFraction ?? this.leftFraction),
    top: clearTop ? null : (top ?? this.top),
  );

  Map<String, Object?> toJson() => {
    if (widthFraction != null) 'w': widthFraction,
    if (height != null) 'h': height,
    if (leftFraction != null) 'x': leftFraction,
    if (top != null) 'y': top,
  };

  static PlayerZoneSize? decode(Object? raw) {
    if (raw is! Map) return null;
    final rawW = raw['w'];
    final rawH = raw['h'];
    final rawX = raw['x'];
    final rawY = raw['y'];
    final w = rawW is num && rawW.toDouble().isFinite && rawW > 0
        ? rawW.toDouble()
        : null;
    final h = rawH is num && rawH.toDouble().isFinite && rawH > 0
        ? rawH.toDouble()
        : null;
    final x = rawX is num && rawX.toDouble().isFinite && rawX >= 0
        ? rawX.toDouble()
        : null;
    final y = rawY is num && rawY.toDouble().isFinite && rawY >= 0
        ? rawY.toDouble()
        : null;
    if (w == null && h == null && x == null && y == null) return null;
    return PlayerZoneSize(
      widthFraction: w,
      height: h,
      leftFraction: x,
      top: y,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PlayerZoneSize &&
      other.widthFraction == widthFraction &&
      other.height == height &&
      other.leftFraction == leftFraction &&
      other.top == top;

  @override
  int get hashCode => Object.hash(widthFraction, height, leftFraction, top);
}

/// Пользовательское положение и размер одного элемента внутри своей зоны.
/// `x` и `w` — доли ширины зоны (0..1), `y` и `h` — dp относительно верхнего
/// края контента зоны.
@immutable
class ZoneElementBox {
  const ZoneElementBox({this.x, this.y, this.w, this.h});

  final double? x;
  final double? y;
  final double? w;
  final double? h;

  bool get isEmpty => x == null && y == null && w == null && h == null;

  ZoneElementBox copyWith({
    double? x,
    double? y,
    double? w,
    double? h,
    bool clearX = false,
    bool clearY = false,
    bool clearW = false,
    bool clearH = false,
  }) => ZoneElementBox(
    x: clearX ? null : (x ?? this.x),
    y: clearY ? null : (y ?? this.y),
    w: clearW ? null : (w ?? this.w),
    h: clearH ? null : (h ?? this.h),
  );

  Map<String, Object?> toJson() => {
    if (x != null) 'x': x,
    if (y != null) 'y': y,
    if (w != null) 'w': w,
    if (h != null) 'h': h,
  };

  static ZoneElementBox? decode(Object? raw) {
    if (raw is! Map) return null;
    double? parse(Object? value, {bool allowZero = true}) {
      if (value is! num) return null;
      final d = value.toDouble();
      if (!d.isFinite) return null;
      if (allowZero ? d < 0 : d <= 0) return null;
      return d;
    }

    final x = parse(raw['x']);
    final y = parse(raw['y']);
    final w = parse(raw['w'], allowZero: false);
    final h = parse(raw['h'], allowZero: false);
    if (x == null && y == null && w == null && h == null) return null;
    return ZoneElementBox(x: x, y: y, w: w, h: h);
  }

  @override
  bool operator ==(Object other) =>
      other is ZoneElementBox &&
      other.x == x &&
      other.y == y &&
      other.w == w &&
      other.h == h;

  @override
  int get hashCode => Object.hash(x, y, w, h);
}

/// Ограничения размера зоны для ресайза и санитизации.
@immutable
class PlayerZoneSizeBounds {
  const PlayerZoneSizeBounds({
    required this.minWidth,
    required this.maxWidth,
    required this.minHeight,
    required this.maxHeight,
    this.square = false,
  });

  final double minWidth;
  final double maxWidth;
  final double minHeight;
  final double maxHeight;
  final bool square;
}

/// Оформление одного элемента внутри пресета или переопределения зоны.
/// Геометрию задаёт композер, поэтому здесь только параметры стиля.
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

  ZoneElementStyle copyWith({
    String? variant,
    String? align,
    String? overflow,
    String? timeMode,
    bool? autoHeight,
    bool clearAlign = false,
    bool clearOverflow = false,
    bool clearTimeMode = false,
  }) => ZoneElementStyle(
    variant ?? this.variant,
    align: clearAlign ? null : (align ?? this.align),
    overflow: clearOverflow ? null : (overflow ?? this.overflow),
    timeMode: clearTimeMode ? null : (timeMode ?? this.timeMode),
    autoHeight: autoHeight ?? this.autoHeight,
  );

  Map<String, Object?> toJson() => {
    'variant': variant,
    if (align != null) 'align': align,
    if (overflow != null) 'overflow': overflow,
    if (timeMode != null) 'timeMode': timeMode,
    if (!autoHeight) 'autoHeight': false,
  };

  static ZoneElementStyle? decode(Object? raw) {
    if (raw is! Map) return null;
    final variant = raw['variant'];
    if (variant is! String || variant.isEmpty) return null;
    final align = raw['align'];
    final overflow = raw['overflow'];
    final timeMode = raw['timeMode'];
    final autoHeight = raw['autoHeight'];
    return ZoneElementStyle(
      variant,
      align: align is String ? align : null,
      overflow: overflow is String ? overflow : null,
      timeMode: timeMode is String ? timeMode : null,
      autoHeight: autoHeight is bool ? autoHeight : true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ZoneElementStyle &&
      other.variant == variant &&
      other.align == align &&
      other.overflow == overflow &&
      other.timeMode == timeMode &&
      other.autoHeight == autoHeight;

  @override
  int get hashCode =>
      Object.hash(variant, align, overflow, timeMode, autoHeight);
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

  /// Фиксированная высота зоны; `null` — высота считается.
  final double? fixedHeight;

  int get presetCount => presets.length;

  PlayerZonePreset preset(int index) =>
      presets[index.clamp(0, presets.length - 1)];
}

/// Порядок зон, пресет, пользовательские размеры/позиции, состав элементов,
/// их рамки внутри зоны и точечные переопределения стилей. Хранится внутри
/// раскладки в поле `zones` (формат v2 остаётся совместимым со старыми
/// версиями приложения).
@immutable
class PlayerZoneState {
  const PlayerZoneState({
    required this.order,
    required this.preset,
    this.sizes = const {},
    this.overrides = const {},
    this.zoneElements = const {},
    this.elementBoxes = const {},
  });

  final List<PlayerZone> order;
  final Map<PlayerZone, int> preset;
  final Map<PlayerZone, PlayerZoneSize> sizes;
  final Map<MobilePlayerElementId, ZoneElementStyle> overrides;
  final Map<PlayerZone, List<MobilePlayerElementId>> zoneElements;
  final Map<MobilePlayerElementId, ZoneElementBox> elementBoxes;

  /// Есть ли хотя бы одна зона с явной вертикальной координатой (`top`).
  bool get hasCustomPositions => sizes.values.any((s) => s.top != null);

  static const List<PlayerZone> normalOrder = [
    PlayerZone.artwork,
    PlayerZone.data,
    PlayerZone.controls,
    PlayerZone.slider,
    PlayerZone.bottom,
  ];

  static const List<PlayerZone> lyricsOrder = [
    PlayerZone.lyricsPanel,
    PlayerZone.data,
    PlayerZone.controls,
    PlayerZone.slider,
    PlayerZone.bottom,
  ];

  /// Зоны, которые нельзя удалить со сцены.
  static bool isMandatory(PlayerZone zone, {required bool lyrics}) =>
      zone == PlayerZone.controls || (lyrics && zone == PlayerZone.lyricsPanel);

  static PlayerZoneState defaults({required bool lyrics}) {
    final order = lyrics ? lyricsOrder : normalOrder;
    return PlayerZoneState(
      order: List<PlayerZone>.unmodifiable(order),
      preset: Map<PlayerZone, int>.unmodifiable({
        for (final zone in order) zone: 0,
      }),
    );
  }

  /// Элементы, находящиеся сейчас внутри [zone] (с учётом добавленных/удалённых).
  List<MobilePlayerElementId> elementsIn(
    PlayerZone zone, {
    required bool lyrics,
  }) {
    final custom = zoneElements[zone];
    if (custom != null) return custom;
    return zoneElementIds(zone, lyrics: lyrics);
  }

  /// Все элементы, присутствующие сейчас в активных зонах сцены.
  Set<MobilePlayerElementId> appliedElements({required bool lyrics}) => {
    for (final zone in order) ...elementsIn(zone, lyrics: lyrics),
  };

  /// Все кнопки, ещё не добавленные ни в одну активную зону раскладки.
  List<MobilePlayerElementId> availableButtons({required bool lyrics}) {
    final applied = appliedElements(lyrics: lyrics);
    return [
      for (final id in playerButtonElementIds)
        if (!applied.contains(id)) id,
    ];
  }

  /// Элементы, доступные для добавления в конкретную зону.
  List<MobilePlayerElementId> availableElementsFor(
    PlayerZone zone, {
    required bool lyrics,
  }) {
    if (zone == PlayerZone.controls || zone == PlayerZone.bottom) {
      return availableButtons(lyrics: lyrics);
    }
    final active = elementsIn(zone, lyrics: lyrics).toSet();
    return [
      for (final id in zoneElementIds(zone, lyrics: lyrics))
        if (!active.contains(id)) id,
    ];
  }

  PlayerZoneState cleared() => const PlayerZoneState(order: [], preset: {});

  PlayerZoneState withOrder(List<PlayerZone> next) => PlayerZoneState(
    order: List.unmodifiable(next),
    preset: preset,
    sizes: sizes,
    overrides: overrides,
    zoneElements: zoneElements,
    elementBoxes: elementBoxes,
  );

  /// Переключает пресет зоны и сбрасывает поэлементные переопределения этой
  /// зоны (размеры, состав и позиции элементов сохраняются).
  PlayerZoneState withPreset(
    PlayerZone zone,
    int value, {
    bool lyrics = false,
  }) {
    final zoneIds = elementsIn(zone, lyrics: lyrics);
    return PlayerZoneState(
      order: order,
      preset: Map.unmodifiable({...preset, zone: value}),
      sizes: sizes,
      overrides: Map.unmodifiable({
        for (final entry in overrides.entries)
          if (!zoneIds.contains(entry.key)) entry.key: entry.value,
      }),
      zoneElements: zoneElements,
      elementBoxes: elementBoxes,
    );
  }

  PlayerZoneState withElementStyle(
    MobilePlayerElementId id,
    ZoneElementStyle style,
  ) => PlayerZoneState(
    order: order,
    preset: preset,
    sizes: sizes,
    overrides: Map.unmodifiable({...overrides, id: style}),
    zoneElements: zoneElements,
    elementBoxes: elementBoxes,
  );

  PlayerZoneState withElementStyles(
    Map<MobilePlayerElementId, ZoneElementStyle> styles,
  ) => PlayerZoneState(
    order: order,
    preset: preset,
    sizes: sizes,
    overrides: Map.unmodifiable({...overrides, ...styles}),
    zoneElements: zoneElements,
    elementBoxes: elementBoxes,
  );

  PlayerZoneState withSize(PlayerZone zone, PlayerZoneSize? size) {
    final next = Map<PlayerZone, PlayerZoneSize>.of(sizes);
    if (size == null || size.isEmpty) {
      next.remove(zone);
    } else {
      next[zone] = size;
    }
    return PlayerZoneState(
      order: order,
      preset: preset,
      sizes: Map.unmodifiable(next),
      overrides: overrides,
      zoneElements: zoneElements,
      elementBoxes: elementBoxes,
    );
  }

  PlayerZoneState withSizes(Map<PlayerZone, PlayerZoneSize?> updates) {
    final next = Map<PlayerZone, PlayerZoneSize>.of(sizes);
    for (final entry in updates.entries) {
      final value = entry.value;
      if (value == null || value.isEmpty) {
        next.remove(entry.key);
      } else {
        next[entry.key] = value;
      }
    }
    return PlayerZoneState(
      order: order,
      preset: preset,
      sizes: Map.unmodifiable(next),
      overrides: overrides,
      zoneElements: zoneElements,
      elementBoxes: elementBoxes,
    );
  }

  PlayerZoneState withZoneElements(
    PlayerZone zone,
    List<MobilePlayerElementId> ids, {
    required bool lyrics,
    Map<MobilePlayerElementId, ZoneElementBox>? boxes,
    bool clearBoxesForZone = false,
  }) {
    final nextZoneElements = Map<PlayerZone, List<MobilePlayerElementId>>.of(
      zoneElements,
    );
    final def = zoneElementIds(zone, lyrics: lyrics);
    if (listEquals(ids, def)) {
      nextZoneElements.remove(zone);
    } else {
      nextZoneElements[zone] = List<MobilePlayerElementId>.unmodifiable(ids);
    }
    final nextBoxes = Map<MobilePlayerElementId, ZoneElementBox>.of(
      elementBoxes,
    );
    if (clearBoxesForZone) {
      for (final id in {
        ...elementsIn(zone, lyrics: lyrics),
        ...ids,
      }) {
        nextBoxes.remove(id);
      }
    }
    if (boxes != null) {
      for (final entry in boxes.entries) {
        if (entry.value.isEmpty) {
          nextBoxes.remove(entry.key);
        } else {
          nextBoxes[entry.key] = entry.value;
        }
      }
    }
    return PlayerZoneState(
      order: order,
      preset: preset,
      sizes: sizes,
      overrides: overrides,
      zoneElements: Map.unmodifiable(nextZoneElements),
      elementBoxes: Map.unmodifiable(nextBoxes),
    );
  }

  PlayerZoneState withElementBox(
    MobilePlayerElementId id,
    ZoneElementBox? box,
  ) {
    final next = Map<MobilePlayerElementId, ZoneElementBox>.of(elementBoxes);
    if (box == null || box.isEmpty) {
      next.remove(id);
    } else {
      next[id] = box;
    }
    return PlayerZoneState(
      order: order,
      preset: preset,
      sizes: sizes,
      overrides: overrides,
      zoneElements: zoneElements,
      elementBoxes: Map.unmodifiable(next),
    );
  }

  PlayerZoneState withElementBoxes(
    Map<MobilePlayerElementId, ZoneElementBox?> updates,
  ) {
    final next = Map<MobilePlayerElementId, ZoneElementBox>.of(elementBoxes);
    for (final entry in updates.entries) {
      final value = entry.value;
      if (value == null || value.isEmpty) {
        next.remove(entry.key);
      } else {
        next[entry.key] = value;
      }
    }
    return PlayerZoneState(
      order: order,
      preset: preset,
      sizes: sizes,
      overrides: overrides,
      zoneElements: zoneElements,
      elementBoxes: Map.unmodifiable(next),
    );
  }

  PlayerZoneState clearZoneElementBoxes(
    PlayerZone zone, {
    required bool lyrics,
  }) {
    final ids = elementsIn(zone, lyrics: lyrics);
    final next = Map<MobilePlayerElementId, ZoneElementBox>.of(elementBoxes)
      ..removeWhere((id, _) => ids.contains(id));
    return PlayerZoneState(
      order: order,
      preset: preset,
      sizes: sizes,
      overrides: overrides,
      zoneElements: zoneElements,
      elementBoxes: Map.unmodifiable(next),
    );
  }

  /// Убирает один элемент из зоны. Сама зона остаётся в `order` (пользователь
  /// может добавить элемент обратно, пока открыт оверлей).
  PlayerZoneState removeElement(
    PlayerZone zone,
    MobilePlayerElementId id, {
    required bool lyrics,
  }) {
    final current = List<MobilePlayerElementId>.of(
      elementsIn(zone, lyrics: lyrics),
    );
    if (!current.contains(id)) return this;
    current.remove(id);
    final nextBoxes = Map<MobilePlayerElementId, ZoneElementBox>.of(
      elementBoxes,
    )..remove(id);
    final nextOverrides = Map<MobilePlayerElementId, ZoneElementStyle>.of(
      overrides,
    )..remove(id);
    final nextZoneElements = Map<PlayerZone, List<MobilePlayerElementId>>.of(
      zoneElements,
    );
    final def = zoneElementIds(zone, lyrics: lyrics);
    if (listEquals(current, def)) {
      nextZoneElements.remove(zone);
    } else {
      nextZoneElements[zone] = List<MobilePlayerElementId>.unmodifiable(
        current,
      );
    }
    return PlayerZoneState(
      order: order,
      preset: preset,
      sizes: sizes,
      overrides: Map.unmodifiable(nextOverrides),
      zoneElements: Map.unmodifiable(nextZoneElements),
      elementBoxes: Map.unmodifiable(nextBoxes),
    );
  }

  /// Добавляет элемент в [zone], гарантируя, что он не дублируется в других
  /// зонах сцены.
  PlayerZoneState addElement(
    PlayerZone zone,
    MobilePlayerElementId id, {
    required bool lyrics,
    ZoneElementBox? box,
    bool clearZoneBoxes = false,
  }) {
    final nextZoneElements = Map<PlayerZone, List<MobilePlayerElementId>>.of(
      zoneElements,
    );
    for (final other in order) {
      if (other == zone) continue;
      final otherList = elementsIn(other, lyrics: lyrics);
      if (otherList.contains(id)) {
        final cleaned = otherList.where((el) => el != id).toList();
        final otherDef = zoneElementIds(other, lyrics: lyrics);
        if (listEquals(cleaned, otherDef)) {
          nextZoneElements.remove(other);
        } else {
          nextZoneElements[other] = List<MobilePlayerElementId>.unmodifiable(
            cleaned,
          );
        }
      }
    }
    final current = List<MobilePlayerElementId>.of(
      elementsIn(zone, lyrics: lyrics),
    );
    if (!current.contains(id)) {
      current.add(id);
    }
    final def = zoneElementIds(zone, lyrics: lyrics);
    if (listEquals(current, def)) {
      nextZoneElements.remove(zone);
    } else {
      nextZoneElements[zone] = List<MobilePlayerElementId>.unmodifiable(
        current,
      );
    }
    final nextBoxes = Map<MobilePlayerElementId, ZoneElementBox>.of(
      elementBoxes,
    );
    if (clearZoneBoxes) {
      for (final member in current) {
        nextBoxes.remove(member);
      }
    }
    if (box != null && !box.isEmpty) {
      nextBoxes[id] = box;
    } else if (clearZoneBoxes) {
      nextBoxes.remove(id);
    }
    return PlayerZoneState(
      order: order,
      preset: preset,
      sizes: sizes,
      overrides: overrides,
      zoneElements: Map.unmodifiable(nextZoneElements),
      elementBoxes: Map.unmodifiable(nextBoxes),
    );
  }

  /// Итоговый стиль элемента с учётом переопределений и активного пресета.
  ZoneElementStyle effectiveStyle(
    PlayerZone zone,
    MobilePlayerElementId id, {
    required bool lyrics,
  }) {
    final override = overrides[id];
    if (override != null) return override;
    final spec = PlayerZoneComposer.specForZone(zone, lyrics: lyrics);
    final presetStyle = spec.preset(preset[zone] ?? 0).styles[id];
    if (presetStyle != null) return presetStyle;
    return ZoneElementStyle(specFor(id).defaultVariant);
  }

  /// Зоны, которые у обычной и lyrics-сцены общие: их оформление выбирает
  /// пользователь один раз — в обычной сцене.
  static const Set<PlayerZone> sharedZones = {
    PlayerZone.controls,
    PlayerZone.slider,
    PlayerZone.bottom,
  };

  /// Двусторонняя синхронизация общих зон ([sharedZones]) и при необходимости
  /// порядка зон между обычной и lyrics-сценой. Собственные зоны другой сцены
  /// (`artwork`/`lyricsPanel`/`data`) остаются нетронутыми.
  PlayerZoneState withSharedFrom(
    PlayerZoneState source, {
    required bool sourceLyrics,
    required bool targetLyrics,
    bool syncOrder = false,
    bool syncSharedPresence = false,
  }) {
    final targetCanonical = targetLyrics ? lyricsOrder : normalOrder;
    final targetUniqueZone = targetLyrics
        ? PlayerZone.lyricsPanel
        : PlayerZone.artwork;
    final sourceUniqueZone = sourceLyrics
        ? PlayerZone.lyricsPanel
        : PlayerZone.artwork;

    List<PlayerZone> nextOrder;
    if (syncOrder) {
      final result = <PlayerZone>[];
      final hadUnique = order.contains(targetUniqueZone);
      final hadData = order.contains(PlayerZone.data);
      for (final zone in source.order) {
        if (zone == sourceUniqueZone) {
          if (hadUnique && !result.contains(targetUniqueZone)) {
            result.add(targetUniqueZone);
          }
        } else if (zone == PlayerZone.data) {
          if (hadData && !result.contains(PlayerZone.data)) {
            result.add(PlayerZone.data);
          }
        } else if (sharedZones.contains(zone)) {
          if (syncSharedPresence || order.contains(zone)) {
            if (!result.contains(zone)) result.add(zone);
          }
        }
      }
      if (!syncSharedPresence) {
        for (final zone in order) {
          if (sharedZones.contains(zone) && !result.contains(zone)) {
            result.add(zone);
          }
        }
      }
      // Сохраняем уникальные/data зоны, если в источнике их не было (например,
      // в одной сцене обложку удалили, а в другой панель текста обязательна).
      if (hadUnique && !result.contains(targetUniqueZone)) {
        result.insert(0, targetUniqueZone);
      }
      if (hadData && !result.contains(PlayerZone.data)) {
        final insertAt = result.contains(targetUniqueZone) ? 1 : 0;
        result.insert(insertAt, PlayerZone.data);
      }
      nextOrder = [
        for (final zone in result)
          if (targetCanonical.contains(zone)) zone,
      ];
    } else if (syncSharedPresence) {
      nextOrder = [
        for (final zone in order)
          if (!sharedZones.contains(zone) || source.order.contains(zone)) zone,
      ];
      for (final zone in source.order) {
        if (sharedZones.contains(zone) && !nextOrder.contains(zone)) {
          nextOrder.add(zone);
        }
      }
    } else {
      nextOrder = List<PlayerZone>.of(order);
    }

    final nextZoneElements = Map<PlayerZone, List<MobilePlayerElementId>>.of(
      zoneElements,
    )..removeWhere((zone, _) => sharedZones.contains(zone));
    for (final zone in nextOrder) {
      if (!sharedZones.contains(zone)) continue;
      final sourceList = source.zoneElements[zone];
      if (sourceList != null) {
        nextZoneElements[zone] = List<MobilePlayerElementId>.unmodifiable(
          sourceList,
        );
      }
    }
    // Если кнопка из source sharedZones переехала туда из data/другого места,
    // убираем дубликат из не-общих зон, если вдруг совпал.
    final sharedIds = <MobilePlayerElementId>{
      for (final zone in sharedZones)
        if (nextOrder.contains(zone))
          ...nextZoneElements[zone] ??
              source.elementsIn(zone, lyrics: sourceLyrics),
    };
    final oldSharedIds = <MobilePlayerElementId>{
      for (final zone in sharedZones)
        ...elementsIn(zone, lyrics: targetLyrics),
      for (final zone in sharedZones)
        ...zoneElementIds(zone, lyrics: targetLyrics),
    };
    final clearIds = {...oldSharedIds, ...sharedIds};

    final nextSizes = <PlayerZone, PlayerZoneSize>{
      for (final entry in sizes.entries)
        if (!sharedZones.contains(entry.key)) entry.key: entry.value,
      for (final zone in nextOrder)
        if (sharedZones.contains(zone) && source.sizes.containsKey(zone))
          zone: source.sizes[zone]!,
    };

    final nextOverrides = <MobilePlayerElementId, ZoneElementStyle>{
      for (final entry in overrides.entries)
        if (!clearIds.contains(entry.key)) entry.key: entry.value,
      for (final entry in source.overrides.entries)
        if (sharedIds.contains(entry.key)) entry.key: entry.value,
    };

    final nextBoxes = <MobilePlayerElementId, ZoneElementBox>{
      for (final entry in elementBoxes.entries)
        if (!clearIds.contains(entry.key)) entry.key: entry.value,
      for (final entry in source.elementBoxes.entries)
        if (sharedIds.contains(entry.key)) entry.key: entry.value,
    };

    // Если в target появилась или осталась shared-зона, очищаем её из списка
    // не-общих дубликатов не нужно — shared zones никогда не пересекаются с data.
    return PlayerZoneState(
      order: List.unmodifiable(nextOrder),
      preset: Map.unmodifiable({
        for (final zone in nextOrder)
          zone: sharedZones.contains(zone) && source.preset.containsKey(zone)
              ? source.preset[zone]!
              : (preset[zone] ?? 0),
      }),
      sizes: Map.unmodifiable(nextSizes),
      overrides: Map.unmodifiable(nextOverrides),
      zoneElements: Map.unmodifiable(nextZoneElements),
      elementBoxes: Map.unmodifiable(nextBoxes),
    );
  }

  /// Копирует пресеты, размеры, состав и переопределения общих зон
  /// ([sharedZones]) из [source], сохраняя собственные настройки остальных зон.
  PlayerZoneState withSharedPresetsFrom(PlayerZoneState source) =>
      withSharedFrom(
        source,
        sourceLyrics: false,
        targetLyrics: true,
        syncOrder: false,
        syncSharedPresence: false,
      );

  /// Убирает зону из сцены. Её элементы композер пометит скрытыми.
  PlayerZoneState without(PlayerZone zone, {bool lyrics = false}) {
    final zoneIds = elementsIn(zone, lyrics: lyrics);
    return PlayerZoneState(
      order: List.unmodifiable(order.where((value) => value != zone)),
      preset: Map.unmodifiable({
        for (final entry in preset.entries)
          if (entry.key != zone) entry.key: entry.value,
      }),
      sizes: Map.unmodifiable({
        for (final entry in sizes.entries)
          if (entry.key != zone) entry.key: entry.value,
      }),
      overrides: Map.unmodifiable({
        for (final entry in overrides.entries)
          if (!zoneIds.contains(entry.key)) entry.key: entry.value,
      }),
      zoneElements: Map.unmodifiable({
        for (final entry in zoneElements.entries)
          if (entry.key != zone) entry.key: entry.value,
      }),
      elementBoxes: Map.unmodifiable({
        for (final entry in elementBoxes.entries)
          if (!zoneIds.contains(entry.key)) entry.key: entry.value,
      }),
    );
  }

  /// Добавляет зону в конец сцены с пресетом 0, исключая кнопки, уже
  /// находящиеся в других активных зонах сцены.
  PlayerZoneState withZone(PlayerZone zone, {bool lyrics = false}) {
    final applied = appliedElements(lyrics: lyrics);
    final def = zoneElementIds(zone, lyrics: lyrics);
    final nextZoneElements = Map<PlayerZone, List<MobilePlayerElementId>>.of(
      zoneElements,
    );
    if (zone == PlayerZone.controls || zone == PlayerZone.bottom) {
      final filtered = [
        for (final id in def)
          if (!applied.contains(id)) id,
      ];
      if (!listEquals(filtered, def)) {
        nextZoneElements[zone] = List<MobilePlayerElementId>.unmodifiable(
          filtered,
        );
      } else {
        nextZoneElements.remove(zone);
      }
    } else {
      nextZoneElements.remove(zone);
    }
    return PlayerZoneState(
      order: List.unmodifiable([
        ...order.where((value) => value != zone),
        zone,
      ]),
      preset: Map.unmodifiable({...preset, zone: preset[zone] ?? 0}),
      sizes: sizes,
      overrides: overrides,
      zoneElements: Map.unmodifiable(nextZoneElements),
      elementBoxes: elementBoxes,
    );
  }

  /// Приводит порядок к каноническому набору: убирает неизвестные и
  /// повторные зоны. При `fillMissing` недостающие зоны дописываются в
  /// конце (старые записи), иначе набор сохраняется как есть — так редактор
  /// хранит удалённые пользователем зоны. В lyrics-сцене [PlayerZone.lyricsPanel]
  /// добавляется в начало, если [requireLyricsPanel] истинно.
  PlayerZoneState normalized({
    required bool lyrics,
    bool fillMissing = true,
    bool requireLyricsPanel = true,
  }) {
    final canonical = lyrics ? lyricsOrder : normalOrder;
    final seen = <PlayerZone>{};
    final result = <PlayerZone>[];
    for (final zone in order) {
      if (canonical.contains(zone) && seen.add(zone)) result.add(zone);
    }
    if (lyrics && requireLyricsPanel && seen.add(PlayerZone.lyricsPanel)) {
      result.insert(0, PlayerZone.lyricsPanel);
    }
    if (fillMissing) {
      for (final zone in canonical) {
        if (seen.add(zone)) result.add(zone);
      }
    }

    final cleanZoneElements = <PlayerZone, List<MobilePlayerElementId>>{};
    final usedButtons = <MobilePlayerElementId>{};
    for (final zone in result) {
      final rawList = zoneElements[zone];
      final def = zoneElementIds(zone, lyrics: lyrics);
      final candidate = rawList ?? def;
      final cleaned = <MobilePlayerElementId>[];
      final localSeen = <MobilePlayerElementId>{};
      for (final id in candidate) {
        if (!localSeen.add(id)) continue;
        final isButton = playerButtonElementIds.contains(id);
        if (zone == PlayerZone.controls || zone == PlayerZone.bottom) {
          if (!isButton) continue;
          if (!usedButtons.add(id)) continue;
          cleaned.add(id);
        } else {
          if (!def.contains(id)) continue;
          cleaned.add(id);
        }
      }
      if (!listEquals(cleaned, def)) {
        cleanZoneElements[zone] = List<MobilePlayerElementId>.unmodifiable(
          cleaned,
        );
      }
    }

    final allowedIds = <MobilePlayerElementId>{
      for (final zone in result)
        ...(cleanZoneElements[zone] ?? zoneElementIds(zone, lyrics: lyrics)),
    };

    final cleanSizes = <PlayerZone, PlayerZoneSize>{};
    for (final entry in sizes.entries) {
      if (!seen.contains(entry.key)) continue;
      final size = entry.value;
      final w =
          size.widthFraction != null &&
              size.widthFraction!.isFinite &&
              size.widthFraction! > 0
          ? size.widthFraction!.clamp(0.05, 1.0).toDouble()
          : null;
      final h = size.height != null && size.height!.isFinite && size.height! > 0
          ? size.height!.clamp(16.0, MobilePlayerBounds.maxHeight).toDouble()
          : null;
      final maxLeft = w != null ? math.max(0.0, 1.0 - w) : 1.0;
      final x =
          size.leftFraction != null &&
              size.leftFraction!.isFinite &&
              size.leftFraction! >= 0
          ? size.leftFraction!.clamp(0.0, maxLeft).toDouble()
          : null;
      final y =
          size.top != null && size.top!.isFinite && size.top! >= 0
          ? size.top!.clamp(0.0, MobilePlayerBounds.maxHeight).toDouble()
          : null;
      if (w != null || h != null || x != null || y != null) {
        cleanSizes[entry.key] = PlayerZoneSize(
          widthFraction: w,
          height: h,
          leftFraction: x,
          top: y,
        );
      }
    }

    final cleanOverrides = <MobilePlayerElementId, ZoneElementStyle>{};
    for (final entry in overrides.entries) {
      final id = entry.key;
      if (!allowedIds.contains(id)) continue;
      final spec = specFor(id);
      final raw = entry.value;
      final variant = spec.variants.contains(raw.variant)
          ? raw.variant
          : spec.defaultVariant;
      final align =
          spec.supportsAlign &&
              const {
                PlayerElementVariants.alignLeft,
                PlayerElementVariants.alignCenter,
                PlayerElementVariants.alignRight,
              }.contains(raw.align)
          ? raw.align
          : null;
      final overflow =
          spec.supportsOverflow &&
              const {
                PlayerElementVariants.overflowScroll,
                PlayerElementVariants.overflowEllipsis,
              }.contains(raw.overflow)
          ? raw.overflow
          : null;
      final timeMode =
          spec.supportsTimeMode &&
              const {
                PlayerElementVariants.timeDuration,
                PlayerElementVariants.timeRemaining,
              }.contains(raw.timeMode)
          ? raw.timeMode
          : null;
      cleanOverrides[id] = ZoneElementStyle(
        variant,
        align: align,
        overflow: overflow,
        timeMode: timeMode,
        autoHeight: raw.autoHeight,
      );
    }

    final cleanBoxes = <MobilePlayerElementId, ZoneElementBox>{};
    for (final entry in elementBoxes.entries) {
      final id = entry.key;
      if (!allowedIds.contains(id)) continue;
      final spec = specFor(id);
      if (!spec.draggable && !spec.resizable) continue;
      final raw = entry.value;
      final w = raw.w != null && raw.w!.isFinite && raw.w! > 0
          ? raw.w!.clamp(0.05, 1.0).toDouble()
          : null;
      final maxX = w != null ? math.max(0.0, 1.0 - w) : 1.0;
      final x = raw.x != null && raw.x!.isFinite && raw.x! >= 0
          ? raw.x!.clamp(0.0, maxX).toDouble()
          : null;
      final y = raw.y != null && raw.y!.isFinite && raw.y! >= 0
          ? raw.y!.clamp(0.0, MobilePlayerBounds.maxHeight).toDouble()
          : null;
      final h = raw.h != null && raw.h!.isFinite && raw.h! > 0
          ? raw.h!.clamp(spec.minHeight, MobilePlayerBounds.maxHeight).toDouble()
          : null;
      if (x != null || y != null || w != null || h != null) {
        cleanBoxes[id] = ZoneElementBox(x: x, y: y, w: w, h: h);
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
      sizes: Map.unmodifiable(cleanSizes),
      overrides: Map.unmodifiable(cleanOverrides),
      zoneElements: Map.unmodifiable(cleanZoneElements),
      elementBoxes: Map.unmodifiable(cleanBoxes),
    );
  }

  /// Восстанавливает порядок зон, пресеты, индивидуальные стили и
  /// пользовательские размеры из старой раскладки без блока `zones`.
  static PlayerZoneState fromLayout(
    MobilePlayerLayout layout, {
    required bool lyrics,
  }) {
    final canonical = lyrics ? lyricsOrder : normalOrder;
    final tops = <PlayerZone, double>{};
    final active = <PlayerZone>[];
    for (final zone in canonical) {
      var top = double.infinity;
      var anyVisible = false;
      for (final id in zoneElementIds(zone, lyrics: lyrics)) {
        if (specFor(id).kind == MobilePlayerElementKind.marker) continue;
        final placement = layout.elements[id];
        if (placement == null || !placement.visible) continue;
        anyVisible = true;
        if (placement.y < top) top = placement.y;
      }
      if (anyVisible || isMandatory(zone, lyrics: lyrics)) {
        active.add(zone);
        tops[zone] = top;
      }
    }
    final order = [...active]
      ..sort((a, b) {
        final byTop = tops[a]!.compareTo(tops[b]!);
        if (byTop != 0) return byTop;
        return canonical.indexOf(a).compareTo(canonical.indexOf(b));
      });

    final presets = <PlayerZone, int>{};
    final overrides = <MobilePlayerElementId, ZoneElementStyle>{};
    final sizes = <PlayerZone, PlayerZoneSize>{};
    final customZoneElements = <PlayerZone, List<MobilePlayerElementId>>{};

    for (final zone in order) {
      final spec = PlayerZoneComposer.specForZone(zone, lyrics: lyrics);
      final visibleElements = <MobilePlayerElementId>[
        for (final id in spec.elements)
          if (specFor(id).kind == MobilePlayerElementKind.marker ||
              (layout.elements[id]?.visible ?? false))
            id,
      ];
      if ((zone == PlayerZone.controls || zone == PlayerZone.bottom) &&
          !listEquals(visibleElements, spec.elements)) {
        customZoneElements[zone] = List<MobilePlayerElementId>.unmodifiable(
          visibleElements,
        );
      } else if ((zone == PlayerZone.data || zone == PlayerZone.slider) &&
          !listEquals(visibleElements, spec.elements)) {
        customZoneElements[zone] = List<MobilePlayerElementId>.unmodifiable(
          visibleElements,
        );
      }

      final actual = <MobilePlayerElementId, ZoneElementStyle>{};
      for (final id in spec.elements) {
        final el = layout[id];
        final elSpec = specFor(id);
        actual[id] = ZoneElementStyle(
          elSpec.variants.contains(el.variant)
              ? el.variant
              : elSpec.defaultVariant,
          align: elSpec.supportsAlign ? el.align : null,
          overflow: elSpec.supportsOverflow ? el.overflow : null,
          timeMode: elSpec.supportsTimeMode ? el.timeMode : null,
          autoHeight: el.autoHeight,
        );
      }

      var matchedPreset = -1;
      for (var i = 0; i < spec.presets.length; i++) {
        final presetStyles = spec.presets[i].styles;
        var allMatch = true;
        for (final id in spec.elements) {
          final target = presetStyles[id];
          final current = actual[id]!;
          if (target == null || !_stylesEquivalent(id, current, target)) {
            allMatch = false;
            break;
          }
        }
        if (allMatch) {
          matchedPreset = i;
          break;
        }
      }

      if (matchedPreset >= 0) {
        presets[zone] = matchedPreset;
      } else {
        // Choose the preset matching the most element variants so the
        // dot indicator reflects the closest style.
        var bestIndex = 0;
        var bestScore = -1;
        for (var i = 0; i < spec.presets.length; i++) {
          var score = 0;
          final candidate = spec.presets[i].styles;
          for (final id in spec.elements) {
            if (candidate[id]?.variant == actual[id]?.variant) score++;
          }
          if (score > bestScore) {
            bestScore = score;
            bestIndex = i;
          }
        }
        presets[zone] = bestIndex;
        final baseStyles = spec.presets[bestIndex].styles;
        for (final id in spec.elements) {
          final current = actual[id]!;
          final base = baseStyles[id];
          if (base == null || !_stylesEquivalent(id, current, base)) {
            overrides[id] = current;
          }
        }
      }

      if (layout.template == MobilePlayerLayoutTemplate.custom) {
        final extracted = _extractZoneSize(layout, zone, lyrics: lyrics);
        if (extracted != null && !extracted.isEmpty) {
          sizes[zone] = extracted;
        }
      }
    }

    // Assign any visible extra action buttons to the nearest button zone.
    for (final id in extraActionElementIds) {
      final el = layout.elements[id];
      if (el == null || !el.visible) continue;
      final candidates = [
        if (order.contains(PlayerZone.controls)) PlayerZone.controls,
        if (order.contains(PlayerZone.bottom)) PlayerZone.bottom,
      ];
      if (candidates.isEmpty) continue;
      candidates.sort(
        (a, b) =>
            (tops[a]! - el.y).abs().compareTo((tops[b]! - el.y).abs()),
      );
      final target = candidates.first;
      final next = List<MobilePlayerElementId>.of(
        customZoneElements[target] ?? zoneElementIds(target, lyrics: lyrics),
      )..add(id);
      customZoneElements[target] = List<MobilePlayerElementId>.unmodifiable(
        next,
      );
      final elSpec = specFor(id);
      final variant = elSpec.variants.contains(el.variant)
          ? el.variant
          : elSpec.defaultVariant;
      if (variant != elSpec.defaultVariant) {
        overrides[id] = ZoneElementStyle(variant);
      }
    }

    return PlayerZoneState(
      order: List.unmodifiable(order),
      preset: Map.unmodifiable(presets),
      sizes: Map.unmodifiable(sizes),
      overrides: Map.unmodifiable(overrides),
      zoneElements: Map.unmodifiable(customZoneElements),
    ).normalized(lyrics: lyrics, fillMissing: false);
  }

  static bool _stylesEquivalent(
    MobilePlayerElementId id,
    ZoneElementStyle actual,
    ZoneElementStyle preset,
  ) {
    final elSpec = specFor(id);
    if (actual.variant != preset.variant) return false;
    if (elSpec.supportsAlign &&
        (actual.align ?? elSpec.defaultAlign) !=
            (preset.align ?? elSpec.defaultAlign)) {
      return false;
    }
    if (elSpec.supportsOverflow &&
        (actual.overflow ?? elSpec.defaultOverflow) !=
            (preset.overflow ?? elSpec.defaultOverflow)) {
      return false;
    }
    if (elSpec.supportsTimeMode &&
        actual.timeMode != null &&
        actual.timeMode != preset.timeMode) {
      return false;
    }
    if (elSpec.supportsAutoHeight && actual.autoHeight != preset.autoHeight) {
      return false;
    }
    return true;
  }

  static PlayerZoneSize? _extractZoneSize(
    MobilePlayerLayout layout,
    PlayerZone zone, {
    required bool lyrics,
  }) {
    switch (zone) {
      case PlayerZone.artwork:
        if (lyrics) return null;
        final art = layout[MobilePlayerElementId.artwork];
        if (!art.visible) return null;
        final expectedH = 312.0;
        if ((art.h - expectedH).abs() > 8) {
          return PlayerZoneSize(
            height: art.h.clamp(
              PlayerZoneComposer.artworkMin,
              PlayerZoneComposer.artworkMax,
            ),
          );
        }
        return null;
      case PlayerZone.controls:
        final prev = layout[MobilePlayerElementId.previous];
        final play = layout[MobilePlayerElementId.playPause];
        final next = layout[MobilePlayerElementId.next];
        if (!prev.visible || !play.visible || !next.visible) return null;
        final minX = math.min(prev.x, math.min(play.x, next.x));
        final maxR = math.max(
          prev.x + prev.w,
          math.max(play.x + play.w, next.x + next.w),
        );
        final span = maxR - minX;
        final w = span < 0.96 ? span : null;
        final left = w != null && (minX - (1 - w) / 2).abs() > 0.02
            ? minX
            : null;
        final h = (play.h - PlayerZoneComposer.controlsHeight).abs() > 6
            ? play.h
            : null;
        if (w == null && h == null && left == null) return null;
        return PlayerZoneSize(widthFraction: w, height: h, leftFraction: left);
      case PlayerZone.slider:
        final track = layout[MobilePlayerElementId.track];
        final w = track.w < 0.98 ? track.w : null;
        final left = w != null && (track.x - (1 - w) / 2).abs() > 0.02
            ? track.x
            : null;
        if (w == null && left == null) return null;
        return PlayerZoneSize(widthFraction: w, leftFraction: left);
      case PlayerZone.bottom:
        final repeat = layout[MobilePlayerElementId.repeat];
        final more = layout[MobilePlayerElementId.more];
        final span = (more.x + more.w) - repeat.x;
        final w = span < 0.98 && span > 0.2 ? span : null;
        final left = w != null && (repeat.x - (1 - w) / 2).abs() > 0.02
            ? repeat.x
            : null;
        final h = (repeat.h - PlayerZoneComposer.bottomHeight).abs() > 6
            ? repeat.h
            : null;
        if (w == null && h == null && left == null) return null;
        return PlayerZoneSize(widthFraction: w, height: h, leftFraction: left);
      case PlayerZone.lyricsPanel:
        final panel = layout[MobilePlayerElementId.lyricsPanel];
        final w = panel.w < 0.98 ? panel.w : null;
        final left = w != null && (panel.x - (1 - w) / 2).abs() > 0.02
            ? panel.x
            : null;
        if (w == null && left == null) return null;
        return PlayerZoneSize(widthFraction: w, leftFraction: left);
      case PlayerZone.data:
        return null;
    }
  }

  Map<String, Object?> toJson() => {
    'order': [for (final zone in order) zone.id],
    'preset': {for (final zone in order) zone.id: preset[zone] ?? 0},
    if (sizes.isNotEmpty)
      'sizes': {
        for (final entry in sizes.entries)
          if (!entry.value.isEmpty) entry.key.id: entry.value.toJson(),
      },
    if (overrides.isNotEmpty)
      'overrides': {
        for (final entry in overrides.entries)
          entry.key.id: entry.value.toJson(),
      },
    if (zoneElements.isNotEmpty)
      'elements': {
        for (final entry in zoneElements.entries)
          entry.key.id: [for (final id in entry.value) id.id],
      },
    if (elementBoxes.isNotEmpty)
      'boxes': {
        for (final entry in elementBoxes.entries)
          if (!entry.value.isEmpty) entry.key.id: entry.value.toJson(),
      },
  };

  /// Читает блок `zones`. Мусор и неизвестные записи отбрасываются; порядок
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
    final rawSizes = raw['sizes'];
    final sizes = <PlayerZone, PlayerZoneSize>{};
    if (rawSizes is Map) {
      for (final entry in rawSizes.entries) {
        final zone = PlayerZone.fromId('${entry.key}');
        final value = PlayerZoneSize.decode(entry.value);
        if (zone != null && value != null) sizes[zone] = value;
      }
    }
    final rawOverrides = raw['overrides'];
    final overrides = <MobilePlayerElementId, ZoneElementStyle>{};
    if (rawOverrides is Map) {
      for (final entry in rawOverrides.entries) {
        final id = MobilePlayerElementId.fromId('${entry.key}');
        final value = ZoneElementStyle.decode(entry.value);
        if (id != null && value != null) overrides[id] = value;
      }
    }
    final rawElements = raw['elements'];
    final zoneElements = <PlayerZone, List<MobilePlayerElementId>>{};
    if (rawElements is Map) {
      for (final entry in rawElements.entries) {
        final zone = PlayerZone.fromId('${entry.key}');
        final list = entry.value;
        if (zone == null || list is! List) continue;
        final ids = <MobilePlayerElementId>[];
        for (final item in list) {
          final id = MobilePlayerElementId.fromId('$item');
          if (id != null) ids.add(id);
        }
        zoneElements[zone] = List<MobilePlayerElementId>.unmodifiable(ids);
      }
    }
    final rawBoxes = raw['boxes'];
    final elementBoxes = <MobilePlayerElementId, ZoneElementBox>{};
    if (rawBoxes is Map) {
      for (final entry in rawBoxes.entries) {
        final id = MobilePlayerElementId.fromId('${entry.key}');
        final value = ZoneElementBox.decode(entry.value);
        if (id != null && value != null) elementBoxes[id] = value;
      }
    }
    if (order.isEmpty &&
        preset.isEmpty &&
        sizes.isEmpty &&
        overrides.isEmpty &&
        zoneElements.isEmpty &&
        elementBoxes.isEmpty) {
      return null;
    }
    return PlayerZoneState(
      order: order,
      preset: preset,
      sizes: sizes,
      overrides: overrides,
      zoneElements: zoneElements,
      elementBoxes: elementBoxes,
    );
  }

  static bool _zoneElementsEqual(
    Map<PlayerZone, List<MobilePlayerElementId>> a,
    Map<PlayerZone, List<MobilePlayerElementId>> b,
  ) {
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      final other = b[entry.key];
      if (other == null || !listEquals(entry.value, other)) return false;
    }
    return true;
  }

  @override
  bool operator ==(Object other) =>
      other is PlayerZoneState &&
      listEquals(other.order, order) &&
      mapEquals(other.preset, preset) &&
      mapEquals(other.sizes, sizes) &&
      mapEquals(other.overrides, overrides) &&
      _zoneElementsEqual(other.zoneElements, zoneElements) &&
      mapEquals(other.elementBoxes, elementBoxes);

  @override
  int get hashCode => Object.hash(
    Object.hashAll(order),
    Object.hashAllUnordered(
      preset.entries.map((entry) => Object.hash(entry.key, entry.value)),
    ),
    Object.hashAllUnordered(
      sizes.entries.map((entry) => Object.hash(entry.key, entry.value)),
    ),
    Object.hashAllUnordered(
      overrides.entries.map((entry) => Object.hash(entry.key, entry.value)),
    ),
    Object.hashAllUnordered(
      zoneElements.entries.map(
        (entry) => Object.hash(entry.key, Object.hashAll(entry.value)),
      ),
    ),
    Object.hashAllUnordered(
      elementBoxes.entries.map((entry) => Object.hash(entry.key, entry.value)),
    ),
  );
}

/// Элементы зоны. В сцене текста мини-обложка входит в зону данных, а панель
/// текста — отдельная зона [PlayerZone.lyricsPanel].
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
    case PlayerZone.lyricsPanel:
      return const [MobilePlayerElementId.lyricsPanel];
  }
}

/// Входные размеры сцены. Высоты текста измеряет UI тем же `TextScaler`
/// и теми же стилями, что и рендер; ядро остаётся без виджетов.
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
/// внутренние поля выглядят одинаково у всех зон.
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

  /// Визуальный прямоугольник элемента с учётом штатного нижнего ряда
  /// (`canonicalBottomRow`), чтобы хитбоксы и рамка выбора совпадали с
  /// реальными кнопками на экране.
  Rect visualElementRect(MobilePlayerElementId id) {
    if (id == MobilePlayerElementId.repeat ||
        id == MobilePlayerElementId.lyrics ||
        id == MobilePlayerElementId.queue ||
        id == MobilePlayerElementId.more) {
      final canonical = canonicalBottomRow(layout, contentWidth);
      final buttonRect = canonical?.buttonRect(id);
      if (buttonRect != null) return buttonRect;
    }
    return elementRect(id);
  }
}

/// Геометрия и пресеты зон. Пресет 0 каждой зоны повторяет штатный плеер
/// (`_buildStockLayout` в `player_page.dart`) по вариантам и горизонтальной
/// геометрии; по вертикали сцена использует единый зазор `gapZone`.
abstract final class PlayerZoneComposer {
  static const double gapZone = 24;

  static const double sceneTopInset = 8;
  static const double sceneBottomInset = 28;

  static const double artworkMin = 64;
  static const double artworkMax = 420;
  static const double dataTwoLinesMin = 64;
  static const double controlsHeight = 64;
  static const double bottomHeight = 64;
  static const double lyricsDataHeight = 64;
  static const double lyricsPanelMin = 112;

  static const double titleHeightDefault = 32;
  static const double titleTwoLinesHeight = 40;
  static const double artistHeightDefault = 24;
  static const double timeHeightDefault = 17;

  static const double sliderTopPadding = 30;
  static const double sliderTrackHeight = 14;
  static const double sliderTrackGap = 20;
  static const double sliderTimeInset = 12;
  static const double sliderTrackSlotHeight = 48;
  static const double sliderTimeMin = 16;

  static const double transportEdge = 5;
  static const double transportSide = 56;
  static const double transportPlay = 170;
  static const double transportGap = 10;
  static const double transportBaseWidth = 312;

  static bool usesStockTransportGeometry(MobilePlayerLayout layout) {
    final previous = layout[MobilePlayerElementId.previous];
    final play = layout[MobilePlayerElementId.playPause];
    final next = layout[MobilePlayerElementId.next];
    if (!previous.visible || !play.visible || !next.visible) return false;
    final zones = layout.zones;
    if (zones != null) {
      final controlsEls = zones.elementsIn(PlayerZone.controls, lyrics: false);
      if (!listEquals(controlsEls, zoneElementIds(PlayerZone.controls))) {
        return false;
      }
      if (controlsEls.any((id) => zones.elementBoxes.containsKey(id))) {
        return false;
      }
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

  static bool usesStockTransport(MobilePlayerLayout layout) {
    final previous = layout[MobilePlayerElementId.previous];
    final play = layout[MobilePlayerElementId.playPause];
    final next = layout[MobilePlayerElementId.next];
    if (previous.variant != PlayerElementVariants.navDarkCircle ||
        next.variant != PlayerElementVariants.navDarkCircle ||
        play.variant != PlayerElementVariants.playCapsule) {
      return false;
    }
    return usesStockTransportGeometry(layout);
  }

  static int presetCountFor(PlayerZone zone, {required bool lyrics}) =>
      specForZone(zone, lyrics: lyrics).presetCount;

  /// Допустимый диапазон размеров зоны для текущей сцены.
  static PlayerZoneSizeBounds boundsFor(
    PlayerZone zone, {
    required double contentWidth,
    required double availableHeight,
    required bool lyrics,
    double? minDataHeight,
    double? timeHeight,
  }) {
    final cw = math.max(1.0, contentWidth);
    switch (zone) {
      case PlayerZone.artwork:
        final maxSide = math.min(cw, artworkMax);
        final minSide = math.min(artworkMin, maxSide);
        return PlayerZoneSizeBounds(
          minWidth: minSide,
          maxWidth: maxSide,
          minHeight: minSide,
          maxHeight: maxSide,
          square: true,
        );
      case PlayerZone.data:
        if (lyrics) {
          return PlayerZoneSizeBounds(
            minWidth: math.min(cw, 180.0),
            maxWidth: cw,
            minHeight: math.max(56.0, minDataHeight ?? 56.0),
            maxHeight: 160.0,
          );
        }
        return PlayerZoneSizeBounds(
          minWidth: math.min(cw, 120.0),
          maxWidth: cw,
          minHeight: math.max(40.0, minDataHeight ?? 40.0),
          maxHeight: 240.0,
        );
      case PlayerZone.controls:
        return PlayerZoneSizeBounds(
          minWidth: math.min(cw, 176.0),
          maxWidth: cw,
          minHeight: 48.0,
          maxHeight: 128.0,
        );
      case PlayerZone.slider:
        final measuredTime = math.max(
          timeHeight ?? timeHeightDefault,
          sliderTimeMin,
        );
        return PlayerZoneSizeBounds(
          minWidth: math.min(cw, 160.0),
          maxWidth: cw,
          minHeight: sliderTrackSlotHeight + measuredTime,
          maxHeight: 144.0,
        );
      case PlayerZone.bottom:
        return PlayerZoneSizeBounds(
          minWidth: math.min(cw, 192.0),
          maxWidth: cw,
          minHeight: 48.0,
          maxHeight: 96.0,
        );
      case PlayerZone.lyricsPanel:
        return PlayerZoneSizeBounds(
          minWidth: math.min(cw, 160.0),
          maxWidth: cw,
          minHeight: lyricsPanelMin,
          maxHeight: math.max(availableHeight, 480.0),
        );
    }
  }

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
      PlayerZonePreset({
        MobilePlayerElementId.artwork: ZoneElementStyle(
          PlayerElementVariants.artworkFrame,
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
      PlayerZonePreset({
        MobilePlayerElementId.title: ZoneElementStyle(
          PlayerElementVariants.titleBadge,
          align: PlayerElementVariants.alignCenter,
          overflow: PlayerElementVariants.overflowScroll,
        ),
        MobilePlayerElementId.artist: ZoneElementStyle(
          PlayerElementVariants.artistSecondary,
          align: PlayerElementVariants.alignCenter,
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
      PlayerZonePreset({
        MobilePlayerElementId.artwork: ZoneElementStyle(
          PlayerElementVariants.artworkFrame,
        ),
        MobilePlayerElementId.title: ZoneElementStyle(
          PlayerElementVariants.titleCompactLeft,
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
          PlayerElementVariants.artworkSquare,
        ),
        MobilePlayerElementId.title: ZoneElementStyle(
          PlayerElementVariants.titleLargeCenter,
          align: PlayerElementVariants.alignLeft,
          overflow: PlayerElementVariants.overflowScroll,
        ),
        MobilePlayerElementId.artist: ZoneElementStyle(
          PlayerElementVariants.artistCenter,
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
      PlayerZonePreset({
        MobilePlayerElementId.previous: ZoneElementStyle(
          PlayerElementVariants.navOutlineSquare,
        ),
        MobilePlayerElementId.playPause: ZoneElementStyle(
          PlayerElementVariants.playCircle,
        ),
        MobilePlayerElementId.next: ZoneElementStyle(
          PlayerElementVariants.navOutlineSquare,
        ),
      }),
      PlayerZonePreset({
        MobilePlayerElementId.previous: ZoneElementStyle(
          PlayerElementVariants.navOutlineSquare,
        ),
        MobilePlayerElementId.playPause: ZoneElementStyle(
          PlayerElementVariants.playTallCapsule,
        ),
        MobilePlayerElementId.next: ZoneElementStyle(
          PlayerElementVariants.navOutlineSquare,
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
      PlayerZonePreset({
        MobilePlayerElementId.track: ZoneElementStyle(
          PlayerElementVariants.trackSegments,
        ),
        MobilePlayerElementId.marker: ZoneElementStyle(
          PlayerElementVariants.markerBar,
        ),
        MobilePlayerElementId.elapsed: ZoneElementStyle(
          PlayerElementVariants.timeCompact,
          align: PlayerElementVariants.alignLeft,
        ),
        MobilePlayerElementId.remaining: ZoneElementStyle(
          PlayerElementVariants.timeRemaining,
          align: PlayerElementVariants.alignRight,
          timeMode: PlayerElementVariants.timeRemaining,
        ),
      }),
      PlayerZonePreset({
        MobilePlayerElementId.track: ZoneElementStyle(
          PlayerElementVariants.trackWave,
        ),
        MobilePlayerElementId.marker: ZoneElementStyle(
          PlayerElementVariants.markerRing,
        ),
        MobilePlayerElementId.elapsed: ZoneElementStyle(
          PlayerElementVariants.timeCompact,
          align: PlayerElementVariants.alignLeft,
        ),
        MobilePlayerElementId.remaining: ZoneElementStyle(
          PlayerElementVariants.timeRemaining,
          align: PlayerElementVariants.alignRight,
          timeMode: PlayerElementVariants.timeRemaining,
        ),
      }),
      PlayerZonePreset({
        MobilePlayerElementId.track: ZoneElementStyle(
          PlayerElementVariants.trackTicks,
        ),
        MobilePlayerElementId.marker: ZoneElementStyle(
          PlayerElementVariants.markerTouchOnly,
        ),
        MobilePlayerElementId.elapsed: ZoneElementStyle(
          PlayerElementVariants.timeLabeled,
          align: PlayerElementVariants.alignLeft,
        ),
        MobilePlayerElementId.remaining: ZoneElementStyle(
          PlayerElementVariants.timeRemaining,
          align: PlayerElementVariants.alignRight,
          timeMode: PlayerElementVariants.timeRemaining,
        ),
      }),
      PlayerZonePreset({
        MobilePlayerElementId.track: ZoneElementStyle(
          PlayerElementVariants.trackAmplitude,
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
          timeMode: PlayerElementVariants.timeRemaining,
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
      PlayerZonePreset({
        MobilePlayerElementId.repeat: ZoneElementStyle(
          PlayerElementVariants.repeatPill,
        ),
        MobilePlayerElementId.lyrics: ZoneElementStyle(
          PlayerElementVariants.lyricsPill,
        ),
        MobilePlayerElementId.queue: ZoneElementStyle(
          PlayerElementVariants.queuePill,
        ),
        MobilePlayerElementId.more: ZoneElementStyle(
          PlayerElementVariants.morePill,
        ),
      }),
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
          PlayerElementVariants.moreOutlineSquare,
        ),
      }),
    ],
  );

  static const PlayerZoneSpec _lyricsPanelSpec = PlayerZoneSpec(
    zone: PlayerZone.lyricsPanel,
    elements: [MobilePlayerElementId.lyricsPanel],
    presets: [
      PlayerZonePreset({
        MobilePlayerElementId.lyricsPanel: ZoneElementStyle('panel'),
      }),
      PlayerZonePreset({
        MobilePlayerElementId.lyricsPanel: ZoneElementStyle(
          PlayerElementVariants.lyricsPanelCompact,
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
      case PlayerZone.lyricsPanel:
        return _lyricsPanelSpec;
    }
  }

  /// Минимальная ширина кнопки с учётом ограничения `sanitized()` на широких
  /// экранах (48 / 360 * contentWidth), чтобы санитизация не раздвигала кнопки
  /// поверх соседей.
  static double minButtonWidth(double contentWidth) =>
      math.max(48.0, (48.0 / MobilePlayerBounds.referenceWidth) * contentWidth);

  /// Варианты, по которым листает свайп внутри фокус-оверлея для одного
  /// элемента (без устаревшего алиаса `navFilledSquare`).
  static List<String> swipeVariantsFor(MobilePlayerElementId id) {
    final variants = specFor(id).variants;
    return [
      for (final v in variants)
        if (v != PlayerElementVariants.navFilledSquare) v,
    ];
  }

  /// Расчёт высоты зоны кнопок (controls / bottom) для пользовательского
  /// состава или явных коробок элементов.
  static double _buttonZoneRequiredHeight({
    required PlayerZone zone,
    required List<MobilePlayerElementId> elements,
    required Map<MobilePlayerElementId, ZoneElementBox> boxes,
    required double zoneWidth,
    required double contentWidth,
    required double baseRowHeight,
  }) {
    if (elements.isEmpty) return baseRowHeight;
    final minBtn = minButtonWidth(contentWidth);
    const gap = 8.0;
    final maxPerRow = math.max(
      1,
      ((zoneWidth + gap) / (minBtn + gap)).floor(),
    );
    final rows = (elements.length / maxPerRow).ceil();
    var required = rows * math.max(48.0, baseRowHeight) + (rows - 1) * gap;
    if (elements.any(boxes.containsKey)) {
      final placed = layoutButtonZoneElements(
        zone: zone,
        elements: elements,
        boxes: boxes,
        zoneWidth: zoneWidth,
        // Measure natural rows before distributing any extra zone height.
        zoneHeight: double.infinity,
        contentWidth: contentWidth,
        rowHeight: baseRowHeight,
        gap: gap,
      );
      for (final rect in placed.values) {
        required = math.max(required, rect.bottom);
      }
    }
    return required;
  }

  static bool _rectsOverlap(Rect a, Rect b) =>
      a.left < b.right - 0.5 &&
      b.left < a.right - 0.5 &&
      a.top < b.bottom - 0.5 &&
      b.top < a.bottom - 0.5;

  /// Вычисляет локальные прямоугольники элементов внутри зоны кнопок
  /// (`controls` / `bottom`). Используется и композером, и редактором.
  static Map<MobilePlayerElementId, Rect> layoutButtonZoneElements({
    required PlayerZone zone,
    required List<MobilePlayerElementId> elements,
    required Map<MobilePlayerElementId, ZoneElementBox> boxes,
    required double zoneWidth,
    required double zoneHeight,
    required double contentWidth,
    double rowHeight = 64,
    double gap = 8,
  }) {
    final out = <MobilePlayerElementId, Rect>{};
    if (elements.isEmpty) return out;
    final minBtn = math.min(zoneWidth, minButtonWidth(contentWidth));
    final maxPerRow = math.max(
      1,
      ((zoneWidth + gap) / (minBtn + gap)).floor(),
    );
    final rows = (elements.length / maxPerRow).ceil();
    final rowBaseHeight = rows == 1 || !zoneHeight.isFinite
        ? math.min(zoneHeight, math.max(48.0, rowHeight))
        : math.max(48.0, (zoneHeight - (rows - 1) * gap) / rows);

    final baseRects = <MobilePlayerElementId, Rect>{};
    for (var r = 0; r < rows; r++) {
      final start = r * maxPerRow;
      final end = math.min(elements.length, start + maxPerRow);
      final rowIds = elements.sublist(start, end);
      final count = rowIds.length;
      final rowTop = r * (rowBaseHeight + gap);
      final totalGap = gap * math.max(0, count - 1);
      final usable = math.max(minBtn, zoneWidth - totalGap);

      final hasPlay = rowIds.contains(MobilePlayerElementId.playPause);
      final widths = <double>[];
      if (hasPlay && count == 3 && zone == PlayerZone.controls) {
        final playW = math.max(minBtn, usable - 2 * math.max(minBtn, usable * 0.22));
        final sideW = math.max(minBtn, (usable - playW) / 2);
        for (final id in rowIds) {
          widths.add(id == MobilePlayerElementId.playPause ? playW : sideW);
        }
      } else if (hasPlay && count > 1 && count <= 4) {
        final weights = [
          for (final id in rowIds)
            id == MobilePlayerElementId.playPause ? 2.0 : 1.0,
        ];
        final totalW = weights.fold<double>(0, (a, b) => a + b);
        for (final weight in weights) {
          widths.add(usable * (weight / totalW));
        }
        // Гарантируем minBtn каждой кнопке за счёт playPause.
        var deficit = 0.0;
        for (var i = 0; i < widths.length; i++) {
          if (widths[i] < minBtn) {
            deficit += minBtn - widths[i];
            widths[i] = minBtn;
          }
        }
        if (deficit > 0) {
          final playIdx = rowIds.indexOf(MobilePlayerElementId.playPause);
          if (playIdx >= 0) {
            widths[playIdx] = math.max(minBtn, widths[playIdx] - deficit);
          }
        }
      } else {
        final each = usable / count;
        for (var i = 0; i < count; i++) {
          widths.add(each);
        }
      }

      // Нормализуем ширины, если сумма превысила usable из-за округлений/minBtn.
      final sumW = widths.fold<double>(0, (a, b) => a + b);
      if (sumW > usable + 0.01 && sumW > 0) {
        final scale = usable / sumW;
        for (var i = 0; i < widths.length; i++) {
          widths[i] = math.max(minBtn, widths[i] * scale);
        }
      }

      var cursorX = 0.0;
      for (var i = 0; i < count; i++) {
        final id = rowIds[i];
        final w = widths[i].clamp(minBtn, zoneWidth).toDouble();
        final x = cursorX.clamp(0.0, math.max(0.0, zoneWidth - w)).toDouble();
        baseRects[id] = Rect.fromLTWH(x, rowTop, w, rowBaseHeight);
        cursorX += w + gap;
      }
    }

    for (final id in elements) {
      final base = baseRects[id]!;
      final box = boxes[id];
      if (box == null || box.isEmpty) {
        out[id] = base;
        continue;
      }
      final w = (box.w != null ? box.w! * zoneWidth : base.width)
          .clamp(minBtn, zoneWidth)
          .toDouble();
      final h = (box.h ?? base.height)
          .clamp(specFor(id).minHeight, MobilePlayerBounds.maxHeight)
          .toDouble();
      final x = (box.x != null ? box.x! * zoneWidth : base.left)
          .clamp(0.0, math.max(0.0, zoneWidth - w))
          .toDouble();
      final y = math.max(0.0, box.y ?? base.top);
      out[id] = Rect.fromLTWH(x, y, w, h);
    }

    // Если после ресайза зоны пользовательские коробки начали пересекаться,
    // аккуратно уплотняем каждый ряд слева направо (или переносим на сетку),
    // чтобы ни одна кнопка не вылетела за рамку зоны.
    var hasOverlap = false;
    for (var i = 0; i < elements.length && !hasOverlap; i++) {
      for (var j = i + 1; j < elements.length; j++) {
        if (_rectsOverlap(out[elements[i]]!, out[elements[j]]!)) {
          hasOverlap = true;
          break;
        }
      }
    }
    if (hasOverlap) {
      final sorted = [...elements]
        ..sort((a, b) => out[a]!.top.compareTo(out[b]!.top));
      final groupedRows = <List<MobilePlayerElementId>>[];
      for (final id in sorted) {
        final r = out[id]!;
        List<MobilePlayerElementId>? target;
        for (final row in groupedRows) {
          final rowTop = row
              .map((m) => out[m]!.top)
              .reduce((a, b) => math.min(a, b));
          final rowBottom = row
              .map((m) => out[m]!.bottom)
              .reduce((a, b) => math.max(a, b));
          if (r.top < rowBottom - 0.5 && rowTop < r.bottom - 0.5) {
            target = row;
            break;
          }
        }
        if (target != null) {
          target.add(id);
        } else {
          groupedRows.add([id]);
        }
      }

      var canFitPacked = true;
      final packed = <MobilePlayerElementId, Rect>{};
      for (final row in groupedRows) {
        row.sort((a, b) => out[a]!.left.compareTo(out[b]!.left));
        final count = row.length;
        final minGap = count > 1 ? 4.0 : 0.0;
        final minNeeded = count * minBtn + math.max(0, count - 1) * minGap;
        if (minNeeded > zoneWidth + 0.5) {
          canFitPacked = false;
          break;
        }
        final rawWidths = [for (final id in row) out[id]!.width];
        final sumRaw = rawWidths.fold<double>(0, (a, b) => a + b);
        final desiredTotalGap = math.max(0, count - 1) * gap;
        final rowGap = sumRaw + desiredTotalGap <= zoneWidth
            ? gap
            : (count > 1
                  ? ((zoneWidth - count * minBtn) / (count - 1))
                        .clamp(minGap, gap)
                        .toDouble()
                  : 0.0);
        final usable = math.max(minBtn, zoneWidth - math.max(0, count - 1) * rowGap);
        final widths = List<double>.of(rawWidths);
        if (widths.fold<double>(0, (a, b) => a + b) > usable + 0.01) {
          final excessTotal = widths.fold<double>(
            0,
            (sum, w) => sum + math.max(0.0, w - minBtn),
          );
          final needToTrim = widths.fold<double>(0, (a, b) => a + b) - usable;
          if (excessTotal > 0.01) {
            for (var i = 0; i < widths.length; i++) {
              final excess = math.max(0.0, widths[i] - minBtn);
              widths[i] -= needToTrim * (excess / excessTotal);
              widths[i] = math.max(minBtn, widths[i]);
            }
          }
        }
        var cursorX = 0.0;
        final rowTop = row
            .map((m) => out[m]!.top)
            .reduce((a, b) => math.min(a, b));
        for (var i = 0; i < count; i++) {
          final id = row[i];
          final w = widths[i].clamp(minBtn, zoneWidth).toDouble();
          final h = out[id]!.height;
          final x = cursorX.clamp(0.0, math.max(0.0, zoneWidth - w)).toDouble();
          packed[id] = Rect.fromLTWH(x, rowTop, w, h);
          cursorX += w + rowGap;
        }
      }

      if (canFitPacked) {
        out
          ..clear()
          ..addAll(packed);
      } else {
        out
          ..clear()
          ..addAll(baseRects);
      }
    }

    if (zoneHeight.isFinite && zoneHeight > 0) {
      for (final id in elements) {
        final r = out[id]!;
        if (r.bottom > zoneHeight) {
          final clampedY = math.max(0.0, zoneHeight - r.height);
          out[id] = Rect.fromLTWH(r.left, clampedY, r.width, r.height);
        }
      }
    }
    return out;
  }

  /// Собирает v2-раскладку и рамки зон из [state] и [metrics].
  static PlayerZoneComposition compose(
    PlayerZoneState state,
    PlayerZoneMetrics metrics, {
    bool lyrics = false,
    Map<MobilePlayerElementId, bool> visibility = const {},
    bool requireLyricsPanel = true,
    double? pinnedStartY,
  }) {
    final normalized = state.normalized(
      lyrics: lyrics,
      fillMissing: false,
      requireLyricsPanel: requireLyricsPanel,
    );
    final contentWidth = metrics.contentWidth <= 0 ? 1.0 : metrics.contentWidth;
    final available = math.max(0.0, metrics.availableHeight);
    final order = normalized.order;

    final titleStyle = normalized.effectiveStyle(
      PlayerZone.data,
      MobilePlayerElementId.title,
      lyrics: lyrics,
    );
    final twoLines = titleStyle.variant == PlayerElementVariants.titleTwoLines;
    final titleHeight =
        metrics.titleHeight ??
        (twoLines ? titleTwoLinesHeight : titleHeightDefault);
    final artistHeight = metrics.artistHeight ?? artistHeightDefault;
    final timeHeight = math.max(
      metrics.timeHeight ?? timeHeightDefault,
      sliderTimeMin,
    );
    final defaultSliderHeight =
        sliderTopPadding + sliderTrackHeight + sliderTrackGap + timeHeight;

    double zoneWidth(PlayerZone zone) {
      final size = normalized.sizes[zone];
      if (size?.widthFraction == null) return contentWidth;
      final bounds = boundsFor(
        zone,
        contentWidth: contentWidth,
        availableHeight: available,
        lyrics: lyrics,
        timeHeight: timeHeight,
      );
      return (size!.widthFraction! * contentWidth)
          .clamp(bounds.minWidth, bounds.maxWidth)
          .toDouble();
    }

    final controlsWidth = zoneWidth(PlayerZone.controls);
    final controlsElements = normalized.elementsIn(
      PlayerZone.controls,
      lyrics: lyrics,
    );
    final controlsIsStock =
        listEquals(controlsElements, zoneElementIds(PlayerZone.controls)) &&
        controlsElements.every((id) => !normalized.elementBoxes.containsKey(id));
    final controlsDefault = _ControlsGeometry.forBox(
      controlsWidth,
      null,
      (contentWidth - controlsWidth) / 2,
      isDefaultWidth:
          normalized.sizes[PlayerZone.controls]?.widthFraction == null,
      contentWidth: contentWidth,
    );

    final controlsSize = normalized.sizes[PlayerZone.controls];
    final controlsBounds = boundsFor(
      PlayerZone.controls,
      contentWidth: contentWidth,
      availableHeight: available,
      lyrics: lyrics,
      timeHeight: timeHeight,
    );
    final controlsBaseHeight = controlsSize?.height != null
        ? controlsSize!.height!
              .clamp(controlsBounds.minHeight, MobilePlayerBounds.maxHeight)
              .toDouble()
        : controlsDefault.height;
    final controlsFinalHeight = controlsIsStock
        ? controlsBaseHeight
        : math.max(
            controlsBaseHeight,
            _buttonZoneRequiredHeight(
              zone: PlayerZone.controls,
              elements: controlsElements,
              boxes: normalized.elementBoxes,
              zoneWidth: controlsWidth,
              contentWidth: contentWidth,
              baseRowHeight: math.min(controlsBaseHeight, controlsHeight),
            ),
          );
    final controlsResolvedLeft =
        controlsSize?.leftFraction != null
            ? (controlsSize!.leftFraction! * contentWidth)
                  .clamp(0.0, math.max(0.0, contentWidth - controlsWidth))
                  .toDouble()
            : (contentWidth - controlsWidth) / 2;
    final controls = _ControlsGeometry.forBox(
      controlsWidth,
      controlsFinalHeight,
      controlsResolvedLeft,
      isDefaultWidth:
          controlsSize?.widthFraction == null &&
          controlsSize?.leftFraction == null,
      contentWidth: contentWidth,
    );

    final defaultDataHeight = lyrics
        ? math.max(lyricsDataHeight, titleHeight + artistHeight + 6)
        : math.max(
            twoLines ? dataTwoLinesMin : 0.0,
            math.max(metrics.dataHeight, titleHeight + artistHeight),
          );
    final dataSize = normalized.sizes[PlayerZone.data];
    final dataBounds = boundsFor(
      PlayerZone.data,
      contentWidth: contentWidth,
      availableHeight: available,
      lyrics: lyrics,
      minDataHeight: lyrics ? 56.0 : 40.0,
      timeHeight: timeHeight,
    );
    final dataBaseHeight = dataSize?.height != null
        ? dataSize!.height!
              .clamp(dataBounds.minHeight, dataBounds.maxHeight)
              .toDouble()
        : defaultDataHeight;
    final dataElements = normalized.elementsIn(PlayerZone.data, lyrics: lyrics);
    var dataHeight = dataBaseHeight;
    for (final id in dataElements) {
      final box = normalized.elementBoxes[id];
      if (box != null) {
        dataHeight = math.max(
          dataHeight,
          (box.y ?? 0) + (box.h ?? specFor(id).defaultHeight),
        );
      }
    }

    final sliderSize = normalized.sizes[PlayerZone.slider];
    final sliderBounds = boundsFor(
      PlayerZone.slider,
      contentWidth: contentWidth,
      availableHeight: available,
      lyrics: lyrics,
      timeHeight: timeHeight,
    );
    final sliderBaseHeight = sliderSize?.height != null
        ? sliderSize!.height!
              .clamp(sliderBounds.minHeight, sliderBounds.maxHeight)
              .toDouble()
        : defaultSliderHeight;
    final sliderElements = normalized.elementsIn(
      PlayerZone.slider,
      lyrics: lyrics,
    );
    var sliderZoneHeight = sliderBaseHeight;
    for (final id in sliderElements) {
      final box = normalized.elementBoxes[id];
      if (box != null && specFor(id).kind != MobilePlayerElementKind.marker) {
        sliderZoneHeight = math.max(
          sliderZoneHeight,
          (box.y ?? 0) + (box.h ?? specFor(id).defaultHeight),
        );
      }
    }

    final bottomWidth = zoneWidth(PlayerZone.bottom);
    final bottomElements = normalized.elementsIn(
      PlayerZone.bottom,
      lyrics: lyrics,
    );
    final bottomIsStock =
        listEquals(bottomElements, zoneElementIds(PlayerZone.bottom)) &&
        bottomElements.every((id) => !normalized.elementBoxes.containsKey(id));
    final bottomSize = normalized.sizes[PlayerZone.bottom];
    final bottomBounds = boundsFor(
      PlayerZone.bottom,
      contentWidth: contentWidth,
      availableHeight: available,
      lyrics: lyrics,
      timeHeight: timeHeight,
    );
    final bottomBaseHeight = bottomSize?.height != null
        ? bottomSize!.height!
              .clamp(bottomBounds.minHeight, MobilePlayerBounds.maxHeight)
              .toDouble()
        : bottomHeight;
    final bottomFinalHeight = bottomIsStock
        ? bottomBaseHeight
        : math.max(
            bottomBaseHeight,
            _buttonZoneRequiredHeight(
              zone: PlayerZone.bottom,
              elements: bottomElements,
              boxes: normalized.elementBoxes,
              zoneWidth: bottomWidth,
              contentWidth: contentWidth,
              baseRowHeight: math.min(bottomBaseHeight, bottomHeight),
            ),
          );

    final artworkSize = normalized.sizes[PlayerZone.artwork];
    final hasCustomArtwork =
        artworkSize != null &&
        (artworkSize.height != null || artworkSize.widthFraction != null);
    final artworkBounds = boundsFor(
      PlayerZone.artwork,
      contentWidth: contentWidth,
      availableHeight: available,
      lyrics: lyrics,
      timeHeight: timeHeight,
    );
    var artwork = !lyrics && order.contains(PlayerZone.artwork)
        ? (hasCustomArtwork
              ? (artworkSize.height ??
                        (artworkSize.widthFraction! * contentWidth))
                    .clamp(artworkBounds.minWidth, artworkBounds.maxWidth)
                    .toDouble()
              : math.min(contentWidth, artworkMax))
        : 0.0;

    final panelSize = normalized.sizes[PlayerZone.lyricsPanel];
    final hasCustomPanelHeight = panelSize?.height != null;
    final panelBounds = boundsFor(
      PlayerZone.lyricsPanel,
      contentWidth: contentWidth,
      availableHeight: available,
      lyrics: lyrics,
      timeHeight: timeHeight,
    );

    const gap = gapZone;
    double gaps() => gap * math.max(0, order.length - 1);

    double fixedSum({required bool includePanel}) {
      var sum = gaps();
      for (final zone in order) {
        if (zone == PlayerZone.artwork && !lyrics) continue;
        if (zone == PlayerZone.lyricsPanel && !includePanel) continue;
        sum += switch (zone) {
          PlayerZone.artwork => artwork,
          PlayerZone.data => dataHeight,
          PlayerZone.controls => controlsFinalHeight,
          PlayerZone.slider => sliderZoneHeight,
          PlayerZone.bottom => bottomFinalHeight,
          PlayerZone.lyricsPanel =>
            hasCustomPanelHeight
                ? panelSize!.height!
                      .clamp(panelBounds.minHeight, panelBounds.maxHeight)
                      .toDouble()
                : lyricsPanelMin,
        };
      }
      return sum;
    }

    final hasCustomPositions = normalized.hasCustomPositions;
    if (!lyrics && !hasCustomArtwork && !hasCustomPositions) {
      final nonArt = fixedSum(includePanel: false);
      if (artwork + nonArt > available) {
        final fits = math.max(artworkMin, available - nonArt);
        artwork = math.min(artwork, fits);
      }
    }

    double panelHeight = 0.0;
    if (lyrics) {
      if (hasCustomPanelHeight) {
        panelHeight = panelSize!.height!
            .clamp(panelBounds.minHeight, panelBounds.maxHeight)
            .toDouble();
      } else if (hasCustomPositions) {
        var minLowerTop = double.infinity;
        for (final zone in order) {
          if (zone == PlayerZone.lyricsPanel) continue;
          final zTop = normalized.sizes[zone]?.top;
          if (zTop != null && zTop < minLowerTop) minLowerTop = zTop;
        }
        if (minLowerTop.isFinite) {
          panelHeight = math.max(lyricsPanelMin, minLowerTop - gap);
        } else {
          final nonPanel = fixedSum(includePanel: false);
          panelHeight = math.max(lyricsPanelMin, available - nonPanel);
        }
      } else {
        final nonPanel = fixedSum(includePanel: false);
        panelHeight = math.max(lyricsPanelMin, available - nonPanel);
      }
    }

    double zoneHeight(PlayerZone zone) {
      switch (zone) {
        case PlayerZone.artwork:
          return artwork;
        case PlayerZone.data:
          return dataHeight;
        case PlayerZone.controls:
          return controlsFinalHeight;
        case PlayerZone.slider:
          return sliderZoneHeight;
        case PlayerZone.bottom:
          return bottomFinalHeight;
        case PlayerZone.lyricsPanel:
          return panelHeight;
      }
    }

    double resolvedWidth(PlayerZone zone) {
      if (zone == PlayerZone.artwork && !lyrics) return artwork;
      return zoneWidth(zone);
    }

    double resolvedLeft(PlayerZone zone, double width) {
      final customLeft = normalized.sizes[zone]?.leftFraction;
      if (customLeft != null) {
        return (customLeft * contentWidth)
            .clamp(0.0, math.max(0.0, contentWidth - width))
            .toDouble();
      }
      return (contentWidth - width) / 2;
    }

    final frames = <PlayerZone, ZoneFrame>{};
    final contentRects = <PlayerZone, Rect>{};
    final elements = <MobilePlayerElementId, PlayerElementPlacement>{};
    Rect? panelRect;

    if (hasCustomPositions) {
      // Размещаем зоны по их явным координатам `top`/`leftFraction`.
      // Если зона без `top`, она ставится сразу под предыдущей.
      final placed = <Rect>[];
      var fallbackCursor = 0.0;
      for (var i = 0; i < order.length; i++) {
        final zone = order[i];
        final height = zoneHeight(zone);
        final width = resolvedWidth(zone);
        final left = resolvedLeft(zone, width);
        final desiredTop =
            normalized.sizes[zone]?.top ??
            (zone == PlayerZone.lyricsPanel && i == 0 ? 0.0 : fallbackCursor);
        var rect = Rect.fromLTWH(
          left,
          desiredTop.clamp(0.0, MobilePlayerBounds.maxHeight),
          width,
          height,
        );
        // Разрешаем остаточные 2D-пересечения сдвигом вниз.
        var guard = 0;
        while (guard++ < order.length + 2) {
          var nextTop = rect.top;
          for (final other in placed) {
            final horizOverlap =
                rect.left < other.right - 0.5 && other.left < rect.right - 0.5;
            final vertOverlap =
                nextTop < other.bottom - 0.5 && other.top < nextTop + rect.height - 0.5;
            if (horizOverlap && vertOverlap) {
              nextTop = math.max(nextTop, other.bottom);
            }
          }
          if (nextTop == rect.top) break;
          rect = Rect.fromLTWH(rect.left, nextTop, rect.width, rect.height);
        }
        contentRects[zone] = rect;
        placed.add(rect);
        fallbackCursor = math.max(fallbackCursor, rect.bottom + gap);
      }
      final visualOrder = [...order]
        ..sort((a, b) => contentRects[a]!.top.compareTo(contentRects[b]!.top));
      for (final zone in visualOrder) {
        final rect = contentRects[zone]!;
        if (zone == PlayerZone.lyricsPanel) panelRect = rect;
        final zoneControls = zone == PlayerZone.controls
            ? _ControlsGeometry.forBox(
                rect.width,
                rect.height,
                rect.left,
                isDefaultWidth:
                    controlsSize?.widthFraction == null &&
                    controlsSize?.leftFraction == null,
                contentWidth: contentWidth,
              )
            : controls;
        _placeZone(
          state: normalized,
          zone: zone,
          rect: rect,
          contentWidth: contentWidth,
          lyrics: lyrics,
          titleHeight: titleHeight,
          artistHeight: artistHeight,
          timeHeight: timeHeight,
          defaultSliderHeight: defaultSliderHeight,
          hasCustomDataHeight: dataSize?.height != null,
          controls: zoneControls,
          controlsIsStock: controlsIsStock,
          bottomIsStock: bottomIsStock,
          visibility: visibility,
          out: elements,
        );
      }
      for (var i = 0; i < visualOrder.length; i++) {
        final zone = visualOrder[i];
        final content = contentRects[zone]!;
        var halfTop = i > 0 ? gap / 2 : 0.0;
        var halfBottom = i < visualOrder.length - 1 ? gap / 2 : 0.0;
        for (var j = 0; j < visualOrder.length; j++) {
          if (i == j) continue;
          final other = contentRects[visualOrder[j]]!;
          final horizOverlap =
              content.left < other.right - 0.5 &&
              other.left < content.right - 0.5;
          if (!horizOverlap) continue;
          if (other.bottom <= content.top + 0.5) {
            halfTop = math.min(
              halfTop,
              math.max(0.0, (content.top - other.bottom) / 2),
            );
          } else if (other.top >= content.bottom - 0.5) {
            halfBottom = math.min(
              halfBottom,
              math.max(0.0, (other.top - content.bottom) / 2),
            );
          }
        }
        frames[zone] = ZoneFrame(
          zone: zone,
          rect: Rect.fromLTRB(
            content.left,
            math.max(0.0, content.top - halfTop),
            content.right,
            content.bottom + halfBottom,
          ),
          content: content,
        );
      }
    } else {
      var total = gaps();
      for (final zone in order) {
        total += zoneHeight(zone);
      }
      final startY = pinnedStartY ?? math.max(0.0, available - total);
      var cursor = startY;
      for (var i = 0; i < order.length; i++) {
        final zone = order[i];
        final height = zoneHeight(zone);
        final width = resolvedWidth(zone);
        final left = resolvedLeft(zone, width);
        final rect = Rect.fromLTWH(left, cursor, width, height);
        contentRects[zone] = rect;
        if (zone == PlayerZone.lyricsPanel) {
          panelRect = rect;
        }
        _placeZone(
          state: normalized,
          zone: zone,
          rect: rect,
          contentWidth: contentWidth,
          lyrics: lyrics,
          titleHeight: titleHeight,
          artistHeight: artistHeight,
          timeHeight: timeHeight,
          defaultSliderHeight: defaultSliderHeight,
          hasCustomDataHeight: dataSize?.height != null,
          controls: zone == PlayerZone.controls
              ? _ControlsGeometry.forBox(
                  rect.width,
                  rect.height,
                  rect.left,
                  isDefaultWidth:
                      controlsSize?.widthFraction == null &&
                      controlsSize?.leftFraction == null,
                  contentWidth: contentWidth,
                )
              : controls,
          controlsIsStock: controlsIsStock,
          bottomIsStock: bottomIsStock,
          visibility: visibility,
          out: elements,
        );
        cursor += height;
        if (i < order.length - 1) {
          cursor += gap;
        }
      }

      for (var i = 0; i < order.length; i++) {
        final zone = order[i];
        final content = contentRects[zone]!;
        frames[zone] = ZoneFrame(
          zone: zone,
          rect: Rect.fromLTRB(
            content.left,
            i > 0 ? content.top - gap / 2 : content.top,
            content.right,
            i < order.length - 1 ? content.bottom + gap / 2 : content.bottom,
          ),
          content: content,
        );
      }
    }

    // Помечаем скрытыми все элементы, не размещённые ни в одной активной зоне
    // (включая удалённые кнопки и неиспользуемые extraActionElementIds).
    for (final id in MobilePlayerElementId.values) {
      elements.putIfAbsent(
        id,
        () => PlayerElementPlacement(
          variant: specFor(id).defaultVariant,
          visible: false,
          x: 0,
          y: 0,
          w: specFor(id).defaultWidth,
          h: id == MobilePlayerElementId.lyricsPanel
              ? 280
              : specFor(id).defaultHeight,
        ),
      );
    }

    return PlayerZoneComposition(
      layout: MobilePlayerLayout(
        template: MobilePlayerLayoutTemplate.custom,
        elements: Map.unmodifiable(elements),
        independentActions: !bottomIsStock,
        zones: normalized,
      ),
      frames: Map.unmodifiable(frames),
      contentWidth: contentWidth,
      availableHeight: available,
      lyricsPanelRect: panelRect,
    );
  }

  static void _placeZone({
    required PlayerZoneState state,
    required PlayerZone zone,
    required Rect rect,
    required double contentWidth,
    required bool lyrics,
    required double titleHeight,
    required double artistHeight,
    required double timeHeight,
    required double defaultSliderHeight,
    required bool hasCustomDataHeight,
    required _ControlsGeometry controls,
    required bool controlsIsStock,
    required bool bottomIsStock,
    required Map<MobilePlayerElementId, bool> visibility,
    required Map<MobilePlayerElementId, PlayerElementPlacement> out,
  }) {
    PlayerElementPlacement place(
      MobilePlayerElementId id, {
      required double x,
      required double y,
      required double w,
      required double h,
      bool? autoHeightOverride,
    }) {
      final style = state.effectiveStyle(zone, id, lyrics: lyrics);
      final spec = specFor(id);
      return PlayerElementPlacement(
        variant: style.variant,
        visible: visibility[id] ?? true,
        x: x,
        y: y,
        w: w,
        h: h,
        align: spec.supportsAlign ? style.align : null,
        overflow: spec.supportsOverflow ? style.overflow : null,
        timeMode: spec.supportsTimeMode ? style.timeMode : null,
        autoHeight: autoHeightOverride ?? style.autoHeight,
      );
    }

    final leftFrac = contentWidth <= 0 ? 0.0 : rect.left / contentWidth;
    final widthFrac = contentWidth <= 0 ? 1.0 : rect.width / contentWidth;
    final activeIds = state.elementsIn(zone, lyrics: lyrics);

    switch (zone) {
      case PlayerZone.artwork:
        if (!activeIds.contains(MobilePlayerElementId.artwork)) return;
        final side = math.min(rect.width, rect.height);
        final width = contentWidth <= 0 ? 0.0 : side / contentWidth;
        out[MobilePlayerElementId.artwork] = place(
          MobilePlayerElementId.artwork,
          x: (leftFrac + (widthFrac - width) / 2).clamp(0.0, 1.0 - width),
          y: rect.top + (rect.height - side) / 2,
          w: width,
          h: side,
        );
      case PlayerZone.data:
        final hasArt = lyrics && activeIds.contains(MobilePlayerElementId.artwork);
        final hasTitle = activeIds.contains(MobilePlayerElementId.title);
        final hasArtist = activeIds.contains(MobilePlayerElementId.artist);
        if (lyrics && hasArt) {
          final miniArtSide = math
              .min(rect.height, math.max(48.0, rect.width * 0.21))
              .clamp(48.0, math.min(rect.height, rect.width * 0.34))
              .toDouble();
          const artGap = 12.0;
          final textLeft = rect.left + miniArtSide + artGap;
          final textWidth = math.max(48.0, rect.right - textLeft);
          final useMeasured = !hasCustomDataHeight;
          final pairHeight =
              (hasTitle ? titleHeight : 0.0) +
              (hasArtist ? artistHeight : 0.0) +
              (hasTitle && hasArtist ? 2.0 : 0.0);
          final blockTitleH = hasTitle
              ? (useMeasured
                    ? math.max(16.0, titleHeight)
                    : math.max(16.0, hasArtist ? rect.height * 0.54 : rect.height))
              : 0.0;
          final blockArtistH = hasArtist
              ? (useMeasured
                    ? math.max(16.0, artistHeight)
                    : math.max(16.0, rect.height - blockTitleH))
              : 0.0;
          final textTop = useMeasured
              ? rect.top + math.max(0.0, (rect.height - pairHeight) / 2)
              : rect.top;
          final artBox = state.elementBoxes[MobilePlayerElementId.artwork];
          final artW = artBox?.w != null
              ? (artBox!.w! * rect.width).clamp(48.0, rect.width)
              : miniArtSide;
          final artH = artBox?.h != null
              ? artBox!.h!.clamp(48.0, rect.height)
              : miniArtSide;
          final artX = artBox?.x != null
              ? rect.left + (artBox!.x! * rect.width).clamp(0.0, rect.width - artW)
              : rect.left;
          final artY = artBox?.y != null
              ? rect.top + artBox!.y!.clamp(0.0, math.max(0.0, rect.height - artH))
              : rect.top + (rect.height - artH) / 2;
          out[MobilePlayerElementId.artwork] = place(
            MobilePlayerElementId.artwork,
            x: artX / contentWidth,
            y: artY,
            w: artW / contentWidth,
            h: artH,
          );
          if (hasTitle) {
            final tBox = state.elementBoxes[MobilePlayerElementId.title];
            final tw = tBox?.w != null
                ? (tBox!.w! * rect.width).clamp(56.0, rect.width)
                : textWidth;
            final th = tBox?.h != null
                ? tBox!.h!.clamp(16.0, MobilePlayerBounds.maxHeight)
                : blockTitleH;
            final tx = tBox?.x != null
                ? rect.left + (tBox!.x! * rect.width).clamp(0.0, rect.width - tw)
                : textLeft;
            final ty = tBox?.y != null ? rect.top + tBox!.y! : textTop;
            out[MobilePlayerElementId.title] = place(
              MobilePlayerElementId.title,
              x: tx / contentWidth,
              y: ty,
              w: tw / contentWidth,
              h: th,
              autoHeightOverride:
                  hasCustomDataHeight || tBox?.h != null ? false : null,
            );
          }
          if (hasArtist) {
            final aBox = state.elementBoxes[MobilePlayerElementId.artist];
            final aw = aBox?.w != null
                ? (aBox!.w! * rect.width).clamp(56.0, rect.width)
                : textWidth;
            final ah = aBox?.h != null
                ? aBox!.h!.clamp(16.0, MobilePlayerBounds.maxHeight)
                : blockArtistH;
            final ax = aBox?.x != null
                ? rect.left + (aBox!.x! * rect.width).clamp(0.0, rect.width - aw)
                : textLeft;
            final ay = aBox?.y != null
                ? rect.top + aBox!.y!
                : textTop + blockTitleH + (useMeasured && hasTitle ? 2 : 0);
            out[MobilePlayerElementId.artist] = place(
              MobilePlayerElementId.artist,
              x: ax / contentWidth,
              y: ay,
              w: aw / contentWidth,
              h: ah,
              autoHeightOverride:
                  hasCustomDataHeight || aBox?.h != null ? false : null,
            );
          }
          return;
        }
        final titleStyle = state.effectiveStyle(
          zone,
          MobilePlayerElementId.title,
          lyrics: lyrics,
        );
        final defaultTitleH = titleHeight > 0
            ? titleHeight
            : titleStyle.variant == PlayerElementVariants.titleTwoLines
            ? titleTwoLinesHeight
            : titleHeightDefault;
        final blockTitleH = hasTitle
            ? (hasCustomDataHeight
                  ? math.max(
                      16.0,
                      hasArtist
                          ? rect.height *
                                (defaultTitleH /
                                    math.max(1.0, defaultTitleH + artistHeight))
                          : rect.height,
                    )
                  : defaultTitleH)
            : 0.0;
        final blockArtistH = hasArtist
            ? (hasCustomDataHeight
                  ? math.max(16.0, rect.height - blockTitleH)
                  : artistHeight)
            : 0.0;
        if (hasTitle) {
          final tBox = state.elementBoxes[MobilePlayerElementId.title];
          final tw = tBox?.w != null
              ? (tBox!.w! * rect.width).clamp(56.0, rect.width)
              : rect.width;
          final th = tBox?.h != null
              ? tBox!.h!.clamp(16.0, MobilePlayerBounds.maxHeight)
              : blockTitleH;
          final tx = tBox?.x != null
              ? rect.left + (tBox!.x! * rect.width).clamp(0.0, rect.width - tw)
              : rect.left;
          final ty = tBox?.y != null ? rect.top + tBox!.y! : rect.top;
          out[MobilePlayerElementId.title] = place(
            MobilePlayerElementId.title,
            x: tx / contentWidth,
            y: ty,
            w: tw / contentWidth,
            h: th,
            autoHeightOverride:
                hasCustomDataHeight || tBox?.h != null ? false : null,
          );
        }
        if (hasArtist) {
          final aBox = state.elementBoxes[MobilePlayerElementId.artist];
          final aw = aBox?.w != null
              ? (aBox!.w! * rect.width).clamp(56.0, rect.width)
              : rect.width;
          final ah = aBox?.h != null
              ? aBox!.h!.clamp(16.0, MobilePlayerBounds.maxHeight)
              : blockArtistH;
          final ax = aBox?.x != null
              ? rect.left + (aBox!.x! * rect.width).clamp(0.0, rect.width - aw)
              : rect.left;
          final ay = aBox?.y != null
              ? rect.top + aBox!.y!
              : rect.top + blockTitleH;
          out[MobilePlayerElementId.artist] = place(
            MobilePlayerElementId.artist,
            x: ax / contentWidth,
            y: ay,
            w: aw / contentWidth,
            h: ah,
            autoHeightOverride:
                hasCustomDataHeight || aBox?.h != null ? false : null,
          );
        }
      case PlayerZone.controls:
        if (controlsIsStock) {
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
        } else {
          final local = layoutButtonZoneElements(
            zone: PlayerZone.controls,
            elements: activeIds,
            boxes: state.elementBoxes,
            zoneWidth: rect.width,
            zoneHeight: rect.height,
            contentWidth: contentWidth,
            rowHeight: math.min(rect.height, controlsHeight),
          );
          for (final entry in local.entries) {
            final r = entry.value.shift(rect.topLeft);
            out[entry.key] = place(
              entry.key,
              x: r.left / contentWidth,
              y: r.top,
              w: r.width / contentWidth,
              h: r.height,
            );
          }
        }
      case PlayerZone.slider:
        final isDefaultHeight = (rect.height - defaultSliderHeight).abs() < 0.5;
        final double trackY;
        final double timeY;
        if (isDefaultHeight) {
          trackY =
              rect.top +
              sliderTopPadding +
              sliderTrackHeight / 2 -
              sliderTrackSlotHeight / 2;
          timeY =
              rect.top + sliderTopPadding + sliderTrackHeight + sliderTrackGap;
        } else {
          final extra = math.max(
            0.0,
            rect.height - sliderTrackSlotHeight - timeHeight,
          );
          final topGap = extra * 0.45;
          trackY = rect.top + topGap;
          timeY = rect.bottom - timeHeight;
        }
        if (activeIds.contains(MobilePlayerElementId.track)) {
          final tBox = state.elementBoxes[MobilePlayerElementId.track];
          final tw = tBox?.w != null
              ? (tBox!.w! * rect.width).clamp(136.0, rect.width)
              : rect.width;
          final th = tBox?.h != null
              ? tBox!.h!.clamp(48.0, MobilePlayerBounds.maxHeight)
              : sliderTrackSlotHeight;
          final tx = tBox?.x != null
              ? rect.left + (tBox!.x! * rect.width).clamp(0.0, rect.width - tw)
              : rect.left;
          final ty = tBox?.y != null ? rect.top + tBox!.y! : trackY;
          out[MobilePlayerElementId.track] = place(
            MobilePlayerElementId.track,
            x: tx / contentWidth,
            y: ty,
            w: tw / contentWidth,
            h: th,
          );
        }
        if (activeIds.contains(MobilePlayerElementId.marker)) {
          out[MobilePlayerElementId.marker] = place(
            MobilePlayerElementId.marker,
            x: 0,
            y: 0,
            w: 0.05,
            h: 24,
          );
        }
        final elapsedStyle = state.effectiveStyle(
          zone,
          MobilePlayerElementId.elapsed,
          lyrics: lyrics,
        );
        final remainingStyle = state.effectiveStyle(
          zone,
          MobilePlayerElementId.remaining,
          lyrics: lyrics,
        );
        final isStockTime =
            elapsedStyle.variant == PlayerElementVariants.timeCompact &&
            remainingStyle.variant == PlayerElementVariants.timeDuration &&
            (remainingStyle.timeMode ?? PlayerElementVariants.timeDuration) ==
                PlayerElementVariants.timeDuration &&
            (rect.width - contentWidth).abs() < 1.0;
        final double insetPx;
        final double slotWidthPx;
        if (isStockTime) {
          insetPx = sliderTimeInset;
          slotWidthPx = contentWidth * 0.25;
        } else {
          insetPx = math.min(sliderTimeInset, rect.width * 0.04);
          final maxEach = math.max(48.0, (rect.width - insetPx * 2 - 8) / 2);
          final desired =
              elapsedStyle.variant == PlayerElementVariants.timeLabeled
              ? rect.width * 0.46
              : rect.width * 0.36;
          slotWidthPx = desired.clamp(math.min(48.0, maxEach), maxEach);
        }
        if (activeIds.contains(MobilePlayerElementId.elapsed)) {
          final eBox = state.elementBoxes[MobilePlayerElementId.elapsed];
          final ew = eBox?.w != null
              ? (eBox!.w! * rect.width).clamp(48.0, rect.width)
              : slotWidthPx;
          final eh = eBox?.h != null
              ? eBox!.h!.clamp(16.0, MobilePlayerBounds.maxHeight)
              : timeHeight;
          final ex = eBox?.x != null
              ? rect.left + (eBox!.x! * rect.width).clamp(0.0, rect.width - ew)
              : rect.left + insetPx;
          final ey = eBox?.y != null ? rect.top + eBox!.y! : timeY;
          out[MobilePlayerElementId.elapsed] = place(
            MobilePlayerElementId.elapsed,
            x: ex / contentWidth,
            y: ey,
            w: ew / contentWidth,
            h: eh,
            autoHeightOverride: eBox?.h != null ? false : null,
          );
        }
        if (activeIds.contains(MobilePlayerElementId.remaining)) {
          final rBox = state.elementBoxes[MobilePlayerElementId.remaining];
          final rw = rBox?.w != null
              ? (rBox!.w! * rect.width).clamp(48.0, rect.width)
              : slotWidthPx;
          final rh = rBox?.h != null
              ? rBox!.h!.clamp(16.0, MobilePlayerBounds.maxHeight)
              : timeHeight;
          final rx = rBox?.x != null
              ? rect.left + (rBox!.x! * rect.width).clamp(0.0, rect.width - rw)
              : rect.left + rect.width - rw - insetPx;
          final ry = rBox?.y != null ? rect.top + rBox!.y! : timeY;
          out[MobilePlayerElementId.remaining] = place(
            MobilePlayerElementId.remaining,
            x: rx / contentWidth,
            y: ry,
            w: rw / contentWidth,
            h: rh,
            autoHeightOverride: rBox?.h != null ? false : null,
          );
        }
      case PlayerZone.bottom:
        if (bottomIsStock) {
          const ids = [
            MobilePlayerElementId.repeat,
            MobilePlayerElementId.lyrics,
            MobilePlayerElementId.queue,
            MobilePlayerElementId.more,
          ];
          final slotW = widthFrac / 4;
          for (var i = 0; i < ids.length; i++) {
            out[ids[i]] = place(
              ids[i],
              x: leftFrac + i * slotW,
              y: rect.top,
              w: slotW,
              h: rect.height,
            );
          }
        } else {
          final local = layoutButtonZoneElements(
            zone: PlayerZone.bottom,
            elements: activeIds,
            boxes: state.elementBoxes,
            zoneWidth: rect.width,
            zoneHeight: rect.height,
            contentWidth: contentWidth,
            rowHeight: math.min(rect.height, bottomHeight),
          );
          for (final entry in local.entries) {
            final r = entry.value.shift(rect.topLeft);
            out[entry.key] = place(
              entry.key,
              x: r.left / contentWidth,
              y: r.top,
              w: r.width / contentWidth,
              h: r.height,
            );
          }
        }
      case PlayerZone.lyricsPanel:
        if (!activeIds.contains(MobilePlayerElementId.lyricsPanel)) return;
        out[MobilePlayerElementId.lyricsPanel] = place(
          MobilePlayerElementId.lyricsPanel,
          x: leftFrac,
          y: rect.top,
          w: widthFrac,
          h: rect.height,
        );
    }
  }
}

/// Горизонтальная геометрия транспортной строки. При стандартной ширине
/// повторяет штатные пропорции 5/56/10/170/10/56/5; при уменьшении ширины
/// сохраняет минимум 48 dp на каждую кнопку.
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

  factory _ControlsGeometry.forBox(
    double zoneWidth,
    double? heightOverride,
    double zoneLeft, {
    required bool isDefaultWidth,
    required double contentWidth,
  }) {
    if (isDefaultWidth) {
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
        height: heightOverride ?? PlayerZoneComposer.controlsHeight * scale,
        previousLeft: left + edge,
        previousWidth: side,
        playLeft: left + edge + side + gap,
        playWidth: play,
        nextLeft: left + edge + side + gap + play + gap,
        nextWidth: side,
      );
    }
    const minBtn = 48.0;
    final ratio = (zoneWidth / PlayerZoneComposer.transportBaseWidth).clamp(
      0.0,
      1.0,
    );
    var gap = PlayerZoneComposer.transportGap * ratio;
    var side = math.max(minBtn, PlayerZoneComposer.transportSide * ratio);
    var play = zoneWidth - 2 * side - 2 * gap;
    if (play < minBtn) {
      gap = math.max(2.0, (zoneWidth - 3 * minBtn) / 2).clamp(2.0, 10.0);
      side = minBtn;
      play = math.max(minBtn, zoneWidth - 2 * side - 2 * gap);
    }
    final rowTotal = 2 * side + play + 2 * gap;
    final start = zoneLeft + (zoneWidth - rowTotal) / 2;
    return _ControlsGeometry(
      height: heightOverride ?? PlayerZoneComposer.controlsHeight * ratio,
      previousLeft: start,
      previousWidth: side,
      playLeft: start + side + gap,
      playWidth: play,
      nextLeft: start + side + gap + play + gap,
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
