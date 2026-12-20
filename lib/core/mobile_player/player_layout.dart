// lib/core/mobile_player/player_layout.dart
//
// Контракт пользовательской раскладки мобильного плеера.
//
// Начиная с версии 2 раскладка использует свободную геометрию: `x` и `w`
// хранятся долями ширины контентной области, `y` и `h` — в dp. Горизонталь
// масштабируется вместе с экраном, вертикаль остаётся физической. Модель не
// знает о виджетах: её используют и рендер плеера, и редактор, поэтому одна и
// та же геометрия считается в обоих местах.
//
// Формат хранения — JSON в настройке `mobile_player_layout`. Версия 1
// (восемь колонок и строки по 8 dp) мигрирует при чтении: горизонтальные
// значения делятся на 8, вертикальные умножаются на 8. Все записи проходят
// через [MobilePlayerLayout.sanitized]: повреждённый элемент получает
// штатное размещение, неизвестный вариант — штатный вариант своего
// элемента, пересечения разрешаются сдвигом вниз.

import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'player_zone_layout.dart';

/// Границы свободной геометрии. `referenceWidth` нужен только для пересчёта
/// минимальных размеров в доли ширины и для миграции старых записей.
abstract final class MobilePlayerBounds {
  static const double referenceWidth = 360;
  static const double maxHeight = 1920;
  static const int legacyColumns = 8;
  static const double legacyRowHeight = 8;
  static const double contentPadding = 24;

  /// Шаг вспомогательной сетки и кнопок точного сдвига.
  static const double gridStep = 8;

  /// Порог магнитного доведения при отпускании.
  static const double snapThreshold = 6;
}

/// Стабильные идентификаторы элементов. Строки в JSON не меняются: по ним
/// читаются сохранённые раскладки.
enum MobilePlayerElementId {
  artwork('artwork'),
  title('title'),
  artist('artist'),
  previous('previous'),
  playPause('play_pause'),
  next('next'),
  repeat('repeat'),
  lyrics('lyrics'),
  queue('queue'),
  more('more'),
  track('track'),
  marker('marker'),
  elapsed('elapsed'),
  remaining('remaining'),
  lyricsPanel('lyrics_panel'),
  shuffle('shuffle'),
  sleepTimer('sleep_timer'),
  details('details'),
  addToPlaylist('add_to_playlist'),
  editLyrics('edit_lyrics'),
  download('download');

  const MobilePlayerElementId(this.id);

  final String id;

  static MobilePlayerElementId? fromId(String id) {
    for (final value in values) {
      if (value.id == id) return value;
    }
    return null;
  }
}

/// Тип элемента определяет, какие параметры к нему применимы.
enum MobilePlayerElementKind {
  artwork,
  title,
  artist,
  control,
  track,
  marker,
  time,
  panel,
}

/// Допустимые варианты оформления. Идентификаторы стабильны и хранятся
/// в JSON; отображаемые названия живут в l10n.
abstract final class PlayerElementVariants {
  // Обложка.
  static const artworkSquare = 'square';
  static const artworkFrame = 'frame';
  static const artworkCard = 'card';
  static const artworkCircle = 'circle';

  // Название.
  static const titleLargeCenter = 'large_center';
  static const titleCompactLeft = 'compact_left';
  static const titleTwoLines = 'two_lines';
  static const titleBadge = 'badge';

  // Исполнитель.
  static const artistCenter = 'center';
  static const artistCompactLeft = 'compact_left';
  static const artistSecondary = 'secondary';

  // Предыдущий / следующий.
  static const navDarkCircle = 'dark_circle';
  static const navOutlineSquare = 'outline_square';
  static const navAccentSquare = 'accent_square';
  static const navFilledSquare = 'filled_square';
  static const navArrowBare = 'arrow_bare';

  // Воспроизведение / пауза.
  static const playCapsule = 'capsule';
  static const playCircle = 'circle';
  static const playTallCapsule = 'tall_capsule';
  static const playBare = 'bare';
  static const playAccentSquare = 'accent_square';

  /// Кнопки повтор/текст/очередь/ещё без подложки.
  static const controlIconOnly = 'icon_only';

  // Дополнительные кнопки действий.
  static const actionCircle = 'circle';
  static const actionOutlineSquare = 'outline_square';
  static const actionPill = 'pill';

  // Повтор.
  static const repeatCircle = 'circle';
  static const repeatOutlineSquare = 'outline_square';
  static const repeatPill = 'pill';

  // Текст песни.
  static const lyricsQuotesCircle = 'quotes_circle';
  static const lyricsOutline = 'outline';
  static const lyricsPill = 'pill';

  // Очередь.
  static const queueWidePill = 'wide_pill';
  static const queueCompactCircle = 'compact_circle';
  static const queuePill = 'pill';

  // Ещё.
  static const moreCircleDots = 'circle_dots';
  static const moreOutlineSquare = 'outline_square';
  static const morePill = 'pill';

  // Дорожка.
  static const trackSplitBar = 'split_bar';
  static const trackThinLine = 'thin_line';
  static const trackFilledCapsule = 'filled_capsule';
  static const trackSegments = 'segments';
  static const trackWave = 'wave';
  static const trackTicks = 'ticks';
  static const trackAmplitude = 'amplitude';

  // Маркер.
  static const markerBar = 'bar';
  static const markerDot = 'dot';
  static const markerRing = 'ring';
  static const markerCapsule = 'capsule';
  static const markerTouchOnly = 'touch_only';

  // Время.
  static const timeCompact = 'compact';
  static const timeLabeled = 'labeled';
  static const timeDuration = 'duration';
  static const timeRemaining = 'remaining';
  static const timePill = 'pill';
  static const lyricsPanelCompact = 'compact';

  // Выравнивание.
  static const alignLeft = 'left';
  static const alignCenter = 'center';
  static const alignRight = 'right';

  // Переполнение однострочного названия.
  static const overflowScroll = 'scroll';
  static const overflowEllipsis = 'ellipsis';
}

/// Паспорт элемента каталога: тип, варианты, минимумы и применимые
/// параметры. Таблица — единственный источник истины для редактора.
@immutable
class PlayerElementSpec {
  const PlayerElementSpec({
    required this.kind,
    required this.variants,
    required this.defaultVariant,
    required this.minWidth,
    required this.minHeight,
    this.defaultWidth = 0.25,
    this.defaultHeight = 64,
    this.supportsAlign = false,
    this.defaultAlign = PlayerElementVariants.alignCenter,
    this.supportsOverflow = false,
    this.defaultOverflow = PlayerElementVariants.overflowEllipsis,
    this.supportsTimeMode = false,
    this.supportsAutoHeight = false,
  });

  final MobilePlayerElementKind kind;
  final List<String> variants;
  final String defaultVariant;

  /// Минимальная ширина в dp. Пересчитывается в долю ширины при проверке.
  final double minWidth;

  /// Минимальная высота в dp.
  final double minHeight;

  /// Ширина по умолчанию — доля ширины контента.
  final double defaultWidth;

  /// Высота по умолчанию в dp.
  final double defaultHeight;

  final bool supportsAlign;
  final String defaultAlign;
  final bool supportsOverflow;
  final String defaultOverflow;
  final bool supportsTimeMode;

  /// Для текста: высота измеряется по содержимому, пока пользователь не
  /// зафиксирует её вручную.
  final bool supportsAutoHeight;

  bool get resizable => kind != MobilePlayerElementKind.marker;
  bool get draggable => kind != MobilePlayerElementKind.marker;
}

const Map<MobilePlayerElementId, PlayerElementSpec> kPlayerElementSpecs = {
  MobilePlayerElementId.lyricsPanel: PlayerElementSpec(
    kind: MobilePlayerElementKind.panel,
    variants: ['panel', PlayerElementVariants.lyricsPanelCompact],
    defaultVariant: 'panel',
    minWidth: 120,
    minHeight: 112,
    defaultWidth: 1,
    defaultHeight: 280,
  ),
  MobilePlayerElementId.artwork: PlayerElementSpec(
    kind: MobilePlayerElementKind.artwork,
    variants: [
      PlayerElementVariants.artworkSquare,
      PlayerElementVariants.artworkFrame,
      PlayerElementVariants.artworkCard,
      PlayerElementVariants.artworkCircle,
    ],
    defaultVariant: PlayerElementVariants.artworkSquare,
    minWidth: 64,
    minHeight: 64,
    defaultWidth: 1,
    defaultHeight: 312,
  ),
  MobilePlayerElementId.title: PlayerElementSpec(
    kind: MobilePlayerElementKind.title,
    variants: [
      PlayerElementVariants.titleLargeCenter,
      PlayerElementVariants.titleCompactLeft,
      PlayerElementVariants.titleTwoLines,
      PlayerElementVariants.titleBadge,
    ],
    defaultVariant: PlayerElementVariants.titleLargeCenter,
    minWidth: 56,
    minHeight: 16,
    defaultWidth: 1,
    defaultHeight: 32,
    supportsAlign: true,
    supportsOverflow: true,
    supportsAutoHeight: true,
  ),
  MobilePlayerElementId.artist: PlayerElementSpec(
    kind: MobilePlayerElementKind.artist,
    variants: [
      PlayerElementVariants.artistCenter,
      PlayerElementVariants.artistCompactLeft,
      PlayerElementVariants.artistSecondary,
    ],
    defaultVariant: PlayerElementVariants.artistCenter,
    minWidth: 56,
    minHeight: 16,
    defaultWidth: 1,
    defaultHeight: 24,
    supportsAlign: true,
    supportsAutoHeight: true,
  ),
  MobilePlayerElementId.previous: PlayerElementSpec(
    kind: MobilePlayerElementKind.control,
    variants: [
      PlayerElementVariants.navDarkCircle,
      PlayerElementVariants.navOutlineSquare,
      PlayerElementVariants.navAccentSquare,
      PlayerElementVariants.navArrowBare,
    ],
    defaultVariant: PlayerElementVariants.navDarkCircle,
    minWidth: 48,
    minHeight: 48,
    defaultWidth: 0.25,
    defaultHeight: 64,
  ),
  MobilePlayerElementId.playPause: PlayerElementSpec(
    kind: MobilePlayerElementKind.control,
    variants: [
      PlayerElementVariants.playCapsule,
      PlayerElementVariants.playCircle,
      PlayerElementVariants.playTallCapsule,
      PlayerElementVariants.playBare,
      PlayerElementVariants.playAccentSquare,
    ],
    defaultVariant: PlayerElementVariants.playCapsule,
    minWidth: 48,
    minHeight: 48,
    defaultWidth: 0.5,
    defaultHeight: 64,
  ),
  MobilePlayerElementId.next: PlayerElementSpec(
    kind: MobilePlayerElementKind.control,
    variants: [
      PlayerElementVariants.navDarkCircle,
      PlayerElementVariants.navFilledSquare,
      PlayerElementVariants.navOutlineSquare,
      PlayerElementVariants.navAccentSquare,
      PlayerElementVariants.navArrowBare,
    ],
    defaultVariant: PlayerElementVariants.navDarkCircle,
    minWidth: 48,
    minHeight: 48,
    defaultWidth: 0.25,
    defaultHeight: 64,
  ),
  MobilePlayerElementId.repeat: PlayerElementSpec(
    kind: MobilePlayerElementKind.control,
    variants: [
      PlayerElementVariants.repeatCircle,
      PlayerElementVariants.repeatOutlineSquare,
      PlayerElementVariants.repeatPill,
      PlayerElementVariants.controlIconOnly,
    ],
    defaultVariant: PlayerElementVariants.repeatCircle,
    minWidth: 48,
    minHeight: 48,
    defaultWidth: 0.25,
    defaultHeight: 64,
  ),
  MobilePlayerElementId.lyrics: PlayerElementSpec(
    kind: MobilePlayerElementKind.control,
    variants: [
      PlayerElementVariants.lyricsQuotesCircle,
      PlayerElementVariants.lyricsOutline,
      PlayerElementVariants.lyricsPill,
      PlayerElementVariants.controlIconOnly,
    ],
    defaultVariant: PlayerElementVariants.lyricsQuotesCircle,
    minWidth: 48,
    minHeight: 48,
    defaultWidth: 0.25,
    defaultHeight: 64,
  ),
  MobilePlayerElementId.queue: PlayerElementSpec(
    kind: MobilePlayerElementKind.control,
    variants: [
      PlayerElementVariants.queueWidePill,
      PlayerElementVariants.queueCompactCircle,
      PlayerElementVariants.queuePill,
      PlayerElementVariants.controlIconOnly,
    ],
    defaultVariant: PlayerElementVariants.queueWidePill,
    minWidth: 48,
    minHeight: 48,
    defaultWidth: 0.5,
    defaultHeight: 64,
  ),
  MobilePlayerElementId.more: PlayerElementSpec(
    kind: MobilePlayerElementKind.control,
    variants: [
      PlayerElementVariants.moreCircleDots,
      PlayerElementVariants.moreOutlineSquare,
      PlayerElementVariants.morePill,
      PlayerElementVariants.controlIconOnly,
    ],
    defaultVariant: PlayerElementVariants.moreCircleDots,
    minWidth: 48,
    minHeight: 48,
    defaultWidth: 0.25,
    defaultHeight: 64,
  ),
  MobilePlayerElementId.track: PlayerElementSpec(
    kind: MobilePlayerElementKind.track,
    variants: [
      PlayerElementVariants.trackSplitBar,
      PlayerElementVariants.trackThinLine,
      PlayerElementVariants.trackFilledCapsule,
      PlayerElementVariants.trackSegments,
      PlayerElementVariants.trackWave,
      PlayerElementVariants.trackTicks,
      PlayerElementVariants.trackAmplitude,
    ],
    defaultVariant: PlayerElementVariants.trackSplitBar,
    minWidth: 136,
    minHeight: 48,
    defaultWidth: 1,
    defaultHeight: 48,
  ),
  MobilePlayerElementId.marker: PlayerElementSpec(
    kind: MobilePlayerElementKind.marker,
    variants: [
      PlayerElementVariants.markerBar,
      PlayerElementVariants.markerDot,
      PlayerElementVariants.markerRing,
      PlayerElementVariants.markerCapsule,
      PlayerElementVariants.markerTouchOnly,
    ],
    defaultVariant: PlayerElementVariants.markerBar,
    minWidth: 1,
    minHeight: 1,
    defaultWidth: 0.05,
    defaultHeight: 24,
  ),
  MobilePlayerElementId.elapsed: PlayerElementSpec(
    kind: MobilePlayerElementKind.time,
    variants: [
      PlayerElementVariants.timeCompact,
      PlayerElementVariants.timeLabeled,
      PlayerElementVariants.timePill,
    ],
    defaultVariant: PlayerElementVariants.timeCompact,
    minWidth: 48,
    minHeight: 16,
    defaultWidth: 0.25,
    defaultHeight: 24,
    supportsAlign: true,
    defaultAlign: PlayerElementVariants.alignLeft,
    supportsAutoHeight: true,
  ),
  MobilePlayerElementId.remaining: PlayerElementSpec(
    kind: MobilePlayerElementKind.time,
    variants: [
      PlayerElementVariants.timeDuration,
      PlayerElementVariants.timeRemaining,
      PlayerElementVariants.timePill,
    ],
    defaultVariant: PlayerElementVariants.timeDuration,
    minWidth: 48,
    minHeight: 16,
    defaultWidth: 0.25,
    defaultHeight: 24,
    supportsAlign: true,
    defaultAlign: PlayerElementVariants.alignRight,
    supportsTimeMode: true,
    supportsAutoHeight: true,
  ),
  MobilePlayerElementId.shuffle: PlayerElementSpec(
    kind: MobilePlayerElementKind.control,
    variants: [
      PlayerElementVariants.actionCircle,
      PlayerElementVariants.actionOutlineSquare,
      PlayerElementVariants.actionPill,
      PlayerElementVariants.controlIconOnly,
    ],
    defaultVariant: PlayerElementVariants.actionCircle,
    minWidth: 48,
    minHeight: 48,
    defaultWidth: 0.25,
    defaultHeight: 64,
  ),
  MobilePlayerElementId.sleepTimer: PlayerElementSpec(
    kind: MobilePlayerElementKind.control,
    variants: [
      PlayerElementVariants.actionCircle,
      PlayerElementVariants.actionOutlineSquare,
      PlayerElementVariants.actionPill,
      PlayerElementVariants.controlIconOnly,
    ],
    defaultVariant: PlayerElementVariants.actionCircle,
    minWidth: 48,
    minHeight: 48,
    defaultWidth: 0.25,
    defaultHeight: 64,
  ),
  MobilePlayerElementId.details: PlayerElementSpec(
    kind: MobilePlayerElementKind.control,
    variants: [
      PlayerElementVariants.actionCircle,
      PlayerElementVariants.actionOutlineSquare,
      PlayerElementVariants.actionPill,
      PlayerElementVariants.controlIconOnly,
    ],
    defaultVariant: PlayerElementVariants.actionCircle,
    minWidth: 48,
    minHeight: 48,
    defaultWidth: 0.25,
    defaultHeight: 64,
  ),
  MobilePlayerElementId.addToPlaylist: PlayerElementSpec(
    kind: MobilePlayerElementKind.control,
    variants: [
      PlayerElementVariants.actionCircle,
      PlayerElementVariants.actionOutlineSquare,
      PlayerElementVariants.actionPill,
      PlayerElementVariants.controlIconOnly,
    ],
    defaultVariant: PlayerElementVariants.actionCircle,
    minWidth: 48,
    minHeight: 48,
    defaultWidth: 0.25,
    defaultHeight: 64,
  ),
  MobilePlayerElementId.editLyrics: PlayerElementSpec(
    kind: MobilePlayerElementKind.control,
    variants: [
      PlayerElementVariants.actionCircle,
      PlayerElementVariants.actionOutlineSquare,
      PlayerElementVariants.actionPill,
      PlayerElementVariants.controlIconOnly,
    ],
    defaultVariant: PlayerElementVariants.actionCircle,
    minWidth: 48,
    minHeight: 48,
    defaultWidth: 0.25,
    defaultHeight: 64,
  ),
  MobilePlayerElementId.download: PlayerElementSpec(
    kind: MobilePlayerElementKind.control,
    variants: [
      PlayerElementVariants.actionCircle,
      PlayerElementVariants.actionOutlineSquare,
      PlayerElementVariants.actionPill,
      PlayerElementVariants.controlIconOnly,
    ],
    defaultVariant: PlayerElementVariants.actionCircle,
    minWidth: 48,
    minHeight: 48,
    defaultWidth: 0.25,
    defaultHeight: 64,
  ),
};

const List<MobilePlayerElementId> extraActionElementIds = [
  MobilePlayerElementId.shuffle,
  MobilePlayerElementId.sleepTimer,
  MobilePlayerElementId.details,
  MobilePlayerElementId.addToPlaylist,
  MobilePlayerElementId.editLyrics,
  MobilePlayerElementId.download,
];

const List<MobilePlayerElementId> playerButtonElementIds = [
  MobilePlayerElementId.previous,
  MobilePlayerElementId.playPause,
  MobilePlayerElementId.next,
  MobilePlayerElementId.repeat,
  MobilePlayerElementId.lyrics,
  MobilePlayerElementId.queue,
  MobilePlayerElementId.more,
  MobilePlayerElementId.shuffle,
  MobilePlayerElementId.sleepTimer,
  MobilePlayerElementId.details,
  MobilePlayerElementId.addToPlaylist,
  MobilePlayerElementId.editLyrics,
  MobilePlayerElementId.download,
];

PlayerElementSpec specFor(MobilePlayerElementId id) => kPlayerElementSpecs[id]!;

/// Шаблоны композиции. [mosaic] остаётся фикстурой для тестов, рендеров и
/// обучающего слоя, но не предлагается пользователю как шаблон. Старый
/// профиль с `template=mosaic` при чтении открывается как [custom] с
/// сохранёнными координатами.
enum MobilePlayerLayoutTemplate {
  current('current'),
  vertical('vertical'),
  mosaic('mosaic'),
  custom('custom');

  const MobilePlayerLayoutTemplate(this.id);

  final String id;

  static MobilePlayerLayoutTemplate fromId(String id) {
    for (final value in values) {
      if (value.id == id) return value;
    }
    return custom;
  }
}

/// Размещение одного элемента.
///
/// `x`, `w` — доли ширины контента (0…1). `y`, `h` — dp от верхнего края
/// контента. Для маркера поля геометрии не используются и не пишутся в
/// JSON: он привязан к дорожке и хранит только оформление.
@immutable
class PlayerElementPlacement {
  const PlayerElementPlacement({
    required this.variant,
    this.visible = true,
    this.x = 0,
    this.y = 0,
    this.w = 0.25,
    this.h = 64,
    this.align,
    this.overflow,
    this.timeMode,
    this.autoHeight = true,
  });

  final String variant;
  final bool visible;
  final double x;
  final double y;
  final double w;
  final double h;

  /// Только для элементов с [PlayerElementSpec.supportsAlign].
  final String? align;

  /// Только для однострочного названия.
  final String? overflow;

  /// Только для длительности/остатка.
  final String? timeMode;

  /// Только для текста с [PlayerElementSpec.supportsAutoHeight]: пока true,
  /// высота слота следует измеренному тексту; после ручного изменения
  /// размера фиксируется.
  final bool autoHeight;

  double get right => x + w;
  double get bottom => y + h;

  PlayerElementPlacement copyWith({
    String? variant,
    bool? visible,
    double? x,
    double? y,
    double? w,
    double? h,
    String? align,
    String? overflow,
    String? timeMode,
    bool? autoHeight,
  }) {
    return PlayerElementPlacement(
      variant: variant ?? this.variant,
      visible: visible ?? this.visible,
      x: x ?? this.x,
      y: y ?? this.y,
      w: w ?? this.w,
      h: h ?? this.h,
      align: align ?? this.align,
      overflow: overflow ?? this.overflow,
      timeMode: timeMode ?? this.timeMode,
      autoHeight: autoHeight ?? this.autoHeight,
    );
  }

  /// Сериализация с применимыми к элементу полями. Порядок ключей
  /// фиксирован, чтобы запись была стабильной (удобно сравнивать).
  Map<String, Object?> toJson(MobilePlayerElementId id) {
    final spec = specFor(id);
    final json = <String, Object?>{
      'id': id.id,
      'variant': variant,
      'visible': visible,
    };
    if (spec.kind != MobilePlayerElementKind.marker) {
      json['x'] = x;
      json['y'] = y;
      json['w'] = w;
      json['h'] = h;
    }
    if (spec.supportsAlign && align != null) json['align'] = align;
    if (spec.supportsOverflow &&
        id == MobilePlayerElementId.title &&
        overflow != null) {
      json['overflow'] = overflow;
    }
    if (spec.supportsTimeMode && timeMode != null) json['timeMode'] = timeMode;
    if (spec.supportsAutoHeight) json['autoHeight'] = autoHeight;
    return json;
  }

  @override
  bool operator ==(Object other) {
    return other is PlayerElementPlacement &&
        other.variant == variant &&
        other.visible == visible &&
        other.x == x &&
        other.y == y &&
        other.w == w &&
        other.h == h &&
        other.align == align &&
        other.overflow == overflow &&
        other.timeMode == timeMode &&
        other.autoHeight == autoHeight;
  }

  @override
  int get hashCode => Object.hash(
    variant,
    visible,
    x,
    y,
    w,
    h,
    align,
    overflow,
    timeMode,
    autoHeight,
  );
}

/// Полная раскладка мобильного плеера.
@immutable
class MobilePlayerLayout {
  const MobilePlayerLayout({
    required this.template,
    required this.elements,
    this.version = formatVersion,
    this.independentActions = false,
    this.zones,
  });

  /// Версия формата. 2 — свободная геометрия. Записи версии 1 читаются и
  /// переводятся в доли/dp; версия выше поддерживаемой отвергается.
  static const int formatVersion = 2;

  /// Ключ настройки в SQLite.
  static const String storageKey = 'mobile_player_layout';

  final MobilePlayerLayoutTemplate template;
  final Map<MobilePlayerElementId, PlayerElementPlacement> elements;
  final int version;

  /// Координаты нижних кнопок хранят их видимые рамки в холсте.
  /// Старые профили штатного ряда используют четыре номинальных слота.
  final bool independentActions;

  /// Порядок зон и пресеты редактора. Необязательный блок: старые
  /// раскладки читаются без него, порядок выводится из геометрии.
  final PlayerZoneState? zones;

  PlayerElementPlacement operator [](MobilePlayerElementId id) =>
      elements[id] ??
      (id == MobilePlayerElementId.lyricsPanel ||
              extraActionElementIds.contains(id)
          ? specFor(id).defaultPlacement().copyWith(visible: false)
          : elements[id]!);

  bool usesStockNavigation(MobilePlayerElementId id) =>
      template == MobilePlayerLayoutTemplate.current &&
      (id == MobilePlayerElementId.previous ||
          id == MobilePlayerElementId.next) &&
      (elements[id]?.variant ?? PlayerElementVariants.navDarkCircle) ==
          PlayerElementVariants.navDarkCircle;

  MobilePlayerLayout copyWith({
    MobilePlayerLayoutTemplate? template,
    Map<MobilePlayerElementId, PlayerElementPlacement>? elements,
    bool? independentActions,
    PlayerZoneState? zones,
    bool clearZones = false,
  }) {
    return MobilePlayerLayout(
      template: template ?? this.template,
      elements: elements ?? this.elements,
      version: version,
      independentActions: independentActions ?? this.independentActions,
      zones: clearZones ? null : (zones ?? this.zones),
    );
  }

  MobilePlayerLayout withElement(
    MobilePlayerElementId id,
    PlayerElementPlacement placement,
  ) {
    return copyWith(elements: {...elements, id: placement});
  }

  /// Сбрасывает один элемент к штатному размещению выбранного шаблона.
  MobilePlayerLayout resetElement(MobilePlayerElementId id) {
    final fallback = MobilePlayerLayoutTemplates.forTemplate(template);
    return withElement(id, fallback[id]);
  }

  /// Видимые элементы в порядке чтения (сверху вниз, слева направо).
  /// Используется обходом экранным диктором и разрешением пересечений.
  List<MobilePlayerElementId> get readingOrder {
    final visible = elements.entries
        .where((entry) => entry.value.visible)
        .toList();
    visible.sort((a, b) {
      final byY = a.value.y.compareTo(b.value.y);
      if (byY != 0) return byY;
      final byX = a.value.x.compareTo(b.value.x);
      if (byX != 0) return byX;
      return a.key.index.compareTo(b.key.index);
    });
    return visible.map((entry) => entry.key).toList();
  }

  Map<String, Object?> toJson() {
    final ids = [...MobilePlayerElementId.values]
      ..sort((a, b) => a.index.compareTo(b.index));
    return {
      'version': formatVersion,
      'template': template.id,
      if (independentActions) 'independentActions': true,
      if (zones != null) 'zones': zones!.toJson(),
      'elements': [for (final id in ids) this[id].toJson(id)],
    };
  }

  String encode() => jsonEncode(toJson());

  /// Разбирает сохранённое значение. Бросает [MobilePlayerLayoutFormatError]
  /// на структурно неверной записи и
  /// [MobilePlayerLayoutVersionError] на версии выше поддерживаемой.
  static MobilePlayerLayout decode(String raw) {
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException catch (error) {
      throw MobilePlayerLayoutFormatError('not json: ${error.message}');
    }
    if (decoded is! Map<String, Object?>) {
      throw const MobilePlayerLayoutFormatError('root is not an object');
    }
    final version = decoded['version'];
    if (version is! num || version < 1) {
      throw const MobilePlayerLayoutFormatError('invalid version');
    }
    final sourceVersion = version.toInt();
    if (sourceVersion > formatVersion) {
      throw MobilePlayerLayoutVersionError(sourceVersion, raw);
    }
    final rawElements = decoded['elements'];
    if (rawElements is! List) {
      throw const MobilePlayerLayoutFormatError('elements is not a list');
    }
    final parsed = <MobilePlayerElementId, PlayerElementPlacement>{};
    for (final rawElement in rawElements) {
      if (rawElement is! Map<String, Object?>) continue;
      final id = MobilePlayerElementId.fromId('${rawElement['id']}');
      // Повторяющийся ID: первое вхождение выигрывает — стабильный
      // результат при повреждённой записи.
      if (id == null || parsed.containsKey(id)) continue;
      parsed[id] = _parsePlacement(
        id,
        rawElement,
        legacyGrid: sourceVersion < 2,
      );
    }
    if (parsed.isEmpty) {
      throw const MobilePlayerLayoutFormatError('no known elements');
    }
    final templateId = decoded['template'];
    var template = MobilePlayerLayoutTemplate.fromId('$templateId');
    if (template == MobilePlayerLayoutTemplate.mosaic) {
      // «Мозаика» — фикстура, а не пользовательский шаблон. Старый профиль
      // сохраняет координаты, но открывается как пользовательская раскладка.
      template = MobilePlayerLayoutTemplate.custom;
    }
    return MobilePlayerLayout(
      template: template,
      elements: parsed,
      version: formatVersion,
      independentActions: decoded['independentActions'] == true,
      zones: PlayerZoneState.decode(decoded['zones']),
    );
  }

  static PlayerElementPlacement _parsePlacement(
    MobilePlayerElementId id,
    Map<String, Object?> json, {
    required bool legacyGrid,
  }) {
    final spec = specFor(id);
    final variant = '${json['variant'] ?? ''}';
    final align = '${json['align'] ?? ''}';
    final overflow = '${json['overflow'] ?? ''}';
    final timeMode = '${json['timeMode'] ?? ''}';
    final rawX = json['x'];
    final rawY = json['y'];
    final rawW = json['w'];
    final rawH = json['h'];
    final x = rawX is num
        ? (legacyGrid
              ? rawX / MobilePlayerBounds.legacyColumns
              : rawX.toDouble())
        : 0.0;
    final y = rawY is num
        ? (legacyGrid
              ? rawY * MobilePlayerBounds.legacyRowHeight
              : rawY.toDouble())
        : 0.0;
    final w = rawW is num
        ? (legacyGrid
              ? rawW / MobilePlayerBounds.legacyColumns
              : rawW.toDouble())
        : spec.defaultWidth;
    final h = rawH is num
        ? (legacyGrid
              ? rawH * MobilePlayerBounds.legacyRowHeight
              : rawH.toDouble())
        : spec.defaultHeight;
    return PlayerElementPlacement(
      variant: spec.variants.contains(variant) ? variant : spec.defaultVariant,
      visible: json['visible'] is bool ? json['visible'] as bool : true,
      x: x,
      y: y,
      w: w,
      h: h,
      align: spec.supportsAlign && _alignValues.contains(align)
          ? align
          : (spec.supportsAlign ? spec.defaultAlign : null),
      overflow:
          id == MobilePlayerElementId.title &&
              _overflowValues.contains(overflow)
          ? overflow
          : (id == MobilePlayerElementId.title ? spec.defaultOverflow : null),
      timeMode: spec.supportsTimeMode && _timeModes.contains(timeMode)
          ? timeMode
          : (spec.supportsTimeMode ? spec.defaultVariant : null),
      autoHeight: spec.supportsAutoHeight
          ? (json['autoHeight'] is bool ? json['autoHeight'] as bool : true)
          : true,
    );
  }

  static const _alignValues = {
    PlayerElementVariants.alignLeft,
    PlayerElementVariants.alignCenter,
    PlayerElementVariants.alignRight,
  };

  static const _overflowValues = {
    PlayerElementVariants.overflowScroll,
    PlayerElementVariants.overflowEllipsis,
  };

  static const _timeModes = {
    PlayerElementVariants.timeDuration,
    PlayerElementVariants.timeRemaining,
  };

  /// Возвращает заведомо корректную раскладку:
  /// • недостающие элементы — из штатного шаблона;
  /// • неизвестные варианты и параметры — штатные;
  /// • размеры зажаты минимумами и границами свободной геометрии;
  /// • пересечения видимых элементов разрешаются сдвигом вниз в порядке
  ///   чтения (первый остаётся, следующий опускается до свободного места);
  /// • маркер не участвует в разрешении пересечений.
  MobilePlayerLayout sanitized() {
    final base = MobilePlayerLayoutTemplates.forTemplate(template);
    final result = <MobilePlayerElementId, PlayerElementPlacement>{};
    for (final id in MobilePlayerElementId.values) {
      final spec = specFor(id);
      final source = elements[id] ?? base[id];
      var placement = source;
      if (!spec.variants.contains(placement.variant)) {
        placement = placement.copyWith(variant: spec.defaultVariant);
      }
      if (spec.kind != MobilePlayerElementKind.marker) {
        if (!placement.x.isFinite ||
            !placement.y.isFinite ||
            !placement.w.isFinite ||
            !placement.h.isFinite) {
          placement = spec.defaultPlacement();
        }
        final minWidthFraction =
            spec.minWidth / MobilePlayerBounds.referenceWidth;
        final w = placement.w.clamp(minWidthFraction, 1.0);
        final minHeight = usesStockNavigation(id) ? 1.0 : spec.minHeight;
        final h = placement.h.clamp(minHeight, MobilePlayerBounds.maxHeight);
        final x = placement.x.clamp(0.0, 1.0 - w).toDouble();
        final y = placement.y.clamp(0.0, MobilePlayerBounds.maxHeight - h);
        placement = placement.copyWith(x: x, y: y, w: w, h: h);
      }
      if (spec.supportsAlign) {
        final align = placement.align;
        if (align == null || !_alignValues.contains(align)) {
          placement = placement.copyWith(align: spec.defaultAlign);
        }
      } else {
        placement = PlayerElementPlacement(
          variant: placement.variant,
          visible: placement.visible,
          x: placement.x,
          y: placement.y,
          w: placement.w,
          h: placement.h,
          overflow: placement.overflow,
          timeMode: placement.timeMode,
          autoHeight: placement.autoHeight,
        );
      }
      if (id == MobilePlayerElementId.title) {
        final overflow = placement.overflow;
        if (overflow == null || !_overflowValues.contains(overflow)) {
          placement = placement.copyWith(overflow: spec.defaultOverflow);
        }
      }
      if (spec.supportsTimeMode) {
        final mode = placement.timeMode;
        if (mode == null || !_timeModes.contains(mode)) {
          placement = placement.copyWith(timeMode: spec.defaultVariant);
        }
      }
      if (id == MobilePlayerElementId.remaining &&
          placement.variant != PlayerElementVariants.timePill) {
        // Для «Длительности / остатка» режим выражен самим вариантом:
        // хранимое поле остаётся согласованным с ним.
        placement = placement.copyWith(
          timeMode: placement.variant == PlayerElementVariants.timeRemaining
              ? PlayerElementVariants.timeRemaining
              : PlayerElementVariants.timeDuration,
        );
      }
      result[id] = placement;
    }

    // Разрешение пересечений видимых элементов в порядке чтения.
    final placed = <MobilePlayerElementId>[];
    final order = result.keys.toList()
      ..sort((a, b) {
        final pa = result[a]!;
        final pb = result[b]!;
        final byY = pa.y.compareTo(pb.y);
        if (byY != 0) return byY;
        final byX = pa.x.compareTo(pb.x);
        if (byX != 0) return byX;
        return a.index.compareTo(b.index);
      });
    for (final id in order) {
      final placement = result[id]!;
      if (!placement.visible ||
          specFor(id).kind == MobilePlayerElementKind.marker) {
        continue;
      }
      var candidate = placement;
      var guard = 0;
      while (guard++ < MobilePlayerElementId.values.length + 1) {
        final collision = placed.firstWhere(
          (other) => _intersects(candidate, result[other]!),
          orElse: () => id,
        );
        if (collision == id) break;
        final other = result[collision]!;
        candidate = candidate.copyWith(y: other.bottom);
      }
      var y = candidate.y;
      if (y + candidate.h > MobilePlayerBounds.maxHeight) {
        // Полная область: ищем свободное место сверху, иначе прижимаем
        // элемент к нижней границе так, чтобы он целиком остался в ней.
        final free = _firstFreeY(candidate, result, placed);
        y = free ?? (MobilePlayerBounds.maxHeight - candidate.h);
      }
      y = y.clamp(0.0, MobilePlayerBounds.maxHeight - candidate.h);
      result[id] = candidate.copyWith(y: y);
      placed.add(id);
    }

    return MobilePlayerLayout(
      template: template,
      elements: Map.unmodifiable(result),
      version: formatVersion,
      independentActions: independentActions,
      zones: zones?.normalized(
        lyrics: result[MobilePlayerElementId.lyricsPanel]?.visible ?? false,
        // Удалённые пользователем зоны не должны возвращаться при чтении
        // сохранённой раскладки.
        fillMissing: false,
      ),
    );
  }

  static bool _intersects(PlayerElementPlacement a, PlayerElementPlacement b) {
    // Доли ширины, полученные из соседних клеток, могут отличаться
    // на погрешность double в общей грани.
    const epsilon = 1e-9;
    return a.x < b.right - epsilon &&
        b.x < a.right - epsilon &&
        a.y < b.bottom - epsilon &&
        b.y < a.bottom - epsilon;
  }

  static double? _firstFreeY(
    PlayerElementPlacement candidate,
    Map<MobilePlayerElementId, PlayerElementPlacement> result,
    List<MobilePlayerElementId> placed,
  ) {
    final maxY = MobilePlayerBounds.maxHeight - candidate.h;
    for (var y = 0.0; y <= maxY; y += 1) {
      final test = candidate.copyWith(y: y);
      final collides = placed.any((id) => _intersects(test, result[id]!));
      if (!collides) return y;
    }
    return null;
  }

  @override
  bool operator ==(Object other) {
    if (other is! MobilePlayerLayout) return false;
    if (other.template != template ||
        other.version != version ||
        other.independentActions != independentActions ||
        other.zones != zones) {
      return false;
    }
    if (other.elements.length != elements.length) return false;
    for (final entry in elements.entries) {
      if (other.elements[entry.key] != entry.value) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    template,
    version,
    independentActions,
    zones,
    Object.hashAllUnordered(
      elements.entries.map((e) => Object.hash(e.key, e.value)),
    ),
  );
}

extension on PlayerElementSpec {
  PlayerElementPlacement defaultPlacement() {
    return PlayerElementPlacement(
      variant: defaultVariant,
      x: 0,
      y: 0,
      w: defaultWidth,
      h: defaultHeight,
      align: supportsAlign ? defaultAlign : null,
      overflow: kind == MobilePlayerElementKind.title ? defaultOverflow : null,
      timeMode: supportsTimeMode ? defaultVariant : null,
      autoHeight: true,
    );
  }
}

class MobilePlayerLayoutFormatError implements Exception {
  const MobilePlayerLayoutFormatError(this.message);

  final String message;

  @override
  String toString() => 'MobilePlayerLayoutFormatError: $message';
}

class MobilePlayerLayoutVersionError implements Exception {
  const MobilePlayerLayoutVersionError(this.version, this.raw);

  final int version;
  final String raw;

  @override
  String toString() => 'MobilePlayerLayoutVersionError: $version';
}

/// Сравнение раскладок по фактической геометрии и вариантам. Поле
/// `template` — стартовая подсказка, а не часть пользовательской правки.
bool sameLayoutGeometry(MobilePlayerLayout a, MobilePlayerLayout b) {
  if (a.independentActions != b.independentActions) return false;
  if (a.zones != b.zones) return false;
  if (a.elements.length != b.elements.length) return false;
  for (final entry in a.elements.entries) {
    if (b.elements[entry.key] != entry.value) return false;
  }
  return true;
}

/// Штатный экран «Как сейчас» остаётся штатной веткой с прежними
/// размерами и анимациями нажатия. Пользовательский холст включается
/// только после реального изменения композиции.
bool usesCustomGridLayout(MobilePlayerLayout layout) =>
    layout != MobilePlayerLayoutTemplates.current();

/// Штатные композиции.
///
/// `x`/`w` — доли ширины контента, `y`/`h` — dp. Значения соответствуют
/// прежней сетке на ширине контента 360 dp (колонка 45 dp, строка 8 dp),
/// поэтому старая запись мигрирует без сдвига на этой ширине.
abstract final class MobilePlayerLayoutTemplates {
  /// Базовая раскладка лирики для редактора. Правки основной сцены её не меняют.
  static MobilePlayerLayout lyrics() => _lyrics;

  static final MobilePlayerLayout _lyrics = _buildLyrics();

  static MobilePlayerLayout _buildLyrics() {
    final layout = current();
    final artwork = layout[MobilePlayerElementId.artwork];
    final panelHeight = artwork.h;
    final metadataTop = panelHeight + 20;
    return layout
        .withElement(
          MobilePlayerElementId.lyricsPanel,
          specFor(
            MobilePlayerElementId.lyricsPanel,
          ).defaultPlacement().copyWith(h: panelHeight, visible: true),
        )
        .withElement(
          MobilePlayerElementId.artwork,
          artwork.copyWith(visible: true, x: 0, y: metadataTop, w: 0.21, h: 64),
        )
        .withElement(
          MobilePlayerElementId.title,
          layout[MobilePlayerElementId.title].copyWith(
            x: 0.25,
            y: metadataTop + 3,
            w: 0.75,
            h: 28,
            variant: PlayerElementVariants.titleCompactLeft,
            align: PlayerElementVariants.alignLeft,
            overflow: PlayerElementVariants.overflowEllipsis,
          ),
        )
        .withElement(
          MobilePlayerElementId.artist,
          layout[MobilePlayerElementId.artist].copyWith(
            x: 0.25,
            y: metadataTop + 34,
            w: 0.75,
            h: 24,
            variant: PlayerElementVariants.artistCompactLeft,
            align: PlayerElementVariants.alignLeft,
          ),
        )
        .sanitized();
  }

  static MobilePlayerLayout current() => _current;

  static MobilePlayerLayout vertical() => _vertical;

  /// «Мозаика» — пример компоновки и фикстура тестов, не пользовательский
  /// шаблон. В выборе редактора её нет.
  static MobilePlayerLayout mosaic() => _mosaic;

  /// Шаблоны, доступные пользователю.
  static const List<MobilePlayerLayoutTemplate> userTemplates = [
    MobilePlayerLayoutTemplate.current,
    MobilePlayerLayoutTemplate.vertical,
  ];

  static MobilePlayerLayout forTemplate(MobilePlayerLayoutTemplate template) {
    switch (template) {
      case MobilePlayerLayoutTemplate.current:
        return _current;
      case MobilePlayerLayoutTemplate.vertical:
        return _vertical;
      case MobilePlayerLayoutTemplate.mosaic:
        return _mosaic;
      case MobilePlayerLayoutTemplate.custom:
        return _current;
    }
  }

  static PlayerElementPlacement _p(
    String variant, {
    bool visible = true,
    double x = 0,
    double y = 0,
    double w = 0.25,
    double h = 64,
    String? align,
    String? overflow,
    String? timeMode,
    bool autoHeight = true,
  }) {
    return PlayerElementPlacement(
      variant: variant,
      visible: visible,
      x: x,
      y: y,
      w: w,
      h: h,
      align: align,
      overflow: overflow,
      timeMode: timeMode,
      autoHeight: autoHeight,
    );
  }

  static MobilePlayerLayout _layout(
    String templateId,
    Map<MobilePlayerElementId, PlayerElementPlacement> elements,
  ) {
    return MobilePlayerLayout(
      template: MobilePlayerLayoutTemplate.fromId(templateId),
      elements: Map.unmodifiable({
        MobilePlayerElementId.lyricsPanel: specFor(
          MobilePlayerElementId.lyricsPanel,
        ).defaultPlacement().copyWith(visible: false),
        for (final id in extraActionElementIds)
          id: specFor(id).defaultPlacement().copyWith(visible: false),
        ...elements,
      }),
    );
  }

  /// «Как сейчас» — привычный экран установленного приложения.
  static final MobilePlayerLayout _current = _layout('current', {
    MobilePlayerElementId.artwork: _p(
      PlayerElementVariants.artworkCard,
      w: 1,
      h: 312,
    ),
    MobilePlayerElementId.title: _p(
      PlayerElementVariants.titleLargeCenter,
      y: 328,
      w: 1,
      h: 32,
      align: PlayerElementVariants.alignCenter,
      overflow: PlayerElementVariants.overflowScroll,
    ),
    MobilePlayerElementId.artist: _p(
      PlayerElementVariants.artistCenter,
      y: 360,
      w: 1,
      h: 24,
      align: PlayerElementVariants.alignCenter,
    ),
    MobilePlayerElementId.previous: _p(
      PlayerElementVariants.navDarkCircle,
      y: 400,
      w: 0.25,
    ),
    MobilePlayerElementId.playPause: _p(
      PlayerElementVariants.playCapsule,
      x: 0.25,
      y: 400,
      w: 0.5,
    ),
    MobilePlayerElementId.next: _p(
      PlayerElementVariants.navDarkCircle,
      x: 0.75,
      y: 400,
      w: 0.25,
    ),
    MobilePlayerElementId.track: _p(
      PlayerElementVariants.trackSplitBar,
      y: 472,
      w: 1,
      h: 48,
    ),
    MobilePlayerElementId.marker: _p(
      PlayerElementVariants.markerBar,
      w: 0.05,
      h: 24,
    ),
    MobilePlayerElementId.elapsed: _p(
      PlayerElementVariants.timeCompact,
      y: 520,
      w: 0.25,
      h: 24,
      align: PlayerElementVariants.alignLeft,
    ),
    MobilePlayerElementId.remaining: _p(
      PlayerElementVariants.timeDuration,
      x: 0.75,
      y: 520,
      w: 0.25,
      h: 24,
      align: PlayerElementVariants.alignRight,
      timeMode: PlayerElementVariants.timeDuration,
    ),
    MobilePlayerElementId.repeat: _p(
      PlayerElementVariants.repeatOutlineSquare,
      y: 560,
      w: 0.25,
    ),
    MobilePlayerElementId.lyrics: _p(
      PlayerElementVariants.lyricsOutline,
      x: 0.25,
      y: 560,
      w: 0.25,
    ),
    MobilePlayerElementId.queue: _p(
      PlayerElementVariants.queueWidePill,
      x: 0.5,
      y: 560,
      w: 0.25,
    ),
    MobilePlayerElementId.more: _p(
      PlayerElementVariants.moreCircleDots,
      x: 0.75,
      y: 560,
      w: 0.25,
    ),
  });

  /// «Вертикальный» — левый рисунок референса.
  static final MobilePlayerLayout _vertical = _layout('vertical', {
    MobilePlayerElementId.artwork: _p(
      PlayerElementVariants.artworkCard,
      w: 1,
      h: 312,
    ),
    MobilePlayerElementId.title: _p(
      PlayerElementVariants.titleLargeCenter,
      y: 328,
      w: 1,
      h: 40,
      align: PlayerElementVariants.alignCenter,
      overflow: PlayerElementVariants.overflowScroll,
    ),
    MobilePlayerElementId.artist: _p(
      PlayerElementVariants.artistCenter,
      y: 368,
      w: 1,
      h: 24,
      align: PlayerElementVariants.alignCenter,
    ),
    MobilePlayerElementId.previous: _p(
      PlayerElementVariants.navDarkCircle,
      y: 408,
      w: 0.25,
    ),
    MobilePlayerElementId.playPause: _p(
      PlayerElementVariants.playCapsule,
      x: 0.25,
      y: 408,
      w: 0.5,
    ),
    MobilePlayerElementId.next: _p(
      PlayerElementVariants.navDarkCircle,
      x: 0.75,
      y: 408,
      w: 0.25,
    ),
    MobilePlayerElementId.track: _p(
      PlayerElementVariants.trackSplitBar,
      y: 488,
      w: 1,
      h: 48,
    ),
    MobilePlayerElementId.marker: _p(
      PlayerElementVariants.markerBar,
      w: 0.05,
      h: 24,
    ),
    MobilePlayerElementId.elapsed: _p(
      PlayerElementVariants.timeCompact,
      y: 536,
      w: 0.25,
      h: 24,
      align: PlayerElementVariants.alignLeft,
    ),
    MobilePlayerElementId.remaining: _p(
      PlayerElementVariants.timeDuration,
      x: 0.75,
      y: 536,
      w: 0.25,
      h: 24,
      align: PlayerElementVariants.alignRight,
      timeMode: PlayerElementVariants.timeDuration,
    ),
    MobilePlayerElementId.repeat: _p(
      PlayerElementVariants.repeatCircle,
      y: 576,
      w: 0.25,
    ),
    MobilePlayerElementId.lyrics: _p(
      PlayerElementVariants.lyricsOutline,
      x: 0.25,
      y: 576,
      w: 0.25,
      visible: false,
    ),
    MobilePlayerElementId.queue: _p(
      PlayerElementVariants.queueWidePill,
      x: 0.25,
      y: 576,
      w: 0.5,
    ),
    MobilePlayerElementId.more: _p(
      PlayerElementVariants.moreCircleDots,
      x: 0.75,
      y: 576,
      w: 0.25,
    ),
  });

  /// «Мозаика» — правый рисунок референса. Фикстура, не шаблон.
  static final MobilePlayerLayout _mosaic = _layout('mosaic', {
    MobilePlayerElementId.artwork: _p(
      PlayerElementVariants.artworkCard,
      w: 0.5,
      h: 160,
    ),
    MobilePlayerElementId.title: _p(
      PlayerElementVariants.titleCompactLeft,
      x: 0.5,
      y: 8,
      w: 0.5,
      h: 32,
      align: PlayerElementVariants.alignLeft,
      overflow: PlayerElementVariants.overflowEllipsis,
    ),
    MobilePlayerElementId.artist: _p(
      PlayerElementVariants.artistCompactLeft,
      x: 0.5,
      y: 40,
      w: 0.5,
      h: 24,
      align: PlayerElementVariants.alignLeft,
    ),
    MobilePlayerElementId.track: _p(
      PlayerElementVariants.trackSplitBar,
      x: 0.5,
      y: 80,
      w: 0.5,
      h: 48,
    ),
    MobilePlayerElementId.marker: _p(
      PlayerElementVariants.markerBar,
      w: 0.05,
      h: 24,
    ),
    MobilePlayerElementId.elapsed: _p(
      PlayerElementVariants.timeCompact,
      x: 0.5,
      y: 128,
      w: 0.25,
      h: 24,
      align: PlayerElementVariants.alignLeft,
    ),
    MobilePlayerElementId.remaining: _p(
      PlayerElementVariants.timeDuration,
      x: 0.75,
      y: 128,
      w: 0.25,
      h: 24,
      align: PlayerElementVariants.alignRight,
      timeMode: PlayerElementVariants.timeDuration,
    ),
    MobilePlayerElementId.previous: _p(
      PlayerElementVariants.navDarkCircle,
      y: 176,
      w: 0.25,
      h: 48,
    ),
    MobilePlayerElementId.next: _p(
      PlayerElementVariants.navDarkCircle,
      y: 232,
      w: 0.25,
      h: 48,
    ),
    MobilePlayerElementId.playPause: _p(
      PlayerElementVariants.playTallCapsule,
      x: 0.25,
      y: 176,
      w: 0.25,
      h: 104,
    ),
    MobilePlayerElementId.repeat: _p(
      PlayerElementVariants.repeatCircle,
      y: 304,
      w: 0.25,
    ),
    MobilePlayerElementId.lyrics: _p(
      PlayerElementVariants.lyricsQuotesCircle,
      x: 0.25,
      y: 304,
      w: 0.25,
      visible: false,
    ),
    MobilePlayerElementId.queue: _p(
      PlayerElementVariants.queueWidePill,
      x: 0.25,
      y: 304,
      w: 0.5,
    ),
    MobilePlayerElementId.more: _p(
      PlayerElementVariants.moreCircleDots,
      x: 0.75,
      y: 304,
      w: 0.25,
    ),
  });
}
