// lib/ui/widgets/playlist_share_link.dart
//
// «Share link»: загрузка снимка плейлиста на share-server и выдача короткой
// ссылки — share-sheet на мобильных, буфер обмена на десктопе.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/platform/haptic_helper.dart';
import '../../core/share/playlist_share_service.dart';
import '../../models/playlist.dart';
import '../desktop/desktop_layout.dart' show isDesktop;
import '../../l10n/app_localizations.dart';
import '../../l10n/l10n.dart';
import '../l10n/known_error_l10n.dart';
import 'app_dialogs.dart';
import 'snack.dart';

Future<void> sharePlaylistLink(
  BuildContext context,
  WidgetRef ref,
  Playlist playlist,
) async {
  final l10n = context.l10n;
  final SharedPlaylistLink link;
  try {
    link = await runWithProgress(
      context,
      () => PlaylistShareService.instance.upload(playlist),
    );
  } catch (e) {
    if (!context.mounted) return;
    HapticHelper.error(ref: ref);
    showAppInfoDialog(
      context: context,
      title: l10n.shareFailed,
      subtitle: localizeKnownError(l10n, e),
      okLabel: l10n.ok,
    );
    return;
  }

  HapticHelper.success(ref: ref);
  final url = link.url;
  final expiry = _formatExpiry(l10n, link.expiresAt);
  if (isDesktop) {
    // На Windows системное окно «Поделиться» неудобно — ссылку проще вставить.
    await Clipboard.setData(ClipboardData(text: url.toString()));
    if (context.mounted) {
      showSuccessSnack(
        context,
        expiry == null
            ? context.l10n.linkCopied
            : context.l10n.linkCopiedExpires(expiry),
      );
    }
    return;
  }
  await Share.share(url.toString(), subject: playlist.name);
  if (context.mounted && expiry != null) {
    showSuccessSnack(context, context.l10n.linkExpires(expiry));
  }
}

String? _formatExpiry(AppLocalizations l10n, DateTime? date) {
  if (date == null) return null;
  final local = date.toLocal();
  final month = switch (local.month) {
    1 => l10n.monthShortJan,
    2 => l10n.monthShortFeb,
    3 => l10n.monthShortMar,
    4 => l10n.monthShortApr,
    5 => l10n.monthShortMay,
    6 => l10n.monthShortJun,
    7 => l10n.monthShortJul,
    8 => l10n.monthShortAug,
    9 => l10n.monthShortSep,
    10 => l10n.monthShortOct,
    11 => l10n.monthShortNov,
    _ => l10n.monthShortDec,
  };
  return l10n.dateShort(local.day, month, local.year);
}

/// Модальный спиннер на время [action]: сетевые операции шаринга занимают
/// секунду-другую, а повторный тап не должен запустить их второй раз.
Future<T> runWithProgress<T>(
  BuildContext context,
  Future<T> Function() action,
) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  final route = DialogRoute<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const PopScope(
      canPop: false,
      child: Center(child: CircularProgressIndicator()),
    ),
  );
  navigator.push(route);
  try {
    return await action();
  } finally {
    // Именно этот маршрут, а не верхний: поверх мог открыться другой.
    if (route.isActive) navigator.removeRoute(route);
  }
}
