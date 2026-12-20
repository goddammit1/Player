import 'dart:isolate';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../models/playlist.dart';
import 'playlist_share_codec.dart';
import 'playlist_share_limits.dart';
import 'share_server.dart';

/// Ошибка шаринга с текстом, который можно показать пользователю.
class PlaylistShareException implements Exception {
  const PlaylistShareException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Ссылка на опубликованный снимок и срок её жизни.
class SharedPlaylistLink {
  const SharedPlaylistLink({required this.url, this.expiresAt});

  final Uri url;

  /// `expires_at` сервера; null — старый сервер не прислал срок.
  final DateTime? expiresAt;
}

/// Короткие ссылки на плейлисты через собственный сервер `share-server/`.
///
/// Адрес сервера — `SHARE_BASE_URL` из `env.json` (`--dart-define-from-file`).
/// Пустой адрес — функция выключена, пункты меню скрыты ([isEnabled]).
class PlaylistShareService {
  PlaylistShareService({Dio? dio, String? baseUrl})
    : baseUrl = ShareServer.normalize(baseUrl ?? ShareServer.configuredBaseUrl),
      _dio = dio ?? _defaultDio();

  static PlaylistShareService _instance = PlaylistShareService();
  static PlaylistShareService get instance => _instance;

  @visibleForTesting
  static set instance(PlaylistShareService value) => _instance = value;

  /// Схема deep link (AndroidManifest.xml, страница `/p/:id` на сервере).
  static const String appScheme = 'playerapp';

  /// Лимит сервера на сжатое тело (`share-server/src/limits.ts`).
  static const int maxCompressedBytes = PlaylistShareLimits.maxCompressedBytes;

  /// Лимит сервера на JSON после распаковки.
  static const int maxJsonBytes = PlaylistShareLimits.maxJsonBytes;

  static const int maxTracks = PlaylistShareLimits.maxTracks;

  static final RegExp _idPattern = RegExp(r'^[0-9A-Za-z]{10}$');
  static final RegExp _idInText = RegExp(
    '(?:$appScheme://p/|/p/)([0-9A-Za-z]{10})(?![0-9A-Za-z])',
  );
  static final RegExp _externalHttpsPath = RegExp(r'^/p/([0-9A-Za-z]{10})$');
  static final RegExp _externalAppPath = RegExp(r'^/([0-9A-Za-z]{10})$');

  final String baseUrl;
  final Dio _dio;

  bool get isEnabled => baseUrl.isNotEmpty;

  /// Хост публичного share-сервера; null, если шаринг выключен.
  String? get baseHost {
    if (!isEnabled) return null;
    return Uri.tryParse(baseUrl)?.host.toLowerCase();
  }

  static Dio _defaultDio() => Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      sendTimeout: const Duration(seconds: 60),
      receiveTimeout: const Duration(seconds: 60),
      headers: const {'User-Agent': 'Player-Share'},
    ),
  );

  /// Загружает снимок плейлиста и возвращает ссылку и срок её жизни.
  Future<SharedPlaylistLink> upload(Playlist playlist) async {
    _ensureEnabled();
    if (playlist.tracks.isEmpty) {
      throw const PlaylistShareException(
        'Playlist is empty — nothing to share',
      );
    }
    if (playlist.tracks.length > maxTracks) {
      throw const PlaylistShareException(
        'Playlist has too many tracks to share (max $maxTracks)',
      );
    }
    // JSON + gzip большого плейлиста (до 3 000 треков) — сотни мс:
    // не в UI-изоляте, иначе замирает даже спиннер.
    final ShareEncoded encoded;
    try {
      encoded = await _encodeOffThread(playlist);
    } on FormatException catch (e) {
      throw PlaylistShareException(e.message);
    }
    final body = encoded.body;
    if (body.length > maxCompressedBytes) {
      throw const PlaylistShareException('Playlist is too large to share');
    }

    try {
      final res = await ShareServer.request(
        baseUrl,
        (origin) => _dio.post<Map<String, dynamic>>(
          '$origin/api/p',
          data: body,
          options: Options(
            contentType: 'application/gzip',
            headers: {Headers.contentLengthHeader: body.length},
          ),
        ),
      );
      final url = res.data?['url'];
      var parsed = url is String ? Uri.tryParse(url) : null;
      if (parsed != null && baseUrl == ShareServer.gateway) {
        // Even a direct Worker response must open in the app via App Links.
        final id =
            parseExternalId(parsed, expectedHost: baseHost) ??
            parseExternalId(
              parsed,
              expectedHost: Uri.parse(ShareServer.worker).host,
            );
        parsed = id == null ? null : Uri.parse('$baseUrl/p/$id');
      }
      if (parsed == null) {
        throw const PlaylistShareException(
          'Share server returned an invalid response',
        );
      }
      final expiresRaw = res.data?['expires_at'];
      return SharedPlaylistLink(
        url: parsed,
        expiresAt: expiresRaw is String ? DateTime.tryParse(expiresRaw) : null,
      );
    } on DioException catch (e) {
      throw _mapError(e);
    }
  }

  /// Скачивает снимок по id.
  Future<Playlist> fetch(String id) async {
    _ensureEnabled();
    try {
      final res = await ShareServer.request(
        baseUrl,
        (origin) => _dio.get<List<int>>(
          '$origin/api/p/$id',
          options: Options(responseType: ResponseType.bytes),
        ),
      );
      final data = res.data;
      if (data == null) {
        throw const PlaylistShareException(
          'Share server returned an empty response',
        );
      }
      return await _decodeOffThread(data);
    } on DioException catch (e) {
      throw _mapError(e);
    } on FormatException catch (e) {
      throw PlaylistShareException(e.message);
    }
  }

  /// [fetch] по ссылке: для подтверждения импорта («Import "X"?») до записи.
  Future<Playlist> fetchFromLink(String input) async {
    final id = parseId(input);
    if (id == null) {
      throw const PlaylistShareException('This is not a playlist link');
    }
    return fetch(id);
  }

  /// Есть ли в тексте ссылка на плейлист (не голый id): для подстановки из
  /// буфера обмена, где 10 букв подряд — скорее обычное слово.
  static bool containsShareLink(String text) => _idInText.hasMatch(text);

  /// id снимка из ссылки `https://<host>/p/<id>`, `playerapp://p/<id>`,
  /// голого id или текста, в котором есть такая ссылка. `null` — не найден.
  static String? parseId(String input) {
    final text = input.trim();
    if (_idPattern.hasMatch(text)) return text;
    return _idInText.firstMatch(text)?.group(1);
  }

  /// Строгий разбор внешнего deep link: ровно один 10-символьный id и
  /// канонический путь. `https://<baseHost>/p/<id>` или
  /// `playerapp://p/<id>`; `/p/`, короткий id и лишний сегмент отклоняются.
  /// Вставленный текст по-прежнему разбирает [parseId].
  static String? parseExternalId(Uri uri, {String? expectedHost}) {
    if (uri.userInfo.isNotEmpty) return null;
    final scheme = uri.scheme.toLowerCase();

    if (scheme == appScheme) {
      if (uri.host.toLowerCase() != 'p' || uri.hasPort) return null;
      return _externalAppPath.firstMatch(uri.path)?.group(1);
    }

    if (scheme == 'https') {
      if (uri.host.isEmpty) return null;
      if (uri.hasPort && uri.port != 443) return null;
      final host = uri.host.toLowerCase();
      if (expectedHost != null && host != expectedHost.toLowerCase()) {
        return null;
      }
      return _externalHttpsPath.firstMatch(uri.path)?.group(1);
    }

    return null;
  }

  /// Каноническая ссылка для уже проверенного id: её понимают и
  /// [parseExternalId], и `MainActivity`, и `parseId`.
  static String linkForId(String id) => '$appScheme://p/$id';

  void _ensureEnabled() {
    if (!isEnabled) {
      throw const PlaylistShareException('Sharing by link is not configured');
    }
  }

  PlaylistShareException _mapError(DioException e) {
    final status = e.response?.statusCode;
    switch (status) {
      case 404:
        return const PlaylistShareException(
          'Playlist not found — the link may be broken or expired',
        );
      case 413:
        return const PlaylistShareException('Playlist is too large to share');
      case 429:
        return const PlaylistShareException(
          'Too many shares — try again in a minute',
        );
      case 503:
        return const PlaylistShareException(
          'Share server is temporarily unavailable — try again later',
        );
    }
    if (status != null) {
      final body = e.response?.data;
      final message = body is Map ? body['error'] : null;
      return PlaylistShareException(
        message is String
            ? 'Share server error: $message'
            : 'Share server error ($status)',
      );
    }
    if (kDebugMode) debugPrint('[PlaylistShare] ${e.type}: ${e.message}');
    return const PlaylistShareException('Could not reach the share server');
  }

  // Статические: замыкание в методе экземпляра может захватить `this`
  // вместе с Dio, который нельзя передать в другой изолят.
  static Future<ShareEncoded> _encodeOffThread(Playlist playlist) =>
      Isolate.run(() => PlaylistShareCodec.encodeForUpload(playlist));

  static Future<Playlist> _decodeOffThread(List<int> bytes) =>
      Isolate.run(() => PlaylistShareCodec.decode(bytes));
}
