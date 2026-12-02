// lib/ui/pages/settings_page.dart
//
// Экран настроек в тёмной теме:
//  - Header: кнопка «Назад» (chevron_left_rounded в круглом тёмно-сером
//    контейнере) слева + заголовок «Settings» (28px) в той же строке —
//    чтобы заголовок не «уплывал» за нижнюю границу тулбара.
//  - Список из 4 кликабельных разделов (ListTile), каждый ведёт на
//    ОТДЕЛЬНУЮ страницу через Navigator.push: Appearance, Cache, Backup,
//    About (шторки больше не используются).
//  - Мини-плеер (NowPlayingOverlay) закреплён внизу, как на остальных
//    страницах (скрыт на десктопе — там свою панель рисует
//    DesktopPlayerBar).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../sources/soulseek_platform_channel.dart';
import '../../l10n/l10n.dart';
import '../widgets/back_button.dart';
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

    return _PageAnimator(
      child: Stack(
        children: [
          Scaffold(
            backgroundColor: colors.background,
            // ── Верхняя панель ──
            appBar: AppBar(
              backgroundColor: colors.background,
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              toolbarHeight: 132,
              automaticallyImplyLeading: false,
              titleSpacing: 0,
              title: Padding(
                padding: const EdgeInsets.fromLTRB(16, 64, 16, 8),
                child: _PageHeader(colors: colors),
              ),
            ),
            // ── Список разделов ──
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
//  PAGE HEADER (кнопка «Назад» + заголовок в одну строку)
// =====================================================================

class _PageHeader extends StatelessWidget {
  const _PageHeader({required this.colors});

  final AppColors colors;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (Navigator.of(context).canPop()) ...[
          SizedBox(
            width: 60,
            height: 60,
            child: CircleBackButton(colors: colors),
          ),
          const SizedBox(height: 16),
        ],
        Text(
          context.l10n.settingsTitle,
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 32,
            fontWeight: FontWeight.w600,
            letterSpacing: 0,
          ),
        ),
        const SizedBox(height: 48), // ← отступ между Settings и списком
      ],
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

class _PageAnimator extends StatefulWidget {
  const _PageAnimator({required this.child});
  final Widget child;

  @override
  State<_PageAnimator> createState() => _PageAnimatorState();
}

class _PageAnimatorState extends State<_PageAnimator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim;
  late final Animation<double> _slide;
  late final Animation<double> _fade;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );
    _slide = Tween<double>(
      begin: 10,
      end: 0,
    ).animate(CurvedAnimation(parent: _anim, curve: Curves.easeOutCubic));
    _fade = Tween<double>(
      begin: 0.7,
      end: 1,
    ).animate(CurvedAnimation(parent: _anim, curve: Curves.easeOut));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _anim.forward();
    });
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _anim,
      builder: (context, _) => Transform.translate(
        offset: Offset(0, _slide.value),
        child: Opacity(opacity: _fade.value, child: widget.child),
      ),
    );
  }
}
