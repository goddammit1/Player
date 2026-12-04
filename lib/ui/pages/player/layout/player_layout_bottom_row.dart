// lib/ui/pages/player/layout/player_layout_bottom_row.dart
//
// Общий нижний ряд: подложка repeat / lyrics / queue и отдельный круг more.
// Геометрия и оформление перенесены из PlayerBottomActions без изменений:
// подложка 64 dp, кнопки 48 dp, радиусы 5/половина высоты, зазоры 4/8 dp,
// раскрытие нажатой кнопки со сдвигом соседей и перетаскивание очереди.
//
// Живой плеер, редактор и штатная ветка используют один и тот же виджет,
// поэтому рамки кнопок и внешний вид не могут разойтись.

import 'dart:async';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart' show LoopMode;

import '../../../../core/player_conversions.dart';
import '../../../../core/platform/haptic_helper.dart';
import '../../../../core/providers/global_theme_provider.dart';
import '../../../../core/track_actions.dart';
import '../../../../core/mobile_player/player_layout_metrics.dart';
import '../../../../core/mobile_player/player_layout.dart';
import '../../../../l10n/l10n.dart';
import '../../../../sources/soulseek_models.dart';
import '../../../widgets/queue_sheet.dart';
import '../../../widgets/track_settings_sheet.dart';

/// Размеры и доли штатного нижнего ряда живут в core: их использует и
/// солвер, чтобы рамки редактора совпадали с этим виджетом.

/// Фаза расширения одной кнопки: нажатие и hover ведут одну и ту же
/// анимацию ширины. Контроллеры живут в стейте ряда (а не в кнопках),
/// потому что ширины кнопок взаимозависимы — пересчитываются вместе в
/// одном AnimatedBuilder (соседи сдвигаются).
class _ExpandPhase {
  _ExpandPhase(this.anim);
  final AnimationController anim;
  bool pressed = false;
  bool hovered = false;
  bool get expanded => pressed || hovered;
}

const Duration _kHoverDuration = Duration(milliseconds: 200);
const Duration _kPressDuration = Duration(milliseconds: 100);
const Duration _kReleaseDuration = Duration(milliseconds: 450);
const Duration _kPressCompleteDuration = Duration(milliseconds: 80);
const double _kExpand = 16;
const double _kNeighborPress = 6;

class PlayerBottomRow extends ConsumerStatefulWidget {
  const PlayerBottomRow({
    super.key,
    required this.colors,
    required this.item,
    required this.loopMode,
    required this.lyricsActive,
    required this.interactive,
    required this.queueCtrl,
    required this.width,
    required this.onRepeat,
    this.onLyrics,
    this.onSyncLyrics,
    this.onShowLyrics,
    this.onShowQueue,
    this.includeMore = true,
    this.includePill = true,
    this.allowTrackActions = true,
    this.action,
    this.height = PlayerBottomRowMetrics.buttonHeight,
    this.rowKey,
  });

  final AppColors colors;
  final MediaItem item;
  final LoopMode loopMode;
  final bool lyricsActive;
  final bool interactive;
  final QueueSheetController queueCtrl;

  /// Ширина всего ряда. Если [includeMore] — включает пилюлю, зазор и
  /// круг more; иначе это только ширина пилюли.
  final double width;

  final VoidCallback onRepeat;
  final VoidCallback? onLyrics;
  final VoidCallback? onSyncLyrics;

  /// Пункты меню «Ещё», которые скрыты в раскладке (в штатном ряду
  /// repeat/lyrics/queue всегда видны, поэтому обычно null).
  final VoidCallback? onShowLyrics;
  final VoidCallback? onShowQueue;
  final bool includeMore;
  final bool includePill;
  final bool allowTrackActions;
  final MobilePlayerElementId? action;
  final double height;
  final Key? rowKey;

  @override
  ConsumerState<PlayerBottomRow> createState() => _PlayerBottomRowState();
}

class _PlayerBottomRowState extends ConsumerState<PlayerBottomRow>
    with TickerProviderStateMixin {
  bool _queueDragged = false;
  double _startFingerY = 0;
  double _startValue = 0;

  late final _ExpandPhase _repeat = _ExpandPhase(_phaseController());
  late final _ExpandPhase _lyrics = _ExpandPhase(_phaseController());
  late final _ExpandPhase _more = _ExpandPhase(_phaseController());
  late final _ExpandPhase _queue = _ExpandPhase(_phaseController());

  AnimationController _phaseController() =>
      AnimationController(vsync: this, duration: _kPressDuration, value: 0);

  /// Soulseek: у текущего трека есть живая загрузка (в т.ч. на паузе) —
  /// точка на кнопке меню. Гаснет на completed / cancelled / failed.
  bool _downloading = false;
  StreamSubscription<SoulseekTransferEvent>? _transferSub;

  /// Поколение подписки: снимок старого трека не перезапишет состояние.
  int _transferGeneration = 0;

  @override
  void initState() {
    super.initState();
    _watchTransfers();
  }

  @override
  void didUpdateWidget(PlayerBottomRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.id != widget.item.id ||
        oldWidget.action != widget.action ||
        oldWidget.includeMore != widget.includeMore) {
      _watchTransfers();
    }
  }

  @override
  void dispose() {
    _transferSub?.cancel();
    _repeat.anim.dispose();
    _lyrics.anim.dispose();
    _more.anim.dispose();
    _queue.anim.dispose();
    super.dispose();
  }

  void _press(_ExpandPhase phase, bool enabled) {
    if (!enabled) return;
    phase.pressed = true;
    _syncPhase(phase);
  }

  void _release(_ExpandPhase phase, bool enabled) {
    if (!enabled || !phase.pressed) return;
    phase.pressed = false;
    _syncPhase(phase);
  }

  void _setHovered(_ExpandPhase phase, bool enabled, bool value) {
    if (!enabled || phase.hovered == value) return;
    phase.hovered = value;
    _syncPhase(phase);
  }

  void _syncPhase(_ExpandPhase phase) {
    if (phase.expanded) {
      final fromHover = phase.hovered && !phase.pressed;
      phase.anim.animateTo(
        1,
        duration: fromHover ? _kHoverDuration : _kPressDuration,
        curve: fromHover ? Curves.easeOutCubic : Curves.easeInOutQuart,
      );
    } else if (phase.anim.value >= 0.999) {
      phase.anim.animateTo(
        0,
        duration: _kReleaseDuration,
        curve: Curves.easeOutBack,
      );
    } else {
      phase.anim
          .animateTo(
            1.0,
            duration: _kPressCompleteDuration,
            curve: Curves.easeOutCubic,
          )
          .then((_) {
            if (!phase.expanded) {
              phase.anim.animateTo(
                0,
                duration: _kReleaseDuration,
                curve: Curves.easeOutBack,
              );
            }
          });
    }
  }

  void _watchTransfers() {
    _transferSub?.cancel();
    _transferSub = null;
    _downloading = false;
    final generation = ++_transferGeneration;
    if (!widget.includeMore ||
        (widget.action != null && widget.action != MobilePlayerElementId.more)) {
      return;
    }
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

  void _openMore() {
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
    return SizedBox(
      key: widget.rowKey,
      width: widget.width,
      height: widget.action == null
          ? PlayerBottomRowMetrics.substrateHeight
          : widget.height,
      child: AnimatedBuilder(
        animation: Listenable.merge([
          _repeat.anim,
          _lyrics.anim,
          _more.anim,
          _queue.anim,
        ]),
        builder: (context, _) {
          final queuePress = _queue.anim.value;
          final lyricsPress = _lyrics.anim.value;
          final repeatWidth =
              PlayerBottomRowMetrics.buttonHeight +
              _kExpand * _repeat.anim.value -
              _kNeighborPress * (queuePress + lyricsPress);
          final lyricsWidth =
              PlayerBottomRowMetrics.buttonHeight +
              _kExpand * _lyrics.anim.value -
              _kNeighborPress * queuePress;
          final moreInner =
              PlayerBottomRowMetrics.buttonHeight + _kExpand * _more.anim.value;
          switch (widget.action) {
            case MobilePlayerElementId.repeat:
              return _buildRepeat(widget.width);
            case MobilePlayerElementId.lyrics:
              return _buildLyrics(widget.width);
            case MobilePlayerElementId.queue:
              return _buildQueueButton();
            case MobilePlayerElementId.more:
              return _buildMoreButton(moreInner);
            default:
              break;
          }
          if (!widget.includePill) return _buildMoreButton(moreInner);

          return Row(
            children: [
              Expanded(
                child: Container(
                  key: const Key('player_bottom_row_pill'),
                  height: PlayerBottomRowMetrics.substrateHeight,
                  padding: const EdgeInsets.symmetric(
                    horizontal: PlayerBottomRowMetrics.substratePadding,
                  ),
                  decoration: BoxDecoration(
                    color: widget.colors.background,
                    borderRadius: BorderRadius.circular(
                      PlayerBottomRowMetrics.substrateHeight / 2,
                    ),
                  ),
                  child: Row(
                    children: [
                      _buildRepeat(repeatWidth),
                      const SizedBox(width: PlayerBottomRowMetrics.innerGap),
                      _buildLyrics(lyricsWidth),
                      const SizedBox(width: PlayerBottomRowMetrics.innerGap),
                      Expanded(child: _buildQueueButton()),
                    ],
                  ),
                ),
              ),
              if (widget.includeMore) ...[
                const SizedBox(width: PlayerBottomRowMetrics.pillToMoreGap),
                _buildMoreButton(moreInner),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _buildRepeat(double width) => _buildSquareButton(
    width: width,
    phase: _repeat,
    active: widget.loopMode != LoopMode.off,
    icon: widget.loopMode == LoopMode.one
        ? Icons.repeat_one_rounded
        : Icons.repeat_rounded,
    semanticLabel: context.l10n.repeat,
    capLeft: true,
    enabled: widget.interactive,
    key: const Key('player_bottom_row_repeat'),
    onTap: () {
      HapticHelper.light(ref: ref);
      widget.onRepeat();
    },
  );

  Widget _buildLyrics(double width) => _buildSquareButton(
    width: width,
    phase: _lyrics,
    active: widget.lyricsActive,
    icon: Icons.format_quote_rounded,
    semanticLabel: context.l10n.lyricsToggle,
    key: const Key('player_bottom_row_lyrics'),
    enabled: widget.interactive && widget.onLyrics != null,
    onTap: widget.onLyrics == null
        ? null
        : () {
            HapticHelper.light(ref: ref);
            widget.onLyrics!();
          },
  );

  Widget _buildSquareButton({
    required double width,
    required _ExpandPhase phase,
    required IconData icon,
    required VoidCallback? onTap,
    required bool active,
    required String semanticLabel,
    Key? key,
    bool capLeft = false,
    bool enabled = true,
  }) {
    final radius = widget.height / 2;
    final BorderRadius borderRadius = active
        ? BorderRadius.circular(radius)
        : capLeft
        ? BorderRadius.horizontal(
            left: Radius.circular(radius),
            right: Radius.circular(PlayerBottomRowMetrics.squareRadius),
          )
        : BorderRadius.circular(PlayerBottomRowMetrics.squareRadius);
    return Semantics(
      button: true,
      enabled: enabled && onTap != null,
      label: semanticLabel,
      child: MouseRegion(
        onEnter: (_) => _setHovered(phase, enabled, true),
        onExit: (_) => _setHovered(phase, enabled, false),
        child: Listener(
          onPointerDown: (_) => _press(phase, enabled),
          onPointerUp: (_) => _release(phase, enabled),
          onPointerCancel: (_) => _release(phase, enabled),
          child: GestureDetector(
            onTap: onTap,
            child: SizedBox(
              key: key,
              width: width,
              height: widget.height,
              child: Material(
                color: active
                    ? widget.colors.elevatedHi
                    : widget.colors.elevated,
                borderRadius: borderRadius,
                child: Center(
                  child: Icon(icon, color: widget.colors.textPrimary),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMoreButton(double innerSize) {
    final enabled = widget.interactive && widget.allowTrackActions;
    final separate = widget.action == MobilePlayerElementId.more;
    final outerRadius = BorderRadius.circular(
      math.min(widget.width, widget.height) / 2,
    );
    final padding =
        PlayerBottomRowMetrics.substratePadding *
        (1 - _more.anim.value.clamp(0, 1));
    return Semantics(
      button: true,
      label: context.l10n.moreActions,
      child: MouseRegion(
        onEnter: (_) => _setHovered(_more, enabled, true),
        onExit: (_) => _setHovered(_more, enabled, false),
        child: Listener(
          onPointerDown: (_) => _press(_more, enabled),
          onPointerUp: (_) => _release(_more, enabled),
          onPointerCancel: (_) => _release(_more, enabled),
          child: GestureDetector(
            onTap: enabled ? _openMore : null,
            child: SizedBox(
              key: const Key('player_bottom_row_more'),
              width: separate ? widget.width : PlayerBottomRowMetrics.moreSize,
              height: separate
                  ? widget.height
                  : PlayerBottomRowMetrics.moreSize,
              child: Container(
                decoration: BoxDecoration(
                  color: widget.colors.background,
                  shape: separate ? BoxShape.rectangle : BoxShape.circle,
                  borderRadius: separate ? outerRadius : null,
                ),
                padding: EdgeInsets.all(padding),
                alignment: Alignment.center,
                child: SizedBox(
                  width: separate ? double.infinity : innerSize,
                  height: separate ? double.infinity : innerSize,
                  child: Material(
                    color: widget.colors.elevated,
                    shape: separate
                        ? RoundedRectangleBorder(
                            borderRadius: outerRadius.subtract(
                              BorderRadius.circular(padding),
                            ),
                          )
                        : const CircleBorder(),
                    child: Stack(
                      children: [
                        Center(
                          child: Icon(
                            Icons.more_horiz_rounded,
                            color: widget.colors.textPrimary,
                          ),
                        ),
                        if (_downloading)
                          Positioned(
                            top: 2,
                            right: 2,
                            child: IgnorePointer(
                              child: Container(
                                key: const Key('player_menu_badge'),
                                width: 14,
                                height: 14,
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
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildQueueButton() {
    final enabled = widget.interactive && widget.allowTrackActions;
    final borderRadius = BorderRadius.horizontal(
      left: const Radius.circular(PlayerBottomRowMetrics.squareRadius),
      right: Radius.circular(widget.height / 2),
    );
    return Semantics(
      button: true,
      label: context.l10n.queue,
      child: MouseRegion(
        onEnter: (_) => _setHovered(_queue, enabled, true),
        onExit: (_) => _setHovered(_queue, enabled, false),
        child: Listener(
          onPointerDown: (_) => _press(_queue, enabled),
          onPointerUp: (_) => _release(_queue, enabled),
          onPointerCancel: (_) => _release(_queue, enabled),
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onVerticalDragStart: enabled
                ? (d) {
                    _queueDragged = false;
                    _startFingerY = d.globalPosition.dy;
                    _startValue = widget.queueCtrl.value;
                  }
                : null,
            onVerticalDragUpdate: enabled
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
            onVerticalDragEnd: enabled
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
            child: Material(
              color: widget.colors.elevated,
              borderRadius: borderRadius,
              child: InkWell(
                borderRadius: borderRadius,
                onTap: enabled
                    ? () {
                        HapticHelper.tripleTick(ref: ref);
                        widget.queueCtrl.openPart();
                      }
                    : null,
                child: SizedBox(
                  key: const Key('player_bottom_row_queue'),
                  height: widget.height,
                  child: Center(
                    child: Icon(
                      Icons.queue_music_rounded,
                      color: widget.colors.textPrimary,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
