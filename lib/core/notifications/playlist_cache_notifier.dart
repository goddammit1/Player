import 'dart:async';
import 'dart:io';
import 'dart:ui' show Locale;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../../l10n/app_localizations.dart';
import '../playlist_cache_service.dart';
import '../providers/locale_provider.dart';

abstract interface class PlaylistCacheNotifier {
  Future<void> init({VoidCallback? onCancel});
  Future<void> showProgress(
    PlaylistCacheProgress progress,
    String playlistName,
  );
  Future<void> showResult(PlaylistCacheResult result, String playlistName);
  void attachCancelAction(VoidCallback onCancel);
}

class NoopPlaylistCacheNotifier implements PlaylistCacheNotifier {
  const NoopPlaylistCacheNotifier();

  @override
  Future<void> init({VoidCallback? onCancel}) async {}

  @override
  Future<void> showProgress(
    PlaylistCacheProgress progress,
    String playlistName,
  ) async {}

  @override
  Future<void> showResult(
    PlaylistCacheResult result,
    String playlistName,
  ) async {}

  @override
  void attachCancelAction(VoidCallback onCancel) {}
}

class AndroidPlaylistCacheNotifier implements PlaylistCacheNotifier {
  AndroidPlaylistCacheNotifier({FlutterLocalNotificationsPlugin? plugin})
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  static const int notificationId = 4201;
  static const String cancelActionId = 'cancel_cache';
  final FlutterLocalNotificationsPlugin _plugin;
  DateTime? _lastUpdate;
  VoidCallback? _onCancel;

  Future<AppLocalizations> _strings() async {
    final language = await AppLanguageNotifier.loadStored();
    final locale = language.locale ?? PlatformDispatcher.instance.locale;
    final supported = locale.languageCode == 'ru'
        ? const Locale('ru')
        : const Locale('en');
    return lookupAppLocalizations(supported);
  }

  @override
  Future<void> init({VoidCallback? onCancel}) async {
    _onCancel = onCancel;
    if (!Platform.isAndroid) return;
    const settings = AndroidInitializationSettings('@mipmap/ic_launcher');
    await _plugin.initialize(
      const InitializationSettings(android: settings),
      onDidReceiveNotificationResponse: (response) {
        if (response.actionId == cancelActionId) _onCancel?.call();
      },
    );
    final l10n = await _strings();
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    await android?.createNotificationChannel(
      AndroidNotificationChannel(
        'playlist_cache',
        l10n.cacheChannelName,
        description: l10n.cacheChannelDescription,
        importance: Importance.low,
        playSound: false,
      ),
    );
  }

  @override
  void attachCancelAction(VoidCallback onCancel) => _onCancel = onCancel;

  @override
  Future<void> showProgress(
    PlaylistCacheProgress progress,
    String playlistName,
  ) async {
    if (!Platform.isAndroid) return;
    final now = DateTime.now();
    if (_lastUpdate != null &&
        now.difference(_lastUpdate!) < const Duration(milliseconds: 500)) {
      return;
    }
    _lastUpdate = now;
    final l10n = await _strings();
    final details = AndroidNotificationDetails(
      'playlist_cache',
      l10n.cacheChannelName,
      channelDescription: l10n.cacheChannelDescription,
      importance: Importance.low,
      priority: Priority.low,
      ongoing: true,
      autoCancel: false,
      onlyAlertOnce: true,
      showProgress: true,
      maxProgress: progress.total,
      progress: progress.completed,
      actions: [AndroidNotificationAction(cancelActionId, l10n.cancel)],
    );
    await _plugin.show(
      notificationId,
      l10n.cacheNotificationTitle(playlistName),
      l10n.cacheNotificationProgress(
        progress.completed,
        progress.total,
        progress.currentTitle,
      ),
      NotificationDetails(android: details),
    );
  }

  @override
  Future<void> showResult(
    PlaylistCacheResult result,
    String playlistName,
  ) async {
    if (!Platform.isAndroid) return;
    final l10n = await _strings();
    final status = result.cancelled
        ? l10n.cacheNotificationCancelled
        : result.failed == 0
        ? l10n.cacheNotificationDone
        : l10n.cacheNotificationErrors;
    final body = result.failed > 0
        ? l10n.cacheNotificationBodyWithErrors(
            result.downloaded,
            result.skippedCached,
            result.failed,
          )
        : l10n.cacheNotificationBody(result.downloaded, result.skippedCached);
    await _plugin.show(
      notificationId,
      status,
      body,
      NotificationDetails(
        android: AndroidNotificationDetails(
          'playlist_cache',
          l10n.cacheChannelName,
          channelDescription: l10n.cacheChannelDescription,
          importance: Importance.low,
          priority: Priority.low,
          onlyAlertOnce: true,
        ),
      ),
    );
  }
}

PlaylistCacheNotifier createPlaylistCacheNotifier() => Platform.isAndroid
    ? AndroidPlaylistCacheNotifier()
    : const NoopPlaylistCacheNotifier();
