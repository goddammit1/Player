// lib/ui/pages/about/about_cards.dart
//
// Визуальные элементы страницы «О приложении» в языке настроек: круг-логотип
// с названием и версией, строки списка по метрикам AppearanceRow (высота от
// 56, отступы 16/8, заголовок 15/w500, подпись 12) с компактным круглым
// бейджем иконки, открытие внешней ссылки в системном браузере.

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/providers.dart';
import '../../../l10n/l10n.dart';

/// Строка списка для [GroupedTiles]: метрики и типографика AppearanceRow,
/// слева — компактный круглый бейдж иконки.
class AboutRow extends StatelessWidget {
  const AboutRow({
    super.key,
    required this.colors,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
  });

  final AppColors colors;
  final IconData icon;
  final String title;
  final String? subtitle;

  /// Необязательный элемент справа (например, chevron у перехода).
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            _IconBadge(colors: colors, icon: icon),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textTertiary,
                        fontSize: 12,
                        height: 1.2,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 8), trailing!],
          ],
        ),
      ),
    );

    if (onTap == null) return content;
    // Подсветка нажатия — только волна, без прямоугольной заливки строки.
    return InkWell(
      onTap: onTap,
      splashColor: colors.textPrimary.withValues(alpha: 0.10),
      highlightColor: Colors.transparent,
      child: content,
    );
  }
}

/// Круглый бейдж иконки слева от заголовка строки.
class _IconBadge extends StatelessWidget {
  const _IconBadge({required this.colors, required this.icon});

  final AppColors colors;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(
        color: colors.elevatedHi,
        shape: BoxShape.circle,
      ),
      child: Icon(icon, size: 18, color: colors.textPrimary),
    );
  }
}

/// Круг-логотип приложения, под ним название ([PackageInfo.appName]) и
/// версия. Ассет иконки имеет чёрный фон — он и даёт «чёрный круг»;
/// обрезка по кругу убирает квадратные углы.
class AboutProfileHeader extends StatelessWidget {
  const AboutProfileHeader({
    super.key,
    required this.colors,
    required this.appName,
    required this.version,
  });

  static const double logoSize = 112;

  final AppColors colors;
  final String appName;

  /// Пустая строка — версия ещё не загружена, строка не показывается.
  final String version;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipOval(
            child: Image.asset(
              'assets/images/app_icon.png',
              width: logoSize,
              height: logoSize,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => Container(
                width: logoSize,
                height: logoSize,
                color: colors.elevated,
                child: Icon(
                  Icons.music_note_rounded,
                  color: colors.textPrimary,
                  size: 48,
                ),
              ),
            ),
          ),
          const SizedBox(height: 18),
          if (appName.isNotEmpty)
            Text(
              appName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 28,
                fontWeight: FontWeight.w700,
              ),
            ),
          if (version.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              '${context.l10n.aboutVersion} $version',
              style: TextStyle(color: colors.textSecondary, fontSize: 13),
            ),
          ],
        ],
      ),
    );
  }
}

/// Открывает внешнюю ссылку в системном браузере; при отсутствии
/// обработчика показывает snackbar (как в `licenses_page.dart`).
Future<void> openExternalUrl(BuildContext context, String url) async {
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
