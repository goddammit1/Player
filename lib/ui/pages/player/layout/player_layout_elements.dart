// lib/ui/pages/player/layout/player_layout_elements.dart
//
// Элементы пользовательской раскладки. Каждый элемент — самодостаточный
// виджет: вариант оформления задаёт только его внешний вид и способ
// нажатия, а команды идут в тот же PlayerServiceInterface, что и у
// штатного плеера. Нажатие анимируется ВНУТРИ прямоугольника элемента,
// поэтому соседние элементы не сдвигаются.

import 'dart:async';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart'
    show AudioProcessingState, MediaItem;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart' show LoopMode;
import 'package:marquee/marquee.dart';

import '../../../../core/lyrics/lyrics_providers.dart';
import '../../../../core/mobile_player/player_layout.dart';
import '../../../../core/mobile_player/player_layout_metrics.dart';
import '../../../../core/mobile_player/player_layout_solver.dart';
import '../../../../core/platform/haptic_helper.dart';
import '../../../../core/player_conversions.dart';
import '../../../../core/player_service_interface.dart';
import '../../../../core/providers/global_theme_provider.dart';
import '../../../../core/track_actions.dart';
import '../../../../l10n/l10n.dart';
import '../../../../models/track.dart';
import '../../../../sources/soulseek_models.dart';
import '../../../l10n/display_text.dart';
import '../../../widgets/add_to_playlist_sheet.dart';
import '../../../widgets/lyrics_editor_sheet.dart';
import '../../../widgets/queue_sheet.dart';
import '../../../widgets/sleep_timer_sheet.dart';
import '../../../widgets/track_details_sheet.dart';
import '../../../widgets/track_settings_sheet.dart';
import '../../player/player_interactive_artwork.dart';
import '../../player/play_pause_icon.dart';
import 'player_layout_playback.dart';

// ─────────────────────────────────────────────────────────────────────────
//  Общие помощники
// ─────────────────────────────────────────────────────────────────────────

TextAlign textAlignOf(String? align) {
  switch (align) {
    case 'left':
      return TextAlign.left;
    case 'right':
      return TextAlign.right;
    case 'center':
    default:
      return TextAlign.center;
  }
}

Alignment alignmentOf(String? align) {
  switch (align) {
    case 'left':
      return Alignment.centerLeft;
    case 'right':
      return Alignment.centerRight;
    case 'center':
    default:
      return Alignment.center;
  }
}

/// Resolves the same inherited font metrics for measurement and rendering.
TextStyle resolvePlayerLayoutTextStyle(BuildContext context, TextStyle style) {
  final resolved = DefaultTextStyle.of(context).style.merge(style);
  return resolved.copyWith(
    inherit: false,
    fontWeight: MediaQuery.boldTextOf(context) ? FontWeight.bold : null,
  );
}

const playerTimeLabelStyle = TextStyle(
  fontSize: 12,
  fontFeatures: [FontFeature.tabularFigures()],
);

const double playerTitleMinimumHeight = 30;

double _shapeRadius(String variant, Size size) {
  switch (variant) {
    case 'circle':
    case 'quotes_circle':
    case 'compact_circle':
    case 'circle_dots':
      return size.shortestSide / 2;
    case 'outline_square':
    case 'filled_square':
      return 14;
    case 'outline':
      return 14;
    case 'pill':
    case 'wide_pill':
      return size.height / 2;
    default:
      return 14;
  }
}

/// Нажатие масштабирует содержимое внутри отведённого прямоугольника;
/// размеры самого элемента не меняются, соседи не сдвигаются.
class _PressScale extends StatefulWidget {
  const _PressScale({
    required this.enabled,
    required this.onTap,
    required this.child,
    this.onPressedChanged,
  });

  final bool enabled;
  final VoidCallback? onTap;
  final Widget child;

  /// Сообщает наружу о начале/конце нажатия. Нужен транспортной строке:
  /// раскрытие кнопок анимируется на уровне ряда, а не отдельной кнопки.
  final ValueChanged<bool>? onPressedChanged;

  @override
  State<_PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<_PressScale> {
  bool _pressed = false;
  bool _focused = false;
  final FocusNode _focusNode = FocusNode(debugLabel: 'player_layout_button');

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  void _down(PointerDownEvent event) {
    if (!widget.enabled) return;
    setState(() => _pressed = true);
    widget.onPressedChanged?.call(true);
  }

  void _up(PointerEvent event) {
    if (!_pressed) return;
    setState(() => _pressed = false);
    widget.onPressedChanged?.call(false);
  }

  void _activate() {
    if (!widget.enabled) return;
    widget.onTap?.call();
  }

  @override
  Widget build(BuildContext context) {
    final focusColor = Theme.of(context).colorScheme.primary;
    return FocusableActionDetector(
      key: const Key('player_layout_button_focus'),
      enabled: widget.enabled,
      focusNode: _focusNode,
      onShowFocusHighlight: (value) {
        if (value != _focused) setState(() => _focused = value);
      },
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
      },
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            _activate();
            return null;
          },
        ),
      },
      child: Listener(
        onPointerDown: _down,
        onPointerUp: _up,
        onPointerCancel: _up,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.enabled ? widget.onTap : null,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            decoration: _focused
                ? BoxDecoration(
                    border: Border.all(color: focusColor, width: 2),
                    borderRadius: BorderRadius.circular(16),
                  )
                : const BoxDecoration(),
            child: AnimatedScale(
              scale: _pressed ? 0.94 : 1.0,
              duration: Duration(milliseconds: _pressed ? 100 : 380),
              curve: _pressed ? Curves.easeInOutQuart : Curves.easeOutBack,
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────
//  Обложка
// ─────────────────────────────────────────────────────────────────────────

class PlayerLayoutArtwork extends StatelessWidget {
  const PlayerLayoutArtwork({
    super.key,
    required this.item,
    required this.player,
    required this.playback,
    required this.radius,
    required this.variant,
    required this.colors,
    required this.interactive,
    this.scaleOnPause = true,
    this.showShadow = true,
  });

  final MediaItem item;
  final PlayerServiceInterface player;
  final PlayerLayoutPlayback playback;
  final double radius;
  final String variant;
  final AppColors colors;
  final bool interactive;
  final bool scaleOnPause;
  final bool showShadow;

  @override
  Widget build(BuildContext context) {
    return PlaybackStateBuilder(
      playback: playback,
      builder: (context, state) {
        // idle-состояние при подписке — не повод менять вид обложки.
        final known = state.processingState != AudioProcessingState.idle;
        final playing = !scaleOnPause || !known || state.playing;
        final effectiveRadius = playing
            ? radius
            : MobilePlayerLayoutSolver.pausedArtworkRadius(radius);
        final framed = variant == PlayerElementVariants.artworkFrame;
        return AnimatedScale(
          scale: playing ? 1.0 : MobilePlayerLayoutSolver.artworkPausedScale,
          duration: const Duration(milliseconds: 400),
          curve: Curves.easeOutCubic,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 400),
            curve: Curves.easeOutCubic,
            decoration: BoxDecoration(
              color: framed ? colors.elevated : null,
              borderRadius: BorderRadius.circular(effectiveRadius),
              boxShadow: [
                if (showShadow)
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.15),
                    blurRadius: 10,
                  ),
              ],
            ),
            child: IgnorePointer(
              ignoring: !interactive,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final size = math.min(
                    constraints.maxWidth,
                    constraints.maxHeight,
                  );
                  final inset = framed
                      ? math.min(
                          MobilePlayerLayoutSolver.artworkFrameInset,
                          size * 0.12,
                        )
                      : 0.0;
                  return PlayerInteractiveArtwork(
                    item: item,
                    size: size,
                    aspectRatio: 1,
                    player: player,
                    inset: inset,
                    borderRadius: math.max(0.0, effectiveRadius - inset),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────
//  Название и исполнитель
// ─────────────────────────────────────────────────────────────────────────

TextStyle playerTitleStyle(String variant, {bool lyrics = false}) {
  switch (variant) {
    case 'compact_left':
      if (lyrics) {
        return const TextStyle(fontSize: 20, fontWeight: FontWeight.w700);
      }
      return _compactTitleStyle;
    case PlayerElementVariants.titleBadge:
      return _compactTitleStyle;
    case 'two_lines':
      return const TextStyle(
        fontSize: 19,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
        height: 1.3,
      );
    case 'large_center':
    default:
      return const TextStyle(
        fontSize: 22,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.4,
      );
  }
}

const _compactTitleStyle = TextStyle(
  fontSize: 19,
  fontWeight: FontWeight.w700,
  letterSpacing: -0.3,
  height: 1.25,
);

TextStyle playerArtistStyle(String variant, {bool lyrics = false}) {
  switch (variant) {
    case 'compact_left':
      if (lyrics) {
        return const TextStyle(fontSize: 16, fontWeight: FontWeight.w500);
      }
      return const TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w500,
        height: 1.3,
      );
    case 'secondary':
      return const TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w500,
        height: 1.3,
      );
    case 'center':
    default:
      return const TextStyle(fontSize: 16, fontWeight: FontWeight.w500);
  }
}

class PlayerLayoutTitle extends StatelessWidget {
  const PlayerLayoutTitle({
    super.key,
    required this.text,
    required this.variant,
    required this.align,
    required this.overflow,
    required this.colors,
    this.lyrics = false,
  });

  final String text;
  final String variant;
  final String? align;
  final String? overflow;
  final AppColors colors;
  final bool lyrics;

  @override
  Widget build(BuildContext context) {
    final base = resolvePlayerLayoutTextStyle(
      context,
      playerTitleStyle(
        variant,
        lyrics: lyrics,
      ).copyWith(color: colors.textPrimary),
    );
    final twoLines = variant == 'two_lines';
    final badge = variant == PlayerElementVariants.titleBadge;
    final alignValue = align ?? 'center';
    final scroll =
        overflow == 'scroll' &&
        !twoLines &&
        !MediaQuery.disableAnimationsOf(context);

    Widget decorate(Widget child) => badge
        ? DecoratedBox(
            key: const Key('player_title_badge'),
            decoration: BoxDecoration(
              color: colors.elevated,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: child,
            ),
          )
        : child;

    if (scroll) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final painter = TextPainter(
            text: TextSpan(text: text, style: base),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
            maxLines: 1,
          )..layout();
          if (painter.width + (badge ? 16 : 0) <= constraints.maxWidth) {
            painter.dispose();
            return Align(
              alignment: alignmentOf(alignValue),
              child: decorate(
                Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: textAlignOf(alignValue),
                  style: base,
                ),
              ),
            );
          }
          painter.dispose();
          return SizedBox(
            width: constraints.maxWidth,
            height: constraints.maxHeight,
            child: decorate(
              Marquee(
                text: text,
                style: base,
                scrollAxis: Axis.horizontal,
                blankSpace: 60,
                velocity: 30,
                pauseAfterRound: const Duration(seconds: 2),
                accelerationDuration: const Duration(milliseconds: 400),
                accelerationCurve: Curves.easeOut,
                decelerationDuration: const Duration(milliseconds: 400),
                decelerationCurve: Curves.easeIn,
                fadingEdgeStartFraction: 0.04,
                fadingEdgeEndFraction: 0.04,
              ),
            ),
          );
        },
      );
    }

    return Align(
      alignment: alignmentOf(alignValue),
      child: decorate(
        Text(
          text,
          maxLines: twoLines ? 2 : 1,
          overflow: TextOverflow.ellipsis,
          textAlign: textAlignOf(alignValue),
          style: base,
        ),
      ),
    );
  }
}

class PlayerLayoutArtist extends StatelessWidget {
  const PlayerLayoutArtist({
    super.key,
    required this.item,
    required this.variant,
    required this.align,
    required this.colors,
    this.lyrics = false,
  });

  final MediaItem item;
  final String variant;
  final String? align;
  final AppColors colors;
  final bool lyrics;

  @override
  Widget build(BuildContext context) {
    final color = variant == 'secondary'
        ? colors.textTertiary
        : colors.textSecondary;
    return Align(
      alignment: alignmentOf(align ?? 'center'),
      child: Text(
        lyrics ? item.artist ?? '' : displayMediaArtist(context, item),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: textAlignOf(align ?? 'center'),
        style: resolvePlayerLayoutTextStyle(
          context,
          playerArtistStyle(variant, lyrics: lyrics).copyWith(color: color),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────
//  Транспорт: назад / воспроизведение / вперёд
// ─────────────────────────────────────────────────────────────────────────

class PlayerLayoutNavButton extends ConsumerStatefulWidget {
  const PlayerLayoutNavButton({
    super.key,
    required this.forward,
    required this.variant,
    required this.player,
    required this.playback,
    required this.colors,
    this.stockShape = false,
    this.onPressedChanged,
  });

  final bool forward;
  final String variant;
  final PlayerServiceInterface player;
  final PlayerLayoutPlayback playback;
  final AppColors colors;
  final bool stockShape;

  /// Нажатие/отпускание для анимации раскрытия транспортной строки.
  final ValueChanged<bool>? onPressedChanged;

  @override
  ConsumerState<PlayerLayoutNavButton> createState() =>
      _PlayerLayoutNavButtonState();
}

class _PlayerLayoutNavButtonState extends ConsumerState<PlayerLayoutNavButton> {
  StreamSubscription<Duration>? _positionSub;
  Duration _position = Duration.zero;

  @override
  void initState() {
    super.initState();
    _position = widget.playback.position;
    if (widget.playback.interactive) {
      _positionSub = widget.player.positionStream.listen(
        (position) => _position = position,
        onError: (Object _) {},
      );
    }
  }

  @override
  void dispose() {
    _positionSub?.cancel();
    super.dispose();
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
    final icon = syncMode
        ? (widget.forward ? Icons.forward_5_rounded : Icons.replay_5_rounded)
        : (widget.forward
              ? Icons.skip_next_rounded
              : Icons.skip_previous_rounded);
    final label = syncMode
        ? (widget.forward ? context.l10n.forward5 : context.l10n.rewind5)
        : (widget.forward
              ? context.l10n.nextTrack
              : context.l10n.previousTrack);

    final bare = widget.variant == PlayerElementVariants.navArrowBare;
    final outlined = widget.variant == PlayerElementVariants.navOutlineSquare;
    final accent = widget.variant == PlayerElementVariants.navAccentSquare;
    // Старый filled_square сохранён для записанных раскладок: он рисуется
    // залитым кругом, как и до появления акцентного квадрата.
    final filled = widget.variant == PlayerElementVariants.navFilledSquare;

    return Semantics(
      button: true,
      label: label,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = Size(constraints.maxWidth, constraints.maxHeight);
          return _PressScale(
            enabled: widget.playback.interactive,
            onPressedChanged: widget.onPressedChanged,
            onTap: () {
              if (syncMode) {
                _seekBy(
                  widget.forward
                      ? const Duration(seconds: 5)
                      : const Duration(seconds: -5),
                );
              } else {
                HapticHelper.light(ref: ref);
                widget.forward
                    ? widget.player.skipToNext()
                    : widget.player.skipToPrevious();
              }
            },
            child: Center(
              child: SizedBox(
                width: bare || widget.stockShape
                    ? size.width
                    : size.shortestSide,
                height: bare || widget.stockShape
                    ? size.height
                    : size.shortestSide,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: bare
                        ? Colors.transparent
                        : (accent || filled
                              ? widget.colors.elevatedHi
                              : widget.colors.elevated),
                    shape: outlined || bare || accent || widget.stockShape
                        ? BoxShape.rectangle
                        : BoxShape.circle,
                    borderRadius: widget.stockShape
                        ? BorderRadius.circular(size.height / 2)
                        : (outlined || accent
                              ? BorderRadius.circular(14)
                              : null),
                    border: outlined
                        ? Border.all(color: widget.colors.outline, width: 1)
                        : null,
                  ),
                  child: Center(
                    child: Icon(
                      icon,
                      color: widget.colors.textPrimary,
                      size: widget.stockShape
                          ? PlayerTransportMetrics.sideIconSize *
                                math.min(
                                  1.0,
                                  size.shortestSide /
                                      PlayerTransportMetrics.sideWidth,
                                )
                          : math.min(
                              bare ? 34 : 28,
                              size.shortestSide * (bare ? 0.5 : 0.46),
                            ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class PlayerLayoutPlayPause extends ConsumerWidget {
  const PlayerLayoutPlayPause({
    super.key,
    required this.variant,
    required this.player,
    required this.playback,
    required this.colors,
    this.stockShape = false,
    this.onPressedChanged,
  });

  final String variant;
  final PlayerServiceInterface player;
  final PlayerLayoutPlayback playback;
  final AppColors colors;
  final bool stockShape;

  /// Нажатие/отпускание для анимации раскрытия транспортной строки.
  final ValueChanged<bool>? onPressedChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PlaybackStateBuilder(
      playback: playback,
      builder: (context, state) {
        final loading =
            state.processingState == AudioProcessingState.loading ||
            state.processingState == AudioProcessingState.buffering;
        final playing = state.playing;
        return Semantics(
          button: true,
          label: playing ? context.l10n.pause : context.l10n.play,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final size = Size(constraints.maxWidth, constraints.maxHeight);
              final bare = variant == PlayerElementVariants.playBare;
              final accentSquare =
                  variant == PlayerElementVariants.playAccentSquare;
              final double visualWidth;
              final double visualHeight;
              final BoxShape shape;
              final BorderRadius? radius;
              switch (variant) {
                case PlayerElementVariants.playCircle:
                  final side = size.shortestSide;
                  visualWidth = side;
                  visualHeight = side;
                  shape = BoxShape.circle;
                  radius = null;
                case PlayerElementVariants.playTallCapsule:
                  visualWidth = math.min(size.width, size.height * 0.62);
                  visualHeight = size.height;
                  shape = BoxShape.rectangle;
                  radius = BorderRadius.circular(visualWidth / 2);
                case PlayerElementVariants.playBare:
                  visualWidth = size.width;
                  visualHeight = size.height;
                  shape = BoxShape.rectangle;
                  radius = null;
                case PlayerElementVariants.playAccentSquare:
                  final side = size.shortestSide;
                  visualWidth = side;
                  visualHeight = side;
                  shape = BoxShape.rectangle;
                  radius = BorderRadius.circular(math.min(18, side * 0.28));
                case PlayerElementVariants.playCapsule:
                default:
                  visualWidth = size.width;
                  visualHeight = size.height;
                  shape = BoxShape.rectangle;
                  radius = BorderRadius.circular(
                    stockShape && playing
                        ? visualHeight *
                              PlayerTransportMetrics.playingRadius /
                              PlayerTransportMetrics.height
                        : visualHeight / 2,
                  );
              }
              final iconSize = stockShape
                  ? PlayerTransportMetrics.playIconSize *
                        math.min(
                          1.0,
                          size.height / PlayerTransportMetrics.height,
                        )
                  : bare
                  ? math.min(40.0, size.shortestSide * 0.55)
                  : math.min(
                      accentSquare ? 30.0 : 26.0,
                      math.min(visualWidth, visualHeight) * 0.36,
                    );
              return _PressScale(
                enabled: playback.interactive,
                onPressedChanged: onPressedChanged,
                onTap: () {
                  playing ? player.pause() : player.play();
                  HapticHelper.medium(ref: ref);
                },
                child: Center(
                  child: SizedBox(
                    width: visualWidth,
                    height: visualHeight,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: bare ? Colors.transparent : colors.elevatedHi,
                        shape: shape,
                        borderRadius: radius,
                      ),
                      child: Center(
                        child: loading
                            ? SizedBox(
                                width: iconSize,
                                height: iconSize,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.4,
                                  color: colors.textPrimary,
                                ),
                              )
                            : PlayPauseIcon(
                                playing: playing,
                                color: colors.textPrimary,
                                size: iconSize,
                              ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────
//  Повтор / текст / очередь / ещё
// ─────────────────────────────────────────────────────────────────────────

String repeatModeLabel(BuildContext context, LoopMode mode) {
  switch (mode) {
    case LoopMode.one:
      return context.l10n.layoutRepeatOne;
    case LoopMode.all:
      return context.l10n.layoutRepeatAll;
    case LoopMode.off:
      return context.l10n.layoutRepeatOff;
  }
}

class PlayerLayoutRepeatButton extends ConsumerWidget {
  const PlayerLayoutRepeatButton({
    super.key,
    required this.variant,
    required this.player,
    required this.playback,
    required this.colors,
  });

  final String variant;
  final PlayerServiceInterface player;
  final PlayerLayoutPlayback playback;
  final AppColors colors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return LoopModeBuilder(
      playback: playback,
      builder: (context, mode) {
        final active = mode != LoopMode.off;
        final pill = variant == 'pill';
        final bare = variant == PlayerElementVariants.controlIconOnly;
        final icon = mode == LoopMode.one
            ? Icons.repeat_one_rounded
            : Icons.repeat_rounded;
        final label = repeatModeLabel(context, mode);
        return Semantics(
          button: true,
          toggled: active,
          label: '${context.l10n.repeat}: $label',
          child: LayoutBuilder(
            builder: (context, constraints) {
              final size = Size(constraints.maxWidth, constraints.maxHeight);
              final side = size.shortestSide;
              final circular = variant == 'circle';
              final square = variant == 'outline_square';
              final visualWidth = bare
                  ? size.width
                  : (circular || square ? side : size.width);
              final visualHeight = bare
                  ? size.height
                  : (circular || square ? side : size.height);
              return _PressScale(
                enabled: playback.interactive,
                onTap: () {
                  HapticHelper.light(ref: ref);
                  player.cycleLoopMode();
                },
                child: Center(
                  child: SizedBox(
                    width: visualWidth,
                    height: visualHeight,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: bare
                            ? Colors.transparent
                            : (active ? colors.elevatedHi : colors.elevated),
                        shape: circular ? BoxShape.circle : BoxShape.rectangle,
                        borderRadius: circular
                            ? null
                            : BorderRadius.circular(
                                square ? 14 : visualHeight / 2,
                              ),
                        border: square
                            ? Border.all(color: colors.outline, width: 1)
                            : null,
                      ),
                      child: Center(
                        child: pill
                            ? Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      icon,
                                      size: math.min(20, side * 0.3),
                                      color: colors.textPrimary,
                                    ),
                                    const SizedBox(width: 6),
                                    Flexible(
                                      child: Text(
                                        label,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: colors.textPrimary,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            : Icon(
                                icon,
                                size: math.min(
                                  bare ? 28 : 26,
                                  side * (bare ? 0.44 : 0.42),
                                ),
                                color: bare && active
                                    ? colors.accent
                                    : colors.textPrimary,
                              ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

class PlayerLayoutLyricsButton extends StatelessWidget {
  const PlayerLayoutLyricsButton({
    super.key,
    required this.variant,
    required this.active,
    required this.colors,
    required this.onTap,
    required this.enabled,
  });

  final String variant;
  final bool active;
  final AppColors colors;
  final VoidCallback? onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final pill = variant == 'pill';
    final bare = variant == PlayerElementVariants.controlIconOnly;
    final label = context.l10n.lyricsToggle;
    return Semantics(
      button: true,
      toggled: active,
      label: label,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = Size(constraints.maxWidth, constraints.maxHeight);
          final side = size.shortestSide;
          final circular = variant == 'quotes_circle';
          final square = variant == 'outline';
          final visualWidth = bare
              ? size.width
              : (circular || square ? side : size.width);
          final visualHeight = bare
              ? size.height
              : (circular || square ? side : size.height);
          return _PressScale(
            enabled: enabled,
            onTap: onTap,
            child: Center(
              child: SizedBox(
                width: visualWidth,
                height: visualHeight,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: bare
                        ? Colors.transparent
                        : (active ? colors.elevatedHi : colors.elevated),
                    shape: circular ? BoxShape.circle : BoxShape.rectangle,
                    borderRadius: circular
                        ? null
                        : BorderRadius.circular(square ? 14 : visualHeight / 2),
                    border: square
                        ? Border.all(color: colors.outline, width: 1)
                        : null,
                  ),
                  child: Center(
                    child: pill
                        ? Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.format_quote_rounded,
                                  size: math.min(20, side * 0.3),
                                  color: colors.textPrimary,
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: colors.textPrimary,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          )
                        : Icon(
                            Icons.format_quote_rounded,
                            size: math.min(
                              bare ? 28 : 26,
                              side * (bare ? 0.44 : 0.42),
                            ),
                            color: bare && active
                                ? colors.accent
                                : colors.textPrimary,
                          ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class PlayerLayoutQueueButton extends ConsumerStatefulWidget {
  const PlayerLayoutQueueButton({
    super.key,
    required this.variant,
    required this.colors,
    required this.queueCtrl,
    required this.interactive,
  });

  final String variant;
  final AppColors colors;
  final QueueSheetController queueCtrl;
  final bool interactive;

  @override
  ConsumerState<PlayerLayoutQueueButton> createState() =>
      _PlayerLayoutQueueButtonState();
}

class _PlayerLayoutQueueButtonState
    extends ConsumerState<PlayerLayoutQueueButton> {
  bool _queueDragged = false;
  double _startFingerY = 0;
  double _startValue = 0;

  void _open() {
    HapticHelper.tripleTick(ref: ref);
    widget.queueCtrl.openPart();
  }

  @override
  Widget build(BuildContext context) {
    final compact = widget.variant == 'compact_circle';
    final labeled = widget.variant == 'pill';
    final bare = widget.variant == PlayerElementVariants.controlIconOnly;
    final label = context.l10n.queue;
    return Semantics(
      button: true,
      label: label,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = Size(constraints.maxWidth, constraints.maxHeight);
          final side = size.shortestSide;
          final radius = _shapeRadius(widget.variant, size);
          return _PressScale(
            enabled: widget.interactive,
            onTap: _open,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragStart: widget.interactive
                  ? (d) {
                      _queueDragged = false;
                      _startFingerY = d.globalPosition.dy;
                      _startValue = widget.queueCtrl.value;
                    }
                  : null,
              onVerticalDragUpdate: widget.interactive
                  ? (d) {
                      final rawDy = _startFingerY - d.globalPosition.dy;
                      final dy = rawDy > 10
                          ? rawDy - 10
                          : (rawDy < -10 ? rawDy + 10 : 0);
                      if (!_queueDragged && rawDy > 5) _queueDragged = true;
                      if (_queueDragged && dy != 0) {
                        const dragDistanceForFullOpen = 690.0;
                        final valueShift = dy / dragDistanceForFullOpen;
                        widget.queueCtrl.setValue(
                          (_startValue + valueShift).clamp(0.0, 1.0),
                        );
                      }
                    }
                  : null,
              onVerticalDragEnd: widget.interactive
                  ? (d) {
                      if (_queueDragged) {
                        widget.queueCtrl.settle(
                          d.primaryVelocity ?? 0,
                          fromButton: true,
                        );
                        _queueDragged = false;
                      }
                    }
                  : null,
              child: Center(
                child: SizedBox(
                  width: compact ? side : size.width,
                  height: compact ? side : size.height,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: bare ? Colors.transparent : widget.colors.elevated,
                      shape: compact ? BoxShape.circle : BoxShape.rectangle,
                      borderRadius: compact
                          ? null
                          : BorderRadius.circular(radius),
                    ),
                    child: Center(
                      child: labeled
                          ? Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.queue_music_rounded,
                                    size: math.min(20, size.shortestSide * 0.3),
                                    color: widget.colors.textPrimary,
                                  ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: widget.colors.textPrimary,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            )
                          : Icon(
                              Icons.queue_music_rounded,
                              size: math.min(
                                bare ? 28 : (compact ? 26 : 28),
                                side * (bare ? 0.44 : (compact ? 0.42 : 0.36)),
                              ),
                              color: widget.colors.textPrimary,
                            ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class PlayerLayoutMoreButton extends ConsumerStatefulWidget {
  const PlayerLayoutMoreButton({
    super.key,
    required this.variant,
    required this.item,
    required this.colors,
    required this.interactive,
    required this.onSyncLyrics,
    this.onShowLyrics,
    this.onShowQueue,
  });

  final String variant;
  final MediaItem item;
  final AppColors colors;
  final bool interactive;
  final VoidCallback? onSyncLyrics;
  final VoidCallback? onShowLyrics;
  final VoidCallback? onShowQueue;

  @override
  ConsumerState<PlayerLayoutMoreButton> createState() =>
      _PlayerLayoutMoreButtonState();
}

class _PlayerLayoutMoreButtonState
    extends ConsumerState<PlayerLayoutMoreButton> {
  bool _downloading = false;
  StreamSubscription<SoulseekTransferEvent>? _transferSub;
  int _transferGeneration = 0;

  @override
  void initState() {
    super.initState();
    _watchTransfers();
  }

  @override
  void didUpdateWidget(PlayerLayoutMoreButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.id != widget.item.id) _watchTransfers();
  }

  @override
  void dispose() {
    _transferSub?.cancel();
    super.dispose();
  }

  void _watchTransfers() {
    _transferSub?.cancel();
    _transferSub = null;
    _downloading = false;
    final generation = ++_transferGeneration;
    final track = PlayerConversions.trackFromExtras(widget.item);
    final source = TrackActions.soulseekSource(track);
    final downloadId = TrackActions.soulseekDownloadId(track);
    if (source == null || downloadId == null) return;
    var sawEvent = false;
    _transferSub = TrackActions.soulseekTransfers(track).listen((event) {
      sawEvent = true;
      _setDownloading(!event.state.isTerminal);
    }, onError: (Object _) {});
    source.getTransfer(downloadId).then((info) {
      if (generation != _transferGeneration || sawEvent) return;
      _setDownloading(info != null && !info.state.isTerminal);
    }, onError: (Object _) {});
  }

  void _setDownloading(bool value) {
    if (!mounted || value == _downloading) return;
    setState(() => _downloading = value);
  }

  void _open(BuildContext context) {
    HapticHelper.tripleTick(ref: ref);
    showTrackSettingsSheet(
      context,
      track: PlayerConversions.trackFromExtras(widget.item),
      currentMediaItem: widget.item,
      onSyncLyrics: widget.onSyncLyrics,
      onShowLyrics: widget.onShowLyrics,
      onShowQueue: widget.onShowQueue,
    );
  }

  @override
  Widget build(BuildContext context) {
    final pill = widget.variant == 'pill';
    final outlined = widget.variant == 'outline_square';
    final bare = widget.variant == PlayerElementVariants.controlIconOnly;
    final label = context.l10n.moreActions;
    return Semantics(
      button: true,
      label: label,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = Size(constraints.maxWidth, constraints.maxHeight);
          final side = size.shortestSide;
          final circular = widget.variant == 'circle_dots';
          final visualWidth = bare
              ? size.width
              : (circular || outlined ? side : size.width);
          final visualHeight = bare
              ? size.height
              : (circular || outlined ? side : size.height);
          return _PressScale(
            enabled: widget.interactive,
            onTap: () => _open(context),
            child: Center(
              child: SizedBox(
                width: visualWidth,
                height: visualHeight,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: bare || outlined
                        ? Colors.transparent
                        : widget.colors.elevated,
                    shape: circular ? BoxShape.circle : BoxShape.rectangle,
                    borderRadius: circular
                        ? null
                        : BorderRadius.circular(
                            outlined ? 14 : visualHeight / 2,
                          ),
                    border: outlined
                        ? Border.all(color: widget.colors.outline, width: 1)
                        : null,
                  ),
                  child: Stack(
                    children: [
                      Center(
                        child: pill
                            ? Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.more_horiz_rounded,
                                      size: math.min(
                                        20,
                                        size.shortestSide * 0.3,
                                      ),
                                      color: widget.colors.textPrimary,
                                    ),
                                    const SizedBox(width: 6),
                                    Flexible(
                                      child: Text(
                                        context.l10n.playerLayoutMoreLabel,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: widget.colors.textPrimary,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            : Icon(
                                outlined
                                    ? Icons.more_vert_rounded
                                    : Icons.more_horiz_rounded,
                                size: math.min(
                                  bare ? 28 : 26,
                                  size.shortestSide * (bare ? 0.44 : 0.42),
                                ),
                                color: widget.colors.textPrimary,
                              ),
                      ),
                      if (_downloading)
                        Positioned(
                          top: 4,
                          right: 4,
                          child: IgnorePointer(
                            child: Container(
                              key: const Key('player_layout_menu_badge'),
                              width: 12,
                              height: 12,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.redAccent,
                                border: Border.all(
                                  color: widget.colors.background,
                                  width: 2,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────
//  Дополнительные кнопки действий (shuffle, sleep timer, details, ...)
// ─────────────────────────────────────────────────────────────────────────

class PlayerLayoutActionButton extends ConsumerStatefulWidget {
  const PlayerLayoutActionButton({
    super.key,
    required this.id,
    required this.variant,
    required this.item,
    required this.player,
    required this.playback,
    required this.colors,
    this.onSyncLyrics,
  });

  final MobilePlayerElementId id;
  final String variant;
  final MediaItem item;
  final PlayerServiceInterface player;
  final PlayerLayoutPlayback playback;
  final AppColors colors;
  final VoidCallback? onSyncLyrics;

  @override
  ConsumerState<PlayerLayoutActionButton> createState() =>
      _PlayerLayoutActionButtonState();
}

class _PlayerLayoutActionButtonState
    extends ConsumerState<PlayerLayoutActionButton> {
  bool _isCached = false;
  bool _downloading = false;
  StreamSubscription<String>? _cacheChangesSub;

  @override
  void initState() {
    super.initState();
    _initDownloadState();
  }

  @override
  void didUpdateWidget(PlayerLayoutActionButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.id != widget.item.id ||
        oldWidget.id != widget.id ||
        oldWidget.playback.interactive != widget.playback.interactive) {
      _cacheChangesSub?.cancel();
      _cacheChangesSub = null;
      _isCached = false;
      _downloading = false;
      _initDownloadState();
    }
  }

  @override
  void dispose() {
    _cacheChangesSub?.cancel();
    super.dispose();
  }

  void _initDownloadState() {
    if (widget.id != MobilePlayerElementId.download ||
        !widget.playback.interactive) {
      return;
    }
    final track = PlayerConversions.trackFromExtras(widget.item);
    _cacheChangesSub = TrackActions.cacheChanges
        .where((id) => id == track.globalId)
        .listen((_) => _checkCache(track));
    unawaited(_checkCache(track));
  }

  Future<void> _checkCache(Track track) async {
    try {
      final status = await TrackActions.cacheStatus(track);
      if (!mounted) return;
      setState(() {
        _isCached = status.isCached;
        _downloading = status.isDownloading;
      });
    } catch (_) {}
  }

  Future<void> _handleTap() async {
    final track = PlayerConversions.trackFromExtras(widget.item);
    switch (widget.id) {
      case MobilePlayerElementId.shuffle:
        HapticHelper.light(ref: ref);
        await widget.player.shuffleQueue();
      case MobilePlayerElementId.sleepTimer:
        HapticHelper.light(ref: ref);
        await showSleepTimerSheet(context);
      case MobilePlayerElementId.details:
        HapticHelper.light(ref: ref);
        await showTrackDetailsSheet(context, track);
      case MobilePlayerElementId.addToPlaylist:
        HapticHelper.light(ref: ref);
        await showAddToPlaylistSheet(context, track);
      case MobilePlayerElementId.editLyrics:
        HapticHelper.light(ref: ref);
        final result = await showLyricsEditorSheet(
          context,
          track: track,
          globalId: track.globalId,
          canSync: widget.onSyncLyrics != null,
        );
        if (mounted && result == LyricsEditorResult.savedAndSync) {
          widget.onSyncLyrics?.call();
        }
      case MobilePlayerElementId.download:
        HapticHelper.light(ref: ref);
        if (_downloading) return;
        setState(() => _downloading = true);
        try {
          if (_isCached) {
            await TrackActions.deleteCache(track);
          } else {
            await TrackActions.download(track);
          }
          if (!mounted) return;
          await _checkCache(track);
        } catch (_) {
          if (!mounted) return;
          setState(() => _downloading = false);
        }
      default:
        break;
    }
  }

  IconData _iconFor({bool timerActive = false}) {
    switch (widget.id) {
      case MobilePlayerElementId.shuffle:
        return Icons.shuffle_rounded;
      case MobilePlayerElementId.sleepTimer:
        return timerActive ? Icons.bedtime_rounded : Icons.bedtime_outlined;
      case MobilePlayerElementId.details:
        return Icons.info_outline_rounded;
      case MobilePlayerElementId.addToPlaylist:
        return Icons.playlist_add_rounded;
      case MobilePlayerElementId.editLyrics:
        return Icons.edit_outlined;
      case MobilePlayerElementId.download:
        return _isCached
            ? Icons.download_done_rounded
            : Icons.download_rounded;
      default:
        return Icons.circle_outlined;
    }
  }

  String _labelFor(BuildContext context) {
    final l = context.l10n;
    switch (widget.id) {
      case MobilePlayerElementId.shuffle:
        return l.layoutElementShuffle;
      case MobilePlayerElementId.sleepTimer:
        return l.layoutElementSleepTimer;
      case MobilePlayerElementId.details:
        return l.layoutElementDetails;
      case MobilePlayerElementId.addToPlaylist:
        return l.layoutElementAddToPlaylist;
      case MobilePlayerElementId.editLyrics:
        return l.layoutElementEditLyrics;
      case MobilePlayerElementId.download:
        return l.layoutElementDownload;
      default:
        return widget.id.id;
    }
  }

  Widget _buildSurface({
    required BuildContext context,
    required bool active,
    required IconData icon,
  }) {
    final colors = widget.colors;
    final label = _labelFor(context);
    final pill = widget.variant == PlayerElementVariants.actionPill;
    final outlined = widget.variant == PlayerElementVariants.actionOutlineSquare;
    final bare = widget.variant == PlayerElementVariants.controlIconOnly;
    final circular = widget.variant == PlayerElementVariants.actionCircle;

    return Semantics(
      button: true,
      toggled: active ? true : null,
      label: label,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = Size(constraints.maxWidth, constraints.maxHeight);
          final side = size.shortestSide;
          final visualWidth = bare || pill ? size.width : side;
          final visualHeight = bare || pill ? size.height : side;
          return _PressScale(
            enabled: widget.playback.interactive,
            onTap: widget.playback.interactive ? _handleTap : null,
            child: Center(
              child: SizedBox(
                width: visualWidth,
                height: visualHeight,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: bare || outlined
                        ? Colors.transparent
                        : (active ? colors.elevatedHi : colors.elevated),
                    shape: circular ? BoxShape.circle : BoxShape.rectangle,
                    borderRadius: circular
                        ? null
                        : BorderRadius.circular(
                            outlined ? 14 : visualHeight / 2,
                          ),
                    border: outlined
                        ? Border.all(
                            color: active ? colors.textPrimary : colors.outline,
                            width: 1,
                          )
                        : null,
                  ),
                  child: Center(
                    child: _downloading
                        ? SizedBox(
                            width: math.min(20, side * 0.36),
                            height: math.min(20, side * 0.36),
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: colors.textPrimary,
                            ),
                          )
                        : pill
                        ? Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  icon,
                                  size: math.min(20, side * 0.32),
                                  color: colors.textPrimary,
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: colors.textPrimary,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          )
                        : Icon(
                            icon,
                            size: math.min(
                              bare ? 28 : 26,
                              side * (bare ? 0.44 : 0.42),
                            ),
                            color: (bare || outlined) && active
                                ? colors.accent
                                : colors.textPrimary,
                          ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.id == MobilePlayerElementId.sleepTimer &&
        widget.playback.interactive) {
      return StreamBuilder<SleepTimerMode>(
        stream: widget.player.sleepTimerModeStream,
        initialData: widget.player.sleepTimerMode,
        builder: (context, snap) {
          final active = (snap.data ?? SleepTimerMode.off) != SleepTimerMode.off;
          return _buildSurface(
            context: context,
            active: active,
            icon: _iconFor(timerActive: active),
          );
        },
      );
    }
    return _buildSurface(
      context: context,
      active: widget.id == MobilePlayerElementId.download && _isCached,
      icon: _iconFor(),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────
//  Отметки времени
// ─────────────────────────────────────────────────────────────────────────

class PlayerLayoutTimeLabel extends StatelessWidget {
  const PlayerLayoutTimeLabel({
    super.key,
    required this.id,
    required this.variant,
    required this.align,
    required this.timeMode,
    required this.playback,
    required this.fallbackDuration,
    required this.colors,
  });

  final MobilePlayerElementId id;
  final String variant;
  final String? align;
  final String? timeMode;
  final PlayerLayoutPlayback playback;
  final Duration? fallbackDuration;
  final AppColors colors;

  bool get _isElapsed => id == MobilePlayerElementId.elapsed;

  @override
  Widget build(BuildContext context) {
    final style = resolvePlayerLayoutTextStyle(
      context,
      playerTimeLabelStyle.copyWith(
        color: _isElapsed ? colors.textPrimary : colors.textSecondary,
      ),
    );
    return PositionBuilder(
      playback: playback,
      builder: (context, position) {
        return DurationBuilder(
          playback: playback,
          builder: (context, streamDuration) {
            final duration = streamDuration ?? fallbackDuration;
            final hasDuration = duration != null && duration > Duration.zero;
            return ValueListenableBuilder<double?>(
              valueListenable: playback.dragFraction,
              builder: (context, dragFraction, _) {
                final effectivePosition = hasDuration && dragFraction != null
                    ? duration * dragFraction
                    : position;
                final remaining = hasDuration
                    ? duration - effectivePosition
                    : null;
                final String value;
                final remainingMode = timeMode ?? variant;
                if (_isElapsed) {
                  value = formatPlayerTime(effectivePosition);
                } else if (!hasDuration) {
                  value = '—:—';
                } else if (remainingMode == 'remaining') {
                  value = '-${formatPlayerTime(remaining!)}';
                } else {
                  value = formatPlayerTime(duration);
                }
                final labeled = variant == 'labeled';
                final text = !labeled
                    ? value
                    : _isElapsed
                    ? context.l10n.layoutElapsedValue(value)
                    : remainingMode == 'remaining'
                    ? context.l10n.layoutRemainingValue(value)
                    : context.l10n.layoutDurationValue(value);
                final label = Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: textAlignOf(align),
                  style: style,
                );
                return Align(
                  alignment: alignmentOf(align),
                  child: variant == PlayerElementVariants.timePill
                      ? DecoratedBox(
                          key: ValueKey('player_time_pill_${id.id}'),
                          decoration: BoxDecoration(
                            color: colors.elevated.withValues(alpha: 0.8),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 5),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: label,
                            ),
                          ),
                        )
                      : label,
                );
              },
            );
          },
        );
      },
    );
  }
}
