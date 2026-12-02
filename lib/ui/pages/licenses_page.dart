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
import '../l10n/license_l10n.dart';
import '../widgets/back_button.dart';
import '../widgets/now_playing_overlay.dart';

class LicensesPage extends ConsumerStatefulWidget {
  const LicensesPage({super.key});

  @override
  ConsumerState<LicensesPage> createState() => _LicensesPageState();
}

class _LicensesPageState extends ConsumerState<LicensesPage> {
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
    _load();
    PackageInfo.fromPlatform()
        .then((info) {
          if (!mounted) return;
          setState(() {
            _version = info.version;
            _appVersion = info.buildNumber.isEmpty
                ? info.version
                : '${info.version} (${info.buildNumber})';
          });
        })
        .catchError((_) {});
  }

  /// Исходники именно этой сборки (тег vX.Y.Z), а не ветка main.
  String get _sourceUrl => AppLicenses.sourceUrlForVersion(_version);

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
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
        transitionDuration: const Duration(milliseconds: 280),
        reverseTransitionDuration: const Duration(milliseconds: 220),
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
        Positioned(
          top: 132,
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

    return ListView(
      padding: EdgeInsets.only(
        top: 0,
        bottom:
            24 +
            NowPlayingOverlay.miniHeight +
            MediaQuery.of(context).padding.bottom,
      ),
      children: [
        _HeaderCard(
          colors: colors,
          version: _appVersion,
          onSource: () => _openUrl(_sourceUrl),
          onGpl: () => _openPackage(project, sourceUrl: _sourceUrl),
          onIssues: () => _openUrl(AppLicenses.issuesUrl),
        ),
        Padding(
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
        if (projectMatches)
          _Section(
            colors: colors,
            title: context.l10n.licensesApplicationLicense,
            count: 1,
            children: [
              _PackageTile(
                package: project,
                colors: colors,
                subtitleOverride: AppLicenses.copyright,
                onTap: () => _openPackage(project, sourceUrl: _sourceUrl),
              ),
            ],
          ),
        if (appLibraries.isNotEmpty)
          _Section(
            colors: colors,
            title: context.l10n.licensesApplicationLibraries,
            count: appLibraries.length,
            children: [
              for (final p in appLibraries)
                _PackageTile(
                  package: p,
                  colors: colors,
                  onTap: () => _openPackage(p),
                ),
            ],
          ),
        if (catalog.transitive.isNotEmpty &&
            (!_searching || transitive.isNotEmpty))
          _CollapsibleSection(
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
          _CollapsibleSection(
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
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 20, 22, 0),
            child: Text(
              context.l10n.licensesNothingMatchesQuery(q),
              style: TextStyle(color: colors.textTertiary, fontSize: 13),
            ),
          ),
      ],
    );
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

class _Section extends StatelessWidget {
  const _Section({
    required this.colors,
    required this.title,
    required this.count,
    required this.children,
  });

  final AppColors colors;
  final String title;
  final int count;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 10, 6, 8),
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
                  '$count',
                  style: TextStyle(color: colors.textTertiary, fontSize: 12),
                ),
              ],
            ),
          ),
          Material(
            color: colors.elevated,
            borderRadius: BorderRadius.circular(18),
            clipBehavior: Clip.antiAlias,
            child: Column(children: children),
          ),
        ],
      ),
    );
  }
}

class _CollapsibleSection extends StatelessWidget {
  const _CollapsibleSection({
    required this.colors,
    required this.title,
    required this.count,
    required this.open,
    required this.onToggle,
    required this.packages,
    required this.searching,
    required this.onTapPackage,
  });

  final AppColors colors;
  final String title;
  final int count;
  final bool open;
  final VoidCallback onToggle;
  final List<LicensePackage> packages;
  final bool searching;
  final void Function(LicensePackage) onTapPackage;
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Material(
        color: colors.elevated,
        borderRadius: BorderRadius.circular(18),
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
                      searching ? '${packages.length} of $count' : '$count',
                      style: TextStyle(
                        color: colors.textTertiary,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(width: 6),
                    AnimatedRotation(
                      turns: open ? 0.5 : 0,
                      duration: const Duration(milliseconds: 200),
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
            if (open) ...[
              Divider(
                height: 1,
                thickness: 0.6,
                color: colors.outline.withValues(alpha: 0.5),
              ),
              if (packages.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    context.l10n.licensesNothingMatches,
                    style: TextStyle(color: colors.textTertiary, fontSize: 13),
                  ),
                )
              else
                for (final p in packages)
                  _PackageTile(
                    package: p,
                    colors: colors,
                    onTap: () => onTapPackage(p),
                  ),
            ],
          ],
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
    this.subtitleOverride,
  });

  final LicensePackage package;
  final AppColors colors;
  final VoidCallback onTap;
  final String? subtitleOverride;

  @override
  Widget build(BuildContext context) {
    final subtitle = subtitleOverride ?? package.versionLabel;
    return Column(
      children: [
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
