import 'dart:io';

import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../l10n/known_error_l10n.dart';
import '../../core/update_service.dart';
import '../../core/windows_update_installer.dart';

/// Запускает полный флоу проверки обновлений. [checkOverride] подменяет
/// обращение к GitHub API — используется в тестах для доставки
/// детерминированного результата проверки.
Future<void> showUpdateFlow(
  BuildContext context,
  dynamic colors, {
  Future<UpdateCheckResult> Function()? checkOverride,
}) async {
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => Dialog(
      backgroundColor: colors.elevated,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(width: 16),
            Text(
              context.l10n.updateChecking,
              style: TextStyle(color: colors.textPrimary),
            ),
          ],
        ),
      ),
    ),
  );

  try {
    final result = await (checkOverride?.call() ?? UpdateService.check());
    if (!context.mounted) return;
    Navigator.of(context).pop();

    if (!result.updateAvailable) {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: colors.elevated,
          title: Text(
            dialogContext.l10n.updateUpToDate,
            style: TextStyle(color: colors.textPrimary),
          ),
          content: Text(
            dialogContext.l10n.updateCurrentVersion(result.currentVersion),
            style: TextStyle(color: colors.textSecondary),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(dialogContext.l10n.ok),
            ),
          ],
        ),
      );
      return;
    }

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _UpdateDialog(result: result, colors: colors),
    );
  } catch (error) {
    if (!context.mounted) return;
    Navigator.of(context).pop();
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: colors.elevated,
        title: Text(
          dialogContext.l10n.updateCheckFailed,
          style: TextStyle(color: colors.textPrimary),
        ),
        content: Text(
          localizeKnownError(dialogContext.l10n, error),
          style: TextStyle(color: colors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(dialogContext.l10n.ok),
          ),
        ],
      ),
    );
  }
}

class _UpdateDialog extends StatefulWidget {
  const _UpdateDialog({required this.result, required this.colors});

  final UpdateCheckResult result;
  final dynamic colors;

  /// Windows: zip поверх папки приложения и перезапуск вместо системного
  /// установщика APK.
  static bool get windowsFlow => Platform.isWindows;

  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

enum _Phase {
  idle,
  downloading,
  readyToInstall,
  installing,

  /// Windows: скрипт замены запущен, приложение закрывается.
  restarting,

  /// Windows: папка приложения недоступна на запись.
  manualRequired,
}

class _UpdateDialogState extends State<_UpdateDialog> {
  _Phase _phase = _Phase.idle;
  double _progress = 0;
  String? _apkPath;

  bool get _busy =>
      _phase == _Phase.downloading ||
      _phase == _Phase.installing ||
      _phase == _Phase.restarting;

  void _showError(Object error, {String? fallback}) {
    final localized = localizeKnownErrorOrNull(context.l10n, error);
    final message = localized ?? fallback ?? error.toString().trim();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 5)),
    );
  }

  Future<void> _download() async {
    setState(() {
      _phase = _Phase.downloading;
      _progress = 0;
    });

    try {
      final path = await UpdateService.download(
        widget.result.release,
        onProgress: (progress) {
          if (!mounted) return;
          setState(() => _progress = progress.clamp(0, 1));
        },
      );
      if (!mounted) return;
      setState(() {
        _apkPath = path;
        _phase = _Phase.readyToInstall;
      });
      // Скачали один раз — сразу пробуем поставить.
      await _install();
    } catch (error) {
      if (!mounted) return;
      setState(() => _phase = _Phase.idle);
      _showError(error, fallback: context.l10n.errorUpdateActionFailed);
    }
  }

  Future<void> _install() async {
    final path = _apkPath;
    if (path == null) {
      // Файла нет (кэш очищен) — качаем заново.
      await _download();
      return;
    }

    setState(() => _phase = _Phase.installing);
    try {
      final outcome = await UpdateService.install(path);
      if (!mounted) return;
      if (outcome == InstallOutcome.restarting) {
        setState(() => _phase = _Phase.restarting);
        return;
      }
      if (outcome == InstallOutcome.manualRequired) {
        setState(() => _phase = _Phase.manualRequired);
        return;
      }
      // В обоих случаях возвращаемся в readyToInstall: либо система
      // открыла установщик, либо увела в настройки за разрешением.
      // APK уже скачан, повторное скачивание не нужно.
      setState(() => _phase = _Phase.readyToInstall);
      if (outcome == InstallOutcome.permissionRequired) {
        _showError(context.l10n.updatePermissionRequired);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _phase = _Phase.readyToInstall);
      _showError(error, fallback: context.l10n.errorUpdateActionFailed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final release = widget.result.release;
    final colors = widget.colors;
    final notes = release.notes.isEmpty
        ? context.l10n.updateNoNotes
        : release.notes;

    final isBeta = release.isBeta;
    final windows = _UpdateDialog.windowsFlow;
    final readyToInstall = _phase == _Phase.readyToInstall;
    final manual = _phase == _Phase.manualRequired;
    final actionLabel = manual
        ? context.l10n.updateActionOpenRelease
        : readyToInstall
        ? (isBeta
              ? context.l10n.updateActionInstallBeta
              : context.l10n.updateActionInstall)
        : (isBeta
              ? context.l10n.updateActionDownloadInstallBeta
              : context.l10n.updateActionDownloadInstall);
    final actionIcon = manual
        ? Icons.open_in_new_rounded
        : readyToInstall
        ? (windows ? Icons.restart_alt_rounded : Icons.install_mobile_rounded)
        : Icons.download_rounded;
    final VoidCallback? action = _busy
        ? null
        : manual
        ? () => WindowsUpdateInstaller.openInBrowser(release.pageUrl)
        : (readyToInstall ? _install : _download);

    return AlertDialog(
      backgroundColor: colors.elevated,
      title: Row(
        children: [
          Flexible(
            child: Text(
              context.l10n.updateTitle(release.version),
              style: TextStyle(color: colors.textPrimary),
            ),
          ),
          if (isBeta) ...[const SizedBox(width: 8), const _BetaBadge()],
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (isBeta) ...[
              _BetaBanner(colors: colors),
              const SizedBox(height: 14),
            ],
            Text(
              context.l10n.updateInstalled(widget.result.currentVersion),
              style: TextStyle(color: colors.textSecondary),
            ),
            const SizedBox(height: 14),
            Flexible(
              child: SingleChildScrollView(
                child: Text(
                  notes,
                  style: TextStyle(color: colors.textSecondary, height: 1.4),
                ),
              ),
            ),
            if (_phase == _Phase.downloading) ...[
              const SizedBox(height: 20),
              LinearProgressIndicator(
                value: _progress > 0 ? _progress : null,
                color: colors.accent,
                backgroundColor: colors.outline,
              ),
              const SizedBox(height: 8),
              Text(
                _progress > 0
                    ? context.l10n.updateDownloadingPercent(
                        (100 * _progress).round(),
                      )
                    : context.l10n.updateStartingDownload,
                style: TextStyle(color: colors.textTertiary, fontSize: 12),
              ),
            ] else if (readyToInstall) ...[
              const SizedBox(height: 16),
              Text(
                windows
                    ? context.l10n.updateWindowsReady
                    : context.l10n.updateAndroidReady,
                style: TextStyle(color: colors.textTertiary, fontSize: 12),
              ),
            ] else if (_phase == _Phase.installing) ...[
              const SizedBox(height: 16),
              Text(
                windows
                    ? context.l10n.updateUnpacking
                    : context.l10n.updateOpeningInstaller,
                style: TextStyle(color: colors.textTertiary, fontSize: 12),
              ),
            ] else if (_phase == _Phase.restarting) ...[
              const SizedBox(height: 16),
              Text(
                context.l10n.updateRestarting,
                style: TextStyle(color: colors.textTertiary, fontSize: 12),
              ),
            ] else if (manual) ...[
              const SizedBox(height: 16),
              Text(
                context.l10n.updateManualBody(UpdateService.windowsAssetName),
                style: TextStyle(color: colors.textTertiary, fontSize: 12),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: Text(context.l10n.updateLater),
        ),
        FilledButton.icon(
          onPressed: action,
          icon: Icon(actionIcon),
          label: Text(actionLabel),
        ),
      ],
    );
  }
}

/// Компактный бейдж «BETA» рядом с версией релиза в заголовке диалога.
class _BetaBadge extends StatelessWidget {
  const _BetaBadge();
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.orangeAccent.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: Colors.orangeAccent, width: 1),
      ),
      child: Text(
        context.l10n.betaBadge,
        style: const TextStyle(
          color: Colors.orangeAccent,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.2,
        ),
      ),
    );
  }
}

/// Баннер-предупреждение о бета-статусе релиза над списком изменений.
class _BetaBanner extends StatelessWidget {
  const _BetaBanner({required this.colors});

  final dynamic colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.orangeAccent.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.orangeAccent, width: 1),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.warning_amber_rounded,
            color: Colors.orangeAccent,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              context.l10n.updateBetaBanner,
              style: TextStyle(
                color: colors.textSecondary as Color,
                fontSize: 13,
                height: 1.3,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
