// lib/ui/sheets/track_settings_sheet.dart

import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/lyrics/lyrics_providers.dart';
import '../../core/player_service_interface.dart';
import '../../core/providers.dart';
import '../../core/track_actions.dart';
import '../../core/repositories/track_metadata_repository.dart';
import '../../models/track.dart';
import '../../l10n/l10n.dart';
import '../l10n/display_text.dart';
import '../l10n/known_error_l10n.dart';
import 'add_to_playlist_sheet.dart';
import 'lyrics_editor_sheet.dart';
import 'track_edit_sheet.dart';
import '../../sources/artwork_provider.dart';
import '../../sources/soulseek_models.dart';
import '../../sources/soulseek_source.dart';
import 'artwork.dart';
import 'byte_format.dart';
import '../desktop/desktop_layout.dart';
import '../effects/motion.dart';
import '../pages/downloads_page.dart';
import 'track_details_sheet.dart';
import 'sleep_timer_sheet.dart'; // <--- НОВЫЙ ИМПОРТ
import 'soulseek_folder_sheet.dart';
import 'soulseek_transfer_tile.dart';

// =============================================================================
// PUBLIC API
// =============================================================================

Future<void> showTrackSettingsSheet(
  BuildContext context, {
  required Track track,
  MediaItem? currentMediaItem,
  VoidCallback? onSyncLyrics,
  VoidCallback? onShowLyrics,
  VoidCallback? onShowQueue,
}) {
  // Поверх другой шторки не открываем. Контекст без маршрута (десктопный
  // плеер-бар выше Navigator'а, rootNavigatorKey) — допустим.
  final route = ModalRoute.of(context);
  if (route != null && !route.isCurrent) return Future.value();
  return showDesktopModalSheet<void>(
    context: context,
    maxWidth: 520,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    showDragHandle: false,
    useRootNavigator: true,
    builder: (sheetCtx) => _TrackSettingsSheet(
      track: track,
      currentMediaItem: currentMediaItem,
      onSyncLyrics: onSyncLyrics,
      onShowLyrics: onShowLyrics,
      onShowQueue: onShowQueue,
    ),
  );
}

// =============================================================================
// SHEET
// =============================================================================

class _TrackSettingsSheet extends ConsumerStatefulWidget {
  const _TrackSettingsSheet({
    required this.track,
    this.currentMediaItem,
    this.onSyncLyrics,
    this.onShowLyrics,
    this.onShowQueue,
  });

  final Track track;
  final MediaItem? currentMediaItem;
  final VoidCallback? onSyncLyrics;

  /// Пользовательская раскладка скрыла кнопку «Текст» — команда
  /// доступна из меню трека.
  final VoidCallback? onShowLyrics;

  /// Пользовательская раскладка скрыла кнопку «Очередь».
  final VoidCallback? onShowQueue;

  @override
  ConsumerState<_TrackSettingsSheet> createState() =>
      _TrackSettingsSheetState();
}

class _TrackSettingsSheetState extends ConsumerState<_TrackSettingsSheet> {
  /// ART-LAZY-01: Track без artworkUrl (например, из записи кэша Soulseek —
  /// trackFromCacheEntry) получает обложку при открытии шторки, а не
  /// только после воспроизведения.
  ///
  /// In-memory кэш ArtworkProvider отдаёт URL синхронно (без мигания);
  /// иначе — SQLite-кэш, затем Genius/iTunes через LazyArtworkLoader.
  /// Найденный URL попадает и в Track для действий шторки (Add to playlist,
  /// Play Next), чтобы трек уходил дальше уже с обложкой.
  Track? _enrichedTrack;

  /// Ручное переименование из вложенной шторки: сохраняем здесь, чтобы
  /// заголовок и все действия шторки сразу использовали новые имена.
  Track? _editedTrack;

  /// Защита от старого in-flight запроса обложки: после переименования
  /// результат, запрошенный по прежним именам, не применяется.
  int _artworkRequestId = 0;
  StreamSubscription<({String globalId, String artworkUrl})>? _artworkSub;

  @override
  void initState() {
    super.initState();
    // Трек мог прийти из старого списка — override применяем всегда.
    _resolveArtworkIfNeeded();
    _artworkSub = ref.read(trackArtworkRefreshProvider).updates.listen((u) {
      if (!mounted || u.globalId != _track.globalId) return;
      setState(() {
        _editedTrack = _track.copyWith(artworkUrl: u.artworkUrl);
        _enrichedTrack = null;
      });
    });
  }

  @override
  void dispose() {
    _artworkSub?.cancel();
    super.dispose();
  }

  void _resolveArtworkIfNeeded() {
    final base = TrackMetadataRepository.instance.apply(widget.track);
    final t = _editedTrack ?? base;
    if (t.artworkUrl != null && t.artworkUrl!.isNotEmpty) return;
    // Soulseek: запрос, очищенный из пути файла (как в поиске).
    final q = t.sourceId == SoulseekSource.sourceId
        ? SoulseekSource.artworkQuery(t)
        : (artist: t.artist, title: t.title);
    if (q.artist.trim().isEmpty || q.title.trim().isEmpty) return;
    final requestId = ++_artworkRequestId;
    final url = ArtworkProvider.instance.getMemCachedArtworkUrl(
      q.artist,
      q.title,
    );
    if (url != null && url.isNotEmpty) {
      _enrichedTrack = t.copyWith(artworkUrl: url);
      return;
    }
    unawaited(
      LazyArtworkLoader.instance
          .resolve(q.artist, q.title, isWanted: () => mounted)
          .then((found) {
            if (!mounted || found == null || found.isEmpty) return;
            if (requestId != _artworkRequestId) return;
            setState(() => _enrichedTrack = t.copyWith(artworkUrl: found));
          }),
    );
  }

  Track get _track =>
      _enrichedTrack ??
      _editedTrack ??
      TrackMetadataRepository.instance.apply(widget.track);

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(animatedPaletteProvider);
    final player = ref.watch(playerServiceProvider);
    final t = _track;

    return SafeArea(
      top: false,
      child: Container(
        decoration: BoxDecoration(
          color: colors.background,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: SingleChildScrollView(
          physics: const ClampingScrollPhysics(),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // ── Drag handle ──
              Center(
                child: Container(
                  margin: const EdgeInsets.only(top: 10, bottom: 12),
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.textPrimary,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),

              // ── Track header ──
              _TrackHeader(
                track: t,
                mediaItem: widget.currentMediaItem,
                colors: colors,
              ),

              const SizedBox(height: 12),

              // ── Action buttons ──
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final scale = MediaQuery.textScalerOf(context).scale(1);
                    final stacked = constraints.maxWidth < 420 || scale > 1.25;
                    final addToPlaylist = _ActionButton(
                      icon: Icons.playlist_add_rounded,
                      label: context.l10n.trackAddToPlaylist,
                      onTap: () => _showAddToPlaylist(context, t),
                      colors: colors,
                      position: stacked
                          ? _ButtonPosition.single
                          : _ButtonPosition.left,
                    );
                    final playNext = _ActionButton(
                      icon: Icons.queue_play_next_rounded,
                      label: context.l10n.trackPlayNext,
                      onTap: () => _addToQueueNext(context, player, t),
                      colors: colors,
                      position: stacked
                          ? _ButtonPosition.single
                          : _ButtonPosition.right,
                    );
                    if (!stacked) {
                      return Row(
                        children: [
                          Expanded(child: addToPlaylist),
                          const SizedBox(width: 5),
                          Expanded(child: playNext),
                        ],
                      );
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        addToPlaylist,
                        const SizedBox(height: 5),
                        playNext,
                      ],
                    );
                  },
                ),
              ),

              const SizedBox(height: 8),

              // ── Boost slider ──
              // Android: AndroidLoudnessEnhancer, Windows: громкость mpv > 100%.
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: BoostSlider(player: player, colors: colors),
              ),

              const SizedBox(height: 20),

              // ── Settings label ──
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  context.l10n.settingsTitle,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),

              const SizedBox(height: 10),

              // ── Settings group (Download + Sleep Timer + Details) ──
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TrackActionsGroup(
                  track: t,
                  colors: colors,
                  player: player, // <--- передаем player
                  onSyncLyrics: widget.onSyncLyrics,
                  onShowLyrics: widget.onShowLyrics,
                  onShowQueue: widget.onShowQueue,
                  onTrackUpdated: (updated) => setState(() {
                    _editedTrack = updated;
                    // Обложка из старого имени больше не актуальна.
                    _enrichedTrack = null;
                  }),
                ),
              ),

              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }

  void _showAddToPlaylist(BuildContext ctx, Track track) {
    showAddToPlaylistSheet(ctx, track);
  }

  void _addToQueueNext(
    BuildContext ctx,
    PlayerServiceInterface player,
    Track track,
  ) {
    TrackActions.playNext(player, track);
    Navigator.of(ctx).pop();
    ScaffoldMessenger.of(ctx).showSnackBar(
      SnackBar(
        content: Text(
          ctx.l10n.addedToQueue(track.title),
          style: TextStyle(
            color: ref.read(animatedPaletteProvider).textPrimary,
          ),
        ),
        backgroundColor: ref.read(animatedPaletteProvider).elevated,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        duration: const Duration(seconds: 2),
      ),
    );
  }
}

// =============================================================================
// TRACK HEADER
// =============================================================================

class _TrackHeader extends StatelessWidget {
  const _TrackHeader({
    required this.track,
    required this.mediaItem,
    required this.colors,
  });

  final Track track;
  final MediaItem? mediaItem;
  final AppColors colors;

  String get _durationText {
    final d = mediaItem?.duration ?? track.duration;
    if (d == null) return '--:--';
    final m = d.inMinutes.toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          Artwork(
            url: track.artworkUrl,
            trackId: track.id,
            size: 56,
            borderRadius: 12,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  track.title,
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
                  displayArtist(
                    context,
                    track.artist,
                    fallback: track.artistIsFallback,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: colors.textSecondary, fontSize: 13),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            _durationText,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w500,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

// =============================================================================
// ACTION BUTTON
// =============================================================================

enum _ButtonPosition { left, right, single }

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
    required this.colors,
    this.position = _ButtonPosition.left,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final AppColors colors;
  final _ButtonPosition position;

  @override
  Widget build(BuildContext context) {
    final borderRadius = switch (position) {
      _ButtonPosition.left => const BorderRadius.only(
        topLeft: Radius.circular(32),
        bottomLeft: Radius.circular(32),
        topRight: Radius.circular(5),
        bottomRight: Radius.circular(5),
      ),
      _ButtonPosition.right => const BorderRadius.only(
        topLeft: Radius.circular(5),
        bottomLeft: Radius.circular(5),
        topRight: Radius.circular(32),
        bottomRight: Radius.circular(32),
      ),
      _ButtonPosition.single => BorderRadius.circular(32),
    };

    return Material(
      color: colors.elevated,
      borderRadius: borderRadius,
      child: InkWell(
        onTap: onTap,
        borderRadius: borderRadius,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: colors.textPrimary, size: 24),
              const SizedBox(width: 12),
              Flexible(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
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

// =============================================================================
// VOLUME SLIDER
// =============================================================================

/// Слайдер усиления громкости (0..[kMaxBoostDb] dB).
class BoostSlider extends ConsumerStatefulWidget {
  const BoostSlider({
    super.key,
    required this.player,
    required this.colors,
    this.label,
  });

  final PlayerServiceInterface player;
  final AppColors colors;
  final String? label;

  @override
  ConsumerState<BoostSlider> createState() => _BoostSliderState();
}

class _BoostSliderState extends ConsumerState<BoostSlider>
    with SingleTickerProviderStateMixin {
  double? _dragFraction;

  late final AnimationController _thumbAnim = AnimationController(
    vsync: this,
    duration: MotionDurations.progressThumb,
    value: 0,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _thumbAnim.duration =
        Motion.duration(context, MotionDurations.progressThumb);
  }

  @override
  void dispose() {
    _thumbAnim.dispose();
    super.dispose();
  }

  double _fractionFromBoost(double db) => (db / kMaxBoostDb).clamp(0.0, 1.0);

  void _apply(double fraction) {
    widget.player.setBoost(fraction * kMaxBoostDb);
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<double>(
      stream: widget.player.boostDbStream,
      initialData: widget.player.boostDb,
      builder: (context, snap) {
        final boostDb = snap.data ?? 0.0;
        final fraction = _dragFraction ?? _fractionFromBoost(boostDb);
        final db = fraction * kMaxBoostDb;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.label ?? context.l10n.volume,
                    style: TextStyle(
                      color: widget.colors.textPrimary,
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  db < 0.05
                      ? context.l10n.off
                      : '+${context.localizedDecimal(db.toStringAsFixed(1))} dB',
                  style: TextStyle(
                    color: widget.colors.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (_, c) {
                final width = c.maxWidth;
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragStart: (_) => _thumbAnim.forward(),
                  onHorizontalDragUpdate: (d) {
                    final frac = (d.localPosition.dx / width).clamp(0.0, 1.0);
                    setState(() => _dragFraction = frac);
                    _apply(frac);
                  },
                  onHorizontalDragEnd: (_) {
                    _thumbAnim.reverse();
                    setState(() => _dragFraction = null);
                  },
                  onTapDown: (_) => _thumbAnim.forward(),
                  onTapUp: (d) {
                    _thumbAnim.reverse();
                    final frac = (d.localPosition.dx / width).clamp(0.0, 1.0);
                    _apply(frac);
                    setState(() => _dragFraction = null);
                  },
                  onTapCancel: () {
                    _thumbAnim.reverse();
                    setState(() => _dragFraction = null);
                  },
                  child: CustomPaint(
                    size: const Size(double.infinity, 40),
                    painter: _BoostPainter(
                      fraction: fraction,
                      thumbAnim: _thumbAnim,
                      colors: widget.colors,
                    ),
                  ),
                );
              },
            ),
          ],
        );
      },
    );
  }
}

class _BoostPainter extends CustomPainter {
  _BoostPainter({
    required this.fraction,
    required this.thumbAnim,
    required this.colors,
  }) : super(repaint: thumbAnim);

  final double fraction;
  final Animation<double> thumbAnim;
  final AppColors colors;

  static const _trackHeight = 50.0;
  static const _thumbWidthNormal = 10.0;
  static const _thumbWidthDragging = 6.0;
  static const _thumbHeightNormal = 56.0;
  static const _thumbHeightDragging = 56.0;
  static const _thumbRadius = 4.0;
  static const _gapNormal = 4.0;
  static const _gapDragging = 4.0;
  static const _margin = 0.0;

  static const _iconWidth = 16.0;
  static const _iconPadding = 16.0;
  static const _iconTotalWidth = _iconWidth + _iconPadding * 2;

  @override
  void paint(Canvas canvas, Size size) {
    final centerY = size.height / 2;
    final totalWidth = size.width - _margin * 2;
    final filledW = totalWidth * fraction.clamp(0.0, 1.0);

    final double t = thumbAnim.value;

    final double thumbWidth =
        _thumbWidthNormal + (_thumbWidthDragging - _thumbWidthNormal) * t;
    final double thumbHeight =
        _thumbHeightNormal + (_thumbHeightDragging - _thumbHeightNormal) * t;
    final double gap = _gapNormal + (_gapDragging - _gapNormal) * t;

    final double thumbCornerRadius = 2 + 2 * t;

    final double thumbX = _margin + filledW - thumbWidth / 2;
    final double clampedThumbX = thumbX.clamp(
      _margin,
      _margin + totalWidth - thumbWidth,
    );

    final double iconBaseX = _margin + _iconPadding;
    final double iconShiftThreshold = _iconTotalWidth;
    final double iconX = clampedThumbX < iconShiftThreshold
        ? clampedThumbX + thumbWidth / 2 + gap + _iconPadding
        : iconBaseX;

    if (clampedThumbX + thumbWidth + gap < _margin + totalWidth) {
      final double trackStart = clampedThumbX + thumbWidth + gap;
      final double trackWidth = (_margin + totalWidth) - trackStart;

      final trackRect = RRect.fromRectAndCorners(
        Rect.fromLTWH(
          trackStart,
          centerY - _trackHeight / 2,
          trackWidth,
          _trackHeight,
        ),
        topLeft: Radius.circular(thumbCornerRadius),
        topRight: const Radius.circular(5),
        bottomLeft: Radius.circular(thumbCornerRadius),
        bottomRight: const Radius.circular(5),
      );
      final trackPaint = Paint()
        ..color = colors.elevated.withValues(alpha: 0.5);
      canvas.drawRRect(trackRect, trackPaint);
    }

    if (clampedThumbX > _margin + gap) {
      final double filledWidth = clampedThumbX - gap - _margin;

      final filledRect = RRect.fromRectAndCorners(
        Rect.fromLTWH(
          _margin,
          centerY - _trackHeight / 2,
          filledWidth,
          _trackHeight,
        ),
        topLeft: const Radius.circular(5),
        topRight: Radius.circular(thumbCornerRadius),
        bottomLeft: const Radius.circular(5),
        bottomRight: Radius.circular(thumbCornerRadius),
      );
      final filledPaint = Paint()..color = colors.elevatedHi;
      canvas.drawRRect(filledRect, filledPaint);
    }

    final thumbRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        clampedThumbX,
        centerY - thumbHeight / 2,
        thumbWidth,
        thumbHeight,
      ),
      const Radius.circular(_thumbRadius),
    );
    final thumbPaint = Paint()..color = colors.elevatedHi;
    canvas.drawRRect(thumbRect, thumbPaint);

    _drawBoostIcon(canvas, size, fraction, colors, iconX);
  }

  void _drawBoostIcon(
    Canvas canvas,
    Size size,
    double fraction,
    AppColors colors,
    double iconX,
  ) {
    final IconData iconData;
    if (fraction <= 0.005) {
      iconData = Icons.volume_mute_rounded;
    } else {
      iconData = Icons.volume_up_rounded;
    }

    final iconStr = String.fromCharCode(iconData.codePoint);
    final textPainter = TextPainter(
      text: TextSpan(
        text: iconStr,
        style: TextStyle(
          fontFamily: iconData.fontFamily,
          fontSize: 20,
          color: colors.textPrimary,
        ),
      ),
      textDirection: TextDirection.ltr,
    );
    textPainter.layout();

    final iconY = (size.height - textPainter.height) / 2;
    textPainter.paint(canvas, Offset(iconX, iconY));
  }

  @override
  bool shouldRepaint(_BoostPainter old) {
    return old.fraction != fraction ||
        old.thumbAnim.value != thumbAnim.value ||
        old.colors != colors;
  }
}

// =============================================================================
// SETTINGS GROUP
// =============================================================================

/// Группа «Download / Sleep timer / Details / Open folder».
///
/// Используется в шторке настроек трека и на десктопной вкладке «Track»
/// панели очереди ([insideSheet] = false: «Open folder» не закрывает
/// текущий маршрут). Пересоздавайте с `key` по треку. Состояние кэша
/// перечитывается по [TrackActions.cacheChanges] (загрузка / удаление из
/// контекстного меню или другой шторки).
class TrackActionsGroup extends ConsumerStatefulWidget {
  const TrackActionsGroup({
    super.key,
    required this.track,
    required this.colors,
    required this.player,
    this.insideSheet = true,
    this.onSyncLyrics,
    this.onShowLyrics,
    this.onShowQueue,
    this.tileColor,
    this.separatorColor,
    this.onTrackUpdated,
  });

  final Track track;
  final AppColors colors;
  final PlayerServiceInterface player;
  final bool insideSheet;

  /// Есть владелец, который умеет открыть lyrics-панель в sync-режиме.
  final VoidCallback? onSyncLyrics;

  /// Команда «Текст», скрытая пользовательской раскладкой.
  final VoidCallback? onShowLyrics;

  /// Команда «Очередь», скрытая пользовательской раскладкой.
  final VoidCallback? onShowQueue;

  /// Вызывается после сохранения ручного переименования, чтобы владелец
  /// группы обновил заголовок/действия без переоткрытия шторки.
  final ValueChanged<Track>? onTrackUpdated;

  /// Фон плиток (по умолчанию `colors.elevated`, как в шторке).
  final Color? tileColor;

  /// Цвет 4-px разделителей (по умолчанию `colors.background`).
  final Color? separatorColor;

  @override
  ConsumerState<TrackActionsGroup> createState() => _TrackActionsGroupState();
}

class _TrackActionsGroupState extends ConsumerState<TrackActionsGroup> {
  bool _isCached = false;
  bool _checking = true;
  bool _downloading = false;
  double? _progress;
  // Soulseek: скорость и состояние трансфера для подписи под прогрессом.
  int _bytesPerSecond = 0;
  SoulseekTransferState? _transferState;

  /// Последнее событие загрузки — место в очереди пира для подписи.
  SoulseekTransferInfo? _transfer;
  StreamSubscription<SoulseekTransferEvent>? _transferSub;
  StreamSubscription<String>? _cacheChangesSub;
  StreamSubscription<String>? _lyricsChangesSub;

  @override
  void initState() {
    super.initState();
    _cacheChangesSub = TrackActions.cacheChanges
        .where((id) => id == widget.track.globalId)
        .listen((_) => _checkCache());
    _lyricsChangesSub = ref
        .read(lyricsOverridesProvider)
        .changes
        .where((id) => id == widget.track.globalId)
        .listen((_) {
          if (mounted) setState(() {});
        });
    _checkCache();
  }

  @override
  void dispose() {
    _transferSub?.cancel();
    _cacheChangesSub?.cancel();
    _lyricsChangesSub?.cancel();
    super.dispose();
  }

  Future<void> _checkCache() async {
    setState(() => _checking = true);
    final status = await TrackActions.cacheStatus(widget.track);
    if (!mounted) return;
    final joinStreaming =
        status.isDownloading &&
        !_downloading &&
        TrackActions.soulseekDownloadId(widget.track) == null;
    setState(() {
      _isCached = status.isCached;
      _checking = false;
      if (status.isDownloading) {
        // Снимок активной загрузки — sheet открыли во время трансфера.
        _downloading = true;
        _progress = status.progress;
        _bytesPerSecond = status.transfer?.bytesPerSecond ?? 0;
        _transferState = status.transfer?.state;
        _transfer = status.transfer;
      }
    });
    if (joinStreaming) {
      // Загрузку начали в другом месте — присоединяемся ради прогресса.
      unawaited(_download());
    } else if (status.isDownloading) {
      _listenTransfers();
    }
  }

  /// PLAYER-DL-01: подписка на transfer-события по downloadId `dl_$cacheKey`.
  void _listenTransfers() {
    _transferSub?.cancel();
    _transferSub = TrackActions.soulseekTransfers(widget.track).listen(
      (event) {
        if (!mounted) return;
        switch (event.state) {
          case SoulseekTransferState.completed:
            setState(() {
              _isCached = true;
              _downloading = false;
              _progress = null;
              _resetTransferInfo();
            });
          case SoulseekTransferState.failed:
          case SoulseekTransferState.cancelled:
            setState(() {
              _downloading = false;
              _progress = null;
              _resetTransferInfo();
            });
            _showSnack(
              context.l10n.downloadFailed(
                localizeKnownError(
                  context.l10n,
                  event.message ?? event.errorCode ?? context.l10n.unknownError,
                ),
              ),
            );
          default:
            // Нетерминальные состояния (включая паузу) — загрузка жива:
            // прогресс (null → indeterminate), тап ведёт в список загрузок.
            setState(() {
              _downloading = true;
              _progress = event.transfer.progress;
              _bytesPerSecond = event.bytesPerSecond;
              _transferState = event.state;
              _transfer = event.transfer;
            });
        }
      },
      onError: (Object _) {
        // Канал недоступен — оставляем текущее состояние, поллинг в
        // _waitForDownloadComplete останется страховкой источника.
      },
    );
  }

  void _resetTransferInfo() {
    _bytesPerSecond = 0;
    _transferState = null;
    _transfer = null;
  }

  /// Подпись под прогрессом Soulseek-загрузки: скорость, пока данные идут,
  /// иначе — чего ждём от пира.
  String? get _transferSubtitle {
    if (_bytesPerSecond > 0) return context.formatSpeed(_bytesPerSecond);
    return switch (_transferState) {
      SoulseekTransferState.queued => context.l10n.queued,
      SoulseekTransferState.queuedRemotely =>
        _transfer == null
            ? context.l10n.queuedAtPeer
            : soulseekQueueLabel(_transfer!, l10n: context.l10n),
      SoulseekTransferState.connecting => context.l10n.connectingToPeer,
      SoulseekTransferState.paused => context.l10n.paused,
      _ => null,
    };
  }

  /// Страница Downloads. Из шторки — шторка закрывается, как при
  /// «Open folder».
  void _openTransfers(BuildContext context) {
    if (!widget.insideSheet) {
      openDownloadsPage(context);
      return;
    }
    final nav = Navigator.of(context);
    nav.pop();
    openDownloadsPage(nav.context);
  }

  void _showSnack(String message, {Duration? duration}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: widget.colors.elevated,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        duration: duration ?? const Duration(seconds: 3),
      ),
    );
  }

  Future<void> _download() async {
    // Soulseek: прогресс приходит из подписки transferEvents, а download()
    // завершается сразу после старта нативной загрузки.
    final isSoulseek = TrackActions.soulseekDownloadId(widget.track) != null;
    setState(() {
      _downloading = true;
      _progress = isSoulseek ? null : 0.0;
    });
    if (isSoulseek) _listenTransfers();

    try {
      await TrackActions.download(
        widget.track,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
      );
      if (mounted && !isSoulseek) {
        setState(() {
          _isCached = true;
          _downloading = false;
          _progress = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _downloading = false;
          _progress = null;
          _resetTransferInfo();
        });
        if (isSoulseek) _transferSub?.cancel();
        _showSnack(
          context.l10n.downloadFailed(localizeKnownError(context.l10n, e)),
        );
      }
    }
  }

  Future<void> _deleteCache() async {
    final l10n = context.l10n;
    setState(() => _checking = true);
    try {
      await TrackActions.deleteCache(widget.track);
      if (mounted) setState(() => _isCached = false);
    } catch (e) {
      _showSnack(l10n.deleteFailed('$e'), duration: const Duration(seconds: 2));
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  void _showDetails(BuildContext context) {
    showTrackDetailsSheet(context, widget.track);
  }

  Future<void> _editInfo(BuildContext context) async {
    final updated = await showTrackEditSheet(context, track: widget.track);
    if (updated != null) widget.onTrackUpdated?.call(updated);
  }

  Future<void> _editLyrics(BuildContext context) async {
    final result = await showLyricsEditorSheet(
      context,
      track: widget.track,
      globalId: widget.track.globalId,
      canSync: widget.onSyncLyrics != null,
    );
    if (!mounted || !context.mounted) return;
    switch (result) {
      case LyricsEditorResult.savedAndSync:
        if (widget.insideSheet) Navigator.of(context).pop();
        widget.onSyncLyrics?.call();
      case LyricsEditorResult.saved:
      case LyricsEditorResult.unsynced:
      case LyricsEditorResult.reset:
        setState(() {});
      case LyricsEditorResult.cancelled:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final player = widget.player;

    return StreamBuilder<SleepTimerMode>(
      stream: player.sleepTimerModeStream,
      builder: (context, modeSnap) {
        final mode = modeSnap.data ?? SleepTimerMode.off;

        return StreamBuilder<DateTime?>(
          stream: player.sleepTimerEndTimeStream,
          builder: (context, endSnap) {
            String? sleepSub;
            if (mode == SleepTimerMode.endOfTrack) {
              sleepSub = context.l10n.endOfSong;
            } else if (mode == SleepTimerMode.time) {
              final end = endSnap.data;
              if (end != null) {
                final diff = end.difference(DateTime.now()).inMinutes;
                sleepSub = diff > 0
                    ? context.l10n.minutesLeft(diff)
                    : context.l10n.lessThanMinuteLeft;
              }
            }

            final isSoulseek =
                TrackActions.soulseekDownloadId(widget.track) != null;
            final tiles = <_SettingsTileData>[
              _SettingsTileData(
                icon: _isCached
                    ? Icons.download_done_rounded
                    : Icons.download_rounded,
                iconColor: _isCached ? colors.accent : colors.textPrimary,
                title: _isCached ? context.l10n.cached : context.l10n.download,
                subtitle: _isCached ? context.l10n.availableOffline : null,
                trailing: _isCached
                    ? Icon(
                        Icons.check_circle_rounded,
                        color: colors.accent,
                        size: 20,
                      )
                    : null,
                onTap: _isCached ? _deleteCache : _download,
                loading: _checking || _downloading,
                progress: _downloading ? _progress : null,
                // Soulseek: идущая загрузка ведёт в общий список загрузок.
                onLoadingTap: _downloading && isSoulseek
                    ? () => _openTransfers(context)
                    : null,
                loadingSubtitle: _downloading && isSoulseek
                    ? _transferSubtitle
                    : null,
              ),
              _SettingsTileData(
                icon: Icons.bedtime_outlined,
                title: context.l10n.sleepTimer,
                subtitle: sleepSub,
                onTap: () => showSleepTimerSheet(context),
              ),
              _SettingsTileData(
                icon: Icons.edit_rounded,
                title: context.l10n.editInfo,
                subtitle:
                    TrackMetadataRepository.instance.hasOverride(
                      widget.track.globalId,
                    )
                    ? context.l10n.renamed
                    : context.l10n.artistAndTitle,
                onTap: () => _editInfo(context),
              ),
              if (widget.onShowLyrics != null)
                _SettingsTileData(
                  icon: Icons.format_quote_rounded,
                  title: context.l10n.lyricsToggle,
                  subtitle: context.l10n.playerLayoutShow,
                  onTap: () {
                    widget.onShowLyrics!();
                    Navigator.of(context).maybePop();
                  },
                ),
              if (widget.onShowQueue != null)
                _SettingsTileData(
                  icon: Icons.queue_music_rounded,
                  title: context.l10n.queue,
                  subtitle: context.l10n.playerLayoutShow,
                  onTap: () {
                    widget.onShowQueue!();
                    Navigator.of(context).maybePop();
                  },
                ),
              _SettingsTileData(
                icon: Icons.format_quote_rounded,
                title: context.l10n.editLyrics,
                subtitle:
                    ref
                        .read(lyricsOverridesProvider)
                        .hasOverride(widget.track.globalId)
                    ? context.l10n.edited
                    : context.l10n.text,
                onTap: () => _editLyrics(context),
              ),
              _SettingsTileData(
                icon: Icons.info_outline_rounded,
                title: context.l10n.details,
                onTap: () => _showDetails(context),
              ),
              // Вся папка пира, в которой лежит Soulseek-трек.
              if (TrackActions.soulseekFolderAvailable(widget.track))
                _SettingsTileData(
                  icon: Icons.folder_open_rounded,
                  title: context.l10n.openFolder,
                  subtitle: widget.track.extra['peerUsername'] as String?,
                  onTap: () {
                    if (!widget.insideSheet) {
                      showSoulseekFolderSheet(context, [widget.track]);
                      return;
                    }
                    final nav = Navigator.of(context);
                    nav.pop();
                    showSoulseekFolderSheet(nav.context, [widget.track]);
                  },
                ),
            ];

            return Container(
              decoration: BoxDecoration(
                color: widget.tileColor ?? colors.elevated,
                borderRadius: BorderRadius.circular(16),
              ),
              clipBehavior: Clip.hardEdge,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < tiles.length; i++) ...[
                    _SettingsTile(
                      data: tiles[i],
                      position: _tilePosition(i, tiles.length),
                      colors: colors,
                    ),
                    if (i < tiles.length - 1)
                      Container(
                        height: 4,
                        color: widget.separatorColor ?? colors.background,
                      ),
                  ],
                ],
              ),
            );
          },
        );
      },
    );
  }

  _TilePosition _tilePosition(int index, int total) {
    if (total == 1) return _TilePosition.single;
    if (index == 0) return _TilePosition.first;
    if (index == total - 1) return _TilePosition.last;
    return _TilePosition.middle;
  }
}

enum _TilePosition { first, middle, last, single }

class _SettingsTileData {
  const _SettingsTileData({
    required this.icon,
    required this.title,
    this.iconColor,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.loading = false,
    this.progress,
    this.onLoadingTap,
    this.loadingSubtitle,
  });

  final IconData icon;
  final String title;
  final Color? iconColor;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool loading;
  final double? progress;

  /// Тап по плитке во время [loading] (null — плитка не реагирует).
  final VoidCallback? onLoadingTap;

  /// Подпись под «Downloading…» (скорость / ожидание пира).
  final String? loadingSubtitle;
}

class _SettingsTile extends StatelessWidget {
  const _SettingsTile({
    required this.data,
    required this.position,
    required this.colors,
  });

  final _SettingsTileData data;
  final _TilePosition position;
  final AppColors colors;

  BorderRadius get _borderRadius {
    const r = Radius.circular(16);
    switch (position) {
      case _TilePosition.single:
        return const BorderRadius.all(r);
      case _TilePosition.first:
        return const BorderRadius.vertical(top: r);
      case _TilePosition.middle:
        return BorderRadius.zero;
      case _TilePosition.last:
        return const BorderRadius.vertical(bottom: r);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (data.loading && (data.progress != null || data.onLoadingTap != null)) {
      final progress = data.progress;
      final subtitle = data.loadingSubtitle;
      return InkWell(
        key: const Key('track_download_progress'),
        onTap: data.onLoadingTap,
        borderRadius: _borderRadius,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 50),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    value: progress,
                    strokeWidth: 2,
                    color: colors.elevatedHi,
                    backgroundColor: colors.elevatedVariant,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        progress != null
                            ? context.l10n.downloadingPercent(
                                (progress * 100).round(),
                              )
                            : context.l10n.downloadingEllipsis,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (subtitle != null)
                        Text(
                          subtitle,
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                    ],
                  ),
                ),
                if (data.onLoadingTap != null)
                  Icon(
                    Icons.chevron_right_rounded,
                    color: colors.textSecondary,
                    size: 22,
                  ),
              ],
            ),
          ),
        ),
      );
    }

    if (data.loading) {
      return const SizedBox(
        height: 50,
        child: Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }

    return InkWell(
      onTap: data.onTap,
      borderRadius: _borderRadius,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 50),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              Icon(
                data.icon,
                color: data.iconColor ?? colors.textPrimary,
                size: 22,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      data.title,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (data.subtitle != null)
                      Text(
                        data.subtitle!,
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                  ],
                ),
              ),
              if (data.trailing != null) data.trailing!,
            ],
          ),
        ),
      ),
    );
  }
}
