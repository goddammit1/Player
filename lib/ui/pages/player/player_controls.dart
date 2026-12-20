// lib/ui/pages/player/player_controls.dart
//
// Кнопки управления воспроизведением: prev / play-pause / next
// с анимированным нажатием.

import 'dart:async';

import 'package:audio_service/audio_service.dart'
    show PlaybackState, AudioProcessingState;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/lyrics/lyrics_providers.dart';
import '../../../core/mobile_player/player_layout.dart';
import '../../../core/mobile_player/player_layout_metrics.dart';
import '../../../core/platform/haptic_helper.dart';
import '../../../core/providers/global_theme_provider.dart';
import '../../../core/player_service_interface.dart';
import '../../../l10n/l10n.dart';
import '../../effects/glass_pressable.dart';
import 'layout/player_layout_reference.dart';
import 'play_pause_icon.dart';
import 'transport_press.dart';

class PlayerControls extends ConsumerStatefulWidget {
  const PlayerControls({super.key, required this.player, required this.colors});
  final PlayerServiceInterface player;
  final AppColors colors;

  @override
  ConsumerState<PlayerControls> createState() => _PlayerControlsState();
}

class _PlayerControlsState extends ConsumerState<PlayerControls>
    with TickerProviderStateMixin {
  // --- Размеры (вместо магических чисел) ---
  static const double _buttonHeight = PlayerTransportMetrics.height;
  static const double _gapSmall = 5;
  static const double _gapMedium = 10;
  static const double _iconSizeSide = PlayerTransportMetrics.sideIconSize;

  /// Размер иконки: визуально совпадает со старым Icons.play_arrow_rounded(36).
  static const double _morphIconSize = PlayerTransportMetrics.playIconSize;
  static const double _progressIndicatorSize = 24;

  /// Радиусы кнопки: круг (пауза) → «пилюля» (играет), как в MD3-плеере.
  static const double _playRadiusPaused = PlayerTransportMetrics.height / 2;
  static const double _playRadiusPlaying = PlayerTransportMetrics.playingRadius;

  /// Анимация «дыхания» транспортной строки общая с пользовательским
  /// холстом (см. [PlayerTransportPress]).
  late final PlayerTransportPress _press = PlayerTransportPress(vsync: this);

  StreamSubscription<Duration>? _positionSub;
  Duration _position = Duration.zero;

  @override
  void initState() {
    super.initState();
    _positionSub = widget.player.positionStream.listen(
      (position) => _position = position,
      onError: (Object error) =>
          debugPrint('PlayerControls: position stream error: $error'),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _press.configure(context);
  }

  @override
  void dispose() {
    _positionSub?.cancel();
    _press.dispose();
    super.dispose();
  }

  // --- Унифицированные обработчики нажатий ---

  void _onPlayPointerDown(PointerDownEvent event) =>
      _press.press(TransportPressTarget.playPause);
  void _onPlayPointerUp(PointerUpEvent event) =>
      _press.release(TransportPressTarget.playPause);
  void _onPlayPointerCancel(PointerCancelEvent event) =>
      _press.release(TransportPressTarget.playPause);

  void _onPrevPointerDown(PointerDownEvent event) =>
      _press.press(TransportPressTarget.previous);
  void _onPrevPointerUp(PointerUpEvent event) =>
      _press.release(TransportPressTarget.previous);
  void _onPrevPointerCancel(PointerCancelEvent event) =>
      _press.release(TransportPressTarget.previous);

  void _onNextPointerDown(PointerDownEvent event) =>
      _press.press(TransportPressTarget.next);
  void _onNextPointerUp(PointerUpEvent event) =>
      _press.release(TransportPressTarget.next);
  void _onNextPointerCancel(PointerCancelEvent event) =>
      _press.release(TransportPressTarget.next);

  /// Универсальный построитель боковых кнопок (prev / next).
  Widget _buildSideButton({
    required double width,
    required IconData icon,
    required String semanticLabel,
    required VoidCallback onTap,
    required PointerDownEventListener onPointerDown,
    required PointerUpEventListener onPointerUp,
    required PointerCancelEventListener onPointerCancel,
  }) {
    return Semantics(
      button: true,
      label: semanticLabel,
      child: GlassPressable(
        child: Listener(
          onPointerDown: onPointerDown,
          onPointerUp: onPointerUp,
          onPointerCancel: onPointerCancel,
          child: GestureDetector(
            onTap: onTap,
            child: Material(
              color: widget.colors.elevated,
              borderRadius: BorderRadius.circular(_buttonHeight / 2),
              child: SizedBox(
                width: width,
                height: _buttonHeight,
                child: Icon(
                  icon,
                  color: widget.colors.textPrimary,
                  size: _iconSizeSide,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _seekBy(Duration delta) {
    final target = _position + delta;
    unawaited(
      widget.player.seek(target < Duration.zero ? Duration.zero : target),
    );
    HapticHelper.light(ref: ref);
  }

  @override
  Widget build(BuildContext context) {
    final syncMode = ref.watch(lyricsSyncModeProvider);
    final preview = PlayerLayoutReference.maybeOf(context)?.playback;
    return StreamBuilder<PlaybackState>(
      stream: preview == null
          ? widget.player.playbackState
          : preview.playbackStream,
      initialData: preview?.playback,
      builder: (context, snap) {
        final st = preview != null && preview.playbackStream == null
            ? preview.playback
            : snap.data;
        final loading =
            st != null &&
            (st.processingState == AudioProcessingState.loading ||
                st.processingState == AudioProcessingState.buffering);
        final playing = st?.playing ?? false;

        return AnimatedBuilder(
          animation: _press.animation,
          builder: (context, _) {
            final prevWidth = _press.previousWidth;
            final nextWidth = _press.nextWidth;
            final playWidth = _press.playWidth;

            return IgnorePointer(
              ignoring: preview != null,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  // <<< ИСПРАВЛЕНИЕ БАГА:
                  // mainAxisSize.min сжимает Row до содержимого, и родитель
                  // центрует его. Без этого Row растягивался на всю ширину
                  // и прижимал кнопки влево (mainAxisAlignment по умолчанию
                  // = start), из-за чего на экранах шире 360 px блок был
                  // смещён влево.
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(width: _gapSmall),
                    PlayerLayoutReference.slot(
                      context,
                      MobilePlayerElementId.previous,
                      _buildSideButton(
                        width: prevWidth,
                        icon: syncMode
                            ? Icons.replay_5_rounded
                            : Icons.skip_previous_rounded,
                        semanticLabel: syncMode
                            ? context.l10n.rewind5
                            : context.l10n.previousTrack,
                        onTap: syncMode
                            ? () => _seekBy(const Duration(seconds: -5))
                            : () {
                                widget.player.skipToPrevious();
                                HapticHelper.light(ref: ref);
                              },
                        onPointerDown: _onPrevPointerDown,
                        onPointerUp: _onPrevPointerUp,
                        onPointerCancel: _onPrevPointerCancel,
                      ),
                    ),
                    const SizedBox(width: _gapMedium),
                    PlayerLayoutReference.slot(
                      context,
                      MobilePlayerElementId.playPause,
                      Semantics(
                        button: true,
                        label: playing ? context.l10n.pause : context.l10n.play,
                        child: GlassPressable(
                          child: Listener(
                            onPointerDown: _onPlayPointerDown,
                            onPointerUp: _onPlayPointerUp,
                            onPointerCancel: _onPlayPointerCancel,
                            child: GestureDetector(
                              onTap: () {
                                playing
                                    ? widget.player.pause()
                                    : widget.player.play();
                                HapticHelper.medium(ref: ref);
                              },
                              child: Material(
                                color: widget.colors.elevatedHi,
                                // Радиус меняется мгновенно вместе со статусом — без
                                // задержки морфа, как и было изначально.
                                borderRadius: BorderRadius.circular(
                                  playing
                                      ? _playRadiusPlaying
                                      : _playRadiusPaused,
                                ),
                                child: SizedBox(
                                  width: playWidth,
                                  height: _buttonHeight,
                                  child: Center(
                                    child: loading
                                        ? SizedBox(
                                            width: _progressIndicatorSize,
                                            height: _progressIndicatorSize,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2.4,
                                              color: widget.colors.textPrimary,
                                            ),
                                          )
                                        : PlayPauseIcon(
                                            playing: playing,
                                            color: widget.colors.textPrimary,
                                            size: _morphIconSize,
                                          ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: _gapMedium),
                    PlayerLayoutReference.slot(
                      context,
                      MobilePlayerElementId.next,
                      _buildSideButton(
                        width: nextWidth,
                        icon: syncMode
                            ? Icons.forward_5_rounded
                            : Icons.skip_next_rounded,
                        semanticLabel: syncMode
                            ? context.l10n.forward5
                            : context.l10n.nextTrack,
                        onTap: syncMode
                            ? () => _seekBy(const Duration(seconds: 5))
                            : () {
                                HapticHelper.light(ref: ref);
                                widget.player.skipToNext();
                              },
                        onPointerDown: _onNextPointerDown,
                        onPointerUp: _onNextPointerUp,
                        onPointerCancel: _onNextPointerCancel,
                      ),
                    ),
                    const SizedBox(width: _gapSmall),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}
