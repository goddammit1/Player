// lib/ui/pages/backup_page.dart
//
// Страница-раздел «Backup»: экспорт/импорт полного бэкапа всех данных
// приложения (плейлисты, история, настройки). Логика перенесена без
// изменений из модальной шторки settings_page.dart (FullBackup + FilePicker
// + перезагрузка репозиториев и инвалидация Riverpod-провайдеров).
// Открывается через Navigator.push из страницы настроек.

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/repositories/history_repository.dart';
import '../../core/backup/playlist_backup.dart';
import '../../core/lyrics/lyrics_providers.dart';
import '../../core/repositories/playlist_repository.dart';
import '../../core/providers.dart';
import '../../core/providers/mobile_player_layout_provider.dart';
import '../../l10n/l10n.dart';
import '../desktop/desktop_layout.dart';
import '../effects/glass_list_tile.dart';
import '../effects/glass_pressable.dart';
import '../effects/page_entrance.dart';
import '../l10n/known_error_l10n.dart';
import '../widgets/now_playing_overlay.dart';
import '../widgets/snack.dart';

class BackupPage extends ConsumerWidget {
  const BackupPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(animatedPaletteProvider);

    return PageEntrance(
      child: Stack(
        children: [
          Scaffold(
            backgroundColor: colors.background,
            appBar: AppBar(
              backgroundColor: colors.background,
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              toolbarHeight: 132, // ← было 134
              automaticallyImplyLeading: false,
              titleSpacing: 0,
              title: Padding(
                padding: const EdgeInsets.fromLTRB(
                  16,
                  64,
                  16,
                  8,
                ), // ← было 16,16,16,8
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (Navigator.of(context).canPop())
                      _CircleButton(
                        icon: Icons.chevron_left_rounded,
                        onTap: () => Navigator.of(context).maybePop(),
                        colors: colors,
                      ),
                    const SizedBox(height: 16),
                    Text(
                      context.l10n.backupTitle,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 32,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0,
                      ),
                    ),
                    const SizedBox(height: 48), // ← добавить
                  ],
                ),
              ),
            ),
            body: LayoutBuilder(
              builder: (context, c) => Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: isDesktop ? 760 : double.infinity,
                    maxHeight: c.maxHeight,
                  ),
                  child: ListView(
                    padding: EdgeInsets.only(
                      top: 8,
                      bottom:
                          8 +
                          NowPlayingOverlay.miniHeight +
                          MediaQuery.of(context).padding.bottom,
                    ),
                    children: [
                      GlassListTile(
                        leading: Icon(
                          Icons.file_upload_outlined,
                          color: colors.textPrimary,
                        ),
                        title: Text(
                          context.l10n.backupExport,
                          style: TextStyle(color: colors.textPrimary),
                        ),
                        subtitle: Text(
                          context.l10n.backupExportSubtitle,
                          style: TextStyle(color: colors.textSecondary),
                        ),
                        onTap: () async {
                          final l10n = context.l10n;
                          try {
                            final saved = await FullBackup.exportAndShare(
                              dialogTitle: l10n.backupSaveDialogTitle,
                              subject: l10n.backupFullSubject,
                            );
                            if (saved && context.mounted) {
                              showSuccessSnack(context, l10n.backupExported);
                            }
                          } catch (e) {
                            if (context.mounted) {
                              final error = localizeKnownErrorOrNull(l10n, e);
                              showErrorSnack(
                                context,
                                l10n.backupExportFailed(
                                  error ?? l10n.unknownError,
                                ),
                              );
                            }
                          }
                        },
                      ),
                      GlassListTile(
                        leading: Icon(
                          Icons.file_download_outlined,
                          color: colors.textPrimary,
                        ),
                        title: Text(
                          context.l10n.backupImport,
                          style: TextStyle(color: colors.textPrimary),
                        ),
                        subtitle: Text(
                          context.l10n.backupImportSubtitle,
                          style: TextStyle(color: colors.textSecondary),
                        ),
                        onTap: () async {
                          try {
                            final result = await FilePicker.platform.pickFiles(
                              type: FileType.custom,
                              allowedExtensions: ['json'],
                            );
                            if (result == null || result.files.isEmpty) return;

                            final path = result.files.single.path;
                            if (path == null) return;

                            await FullBackup.importFromFile(path);
                            // Перечитываем все данные из БД после импорта,
                            // чтобы UI сразу отобразил актуальные значения без
                            // перезахода.
                            await PlaylistRepository.instance.reload();
                            await HistoryRepository.instance.reload();
                            await ref
                                .read(appThemeModeProvider.notifier)
                                .reload();
                            await ref
                                .read(mobilePlayerLayoutProvider.notifier)
                                .reload();
                            await ref
                                .read(historyLimitProvider.notifier)
                                .reload();
                            await ref
                                .read(vibrationEnabledProvider.notifier)
                                .reload();
                            await ref
                                .read(tapAnimationEnabledProvider.notifier)
                                .reload();
                            await ref
                                .read(animationSpeedProvider.notifier)
                                .reload();
                            await ref
                                .read(scrollEntranceEnabledProvider.notifier)
                                .reload();
                            await ref
                                .read(scrollEntranceSpeedProvider.notifier)
                                .reload();
                            await ref
                                .read(scrollSpringStrengthProvider.notifier)
                                .reload();
                            await ref
                                .read(scrollEntranceMotionProvider.notifier)
                                .reload();
                            await ref
                                .read(scrollVelocityBoostProvider.notifier)
                                .reload();
                            await ref
                                .read(searchViewModeProvider.notifier)
                                .reload();
                            await ref
                                .read(searchHistoryProvider.notifier)
                                .reload();
                            await ref
                                .read(appLanguageProvider.notifier)
                                .reload();
                            // Настройки lyrics тоже лежат в таблице settings
                            // и попадают в бэкап: без reload UI показывает
                            // старые размер/вес и переключатели до перезапуска.
                            await ref
                                .read(lyricsTextSizeProvider.notifier)
                                .reload();
                            await ref
                                .read(lyricsTextWeightProvider.notifier)
                                .reload();
                            await ref
                                .read(lyricsGradientEnabledProvider.notifier)
                                .reload();
                            await ref
                                .read(lyricsBlurEnabledProvider.notifier)
                                .reload();
                            // Компенсация реакции при ручной синхронизации
                            // тоже хранится в settings и попадает в бэкап.
                            await ref
                                .read(lyricsSyncReactionProvider.notifier)
                                .reload();
                            // Инвалидируем Riverpod-провайдеры, чтобы они
                            // подхватили новые значения из репозиториев.
                            ref.invalidate(playlistsProvider);
                            ref.invalidate(listenHistoryProvider);
                            await ref
                                .read(appLanguageProvider.notifier)
                                .reload();
                            if (!context.mounted) return;
                            // Сообщение показываем после кадра: MaterialApp
                            // уже перестроится в язык из восстановленной копии.
                            WidgetsBinding.instance.addPostFrameCallback((_) {
                              if (context.mounted) {
                                showSuccessSnack(
                                  context,
                                  context.l10n.backupRestored,
                                );
                              }
                            });
                          } catch (e) {
                            if (context.mounted) {
                              final errorL10n = context.l10n;
                              final error = localizeKnownErrorOrNull(
                                errorL10n,
                                e,
                              );
                              showErrorSnack(
                                context,
                                errorL10n.backupImportFailed(
                                  error ?? errorL10n.unknownError,
                                ),
                              );
                            }
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (!isDesktop) const NowPlayingOverlay(),
        ],
      ),
    );
  }
}

// =====================================================================
//  SHARED ANIMATOR (по образцу остальных страниц)
// =====================================================================


// =====================================================================
//  КРУГЛАЯ КНОПКА 60×60
// =====================================================================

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
            child: Icon(icon, color: colors.textPrimary, size: 28),
          ),
        ),
      ),
    );
  }
}
