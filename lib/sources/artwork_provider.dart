import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../core/database/app_database.dart';
import '../core/network/proxy_http_client.dart';
import '../core/network/proxy_settings.dart';
import '../core/network/share_gateway_fallback.dart';
import 'artwork_title_utils.dart';

class ArtworkProvider {
  ArtworkProvider._();
  static final ArtworkProvider instance = ArtworkProvider._();

  static const String _geniusToken = String.fromEnvironment(
    'GENIUS_TOKEN',
    defaultValue: '',
  );

  /// Адрес `share-server`; при непустом значении поиск Genius идёт через
  /// Worker (`/api/genius/search`), а клиентский токен не нужен.
  static const String _configuredShareBaseUrl = String.fromEnvironment(
    'SHARE_BASE_URL',
    defaultValue: '',
  );

  /// Подмена адреса Worker в тестах.
  @visibleForTesting
  String? shareBaseUrlOverride;

  String get _shareBaseUrl {
    final value = shareBaseUrlOverride ?? _configuredShareBaseUrl;
    return value.replaceAll(RegExp(r'/+$'), '');
  }

  static const String _prefsPrefixBase = 'artwork_v3';

  late final String _prefsPrefix =
      '${_prefsPrefixBase}_${_geniusToken.isEmpty ? 'noauth' : 'auth'}:';

  /// Убирает серийные пробелы — для [_key] (нормализация artist|title).
  static final _reSpaces = RegExp(r'\s+');

  Dio? _dioOverride;

  Dio get _dio => _dioOverride ?? _defaultDio;

  static final Dio _defaultDio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 3),
      receiveTimeout: const Duration(seconds: 3),
      validateStatus: (_) => true,
    ),
  );

  /// Текущий профиль и версия локального SOCKS5-транспорта, для которой
  /// построен адаптер.
  ProxySettings _proxy = const ProxySettings.direct();
  int _proxyGeneration = 0;

  /// Применяет настройки прокси к общему клиенту обложек.
  void setProxy(ProxySettings settings) {
    final generation = settings.type == ProxyType.socks5
        ? proxyTransportGeneration
        : 0;
    if (settings == _proxy && generation == _proxyGeneration) return;
    _proxy = settings;
    _proxyGeneration = generation;
    applyProxyToDio(_defaultDio, settings);
  }

  /// Подмена HTTP-клиента в тестах (маршрут Worker).
  @visibleForTesting
  set dioForTesting(Dio? dio) => _dioOverride = dio;

  /// TTL найденных URL обложек. Пока запись свежая — [findArtwork] отдаёт её
  /// из кэша (память/SQLite) без единого запроса в сеть. После истечения URL
  /// считается устаревшим, и следующий вызов [findArtwork] лениво перезапросит
  /// Genius/iTunes — так подхватывается смена обложки на стороне Genius,
  /// не дёргая API на каждый трек при каждом проигрывании.
  static const Duration foundUrlTtl = Duration(days: 7);

  /// Worker отводит до 7 секунд на весь цикл ротации; клиент ждёт ответ
  /// Worker до 8 секунд, чтобы получить результат/504 раньше собственного
  /// таймаута. Цепочка 429 → 200 из двух ответов по 3,2 с укладывается.
  static const Duration _workerReceiveTimeout = Duration(seconds: 8);

  final Map<String, String> _memCache = {};

  /// Момент записи URL в [_memCache] — по нему проверяется [foundUrlTtl]
  /// в рамках одной сессии.
  final Map<String, DateTime> _memStamp = {};
  final Map<String, Future<String?>> _inFlight = {};

  /// Общий лимит одновременных HTTP-запросов к Genius/iTunes.
  ///
  /// Источники обогащают выдачу каждый своим пулом воркеров, а потоковый
  /// Soulseek запускает новый пул на каждый снимок выдачи — без общего
  /// лимита на телефоне (LTE + VPN) набиралось до 61 параллельного запроса,
  /// и они пачками падали по connect timeout.
  static const int maxConcurrentRequests = 6;
  final _RequestSlots _requestSlots = _RequestSlots(maxConcurrentRequests);

  /// Ключи (artist|title), которые сейчас ждёт приоритетный вызов
  /// ([runPrioritized]), со счётчиком вызовов. Запросы по этим ключам
  /// проходят очередь [_requestSlots] первыми — в т.ч. уже стоящие в ней
  /// фоновые запросы, к которым приоритетный вызов присоединился через
  /// [_inFlight].
  final Map<String, int> _priorityKeys = {};

  static final Object _priorityZoneKey = Object();

  /// Выполняет [body] так, что все вызовы [findArtwork] внутри него
  /// (включая сделанные через `TrackSource.resolveArtwork`) обходят очередь
  /// фонового обогащения. Для обложки текущего трека плеера.
  static Future<T> runPrioritized<T>(Future<T> Function() body) =>
      runZoned(body, zoneValues: {_priorityZoneKey: true});

  /// Паузы перед повторами после сетевой ошибки (таймаут/обрыв). Без
  /// повтора трек в выдаче оставался без обложки до нового поиска: ошибка
  /// не кэшируется, но поиск второй раз обложку этого трека не запрашивает.
  /// Страховочный таймаут одного [findArtwork] при фоновом обогащении
  /// выдачи. Не 4 с, как раньше: вызов может постоять в очереди
  /// [_requestSlots] и переждать повторы [networkRetryDelays], а каждый
  /// HTTP-запрос и так ограничен таймаутами Dio.
  static const Duration enrichLookupTimeout = Duration(seconds: 45);

  /// Сколько отказов iTunes (403/429) подряд отключают его на
  /// [itunesCooldown]. iTunes режет общие выходные IP (VPN): на телефоне
  /// ~90% ответов были 403/429, и эти запросы впустую занимали ~20% слотов
  /// очереди [_requestSlots].
  static const int itunesRejectThreshold = 3;
  static const Duration itunesCooldown = Duration(minutes: 10);
  int _itunesRejects = 0;
  DateTime? _itunesBlockedUntil;

  /// iTunes не отключён после серии отказов (см. [itunesRejectThreshold]).
  bool get isItunesAvailable {
    final until = _itunesBlockedUntil;
    return until == null || DateTime.now().isAfter(until);
  }

  void _recordItunesStatus(int status) {
    if (status != 403 && status != 429) {
      _itunesRejects = 0;
      return;
    }
    if (++_itunesRejects < itunesRejectThreshold) return;
    _itunesRejects = 0;
    _itunesBlockedUntil = DateTime.now().add(itunesCooldown);
    debugPrint(
      '[ArtworkProvider] iTunes HTTP $status ×$itunesRejectThreshold подряд — '
      'отключён на ${itunesCooldown.inMinutes} мин.',
    );
  }

  @visibleForTesting
  void resetItunesAvailability() {
    _itunesRejects = 0;
    _itunesBlockedUntil = null;
  }

  @visibleForTesting
  static List<Duration> networkRetryDelays = const [
    Duration(seconds: 2),
    Duration(seconds: 5),
  ];

  // -------------------------------------------------------------------
  //  Тестовые хуки: подменяют сетевые источники (Genius/iTunes) без HTTP.
  // -------------------------------------------------------------------

  @visibleForTesting
  Future<String?> Function(String artist, String title, int preferredSize)?
  geniusFetcherOverride;

  /// Низкоуровневый хук: подменяет сам HTTP-вызов Genius search API
  /// (получает готовый `q`, возвращает (status, data)). Позволяет
  /// тестировать цикл вариантов запроса, дедупликацию и стоп при 401/403
  /// без реальной сети. Если задан — `_geniusToken` не проверяется.
  @visibleForTesting
  Future<(int status, Map<String, dynamic>? data)> Function(String q)?
  geniusSearchOverride;

  @visibleForTesting
  Future<String?> Function(String artist, String title, int preferredSize)?
  itunesFetcherOverride;

  /// Низкоуровневый хук HTTP-вызова iTunes Search (получает готовый `term`,
  /// возвращает (status, data)) — как [geniusSearchOverride].
  @visibleForTesting
  Future<(int status, Map<String, dynamic>? data)> Function(String term)?
  itunesSearchOverride;

  /// Сбрасывает in-memory кэш URL обложек, заставляя [findArtwork]
  /// перечитать SQLite и/или перезапросить сеть при следующем вызове.
  void clearMemCache() {
    _memCache.clear();
    _memStamp.clear();
    _inFlight.clear();
  }

  /// Полностью очищает кэш найденных URL обложек: in-memory и SQLite.
  ///
  /// После вызова [findArtwork] перезапросит Genius/iTunes заново, а не вернёт
  /// свежую запись из кэша. Используется при ручной очистке кэша обложек в UI
  /// (см. CachePage) — чтобы «очистить» означало действительно перезапросить
  /// сеть и подхватить самую свежую обложку на стороне провайдера.
  Future<void> clearCache() async {
    clearMemCache();
    try {
      await AppDatabase.instance.clearArtworkCacheDb();
    } catch (_) {}
  }

  /// Удаляет кэш обложки для конкретной пары artist/title (in-memory + SQLite).
  ///
  /// Вызывается после ручного переименования: старый ключ `artist|title`
  /// больше не соответствует треку, и его «не найдено»/старый URL не должен
  /// мешать поиску по новым именам.
  Future<void> forgetCachedArtwork(String artist, String title) async {
    final key = _key(artist, title);
    _memCache.remove(key);
    _memStamp.remove(key);
    _inFlight.remove(key);
    try {
      await AppDatabase.instance.removeSetting('$_prefsPrefix$key');
    } catch (_) {}
  }

  /// Тестовый хук: пишет URL прямо в in-memory кэш (как если бы он был
  /// найден через Genius/iTunes и закэширован). Не трогает сеть и БД.
  @visibleForTesting
  void cacheArtworkForTesting(String artist, String title, String url) {
    final key = _key(artist, title);
    _memCache[key] = url;
    _memStamp[key] = DateTime.now();
  }

  /// Тестовый хук: «состаривает» in-memory запись за пределы [foundUrlTtl],
  /// чтобы [findArtwork] при следующем вызове перезапросил сеть/SQLite.
  @visibleForTesting
  void expireArtworkForTesting(String artist, String title) {
    final key = _key(artist, title);
    _memStamp[key] = DateTime.now().subtract(
      foundUrlTtl + const Duration(minutes: 1),
    );
  }

  /// Тестовый хук: пишет URL в SQLite-кэш с заданным моментом нахождения.
  @visibleForTesting
  Future<void> cacheArtworkToDbForTesting(
    String artist,
    String title,
    String url,
    DateTime foundAt,
  ) async {
    await _cacheToDb(
      '$_prefsPrefix${_key(artist, title)}',
      _encodeCacheValue(url, foundAt),
    );
  }

  /// Тестовый хук: полный ключ SQLite-записи кэша для [artist]/[title].
  @visibleForTesting
  String cacheKeyForTesting(String artist, String title) =>
      '$_prefsPrefix${_key(artist, title)}';

  Future<void> _cacheToDb(String key, String value) async {
    try {
      await AppDatabase.instance.setSetting(key, value);
    } catch (_) {}
  }

  Future<void> _cleanupEmptyCache(String rawKey) async {
    try {
      await AppDatabase.instance.removeSetting('$_prefsPrefix$rawKey');
    } catch (_) {}
  }

  bool _tokenStatusLogged = false;
  void _logTokenStatusOnce() {
    if (_tokenStatusLogged) return;
    _tokenStatusLogged = true;
    final base = _shareBaseUrl;
    if (base.isNotEmpty) {
      debugPrint(
        '[ArtworkProvider] Genius через Worker: $base/api/genius/search',
      );
      return;
    }
    if (_geniusToken.isEmpty) {
      debugPrint(
        '[ArtworkProvider] Genius выключен: нет SHARE_BASE_URL и GENIUS_TOKEN. '
        'Обложки ищутся только в iTunes.',
      );
    } else {
      final masked = _geniusToken.length > 8
          ? '${_geniusToken.substring(0, 4)}...${_geniusToken.substring(_geniusToken.length - 4)}'
          : '***';
      debugPrint(
        '[ArtworkProvider] GENIUS_TOKEN присутствует (len='
        '${_geniusToken.length}, $masked), прямой доступ для разработки.',
      );
    }
  }

  /// True, если поиск Genius доступен — через Worker или локальный токен.
  bool get hasGeniusAccess =>
      _shareBaseUrl.isNotEmpty || _geniusToken.isNotEmpty;

  /// True, если [url] — обложка, найденная самим ArtworkProvider
  /// (Genius/iTunes), а не выданная источником трека.
  ///
  /// Такие URL нестабильны (Genius может сменить обложку) и потому:
  /// - сбрасываются при очистке кэша обложек (см. resetAllTrackArtworks);
  /// - перезапрашиваются по TTL при следующем воспроизведении.
  ///
  /// «Родные» обложки источников (SoundCloud `sndcdn.com`, YouTube
  /// `i.ytimg.com`, локальные файлы) стабильны: после очистки дискового
  /// кэша CachedNetworkImage просто скачает их заново по тому же URL,
  /// поэтому сбрасывать и перезапрашивать их не нужно.
  static bool isProviderArtworkUrl(String url) =>
      ArtworkTitleUtils.isProviderUrl(url);

  /// Возвращает свежий (TTL не истёк) URL обложки для [artist]/[title] из кэша
  /// (in-memory или SQLite) БЕЗ обращения к сети.
  ///
  /// null — свежего значения нет (запись отсутствует, протухла по
  /// [foundUrlTtl] или в кэше лежит «не найдено»). Тогда следующий вызов
  /// [findArtwork] перезапросит Genius/iTunes.
  ///
  /// Используется для ленивого авто-обновления обложек (плейлисты и история):
  /// - свежий кэш, совпадающий с хранимым URL — менять нечего;
  /// - свежий кэш, отличающийся от хранимого — рассинхрон, URL обновляется
  ///   без сети;
  /// - свежего кэша нет — обложка устарела, перезапрашиваем сеть.
  Future<String?> getFreshCachedArtworkUrl(String artist, String title) async {
    final key = _key(artist, title);
    final now = DateTime.now();

    // In-memory кэш (в рамках сессии) — свежий URL есть.
    final mem = _memCache[key];
    if (mem != null && mem.isNotEmpty) {
      final memAt = _memStamp[key];
      if (memAt != null && now.difference(memAt) < foundUrlTtl) {
        return mem;
      }
    }

    // SQLite-кэш (переживает перезапуски).
    try {
      final saved = await AppDatabase.instance.getSetting('$_prefsPrefix$key');
      if (saved != null && saved.isNotEmpty) {
        final (:url, :foundAt) = _decodeCacheValue(saved);
        if (url != null && url.isNotEmpty) {
          final fresh =
              foundAt == null || now.difference(foundAt) < foundUrlTtl;
          if (fresh) return url;
        }
      }
    } catch (_) {}

    return null;
  }

  /// ART-CACHE-01: синхронный lookup только по in-memory кэшу — без
  /// SQLite и без сети. Для UI (Artwork, track settings sheet): URL,
  /// уже найденный [findArtwork] в этой сессии, отдаётся мгновенно, без
  /// await и мигания плейсхолдера. null — дальше UI ищет асинхронно
  /// (см. LazyArtworkLoader).
  String? getMemCachedArtworkUrl(String artist, String title) {
    final key = _key(artist, title);
    final mem = _memCache[key];
    if (mem == null || mem.isEmpty) return null;
    final memAt = _memStamp[key];
    if (memAt == null ||
        DateTime.now().difference(memAt).compareTo(foundUrlTtl) >= 0) {
      return null;
    }
    return mem;
  }

  /// True, если провайдерская обложка (Genius/iTunes) для [artist]/[title]
  /// «устарела» по TTL — т.е. при следующем обращении [findArtwork] её стоит
  /// перезапросить в сети.
  ///
  /// Эквивалент `getFreshCachedArtworkUrl(...) == null`. Проверяется и
  /// SQLite-кэш (переживает перезапуски), и in-memory кэш.
  Future<bool> isArtworkStaleAsync(String artist, String title) async =>
      (await getFreshCachedArtworkUrl(artist, title)) == null;

  Map<String, dynamic>? _asMap(Object? data) {
    if (data is Map<String, dynamic>) return data;
    if (data is String && data.isNotEmpty) {
      try {
        final decoded = jsonDecode(data);
        if (decoded is Map<String, dynamic>) return decoded;
      } catch (_) {}
    }
    return null;
  }

  String _key(String artist, String title) {
    final a = artist.toLowerCase().trim().replaceAll(_reSpaces, ' ');
    final t = title.toLowerCase().trim().replaceAll(_reSpaces, ' ');
    return '$a|$t';
  }

  List<String> _splitArtists(String artists) {
    return artists
        .split(',')
        .map((s) => s.trim().toLowerCase())
        .where((s) => s.isNotEmpty)
        .toList();
  }

  /// Прокси для юнит-тестов — вызывает приватный [_extractVersionHints].
  @visibleForTesting
  static ({
    String cleanTitle,
    List<String> versionHints,
    List<String> titleParts,
  })
  extractVersionHintsForTest(String title) {
    return ArtworkTitleUtils.extractVersionHints(title);
  }

  /// Прокси для юнит-тестов — вызывает
  /// [ArtworkTitleUtils.buildGeniusQueryVariants].
  @visibleForTesting
  static List<String> buildGeniusQueryVariantsForTest({
    required List<String> artists,
    required String originalTitle,
    required String cleanTitle,
    required List<String> versionHints,
    required List<String> titleParts,
  }) {
    return ArtworkTitleUtils.buildGeniusQueryVariants(
      artists: artists,
      originalTitle: originalTitle,
      cleanTitle: cleanTitle,
      versionHints: versionHints,
      titleParts: titleParts,
    );
  }

  /// Извлекает «версионные хинты» из заголовка — слова, которые помогут
  /// Genius/iTunes найти именно ремикс/radio edit/..., а не оригинал.
  ///
  /// Возвращает запись (cleanTitle, versionHints), где:
  /// - cleanTitle — заголовок БЕЗ содержимого скобок и feat/ft-хвостов;
  /// - versionHints — список слов из скобок/суффикса, которые НЕ являются шумом.
  ///
  /// ПРАВИЛО: «всё, что в скобках», считается хинтом. Из содержимого скобок
  /// исключается только явный шум (feat/ft, prod. by, official video/audio,
  /// lyric video, visualizer, клип/видеоклип, explicit/clean). Всё остальное
  /// (Remix, Radio Edit, Club Mix, Extended Mix, Original Mix, Album Version,
  /// Cover, Live, Acoustic, Instrumental, OST, Intro/Outro, Slowed + Reverb,
  /// ...) — хинт и добавляется в поисковый запрос Genius/iTunes.
  ///
  /// Фразы внутри одних скобок, разделённые `|` или `/` (например,
  /// '(Club Mix | Extended Mix)') считаются ОТДЕЛЬНЫМИ хинтами.
  ///
  /// Примеры:
  /// - 'Исчезаю (Remix)'                  → ('Исчезаю', ['Remix'])
  /// - 'Song (feat. X) (Radio Edit)'      → ('Song', ['Radio Edit'])
  /// - 'Track (feat. John) (prod. by Mike)' → ('Track', [])  // всё шум
  /// - 'Song (Club Mix | Extended Mix)'   → ('Song', ['Club Mix', 'Extended Mix'])
  /// - 'Song (Slowed + Reverb)'           → ('Song', ['Slowed + Reverb'])
  /// - 'Track - Remix'                    → ('Track', ['Remix'])
  /// - 'Обычная песня'                    → ('Обычная песня', [])
  static ({
    String cleanTitle,
    List<String> versionHints,
    List<String> titleParts,
  })
  _extractVersionHints(String title) {
    return ArtworkTitleUtils.extractVersionHints(title);
  }

  /// Нормализует строку для сравнения: убирает non-word символы (в т.ч. *),
  /// сохраняя буквы и цифры ЛЮБЫХ алфавитов.
  static String _normalize(String s) => ArtworkTitleUtils.normalize(s);

  /// Тестовый хук: приватный [_normalize].
  @visibleForTesting
  static String normalizeForTest(String s) => ArtworkTitleUtils.normalize(s);

  /// Матчит заголовок страницы Genius [apiTitle] с искомым нормализованным
  /// [wantTitleNorm] (заголовок трека + версионные хинты).
  ///
  /// [hasVersionHints] — мы искали конкретную версию (Remix/Radio Edit/
  /// Club Mix/...). Тогда страница, чьё название лишь короче искомого
  /// (например, оригинал "Believer" для "Believer (Remix)"), НЕ считается
  /// совпадением: у неё обложка альбома/оригинала, которая не соответствует
  /// версии трека. Совпадением считаются только точное равенство и случаи,
  /// когда заголовок страницы полностью содержит искомое название
  /// (например, "Believer (Remix) [feat. X]").
  ///
  /// Без версионных хинтов сохраняется прежнее поведение: обратный contains
  /// разрешён, чтобы ловить переименования/сокращения на стороне Genius.
  @visibleForTesting
  static bool titleMatches(
    String apiTitle,
    String wantTitleNorm, {
    required bool hasVersionHints,
    bool cleanTitleEmpty = false,
  }) {
    return ArtworkTitleUtils.titleMatches(
      apiTitle,
      wantTitleNorm,
      hasVersionHints: hasVersionHints,
      cleanTitleEmpty: cleanTitleEmpty,
    );
  }

  // ---------------------------------------------------------------------
  //  TTL-хелперы кэша найденных URL
  // ---------------------------------------------------------------------

  /// Кодирует значение SQLite-кэша: JSON {"u": url, "t": ms-epoch}.
  /// По [foundAt] после перезапуска проверяется TTL записи.
  static String _encodeCacheValue(String url, DateTime foundAt) =>
      jsonEncode({'u': url, 't': foundAt.millisecondsSinceEpoch});

  /// Декодирует значение SQLite-кэша.
  ///
  /// Поддерживает новый формат (JSON с URL и timestamp) и старый — «голый»
  /// URL, сохранённый до введения TTL. Для старых записей timestamp
  /// неизвестен (`foundAt == null`): они считаются свежими и мигрируются
  /// в новый формат при первом чтении, чтобы не устраивать шторм
  /// перезапросов после обновления приложения.
  static ({String? url, DateTime? foundAt}) _decodeCacheValue(String raw) {
    if (raw.startsWith('{')) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          final url = decoded['u'] as String?;
          final t = decoded['t'];
          final ts = switch (t) {
            int i => i,
            num n => n.toInt(),
            _ => null,
          };
          if (url != null && url.isNotEmpty) {
            return (
              url: url,
              foundAt: ts != null
                  ? DateTime.fromMillisecondsSinceEpoch(ts)
                  : null,
            );
          }
        }
      } catch (_) {}
      return (url: null, foundAt: null);
    }
    return (url: raw, foundAt: null);
  }

  /// Кэширует найденный URL: в память (с TTL-меткой) и в SQLite (с
  /// timestamp для проверки [foundUrlTtl] после перезапуска).
  void _cacheFound(String key, String url) {
    final now = DateTime.now();
    _memCache[key] = url;
    _memStamp[key] = now;
    unawaited(_cacheToDb('$_prefsPrefix$key', _encodeCacheValue(url, now)));
  }

  /// Возвращает URL обложки для трека.
  ///
  /// Порядок источников:
  /// 1. in-memory кэш — пока запись не старше [foundUrlTtl], сеть не трогаем;
  /// 2. SQLite-кэш — то же правило TTL, переживает перезапуски;
  /// 3. Genius → iTunes. Если найден новый URL — кэшируется со свежим
  ///    timestamp. Если ничего нового нет (или сеть недоступна), а в SQLite
  ///    лежал устаревший URL — возвращается он как запасной вариант, при
  ///    этом TTL НЕ обновляется, и следующий вызов снова перезапросит сеть.
  Future<String?> findArtwork(
    String artist,
    String title, {
    int preferredSize = 300,
  }) async {
    final key = _key(artist, title);
    final now = DateTime.now();

    // ---- 1. In-memory кэш (на сессию) с TTL ----
    final mem = _memCache[key];
    if (mem != null) {
      if (mem.isEmpty) {
        // Отрицательный результат (обложка не найдена) кэшируется только на
        // 2 минуты — таймер в _findArtworkNetwork сам удалит запись.
        return null;
      }
      final memAt = _memStamp[key];
      if (memAt != null && now.difference(memAt) < foundUrlTtl) {
        return mem;
      }
      // URL устарел — выбрасываем и перезапрашиваем ниже.
      _memCache.remove(key);
      _memStamp.remove(key);
    }

    // ---- 2. SQLite-кэш (переживает перезапуски) с TTL ----
    String? staleFallback;
    try {
      final saved = await AppDatabase.instance.getSetting('$_prefsPrefix$key');
      if (saved != null) {
        if (saved.isEmpty) {
          // Удаляем «пустой» кэш из БД — он мог остаться от старых версий.
          // После удаления пробуем перезапросить сеть.
          unawaited(_cleanupEmptyCache(key));
        } else {
          final (:url, :foundAt) = _decodeCacheValue(saved);
          if (url != null && url.isNotEmpty) {
            final fresh =
                foundAt == null || now.difference(foundAt) < foundUrlTtl;
            if (fresh) {
              _memCache[key] = url;
              _memStamp[key] = now;
              // Старые записи (голый URL без timestamp) мигрируем в новый
              // формат, чтобы TTL отсчитывался от первого чтения.
              if (foundAt == null) {
                unawaited(
                  _cacheToDb('$_prefsPrefix$key', _encodeCacheValue(url, now)),
                );
              }
              return url;
            }
            staleFallback = url;
          }
        }
      }
    } catch (_) {}

    // ---- 3. Сеть (только если свежего значения нет) ----
    final priority = Zone.current[_priorityZoneKey] == true;
    if (priority) _priorityKeys[key] = (_priorityKeys[key] ?? 0) + 1;
    try {
      final existing = _inFlight[key];
      if (existing != null) return await existing;

      _logTokenStatusOnce();

      final future = _findArtworkNetwork(
        artist,
        title,
        key,
        preferredSize,
        staleFallback: staleFallback,
      );
      _inFlight[key] = future;
      try {
        return await future;
      } finally {
        if (identical(_inFlight[key], future)) _inFlight.remove(key);
      }
    } finally {
      if (priority) {
        final left = (_priorityKeys[key] ?? 1) - 1;
        if (left > 0) {
          _priorityKeys[key] = left;
        } else {
          _priorityKeys.remove(key);
        }
      }
    }
  }

  /// Выполняет HTTP-запрос [request] в одном из [maxConcurrentRequests]
  /// слотов; запросы по ключам из [_priorityKeys] идут вне очереди.
  Future<T> _withRequestSlot<T>(
    String key,
    Future<T> Function() request,
  ) async {
    await _requestSlots.acquire(() => _priorityKeys.containsKey(key));
    try {
      return await request();
    } finally {
      _requestSlots.release();
    }
  }

  Future<String?> _findArtworkNetwork(
    String artist,
    String title,
    String key,
    int preferredSize, {
    String? staleFallback,
  }) async {
    // Genius и iTunes запускаем параллельно, но НЕ ждём оба через Future.wait:
    // если Genius уже вернул URL — сразу возвращаем, не дожидаясь iTunes.
    // Это экономит 300–900 мс на трек (iTunes обычно отвечает позже).
    //
    // Если доступа к Genius нет (ни Worker, ни токена) — Genius вообще не
    // запускаем. Переопределение fetcher'а в тестах проверяется внутри
    // _fetchGenius.
    final bool geniusEnabled =
        _shareBaseUrl.isNotEmpty ||
        _geniusToken.isNotEmpty ||
        geniusFetcherOverride != null ||
        geniusSearchOverride != null;

    // Сетевая ошибка (таймаут/обрыв) — повторяем через паузу из
    // [networkRetryDelays], но только упавший источник: «пусто» от
    // ответившего источника повтор не изменит.
    var tryGenius = geniusEnabled;
    var tryItunes = isItunesAvailable || itunesFetcherOverride != null;
    var networkError = false;
    for (var attempt = 0; ; attempt++) {
      final geniusFuture = tryGenius
          ? _safeFetch(() => _fetchGenius(artist, title, preferredSize, key))
          : Future<String?>.value(null);
      final itunesFuture = tryItunes
          ? _safeFetch(() => _fetchItunes(artist, title, preferredSize, key))
          : Future<String?>.value(null);

      // Ждём Genius первым.
      final geniusResult = await geniusFuture;

      // Genius дал URL — возвращаем сразу, iTunes не ждём.
      if (geniusResult != null &&
          geniusResult.isNotEmpty &&
          geniusResult != _networkErrorMarker &&
          geniusResult != _geniusStopMarker) {
        _cacheFound(key, geniusResult);
        if (kDebugMode) {
          debugPrint(
            '[ArtworkProvider] "$artist - $title" -> GENIUS (early) ($geniusResult)',
          );
        }
        return geniusResult;
      }

      // Genius не дал URL — ждём iTunes.
      final itunesResult = await itunesFuture;
      final geniusError = geniusResult == _networkErrorMarker;
      final itunesError = itunesResult == _networkErrorMarker;

      // Worker/Genius недоступен (таймаут, 429, 5xx): варианты больше не
      // перебираем и повторно не ходим — остаётся iTunes.
      final geniusStopped = geniusResult == _geniusStopMarker;

      final url =
          (itunesResult != null &&
              itunesResult.isNotEmpty &&
              itunesResult != _networkErrorMarker)
          ? itunesResult
          : null;

      final found = url != null && url.isNotEmpty;
      networkError = geniusError || itunesError;

      if (kDebugMode) {
        debugPrint(
          '[ArtworkProvider] "$artist - $title" -> '
          '${found ? 'ITUNES' : (networkError ? 'ERROR' : 'NONE')}'
          '${url != null && url.isNotEmpty ? ' ($url)' : ''}',
        );
      }

      if (found) {
        _cacheFound(key, url);
        return url;
      }

      if ((!networkError && !geniusStopped) ||
          attempt >= networkRetryDelays.length) {
        break;
      }
      tryGenius = geniusError;
      tryItunes = itunesError;
      await Future<void>.delayed(networkRetryDelays[attempt]);
    }

    // Нового URL нет (не найден или сеть недоступна), но в SQLite лежит
    // устаревший — отдаём его как запасной вариант, чтобы обложка не
    // исчезла из-за сбоя API. TTL при этом НЕ обновляется: следующий
    // вызов снова перезапросит Genius/iTunes.
    if (staleFallback != null && staleFallback.isNotEmpty) {
      return staleFallback;
    }

    // Пустой результат кэшируем только в память (на сессию).
    // В БД не пишем — чтобы при следующем запуске был шанс перезапросить
    // (актуально для треков, которые могут появиться в Genius позже,
    //  а также для случаев временной недоступности API).
    if (!networkError) {
      _memCache[key] = '';
      _memStamp[key] = DateTime.now();
      // Инвалидируем кэш через 2 минуты — позволяет перезапросить обложку
      // в рамках одной сессии (например, после восстановления сети).
      Timer(const Duration(minutes: 2), () {
        if (_memCache[key] == '') {
          _memCache.remove(key);
          _memStamp.remove(key);
        }
      });
    }
    return null;
  }

  static const String _networkErrorMarker = '__NETWORK_ERROR__';

  /// Genius ответил 429/5xx или не ответил: перебор вариантов и повторные
  /// запросы прекращаются, трек обслуживает iTunes.
  static const String _geniusStopMarker = '__GENIUS_STOP__';

  Future<String?> _safeFetch(Future<String?> Function() fetch) async {
    try {
      return await fetch();
    } catch (e, st) {
      if (kDebugMode) {
        debugPrint('[ArtworkProvider] fetch error: $e');
        debugPrint('$st');
      }
      return _networkErrorMarker;
    }
  }

  // ---------------------------------------------------------------------
  //  Genius
  // ---------------------------------------------------------------------

  Future<String?> _fetchGenius(
    String artist,
    String title,
    int preferredSize,
    String key,
  ) async {
    final override = geniusFetcherOverride;
    if (override != null) return override(artist, title, preferredSize);

    final searchOverride = geniusSearchOverride;
    if (_shareBaseUrl.isEmpty &&
        _geniusToken.isEmpty &&
        searchOverride == null) {
      return null;
    }

    final artists = _splitArtists(artist);
    final (:cleanTitle, :versionHints, :titleParts) = _extractVersionHints(
      title,
    );

    // «Истинно очищенный» заголовок: cleanSearchTerm имеет fallback на
    // исходник, когда после удаления скобок остаётся пусто («(Sic)» →
    // '(Sic)'). Для логики скобок-названий нужен РЕАЛЬНЫЙ cleanTitle без
    // этого fallback — вычисляем его напрямую удалением скобок/feat/суффикса.
    final rawClean = title
        .replaceAll(RegExp(r'\s*\([^)]*\)'), '')
        .replaceAll(RegExp(r'\s*\[[^\]]*\]'), '')
        .replaceAll(
          RegExp(r'\s+(?:feat|ft)\.?\s+[^&\s].*$', caseSensitive: false),
          '',
        )
        .replaceAll(RegExp(r'\s+-\s+.*$', caseSensitive: false), '')
        .trim();

    // Весь заголовок был в скобках («(Sic)»): после удаления скобок пусто,
    // название целиком ушло в titleParts. Для такого кейса:
    // - ослабляем title-матчинг (см. ArtworkTitleUtils.titleMatches
    //   cleanTitleEmpty);
    // - в вариантах запроса НЕ используем скобочный cleanTitle — Genius API
    //   плохо распознаёт скобки в `q` («slipknot (sic)» → 0 hits).
    final cleanTitleEmpty = rawClean.isEmpty && titleParts.isNotEmpty;
    final effectiveCleanTitle = cleanTitleEmpty ? '' : cleanTitle;

    // wantTitleNorm включает хинты и части названия из скобок — чтобы
    // exactMatch сработал и для ремикса, и для «(Sic)» → «Sic».
    final wantTitleParts = <String>[
      if (effectiveCleanTitle.trim().isNotEmpty) effectiveCleanTitle.trim(),
      ...titleParts,
      ...versionHints,
    ];
    final wantTitleNorm = _normalize(wantTitleParts.join(' '));
    final wantArtists = artists.map((a) => a.toLowerCase().trim()).toList();

    // Матчим страницы Genius строго, если искали конкретную версию трека
    // (Remix/Radio Edit/...): страница оригинала (например "Believer" для
    // "Believer (Remix)") не должна подставлять свою — часто альбомную —
    // обложку версии, у которой нет своей страницы на Genius.
    final hasVersionHints = versionHints.isNotEmpty;

    final shareBaseUrl = _shareBaseUrl;
    Future<(int status, Map<String, dynamic>? data)> searchGenius(String q) =>
        _withRequestSlot(key, () async {
          final so = geniusSearchOverride;
          if (so != null) return so(q);
          final viaWorker = shareBaseUrl.isNotEmpty;
          final resp = await getWithShareGatewayFallback<dynamic>(
            _dio,
            viaWorker
                ? '$shareBaseUrl/api/genius/search'
                : 'https://api.genius.com/search',
            // 10 вместо 5: нужная страница (особенно версия трека) чаще
            // попадает в выдачу, а цена — пара лишних строк в кандидатах.
            queryParameters: {'q': q, 'per_page': 10},
            options: Options(
              headers: viaWorker
                  ? const {'Accept': 'application/json'}
                  : {'Authorization': 'Bearer $_geniusToken'},
              receiveTimeout: viaWorker ? _workerReceiveTimeout : null,
            ),
          );
          return (resp.statusCode ?? 0, _asMap(resp.data));
        });

    /// 429/5xx/сеть — источник недоступен: варианты и повторные запросы
    /// бессмысленны, трек уходит в iTunes.
    bool stopStatus(int status) =>
        status == 0 ||
        status == 401 ||
        status == 403 ||
        status == 404 ||
        status == 429 ||
        status >= 500;

    // Нормализация ключа дедупликации: lowercase + схлопывание пробелов.
    String seenKey(String q) =>
        q.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();

    final variants = ArtworkTitleUtils.buildGeniusQueryVariants(
      artists: artists,
      originalTitle: title,
      cleanTitle: effectiveCleanTitle,
      versionHints: versionHints,
      titleParts: titleParts,
    );

    final seenQueries = <String>{};
    var lastQ = variants.isNotEmpty ? variants.first : '';

    // ---------- итерация по сгенерированным вариантам запроса ------------
    // Early-exit при УСПЕШНОМ выборе обложки: если вариант дал hits, но
    // строгий матч отклонил все, пробуем следующий вариант (вместо старого
    // поведения «первый непустой hits побеждает»).
    try {
      for (final q in variants) {
        if (!seenQueries.add(seenKey(q))) continue; // дедупликация HTTP
        lastQ = q;

        final (status, data) = await searchGenius(q);

        // 401/403 — неверный токен/конфиг; 429/5xx/0 — лимит или сбой.
        // Дальше перебирать варианты бессмысленно.
        if (stopStatus(status)) {
          if (kDebugMode) {
            debugPrint(
              '[ArtworkProvider] Genius HTTP $status — '
              'стоп, fallback на iTunes.',
            );
          }
          return _geniusStopMarker;
        }

        final List hits = (status == 200)
            ? ((data?['response']?['hits'] as List?) ?? const [])
            : const [];

        if (kDebugMode) {
          debugPrint(
            '[ArtworkProvider] Genius: try q="$q" → ${hits.length} hits',
          );
        }

        if (hits.isEmpty) continue;

        final result = await _processGeniusHits(
          hits,
          wantArtists,
          wantTitleNorm,
          isFallback: false,
          hasVersionHints: hasVersionHints,
          cleanTitleEmpty: cleanTitleEmpty,
          preferredSize: preferredSize,
        );

        // Успех = непустой URL. Пустая строка ('') = «hits были, но матч
        // не прошёл» — пробуем следующий вариант.
        if (result != null && result.isNotEmpty) return result;
      }

      // ---------- финальный шаг: только по артисту (кириллический fallback)
      // Для результатов ЭТОГО запроса смягчаем матчинг (isFallback: true):
      // если правильной страницы трека нет, берём первый трек артиста. Иначе
      // после ужесточения title-матчинга кириллический fallback перестал бы
      // находить обложки (title-матчинг с непустым wantTitleNorm не проходит).
      if (_hasCyrillic(lastQ) && artists.isNotEmpty) {
        final fallbackQ = artists.join(' ').trim();
        if (fallbackQ.isNotEmpty && seenQueries.add(seenKey(fallbackQ))) {
          if (kDebugMode) {
            debugPrint(
              '[ArtworkProvider] Genius: retry with artist-only "$fallbackQ"',
            );
          }
          final (status, data) = await searchGenius(fallbackQ);
          if (stopStatus(status)) return _geniusStopMarker;
          final List hits = (status == 200)
              ? ((data?['response']?['hits'] as List?) ?? const [])
              : const [];
          if (hits.isNotEmpty) {
            if (kDebugMode) {
              debugPrint(
                '[ArtworkProvider] Genius fallback: ${hits.length} hits',
              );
            }
            return await _processGeniusHits(
              hits,
              wantArtists,
              wantTitleNorm,
              isFallback: true,
              hasVersionHints: hasVersionHints,
              cleanTitleEmpty: cleanTitleEmpty,
              preferredSize: preferredSize,
            );
          }
        }
      }
    } on DioException catch (error) {
      if (kDebugMode) {
        debugPrint(
          '[ArtworkProvider] Genius request failed: $error — '
          'fallback на iTunes.',
        );
      }
      return _geniusStopMarker;
    }

    if (kDebugMode) {
      debugPrint('[ArtworkProvider] Genius: пустая выдача для "$lastQ"');
    }
    return '';
  }

  /// Проверяет, содержит ли строка кириллические символы.
  static bool _hasCyrillic(String s) => ArtworkTitleUtils.hasCyrillic(s);

  /// Обрабатывает хиты Genius (основной или fallback) и возвращает URL обложки.
  ///
  /// [cleanTitleEmpty] — весь исходный заголовок был в скобках («(Sic)»);
  /// прокидывается в [ArtworkTitleUtils.titleMatches] для ослабленного
  /// матчинга названий-скобок.
  Future<String?> _processGeniusHits(
    List hits,
    List<String> wantArtists,
    String wantTitleNorm, {
    required bool hasVersionHints,
    required bool isFallback,
    bool cleanTitleEmpty = false,
    int preferredSize = 300,
  }) async {
    final candidates = <Map<String, dynamic>>[];
    for (final hit in hits) {
      final result = hit['result'] as Map<String, dynamic>?;
      if (result == null) continue;

      final art = _extractArtworkUrl(result);
      if (art == null || art.isEmpty) continue;

      candidates.add(result);
    }

    if (candidates.isEmpty) return '';

    // Собираем всех артистов из API-ответа
    List<String> extractApiArtists(Map<String, dynamic> result) {
      final list = <String>[];
      final primary = (result['primary_artist']?['name'] as String?)
          ?.toLowerCase()
          .trim();
      if (primary != null && primary.isNotEmpty) list.add(primary);

      final featured = result['featured_artists'] as List?;
      if (featured != null) {
        for (final f in featured) {
          if (f is Map<String, dynamic>) {
            final name = (f['name'] as String?)?.toLowerCase().trim();
            if (name != null && name.isNotEmpty) list.add(name);
          }
        }
      }
      return list;
    }

    bool artistMatch(List<String> apiArtists) {
      if (wantArtists.isEmpty || wantArtists.contains('unknown')) return true;
      for (final want in wantArtists) {
        if (want.isEmpty) continue;
        for (final apiRaw in apiArtists) {
          final api = apiRaw.toLowerCase();
          if (api == want) return true;
          if (want.length > 2 && (api.contains(want) || want.contains(api))) {
            return true;
          }
        }
      }
      return false;
    }

    Map<String, dynamic>? exactMatch;
    Map<String, dynamic>? partialMatch;
    Map<String, dynamic>? artistFallback;

    for (final result in candidates) {
      final apiArtists = extractApiArtists(result);
      final hasArtist = artistMatch(apiArtists);

      final titleFields = [
        result['title'],
        result['title_with_featured'],
        result['full_title'],
      ];

      bool hasTitle = false;
      for (final raw in titleFields) {
        if (raw is! String) continue;
        if (titleMatches(
          raw,
          wantTitleNorm,
          hasVersionHints: hasVersionHints,
          cleanTitleEmpty: cleanTitleEmpty,
        )) {
          hasTitle = true;
          break;
        }
      }

      if (!hasArtist) continue;

      artistFallback ??= result;

      if (!hasTitle) continue;

      final apiTitleNorm = _normalize((result['title'] as String?) ?? '');
      final isExactTitle = apiTitleNorm == wantTitleNorm;
      final isExactArtist = wantArtists.any(
        (w) => apiArtists.any((a) => a == w),
      );

      if (isExactTitle && isExactArtist) {
        exactMatch = result;
        break;
      }
      partialMatch ??= result;
    }

    // Для fallback-запроса (только по артисту) смягчаем требования:
    // если не нашли по тайтлу, берём первого с подходящим артистом.
    // Для обычного запроса artistFallback НЕ применяем — он даёт ложные
    // обложки (например, "Psychosis — Outcast" вместо "Psychosis — Исчезаю").
    final chosen =
        exactMatch ?? partialMatch ?? (isFallback ? artistFallback : null);

    if (chosen == null) return '';

    if (kDebugMode) {
      final matchType = chosen == exactMatch
          ? 'EXACT'
          : (chosen == partialMatch ? 'PARTIAL' : 'ARTIST_FALLBACK');
      final chosenTitle = (chosen['title'] as String?) ?? '?';
      final chosenArtist =
          (chosen['primary_artist']?['name'] as String?) ?? '?';
      debugPrint(
        '[ArtworkProvider] Genius $matchType: '
        '"$chosenArtist — $chosenTitle"',
      );
    }

    final art = _extractArtworkUrl(chosen);
    if (art == null || art.isEmpty) return '';

    return _geniusSquareUrl(art, size: preferredSize);
  }

  String? _extractArtworkUrl(Map<String, dynamic> result) {
    final songArt = result['song_art_image_url'] as String?;
    if (songArt != null && songArt.isNotEmpty) return songArt;

    final thumb = result['song_art_image_thumbnail_url'] as String?;
    if (thumb != null && thumb.isNotEmpty) return thumb;

    final header = result['header_image_url'] as String?;
    if (header != null && header.isNotEmpty) return header;

    return null;
  }

  static String _cleanSearchTerm(String term) =>
      ArtworkTitleUtils.cleanSearchTerm(term);

  String _geniusSquareUrl(String rawUrl, {required int size}) {
    final base = rawUrl.split('?').first;
    return '$base?w=$size&h=$size&fit=crop&crop=faces,edges';
  }

  // ---------------------------------------------------------------------
  //  iTunes
  // ---------------------------------------------------------------------

  Future<String?> _fetchItunes(
    String artist,
    String title,
    int preferredSize,
    String key,
  ) async {
    final override = itunesFetcherOverride;
    if (override != null) return override(artist, title, preferredSize);

    final artists = _splitArtists(artist);
    // titleParts здесь не используются: iTunes-матчинг мягче (contains по
    // подстроке), расширение для скобок-названий — отдельной задачей (см.
    // docs/genius_brackets_fix.md §8).
    final (:cleanTitle, :versionHints, titleParts: _) = _extractVersionHints(
      title,
    );
    final cleanArtist = _cleanSearchTerm(artists.firstOrNull ?? artist);
    final term = '$cleanArtist $cleanTitle ${versionHints.join(' ')}'.trim();

    final (int, Map<String, dynamic>?)? response = await _withRequestSlot(
      key,
      () async {
        // Отключение могло сработать, пока запрос ждал в очереди.
        if (!isItunesAvailable) return null;
        final so = itunesSearchOverride;
        if (so != null) return so(term);
        final resp = await _dio.get<dynamic>(
          'https://itunes.apple.com/search',
          queryParameters: {'term': term, 'entity': 'song', 'limit': 5},
        );
        return (resp.statusCode ?? 0, _asMap(resp.data));
      },
    );
    if (response == null) return null;
    final (status, data) = response;
    _recordItunesStatus(status);

    if (status != 200) return null;
    if (data == null) return null;

    final results = (data['results'] as List?) ?? const [];
    if (results.isEmpty) return '';

    // Фильтруем результаты: артист должен совпадать хотя бы примерно.
    // Без этой проверки iTunes может вернуть подкаст/чужака
    // (пример: "psychosis outcast" → Ncrypta "Psychosis (Podcast Mix)" из
    //  FEARTHEGEAR Podcast).
    final wantArtistsLower = artists
        .map((a) => a.toLowerCase().trim())
        .toList();
    Map? best;
    for (final r in results) {
      final rawArt = r['artworkUrl100'] as String?;
      if (rawArt == null || rawArt.isEmpty) continue;
      final apiArtist = ((r['artistName'] as String?) ?? '')
          .toLowerCase()
          .trim();
      // Проверяем: артист совпадает (в любую сторону).
      final artistOk = wantArtistsLower.any(
        (w) => apiArtist.contains(w) || w.contains(apiArtist),
      );
      if (artistOk) {
        best = r;
        break;
      }
      best ??= r; // fallback — первый попавшийся, если ничего не подошло
    }

    if (best == null) return '';
    // Если артист не совпал — не возвращаем fallback.
    // Лучше оставить место для Genius / повторной попытки,
    // чем показать обложку подкаста/чужого трека.
    final bestArtist = ((best['artistName'] as String?) ?? '')
        .toLowerCase()
        .trim();
    final bestArtistOk = wantArtistsLower.any(
      (w) => bestArtist.contains(w) || w.contains(bestArtist),
    );
    if (!bestArtistOk) return '';

    final raw = best['artworkUrl100'] as String?;
    if (raw == null || raw.isEmpty) return '';

    return raw.replaceAll('100x100bb', '${preferredSize}x${preferredSize}bb');
  }
}

/// Ограничитель одновременных HTTP-запросов с приоритетной очередью: при
/// освобождении слота первым проходит ждущий, чей `isPriority()` сейчас
/// true (проверяется в момент освобождения — так фоновый запрос,
/// к которому позже присоединился плеер, поднимается в очереди).
class _RequestSlots {
  _RequestSlots(this._slots);

  final int _slots;
  int _used = 0;
  final List<(Completer<void>, bool Function())> _waiters = [];

  Future<void> acquire(bool Function() isPriority) {
    if (_used < _slots) {
      _used++;
      return Future<void>.value();
    }
    final completer = Completer<void>();
    _waiters.add((completer, isPriority));
    return completer.future;
  }

  void release() {
    if (_waiters.isEmpty) {
      _used--;
      return;
    }
    final i = _waiters.indexWhere((w) => w.$2());
    _waiters.removeAt(i < 0 ? 0 : i).$1.complete();
  }
}
