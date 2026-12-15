// lib/ui/pages/about_page.dart
//
// Страница-раздел «О приложении»: круг-логотип с названием и версией
// (PackageInfo), кнопка проверки обновлений и data-driven секции (Links /
// Details) в визуальном языке страницы «Внешний вид». Один скролл, без
// вкладок; внизу мобильной версии — мини-плеер.
// Проверка обновлений на GitHub (Android — APK, Windows — zip; на прочих
// десктопах кнопка не показывается) и прочие пункты перенесены из модальной
// шторки settings_page.dart без изменения поведения.
// Открывается через Navigator.push из страницы настроек; на десктопе — один
// скролл до 760 px, без мини-плеера.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../core/build_flags.dart';
import '../../core/providers.dart';
import '../../l10n/l10n.dart';
import '../desktop/desktop_layout.dart';
import '../effects/page_entrance.dart';
import '../widgets/now_playing_overlay.dart';
import '../widgets/update_dialog.dart';
import 'about/about_cards.dart';
import 'about/about_sections.dart';
import 'appearance/appearance_components.dart';

class AboutPage extends ConsumerStatefulWidget {
  const AboutPage({super.key});

  @override
  ConsumerState<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends ConsumerState<AboutPage> {
  /// Один Future на страницу: при смене темы страница перестраивается, и
  /// новый `PackageInfo.fromPlatform()` сбрасывал бы `FutureBuilder`.
  late final Future<PackageInfo> _packageInfo;

  @override
  void initState() {
    super.initState();
    _packageInfo = PackageInfo.fromPlatform();
  }

  @override
  Widget build(BuildContext context) {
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
              toolbarHeight: 132,
              automaticallyImplyLeading: false,
              titleSpacing: 0,
              title: Padding(
                padding: const EdgeInsets.fromLTRB(16, 64, 16, 8),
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
                    const SizedBox(height: 48),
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
                  child: SingleChildScrollView(
                    primary: false,
                    padding: isDesktop
                        ? EdgeInsets.only(
                            bottom: 24 + MediaQuery.paddingOf(context).bottom,
                          )
                        // Навигационной пилюли нет — только место под мини-плеер.
                        : appearanceScrollPadding(context, withNav: false),
                    child: _buildContent(context, colors),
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

  /// Контент страницы: hero, кнопка обновлений и секции из [aboutSections].
  Widget _buildContent(BuildContext context, AppColors colors) {
    final l10n = context.l10n;
    return FutureBuilder<PackageInfo>(
      future: _packageInfo,
      builder: (context, snap) {
        final info = snap.data;
        // Если платформа не ответила (ошибка канала), показываем заглушку,
        // как в прежней вёрстке, — hero не должен молча оставаться пустым.
        final version = info?.version ?? '...';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AboutProfileHeader(
              colors: colors,
              appName: info?.appName ?? '',
              version: version,
            ),
            // Проверка обновлений: GitHub-релизы содержат APK (Android) и
            // zip (Windows). На других десктопах пакета нет — кнопка скрыта.
            // В магазинных сборках обновления приходят из магазина, а
            // установщик удалён из манифеста.
            if (!isStoreBuild &&
                (Platform.isAndroid || Platform.isIOS || Platform.isWindows))
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: AppearanceEditPlayerButton(
                  colors: colors,
                  label: l10n.aboutCheckUpdates,
                  icon: Icons.sync_rounded,
                  showChevron: false,
                  onTap: () => showUpdateFlow(context, colors),
                ),
              ),
            for (final section in aboutSections) ...[
              AppearanceSectionLabel(
                title: section.title(l10n),
                colors: colors,
              ),
              section.builder(context, info),
            ],
          ],
        );
      },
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
