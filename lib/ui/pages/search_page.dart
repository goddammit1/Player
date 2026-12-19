import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../models/track.dart';
import '../../search/source_failure.dart';
import '../../search/source_failure_l10n.dart';
import '../../sources/soulseek_models.dart';
import '../../sources/soulseek_source.dart';
import '../../sources/source_registry.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/l10n.dart';
import '../l10n/known_error_l10n.dart';
import '../desktop/desktop_layout.dart';
import '../effects/motion.dart';
import '../widgets/now_playing_overlay.dart';
import 'search/search_bar_widgets.dart';
import 'search/search_folder_tiles.dart';
import 'search/search_track_tiles.dart';
import 'search_history_page.dart';
import 'network_page.dart';
import 'settings_page.dart';
import 'soulseek_settings_page.dart';

class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({
    super.key,
    this.showNowPlayingOverlay = true,
    this.showInPageSearchBar = true,
  });

  /// Отключает встроенный мини-плеер поверх страницы. Нужно, когда страница
  /// встраивается в десктопный shell — там свою панель плеера рисует
  /// [DesktopPlayerBar] (см. ui/desktop/desktop_player_bar.dart).
  final bool showNowPlayingOverlay;

  /// Показывать ли строку поиска внутри страницы. Десктопный shell передаёт
  /// `false`: там единственная строка поиска — в верхней панели (см.
  /// ui/desktop/desktop_top_bar.dart), а страница показывает только
  /// результаты. Мобильная версия (Android/iOS) не меняется — по умолчанию
  /// [true], со своей строкой ввода.
  final bool showInPageSearchBar;

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage>
    with TickerProviderStateMixin {
  bool _isPopping = false;

  late final AnimationController _barAnim;
  late final Animation<double> _barExpand;

  @override
  void initState() {
    super.initState();

    _barAnim = AnimationController(
      vsync: this,
      duration: MotionDurations.routeLong,
      reverseDuration: MotionDurations.short,
    );

    _barExpand = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _barAnim,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      ),
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _barAnim.forward();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _barAnim.duration = Motion.duration(context, MotionDurations.routeLong);
    _barAnim.reverseDuration = Motion.duration(context, MotionDurations.short);
  }

  @override
  void dispose() {
    _barAnim.dispose();
    super.dispose();
  }

  Future<void> _popWithAnimation() async {
    if (_isPopping) return;
    _isPopping = true;

    await _barAnim.reverse();

    if (mounted) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  }

  void _openSoulseekConnection() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const SoulseekSettingsPage(
          initialSection: SoulseekSettingsSection.connection,
        ),
      ),
    );
  }

  void _openNetworkSettings() {
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const NetworkPage()));
  }

  void _goToSearchHistory() {
    final state = ref.read(searchProvider); // берём текущий state
    Navigator.of(context).push(
      PageRouteBuilder(
        pageBuilder: (context, animation, secondaryAnimation) =>
            SearchHistoryPage(initialQuery: state.query),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          return child;
        },
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(searchProvider);
    final searchCtl = ref.read(searchProvider.notifier);
    // Поиск, отложенный из-за отсутствия соединения, повторяем сразу после
    // подключения Soulseek.
    ref.listen(soulseekConnectionProvider, (_, connection) {
      if (connection.value?.state == SoulseekConnectionState.connected) {
        searchCtl.resumePendingSoulseekSearch();
      }
    });
    final sources = SourceRegistry.instance.searchable;
    final currentSourceId = state.sourceId;
    final colors = ref.watch(animatedPaletteProvider);
    final viewMode = ref.watch(searchViewModeProvider);
    // Soulseek без соединения: фильтр с пунктиром ведёт к Connect.
    final unavailableSources =
        soulseekNotConnected(ref.watch(soulseekConnectionProvider))
        ? const {SoulseekSource.sourceId}
        : const <String>{};
    final searchableIds = {for (final s in sources) s.id};
    final failures = state.sourceFailures;
    final failedSearchable = failures.keys.toSet().intersection(searchableIds);
    final selectedFailure = failures[currentSourceId];
    final isAllSources = currentSourceId == kAllSourcesId;
    final allSourcesFailed =
        isAllSources &&
        searchableIds.isNotEmpty &&
        failedSearchable.length == searchableIds.length;
    // Пустой экран выбранного источника учитывает только его отказ, а не
    // отметки остальных источников из предыдущего поиска.
    final activeFailure = isAllSources ? null : selectedFailure;
    final showFailureAction = isAllSources
        ? failedSearchable.isNotEmpty
        : activeFailure != null;
    final selectedName = isAllSources
        ? null
        : SourceRegistry.instance.get(currentSourceId)?.displayName ??
              currentSourceId;
    final allFailureSummary = allSourcesFailed
        ? _failureSummary(context.l10n, failures, searchableIds)
        : '';
    final summarySuffix = allFailureSummary.isEmpty
        ? ''
        : ' ($allFailureSummary)';
    final emptyMessage = state.query.trim().isEmpty
        ? context.l10n.searchStartTyping
        : allSourcesFailed
        ? context.l10n.searchCantReachAnySource(summarySuffix)
        : activeFailure != null
        ? '$selectedName: ${activeFailure.emptyMessage(context.l10n)}'
        : failedSearchable.isNotEmpty && isAllSources
        ? context.l10n.searchSomeSourcesFailed
        : context.l10n.searchNoMatches;

    return Scaffold(
      backgroundColor: colors.background,
      body: Stack(
        children: [
          Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: isDesktop ? 900 : double.infinity,
              ),
              child: SafeArea(
                // Верхняя строка поиска на мобильных (showInPageSearchBar=true)
                // должна получать системный safe-area отступ, иначе уйдёт под
                // notch/статус-бар. На десктопе (без строки в странице) отступ
                // не нужен — верхнюю панель с поиском рисует shell.
                top: widget.showInPageSearchBar,
                bottom: false,
                child: CustomScrollView(
                  cacheExtent: isDesktop ? null : 0.0,
                  slivers: [
                    // === PINNED SEARCH BAR ===
                    if (widget.showInPageSearchBar)
                      SliverPersistentHeader(
                        pinned: true,
                        delegate: SearchBarDelegate(
                          barAnim: _barAnim,
                          barExpand: _barExpand,
                          colors: colors,
                          query: state.query,
                          onPop: _popWithAnimation,
                          onTapSearch: _goToSearchHistory,
                          onTapSettings: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const SettingsPage(),
                              ),
                            );
                          },
                        ),
                      ),
                    if (!widget.showInPageSearchBar)
                      const SliverToBoxAdapter(child: SizedBox(height: 16)),

                    // === FILTERS (no animation) ===
                    // Панель фильтров видна всегда, пока есть активный запрос
                    // (даже если по выбранному источнику 0 результатов) или
                    // идёт загрузка. Раньше условие завязывалось только на
                    // `results.isNotEmpty`, и при пустых результатах фильтры
                    // исчезали — вернуться к «все источники» было невозможно.
                    if (state.results.isNotEmpty ||
                        state.loading ||
                        state.query.trim().isNotEmpty)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 16, top: 4),
                          child: SearchFilterChips(
                            sources: sources,
                            currentSourceId: currentSourceId,
                            onSelected: (id) {
                              if (id == currentSourceId) {
                                searchCtl.setSourceId(kAllSourcesId);
                              } else {
                                searchCtl.setSourceId(id);
                              }
                            },
                            unavailableIds: unavailableSources,
                            sourceFailures: state.sourceFailures,
                            onUnavailableTap: (_) => _openSoulseekConnection(),
                            colors: colors,
                          ),
                        ),
                      ),

                    // === ERROR ===
                    if (state.error != null)
                      SliverToBoxAdapter(
                        child: Container(
                          width: double.infinity,
                          margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.red.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            localizeKnownError(context.l10n, state.error),
                            style: const TextStyle(color: Colors.redAccent),
                          ),
                        ),
                      ),

                    // === CONTENT: GRID OR LIST ===
                    if (state.results.isEmpty &&
                        !state.loading &&
                        state.isolatedResults.isEmpty &&
                        !state.isolatedLoading)
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: SearchEmptyState(
                          colors: colors,
                          message: emptyMessage,
                          actionLabel: showFailureAction
                              ? context.l10n.searchTryAgain
                              : null,
                          onAction: showFailureAction
                              ? () => searchCtl.search(state.query)
                              : null,
                          secondaryLabel: showFailureAction
                              ? context.l10n.searchNetworkSettings
                              : null,
                          onSecondaryAction: showFailureAction
                              ? _openNetworkSettings
                              : null,
                        ),
                      )
                    else ...[
                      _buildTracksSliver(state.results, viewMode, colors),

                      // === ISOLATED SECTION (Soulseek) ===
                      // Медленные источники — отдельной секцией под основной
                      // выдачей. Пока они ищут, на месте секции стоит
                      // плейсхолдер фиксированной высоты: ответ меняет только
                      // то, что ниже шапки, уже показанные треки не сдвигаются.
                      if (state.isolatedLoading ||
                          state.isolatedResults.isNotEmpty) ...[
                        SliverToBoxAdapter(
                          child: SearchSectionHeader(
                            title: _isolatedSectionTitle(
                              searchCtl.isolatedSourceIds,
                            ),
                            loading: state.isolatedLoading,
                            colors: colors,
                          ),
                        ),
                        if (state.isolatedResults.isEmpty)
                          SliverToBoxAdapter(
                            child: SearchSectionPlaceholder(colors: colors),
                          )
                        else
                          _buildTracksSliver(
                            state.isolatedResults,
                            viewMode,
                            colors,
                          ),
                      ],
                    ],
                    if (widget.showNowPlayingOverlay && !isDesktop)
                      SliverToBoxAdapter(
                        child: SizedBox(
                          height: NowPlayingOverlay.bottomSpace(context) + 24,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (widget.showNowPlayingOverlay && !isDesktop)
            const NowPlayingOverlay(),
        ],
      ),
    );
  }

  /// Сетка или список треков [tracks] в текущем режиме отображения.
  /// Треки папок Soulseek ([groupSearchEntries]) сворачиваются в карточки.
  Widget _buildTracksSliver(
    List<Track> tracks,
    SearchViewMode viewMode,
    dynamic colors,
  ) {
    final player = ref.read(playerServiceProvider);
    final entries = groupSearchEntries(
      tracks,
      query: ref.read(searchProvider).query,
    );
    bool playing(SearchEntry e, String? currentId) =>
        currentId != null && e.tracks.any((t) => t.globalId == currentId);
    if (viewMode == SearchViewMode.grid) {
      return SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: StreamBuilder<MediaItem?>(
          stream: player.mediaItem,
          builder: (context, mediaSnap) {
            final currentId = mediaSnap.data?.id;
            return SliverGrid(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 8,
                mainAxisSpacing: 8,
                childAspectRatio: 1.0,
              ),
              delegate: SliverChildBuilderDelegate((context, i) {
                final e = entries[i];
                if (e.isFolder) {
                  return SearchFolderTileGrid(
                    tracks: e.tracks,
                    targets: e.targetTracks,
                    isPlaying: playing(e, currentId),
                    colors: colors,
                  );
                }
                final t = e.tracks.single;
                return SearchTrackTileGrid(
                  track: t,
                  isPlaying: playing(e, currentId),
                  onTap: () => _playTrack(t),
                  colors: colors,
                );
              }, childCount: entries.length),
            );
          },
        ),
      );
    }
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      sliver: StreamBuilder<MediaItem?>(
        stream: player.mediaItem,
        builder: (context, mediaSnap) {
          final currentId = mediaSnap.data?.id;
          return SliverList(
            delegate: SliverChildBuilderDelegate((context, i) {
              final e = entries[i];
              if (e.isFolder) {
                return SearchFolderTileList(
                  tracks: e.tracks,
                  targets: e.targetTracks,
                  isPlaying: playing(e, currentId),
                  onPlay: () => _playFolder(e.tracks, e.focus ?? 0),
                  colors: colors,
                );
              }
              final t = e.tracks.single;
              return SearchTrackTileList(
                track: t,
                isPlaying: playing(e, currentId),
                duration: t.duration != null
                    ? _formatDuration(t.duration!)
                    : null,
                onTap: () => _playTrack(t),
                colors: colors,
              );
            }, childCount: entries.length),
          );
        },
      ),
    );
  }

  /// Папка Soulseek с трека [startIndex] (искомого, см. [SearchEntry.focus]);
  /// очередь — только треки папки.
  void _playFolder(List<Track> tracks, int startIndex) {
    ref
        .read(playerServiceProvider)
        .setQueue(List.of(tracks), startIndex: startIndex);
  }

  /// Краткая причина отказа каждого источника для пустого экрана «Все».
  String _failureSummary(
    AppLocalizations l10n,
    Map<String, SourceFailure> failures,
    Set<String> ids,
  ) {
    final parts = <String>[];
    for (final id in ids.toList()..sort()) {
      final failure = failures[id];
      if (failure == null) continue;
      final name = SourceRegistry.instance.get(id)?.displayName ?? id;
      parts.add('$name: ${failure.shortLabel(l10n)}');
    }
    return parts.join(', ');
  }

  /// Заголовок изолированной секции — имена её источников («Soulseek»).
  String _isolatedSectionTitle(Set<String> isolatedSourceIds) {
    final names = [
      for (final id in isolatedSourceIds)
        if (SourceRegistry.instance.get(id) case final s?) s.displayName,
    ];
    return names.join(' · ');
  }

  String _formatDuration(Duration d) {
    final m = d.inMinutes.toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  /// Запускает воспроизведение трека, используя актуальный список
  /// результатов и находя индекс по [globalId]. Это защищает от
  /// неверного [startIndex], если список обновился между build и тапом
  /// (например, подгрузились обложки или добавился источник).
  ///
  /// Очередь — основная выдача + изолированная секция, в порядке на экране,
  /// без треков папок Soulseek: они свёрнуты в карточки и играют своей
  /// очередью ([_playFolder], шторка папки).
  void _playTrack(Track track) {
    final player = ref.read(playerServiceProvider);
    final results = ref
        .read(searchProvider)
        .allResults
        .where((t) => t.extra['folderKey'] == null)
        .toList();
    final startIndex = results.indexWhere((t) => t.globalId == track.globalId);
    if (startIndex == -1 || results.isEmpty) return;
    player.setQueue(List.of(results), startIndex: startIndex);
  }
}
