// lib/ui/pages/about_page.dart
//
// Страница-раздел «About»: версия приложения (PackageInfo) и проверка
// обновлений на GitHub (Android — APK, Windows — zip; на прочих десктопах
// пункт не показывается). Логика перенесена без изменений из модальной
// шторки settings_page.dart.
// Открывается через Navigator.push из страницы настроек.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../core/build_flags.dart';
import '../../core/providers.dart';
import '../effects/glass_list_tile.dart';
import '../effects/glass_pressable.dart';
import '../effects/page_entrance.dart';
import '../../core/session_log_buffer.dart';
import '../../l10n/l10n.dart';
import '../desktop/desktop_layout.dart';
import '../widgets/app_dialogs.dart';
import '../widgets/now_playing_overlay.dart';
import '../widgets/update_dialog.dart';
import 'licenses_page.dart';

class AboutPage extends ConsumerWidget {
  const AboutPage({super.key});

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
                      context.l10n.aboutTitle,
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
                      top: 0,
                      bottom:
                          8 +
                          NowPlayingOverlay.miniHeight +
                          MediaQuery.of(context).padding.bottom,
                    ),
                    children: [
                      FutureBuilder<PackageInfo>(
                        future: PackageInfo.fromPlatform(),
                        builder: (context, snap) {
                          final v = snap.data?.version ?? '...';
                          final build = snap.data?.buildNumber ?? '';
                          return Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              GlassListTile(
                                leading: Icon(
                                  Icons.info_outline_rounded,
                                  color: colors.textPrimary,
                                ),
                                title: Text(
                                  context.l10n.aboutVersion,
                                  style: TextStyle(color: colors.textPrimary),
                                ),
                                subtitle: Text(
                                  build.isEmpty ? v : '$v ($build)',
                                  style: TextStyle(color: colors.textSecondary),
                                ),
                              ),
                              // Проверка обновлений: GitHub-релизы содержат
                              // APK (Android) и zip (Windows). На других
                              // десктопах пакета нет — пункт скрыт. В
                              // магазинных сборках обновления приходят из
                              // магазина, а установщик удалён из манифеста.
                              if (!isStoreBuild &&
                                  (Platform.isAndroid ||
                                      Platform.isIOS ||
                                      Platform.isWindows))
                                GlassListTile(
                                  leading: Icon(
                                    Icons.system_update_alt_rounded,
                                    color: colors.textPrimary,
                                  ),
                                  title: Text(
                                    context.l10n.aboutCheckUpdates,
                                    style: TextStyle(color: colors.textPrimary),
                                  ),
                                  subtitle: Text(
                                    context.l10n.aboutLatestRelease,
                                    style: TextStyle(
                                      color: colors.textSecondary,
                                    ),
                                  ),
                                  onTap: () => showUpdateFlow(context, colors),
                                ),
                              GlassListTile(
                                leading: Icon(
                                  Icons.bug_report_outlined,
                                  color: colors.textPrimary,
                                ),
                                title: Text(
                                  context.l10n.aboutDiagnosticLogs,
                                  style: TextStyle(color: colors.textPrimary),
                                ),
                                subtitle: Text(
                                  context.l10n.aboutDiagnosticLogsSubtitle(
                                    SessionLogBuffer.maxLines,
                                  ),
                                  style: TextStyle(color: colors.textSecondary),
                                ),
                                onTap: () => showAppReportDialog(
                                  context: context,
                                  title: context.l10n.aboutDiagnosticLogs,
                                  subtitle: context
                                      .l10n
                                      .aboutDiagnosticReportSubtitle,
                                  report: SessionLogBuffer.buildReport(),
                                  shareSubject:
                                      context.l10n.aboutDiagnosticShareSubject,
                                ),
                              ),
                              GlassListTile(
                                leading: Icon(
                                  Icons.description_outlined,
                                  color: colors.textPrimary,
                                ),
                                title: Text(
                                  context.l10n.aboutLicenses,
                                  style: TextStyle(color: colors.textPrimary),
                                ),
                                subtitle: Text(
                                  context.l10n.aboutLicensesSubtitle,
                                  style: TextStyle(color: colors.textSecondary),
                                ),
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => const LicensesPage(),
                                  ),
                                ),
                              ),
                              GlassListTile(
                                leading: Icon(
                                  Icons.gavel_rounded,
                                  color: colors.textPrimary,
                                ),
                                title: Text(
                                  context.l10n.aboutDisclaimer,
                                  style: TextStyle(color: colors.textPrimary),
                                ),
                                subtitle: Text(
                                  context.l10n.aboutDisclaimerSubtitle,
                                  style: TextStyle(color: colors.textSecondary),
                                ),
                                onTap: () => showAppInfoDialog(
                                  context: context,
                                  title: context.l10n.aboutDisclaimer,
                                  subtitle: context.l10n.aboutDisclaimerBody,
                                ),
                              ),
                            ],
                          );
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

// =====================================================================
//  SHARED ANIMATOR (по образцу остальных страниц)
// =====================================================================

