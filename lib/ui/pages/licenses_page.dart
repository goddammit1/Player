// lib/ui/pages/licenses_page.dart
//
// Собственный экран лицензий (Settings → About → Licenses) в визуальном
// языке страницы About: секции-подписи Appearance, строки пакетов 56/16/8
// в группах GroupedTiles.
//
// - Шапка как в Downloads: кнопка Back 60×60 + поиск-пилюля в AppBar.
// - Поиск по названию пакета и типу лицензии.
// - Секции: GPL-3.0 (полный текст лицензии приложения), библиотеки
//   приложения; транзитивные зависимости и платформа/движок Flutter —
//   строки-переключатели Show more/Show less со списком под ними.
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
import '../effects/glass_pressable.dart';
import '../effects/motion.dart';
import '../l10n/license_l10n.dart';
import '../widgets/back_button.dart';
import '../widgets/grouped_tiles.dart';
import '../widgets/now_playing_overlay.dart';
import 'appearance/appearance_components.dart';

/// Высота шапки экрана лицензий без статус-бара (как в Downloads).
const double _licensesToolbarHeight = 88;

class LicensesPage extends ConsumerStatefulWidget {
  const LicensesPage({super.key});

  @override
  ConsumerState<LicensesPage> createState() => _LicensesPageState();
}

class _LicensesPageState extends ConsumerState<LicensesPage> {
  // Версия не меняется за время жизни процесса: кэшируем, чтобы при
  // повторном открытии ссылка на исходники сразу была верной.
  static String? _cachedVersion;

  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();
  LicenseCatalog? _catalog;
  Object? _error;
  String _query = '';
  String _version = '';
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
    if (cachedVersion != null) {
      _version = cachedVersion;
    } else {
      PackageInfo.fromPlatform()
          .then((info) {
            _cachedVersion = info.version;
            _version = info.version;
          })
          .catchError((_) {});
    }
  }

  /// Исходники именно этой сборки (тег vX.Y.Z), а не ветка main.
  String get _sourceUrl => AppLicenses.sourceUrlForVersion(_version);

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocus.dispose();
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
        transitionDuration: Motion.duration(
          context,
          MotionDurations.routeEnter,
        ),
        reverseTransitionDuration: Motion.duration(
          context,
          MotionDurations.routeExit,
        ),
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
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
              child: Row(
                children: [
                  if (Navigator.of(context).canPop()) ...[
                    CircleBackButton(colors: colors, size: 60, iconSize: 28),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: _SearchPill(
                      controller: _searchController,
                      focusNode: _searchFocus,
                      colors: colors,
                      onChanged: (value) => setState(() => _query = value),
                      onClear: () {
                        _searchController.clear();
                        setState(() => _query = '');
                      },
                    ),
                  ),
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
        // top = статус-бар + toolbarHeight (88, как в Downloads).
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

    final bottomInset = isDesktop
        ? 24 + MediaQuery.of(context).padding.bottom
        : appearanceScrollPadding(context, withNav: false).bottom;

    // CustomScrollView + SliverList вместо ListView(children: ...): при
    // открытии экрана строятся только видимые строки. Иначе 47+ тайлов
    // (а при раскрытии платформы — ещё сотни) собираются целиком на
    // первом кадре и открытие подвисает даже с готовым каталогом.
    return CustomScrollView(
      slivers: [
        if (projectMatches)
          ..._buildSectionSlivers(
            colors: colors,
            title: context.l10n.licensesGplSection,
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
            open: _searching || _transitiveOpen,
            onToggle: () => setState(() => _transitiveOpen = !_transitiveOpen),
            packages: transitive,
            onTapPackage: _openPackage,
          ),
        if (catalog.platform.isNotEmpty && (!_searching || platform.isNotEmpty))
          ..._buildCollapsibleSlivers(
            colors: colors,
            title: context.l10n.licensesPlatform,
            open: _searching || _platformOpen,
            onToggle: () => setState(() => _platformOpen = !_platformOpen),
            packages: platform,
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
        child: AppearanceSectionLabel(
          title: title,
          colors: colors,
          trailing: Text(
            '$count',
            style: TextStyle(color: colors.textTertiary, fontSize: 12),
          ),
        ),
      ),
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverList.separated(
          itemCount: packages.length,
          separatorBuilder: (_, _) => const SizedBox(height: 2),
          itemBuilder: (context, index) {
            final package = packages[index];
            return _PackageTile(
              package: package,
              colors: colors,
              onTap: () => onTapPackage(package),
              subtitleOverride: subtitleOverride,
              first: index == 0,
              last: index == packages.length - 1,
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
    required bool open,
    required VoidCallback onToggle,
    required List<LicensePackage> packages,
    required void Function(LicensePackage package) onTapPackage,
  }) {
    return [
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverToBoxAdapter(
          child: _SectionToggle(
            colors: colors,
            title: title,
            open: open,
            onToggle: onToggle,
          ),
        ),
      ),
      if (open)
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
          sliver: packages.isEmpty
              ? SliverToBoxAdapter(
                  child: _EmptyRows(
                    colors: colors,
                    text: context.l10n.licensesNothingMatches,
                    first: false,
                  ),
                )
              : SliverList.separated(
                  itemCount: packages.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 2),
                  itemBuilder: (context, index) {
                    final package = packages[index];
                    return _PackageTile(
                      package: package,
                      colors: colors,
                      onTap: () => onTapPackage(package),
                      first: false,
                      last: index == packages.length - 1,
                    );
                  },
                ),
        ),
      const SliverToBoxAdapter(child: SizedBox(height: 12)),
    ];
  }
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
//  SEARCH
// ---------------------------------------------------------------------

/// Поиск-пилюля в шапке (стиль `_SearchPill` страницы Downloads).
class _SearchPill extends StatelessWidget {
  const _SearchPill({
    required this.controller,
    required this.focusNode,
    required this.colors,
    required this.onChanged,
    required this.onClear,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final AppColors colors;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final textStyle = TextStyle(
      color: colors.textPrimary,
      fontSize: 16,
      fontWeight: FontWeight.w600,
    );
    return GlassPressable(
      child: Material(
        color: colors.elevated,
        borderRadius: BorderRadius.circular(32),
        child: InkWell(
          borderRadius: BorderRadius.circular(32),
          onTap: () => focusNode.requestFocus(),
          child: SizedBox(
            height: 60,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: ValueListenableBuilder<TextEditingValue>(
                valueListenable: controller,
                builder: (context, value, _) => Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: controller,
                        focusNode: focusNode,
                        onChanged: onChanged,
                        autocorrect: false,
                        enableSuggestions: false,
                        style: textStyle,
                        cursorColor: colors.accent,
                        decoration: InputDecoration(
                          hintText: context.l10n.licensesSearchHint,
                          hintStyle: textStyle.copyWith(
                            color: colors.textSecondary,
                          ),
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          isCollapsed: true,
                        ),
                      ),
                    ),
                    if (value.text.isNotEmpty)
                      IconButton(
                        tooltip: context.l10n.clear,
                        onPressed: onClear,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints.tightFor(
                          width: 32,
                          height: 32,
                        ),
                        icon: Icon(
                          Icons.close_rounded,
                          color: colors.textTertiary,
                          size: 20,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------
//  SECTIONS & TILES
// ---------------------------------------------------------------------

/// Строка-переключатель скрытой секции (Transitive dependencies /
/// Platform & engine): название, Show more/Show less и анимированный
/// chevron; раскрытый список идёт отдельными sliver-строками ниже.
class _SectionToggle extends StatelessWidget {
  const _SectionToggle({
    required this.colors,
    required this.title,
    required this.open,
    required this.onToggle,
  });

  final AppColors colors;
  final String title;
  final bool open;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: colors.elevated,
      // Открытая секция — верхняя плитка группы: нижние углы внутренние.
      borderRadius: groupedTileRadius(true, !open),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onToggle,
        splashColor: colors.textPrimary.withValues(alpha: 0.10),
        highlightColor: Colors.transparent,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  open ? context.l10n.showLess : context.l10n.showMore,
                  style: TextStyle(color: colors.textTertiary, fontSize: 12),
                ),
                const SizedBox(width: 6),
                AnimatedRotation(
                  turns: open ? 0.5 : 0,
                  duration: Motion.duration(context, MotionDurations.standard),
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
      ),
    );
  }
}

class _EmptyRows extends StatelessWidget {
  const _EmptyRows({
    required this.colors,
    required this.text,
    this.first = true,
  });

  final AppColors colors;
  final String text;

  /// Строка стоит первой в группе (после строки-переключателя — false).
  final bool first;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: colors.elevated,
      borderRadius: groupedTileRadius(first, true),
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
    this.subtitleOverride,
  });

  final LicensePackage package;
  final AppColors colors;
  final VoidCallback onTap;
  final bool first;
  final bool last;
  final String? subtitleOverride;

  @override
  Widget build(BuildContext context) {
    final subtitle = subtitleOverride ?? package.versionLabel;
    return Material(
      color: colors.elevated,
      borderRadius: groupedTileRadius(first, last),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        splashColor: colors.textPrimary.withValues(alpha: 0.10),
        highlightColor: Colors.transparent,
        // Метрики строки — как у AboutRow/AppearanceRow: высота от 56,
        // отступы 16/8, заголовок 15/w500, подпись 12.
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                _PackageBadge(colors: colors),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        package.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      if (subtitle.isNotEmpty || package.kinds.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Wrap(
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
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            for (final kind in package.kinds.take(2))
                              _KindChip(kind: kind, colors: colors),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  Icons.chevron_right_rounded,
                  color: colors.textTertiary,
                  size: 22,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Компактный круглый бейдж строки пакета (как в AboutRow).
class _PackageBadge extends StatelessWidget {
  const _PackageBadge({required this.colors});

  final AppColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(
        color: colors.elevatedHi,
        shape: BoxShape.circle,
      ),
      child: Icon(
        Icons.description_outlined,
        size: 18,
        color: colors.textPrimary,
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
