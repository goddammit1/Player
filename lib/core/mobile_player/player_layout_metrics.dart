// lib/core/mobile_player/player_layout_metrics.dart
//
// Размеры штатного нижнего ряда. Живой плеер рисует его через
// PlayerBottomActions, редактор — через PlayerBottomRow; константы общие,
// чтобы подложка, кнопки и зазоры совпадали.

import 'player_layout.dart';

const double playerLyricsArtworkRadius = 12;
const double playerLayoutControlPadding = 3;

const playerBottomActionIds = [
  MobilePlayerElementId.repeat,
  MobilePlayerElementId.lyrics,
  MobilePlayerElementId.queue,
  MobilePlayerElementId.more,
];

abstract final class PlayerBottomRowMetrics {
  /// Высота подложки (левая пилюля и внешнее кольцо more).
  static const double substrateHeight = 64;

  /// Внутренний отступ подложки.
  static const double substratePadding = 8;

  /// Высота/ширина всех кнопок.
  static const double buttonHeight = 48;

  /// Радиус углов неактивных repeat/lyrics.
  static const double squareRadius = 5;

  /// Отступ между кнопками внутри левой пилюли.
  static const double innerGap = 4;

  /// Отступ между левой пилюлей и кругом more.
  static const double pillToMoreGap = 8;

  /// Размер внешнего кольца more.
  static const double moreSize = 64;

  /// Смещение lyrics от левого края контента: кнопка + зазор.
  static const double lyricsLeftOffset = buttonHeight + innerGap;

  /// Смещение queue от левого края контента.
  static const double queueLeftOffset = buttonHeight * 2 + innerGap * 2;
}

abstract final class PlayerTransportMetrics {
  static const double sideWidth = 56;
  static const double height = 64;
  static const double sideIconSize = 28;
  static const double playIconSize = 24;
  static const double playingRadius = 20;
}
