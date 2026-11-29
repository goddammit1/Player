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

import '../../core/providers.dart';
import '../../core/session_log_buffer.dart';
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

    return _AboutPageAnim(
      child: Stack(
        children: [
          Scaffold(
            backgroundColor: colors.background,
            appBar: AppBar(
              backgroundColor: colors.background,
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              toolbarHeight: 132,                       // ← было 134
              automaticallyImplyLeading: false,
              titleSpacing: 0,
              title: Padding(
                padding: const EdgeInsets.fromLTRB(16, 64, 16, 8), // ← было 16,16,16,8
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
                      'About',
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
                      bottom: 8 + NowPlayingOverlay.miniHeight +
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
                              ListTile(
                                leading: Icon(
                                  Icons.info_outline_rounded,
                                  color: colors.textPrimary,
                                ),
                                title: Text(
                                  'Version',
                                  style: TextStyle(color: colors.textPrimary),
                                ),
                                subtitle: Text(
                                  build.isEmpty ? v : '$v ($build)',
                                  style: TextStyle(
                                    color: colors.textSecondary,
                                  ),
                                ),
                              ),
                              // Проверка обновлений: GitHub-релизы содержат
                              // APK (Android) и zip (Windows). На других
                              // десктопах пакета нет — пункт скрыт.
                              if (Platform.isAndroid ||
                                  Platform.isIOS ||
                                  Platform.isWindows)
                                ListTile(
                                  leading: Icon(
                                    Icons.system_update_alt_rounded,
                                    color: colors.textPrimary,
                                  ),
                                  title: Text(
                                    'Check for updates',
                                    style: TextStyle(
                                      color: colors.textPrimary,
                                    ),
                                  ),
                                  subtitle: Text(
                                    'Latest release on GitHub',
                                    style: TextStyle(
                                      color: colors.textSecondary,
                                    ),
                                  ),
                                  onTap: () =>
                                      showUpdateFlow(context, colors),
                                ),
                              ListTile(
                                leading: Icon(
                                  Icons.bug_report_outlined,
                                  color: colors.textPrimary,
                                ),
                                title: Text(
                                  'Diagnostic logs',
                                  style: TextStyle(color: colors.textPrimary),
                                ),
                                subtitle: Text(
                                  'Last ${SessionLogBuffer.maxLines} lines, '
                                  'credentials masked',
                                  style: TextStyle(color: colors.textSecondary),
                                ),
                                onTap: () => showAppReportDialog(
                                  context: context,
                                  title: 'Diagnostic logs',
                                  subtitle:
                                      'Send this report to the developer if '
                                      'something goes wrong',
                                  report: SessionLogBuffer.buildReport(),
                                  shareSubject: 'Player: diagnostic logs',
                                ),
                              ),
                              ListTile(
                                leading: Icon(
                                  Icons.description_outlined,
                                  color: colors.textPrimary,
                                ),
                                title: Text(
                                  'Open-source licenses',
                                  style: TextStyle(color: colors.textPrimary),
                                ),
                                subtitle: Text(
                                  'Packages, source and license texts',
                                  style: TextStyle(color: colors.textSecondary),
                                ),
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => const LicensesPage(),
                                  ),
                                ),
                              ),
                              ListTile(
                                leading: Icon(
                                  Icons.gavel_rounded,
                                  color: colors.textPrimary,
                                ),
                                title: Text(
                                  'Disclaimer',
                                  style: TextStyle(color: colors.textPrimary),
                                ),
                                subtitle: Text(
                                  'How sources and content are handled',
                                  style: TextStyle(color: colors.textSecondary),
                                ),
                                onTap: () => showAppInfoDialog(
                                  context: context,
                                  title: 'Disclaimer',
                                  subtitle:
                                      'Player is an open-source client for '
                                      'publicly available music sources and '
                                      'the Soulseek peer-to-peer network. '
                                      'It does not host, store, or stream '
                                      'copyrighted content from its own '
                                      'servers: audio is requested directly '
                                      'from third-party services or peers.\n\n'
                                      'The app is not affiliated with Muzmo, '
                                      'SoundCloud, Soulseek, Genius, or their '
                                      'rightsholders. You are responsible for '
                                      'complying with the laws and terms of '
                                      'service that apply to you.',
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
    return Material(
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
    );
  }
}

// =====================================================================
//  SHARED ANIMATOR (по образцу остальных страниц)
// =====================================================================

class _AboutPageAnim extends StatefulWidget {
  const _AboutPageAnim({required this.child});
  final Widget child;

  @override
  State<_AboutPageAnim> createState() => _AboutPageAnimState();
}

class _AboutPageAnimState extends State<_AboutPageAnim>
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