import 'dart:async';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../core/network/proxy_http_client.dart';
import '../core/network/proxy_settings.dart';
import '../core/youtube_cache.dart';
import '../models/track.dart';
import 'artwork_provider.dart';
import 'offline_audio_source.dart' as offline;
import 'playback_source.dart';
import 'soundcloud_parser.dart';
import 'source_exceptions.dart';
import 'track_source.dart';

class SoundCloudSource implements TrackSource {
  static const String _siteUrl = 'https://soundcloud.com';
  static const String _apiBase = 'https://api-v2.soundcloud.com';
  static const String _userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';

  final Dio _dio;

  SoundCloudSource({YoutubeCache? cache, Dio? dio})
    : cache = cache ?? YoutubeCache.instance,
      _dio = dio ?? _createDio();

  static Dio _createDio() => Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 20),
      followRedirects: true,
      headers: {
        'User-Agent': _userAgent,
        'Accept': '*/*',
        'Accept-Language': 'en-US,en;q=0.9,ru;q=0.8',
      },
      validateStatus: (code) => code != null && code < 500,
    ),
  );

  /// Session-scoped client_id cache + retry bookkeeping.
  String? _clientId;
  Future<String?>? _clientIdFuture;
  int _clientIdFailedAttempts = 0;
  static const int _maxClientIdAttempts = 3;

  @visibleForTesting
  void setClientIdForTesting(String? clientId) {
    _clientId = clientId;
    _clientIdFuture = clientId == null ? null : Future.value(clientId);
    _clientIdRetryAt = null;
    _clientIdFailedAttempts = 0;
  }

  /// После серии неудач не долбим SoundCloud на каждый поиск, но и не
  /// кэшируем отказ навсегда: через [clientIdRetryCooldown] попытка
  /// повторяется (например, после включения прокси).
  DateTime? _clientIdRetryAt;
  @visibleForTesting
  Duration clientIdRetryCooldown = const Duration(seconds: 30);

  /// Текущий прокси (SRC-03). Direct означает платформенное поведение.
  ProxySettings _proxy = const ProxySettings.direct();
  int _proxyGeneration = 0;

  /// Применяет настройки прокси к HTTP-клиенту источника без перезапуска.
  ///
  /// Адаптер пересоздаётся только при смене профиля или перезапуске
  /// локального SOCKS5 (после отката Save). Повторное открытие Network с
  /// тем же профилем сохраняет активные запросы.
  void setProxy(ProxySettings settings) {
    final generation = settings.type == ProxyType.socks5
        ? proxyTransportGeneration
        : 0;
    if (settings == _proxy && generation == _proxyGeneration) return;
    final changed = settings != _proxy;
    _proxy = settings;
    _proxyGeneration = generation;
    applyProxyToDio(_dio, settings);
    if (!changed) return;
    // Прежняя неудачная попытка получить client_id могла исчерпать лимит
    // попыток. С новым прокси поиск должен попробовать снова, не дожидаясь
    // перезапуска приложения.
    _clientId = null;
    _clientIdFuture = null;
    _clientIdRetryAt = null;
    _clientIdFailedAttempts = 0;
  }

  /// Защитный потолок числа JS-бандлов главной страницы SoundCloud,
  /// сканируемых в поисках client_id. Жёсткий лимит из 3 ломает источник:
  /// реальный токен жил в 11-м бандле, тогда как первые (tags.js, 59-*,
  /// 57-*) его не содержали. Значение 20 гарантированно покрывает все
  /// бандлы, которые отдаёт главная страница (сейчас их 11), и служит
  /// страховкой от неожиданного роста их числа.
  static const int _maxClientIdScripts = 20;

  /// Session-scoped cache of successfully resolved stream URLs.
  /// Key: `${track.id}|${mediaUri}` — one entry per play source, so a
  /// repeated `resolveStreamUrl` / `createPlaybackSource` for the same track
  /// does NOT re-run the transcode cascade (which may issue several HTTP
  /// requests). In-memory only: cleared on next source instance.
  final Map<String, String> _streamResolveCache = {};

  /// Дисковый кэш аудио (Фаза 3: внедряется через конструктор, а не
  /// статический [YoutubeCache.instance]).
  final YoutubeCache cache;

  @override
  String get id => 'soundcloud';

  @override
  String get displayName => 'SoundCloud';

  // ═══════════════════════════════════════════════════════════════════
  //  CLIENT_ID
  // ═══════════════════════════════════════════════════════════════════

  Future<String?> _ensureClientId() async {
    if (_clientId != null) return _clientId;

    final retryAt = _clientIdRetryAt;
    if (retryAt != null && DateTime.now().isBefore(retryAt)) {
      return null;
    }

    final future = _clientIdFuture ??= _fetchClientIdWithRetry();
    final result = await future;
    if (result == null) {
      _clientIdFuture = null;
      _clientIdRetryAt = DateTime.now().add(clientIdRetryCooldown);
    } else {
      _clientIdRetryAt = null;
    }
    return result;
  }

  Future<String?> _fetchClientIdWithRetry() async {
    _clientIdFailedAttempts = 0;
    while (_clientIdFailedAttempts < _maxClientIdAttempts) {
      final result = await _fetchClientId();
      if (result != null && result.isNotEmpty) {
        _clientIdFailedAttempts = 0;
        _clientId = result;
        return result;
      }
      _clientIdFailedAttempts++;
      if (_clientIdFailedAttempts >= _maxClientIdAttempts) break;
      await Future.delayed(
        Duration(milliseconds: 300 * _clientIdFailedAttempts),
      );
    }
    return null;
  }

  Future<String?> _fetchClientId() async {
    try {
      if (kDebugMode) {
        debugPrint(
          '[SoundCloud] Парсим главную страницу для поиска client_id...',
        );
      }
      final pageResp = await _dio.get<String>(
        _siteUrl,
        options: Options(responseType: ResponseType.plain),
      );
      final html = pageResp.data;
      if (html == null || html.isEmpty) return null;

      final scriptUrls = RegExp(
        r'<script[^>]+src="(https://[^"]+\.js)"',
        caseSensitive: false,
      ).allMatches(html).map((m) => m.group(1)!).toList();

      // Перебираем все скрипты до первого точного совпадения regexp
      // clientIdRe. Токен ищется по литералу `client_id:"..."` и НЕ
      // срабатывает на геттерах вида n(4).get("client_id"), поэтому простой
      // перебор подряд быстрее и надёжнее, чем гадание, в каком бандле он
      // лежит. _maxClientIdScripts — лишь защитный потолок сверху.
      final candidates = scriptUrls.take(_maxClientIdScripts).toList();
      for (final url in candidates.reversed) {
        if (_clientId != null) break;
        final id = await _extractClientIdFromScript(url);
        if (id != null) {
          _clientId = id;
          if (kDebugMode) {
            debugPrint(
              '[SoundCloud] Успешно извлечен client_id: ${id.substring(0, 6)}...',
            );
          }
          return id;
        }
      }

      if (kDebugMode) {
        debugPrint(
          '[SoundCloud] Ошибка: client_id не найден. '
          'Отсканировано скриптов: ${scriptUrls.length} '
          '(первых ${candidates.length} из них), токен не обнаружен.',
        );
      }
      return null;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[SoundCloud] Исключение при получении client_id: $e');
      }
      return null;
    }
  }

  Future<String?> _extractClientIdFromScript(String scriptUrl) async {
    try {
      final resp = await _dio.get<String>(
        scriptUrl,
        options: Options(responseType: ResponseType.plain),
      );
      final js = resp.data;
      if (js == null || js.isEmpty) return null;
      final m = SoundCloudParser.clientIdRe.firstMatch(js);
      return m?.group(1);
    } catch (_) {
      return null;
    }
  }

  void _invalidateClientId() {
    if (kDebugMode) debugPrint('[SoundCloud] Инвалидация client_id');
    _clientId = null;
    _clientIdFuture = null;
    _clientIdRetryAt = null;
    _clientIdFailedAttempts = 0;
  }

  // ═══════════════════════════════════════════════════════════════════
  //  ПОИСК
  // ═══════════════════════════════════════════════════════════════════

  @override
  Future<List<Track>> search(String query, {int limit = 20}) async {
    final q = query.trim();
    if (q.isEmpty) return const [];

    if (kDebugMode) debugPrint('[SoundCloud] Поиск: "$q" (limit: $limit)');

    try {
      final clientId = await _ensureClientId();
      if (clientId == null) {
        throw const SourceInitException('SoundCloud: client_id unavailable');
      }

      final resp = await _dio.get<dynamic>(
        '$_apiBase/search/tracks',
        queryParameters: {'q': q, 'client_id': clientId, 'limit': limit},
      );

      if (resp.statusCode == 401) {
        _invalidateClientId();
        final fresh = await _ensureClientId();
        if (fresh == null) {
          throw const SourceInitException(
            'SoundCloud: client_id unavailable after 401',
          );
        }
        // await обязателен: без него ошибка повторного запроса (например,
        // 503) вылетает из try/catch как голый DioException и теряет
        // HTTP-код в отметке источника.
        return await _searchWith(fresh, q, limit);
      }

      if (resp.statusCode != 200) {
        if (kDebugMode) {
          debugPrint('[SoundCloud] Поиск вернул HTTP ${resp.statusCode}');
        }
        throw SourceHttpException(resp.statusCode ?? 0, 'SoundCloud');
      }

      return parseTracks(resp.data, limit);
    } on SourceUnavailableException {
      rethrow;
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (status != null) {
        throw SourceHttpException(status, 'SoundCloud');
      }
      throw SourceUnavailableException(
        'SoundCloud: network error (${e.type.name})',
        cause: e,
      );
    } on SocketException catch (e) {
      throw SourceUnavailableException('SoundCloud: network error', cause: e);
    } on TimeoutException catch (e) {
      throw SourceUnavailableException(
        'SoundCloud: request timed out',
        cause: e,
      );
    }
  }

  Future<List<Track>> _searchWith(String clientId, String q, int limit) async {
    final resp = await _dio.get<dynamic>(
      '$_apiBase/search/tracks',
      queryParameters: {'q': q, 'client_id': clientId, 'limit': limit},
    );
    if (resp.statusCode != 200) {
      throw SourceHttpException(resp.statusCode ?? 0, 'SoundCloud');
    }
    return parseTracks(resp.data, limit);
  }

  Map<String, dynamic>? _asMap(Object? data) => SoundCloudParser.asMap(data);

  List<Track> parseTracks(Object? data, int limit) =>
      SoundCloudParser.parseTracks(id, data, limit);

  String? _bestArtwork(Map item) => SoundCloudParser.bestArtwork(item);

  // ═══════════════════════════════════════════════════════════════════
  //  ОБОГАЩЕНИЕ ОБЛОЖКАМИ
  // ═══════════════════════════════════════════════════════════════════

  void enrichArtworksInBackground(
    List<Track> tracks,
    void Function(List<Track> updated) onUpdate, {
    bool Function()? isCancelled,
  }) {
    final mutable = List<Track>.of(tracks);
    unawaited(_enrichArtworks(mutable, onUpdate, isCancelled));
  }

  /// Приоритетный индекс: треки переставляются так, чтобы первые N
  /// (видимая область экрана) обрабатывались раньше остальных.
  static const int _visibleCount = 8;

  List<int> _priorityIndices(int total) {
    final indices = <int>[];
    for (var i = 0; i < total && i < _visibleCount; i++) {
      indices.add(i);
    }
    for (var i = _visibleCount; i < total; i++) {
      indices.add(i);
    }
    return indices;
  }

  Future<void> _enrichArtworks(
    List<Track> tracks,
    void Function(List<Track> updated) onUpdate, [
    bool Function()? isCancelled,
  ]) async {
    const concurrency = 6;
    final order = _priorityIndices(tracks.length);
    var pos = 0;

    Timer? notifyTimer;
    void scheduleNotify() {
      notifyTimer?.cancel();
      notifyTimer = Timer(const Duration(milliseconds: 50), () {
        onUpdate(List<Track>.of(tracks));
      });
    }

    Future<void> worker() async {
      while (true) {
        // Поиск сменился — не занимаем общую очередь ArtworkProvider
        // обложками выдачи, которую уже никто не увидит.
        if (isCancelled?.call() ?? false) return;
        final i = pos++;
        if (i >= order.length) return;
        final idx = order[i];
        final t = tracks[idx];
        if (t.artworkUrl != null && t.artworkUrl!.isNotEmpty) continue;
        try {
          final url = await ArtworkProvider.instance
              .findArtwork(t.artist, t.title)
              .timeout(ArtworkProvider.enrichLookupTimeout);
          if (url != null && url.isNotEmpty) {
            tracks[idx] = t.copyWith(artworkUrl: url);
            scheduleNotify();
            // Прекэшируем миниатюру, чтобы к моменту перерисовки UI
            // она уже была в дисковом кэше CachedNetworkImage.
            unawaited(_precacheThumb(url));
          }
        } on TimeoutException {
          // Таймаут при поиске обложки — пропускаем трек
        } catch (_) {
          // Прочие ошибки поиска обложки игнорируем
        }
      }
    }

    await Future.wait(List.generate(concurrency, (_) => worker()));
    notifyTimer?.cancel();
    onUpdate(List<Track>.of(tracks));
  }

  /// Фоновый прекэш уменьшенной обложки в CachedNetworkImage,
  /// чтобы UI показал картинку мгновенно, без второго сетевого круга.
  static final Set<String> _precachedUrls = {};
  static Future<void> _precacheThumb(String url) async {
    if (_precachedUrls.contains(url)) return;
    _precachedUrls.add(url);
    try {
      final provider = CachedNetworkImageProvider(url);
      final config = ImageConfiguration(size: const Size(200, 200));
      final stream = provider.resolve(config);
      final completer = Completer<void>();
      late ImageStreamListener listener;
      listener = ImageStreamListener(
        (info, _) {
          info.image.dispose();
          if (!completer.isCompleted) completer.complete();
        },
        onError: (e, stack) {
          if (!completer.isCompleted) completer.complete();
        },
      );
      stream.addListener(listener);
      try {
        await completer.future;
      } finally {
        stream.removeListener(listener);
      }
    } catch (_) {}
  }

  // ═══════════════════════════════════════════════════════════════════
  //  СТРИМ И РЕЗОЛВ ТРАНСКОДИНГОВ
  // ═══════════════════════════════════════════════════════════════════

  Future<String> _resolveTranscodingUrl(
    String transcodingUrl, {
    String? trackAuthorization,
  }) async {
    final clientId = await _ensureClientId();
    if (clientId == null) {
      throw StateError('SoundCloud: нет client_id для резолва стрима');
    }

    final queryParams = <String, dynamic>{
      'client_id': clientId,
      if (trackAuthorization != null && trackAuthorization.isNotEmpty)
        'track_authorization': trackAuthorization,
    };

    Future<Response<dynamic>> hit(String cid) => _dio.get<dynamic>(
      transcodingUrl,
      queryParameters: {...queryParams, 'client_id': cid},
    );

    var resp = await hit(clientId);
    if (resp.statusCode == 401) {
      if (kDebugMode) {
        debugPrint(
          '[SoundCloud] Токен протух (401), инвалидируем client_id...',
        );
      }
      _invalidateClientId();
      final fresh = await _ensureClientId();
      if (fresh != null) resp = await hit(fresh);
    }

    if (resp.statusCode != 200) {
      if (kDebugMode) {
        debugPrint(
          '[SoundCloud] ОШИБКА РЕЗОЛВА: HTTP ${resp.statusCode} от $transcodingUrl. Ответ: ${resp.data}',
        );
      }
      throw StateError('HTTP ${resp.statusCode}');
    }

    final map = _asMap(resp.data);
    final url = map?['url'] as String?;
    if (url == null || url.isEmpty) {
      throw StateError('В ответе нет параметра url');
    }
    return url;
  }

  @override
  Future<String> resolveStreamUrl(Track track) async {
    if (kDebugMode) {
      debugPrint(
        '[SoundCloud] Резолв стрима для "${track.artist} - ${track.title}" (ID: ${track.id})',
      );
    }

    final rawTranscodings = track.extra['transcodings'] as List?;
    var trackAuth = track.extra['trackAuthorization'] as String?;

    List<Map<String, dynamic>> transcodings = [];

    if (rawTranscodings != null && rawTranscodings.isNotEmpty) {
      for (final t in rawTranscodings) {
        if (t is Map<String, dynamic>) {
          transcodings.add(t);
        } else if (t is Map) {
          transcodings.add(Map<String, dynamic>.from(t));
        }
      }
    }

    // Исключаем зашифрованные потоки
    transcodings.removeWhere((t) {
      final format = t['format'];
      final protocol =
          (format is Map ? format['protocol'] as String? : '') ?? '';
      return protocol.contains('encrypted');
    });

    // Wave 2: если в extra уже есть транскодинги, пробуем кэш успешного
    // резолва ПО КЛЮЧУ {trackId, mediaUri} — повторный play/bitrate для
    // того же трека и того же источника не запускает каскад заново.
    if (transcodings.isNotEmpty) {
      for (final t in transcodings) {
        final tUrl = t['url'] as String?;
        if (tUrl == null || tUrl.isEmpty) continue;
        final cacheKey = _streamResolveCacheKey(track.id, tUrl);
        final cached = _streamResolveCache[cacheKey];
        if (cached != null && cached.isNotEmpty) {
          if (kDebugMode) {
            debugPrint(
              '[SoundCloud] Успешный резолв взят из кэша (${cacheKey.substring(0, cacheKey.length > 60 ? 60 : cacheKey.length)}...)',
            );
          }
          return cached;
        }
      }
    }

    if (transcodings.isEmpty) {
      if (kDebugMode) {
        debugPrint(
          '[SoundCloud] Незашифрованные транскодинги отсутствуют в extra. Запрашиваем через API...',
        );
      }
      final resolvedData = await _fetchTranscodingsForTrack(track);
      if (resolvedData != null) {
        transcodings = resolvedData.transcodings;
        trackAuth ??= resolvedData.trackAuthorization;
      }
    }

    if (transcodings.isEmpty) {
      throw StateError(
        'SoundCloud: Для трека "${track.artist} - ${track.title}" нет доступных незашифрованных потоков.',
      );
    }

    var attempt = await _tryTranscodings(track, transcodings, trackAuth);
    if (attempt.url != null) return attempt.url!;

    // Снимок мог быть опубликован без временного trackAuthorization:
    // получаем свежие транскодинги и токен у SoundCloud и пробуем ещё раз.
    final fresh = await _fetchTranscodingsForTrack(track);
    if (fresh != null && fresh.transcodings.isNotEmpty) {
      attempt = await _tryTranscodings(
        track,
        fresh.transcodings,
        fresh.trackAuthorization ?? trackAuth,
      );
      if (attempt.url != null) return attempt.url!;
    }

    throw StateError(
      'SoundCloud: Ни один открытый транскодинг не сработал для "${track.artist} - ${track.title}". Ошибка: ${attempt.error}',
    );
  }

  Future<({String? url, Object? error})> _tryTranscodings(
    Track track,
    List<Map<String, dynamic>> transcodings,
    String? trackAuth,
  ) async {
    // Сначала MP3 (progressive), затем стандартный HLS.
    transcodings.sort((a, b) {
      final protoA = (a['format'] is Map ? a['format']['protocol'] : '') ?? '';
      final protoB = (b['format'] is Map ? b['format']['protocol'] : '') ?? '';
      if (protoA == 'progressive' && protoB != 'progressive') return -1;
      if (protoA != 'progressive' && protoB == 'progressive') return 1;
      return 0;
    });
    Object? lastError;
    for (final t in transcodings) {
      final tUrl = t['url'] as String?;
      final protocol = (t['format'] is Map
          ? t['format']['protocol']
          : 'unknown');
      if (tUrl == null || tUrl.isEmpty) continue;

      if (kDebugMode) {
        debugPrint('[SoundCloud] Пробуем транскодинг ($protocol): $tUrl');
      }

      try {
        final cdnUrl = await _resolveTranscodingUrl(
          tUrl,
          trackAuthorization: trackAuth,
        );
        if (kDebugMode) {
          debugPrint(
            '[SoundCloud] УСПЕХ! Получен CDN URL: ${cdnUrl.substring(0, cdnUrl.length > 60 ? 60 : cdnUrl.length)}...',
          );
        }
        // Wave 2: кэшируем успешный резолв по {trackId, mediaUri}.
        _streamResolveCache[_streamResolveCacheKey(track.id, tUrl)] = cdnUrl;
        return (url: cdnUrl, error: null);
      } catch (e) {
        lastError = e;
        if (kDebugMode) {
          debugPrint(
            '[SoundCloud] Транскодинг $protocol не сработал ($e). Пробуем следующий...',
          );
        }
      }
    }
    return (url: null, error: lastError);
  }

  String _streamResolveCacheKey(String trackId, String mediaUri) =>
      '$trackId|$mediaUri';

  /// Восстанавливает «родную» обложку трека из SoundCloud по ID.
  ///
  /// Нужно для треков, чей artworkUrl был стёрт очисткой кэша обложек
  /// (старые версии), а Genius/iTunes такую обложку не знают. GET
  /// /tracks/{id} отдаёт полный объект трека, включая artwork_url.
  @override
  Future<String?> resolveArtwork(Track track) async {
    var clientId = await _ensureClientId();
    if (clientId == null) return null;

    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final resp = await _dio.get<dynamic>(
          '$_apiBase/tracks/${track.id}',
          queryParameters: {'client_id': clientId},
        );

        if (resp.statusCode == 401) {
          _invalidateClientId();
          final fresh = await _ensureClientId();
          if (fresh == null || fresh == clientId) return null;
          clientId = fresh;
          continue;
        }
        if (resp.statusCode != 200) return null;

        final map = _asMap(resp.data);
        return map == null ? null : _bestArtwork(map);
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  Future<_TrackResolvedData?> _fetchTranscodingsForTrack(Track track) async {
    final clientId = await _ensureClientId();
    if (clientId == null) return null;

    try {
      if (kDebugMode) {
        debugPrint('[SoundCloud] GET $_apiBase/tracks/${track.id}');
      }
      final resp = await _dio.get<dynamic>(
        '$_apiBase/tracks/${track.id}',
        queryParameters: {'client_id': clientId},
      );

      if (resp.statusCode == 200) {
        final map = _asMap(resp.data);
        if (map != null) {
          final media = map['media'];
          final rawTranscodings = media is Map ? media['transcodings'] : null;
          final trackAuth = map['track_authorization'] as String?;

          if (rawTranscodings is List && rawTranscodings.isNotEmpty) {
            final transcodings = <Map<String, dynamic>>[];
            for (final t in rawTranscodings) {
              if (t is Map) {
                final format = t['format'];
                final protocol =
                    (format is Map ? format['protocol'] as String? : '') ?? '';
                if (!protocol.contains('encrypted')) {
                  transcodings.add(Map<String, dynamic>.from(t));
                }
              }
            }
            return _TrackResolvedData(
              transcodings: transcodings,
              trackAuthorization: trackAuth,
            );
          }
        }
      }
    } catch (e) {
      if (kDebugMode) debugPrint('[SoundCloud] Ошибка запроса трека по ID: $e');
    }

    return _reResolveTranscodingsBySearch(track);
  }

  Future<_TrackResolvedData?> _reResolveTranscodingsBySearch(
    Track track,
  ) async {
    final query = '${track.artist} ${track.title}'.trim();
    if (query.isEmpty) return null;

    try {
      final clientId = await _ensureClientId();
      if (clientId == null) return null;

      final resp = await _dio.get<dynamic>(
        '$_apiBase/search/tracks',
        queryParameters: {'q': query, 'client_id': clientId, 'limit': 10},
      );

      if (resp.statusCode != 200) return null;
      final map = _asMap(resp.data);
      if (map == null) return null;

      final collection = (map['collection'] as List?) ?? const [];
      for (final item in collection) {
        if (item is! Map) continue;
        final media = item['media'];
        final rawTranscodings = media is Map ? media['transcodings'] : null;
        if (rawTranscodings is! List || rawTranscodings.isEmpty) continue;

        final itemId = item['id']?.toString();
        final itemTitle = (item['title'] as String? ?? '').toLowerCase().trim();
        final wantTitle = track.title.toLowerCase().trim();

        if (itemId == track.id || itemTitle == wantTitle) {
          final transcodings = <Map<String, dynamic>>[];
          for (final t in rawTranscodings) {
            if (t is Map) {
              final format = t['format'];
              final protocol =
                  (format is Map ? format['protocol'] as String? : '') ?? '';
              if (!protocol.contains('encrypted')) {
                transcodings.add(Map<String, dynamic>.from(t));
              }
            }
          }
          final trackAuth = item['track_authorization'] as String?;
          return _TrackResolvedData(
            transcodings: transcodings,
            trackAuthorization: trackAuth,
          );
        }
      }
    } catch (e) {
      if (kDebugMode) debugPrint('[SoundCloud] Ошибка повторного поиска: $e');
    }
    return null;
  }

  @override
  Future<PlaybackSource> createPlaybackSource(Track track) async {
    if (kDebugMode) {
      debugPrint(
        '[SoundCloud] === Запуск воспроизведения: "${track.artist} - ${track.title}" ===',
      );
    }

    final offlineSource = await offline.createOfflinePlaybackSource(
      track,
      cache: cache,
    );
    if (offlineSource != null) {
      return offlineSource;
    }

    try {
      final directUrl = await resolveStreamUrl(track);
      final isHls = directUrl.contains('.m3u8') || directUrl.contains('/hls');

      // ИСПРАВЛЕНИЕ: Передаем 'Accept-Encoding': 'identity', чтобы исключить ZipException в ExoPlayer
      final headers = const {
        'User-Agent': _userAgent,
        'Referer': 'https://soundcloud.com/',
        'Accept-Encoding': 'identity',
      };

      if (isHls) {
        if (kDebugMode) {
          debugPrint('[SoundCloud] HLS-поток');
        }
        return Hls(Uri.parse(directUrl), headers: headers);
      }

      if (kDebugMode) {
        debugPrint('[SoundCloud] MP3-поток с записью в кэш');
      }

      final cacheFile = await cache.fileForTrack(track, extension: 'mp3');

      return RemoteStream(
        Uri.parse(directUrl),
        headers: headers,
        cachePath: cacheFile.path,
      );
    } catch (e, st) {
      if (kDebugMode) {
        debugPrint('[SoundCloud] Ошибка в createPlaybackSource: $e');
        debugPrint('$st');
      }
      rethrow;
    }
  }

  static const int _defaultProgressiveKbps = 128;

  @override
  Future<int?> resolveBitrate(Track track) async {
    final dur = track.duration;
    if (dur == null || dur.inSeconds <= 0) {
      return track.qualityScore ?? _defaultProgressiveKbps;
    }

    try {
      final url = await resolveStreamUrl(track);
      final resp = await _dio.get<ResponseBody>(
        url,
        options: Options(
          headers: {'Range': 'bytes=0-0'},
          responseType: ResponseType.stream,
          validateStatus: (code) => code != null && code < 500,
        ),
      );

      int? bytes;

      final contentRange = resp.headers.value('content-range');
      if (contentRange != null) {
        final slash = contentRange.lastIndexOf('/');
        if (slash != -1) {
          bytes = int.tryParse(contentRange.substring(slash + 1).trim());
        }
      }

      if ((bytes == null || bytes <= 0) && resp.statusCode == 200) {
        final lenStr = resp.headers.value('content-length');
        final len = lenStr != null ? int.tryParse(lenStr) : null;
        if (len != null && len > 1) bytes = len;
      }

      final body = resp.data;
      if (body != null) {
        unawaited(body.stream.listen(null, cancelOnError: true).cancel());
      }

      if (bytes == null || bytes <= 0) {
        return track.qualityScore ?? _defaultProgressiveKbps;
      }

      final kbps = (bytes * 8) / dur.inSeconds / 1000;
      return kbps.round();
    } catch (e) {
      return track.qualityScore ?? _defaultProgressiveKbps;
    }
  }

  @override
  void cancelPendingPlayback() {}

  @override
  Future<void> prefetch(Track track) async {
    await _ensureClientId();
    try {
      await resolveStreamUrl(track);
    } catch (_) {}
  }

  @override
  Future<void> dispose() async {
    _dio.close(force: true);
  }
}

class _TrackResolvedData {
  final List<Map<String, dynamic>> transcodings;
  final String? trackAuthorization;

  _TrackResolvedData({required this.transcodings, this.trackAuthorization});
}
