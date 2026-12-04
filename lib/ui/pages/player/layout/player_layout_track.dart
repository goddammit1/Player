// lib/ui/pages/player/layout/player_layout_track.dart
//
// Дорожка трека, маркер позиции и перемотка. Шесть вариантов рисунка
// делят один рабочий прямоугольник с жестами: тап выставляет позицию,
// перетаскивание показывает время под пальцем и отправляет ровно одну
// команду перемотки при отпускании. Отмена жеста возвращает фактическую
// позицию.

import 'dart:async';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_color_utilities/material_color_utilities.dart'
    show Hct;

import '../../../../core/audio/loudness_envelope.dart';
import '../../../../core/mobile_player/player_layout.dart';
import '../../../../core/platform/haptic_helper.dart';
import '../../../../core/player_service_interface.dart';
import '../../../../core/providers.dart';
import '../../../../l10n/l10n.dart';
import '../../../l10n/display_text.dart';
import '../player_progress_bar.dart';
import 'player_layout_playback.dart';

final playerTrackPeaksProvider = StreamProvider.autoDispose
    .family<List<double>, String>((ref, trackId) {
      return LoudnessEnvelopeService.instance.envelopeForTrack(trackId).map((
        envelope,
      ) {
        final points = envelope?.points;
        if (points == null || points.isEmpty) return const [];
        final count = math.min(points.length, 64);
        return List.generate(count, (index) {
          final start = index * points.length ~/ count;
          final end = (index + 1) * points.length ~/ count;
          var peak = 0.0;
          for (var i = start; i < end; i++) {
            peak = math.max(peak, points[i]);
          }
          return peak.clamp(0.0, 1.0);
        }, growable: false);
      });
    });

class PlayerLayoutTrack extends ConsumerStatefulWidget {
  const PlayerLayoutTrack({
    super.key,
    required this.item,
    required this.player,
    required this.playback,
    required this.colors,
    required this.trackVariant,
    required this.markerVariant,
    required this.markerVisible,
    required this.fallbackDuration,
    this.inset = 16,
  });

  final MediaItem item;
  final PlayerServiceInterface player;
  final PlayerLayoutPlayback playback;
  final AppColors colors;
  final String trackVariant;
  final String markerVariant;
  final bool markerVisible;
  final Duration? fallbackDuration;

  /// Горизонтальный отступ рисунка и жестов. Солвер уменьшает его на
  /// узкой колонке, чтобы рабочая шкала осталась не короче 112 dp.
  final double inset;

  @override
  ConsumerState<PlayerLayoutTrack> createState() => _PlayerLayoutTrackState();
}

class _PlayerLayoutTrackState extends ConsumerState<PlayerLayoutTrack>
    with SingleTickerProviderStateMixin {
  double get _inset => widget.inset;
  late _TrackPalette _trackPalette = _resolveTrackPalette(widget.colors);

  double? _previewFraction;
  bool _dragging = false;
  bool _pressed = false;
  bool _cancelPending = false;
  bool _pointerCancelled = false;
  bool _focused = false;
  double? _pendingSeek;
  String? _pendingSeekItemId;
  String? _dragItemId;
  String? _tapItemId;
  Duration _lastPosition = Duration.zero;
  Duration? _duration;
  double _lastHapticFraction = -1;
  final FocusNode _focusNode = FocusNode(debugLabel: 'player_layout_track');

  bool get _seekEnabled =>
      widget.playback.interactive || widget.playback.onSeek != null;

  late final AnimationController _markerAnim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 120),
    value: 0,
  );

  @override
  void didUpdateWidget(PlayerLayoutTrack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.colors.elevatedHi != widget.colors.elevatedHi) {
      _trackPalette = _resolveTrackPalette(widget.colors);
    }
    // Трек сменился во время жеста или тапа — старая позиция не должна
    // примениться к новому треку.
    if (oldWidget.item.id != widget.item.id) {
      _previewFraction = null;
      _dragging = false;
      _pressed = false;
      _pendingSeek = null;
      _pendingSeekItemId = null;
      _dragItemId = null;
      _tapItemId = null;
      _markerAnim.value = 0;
      final notifier = widget.playback.dragFraction;
      if (notifier.value != null) {
        // didUpdateWidget идёт во время build: уведомлять слушателей
        // ValueNotifier можно только после кадра.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) notifier.value = null;
        });
      }
    }
  }

  @override
  void dispose() {
    _focusNode.dispose();
    _markerAnim.dispose();
    super.dispose();
  }

  void _clearPreview() {
    if (_previewFraction == null && !_dragging) return;
    setState(() {
      _previewFraction = null;
      _dragging = false;
      _pressed = false;
    });
    widget.playback.dragFraction.value = null;
    _markerAnim.reverse();
  }

  void _cancelDrag() {
    // При отмене указателя распознаватель сначала отдаёт onEnd, а затем
    // onCancel. Отложенная перемотка отменяется до следующего кадра.
    _cancelPending = true;
    _pendingSeek = null;
    _clearPreview();
  }

  double? get _durationMs {
    final duration = _duration ?? widget.fallbackDuration;
    if (duration == null || duration <= Duration.zero) return null;
    return duration.inMilliseconds.toDouble();
  }

  double _fractionAt(double dx, double width) {
    final working = (width - _inset * 2).clamp(1.0, double.infinity);
    return ((dx - _inset) / working).clamp(0.0, 1.0);
  }

  void _setPreview(double fraction) {
    setState(() => _previewFraction = fraction);
    widget.playback.dragFraction.value = fraction;
  }

  void _maybeHaptic(double fraction) {
    final enabled = ref.read(vibrationEnabledProvider);
    if (!enabled) return;
    if ((fraction - _lastHapticFraction).abs() >= 0.02) {
      _lastHapticFraction = fraction;
      HapticHelper.microTick(ref: ref);
    }
  }

  void _seekTo(Duration position) {
    final target = position < Duration.zero ? Duration.zero : position;
    final onSeek = widget.playback.onSeek;
    if (onSeek != null) {
      unawaited(onSeek(target));
    } else {
      unawaited(widget.player.seek(target));
    }
    HapticHelper.light(ref: ref);
  }

  void _seekToFraction(double fraction) {
    final ms = _durationMs;
    if (ms == null || !_seekEnabled) return;
    _seekTo(Duration(milliseconds: (fraction * ms).round()));
  }

  void _seekBySeconds(int seconds) {
    if (!_seekEnabled) return;
    var target = _lastPosition + Duration(seconds: seconds);
    final duration = _duration;
    if (duration != null && target > duration) target = duration;
    _seekTo(target);
  }

  void _onDragStart(DragStartDetails details, double width) {
    final ms = _durationMs;
    if (ms == null || !_seekEnabled) return;
    _dragItemId = widget.item.id;
    _lastHapticFraction = -1;
    _dragging = true;
    _pressed = true;
    _markerAnim.forward();
    _setPreview(_fractionAt(details.localPosition.dx, width));
  }

  void _onDragUpdate(DragUpdateDetails details, double width) {
    if (!_dragging) return;
    final fraction = _fractionAt(details.localPosition.dx, width);
    _setPreview(fraction);
    _maybeHaptic(fraction);
  }

  void _onDragEnd(DragEndDetails details, double width) {
    if (!_dragging) return;
    final fraction = _previewFraction;
    final ms = _durationMs;
    final dragItemId = _dragItemId;
    if (fraction != null && ms != null && _seekEnabled) {
      _cancelPending = false;
      _pendingSeek = fraction;
      _pendingSeekItemId = dragItemId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            _cancelPending ||
            _pointerCancelled ||
            _pendingSeekItemId == null ||
            widget.item.id != _pendingSeekItemId ||
            _pendingSeek == null) {
          _pendingSeek = null;
          _pendingSeekItemId = null;
          return;
        }
        final pending = _pendingSeek!;
        _pendingSeek = null;
        _pendingSeekItemId = null;
        _seekTo(Duration(milliseconds: (pending * ms).round()));
      });
    }
    _clearPreview();
  }

  void _onTap(double dx, double width) {
    final ms = _durationMs;
    if (ms == null || !_seekEnabled) return;
    if (_tapItemId == null || _tapItemId != widget.item.id) return;
    _seekToFraction(_fractionAt(dx, width));
  }

  @override
  Widget build(BuildContext context) {
    final peaks = widget.trackVariant == PlayerElementVariants.trackAmplitude
        ? ref.watch(playerTrackPeaksProvider(widget.item.id)).valueOrNull
        : null;
    return PositionBuilder(
      playback: widget.playback,
      builder: (context, position) {
        return DurationBuilder(
          playback: widget.playback,
          builder: (context, streamDuration) {
            _duration = streamDuration ?? widget.fallbackDuration;
            _lastPosition = position;
            final ms = _durationMs;
            final realFraction = ms == null
                ? 0.0
                : (position.inMilliseconds / ms).clamp(0.0, 1.0);
            final fraction = _previewFraction ?? realFraction;
            String? seekValue(int seconds) {
              final duration = _duration;
              if (duration == null) return null;
              var target = _lastPosition + Duration(seconds: seconds);
              if (target < Duration.zero) target = Duration.zero;
              if (target > duration) target = duration;
              return '${formatPlayerTime(target)} / ${formatPlayerTime(duration)}';
            }

            return LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                final height = constraints.maxHeight;
                final valueText = ms == null
                    ? formatPlayerTime(position)
                    : '${formatPlayerTime(Duration(milliseconds: (fraction * ms).round()))} / ${formatPlayerTime(_duration!)}';
                return FocusableActionDetector(
                  key: const Key('player_layout_track_focus'),
                  enabled: _seekEnabled,
                  focusNode: _focusNode,
                  onShowFocusHighlight: (value) {
                    if (value != _focused) {
                      setState(() => _focused = value);
                    }
                  },
                  shortcuts: const {
                    SingleActivator(LogicalKeyboardKey.arrowLeft):
                        _SeekByIntent(-5),
                    SingleActivator(LogicalKeyboardKey.arrowRight):
                        _SeekByIntent(5),
                    SingleActivator(LogicalKeyboardKey.home): _SeekToIntent(0),
                    SingleActivator(LogicalKeyboardKey.end): _SeekToIntent(1),
                  },
                  actions: {
                    _SeekByIntent: CallbackAction<_SeekByIntent>(
                      onInvoke: (intent) {
                        _seekBySeconds(intent.seconds);
                        return null;
                      },
                    ),
                    _SeekToIntent: CallbackAction<_SeekToIntent>(
                      onInvoke: (intent) {
                        _seekToFraction(intent.fraction);
                        return null;
                      },
                    ),
                  },
                  child: Semantics(
                    slider: true,
                    label: context.l10n.playerLayoutTrackSemantics,
                    value: valueText,
                    increasedValue: seekValue(5),
                    decreasedValue: seekValue(-5),
                    onIncrease: ms == null || !_seekEnabled
                        ? null
                        : () => _seekBySeconds(5),
                    onDecrease: ms == null || !_seekEnabled
                        ? null
                        : () => _seekBySeconds(-5),
                    child: Listener(
                      onPointerDown: (_) {
                        _pointerCancelled = false;
                        _tapItemId = widget.item.id;
                      },
                      onPointerCancel: (_) {
                        _pointerCancelled = true;
                      },
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onHorizontalDragStart: (d) => _onDragStart(d, width),
                        onHorizontalDragUpdate: (d) => _onDragUpdate(d, width),
                        onHorizontalDragEnd: (d) => _onDragEnd(d, width),
                        onHorizontalDragCancel: _cancelDrag,
                        onTapDown: (d) {
                          if (!_seekEnabled) return;
                          setState(() => _pressed = true);
                          _markerAnim.forward();
                        },
                        onTapUp: (d) {
                          _onTap(d.localPosition.dx, width);
                          setState(() => _pressed = false);
                          if (!_dragging) _markerAnim.reverse();
                        },
                        onTapCancel: () {
                          setState(() => _pressed = false);
                          if (!_dragging) _markerAnim.reverse();
                        },
                        child: DecoratedBox(
                          decoration: _focused
                              ? BoxDecoration(
                                  border: Border.all(
                                    color: widget.colors.textPrimary,
                                    width: 2,
                                  ),
                                  borderRadius: BorderRadius.circular(8),
                                )
                              : const BoxDecoration(),
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Positioned.fill(
                                child: CustomPaint(
                                  painter:
                                      widget.trackVariant ==
                                              PlayerElementVariants
                                                  .trackSplitBar &&
                                          widget.markerVariant ==
                                              PlayerElementVariants.markerBar &&
                                          widget.markerVisible
                                      ? PlayerSplitTrackPainter(
                                          fraction: fraction,
                                          thumbAnim: _markerAnim,
                                          colors: widget.colors,
                                          inset: _inset,
                                        )
                                      : _TrackPainter(
                                          trackVariant: widget.trackVariant,
                                          markerVariant: widget.markerVariant,
                                          markerVisible: widget.markerVisible,
                                          fraction: fraction,
                                          markerAnim: _markerAnim,
                                          dragging: _dragging || _pressed,
                                          colors: widget.colors,
                                          trackPalette: _trackPalette,
                                          peaks: peaks,
                                          inset: _inset,
                                        ),
                                ),
                              ),
                              if (_dragging && _previewFraction != null)
                                _DragBubble(
                                  left:
                                      (_inset +
                                              _previewFraction! *
                                                  (width - _inset * 2))
                                          .clamp(0.0, width),
                                  width: width,
                                  height: height,
                                  text: _duration == null
                                      ? ''
                                      : formatPlayerTime(
                                          Duration(
                                            milliseconds:
                                                (_previewFraction! *
                                                        _duration!
                                                            .inMilliseconds)
                                                    .round(),
                                          ),
                                        ),
                                  colors: widget.colors,
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }
}

class _SeekByIntent extends Intent {
  const _SeekByIntent(this.seconds);

  final int seconds;
}

class _SeekToIntent extends Intent {
  const _SeekToIntent(this.fraction);

  final double fraction;
}

class _DragBubble extends StatelessWidget {
  const _DragBubble({
    required this.left,
    required this.width,
    required this.height,
    required this.text,
    required this.colors,
  });

  final double left;
  final double width;
  final double height;
  final String text;
  final AppColors colors;

  @override
  Widget build(BuildContext context) {
    const bubbleWidth = 56.0;
    final bubbleLeft = (left - bubbleWidth / 2).clamp(
      0.0,
      (width - bubbleWidth).clamp(0.0, double.infinity),
    );
    return Positioned(
      left: bubbleLeft,
      top: (height / 2) - 48,
      child: IgnorePointer(
        child: Container(
          width: bubbleWidth,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          decoration: BoxDecoration(
            color: colors.elevated,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: colors.outline),
          ),
          child: Text(
            text,
            textAlign: TextAlign.center,
            maxLines: 1,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 11,
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
    );
  }
}

typedef _TrackPalette = ({Color edge, Color unplayed, Color played});

_TrackPalette _resolveTrackPalette(AppColors colors) {
  final accent = Hct.fromInt(colors.elevatedHi.toARGB32());
  Color tone(double chroma, double tone) =>
      Color(Hct.from(accent.hue, chroma, tone).toInt());

  // An opaque edge keeps both parts legible over gradients and blurred cover
  // art. Fixed luminance roles preserve their separation across cover hues.
  return (
    edge: tone(accent.chroma.clamp(0.0, 8.0), 14),
    unplayed: tone(accent.chroma.clamp(0.0, 20.0), 48),
    played: tone(accent.chroma, 74),
  );
}

class _TrackPainter extends CustomPainter {
  _TrackPainter({
    required this.trackVariant,
    required this.markerVariant,
    required this.markerVisible,
    required this.fraction,
    required this.markerAnim,
    required this.dragging,
    required this.colors,
    required this.trackPalette,
    required this.peaks,
    required this.inset,
  }) : super(repaint: markerAnim);

  final String trackVariant;
  final String markerVariant;
  final bool markerVisible;
  final double fraction;
  final Animation<double> markerAnim;
  final bool dragging;
  final AppColors colors;
  final _TrackPalette trackPalette;
  final List<double>? peaks;
  final double inset;

  @override
  void paint(Canvas canvas, Size size) {
    final width = (size.width - inset * 2).clamp(1.0, double.infinity);
    final left = inset;
    final centerY = size.height / 2;
    final x = left + width * fraction.clamp(0.0, 1.0);

    switch (trackVariant) {
      case PlayerElementVariants.trackThinLine:
        _paintThinLine(canvas, left, centerY, width, x);
      case PlayerElementVariants.trackFilledCapsule:
        _paintFilledCapsule(canvas, left, centerY, width, x);
      case PlayerElementVariants.trackSegments:
        _paintSegments(canvas, left, centerY, width, fraction);
      case PlayerElementVariants.trackWave:
        _paintWave(canvas, left, centerY, width, x);
      case PlayerElementVariants.trackTicks:
        _paintTicks(canvas, left, centerY, width, x, fraction);
      case PlayerElementVariants.trackAmplitude:
        final values = peaks;
        if (values == null || values.isEmpty) {
          _paintThinLine(canvas, left, centerY, width, x);
        } else {
          _paintAmplitude(canvas, left, centerY, width, x, values);
        }
      case PlayerElementVariants.trackSplitBar:
      default:
        _paintSplitBar(canvas, left, centerY, width, x, dragging);
    }

    if (markerVisible) {
      _paintMarker(canvas, x, centerY, dragging);
    }
  }

  void _paintSplitBar(
    Canvas canvas,
    double left,
    double centerY,
    double width,
    double x,
    bool dragging,
  ) {
    const height = 12.0;
    const radius = 6.0;
    final gap = dragging ? 7.0 : 4.0;
    final right = left + width;

    final filledRight = x <= left + gap ? left : (x - gap).clamp(left, right);
    if (filledRight - left > 1) {
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTRB(
          left,
          centerY - height / 2,
          filledRight,
          centerY + height / 2,
        ),
        const Radius.circular(radius),
      );
      _paintRail(canvas, rect, trackPalette.played);
    }
    final remainderLeft = x >= right - gap
        ? right
        : (x + gap).clamp(left, right);
    if (right - remainderLeft > 1) {
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTRB(
          remainderLeft,
          centerY - height / 2,
          right,
          centerY + height / 2,
        ),
        const Radius.circular(radius),
      );
      _paintRail(canvas, rect, trackPalette.unplayed);
    }
  }

  void _paintThinLine(
    Canvas canvas,
    double left,
    double centerY,
    double width,
    double x,
  ) {
    const height = 3.0;
    final radius = Radius.circular(height / 2);
    final right = left + width;
    _paintRail(
      canvas,
      RRect.fromRectAndRadius(
        Rect.fromLTRB(left, centerY - height / 2, right, centerY + height / 2),
        radius,
      ),
      trackPalette.unplayed,
    );
    if (x > left) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(left, centerY - height / 2, x, centerY + height / 2),
          radius,
        ),
        Paint()..color = trackPalette.played,
      );
    }
  }

  void _paintAmplitude(
    Canvas canvas,
    double left,
    double centerY,
    double width,
    double x,
    List<double> values,
  ) {
    final count = math.min(values.length, math.max(2, (width / 5).floor()));
    final step = width / count;
    for (var i = 0; i < count; i++) {
      final start = i * values.length ~/ count;
      final end = (i + 1) * values.length ~/ count;
      var peak = 0.0;
      for (var sample = start; sample < end; sample++) {
        peak = math.max(peak, values[sample]);
      }
      final center = left + (i + 0.5) * step;
      final bar = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(center, centerY),
          width: 2,
          height: 4 + peak * 16,
        ),
        const Radius.circular(1),
      );
      _paintRail(
        canvas,
        bar,
        center <= x ? trackPalette.played : trackPalette.unplayed,
        edgeWidth: 0.75,
      );
    }
  }

  void _paintWave(
    Canvas canvas,
    double left,
    double centerY,
    double width,
    double x,
  ) {
    const amplitude = 3.0;
    const wavelength = 14.0;
    final right = left + width;
    // Оставшаяся часть — тонкая прямая линия с тёмным краем для
    // читаемости поверх обложки.
    if (x < right) {
      final start = Offset(x, centerY);
      final end = Offset(right, centerY);
      canvas.drawLine(
        start,
        end,
        Paint()
          ..color = trackPalette.edge
          ..strokeWidth = 4
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawLine(
        start,
        end,
        Paint()
          ..color = trackPalette.unplayed
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round,
      );
    }
    final played = x - left;
    if (played <= 0) return;
    final paint = Paint()
      ..color = trackPalette.played
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final edge = Paint()
      ..color = trackPalette.edge
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (played < 6) {
      final start = Offset(left, centerY);
      final end = Offset(left + played, centerY);
      canvas.drawLine(start, end, edge);
      canvas.drawLine(start, end, paint);
      return;
    }
    final path = Path()..moveTo(left, centerY);
    final fadeOut = math.min(10.0, played * 0.35);
    for (var dx = 1.0; dx < played; dx += 1) {
      final fadeIn = math.min(1.0, dx / 8.0);
      final fadeEnd = math.min(1.0, (played - dx) / fadeOut);
      final envelope = math.min(fadeIn, fadeEnd);
      final y =
          centerY +
          math.sin(dx / wavelength * 2 * math.pi) * amplitude * envelope;
      path.lineTo(left + dx, y);
    }
    path.lineTo(x, centerY);
    canvas.drawPath(path, edge);
    canvas.drawPath(path, paint);
  }

  /// Непрерывная тонкая шкала с рисками на четвертях: концевые короче,
  /// чтобы бегунок оставался виден у самого края.
  void _paintTicks(
    Canvas canvas,
    double left,
    double centerY,
    double width,
    double x,
    double fraction,
  ) {
    const height = 3.0;
    const gap = 4.0;
    const stroke = 1.5;
    final radius = Radius.circular(height / 2);
    final right = left + width;
    _paintRail(
      canvas,
      RRect.fromRectAndRadius(
        Rect.fromLTRB(left, centerY - height / 2, right, centerY + height / 2),
        radius,
      ),
      trackPalette.unplayed,
    );
    if (x > left) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(left, centerY - height / 2, x, centerY + height / 2),
          radius,
        ),
        Paint()..color = trackPalette.played,
      );
    }
    for (var index = 0; index <= 4; index++) {
      final tickX = left + width * index / 4;
      final edgeTick = index == 0 || index == 4;
      final tickHeight = edgeTick ? 3.0 : 5.0;
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(
          tickX - stroke / 2,
          centerY - height / 2 - gap - tickHeight,
          stroke,
          tickHeight,
        ),
        Radius.circular(stroke / 2),
      );
      canvas.drawRRect(
        rect,
        Paint()
          ..color = index / 4 <= fraction + 0.001
              ? trackPalette.played
              : trackPalette.unplayed,
      );
    }
  }

  void _paintFilledCapsule(
    Canvas canvas,
    double left,
    double centerY,
    double width,
    double x,
  ) {
    const height = 12.0;
    final right = left + width;
    final base = RRect.fromRectAndRadius(
      Rect.fromLTRB(left, centerY - height / 2, right, centerY + height / 2),
      const Radius.circular(height / 2),
    );
    _paintRail(canvas, base, trackPalette.unplayed);
    if (x > left) {
      canvas.save();
      canvas.clipRRect(base);
      canvas.drawRect(
        Rect.fromLTRB(left, centerY - height / 2, x, centerY + height / 2),
        Paint()..color = trackPalette.played,
      );
      canvas.restore();
    }
  }

  void _paintSegments(
    Canvas canvas,
    double left,
    double centerY,
    double width,
    double fraction,
  ) {
    const gap = 3.0;
    final count = (width / 18).floor().clamp(1, 24);
    final segmentWidth = (width - gap * (count - 1)) / count;
    final total = width * fraction.clamp(0.0, 1.0);
    final paintFill = Paint()..color = trackPalette.played;
    var position = 0.0;
    for (var i = 0; i < count; i++) {
      final rect = Rect.fromLTWH(
        left + i * (segmentWidth + gap),
        centerY - 4,
        segmentWidth,
        8,
      );
      final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(2));
      final filled = (total - position).clamp(0.0, segmentWidth);
      _paintRail(canvas, rrect, trackPalette.unplayed, edgeWidth: 1);
      if (filled > 0.5) {
        canvas.save();
        canvas.clipRRect(rrect);
        canvas.drawRect(
          Rect.fromLTWH(rect.left, rect.top, filled, rect.height),
          paintFill,
        );
        canvas.restore();
      }
      position += segmentWidth + gap;
    }
  }

  void _paintRail(
    Canvas canvas,
    RRect rect,
    Color color, {
    double edgeWidth = 2,
  }) {
    canvas.drawRRect(
      rect.inflate(edgeWidth),
      Paint()..color = trackPalette.edge,
    );
    canvas.drawRRect(rect, Paint()..color = color);
  }

  void _paintMarker(Canvas canvas, double x, double centerY, bool dragging) {
    final opacity = markerVariant == PlayerElementVariants.markerTouchOnly
        ? (dragging ? 1.0 : markerAnim.value * 0.9)
        : 1.0;
    if (opacity <= 0.01) return;
    final paint = Paint()
      ..color = colors.textPrimary.withValues(alpha: opacity);
    switch (markerVariant) {
      case PlayerElementVariants.markerDot:
        final radius = 7.0 + markerAnim.value;
        canvas.drawCircle(
          Offset(x, centerY),
          radius + 2,
          Paint()..color = colors.background.withValues(alpha: opacity * 0.8),
        );
        canvas.drawCircle(Offset(x, centerY), radius, paint);
      case PlayerElementVariants.markerRing:
        final radius = 6.5 + markerAnim.value * 0.8;
        final center = Offset(x, centerY);
        canvas.drawCircle(
          center,
          radius,
          Paint()..color = colors.background.withValues(alpha: opacity),
        );
        canvas.drawCircle(
          center,
          radius,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = (dragging ? colors.accent : colors.textPrimary)
                .withValues(alpha: opacity),
        );
      case PlayerElementVariants.markerCapsule:
        final height = 8.0 + markerAnim.value;
        final rect = RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(x, centerY),
            width: 16.0 + markerAnim.value * 2,
            height: height,
          ),
          Radius.circular(height / 2),
        );
        canvas.drawRRect(
          rect.inflate(1.5),
          Paint()..color = colors.background.withValues(alpha: opacity),
        );
        canvas.drawRRect(
          rect,
          Paint()
            ..color = (dragging ? colors.accent : colors.textPrimary)
                .withValues(alpha: opacity),
        );
      case PlayerElementVariants.markerTouchOnly:
        final height = 42.0 + markerAnim.value * 6;
        final rect = RRect.fromRectAndRadius(
          Rect.fromLTWH(x - 3, centerY - height / 2, 6, height),
          const Radius.circular(3),
        );
        canvas.drawRRect(rect, paint);
      case PlayerElementVariants.markerBar:
      default:
        final height = 48.0;
        final rect = RRect.fromRectAndRadius(
          Rect.fromLTWH(x - 4, centerY - height / 2, 8, height),
          const Radius.circular(4),
        );
        canvas.drawRRect(
          rect,
          Paint()..color = trackPalette.edge.withValues(alpha: opacity),
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x - 3, centerY - height / 2 + 1, 6, height - 2),
            const Radius.circular(3),
          ),
          Paint()..color = trackPalette.played.withValues(alpha: opacity),
        );
    }
  }

  @override
  bool shouldRepaint(covariant _TrackPainter old) {
    return old.trackVariant != trackVariant ||
        old.markerVariant != markerVariant ||
        old.markerVisible != markerVisible ||
        old.fraction != fraction ||
        old.dragging != dragging ||
        old.inset != inset ||
        old.trackPalette != trackPalette ||
        old.peaks != peaks ||
        old.colors != colors;
  }
}
