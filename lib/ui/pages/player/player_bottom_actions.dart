// lib/ui/pages/player/player_bottom_actions.dart
//
// Нижняя панель действий плеера. Редизайн по макету image.png: подложка
// делится на две части — левая пилюля с кнопками repeat / lyrics / queue
// и отдельный круг more справа. Все кнопки 48px. Расширение при
// нажатии/hover — со сдвигом соседей.
//
// Сама геометрия и анимации живут в PlayerBottomRow: тот же виджет рисует
// пользовательский холст (редактор и живой плеер), поэтому WYSIWYG не
// зависит от выбранной ветки.

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../../../core/providers/global_theme_provider.dart';
import '../../../core/player_service_interface.dart';
import '../../../core/mobile_player/player_layout.dart';
import '../../../core/mobile_player/player_layout_metrics.dart';
import '../../widgets/queue_sheet.dart';
import 'layout/player_layout_bottom_row.dart';
import 'layout/player_layout_reference.dart';

class PlayerBottomActions extends StatelessWidget {
  const PlayerBottomActions({
    super.key,
    required this.player,
    required this.item,
    required this.queueCtrl,
    required this.colors,
    this.lyricsActive = false,
    this.onLyricsToggle,
    this.onSyncLyrics,
  });
  final PlayerServiceInterface player;
  final MediaItem item;
  final QueueSheetController queueCtrl;
  final AppColors colors;

  /// Активное состояние lyrics-кнопки (владеет им PlayerContent).
  final bool lyricsActive;

  /// Тап по lyrics: переключение lyrics-режима во владеющем стейте.
  /// `null` — lyrics-режим не поддерживается этой раскладкой (широкий
  /// десктоп пока без него), кнопка ничего не делает.
  final VoidCallback? onLyricsToggle;

  /// «Save & sync» из редактора текста.
  final VoidCallback? onSyncLyrics;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final reference = PlayerLayoutReference.maybeOf(context);
        return StreamBuilder<LoopMode>(
          stream: reference == null
              ? player.loopModeStream
              : reference.playback.loopModeStream,
          initialData: reference?.playback.loopMode ?? player.loopMode,
          builder: (context, snap) {
            return PlayerBottomRow(
              colors: colors,
              item: item,
              loopMode:
                  reference != null && reference.playback.loopModeStream == null
                  ? reference.playback.loopMode
                  : (snap.data ?? LoopMode.off),
              lyricsActive: lyricsActive,
              interactive: reference == null || reference.onRepeat != null,
              allowTrackActions: reference == null,
              queueCtrl: queueCtrl,
              rowKey: reference?.slots[MobilePlayerElementId.repeat],
              width:
                  constraints.maxWidth +
                  PlayerBottomRowMetrics.substratePadding * 2,
              onRepeat: reference?.onRepeat ?? player.cycleLoopMode,
              onLyrics: reference == null ? onLyricsToggle : null,
              onSyncLyrics: onSyncLyrics,
            );
          },
        );
      },
    );
  }
}
