import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:player/core/platform/haptic_helper.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import '../../core/providers.dart';
import '../../l10n/l10n.dart';
import '../l10n/display_text.dart';
import '../../sources/conversion.dart';
import '../widgets/track_settings_sheet.dart';
import '../../core/player_service_interface.dart';
import 'artwork.dart';
import '../desktop/desktop_layout.dart';
import '../../core/artwork_helper.dart';
import '../../models/track.dart';
import '../effects/motion.dart';

String _formatDuration(Duration? d) {
  if (d == null) return '--:--';
  final totalSeconds = d.inSeconds;
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  final ss = seconds.toString().padLeft(2, '0');
  if (hours > 0) {
    final mm = minutes.toString().padLeft(2, '0');
    return '$hours:$mm:$ss';
  }
  return '$minutes:$ss';
}

class QueueSheetController extends ChangeNotifier {
  QueueSheetController({
    required this.vsync,
    this.scaleDuration = _identity,
  }) {
    _anim = AnimationController(
      vsync: vsync,
      duration: scaleDuration(MotionDurations.sheet),
      value: 0,
    )..addListener(notifyListeners);
  }

  final TickerProvider vsync;
  late final AnimationController _anim;

  /// Масштаб длительностей из MotionScope. Контроллер не виджет, поэтому
  /// функцию передаёт владелец (PlayerContent) в didChangeDependencies.
  Duration Function(Duration) scaleDuration;

  static Duration _identity(Duration duration) => duration;

  static const double partPosition = 0.62;
  static const double fullThreshold = 0.82;

  double get value => _anim.value;
  bool get isClosed => _anim.value <= 0.001;
  bool get isFull => _anim.value >= 0.999;

  void openPart() => _anim.animateTo(
    partPosition,
    duration: scaleDuration(MotionDurations.sheetPart),
    curve: Curves.easeOutCubic,
  );

  void openFull() => _anim.animateTo(
    1,
    duration: scaleDuration(MotionDurations.sheetFull),
    curve: Curves.easeOutCubic,
  );

  void close() => _anim.animateTo(
    0,
    duration: scaleDuration(MotionDurations.sheetClose),
    curve: Curves.easeOutCubic,
  );

  void drag(double delta, double maxHeight) {
    if (maxHeight <= 0) return;
    _anim.value = (_anim.value - delta / maxHeight).clamp(0.0, 1.0);
  }

  void setValue(double v) {
    _anim.value = v.clamp(0.0, 1.0);
  }

  void settle(double velocity, {required bool fromButton}) {
    const fling = 700;
    final v = value;

    if (fromButton) {
      if (v >= fullThreshold) {
        openFull();
      } else if (velocity > fling && v < partPosition * 0.6) {
        close();
      } else {
        openPart();
      }
      return;
    }

    if (velocity < -fling) {
      v < partPosition ? openPart() : openFull();
      return;
    }
    if (velocity > fling) {
      v > partPosition ? openPart() : close();
      return;
    }
    final toClose = v;
    final toPart = (v - partPosition).abs();
    final toFull = (1 - v);
    if (toClose < toPart && toClose < toFull) {
      close();
    } else if (toFull < toPart) {
      openFull();
    } else {
      openPart();
    }
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }
}

class QueueSheet extends ConsumerWidget {
  const QueueSheet({super.key, required this.controller, required this.player});

  final QueueSheetController controller;
  final PlayerServiceInterface player;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(vibrationEnabledProvider);
    final colors = ref.watch(animatedPaletteProvider);
    final media = MediaQuery.of(context);
    final maxHeight = media.size.height;
    final topInset = media.padding.top;
    final bottomInset = media.padding.bottom;

    // Заголовок и список строятся один раз на изменение темы/очереди.
    // Драг шторки обновляет только геометрию в _QueueBody.
    final staticChild = _QueueStatic(
      header: _Header(
        player: player,
        controller: controller,
        colors: colors,
      ),
      list: _QueueList(
        vibrationEnabled: enabled,
        controller: controller,
        player: player,
        bottomInset: bottomInset,
        maxHeight: maxHeight,
        colors: colors,
      ),
    );

    return AnimatedBuilder(
      animation: controller,
      child: staticChild,
      builder: (context, staticChild) {
        final t = controller.value;
        final isClosed = controller.isClosed;

        // Fade содержимого: быстрый и только в самом конце сворачивания
        // (последние ~12% пути), поэтому почти не заметен.
        final contentOpacity = isClosed ? 0.0 : (t / 0.12).clamp(0.0, 1.0);

        final scrimOpacity = (t / QueueSheetController.partPosition * 0.5)
            .clamp(0.0, 0.5);

        const peekOffset = 0.16;
        final closedOffset = maxHeight * (1 - peekOffset);
        final slideOffset = (1 - t) * closedOffset;

        return Positioned.fill(
          child: ExcludeFocus(
            excluding: isClosed,
            child: ExcludeSemantics(
              excluding: isClosed,
              child: IgnorePointer(
                ignoring: isClosed,
                child: Stack(
                  children: [
                    // ── Scrim: solid dark overlay, no blur ────────────────────
                    Positioned.fill(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: controller.close,
                        onVerticalDragUpdate: (d) =>
                            controller.drag(d.primaryDelta ?? 0, maxHeight),
                        onVerticalDragEnd: (d) => controller.settle(
                          d.primaryVelocity ?? 0,
                          fromButton: false,
                        ),
                        child: Container(
                          color: Colors.black.withValues(alpha: scrimOpacity),
                        ),
                      ),
                    ),

                    Positioned.fill(
                      child: Transform.translate(
                        offset: Offset(0, slideOffset),
                        child: Opacity(
                          opacity: contentOpacity,
                          child: _QueueBody(
                            staticChild: staticChild! as _QueueStatic,
                            controller: controller,
                            maxHeight: maxHeight,
                            topInset: topInset,
                            colors: colors,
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
    );
  }
}

/// Уже построенные тяжёлые части шторки. Передаются через `child`
/// AnimatedBuilder, чтобы кадры драга их не пересобирали.
class _QueueStatic extends StatelessWidget {
  const _QueueStatic({required this.header, required this.list});

  final Widget header;
  final Widget list;

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

class _QueueBody extends StatelessWidget {
  const _QueueBody({
    required this.staticChild,
    required this.controller,
    required this.maxHeight,
    required this.topInset,
    required this.colors,
  });

  final _QueueStatic staticChild;
  final QueueSheetController controller;
  final double maxHeight;
  final double topInset;
  final dynamic colors;

  @override
  Widget build(BuildContext context) {
    final t = controller.value;
    final fullProgress =
        ((t - QueueSheetController.partPosition) /
                (1 - QueueSheetController.partPosition))
            .clamp(0.0, 1.0);
    final topPad = topInset * fullProgress;

    final visibleHeight = (maxHeight * t).clamp(0.0, maxHeight);
    final contentHeight = visibleHeight.clamp(
      maxHeight * QueueSheetController.partPosition,
      maxHeight,
    );

    return GestureDetector(
      // ← ОДИН GestureDetector на всю шторку
      behavior: HitTestBehavior.translucent,
      onVerticalDragUpdate: (details) {
        if (controller.isClosed) return;
        controller.drag(details.delta.dy, maxHeight);
      },
      onVerticalDragEnd: (details) {
        if (controller.isClosed) return;
        controller.settle(details.primaryVelocity ?? 0, fromButton: false);
      },
      child: Align(
        alignment: Alignment.bottomCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: isDesktop ? 560 : double.infinity,
          ),
          child: Material(
            color: colors.background,
            clipBehavior: Clip.antiAlias,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            child: ClipRect(
              child: OverflowBox(
                alignment: Alignment.topCenter,
                minHeight: contentHeight,
                maxHeight: contentHeight,
                child: SizedBox(
                  height: contentHeight,
                  child: Column(
                    children: [
                      Padding(
                        // ← убрали GestureDetector, оставили Padding
                        padding: EdgeInsets.only(top: topPad),
                        child: staticChild.header,
                      ),
                      Expanded(child: staticChild.list),
                    ],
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

class _Header extends StatelessWidget {
  const _Header({
    required this.player,
    required this.controller,
    required this.colors,
  });
  final PlayerServiceInterface player;
  final QueueSheetController controller;
  final dynamic colors;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 10),
        Container(
          width: 40,
          height: 4,
          decoration: BoxDecoration(
            color: colors.textPrimary,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(height: 12),

        StreamBuilder<MediaItem?>(
          stream: player.mediaItem,
          builder: (context, snap) {
            final item = snap.data;
            final track = Row(
              children: [
                if (item != null)
                  Artwork(
                    url: item.artUri?.toString(),
                    trackId: item.extras?['trackId'] as String?,
                    artist: item.artist,
                    title: item.title,
                    size: 56,
                    aspectRatio: artAspectRatio(item),
                    borderRadius: 12,
                    memCacheSize: 128,
                  )
                else
                  const SizedBox(width: 56, height: 56),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        item?.title ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0,
                        ),
                      ),
                      Text(
                        displayMediaArtist(context, item),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () {
                    if (item == null) return;
                    showTrackSettingsSheet(
                      context,
                      track: mediaItemToTrack(item),
                      currentMediaItem: item,
                    );
                  },
                  icon: Icon(
                    Icons.more_vert_rounded,
                    color: colors.textPrimary,
                  ),
                ),
              ],
            );
            final actions = Row(
              children: [
                Expanded(
                  child: _ShuffleButton(player: player, colors: colors),
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: _RepeatButton(player: player, colors: colors),
                ),
              ],
            );
            final size = MediaQuery.sizeOf(context);
            final compact = size.height < 480 && size.width >= 460;
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: compact
                  ? Row(
                      children: [
                        Expanded(child: track),
                        const SizedBox(width: 8),
                        Expanded(child: actions),
                      ],
                    )
                  : Column(
                      children: [track, const SizedBox(height: 12), actions],
                    ),
            );
          },
        ),

        const SizedBox(height: 8),

        StreamBuilder<List<Track>>(
          stream: player.trackQueueStream,
          initialData: player.trackQueue,
          builder: (context, snap) {
            final count = snap.data?.length ?? 0;
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Semantics(
                        container: true,
                        header: true,
                        onDismiss: controller.close,
                        child: Text(
                          context.l10n.queue,
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 16,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        context.l10n.songCount(count),
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}

class _ShuffleButton extends StatelessWidget {
  const _ShuffleButton({required this.player, required this.colors});
  final PlayerServiceInterface player;
  final dynamic colors;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: colors.elevated,
      borderRadius: const BorderRadius.only(
        topLeft: Radius.circular(32),
        bottomLeft: Radius.circular(32),
        topRight: Radius.circular(5),
        bottomRight: Radius.circular(5),
      ),
      child: InkWell(
        onTap: () => player.shuffleQueue(),
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(32),
          bottomLeft: Radius.circular(32),
          topRight: Radius.circular(5),
          bottomRight: Radius.circular(5),
        ),
        child: Container(
          height: 50,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.shuffle_rounded, color: colors.textPrimary, size: 24),
              const SizedBox(width: 12),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    context.l10n.shuffle,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RepeatButton extends StatelessWidget {
  const _RepeatButton({required this.player, required this.colors});
  final PlayerServiceInterface player;
  final dynamic colors;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<LoopMode>(
      stream: player.loopModeStream,
      initialData: player.loopMode,
      builder: (context, snap) {
        final mode = snap.data ?? LoopMode.off;
        final isActive = mode != LoopMode.off;

        final borderRadius = isActive
            ? BorderRadius.circular(32)
            : const BorderRadius.only(
                topLeft: Radius.circular(5),
                bottomLeft: Radius.circular(5),
                topRight: Radius.circular(32),
                bottomRight: Radius.circular(32),
              );

        return Material(
          color: colors.elevated,
          borderRadius: borderRadius,
          child: InkWell(
            onTap: player.cycleLoopMode,
            borderRadius: borderRadius,
            child: Container(
              height: 50,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    mode == LoopMode.one
                        ? Icons.repeat_one_rounded
                        : Icons.repeat_rounded,
                    color: colors.textPrimary,
                    size: 24,
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        context.l10n.repeat,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

// ============================================================
// _QueueList — ReorderableListView.builder
// ============================================================
class _QueueList extends StatefulWidget {
  const _QueueList({
    required this.vibrationEnabled,
    required this.controller,
    required this.player,
    required this.bottomInset,
    required this.maxHeight,
    required this.colors,
  });

  final QueueSheetController controller;
  final bool vibrationEnabled;
  final PlayerServiceInterface player;
  final double bottomInset;
  final double maxHeight;
  final dynamic colors;

  @override
  State<_QueueList> createState() => _QueueListState();
}

class _QueueListState extends State<_QueueList> {
  final ScrollController _scrollController = ScrollController();
  int _lastCurrentIndex = -1;
  bool _wasClosed = true;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToIndex(int index, int totalCount) {
    if (!_scrollController.hasClients) return;
    if (index < 0 || index >= totalCount) return;

    const itemHeight = 64.0;
    final targetOffset = index * itemHeight;
    final maxScroll = _scrollController.position.maxScrollExtent;
    final clampedOffset = targetOffset.clamp(0.0, maxScroll);

    _scrollController.animateTo(
      clampedOffset,
      duration: Motion.duration(context, MotionDurations.page),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, child) {
        final closed = widget.controller.isClosed;
        if (closed) {
          _lastCurrentIndex = -1;
        } else if (_wasClosed) {
          // Шторка только что открылась: текущий трек мог не смениться, и
          // StreamBuilder ниже (закэшированный child) не перестроится —
          // прокручиваем явно.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            _scrollToIndex(
              widget.player.currentIndex,
              widget.player.trackQueue.length,
            );
          });
        }
        _wasClosed = closed;
        return child!;
      },
      child: StreamBuilder<List<Track>>(
        // Очередь — из trackQueueStream: мутации (удаление, перестановка)
        // не всегда меняют индекс, и список иначе не перестраивался бы.
        stream: widget.player.trackQueueStream,
        initialData: widget.player.trackQueue,
        builder: (context, qSnap) {
          final tracks = qSnap.data ?? const <Track>[];
          return StreamBuilder<int>(
            stream: widget.player.currentIndexStream,
            initialData: widget.player.currentIndex,
            builder: (context, iSnap) {
              final current = iSnap.data ?? -1;
              // Ключ строки: id трека + номер его повтора в очереди. Позиция
              // в ключ не входит — иначе при перестановке у всех сдвинутых
              // строк менялся бы ключ и Flutter пересоздавал бы их.
              final seen = <String, int>{};
              final keys = <String>[];
              for (final t in tracks) {
                final n = seen.update(
                  t.globalId,
                  (v) => v + 1,
                  ifAbsent: () => 0,
                );
                keys.add('${t.globalId}#$n');
              }
              final all = tracks.map((t) {
                final art = ArtworkHelper.resolveEffectiveArtwork(
                  fallbackUrl: t.artworkUrl,
                  trackId: t.id,
                );
                return MediaItem(
                  id: t.globalId,
                  title: t.title,
                  artist: t.artist,
                  duration: t.duration,
                  artUri: art != null && art.isNotEmpty
                      ? Uri.tryParse(art)
                      : null,
                  extras: {
                    'sourceId': t.sourceId,
                    'trackId': t.id,
                    'originalArtworkUrl': t.artworkUrl,
                  },
                );
              }).toList();

              if (current >= 0 && current != _lastCurrentIndex) {
                _lastCurrentIndex = current;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  _scrollToIndex(current, all.length);
                });
              }

              if (all.isEmpty) {
                return SizedBox.expand(
                  // ← растянуть
                  child: Center(
                    child: Text(
                      context.l10n.queueEmpty,
                      style: TextStyle(color: widget.colors.textSecondary),
                    ),
                  ),
                );
              }

              return ReorderableListView.builder(
                scrollController: _scrollController,
                padding: EdgeInsets.only(
                  top: 2,
                  bottom: 24 + widget.bottomInset,
                ),
                itemCount: all.length,
                proxyDecorator: _proxyDecorator,
                onReorder: (oldIndex, newIndex) {
                  if (newIndex > oldIndex) newIndex -= 1;
                  widget.player.reorderQueueItem(oldIndex, newIndex);
                },
                itemBuilder: (context, index) {
                  final m = all[index];
                  final isCurrent = index == current;

                  if (isCurrent) {
                    return _QueueTile(
                      key: ValueKey(keys[index]),
                      index: index,
                      media: m,
                      isHighlighted: true,
                      onTap: () {},
                      onDismissed: null,
                      colors: widget.colors,
                    );
                  }

                  return _DismissibleQueueTile(
                    enabled: widget.vibrationEnabled,
                    key: ValueKey(keys[index]),
                    index: index,
                    media: m,
                    isHighlighted: false,
                    onTap: () => widget.player.skipToQueueItem(index),
                    onDismissed: () => widget.player.removeFromQueue(index),
                    colors: widget.colors,
                  );
                },
              );
            },
          );
        },
      ),
    );
  }

  Widget _proxyDecorator(Widget child, int index, Animation<double> animation) {
    return AnimatedBuilder(
      animation: animation,
      builder: (context, child) {
        final elevation = Tween<double>(begin: 0, end: 6).evaluate(animation);
        return Material(
          elevation: elevation,
          borderRadius: BorderRadius.circular(12),
          color: Colors.transparent,
          child: child,
        );
      },
      child: child,
    );
  }
}

// ============================================================
// _QueueTile — drag-иконка справа
// ============================================================
class _QueueTile extends StatelessWidget {
  const _QueueTile({
    super.key,
    required this.index,
    required this.media,
    required this.onTap,
    required this.onDismissed,
    this.isHighlighted = false,
    required this.colors,
  });

  final int index;
  final MediaItem media;
  final VoidCallback onTap;
  final VoidCallback? onDismissed;
  final bool isHighlighted;
  final dynamic colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: isHighlighted
          ? const EdgeInsets.symmetric(horizontal: 8)
          : EdgeInsets.zero,
      decoration: BoxDecoration(
        color: isHighlighted ? colors.elevatedHi : colors.background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: InkWell(
        onTap: onTap,
        onLongPress: () {
          showTrackSettingsSheet(
            context,
            track: mediaItemToTrack(media),
            currentMediaItem: media,
          );
        },
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: isHighlighted ? 8 : 16,
            vertical: 8,
          ),
          child: Row(
            children: [
              Artwork(
                url: media.artUri?.toString(),
                trackId: media.extras?['trackId'] as String?,
                artist: media.artist,
                title: media.title,
                size: 48,
                aspectRatio: artAspectRatio(media),
                borderRadius: 8,
                memCacheSize: 108,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      media.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                    Text(
                      displayMediaArtist(context, media),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  ReorderableDragStartListener(
                    index: index,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      child: Icon(
                        Icons.drag_handle,
                        color: colors.textSecondary,
                        size: 20,
                      ),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _formatDuration(media.duration),
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================
// _DismissibleQueueTile — свайп с haptic feedback через vibration
// ============================================================
class _DismissibleQueueTile extends ConsumerStatefulWidget {
  const _DismissibleQueueTile({
    super.key,
    required this.index,
    required this.media,
    required this.onTap,
    required this.onDismissed,
    this.isHighlighted = false,
    required this.colors,
    required this.enabled,
  });

  final int index;
  final MediaItem media;
  final VoidCallback onTap;
  final VoidCallback onDismissed;
  final bool isHighlighted;
  final dynamic colors;
  final bool enabled;

  @override
  ConsumerState<_DismissibleQueueTile> createState() =>
      _DismissibleQueueTileState();
}

class _DismissibleQueueTileState extends ConsumerState<_DismissibleQueueTile> {
  bool _hasVibrated = false;

  void _onUpdate(DismissUpdateDetails details) {
    const threshold = 0.35;

    if (details.progress >= threshold && !_hasVibrated && widget.enabled) {
      _hasVibrated = true;
      HapticHelper.strong(ref: ref);
    } else if (details.progress < threshold && _hasVibrated) {
      _hasVibrated = false;
      if (widget.enabled) HapticHelper.weak(ref: ref);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dismissible(
      key: widget.key!,
      direction: DismissDirection.endToStart,
      movementDuration: Motion.duration(context, MotionDurations.standard),
      resizeDuration: Motion.duration(context, MotionDurations.standard),
      onUpdate: _onUpdate,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        decoration: BoxDecoration(
          color: Colors.red.withValues(alpha: 0.2),
          borderRadius: const BorderRadius.only(
            topRight: Radius.circular(12),
            bottomRight: Radius.circular(12),
          ),
        ),
        child: const Icon(
          Icons.delete_outline_rounded,
          color: Colors.redAccent,
          size: 28,
        ),
      ),
      onDismissed: (_) {
        if (widget.enabled) HapticHelper.confirmDelete(ref: ref);
        widget.onDismissed();
      },
      child: _QueueTile(
        index: widget.index,
        media: widget.media,
        isHighlighted: widget.isHighlighted,
        onTap: widget.onTap,
        onDismissed: null,
        colors: widget.colors,
      ),
    );
  }
}
