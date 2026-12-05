// lib/ui/pages/licenses_page.dart
//
// Собственный экран лицензий (Settings → About → Licenses).
//
// - Шапка: иконка приложения, название, версия, копирайт и три действия:
//   исходный код, полный текст GPL-3.0, сообщить о проблеме.
// - Поиск по названию пакета и типу лицензии.
// - Группы: Player + прямые зависимости, транзитивные (свёрнуто),
//   платформа/движок Flutter (свёрнуто).
// - Детали пакета открываются fade/slide-переходом; текст лицензии —
//   моноширинный, с сохранёнными переносами строк.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_licenses.dart';
import '../../core/license_catalog.dart';
import '../../l10n/l10n.dart';
import '../../core/license_kind.dart';
import '../../core/providers.dart';
import '../desktop/desktop_layout.dart';
import '../effects/motion.dart';
import '../l10n/license_l10n.dart';
import '../widgets/back_button.dart';
import '../widgets/now_playing_overlay.dart';

/// Высота шапки экрана лицензий без статус-бара.
const double _licensesToolbarHeight = 132;

class LicensesPage extends ConsumerStatefulWidget {
  const LicensesPage({super.key});

  @override
  ConsumerState<LicensesPage> createState() => _LicensesPageState();
}

class _LicensesPageState extends ConsumerState<LicensesPage> {
  // Версия не меняется за время жизни процесса: кэшируем, чтобы при
  // повторном открытии не перестраивать шапку после ответа платформы.
  static String? _cachedVersion;
  static String? _cachedAppVersion;

  final _searchController = TextEditingController();
  LicenseCatalog? _catalog;
  Object? _error;
  String _query = '';
  String _version = '';
  String _appVersion = '';
  bool _transitiveOpen = false;
  bool _platformOpen = false;

  @override
  void initState() {
    super.initState();
    // Повторное открытие экрана: каталог уже собран — показываем его
    // сразу, без кадра со спиннером.
    _catalog = LicenseCatalog.cached;
    _load();

    final cachedVersion = _cachedVersion;
    final cachedAppVersion = _cachedAppVersion;
    if (cachedVersion != null && cachedAppVersion != null) {
      _version = cachedVersion;
      _appVersion = cachedAppVersion;
    } else {
      PackageInfo.fromPlatform()
          .then((info) {
            if (!mounted) return;
            final version = info.version;
            final appVersion = info.buildNumber.isEmpty
                ? version
                : '${info.version} (${info.buildNumber})';
            _cachedVersion = version;
            _cachedAppVersion = appVersion;
            setState(() {
              _version = version;
              _appVersion = appVersion;
            });
          })
          .catchError((_) {});
    }
  }

  /// Исходники именно этой сборки (тег vX.Y.Z), а не ветка main.
  String get _sourceUrl => AppLicenses.sourceUrlForVersion(_version);

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_catalog != null) return;
    try {
      final catalog = await LicenseCatalog.load();
      if (!mounted) return;
      setState(() => _catalog = catalog);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e);
    }
  }

  bool get _searching => _query.trim().isNotEmpty;

  bool _matches(LicensePackage package, String query) {
    final q = query.toLowerCase();
    if (package.name.toLowerCase().contains(q)) return true;
    if (package.version.toLowerCase().contains(q)) return true;
    final l10n = context.l10n;
    return package.kinds.any(
      (k) => k.localizedLabel(l10n).toLowerCase().contains(q),
    );
  }

  List<LicensePackage> _filtered(List<LicensePackage> packages) {
    if (!_searching) return packages;
    final q = _query.trim();
    return packages.where((p) => _matches(p, q)).toList();
  }

  void _openPackage(LicensePackage package, {String? sourceUrl}) {
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        transitionDuration: Motion.duration(context, MotionDurations.routeEnter),
        reverseTransitionDuration:
            Motion.duration(context, MotionDurations.routeExit),
        pageBuilder: (context, animation, secondaryAnimation) =>
            LicenseDetailPage(package: package, sourceUrl: sourceUrl),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
            reverseCurve: Curves.easeInCubic,
          );
          return FadeTransition(
            opacity: curved,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0.06, 0),
                end: Offset.zero,
              ).animate(curved),
              child: child,
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(animatedPaletteProvider);

    return Stack(
      children: [
        Scaffold(
          backgroundColor: colors.background,
          appBar: AppBar(
            backgroundColor: colors.background,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            toolbarHeight: _licensesToolbarHeight,
            automaticallyImplyLeading: false,
            titleSpacing: 0,
            title: Padding(
              padding: const EdgeInsets.fromLTRB(16, 64, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (Navigator.of(context).canPop())
                    CircleBackButton(colors: colors),
                  const SizedBox(height: 16),
                  Text(
                    context.l10n.licensesTitle,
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
                child: _buildBody(colors),
              ),
            ),
          ),
        ),
        // Мягкий градиент под шапкой: список не обрывается резкой линией.
        // top = статус-бар + toolbarHeight: раньше здесь было 132 без
        // верхнего инсета, из-за чего градиент ложился поверх заголовка
        // «Лицензии» и срезал его верхнюю часть.
        Positioned(
          top: MediaQuery.of(context).padding.top + _licensesToolbarHeight,
          left: 0,
          right: 0,
          child: IgnorePointer(
            child: Container(
              height: 22,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    colors.background,
                    colors.background.withValues(alpha: 0),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (!isDesktop) const NowPlayingOverlay(),
      ],
    );
  }

  Widget _buildBody(AppColors colors) {
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            context.l10n.licensesLoadFailed('$_error'),
            textAlign: TextAlign.center,
            style: TextStyle(color: colors.textSecondary, fontSize: 14),
          ),
        ),
      );
    }
    final catalog = _catalog;
    if (catalog == null) {
      return Center(
        child: CircularProgressIndicator(
          color: colors.accent,
          strokeWidth: 2.5,
        ),
      );
    }

    final project = catalog.project;
    final projectMatches = !_searching || _matches(project, _query.trim());
    final appLibraries = _filtered(catalog.appLibraries);
    final transitive = _filtered(catalog.transitive);
    final platform = _filtered(catalog.platform);
    final q = _query.trim();

    final bottomInset =
        24 +
        NowPlayingOverlay.miniHeight +
        MediaQuery.of(context).padding.bottom;

    // CustomScrollView + SliverList вместо ListView(children: ...): при
    // открытии экрана строятся только видимые строки. Иначе 47+ тайлов
    // (а при раскрытии платформы — ещё сотни) собираются целиком на
    // первом кадре и открытие подвисает даже с готовым каталогом.
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: _HeaderCard(
            colors: colors,
            version: _appVersion,
            onSource: () => _openUrl(_sourceUrl),
            onGpl: () => _openPackage(project, sourceUrl: _sourceUrl),
            onIssues: () => _openUrl(AppLicenses.issuesUrl),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: _SearchField(
              controller: _searchController,
              colors: colors,
              onChanged: (value) => setState(() => _query = value),
              onClear: () {
                _searchController.clear();
                setState(() => _query = '');
              },
            ),
          ),
        ),
        if (projectMatches)
          ..._buildSectionSlivers(
            colors: colors,
            title: context.l10n.licensesApplicationLicense,
            count: 1,
            packages: [project],
            subtitleOverride: AppLicenses.copyright,
            onTapPackage: (_) => _openPackage(project, sourceUrl: _sourceUrl),
          ),
        if (appLibraries.isNotEmpty)
          ..._buildSectionSlivers(
            colors: colors,
            title: context.l10n.licensesApplicationLibraries,
            count: appLibraries.length,
            packages: appLibraries,
            onTapPackage: _openPackage,
          ),
        if (catalog.transitive.isNotEmpty &&
            (!_searching || transitive.isNotEmpty))
          ..._buildCollapsibleSlivers(
            colors: colors,
            title: context.l10n.licensesTransitive,
            count: catalog.transitive.length,
            open: _searching || _transitiveOpen,
            onToggle: () => setState(() => _transitiveOpen = !_transitiveOpen),
            packages: transitive,
            searching: _searching,
            onTapPackage: _openPackage,
          ),
        if (catalog.platform.isNotEmpty && (!_searching || platform.isNotEmpty))
          ..._buildCollapsibleSlivers(
            colors: colors,
            title: context.l10n.licensesPlatform,
            count: catalog.platform.length,
            open: _searching || _platformOpen,
            onToggle: () => setState(() => _platformOpen = !_platformOpen),
            packages: platform,
            searching: _searching,
            onTapPackage: _openPackage,
          ),
        if (_searching &&
            !projectMatches &&
            appLibraries.isEmpty &&
            transitive.isEmpty &&
            platform.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 20, 22, 0),
              child: Text(
                context.l10n.licensesNothingMatchesQuery(q),
                style: TextStyle(color: colors.textTertiary, fontSize: 13),
              ),
            ),
          ),
        SliverToBoxAdapter(child: SizedBox(height: bottomInset)),
      ],
    );
  }

  List<Widget> _buildSectionSlivers({
    required AppColors colors,
    required String title,
    required int count,
    required List<LicensePackage> packages,
    required void Function(LicensePackage package) onTapPackage,
    String? subtitleOverride,
  }) {
    return [
      SliverToBoxAdapter(
        child: _SectionTitle(colors: colors, title: title, count: '$count'),
      ),
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverList.builder(
          itemCount: packages.length,
          itemBuilder: (context, index) {
            final package = packages[index];
            return _PackageTile(
              package: package,
              colors: colors,
              onTap: () => onTapPackage(package),
              subtitleOverride: subtitleOverride,
              first: index == 0,
              last: index == packages.length - 1,
              showTopDivider: index > 0,
            );
          },
        ),
      ),
      const SliverToBoxAdapter(child: SizedBox(height: 12)),
    ];
  }

  List<Widget> _buildCollapsibleSlivers({
    required AppColors colors,
    required String title,
    required int count,
    required bool open,
    required VoidCallback onToggle,
    required List<LicensePackage> packages,
    required bool searching,
    required void Function(LicensePackage package) onTapPackage,
  }) {
    final countLabel = searching ? '${packages.length} of $count' : '$count';
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: _CollapsibleHeader(
            colors: colors,
            title: title,
            countLabel: countLabel,
            open: open,
            onToggle: onToggle,
          ),
        ),
      ),
      if (open)
        if (packages.isEmpty)
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverToBoxAdapter(
              child: _EmptyRows(
                colors: colors,
                text: context.l10n.licensesNothingMatches,
              ),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverList.builder(
              itemCount: packages.length,
              itemBuilder: (context, index) {
                final package = packages[index];
                return _PackageTile(
                  package: package,
                  colors: colors,
                  onTap: () => onTapPackage(package),
                  first: index == 0,
                  last: index == packages.length - 1,
                  // Шапка секции уже рисует разделитель под собой.
                  showTopDivider: index > 0,
                );
              },
            ),
          ),
      const SliverToBoxAdapter(child: SizedBox(height: 12)),
    ];
  }

  Future<void> _openUrl(String url) => _launchExternal(context, url);
}

Future<void> _launchExternal(BuildContext context, String url) async {
  final messenger = ScaffoldMessenger.of(context);
  final failed = context.l10n.licensesCouldNotOpen(url);
  try {
    final opened = await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    );
    if (!opened) throw StateError('No handler for $url');
  } catch (_) {
    messenger.showSnackBar(
      SnackBar(content: Text(failed), behavior: SnackBarBehavior.floating),
    );
  }
}

// ---------------------------------------------------------------------
//  HEADER
// ---------------------------------------------------------------------

class _HeaderCard extends StatelessWidget {
  const _HeaderCard({
    required this.colors,
    required this.version,
    required this.onSource,
    required this.onGpl,
    required this.onIssues,
  });

  final AppColors colors;
  final String version;
  final VoidCallback onSource;
  final VoidCallback onGpl;
  final VoidCallback onIssues;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Material(
        color: colors.elevated,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: Image.asset(
                      'assets/images/app_icon.png',
                      width: 64,
                      height: 64,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Container(
                        width: 64,
                        height: 64,
                        color: colors.elevatedVariant,
                        child: Icon(
                          Icons.music_note_rounded,
                          color: colors.textPrimary,
                          size: 32,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          AppLicenses.appName,
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 24,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          version.isEmpty
                              ? context.l10n.licensesVersionUnknown
                              : context.l10n.licensesVersion(version),
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          AppLicenses.copyright,
                          style: TextStyle(
                            color: colors.textTertiary,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: _HeaderAction(
                      colors: colors,
                      icon: Icons.code_rounded,
                      label: context.l10n.licensesSourceCode,
                      onTap: onSource,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _HeaderAction(
                      colors: colors,
                      icon: Icons.description_outlined,
                      label: 'GPL-3.0',
                      onTap: onGpl,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _HeaderAction(
                      colors: colors,
                      icon: Icons.bug_report_outlined,
                      label: context.l10n.licensesReportIssue,
                      onTap: onIssues,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeaderAction extends StatelessWidget {
  const _HeaderAction({
    required this.colors,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final AppColors colors;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: colors.elevatedVariant,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 68,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: colors.textPrimary, size: 22),
              const SizedBox(height: 5),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------
//  SEARCH
// ---------------------------------------------------------------------

class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.colors,
    required this.onChanged,
    required this.onClear,
  });

  final TextEditingController controller;
  final AppColors colors;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) => TextField(
        controller: controller,
        onChanged: onChanged,
        autocorrect: false,
        enableSuggestions: false,
        style: TextStyle(color: colors.textPrimary, fontSize: 15),
        cursorColor: colors.textPrimary,
        decoration: InputDecoration(
          hintText: context.l10n.licensesSearchHint,
          hintStyle: TextStyle(color: colors.textTertiary, fontSize: 14),
          prefixIcon: Icon(
            Icons.search_rounded,
            color: colors.textTertiary,
            size: 20,
          ),
          suffixIcon: value.text.isEmpty
              ? null
              : IconButton(
                  tooltip: context.l10n.clear,
                  onPressed: onClear,
                  icon: Icon(
                    Icons.close_rounded,
                    color: colors.textTertiary,
                    size: 20,
                  ),
                ),
          filled: true,
          fillColor: colors.elevated,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide(color: colors.outline),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide(color: colors.outline),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide(color: colors.accent),
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 12,
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------
//  SECTIONS & TILES
// ---------------------------------------------------------------------

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({
    required this.colors,
    required this.title,
    required this.count,
  });

  final AppColors colors;
  final String title;
  final String count;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 10, 22, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Text(
            count,
            style: TextStyle(color: colors.textTertiary, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _CollapsibleHeader extends StatelessWidget {
  const _CollapsibleHeader({
    required this.colors,
    required this.title,
    required this.countLabel,
    required this.open,
    required this.onToggle,
  });

  final AppColors colors;
  final String title;
  final String countLabel;
  final bool open;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: colors.elevated,
      borderRadius: BorderRadius.vertical(
        top: const Radius.circular(18),
        bottom: Radius.circular(open ? 0 : 18),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          InkWell(
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    ),
                    Text(
                      countLabel,
                      style: TextStyle(color: colors.textTertiary, fontSize: 12),
                    ),
                    const SizedBox(width: 6),
                    AnimatedRotation(
                      turns: open ? 0.5 : 0,
                      duration:
                          Motion.duration(context, MotionDurations.standard),
                      child: Icon(
                        Icons.expand_more_rounded,
                        color: colors.textTertiary,
                        size: 22,
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (open)
            Divider(
              height: 0.6,
              thickness: 0.6,
              color: colors.outline.withValues(alpha: 0.5),
            ),
        ],
      ),
    );
  }
}

class _EmptyRows extends StatelessWidget {
  const _EmptyRows({required this.colors, required this.text});

  final AppColors colors;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: colors.elevated,
      borderRadius: const BorderRadius.vertical(bottom: Radius.circular(18)),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          text,
          style: TextStyle(color: colors.textTertiary, fontSize: 13),
        ),
      ),
    );
  }
}

class _PackageTile extends StatelessWidget {
  const _PackageTile({
    required this.package,
    required this.colors,
    required this.onTap,
    required this.first,
    required this.last,
    required this.showTopDivider,
    this.subtitleOverride,
  });

  final LicensePackage package;
  final AppColors colors;
  final VoidCallback onTap;
  final bool first;
  final bool last;
  final bool showTopDivider;
  final String? subtitleOverride;

  @override
  Widget build(BuildContext context) {
    final subtitle = subtitleOverride ?? package.versionLabel;
    final radius = BorderRadius.vertical(
      top: Radius.circular(first ? 18 : 0),
      bottom: Radius.circular(last ? 18 : 0),
    );
    return Material(
      color: colors.elevated,
      borderRadius: radius,
      clipBehavior: first || last ? Clip.antiAlias : Clip.none,
      child: Column(
        children: [
          if (showTopDivider)
            Divider(
              height: 0.6,
              thickness: 0.6,
              color: colors.outline.withValues(alpha: 0.35),
            ),
          ListTile(
            onTap: onTap,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 2,
            ),
            title: Text(
              package.name,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w500,
              ),
            ),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Wrap(
                spacing: 8,
                runSpacing: 5,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (subtitle.isNotEmpty)
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: colors.textTertiary,
                        fontSize: 12,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  for (final kind in package.kinds.take(2))
                    _KindChip(kind: kind, colors: colors),
                ],
              ),
            ),
            trailing: Icon(
              Icons.chevron_right_rounded,
              color: colors.textTertiary,
              size: 22,
            ),
          ),
        ],
      ),
    );
  }
}

class _KindChip extends StatelessWidget {
  const _KindChip({required this.kind, required this.colors});

  final LicenseKind kind;
  final AppColors colors;

  Color get _color => switch (kind) {
    LicenseKind.gpl3 => Colors.amberAccent,
    LicenseKind.gpl2 || LicenseKind.agpl => Colors.orangeAccent,
    LicenseKind.lgpl || LicenseKind.mpl2 => Colors.lightBlueAccent,
    LicenseKind.other => Colors.redAccent,
    _ => Colors.greenAccent,
  };

  @override
  Widget build(BuildContext context) {
    final color = _color;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.35), width: 0.7),
      ),
      child: Text(
        kind.localizedLabel(context.l10n),
        style: TextStyle(
          color: color,
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------
//  DETAIL PAGE
// ---------------------------------------------------------------------

class LicenseDetailPage extends ConsumerWidget {
  const LicenseDetailPage({super.key, required this.package, this.sourceUrl});

  final LicensePackage package;
  final String? sourceUrl;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(animatedPaletteProvider);
    final source = sourceUrl ?? AppLicenses.sourceUrl;
    final hasGpl = package.kinds.any(
      (k) =>
          k == LicenseKind.gpl3 ||
          k == LicenseKind.gpl2 ||
          k == LicenseKind.lgpl ||
          k == LicenseKind.agpl,
    );

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        toolbarHeight: 96,
        automaticallyImplyLeading: false,
        titleSpacing: 0,
        title: Padding(
          padding: const EdgeInsets.fromLTRB(16, 32, 16, 8),
          child: Row(
            children: [
              CircleBackButton(colors: colors),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      package.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 22,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (package.versionLabel.isNotEmpty)
                          Text(
                            package.versionLabel,
                            style: TextStyle(
                              color: colors.textTertiary,
                              fontSize: 12,
                            ),
                          ),
                        for (final kind in package.kinds)
                          _KindChip(kind: kind, colors: colors),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          8,
          16,
          24 + MediaQuery.of(context).padding.bottom,
        ),
        children: [
          if (package.project)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
              child: Wrap(
                spacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    AppLicenses.copyright,
                    style: TextStyle(color: colors.textTertiary, fontSize: 12),
                  ),
                  Text(
                    '·',
                    style: TextStyle(color: colors.textTertiary, fontSize: 12),
                  ),
                  InkWell(
                    onTap: () => _launchExternal(context, source),
                    borderRadius: BorderRadius.circular(4),
                    child: Text(
                      'GitHub',
                      style: TextStyle(
                        color: colors.accent,
                        fontSize: 12,
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (hasGpl)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
              child: Text(
                context.l10n.licensesNoWarranty,
                style: TextStyle(
                  color: colors.textTertiary,
                  fontSize: 12,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ),
          if (package.licenses.isEmpty)
            _LicenseCard(
              colors: colors,
              title: null,
              text: context.l10n.licensesNoText,
            )
          else
            for (final license in package.licenses) ...[
              if (license.title != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
                  child: Text(
                    localizedLicenseTitle(context.l10n, license.title!),
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              _LicenseCard(colors: colors, title: null, text: license.text),
              const SizedBox(height: 12),
            ],
        ],
      ),
    );
  }
}

class _LicenseCard extends StatelessWidget {
  const _LicenseCard({
    required this.colors,
    required this.title,
    required this.text,
  });

  final AppColors colors;
  final String? title;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: colors.elevated,
        borderRadius: BorderRadius.circular(16),
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null) ...[
            Text(
              title!,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
          ],
          SelectableText(
            text,
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 13,
              height: 1.55,
            ),
          ),
        ],
      ),
    );
  }
}
