// lib/ui/pages/about/about_sections.dart
//
// Data-driven секции страницы «О приложении»: одна запись в [aboutSections] —
// одна секция (заголовок + группа строк). Порядок списка задаёт порядок на
// экране и на десктопе; заголовок рисует страница через AppearanceSectionLabel.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../../core/providers.dart';
import '../../../core/session_log_buffer.dart';
import '../../../l10n/app_localizations.dart';
import '../../../l10n/l10n.dart';
import '../../widgets/app_dialogs.dart';
import '../../widgets/grouped_tiles.dart';
import '../licenses_page.dart';
import 'about_cards.dart';

class AboutSectionSpec {
  const AboutSectionSpec({required this.title, required this.builder});

  final String Function(AppLocalizations l10n) title;

  /// Содержимое секции. [info] создаётся страницей один раз; `null` — данные
  /// платформы ещё не пришли или канал вернул ошибку.
  final Widget Function(BuildContext context, PackageInfo? info) builder;
}

String _linksTitle(AppLocalizations l10n) => l10n.aboutSectionLinks;
String _detailsTitle(AppLocalizations l10n) => l10n.aboutSectionDetails;

Widget _linksSection(BuildContext context, PackageInfo? info) =>
    const AboutLinksSection();
Widget _detailsSection(BuildContext context, PackageInfo? info) =>
    AboutDetailsSection(info: info);

const List<AboutSectionSpec> aboutSections = [
  AboutSectionSpec(title: _linksTitle, builder: _linksSection),
  AboutSectionSpec(title: _detailsTitle, builder: _detailsSection),
];

/// Секция «Ссылки»: исходный код, лицензии и сообщение об ошибке.
class AboutLinksSection extends ConsumerWidget {
  const AboutLinksSection({super.key});

  static const String sourceCodeUrl = 'https://github.com/goddammit1/Player';
  static const String issuesUrl = 'https://github.com/goddammit1/Player/issues';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(animatedPaletteProvider);
    final l10n = context.l10n;

    return GroupedTiles(
      colors: colors,
      children: [
        AboutRow(
          colors: colors,
          icon: Icons.code_rounded,
          title: l10n.aboutSourceCode,
          onTap: () => openExternalUrl(context, sourceCodeUrl),
        ),
        AboutRow(
          colors: colors,
          icon: Icons.workspace_premium_outlined,
          title: l10n.aboutLicenses,
          subtitle: l10n.aboutLicensesSubtitle,
          trailing: Icon(
            Icons.chevron_right_rounded,
            color: colors.textTertiary,
            size: 22,
          ),
          onTap: () => Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (_) => const LicensesPage())),
        ),
        AboutRow(
          colors: colors,
          icon: Icons.bug_report_outlined,
          title: l10n.aboutReportIssue,
          onTap: () => openExternalUrl(context, issuesUrl),
        ),
      ],
    );
  }
}

/// Секция «Подробности»: версия сборки, логи диагностики и дисклеймер.
class AboutDetailsSection extends ConsumerWidget {
  const AboutDetailsSection({super.key, required this.info});

  final PackageInfo? info;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(animatedPaletteProvider);
    final l10n = context.l10n;
    // Если платформа не ответила (ошибка канала), показываем заглушку, как в
    // прежней вёрстке, — строка не должна молча оставаться пустой.
    final version = info?.version ?? '...';
    final build = info?.buildNumber ?? '';

    return GroupedTiles(
      colors: colors,
      children: [
        AboutRow(
          colors: colors,
          icon: Icons.info_outline_rounded,
          title: l10n.aboutVersion,
          subtitle: build.isEmpty ? version : '$version ($build)',
        ),
        AboutRow(
          colors: colors,
          icon: Icons.bug_report_outlined,
          title: l10n.aboutDiagnosticLogs,
          subtitle: l10n.aboutDiagnosticLogsSubtitle(SessionLogBuffer.maxLines),
          onTap: () => showAppReportDialog(
            context: context,
            title: l10n.aboutDiagnosticLogs,
            subtitle: l10n.aboutDiagnosticReportSubtitle,
            report: SessionLogBuffer.buildReport(),
            shareSubject: l10n.aboutDiagnosticShareSubject,
          ),
        ),
        AboutRow(
          colors: colors,
          icon: Icons.gavel_rounded,
          title: l10n.aboutDisclaimer,
          subtitle: l10n.aboutDisclaimerSubtitle,
          onTap: () => showAppInfoDialog(
            context: context,
            title: l10n.aboutDisclaimer,
            subtitle: l10n.aboutDisclaimerBody,
          ),
        ),
      ],
    );
  }
}
