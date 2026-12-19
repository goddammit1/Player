import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/share/playlist_share_service.dart';
import '../../models/playlist.dart';
import '../widgets/artwork.dart';
import '../effects/glass_pressable.dart';
import '../effects/page_entrance.dart';
import '../effects/glass_scroll_item.dart';
import '../desktop/desktop_layout.dart';
import '../widgets/now_playing_overlay.dart';
import '../widgets/playlist_reorder_scope.dart';
import '../widgets/reorderable_playlist_card.dart';
import '../widgets/app_dialogs.dart';
import '../widgets/playlist_import.dart';
import '../../l10n/l10n.dart';

import 'history_page.dart';
import 'playlist_page.dart';
import 'search_history_page.dart';
import 'settings_page.dart';

/// Главный экран: топ-бар, заголовок «Playlists», сетка плейлистов
/// 2-в-ряд (последняя ячейка — «Add new»). Мини-плеер прикреплён
/// поверх контента через `Stack` — это позволяет ему «парить» над
/// нижней частью списка и иметь скруглённые углы по дизайну.
class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(playlistsProvider);
    final colors = ref.watch(animatedPaletteProvider);

    return async.when(
      data: (playlists) => _buildBody(context, ref, playlists, colors),
      loading: () => PageEntrance(
        child: Scaffold(
          backgroundColor: colors.background,
          body: const Center(child: CircularProgressIndicator()),
        ),
      ),
      error: (err, _) => PageEntrance(
        child: Scaffold(
          backgroundColor: colors.background,
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.error_outline_rounded,
                    color: colors.textSecondary,
                    size: 48,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    context.l10n.homeCouldNotLoadPlaylists,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    err.toString(),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: colors.textSecondary, fontSize: 14),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    WidgetRef ref,
    List<Playlist> playlists,
    AppColors colors,
  ) {
    return PageEntrance(
      child: Scaffold(
        backgroundColor: colors.background,
        body: Stack(
          children: [
            SafeArea(
              bottom: false,
              child: LayoutBuilder(
                builder: (context, c) {
                  // Десктоп: адаптивная сетка (~260px на колонку).
                  // Мобильные платформы не затронуты — там всегда 2 колонки.
                  final columns = isDesktop
                      ? (c.maxWidth / 260).floor().clamp(2, 10)
                      : 2;
                  const spacing = 16.0;
                  final gridWidth = math.max(
                    0.0,
                    (isDesktop ? math.min(c.maxWidth, 1400.0) : c.maxWidth) -
                        32.0,
                  );
                  final tileWidth =
                      (gridWidth - spacing * (columns - 1)) / columns;
                  final textScaler = MediaQuery.textScalerOf(context);
                  final bold = MediaQuery.boldTextOf(context);
                  final labelPainter = TextPainter(
                    text: TextSpan(
                      text: context.l10n.homeAddNew,
                      style: DefaultTextStyle.of(context).style.copyWith(
                        fontSize: 14,
                        fontWeight: bold ? FontWeight.bold : FontWeight.w600,
                      ),
                    ),
                    textDirection: Directionality.of(context),
                    textScaler: textScaler,
                    maxLines: 1,
                  )..layout();
                  final labelHeight = labelPainter.height.ceilToDouble() + 1;
                  labelPainter.dispose();
                  final tileHeight = math.max(
                    tileWidth / 0.82,
                    tileWidth + 8.0 + labelHeight,
                  );
                  return CustomScrollView(
                    physics: const BouncingScrollPhysics(),
                    cacheExtent: isDesktop ? null : 0.0,
                    slivers: [
                      if (isDesktop)
                        const SliverConstrainedCrossAxis(
                          maxExtent: 1400,
                          sliver: SliverToBoxAdapter(child: _TopBar()),
                        )
                      else
                        const SliverToBoxAdapter(child: _TopBar()),
                      if (isDesktop)
                        SliverConstrainedCrossAxis(
                          maxExtent: 1400,
                          sliver: SliverToBoxAdapter(
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(
                                20,
                                16,
                                20,
                                16,
                              ),
                              child: Text(
                                context.l10n.playlistsTitle,
                                style: TextStyle(
                                  color: colors.textPrimary,
                                  fontSize: 32,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 0,
                                ),
                              ),
                            ),
                          ),
                        )
                      else
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: AlignmentDirectional.centerStart,
                              child: Text(
                                context.l10n.playlistsTitle,
                                maxLines: 1,
                                style: TextStyle(
                                  color: colors.textPrimary,
                                  fontSize: 32,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 0,
                                ),
                              ),
                            ),
                          ),
                        ),
                      // Scope «живого» предпросмотра перестановки: карточки
                      // внутри читают draggingIndex/hoverIndex и плавно
                      // разъезжаются до drop. Параметры сетки (колонки,
                      // зазоры) должны совпадать с gridDelegate ниже.
                      if (isDesktop)
                        SliverConstrainedCrossAxis(
                          maxExtent: 1400,
                          sliver: SliverPadding(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 120),
                            sliver: PlaylistReorderScope(
                              crossAxisCount: columns,
                              mainAxisSpacing: 16,
                              crossAxisSpacing: 16,
                              itemExtent: playlists.length,
                              child: SliverGrid.builder(
                                gridDelegate:
                                    SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: columns,
                                      mainAxisSpacing: 16,
                                      crossAxisSpacing: 16,
                                      mainAxisExtent: tileHeight,
                                    ),
                                itemCount: playlists.length + 1,
                                itemBuilder: (context, i) {
                                  if (i == playlists.length) {
                                    return GlassScrollItem(
                                      child: const _AddNewCard(),
                                    );
                                  }
                                  final p = playlists[i];
                                  return ReorderablePlaylistCard(
                                    key: ValueKey('reorder_${p.id}'),
                                    index: i,
                                    onReorder: ref
                                        .read(playlistRepositoryProvider)
                                        .reorderPlaylists,
                                    child: GlassScrollItem(
                                      child: _PlaylistCard(
                                        playlist: p,
                                        colors: colors,
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                        )
                      else
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(
                            16,
                            0,
                            16,
                            NowPlayingOverlay.bottomSpace(context) + 24,
                          ),
                          sliver: PlaylistReorderScope(
                            crossAxisCount: 2,
                            mainAxisSpacing: 16,
                            crossAxisSpacing: 16,
                            itemExtent: playlists.length,
                            child: SliverGrid.builder(
                              gridDelegate:
                                  SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: 2,
                                    mainAxisSpacing: 16,
                                    crossAxisSpacing: 16,
                                    mainAxisExtent: tileHeight,
                                  ),
                              itemCount: playlists.length + 1,
                              itemBuilder: (context, i) {
                                if (i == playlists.length) {
                                  return GlassScrollItem(
                                    child: const _AddNewCard(),
                                  );
                                }
                                final p = playlists[i];
                                return ReorderablePlaylistCard(
                                  key: ValueKey('reorder_${p.id}'),
                                  index: i,
                                  onReorder: ref
                                      .read(playlistRepositoryProvider)
                                      .reorderPlaylists,
                                  child: GlassScrollItem(
                                    child: _PlaylistCard(
                                      playlist: p,
                                      colors: colors,
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
            if (!isDesktop) const NowPlayingOverlay(),
          ],
        ),
      ),
    );
  }
}

/// Отдельный StatefulWidget для анимации — не трогает HomePage


class _TopBar extends ConsumerWidget {
  const _TopBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(animatedPaletteProvider);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Row(
        children: [
          _CircleButton(
            icon: Icons.history_rounded,
            // Та же системная анимация перехода, что и у Settings,
            // но отражённая по горизонтали — страница прилетает слева
            // (кнопка истории в левом углу).
            onTap: () => Navigator.of(
              context,
            ).push(_MirroredPageRoute(builder: (_) => const HistoryPage())),
            colors: colors,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _SearchPill(
              colors: colors,
              onTap: () {
                Navigator.of(context).push(
                  PageRouteBuilder(
                    pageBuilder: (context, animation, secondaryAnimation) =>
                        const SearchHistoryPage(),
                    transitionsBuilder:
                        (context, animation, secondaryAnimation, child) {
                          return child;
                        },
                    transitionDuration: Duration.zero,
                    reverseTransitionDuration: Duration.zero,
                  ),
                );
              },
            ),
          ),
          const SizedBox(width: 10),
          _CircleButton(
            icon: Icons.settings_rounded,
            onTap: () => Navigator.of(
              context,
            ).push(MaterialPageRoute(builder: (_) => const SettingsPage())),
            colors: colors,
          ),
        ],
      ),
    );
  }
}

class _CircleButton extends StatelessWidget {
  const _CircleButton({
    required this.icon,
    required this.onTap,
    required this.colors,
  });
  final IconData icon;
  final VoidCallback onTap;
  final AppColors colors;

  @override
  Widget build(BuildContext context) {
    return GlassPressable(
      child: Material(
        color: colors.elevated,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 60,
            height: 60,
            child: Icon(icon, color: colors.textPrimary, size: 20),
          ),
        ),
      ),
    );
  }
}

class _SearchPill extends StatelessWidget {
  const _SearchPill({required this.colors, required this.onTap});
  final AppColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GlassPressable(
      child: Material(
        color: colors.elevated,
        borderRadius: BorderRadius.circular(32),
        child: InkWell(
          borderRadius: BorderRadius.circular(32),
          onTap: onTap,
          child: SizedBox(
            height: 60,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      context.l10n.homeSearch,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PlaylistCard extends StatelessWidget {
  const _PlaylistCard({required this.playlist, required this.colors});
  final Playlist playlist;
  final AppColors colors;

  @override
  Widget build(BuildContext context) {
    return GlassPressable(
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => PlaylistPage(playlistId: playlist.id),
            ),
          );
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: LayoutBuilder(
                builder: (_, c) => Stack(
                  children: [
                    Positioned.fill(
                      child: ArtworkMosaic(
                        urls: playlist.coverThumbnails,
                        trackIds: playlist.coverTrackIds,
                        size: c.maxWidth,
                        borderRadius: 20,
                        coverCustomUrl: playlist.coverCustomPath,
                      ),
                    ),
                    Positioned(
                      right: 8,
                      bottom: 8,
                      child: _CountBadge(
                        count: playlist.tracks.length,
                        colors: colors,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(
                playlist.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CountBadge extends StatelessWidget {
  const _CountBadge({required this.count, required this.colors});
  final int count;
  final AppColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        // Полупрозрачный тёмный круг — поверх любой обложки читается.
        color: Colors.black.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        '$count',
        style: TextStyle(
          color: colors.textPrimary,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _AddNewCard extends ConsumerWidget {
  const _AddNewCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(animatedPaletteProvider);

    return GlassPressable(
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => _showAddOptions(context, ref),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: Container(
                decoration: BoxDecoration(
                  color: colors.elevated,
                  borderRadius: BorderRadius.circular(18),
                ),
                alignment: Alignment.center,
                child: Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: colors.textPrimary,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(
                    Icons.add_rounded,
                    color: Colors.black,
                    size: 32,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  context.l10n.homeAddNew,
                  maxLines: 1,
                  textAlign: TextAlign.center,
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
    );
  }

  /// Показывает выбор: создать пустой плейлист или импортировать из файла.
  Future<void> _showAddOptions(BuildContext context, WidgetRef ref) async {
    final colors = ref.read(currentPaletteProvider);

    await showDesktopModalSheet<void>(
      context: context,
      maxWidth: 520,
      backgroundColor: colors.elevated,
      showDragHandle: true,
      builder: (sheetCtx) {
        return SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: Icon(Icons.add_rounded, color: colors.textPrimary),
                  title: Text(
                    context.l10n.homeCreateEmptyPlaylist,
                    style: TextStyle(color: colors.textPrimary),
                  ),
                  onTap: () async {
                    Navigator.of(sheetCtx).pop();
                    final name = await showAddPlaylistDialog(context, ref);
                    if (name == null || name.isEmpty) return;
                    final p = ref.read(playlistRepositoryProvider).create(name);
                    if (!context.mounted) return;
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => PlaylistPage(playlistId: p.id),
                      ),
                    );
                  },
                ),
                ListTile(
                  leading: Icon(
                    Icons.file_download_outlined,
                    color: colors.textPrimary,
                  ),
                  title: Text(
                    context.l10n.homeImportFromFile,
                    style: TextStyle(color: colors.textPrimary),
                  ),
                  onTap: () async {
                    Navigator.of(sheetCtx).pop();
                    await importPlaylistFromFile(context, ref);
                  },
                ),
                if (PlaylistShareService.instance.isEnabled)
                  ListTile(
                    leading: Icon(
                      Icons.add_link_rounded,
                      color: colors.textPrimary,
                    ),
                    title: Text(
                      context.l10n.homeImportFromLink,
                      style: TextStyle(color: colors.textPrimary),
                    ),
                    onTap: () async {
                      Navigator.of(sheetCtx).pop();
                      await importPlaylistFromLink(context, ref);
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Маршрут со стандартной системной анимацией перехода (ровно такой же,
/// как у Settings через MaterialPageRoute), но отражённой по горизонтали,
/// чтобы страница прилетала слева, а не справа. Дважды применяем
/// горизонтальный flip: внешний отражает геометрию перехода
/// (right-slide → left-slide), внутренний возвращает контент в норму,
/// чтобы текст и иконки не были зеркальными.
class _MirroredPageRoute<T> extends MaterialPageRoute<T> {
  _MirroredPageRoute({required super.builder});

  static final Matrix4 _flipX = Matrix4.diagonal3Values(-1, 1, 1);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final mirroredChild = Transform(
      alignment: Alignment.center,
      transform: _flipX,
      child: child,
    );
    return Transform(
      alignment: Alignment.center,
      transform: _flipX,
      child: super.buildTransitions(
        context,
        animation,
        secondaryAnimation,
        mirroredChild,
      ),
    );
  }
}
