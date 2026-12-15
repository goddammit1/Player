// lib/core/lyrics/genius_lyrics.dart
//
// Genius как источник ТОЛЬКО несинхронизированных (plain) текстов.
//
// API Genius отдаёт только метаданные песни (/search) — текста в ответе нет.
// Поэтому после строгого матчинга хита скачивается страница genius.com и текст
// достаётся из `div[data-lyrics-container="true"]`.
//
// Важно (проверено на живой странице): контейнеров может быть несколько —
// первый содержит шапку (контрибьюторы, переводы, bio) и начало текста,
// следующий может быть пустым, а продолжение лежит в третьем. Шапку нужно
// удалить по `[data-exclude-from-selection]`, а непустые контейнеры склеить.
//
// Токен GENIUS_TOKEN нужен только для прямого доступа при разработке.
// Если задан SHARE_BASE_URL, поиск идёт через `/api/genius/search` на
// share-server: токены Genius остаются на сервере.

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:html/dom.dart' show Element, Node, Text;
import 'package:html/parser.dart' show parse;

import '../../sources/artwork_title_utils.dart';
import '../network/share_gateway_fallback.dart';
import 'lyrics.dart';
import 'lyrics_query.dart';
import 'lyrics_sections.dart';

/// Замена в тестах и точка расширения для UI.
abstract class GeniusLyricsRepository {
  Future<Lyrics?> fetch(LyricsQuery query);
}

class GeniusLyricsException implements Exception {
  const GeniusLyricsException(this.statusCode, this.url);

  final int statusCode;
  final String url;

  @override
  String toString() => 'GeniusLyricsException($statusCode, $url)';
}

class GeniusLyricsSource implements GeniusLyricsRepository {
  GeniusLyricsSource({Dio? dio, String? token, String? shareBaseUrl})
    : _dio = dio ?? _createDio(),
      _token =
          token ??
          const String.fromEnvironment('GENIUS_TOKEN', defaultValue: ''),
      _shareBaseUrl = _normalizeBaseUrl(
        shareBaseUrl ??
            const String.fromEnvironment('SHARE_BASE_URL', defaultValue: ''),
      );

  static const String _searchUrl = 'https://api.genius.com/search';
  // НЕ подменяем User-Agent на браузерный: Cloudflare видит несоответствие
  // TLS-fingerprint'а Dart и возвращает 403 на страницу песни. С дефолтным
  // UA Dart'а Genius отдаёт HTML нормально.
  static const int _perPage = 10;

  final Dio _dio;
  final String _token;
  final String _shareBaseUrl;

  static String _normalizeBaseUrl(String value) =>
      value.replaceAll(RegExp(r'/+$'), '');

  /// Без Worker и без токена Genius полностью пропускается — как и обложки
  /// в ArtworkProvider.
  bool get enabled => _shareBaseUrl.isNotEmpty || _token.isNotEmpty;

  static Dio _createDio() => Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 15),
      sendTimeout: const Duration(seconds: 10),
      // Статусы обрабатываем сами, чтобы 5xx превращался в
      // GeniusLyricsException, а не в DioException.
      validateStatus: (_) => true,
    ),
  );

  @override
  Future<Lyrics?> fetch(LyricsQuery query) async {
    if (!enabled || !query.valid) return null;

    final title = query.title!;
    final artists = _splitArtists(query.artist);
    final hints = ArtworkTitleUtils.extractVersionHints(title);
    final wantTitle = <String>[
      if (hints.cleanTitle.trim().isNotEmpty) hints.cleanTitle.trim(),
      ...hints.titleParts,
      ...hints.versionHints,
    ].join(' ');
    final wantTitleNorm = ArtworkTitleUtils.normalize(wantTitle);
    final hasVersionHints = hints.versionHints.isNotEmpty;
    final cleanTitleEmpty =
        hints.cleanTitle.trim().isEmpty && hints.titleParts.isNotEmpty;

    final variants = ArtworkTitleUtils.buildGeniusQueryVariants(
      artists: artists,
      originalTitle: title,
      cleanTitle: hints.cleanTitle,
      versionHints: hints.versionHints,
      titleParts: hints.titleParts,
    );

    final seenUrls = <String>{};
    for (final q in variants) {
      final hits = await _search(q);
      // 401/403/429 — дальше перебирать варианты бессмысленно.
      if (hits == null) return null;
      if (hits.isEmpty) continue;

      final chosen = _pickHit(
        hits,
        artists: artists,
        wantTitleNorm: wantTitleNorm,
        hasVersionHints: hasVersionHints,
        cleanTitleEmpty: cleanTitleEmpty,
      );
      if (chosen == null) continue;

      final url = _songUrl(chosen);
      if (url == null || !seenUrls.add(url)) continue;
      final lyrics = await _fetchLyrics(url);
      if (lyrics != null) return lyrics;

      // Страница совпавшего хита не дала текста. Это почти всегда
      // instrumental/unreleased, а не промах матчинга; дальше не ходим.
      return null;
    }
    return null;
  }

  // ── Поиск ──────────────────────────────────────────────────────────────────

  /// `null` = остановить перебор (авторизация/лимит/сеть), пустой список = нет хитов.
  Future<List<Map<String, dynamic>>?> _search(String q) async {
    // Тот же лимит, что у Worker: длинный вариант пропускаем локально,
    // чтобы не тратить запрос и не останавливать перебор на 400.
    if (q.length > 200) {
      if (kDebugMode) {
        debugPrint('[GeniusLyrics] q length ${q.length} > 200 — skip');
      }
      return const <Map<String, dynamic>>[];
    }

    final viaWorker = _shareBaseUrl.isNotEmpty;
    final url = viaWorker ? '$_shareBaseUrl/api/genius/search' : _searchUrl;
    try {
      final response = await getWithShareGatewayFallback<dynamic>(
        _dio,
        url,
        queryParameters: {'q': q, 'per_page': _perPage},
        options: Options(
          headers: <String, String>{
            'Accept': 'application/json',
            if (!viaWorker) 'Authorization': 'Bearer $_token',
          },
        ),
      );
      final code = response.statusCode ?? 0;
      // 401/403/429, 404 (нет эндпоинта/страницы) и 5xx — дальше перебирать
      // варианты бессмысленно. Поиск текстов завершается штатным
      // «не найдено», без исключения.
      if (code == 401 ||
          code == 403 ||
          code == 404 ||
          code == 429 ||
          code >= 500) {
        if (kDebugMode) debugPrint('[GeniusLyrics] search HTTP $code — stop');
        return null;
      }
      if (code < 200 || code >= 300) {
        // Прочие 4xx: конкретный вариант запроса не подошёл, пробуем следующий.
        return const <Map<String, dynamic>>[];
      }

      // Genius иногда отдаёт JSON с content-type, который Dio не считает
      // JSON, и response.data остаётся строкой. Декодируем сами.
      Object? raw = response.data;
      if (raw is String && raw.trim().isNotEmpty) {
        try {
          raw = jsonDecode(raw);
        } catch (_) {
          return const <Map<String, dynamic>>[];
        }
      }
      final body = _asMap(raw);
      final responseMap = _asMap(body?['response']);
      final rawHits = responseMap?['hits'];
      final hits = <Map<String, dynamic>>[];
      if (rawHits is List) {
        for (final hit in rawHits) {
          final result = _asMap(_asMap(hit)?['result']);
          if (result != null) hits.add(result);
        }
      }
      if (kDebugMode) {
        debugPrint('[GeniusLyrics] q="$q" → ${hits.length} hits');
      }
      return hits;
    } on DioException catch (error) {
      final code = error.response?.statusCode ?? 0;
      // 400/413/422 — конкретный вариант запроса не подошёл (например,
      // превысил лимит Worker): пробуем следующий, не останавливая поиск.
      if (code == 400 || code == 413 || code == 422) {
        if (kDebugMode) {
          debugPrint('[GeniusLyrics] q="$q" → HTTP $code — next variant');
        }
        return const <Map<String, dynamic>>[];
      }
      // Таймаут/обрыв/недоступный Worker — без ошибки для UI.
      if (kDebugMode) {
        debugPrint('[GeniusLyrics] search failed: $error — stop');
      }
      return null;
    }
  }

  Map<String, dynamic>? _pickHit(
    List<Map<String, dynamic>> hits, {
    required List<String> artists,
    required String wantTitleNorm,
    required bool hasVersionHints,
    required bool cleanTitleEmpty,
  }) {
    Map<String, dynamic>? best;
    var bestScore = -1;
    final want = _norm(wantTitleNorm);

    for (final result in hits) {
      final state = result['lyrics_state'] as String?;
      if (state != null && state.isNotEmpty && state != 'complete') continue;
      if (result['instrumental'] == true) continue;
      if (!_artistMatches(result, artists)) continue;

      final titles = <String>[
        for (final key in const <String>[
          'title',
          'title_with_featured',
          'full_title',
        ])
          if (result[key] is String) result[key] as String,
      ];
      final titleOk = titles.any(
        (title) => _titleMatches(
          title,
          want,
          hasVersionHints: hasVersionHints,
          cleanTitleEmpty: cleanTitleEmpty,
        ),
      );
      if (!titleOk) continue;

      var score = 1;
      final apiTitleNorm = _norm((result['title'] as String?) ?? '');
      if (want.isNotEmpty && apiTitleNorm == want) score += 2;
      if (_exactArtist(result, artists)) score += 2;

      if (score > bestScore) {
        best = result;
        bestScore = score;
      }
    }
    return best;
  }

  /// Genius часто пишет «Проблемный ребёнок (A Problem Child)», а в метаданных
  /// трека — «Проблемный ребенок». Ё/Е и перевод в скобках не должны ломать
  /// совпадение, поэтому нормализуем ё→е и сравниваем ещё и по словам.
  static String _norm(String value) => ArtworkTitleUtils.normalize(
    value.replaceAll('ё', 'е').replaceAll('Ё', 'е'),
  );

  bool _titleMatches(
    String apiTitle,
    String want, {
    required bool hasVersionHints,
    required bool cleanTitleEmpty,
  }) {
    if (want.isEmpty) return true;
    final api = _norm(apiTitle);
    if (api == want) return true;

    // Запрос оригинала не должен получать текст ремикса/live/remaster: для
    // текстов песен неверная версия хуже, чем отсутствие результата.
    // Точное совпадение выше разрешено — там версия совпадает с запросом.
    if (!hasVersionHints &&
        ArtworkTitleUtils.extractVersionHints(
          apiTitle,
        ).versionHints.isNotEmpty) {
      return false;
    }

    if (want.length > 3 && api.contains(want)) return true;
    if (!hasVersionHints && api.length > 3 && want.contains(api)) return true;

    final wantWords = want.split(' ').where((w) => w.isNotEmpty).toSet();
    final apiWords = api.split(' ').where((w) => w.isNotEmpty).toSet();
    if (wantWords.isNotEmpty && wantWords.every(apiWords.contains)) return true;

    if (cleanTitleEmpty &&
        apiWords.isNotEmpty &&
        apiWords.every(wantWords.contains)) {
      return true;
    }
    return false;
  }

  /// Скобки нужно убрать ДО нормализации: normalize() выкидывает сами
  /// скобки, но оставляет их содержимое («TEEN (RUS)» → «teen rus»).
  static String _stripArtistParens(String value) =>
      value.replaceAll(RegExp(r'\s*\([^)]*\)\s*$'), '').trim();

  List<String> _splitArtists(String? artists) {
    if (artists == null) return const <String>[];
    return artists
        .split(',')
        .map((raw) => _norm(_stripArtistParens(raw)))
        .where((value) => value.isNotEmpty)
        .toList();
  }

  List<String> _apiArtists(Map<String, dynamic> result) {
    final out = <String>[];
    final primary = _asMap(result['primary_artist'])?['name'];
    if (primary is String) {
      final value = _norm(_stripArtistParens(primary));
      if (value.isNotEmpty) out.add(value);
    }
    final featured = result['featured_artists'];
    if (featured is List) {
      for (final entry in featured) {
        final name = _asMap(entry)?['name'];
        if (name is String) {
          final value = _norm(_stripArtistParens(name));
          if (value.isNotEmpty) out.add(value);
        }
      }
    }
    return out;
  }

  bool _artistMatches(Map<String, dynamic> result, List<String> want) {
    if (want.isEmpty ||
        want.any((w) => w == 'unknown' || w == 'various artists')) {
      return true;
    }
    final api = _apiArtists(result);
    for (final wanted in want) {
      if (wanted.isEmpty) continue;
      final wantedBase = _artistBase(_norm(wanted));
      final wantedWords = wantedBase
          .split(' ')
          .where((word) => word.isNotEmpty)
          .toList();
      for (final value in api) {
        final base = _artistBase(value);
        // Точное совпадение — самый надёжный признак.
        if (base == wantedBase) return true;
        // Многословного артиста Genius может дописать латиницей в скобках
        // («проблемный ребёнок (problemny rebenok)»). Одни слова по-прежнему
        // не сравниваем по contains, чтобы 'Artist' не матчил 'Other Artist'.
        if (wantedWords.length >= 2) {
          final apiWords = base
              .split(' ')
              .where((word) => word.isNotEmpty)
              .toSet();
          if (wantedWords.every(apiWords.contains)) return true;
        }
      }
    }
    return false;
  }

  static const Set<String> _articles = <String>{'the', 'a', 'an'};

  /// Убирает хвосты, которые Genius добавляет к имени артиста:
  /// `TEEN (RUS)` → `teen`, `Artist feat. X` → `artist`,
  /// `проблемный ребёнок (problemny rebenok)` → `проблемный ребенок`.
  /// Ведущий артикль не значим: метаданные «The Beatles» и Genius «Beatles»
  /// должны матчиться в обе стороны.
  static String _artistBase(String value) {
    var result = value
        .split(RegExp(r'\s+(?:feat|ft)\b.*', caseSensitive: false))
        .first
        .trim();
    result = result.replaceAll(RegExp(r'\s*\([^)]*\)\s*$'), '').trim();
    final words = result.split(' ');
    if (words.length > 1 && _articles.contains(words.first)) {
      result = words.skip(1).join(' ');
    }
    return result;
  }

  bool _exactArtist(Map<String, dynamic> result, List<String> want) {
    final api = _apiArtists(result);
    return want.any(
      (w) => api.any((a) => _artistBase(a) == _artistBase(_norm(w))),
    );
  }

  String? _songUrl(Map<String, dynamic> result) {
    final url = result['url'];
    if (url is String && url.trim().isNotEmpty) return url.trim();
    final id = result['id'];
    if (id is num) return 'https://genius.com/songs/${id.toInt()}';
    final path = result['path'];
    if (path is String && path.startsWith('/')) {
      return 'https://genius.com$path';
    }
    return null;
  }

  // ── Страница песни ─────────────────────────────────────────────────────────

  Future<Lyrics?> _fetchLyrics(String url) async {
    try {
      final response = await _dio.get<dynamic>(
        url,
        options: Options(
          responseType: ResponseType.plain,
          headers: <String, String>{
            'Accept':
                'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
            'Accept-Language': 'en-US,en;q=0.9',
          },
        ),
      );

      final code = response.statusCode ?? 0;
      if (code == 401 || code == 403 || code == 429 || code == 404) return null;
      if (code < 200 || code >= 300) throw GeniusLyricsException(code, url);

      final data = response.data;
      if (data is! String || data.trim().isEmpty) return null;
      final text = _extractLyricsText(data);
      if (text.isEmpty) return null;

      final parsed = Lyrics.parse(text, provider: 'Genius');
      if (parsed == null || parsed.instrumental || parsed.isEmpty) return null;

      // Genius — источник только обычного текста, даже если на странице
      // случайно оказались LRC-метки.
      return Lyrics(lines: parsed.lines, synced: false, provider: 'Genius');
    } on DioException catch (error) {
      final code = error.response?.statusCode ?? 0;
      if (code == 401 || code == 403 || code == 429 || code == 404) return null;
      throw GeniusLyricsException(code, url);
    } on GeniusLyricsException {
      rethrow;
    } catch (error) {
      if (kDebugMode) debugPrint('[GeniusLyrics] parse failed: $error');
      return null;
    }
  }

  /// Склеивает все непустые контейнеры текста в порядке DOM.
  String _extractLyricsText(String html) {
    final document = parse(html);
    final divs = document.querySelectorAll('div');

    // Проверяем атрибуты напрямую: package:html отдаёт значения без кавычек,
    // а селекторы вида [attr="true"] в этой версии работают ненадёжно.
    final groups = <List<Element>>[
      divs.where((e) => _isTrueAttr(e, 'data-lyrics-container')).toList(),
      document.querySelectorAll('.lyrics'),
      divs.where((e) => e.className.contains('Lyrics__Container')).toList(),
    ];

    for (final group in groups) {
      final buffer = StringBuffer();
      for (final element in group) {
        _removeExcluded(element);
        final part = StringBuffer();
        _collectText(element, part);
        final clean = _cleanPart(part.toString());
        if (clean.isEmpty) continue;
        if (buffer.isNotEmpty) buffer.write('\n\n');
        buffer.write(clean);
      }
      if (buffer.toString().trim().isNotEmpty) return buffer.toString();
    }
    return '';
  }

  static bool _isTrueAttr(Element element, String name) =>
      (element.attributes[name] ?? '').toLowerCase() == 'true';

  void _removeExcluded(Element element) {
    final excluded = element
        .querySelectorAll('*')
        .where((child) => _isTrueAttr(child, 'data-exclude-from-selection'));
    for (final child in excluded.toList()) {
      child.remove();
    }
  }

  static const Set<String> _blockTags = <String>{
    'div',
    'p',
    'li',
    'section',
    'article',
    'blockquote',
    'h1',
    'h2',
    'h3',
    'h4',
    'h5',
    'h6',
    'ul',
    'ol',
  };
  static const Set<String> _skipTags = <String>{
    'script',
    'style',
    'svg',
    'button',
    'noscript',
  };

  void _collectText(Node node, StringBuffer out) {
    if (node is Text) {
      out.write(node.text);
      return;
    }
    if (node is! Element) return;
    final tag = node.localName;
    if (tag == null || _skipTags.contains(tag)) return;
    if (tag == 'br') {
      out.write('\n');
      return;
    }
    final block = _blockTags.contains(tag);
    if (block) out.write('\n');
    for (final child in node.nodes) {
      _collectText(child, out);
    }
    if (block) out.write('\n');
  }

  String _cleanPart(String raw) {
    final lines = <String>[];
    for (final line in raw.replaceAll('\u00a0', ' ').split('\n')) {
      final value = line.trim();
      if (isLyricsSectionTag(value)) continue;
      lines.add(value);
    }
    while (lines.isNotEmpty && lines.first.isEmpty) {
      lines.removeAt(0);
    }
    while (lines.isNotEmpty && lines.last.isEmpty) {
      lines.removeLast();
    }
    return lines.join('\n');
  }

  static Map<String, dynamic>? _asMap(Object? value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return Map<String, dynamic>.from(value);
    return null;
  }
}
