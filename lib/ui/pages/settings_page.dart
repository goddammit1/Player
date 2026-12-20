// lib/ui/pages/settings_page.dart
//
// Экран настроек в тёмной теме:
//  - Шапка и список разделов, каждый ведёт на отдельную страницу.
//  - Мини-плеер (NowPlayingOverlay) закреплён внизу, как на остальных
//    страницах (скрыт на десктопе — там свою панель рисует
//    DesktopPlayerBar).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../sources/soulseek_platform_channel.dart';
import '../../l10n/l10n.dart';
import '../widgets/settings_app_bar.dart';
import '../effects/page_entrance.dart';
import '../desktop/desktop_layout.dart';
import '../widgets/now_playing_overlay.dart';
import 'about_page.dart';
import 'appearance_page.dart';
import 'backup_page.dart';
import 'cache_page.dart';
import 'network_page.dart';
import 'soulseek_settings_page.dart';
import 'sources_page.dart';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(animatedPaletteProvider);

    return PageEntrance(
      child: Stack(
        children: [
          Scaffold(
            backgroundColor: colors.background,
            // ── Верхняя панель ──
            appBar: settingsAppBar(
              context,
              colors: colors,
              title: context.l10n.settingsTitle,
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
                      bottom: 8 + NowPlayingOverlay.bottomSpace(context),
                    ),
                    children: [
                      _SectionTile(
                        colors: colors,
                        icon: Icons.palette_outlined,
                        title: context.l10n.appearanceTitle,
                        subtitle: context.l10n.settingsAppearanceSubtitle,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const AppearancePage(),
                          ),
                        ),
                      ),
                      _SectionTile(
                        colors: colors,
                        icon: Icons.refresh_rounded,
                        title: context.l10n.settingsCacheTitle,
                        subtitle: context.l10n.settingsCacheSubtitle,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => const CachePage()),
                        ),
                      ),
                      _SectionTile(
                        colors: colors,
                        icon: Icons.language_rounded,
                        title: context.l10n.settingsSourcesTitle,
                        subtitle: context.l10n.settingsSourcesSubtitle,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const SourcesPage(),
                          ),
                        ),
                      ),
                      _SectionTile(
                        colors: colors,
                        icon: Icons.wifi_tethering_rounded,
                        title: context.l10n.settingsNetworkTitle,
                        subtitle: context.l10n.settingsNetworkSubtitle,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const NetworkPage(),
                          ),
                        ),
                      ),
                      _SectionTile(
                        colors: colors,
                        icon: Icons.storage_rounded,
                        title: context.l10n.settingsBackupTitle,
                        subtitle: context.l10n.settingsBackupSubtitle,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => const BackupPage()),
                        ),
                      ),
                      _SectionTile(
                        colors: colors,
                        icon: Icons.info_outline_rounded,
                        title: context.l10n.settingsAboutTitle,
                        subtitle: context.l10n.settingsAboutSubtitle,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => const AboutPage()),
                        ),
                      ),
                      // Soulseek: Android (нативный плагин) и Windows (мост
                      // внутри процесса, если он лежит рядом с приложением).
                      if (SoulseekPlatformChannel.instance.isAvailable)
                        _SectionTile(
                          colors: colors,
                          icon: Icons.hub_rounded,
                          title: context.l10n.settingsSoulseekTitle,
                          subtitle: context.l10n.settingsSoulseekSubtitle,
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const SoulseekSettingsPage(),
                            ),
                          ),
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
//  SECTION TILE (кликабельный раздел настроек)
// =====================================================================

class _SectionTile extends StatelessWidget {
  const _SectionTile({
    required this.colors,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final dynamic colors;
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      minVerticalPadding: 16,
      leading: Icon(icon, color: colors.textPrimary, size: 24),
      title: Text(
        title,
        style: TextStyle(
          color: colors.textPrimary,
          fontSize: 16,
          fontWeight: FontWeight.w500,
        ),
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(
          top: 4,
        ), // ← отступ между title и subtitle
        child: Text(
          subtitle,
          style: TextStyle(color: colors.textSecondary, fontSize: 14),
        ),
      ),
      trailing: Icon(Icons.chevron_right_rounded, color: colors.textTertiary),
      onTap: onTap,
    );
  }
}

// ═══════════════════════════════════════════════════════════════════
//  SHARED ANIMATOR
// ═══════════════════════════════════════════════════════════════════
