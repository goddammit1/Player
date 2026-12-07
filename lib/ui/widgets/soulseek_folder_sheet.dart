// lib/ui/widgets/soulseek_folder_sheet.dart
//
// Папка пира Soulseek (альбом) — как карточка папки в SeekerAndroid.
//
// Открывается с карточки папки в выдаче или из меню одиночного трека.
// Сразу показывает известные треки (совпавшие с поиском), параллельно
// запрашивает у пира всю папку (SoulseekSource.loadFolder) и, когда она
// пришла, показывает полный список. Искомые треки — отдельным разделом
// сверху, остальная папка ниже. Тап по треку — очередь из треков папки.

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../l10n/l10n.dart';
import '../../models/track.dart';
import '../../sources/soulseek_source.dart';
import '../../sources/source_registry.dart';
import '../desktop/desktop_layout.dart';
import '../l10n/display_text.dart';
import 'artwork.dart';
import 'byte_format.dart';
import 'track_settings_sheet.dart';

/// Сводка папки для карточки и шапки шторки.
class SoulseekFolderInfo {
  SoulseekFolderInfo._({
    required this.name,
    required this.artist,
    required this.artistFallback,
    required this.username,
    required this.qualityLabel,
    required this.peers,
    required this.artworkUrl,
  });

  /// Сводка по трекам одной папки ([tracks] не пуст).
  factory SoulseekFolderInfo.of(List<Track> tracks) {
    final first = tracks.first;
    final remote = (first.extra['remoteFilename'] as String?) ?? '';
    final folder = SoulseekSource.folderOf(remote);
    var name = SoulseekSource.leafOf(folder);
    // «CD1» / «Disc 2» сами по себе ничего не говорят — с родительской папкой.
    if (_discFolder.hasMatch(name)) {
      final parent = SoulseekSource.leafOf(SoulseekSource.folderOf(folder));
      if (parent.isNotEmpty) name = '$parent · $name';
    }

    final artistCounts = <String, int>{};
    for (final t in tracks) {
      if (t.artistIsFallback) continue;
      artistCounts[t.artist] = (artistCounts[t.artist] ?? 0) + 1;
    }
    final artist = artistCounts.isEmpty
        ? first.artist
        : (artistCounts.entries.toList()
                ..sort((a, b) => b.value.compareTo(a.value)))
              .first
              .key;
    final artistFallback = artistCounts.isEmpty && first.artistIsFallback;

    return SoulseekFolderInfo._(
      name: name.isEmpty ? first.title : name,
      artist: artist,
      artistFallback: artistFallback,
      username: (first.extra['peerUsername'] as String?) ?? '',
      qualityLabel: first.qualityLabel,
      peers: (first.extra['folderPeers'] as int?) ?? 1,
      artworkUrl: tracks
          .map((t) => t.artworkUrl)
          .firstWhere((u) => u != null && u.isNotEmpty, orElse: () => null),
    );
  }

  static final _discFolder = RegExp(
    r'^(cd|disc|disk)\s*\d+',
    caseSensitive: false,
  );

  final String name;
  final String artist;
  final bool artistFallback;
  final String username;
  final String? qualityLabel;

  /// Сколько пиров прислали такую же папку (`extra.folderPeers`).
  final int peers;
  final String? artworkUrl;
}

/// Показывает шторку папки, в которой лежат [tracks] (треки одного пира и
/// одного каталога). [targets] — искомые треки: разделом над остальной папкой.
Future<void> showSoulseekFolderSheet(
  BuildContext context,
  List<Track> tracks, {
  List<Track> targets = const [],
}) {
  if (tracks.isEmpty) return Future.value();
  if (isDesktop) {
    return showDesktopModalSheet(
      context: context,
      builder: (_) => SoulseekFolderSheet(tracks: tracks, targets: targets),
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.5),
    builder: (_) => SoulseekFolderSheet(tracks: tracks, targets: targets),
  );
}

class SoulseekFolderSheet extends ConsumerStatefulWidget {
  const SoulseekFolderSheet({
    super.key,
    required this.tracks,
    this.targets = const [],
  });

  /// Известные треки папки (из выдачи поиска).
  final List<Track> tracks;

  /// Искомые треки папки, лучший первым (см. `folderTargetIndexes`).
  final List<Track> targets;

  @override
  ConsumerState<SoulseekFolderSheet> createState() =>
      _SoulseekFolderSheetState();
}

class _SoulseekFolderSheetState extends ConsumerState<SoulseekFolderSheet> {
  late List<Track> _tracks = widget.tracks;
  bool _loading = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _loadFolder();
  }

  Future<void> _loadFolder() async {
    final source = SourceRegistry.instance.get(SoulseekSource.sourceId);
    if (source is! SoulseekSource) return;
    setState(() => _loading = true);
    try {
      final full = await source.loadFolder(widget.tracks);
      if (!mounted) return;
      setState(() {
        _tracks = full;
        _loading = false;
      });
    } catch (_) {
      // Пир офлайн / не принял соединение — остаются совпавшие файлы.
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  void _play(int index) {
    ref
        .read(playerServiceProvider)
        .setQueue(List.of(_tracks), startIndex: index);
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(animatedPaletteProvider);
    final media = MediaQuery.of(context);
    final info = SoulseekFolderInfo.of(_tracks);

    return Container(
      constraints: BoxConstraints(maxHeight: media.size.height * 0.85),
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: _buildList(info, colors, media.padding.bottom),
    );
  }

  Widget _buildHeader(SoulseekFolderInfo info, dynamic colors) {
    final first = _tracks.first;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 8, 10),
      child: Row(
        children: [
          Artwork(
            url: info.artworkUrl,
            trackId: first.id,
            artist: first.artist,
            title: first.title,
            size: 72,
            borderRadius: 12,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  info.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  displayArtist(
                    context,
                    info.artist,
                    fallback: info.artistFallback,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  [
                    if (info.username.isNotEmpty) info.username,
                    context.l10n.trackCount(_tracks.length),
                    if (info.qualityLabel != null)
                      context.localizedDecimal(info.qualityLabel!),
                    if (info.peers > 1) context.l10n.peerCount(info.peers),
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textTertiary,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: () => Navigator.of(context).maybePop(),
            tooltip: context.l10n.close,
            icon: Icon(Icons.close_rounded, color: colors.textSecondary),
            iconSize: 22,
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }

  Widget _buildActions(dynamic colors) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: Row(
        children: [
          FilledButton.icon(
            onPressed: () => _play(0),
            style: FilledButton.styleFrom(
              backgroundColor: colors.accent,
              foregroundColor: colors.background,
            ),
            icon: const Icon(Icons.play_arrow_rounded),
            label: Text(context.l10n.play),
          ),
          const SizedBox(width: 14),
          if (_loading) ...[
            SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: colors.textTertiary,
              ),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Text(
              _loading
                  ? context.l10n.loadingFullFolder
                  : _failed
                  ? context.l10n.peerUnavailableMatchesOnly
                  : '',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: colors.textTertiary, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildList(
    SoulseekFolderInfo info,
    dynamic colors,
    double bottomInset,
  ) {
    final player = ref.read(playerServiceProvider);
    return StreamBuilder<MediaItem?>(
      stream: player.mediaItem,
      builder: (context, snap) {
        final currentId = snap.data?.id;
        final (targets, rest) = _sections();
        Widget row(int i, {bool target = false}) => _buildRow(
          i,
          colors,
          playing: currentId != null && currentId == _tracks[i].globalId,
          target: target,
        );
        return CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      margin: const EdgeInsets.only(top: 10),
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: colors.textTertiary,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  _buildHeader(info, colors),
                  _buildActions(colors),
                  const Divider(height: 1),
                ],
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(8, 6, 8, bottomInset + 12),
              sliver: SliverList.list(
                children: [
                  if (targets.isNotEmpty) ...[
                    _buildSectionLabel(context.l10n.matches, colors),
                    for (final i in targets) row(i, target: true),
                    if (rest.isNotEmpty)
                      _buildSectionLabel(context.l10n.restOfFolder, colors),
                  ],
                  for (final i in rest) row(i),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  /// Индексы [_tracks]: искомые (в порядке [SoulseekFolderSheet.targets]) и
  /// остальные (в порядке папки). Искомые узнаются по globalId — в полной
  /// папке это те же объекты (см. `SoulseekSource.loadFolder`).
  (List<int>, List<int>) _sections() {
    final index = {
      for (var i = 0; i < _tracks.length; i++) _tracks[i].globalId: i,
    };
    final picked = <int>{for (final t in widget.targets) ?index[t.globalId]};
    return (
      picked.toList(),
      [
        for (var i = 0; i < _tracks.length; i++)
          if (!picked.contains(i)) i,
      ],
    );
  }

  Widget _buildSectionLabel(String text, dynamic colors) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
      child: Text(
        text.toUpperCase(),
        style: TextStyle(
          color: colors.textTertiary,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.8,
        ),
      ),
    );
  }

  Widget _buildRow(
    int i,
    dynamic colors, {
    required bool playing,
    required bool target,
  }) {
    final t = _tracks[i];
    final duration = t.duration;
    return Material(
      // Искомый трек — фоном: акцент палитры обложки бывает неотличим от
      // фона строки.
      color: playing
          ? colors.elevatedHi
          : target
          ? colors.elevated
          : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _play(i),
        onLongPress: () => showTrackSettingsSheet(context, track: t),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              SizedBox(
                width: 28,
                child: playing
                    // Не акцентом: у серых обложек он сливается с фоном
                    // играющей строки.
                    ? Icon(
                        Icons.equalizer_rounded,
                        size: 18,
                        color: colors.textPrimary,
                      )
                    : Text(
                        '${i + 1}',
                        style: TextStyle(
                          color: colors.textTertiary,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      t.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 15,
                        fontWeight: target ? FontWeight.w700 : FontWeight.w600,
                      ),
                    ),
                    if (t.qualityLabel != null && t.qualityLabel!.isNotEmpty)
                      Text(
                        context.localizedDecimal(t.qualityLabel!),
                        style: TextStyle(
                          color: colors.textTertiary,
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                  ],
                ),
              ),
              if (duration != null)
                Text(
                  '${duration.inMinutes}:'
                  '${(duration.inSeconds % 60).toString().padLeft(2, '0')}',
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
