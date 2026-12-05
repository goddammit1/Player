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
import '../../effects/motion.dart';
import 'layout/player_layout_reference.dart';
import 'play_pause_icon.dart';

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
  static const double _sideButtonBaseWidth = PlayerTransportMetrics.sideWidth;
  static const double _sideButtonExpanded = 24;
  static const double _sideButtonCompressed = 20;
  static const double _playButtonBaseWidth = 170;
  static const double _playButtonExpanded = 40;
  static const double _playWidthSideReduction = 30;
  static const double _buttonHeight = PlayerTransportMetrics.height;
  static const double _gapSmall = 5;
  static const double _gapMedium = 10;
  static const double _iconSizeSide = PlayerTransportMetrics.sideIconSize;

  /// Размер иконки: визуально совпадает со старым Icons.play_arrow_rounded(36).
  static const double _morphIconSize = PlayerTransportMetrics.playIconSize;
  static const double _progressIndicatorSize = 24;

  // --- Длительности анимаций ---
  static const Duration _animDurationLong = MotionDurations.sheet;
  static const Duration _animDurationShort = MotionDurations.standard;
  static const Duration _pressDuration = MotionDurations.press;
  static const Duration _releaseDuration = MotionDurations.release;

  /// Довод фазы нажатия до конца при быстром тапе (контроллер не успел
  /// дойти до expanded за [_pressDuration]).
  static const Duration _pressCompleteDuration = MotionDurations.micro;

  /// Радиусы кнопки: круг (пауза) → «пилюля» (играет), как в MD3-плеере.
  static const double _playRadiusPaused = PlayerTransportMetrics.height / 2;
  static const double _playRadiusPlaying = PlayerTransportMetrics.playingRadius;

  late final AnimationController _playAnim = AnimationController(
    vsync: this,
    duration: _animDurationLong,
    value: 0,
  );
  late final AnimationController _prevAnim = AnimationController(
    vsync: this,
    duration: _animDurationShort,
    value: 0,
  );
  late final AnimationController _nextAnim = AnimationController(
    vsync: this,
    duration: _animDurationShort,
    value: 0,
  );

  /// Слушатель создаётся один раз. Иначе AnimatedBuilder на каждом кадре
  /// нажатия отписывается от старого merge и подписывается на новый.
  late final Listenable _pressAnimations = Listenable.merge([
    _playAnim,
    _prevAnim,
    _nextAnim,
  ]);

  bool _isPlayPressed = false;
  bool _isPrevPressed = false;
  bool _isNextPressed = false;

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
    _playAnim.duration = Motion.duration(context, _animDurationLong);
    _prevAnim.duration = Motion.duration(context, _animDurationShort);
    _nextAnim.duration = Motion.duration(context, _animDurationShort);
  }

  @override
  void dispose() {
    _positionSub?.cancel();
    _playAnim.dispose();
    _prevAnim.dispose();
    _nextAnim.dispose();
    super.dispose();
  }

  // --- Унифицированные обработчики нажатий ---

  void _onPointerDown(
    bool isPressed,
    VoidCallback setPressed,
    AnimationController anim,
  ) {
    if (!isPressed) {
      setPressed();
      anim.animateTo(
        1,
        duration: Motion.duration(context, _pressDuration),
        curve: Curves.easeInOutQuart,
      );
    }
  }

  void _onRelease(
    bool isPressed,
    VoidCallback setUnpressed,
    bool Function() stillPressed,
    AnimationController anim,
  ) {
    if (isPressed) {
      setUnpressed();
      if (anim.value >= 0.999) {
        anim.animateTo(
          0,
          duration: Motion.duration(context, _releaseDuration),
          curve: Curves.easeOutBack,
        );
      } else {
        // Принудительная анимация при быстром тапе: фаза нажатия телефона
        // короче [_pressDuration], контроллер не доходит до expanded и
        // откат начинается почти с нуля — движения не видно. Доводим
        // нажатие до 1 коротким рывком, затем откат. Если кнопку нажали
        // снова во время довода — откат не запускаем.
        anim
            .animateTo(
              1.0,
              duration: Motion.duration(context, _pressCompleteDuration),
              curve: Curves.easeOutCubic,
            )
            .then((_) {
              if (!stillPressed()) {
                anim.animateTo(
                  0,
                  duration: Motion.duration(context, _releaseDuration),
                  curve: Curves.easeOutBack,
                );
              }
            });
      }
    }
  }

  void _onPlayPointerDown(PointerDownEvent event) =>
      _onPointerDown(_isPlayPressed, () => _isPlayPressed = true, _playAnim);
  void _onPlayPointerUp(PointerUpEvent event) => _onRelease(
    _isPlayPressed,
    () => _isPlayPressed = false,
    () => _isPlayPressed,
    _playAnim,
  );
  void _onPlayPointerCancel(PointerCancelEvent event) => _onRelease(
    _isPlayPressed,
    () => _isPlayPressed = false,
    () => _isPlayPressed,
    _playAnim,
  );

  void _onPrevPointerDown(PointerDownEvent event) =>
      _onPointerDown(_isPrevPressed, () => _isPrevPressed = true, _prevAnim);
  void _onPrevPointerUp(PointerUpEvent event) => _onRelease(
    _isPrevPressed,
    () => _isPrevPressed = false,
    () => _isPrevPressed,
    _prevAnim,
  );
  void _onPrevPointerCancel(PointerCancelEvent event) => _onRelease(
    _isPrevPressed,
    () => _isPrevPressed = false,
    () => _isPrevPressed,
    _prevAnim,
  );

  void _onNextPointerDown(PointerDownEvent event) =>
      _onPointerDown(_isNextPressed, () => _isNextPressed = true, _nextAnim);
  void _onNextPointerUp(PointerUpEvent event) => _onRelease(
    _isNextPressed,
    () => _isNextPressed = false,
    () => _isNextPressed,
    _nextAnim,
  );
  void _onNextPointerCancel(PointerCancelEvent event) => _onRelease(
    _isNextPressed,
    () => _isNextPressed = false,
    () => _isNextPressed,
    _nextAnim,
  );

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
          animation: _pressAnimations,
          builder: (context, _) {
            final playExpanded = _playAnim.value;
            final prevExpanded = _prevAnim.value;
            final nextExpanded = _nextAnim.value;

            final prevWidth =
                _sideButtonBaseWidth -
                _sideButtonCompressed * playExpanded +
                _sideButtonExpanded * prevExpanded;
            final nextWidth =
                _sideButtonBaseWidth -
                _sideButtonCompressed * playExpanded +
                _sideButtonExpanded * nextExpanded;
            final playWidth =
                _playButtonBaseWidth +
                _playButtonExpanded * playExpanded -
                _playWidthSideReduction * (prevExpanded + nextExpanded);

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
