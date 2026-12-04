import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/widgets.dart';

import '../../../../core/mobile_player/player_layout.dart';
import 'player_layout_playback.dart';

/// Supplies a read-only playback snapshot to the stock player in the editor.
/// The editor places its gesture targets over the stock player's real slots.
class PlayerLayoutReference extends InheritedWidget {
  const PlayerLayoutReference({
    super.key,
    required this.item,
    required this.playback,
    required this.slots,
    this.onRepeat,
    this.lyricsMode = false,
    required super.child,
  });

  final MediaItem item;
  final PlayerLayoutPlayback playback;
  final Map<MobilePlayerElementId, GlobalKey> slots;
  final VoidCallback? onRepeat;
  final bool lyricsMode;

  static PlayerLayoutReference? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PlayerLayoutReference>();

  static Widget slot(
    BuildContext context,
    MobilePlayerElementId id,
    Widget child,
  ) {
    final key = maybeOf(context)?.slots[id];
    return key == null ? child : KeyedSubtree(key: key, child: child);
  }

  @override
  bool updateShouldNotify(PlayerLayoutReference oldWidget) =>
      item != oldWidget.item ||
      playback != oldWidget.playback ||
      lyricsMode != oldWidget.lyricsMode ||
      onRepeat != oldWidget.onRepeat;
}
