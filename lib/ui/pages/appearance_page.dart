// lib/ui/pages/appearance_page.dart
//
// Страница-раздел «Внешний вид»: три нижних таба (Player / Animations /
// Other) в визуальном языке SoulseekPage. Открывается через Navigator.push
// из страницы настроек; внизу закреплён NowPlayingOverlay (скрыт на десктопе)
// над плавающей навигационной пилюлей.
//
// Пилюля прячется при скролле вниз и возвращается при скролле вверх; мини-плеер
// едет вместе с ней через NowPlayingOverlay.bottomOffset.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/platform/haptic_helper.dart';
import '../../core/providers.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/l10n.dart';
import '../desktop/desktop_layout.dart';
import '../effects/motion.dart';
import '../effects/page_entrance.dart';
import '../widgets/now_playing_overlay.dart';
import 'appearance/appearance_animations_tab.dart';
import 'appearance/appearance_bottom_nav.dart';
import 'appearance/appearance_components.dart';
import 'appearance/appearance_other_tab.dart';
import 'appearance/appearance_tabs.dart';

class AppearancePage extends ConsumerStatefulWidget {
  const AppearancePage({super.key});

  @override
  ConsumerState<AppearancePage> createState() => _AppearancePageState();
}

class _AppearancePageState extends ConsumerState<AppearancePage>
    with SingleTickerProviderStateMixin {
  /// Насколько пилюля скрыта при скролле вниз (0 — видна, 1 — скрыта).
  late final AnimationController _navCtrl;

  bool _navVisible = true;
  double _scrollAccum = 0;
  int _tabIndex = 0;

  @override
  void initState() {
    super.initState();
    _navCtrl = AnimationController(
      vsync: this,
      duration: MotionDurations.panel,
      value: 1,
    );
  }

  @override
  void dispose() {
    _navCtrl.dispose();
    super.dispose();
  }

  void _setNavVisible(bool visible) {
    if (_navVisible == visible) return;
    _navVisible = visible;
    if (Motion.reduced(context)) {
      _navCtrl.value = visible ? 1 : 0;
      return;
    }
    _navCtrl.animateTo(
      visible ? 1 : 0,
      duration: MotionDurations.panel,
      curve: Curves.easeInOutCubic,
    );
  }

  bool _onScroll(ScrollNotification notification) {
    if (notification.depth != 0 || notification is! ScrollUpdateNotification) {
      return false;
    }
    final delta = notification.scrollDelta ?? 0;
    if (notification.metrics.pixels <= 0) {
      _scrollAccum = 0;
      _setNavVisible(true);
      return false;
    }
    if (delta == 0) return false;
    if (delta > 0 && _scrollAccum < 0) _scrollAccum = 0;
    if (delta < 0 && _scrollAccum > 0) _scrollAccum = 0;
    _scrollAccum += delta;
    if (_scrollAccum > 12) {
      _scrollAccum = 0;
      _setNavVisible(false);
    } else if (_scrollAccum < -12) {
      _scrollAccum = 0;
      _setNavVisible(true);
    }
    return false;
  }

  void _selectTab(int index) {
    if (index == _tabIndex) return;
    HapticHelper.light(ref: ref);
    setState(() => _tabIndex = index);
    _scrollAccum = 0;
    _setNavVisible(true);
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(animatedPaletteProvider);
    final l10n = context.l10n;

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
                      l10n.appearanceTitle,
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
                  child: isDesktop
                      ? _buildDesktopBody(context)
                      : _buildMobileBody(context),
                ),
              ),
            ),
          ),
          if (!isDesktop)
            AnimatedBuilder(
              animation: _navCtrl,
              builder: (context, _) => NowPlayingOverlay(
                bottomOffset: kAppearanceNavSpace * _navCtrl.value,
                bottomLayer: _buildNavLayer(context, colors, l10n),
              ),
            ),
        ],
      ),
    );
  }

  /// Десктоп: без табов и пилюли — те же секции одним списком.
  Widget _buildDesktopBody(BuildContext context) {
    return SingleChildScrollView(
      primary: false,
      padding: appearanceScrollPadding(context, withNav: false),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [AppearanceOtherTab(), AppearanceAnimationsTab()],
      ),
    );
  }

  Widget _buildMobileBody(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: NotificationListener<ScrollNotification>(
            onNotification: _onScroll,
            child: Stack(
              children: [
                for (var i = 0; i < appearanceTabs.length; i++)
                  Visibility(
                    visible: i == _tabIndex,
                    maintainState: true,
                    child: SingleChildScrollView(
                      key: PageStorageKey<String>(appearanceTabs[i].id),
                      primary: false,
                      padding: appearanceScrollPadding(context),
                      child: appearanceTabs[i].builder(context),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Плавающая навигационная пилюля. Живёт внутри [NowPlayingOverlay]
  /// (его `bottomLayer`), чтобы скрим мини-плеера доходил до нижней кромки
  /// экрана, а пилюля рисовалась поверх него; окно плеера при раскрытии
  /// перекрывает её сверху.
  Widget _buildNavLayer(
    BuildContext context,
    AppColors colors,
    AppLocalizations l10n,
  ) {
    final hidden = 1 - _navCtrl.value;
    return IgnorePointer(
      ignoring: hidden > 0.01,
      child: Transform.translate(
        offset: Offset(0, (kAppearanceNavSpace + 40) * hidden),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              8,
              0,
              8,
              8 + MediaQuery.paddingOf(context).bottom,
            ),
            child: AppearanceBottomNav(
              colors: colors,
              items: [
                for (final tab in appearanceTabs)
                  AppearanceNavItem(label: tab.label(l10n), icon: tab.icon),
              ],
              selectedIndex: _tabIndex,
              onSelect: _selectTab,
            ),
          ),
        ),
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
