import '../../l10n/app_localizations.dart';

/// Переводит известные тексты ошибок нижних слоёв в локализованные.
///
/// Сами слои данных (обновления, бэкап, публикация ссылок, сеть) остаются
/// платформенно-независимыми и не знают о Flutter. Неизвестный текст
/// возвращается как есть: это диагностика, а не выдуманное сообщение.
String localizeKnownError(AppLocalizations l10n, Object? error) {
  final raw = error?.toString().trim() ?? '';
  if (raw.isEmpty) return raw;
  return localizeKnownErrorOrNull(l10n, error) ?? raw;
}

/// Возвращает перевод только для распознанного текста; `null` означает, что
/// ошибка неизвестна и вызывающий код должен показать свой fallback.
/// Снятие служебного префикса (`Bad state:`, `FormatException:`) или совпадение
/// английского перевода с исходной строкой не означает, что ошибка осталась
/// нераспознанной.
String? localizeKnownErrorOrNull(AppLocalizations l10n, Object? error) {
  final raw = error?.toString().trim() ?? '';
  if (raw.isEmpty) return null;
  return _localizeKnownError(l10n, raw);
}

String? _localizeKnownError(AppLocalizations l10n, String raw) {
  var text = raw;
  for (final prefix in const [
    'Exception: ',
    'FormatException: ',
    'Bad state: ',
    'CacheActionException: ',
    'NetworkProxyException: ',
  ]) {
    if (text.startsWith(prefix)) {
      text = text.substring(prefix.length);
      break;
    }
  }

  // Прокси-репозиторий добавляет контекст действия к исходной причине.
  // Показываем локализованное действие, а не английский префикс.
  for (final prefix in const [
    'Could not save proxy settings: ',
    'Could not reset proxy settings: ',
  ]) {
    if (text.startsWith(prefix)) {
      return text.startsWith('Could not save proxy settings: ')
          ? l10n.networkCouldNotSave
          : l10n.networkCouldNotReset;
    }
  }
  if (text.startsWith('Could not start proxy: ')) {
    return l10n.errorProxyStart;
  }
  if (text.startsWith('Could not unpack the update:')) {
    return l10n.errorUpdateUnpack;
  }

  // Нижние слои используют длинное тире, а каталог сообщений — дефис.
  // Сравниваем нормализованный текст, но неизвестную диагностику
  // возвращаем без изменений.
  final normalized = text.replaceAll('\u2014', '-').replaceAll('\u2013', '-');

  final exact = switch (normalized) {
    'Not a valid JSON file' => l10n.errorNotValidJson,
    'Unexpected JSON structure' => l10n.errorUnexpectedJson,
    'This file is not a playlist backup' => l10n.errorNotPlaylistBackup,
    'No playlists found in file' => l10n.errorNoPlaylistsInFile,
    'Not a full backup file' => l10n.errorNotFullBackup,
    'Playlist is empty - nothing to share' => l10n.errorShareEmpty,
    'Playlist is too large to share' => l10n.errorShareTooLarge,
    'Share server returned an invalid response' =>
      l10n.errorShareInvalidResponse,
    'Share server returned an empty response' => l10n.errorShareEmptyResponse,
    'This is not a playlist link' => l10n.errorShareNotLink,
    'Sharing by link is not configured' => l10n.errorShareNotConfigured,
    'Playlist not found - the link may be broken or expired' =>
      l10n.errorShareNotFound,
    'Too many shares - try again in a minute' => l10n.errorShareRateLimited,
    'Share server is temporarily unavailable - try again later' =>
      l10n.errorShareUnavailable,
    'Could not reach the share server' => l10n.errorShareReach,
    'GitHub returned no published releases.' => l10n.errorUpdateNoReleases,
    'The newest GitHub release has no version tag.' => l10n.errorUpdateNoTag,
    'version.json has no version.' => l10n.errorUpdateManifestNoVersion,
    'The downloaded update package is empty.' => l10n.errorUpdateEmptyPackage,
    'In-app installation is available only on Android and Windows.' =>
      l10n.errorUpdateUnsupported,
    'In-app installation is available only on Android.' =>
      l10n.errorUpdateUnsupported,
    'Could not read network settings' => l10n.errorProxyRead,
    'Stored proxy password is unavailable' =>
      l10n.errorProxyPasswordUnavailable,
    'Proxy password is missing; enter it again' =>
      l10n.errorProxyPasswordMissing,
    'Saved password belongs to another proxy; enter it again' =>
      l10n.errorProxyPasswordOther,
    'SOCKS5 password cannot be empty; enter it again' =>
      l10n.errorProxySocks5Password,
    'NetworkProxySaveFailed' => l10n.networkCouldNotSave,
    'NetworkProxyResetFailed' => l10n.networkCouldNotReset,
    'NetworkProxyLoadFailed' => l10n.networkCouldNotLoad,
    'DirectPasswordKept' => l10n.directPasswordKeptNotice,
    'Could not start the proxy; using Direct' => l10n.errorProxyStart,
    "Couldn't remove the track (is it playing?)" => l10n.downloadsFailedRemove,
    'Soulseek cache is unavailable' => l10n.downloadsFailedClear,
    'Peer offline' => l10n.peerOffline,
    'Peer unreachable' => l10n.peerUnreachable,
    'Disconnected: this account signed in from another device' =>
      l10n.errorSoulseekKicked,
    _ => null,
  };
  if (exact != null) return exact;

  final missingExe = RegExp(
    r'^The update package does not contain (\S+?)\.$',
  ).firstMatch(text);
  if (missingExe != null) {
    return l10n.errorUpdateMissingExe(missingExe.group(1)!);
  }

  final noValid = RegExp(
    r'^No valid playlists in file \((\d+) skipped\)$',
  ).firstMatch(text);
  if (noValid != null) {
    return l10n.errorNoValidPlaylists(int.parse(noValid.group(1)!));
  }

  final backupVersion = RegExp(
    r'^Unsupported backup version: (.+) \(max supported: (\d+)\)$',
  ).firstMatch(text);
  if (backupVersion != null) {
    return l10n.errorUnsupportedBackupVersion(
      backupVersion.group(1)!,
      int.parse(backupVersion.group(2)!),
    );
  }

  final shareTooMany = RegExp(
    r'^Playlist has too many tracks to share \(max (\d+)\)$',
  ).firstMatch(text);
  if (shareTooMany != null) {
    return l10n.errorShareTooMany(int.parse(shareTooMany.group(1)!));
  }

  final shareServer = RegExp(
    r'^Share server error \((\d+)\)$',
  ).firstMatch(text);
  if (shareServer != null) {
    return l10n.errorShareServerStatus(shareServer.group(1)!);
  }

  final githubHttp = RegExp(r'^GitHub returned HTTP (\d+)\.$').firstMatch(text);
  if (githubHttp != null) return l10n.errorUpdateHttp(githubHttp.group(1)!);

  final manifestHttp = RegExp(
    r'^version\.json returned HTTP (\d+)\.$',
  ).firstMatch(text);
  if (manifestHttp != null) {
    return l10n.errorUpdateManifestHttp(manifestHttp.group(1)!);
  }

  final schema = RegExp(
    r'^Unsupported version\.json schema (.+)\.$',
  ).firstMatch(text);
  if (schema != null) return l10n.errorUpdateSchema(schema.group(1)!);

  final missingAsset = RegExp(
    r'^(?:The newest GitHub release|version\.json) does not contain (\S+?)\.?(?: .*)?$',
  ).firstMatch(text);
  if (missingAsset != null) {
    return l10n.errorUpdateNoAsset(missingAsset.group(1)!);
  }

  final noResponse = RegExp(r'^(.*): no response in (\d+) s$').firstMatch(text);
  if (noResponse != null) {
    return l10n.errorSearchNoResponse(
      noResponse.group(1)!,
      int.parse(noResponse.group(2)!),
    );
  }

  final sourceHttp = RegExp(r'^(.*): HTTP (\d+)$').firstMatch(text);
  if (sourceHttp != null) {
    return l10n.sourceHttpCode(sourceHttp.group(2)!);
  }

  final soulseek = RegExp(
    r'^SoulseekException\(([^)]+)\): (.*?)(?: \(retryable: (?:true|false)\))?$',
  ).firstMatch(text);
  if (soulseek != null) {
    return switch (soulseek.group(1)) {
      'NOT_CONNECTED' => l10n.soulseekOffline,
      'CONNECT_FAILED' ||
      'SERVICE_BIND_TIMEOUT' ||
      'SERVICE_UNAVAILABLE' => l10n.soulseekConnectFailedDefault,
      _ => l10n.unknownError,
    };
  }

  final soulseekRemove = RegExp(
    r"^Couldn't remove \d+ Soulseek file\(s\)$",
  ).firstMatch(text);
  if (soulseekRemove != null) return l10n.downloadsFailedClear;

  return null;
}
