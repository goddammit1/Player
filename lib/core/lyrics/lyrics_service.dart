// lib/core/lyrics/lyrics_service.dart
//
// Поиск текста песни по публичным API: LRCLIB как основной источник,
// lrcmux как запасной. Знаки препинания из обычного текста совмещаются
// с синхронизированными строками запасного источника.
//
// Кэш:
//  • память — до 24 результатов (LRU);
//  • диск — JSON в <cache>/lyrics/<md5(key)>.json;
//  • ошибки и «не найдено» не сохраняются;
//  • одинаковые запросы в полёте объединяются.

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../platform/app_paths.dart';
import 'genius_lyrics.dart';
import 'lyrics.dart';
import 'lyrics_query.dart';

/// Результат поиска. [loading] используется только UI до ответа сервиса.
enum LyricsFetchStatus { loading, ok, notFound, error }

/// Найденный текст либо причина, по которой его нет.
class LyricsFetchResult {
  const LyricsFetchResult._(this.status, this.lyrics);

  const LyricsFetchResult.ok(Lyrics lyrics)
    : this._(LyricsFetchStatus.ok, lyrics);

  const LyricsFetchResult.notFound() : this._(LyricsFetchStatus.notFound, null);

  const LyricsFetchResult.error() : this._(LyricsFetchStatus.error, null);

  final LyricsFetchStatus status;
  final Lyrics? lyrics;
}

/// Интерфейс для UI и подмен в тестах.
abstract class LyricsRepository {
  Future<LyricsFetchResult> fetch(LyricsQuery query);
}

/// HTTP-транспорт и кэширование поиска текстов.
class LyricsService implements LyricsRepository {
  LyricsService({
    Dio? dio,
    Future<Directory?> Function()? cacheDirectory,
    String userAgent = _defaultUserAgent,
    GeniusLyricsRepository? genius,
  }) : _dio = dio ?? _createDio(userAgent),
       _cacheDirectory = cacheDirectory ?? _platformCacheDirectory {
    _genius = genius ?? GeniusLyricsSource(dio: _dio);
  }

  static const String _lrclibGet = 'https://lrclib.net/api/get';
  static const String _lrclibSearch = 'https://lrclib.net/api/search';
  static const String _lrcmuxGet = 'https://api.lrcmux.dev/get';
  static const String _lrclibName = 'LRCLIB';
  static const int _version = 3;
  static const int _memoryLimit = 24;
  static const int _alignWindow = 4;
  static const double _minAligned = 0.9;
  static const String _defaultUserAgent =
      'Player/4.1.0 (Flutter; lyrics; +https://github.com/goddammit1/Player)';

  static final RegExp _nonWord = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

  final Dio _dio;
  final Future<Directory?> Function() _cacheDirectory;

  /// Genius — последний fallback только для plain-текстов.
  late final GeniusLyricsRepository _genius;

  final Map<String, Lyrics> _memory = <String, Lyrics>{};
  final Queue<String> _recent = Queue<String>();
  final Map<String, Completer<LyricsFetchResult>> _inFlight =
      <String, Completer<LyricsFetchResult>>{};

  Directory? _resolvedDir;
  Future<Directory?>? _dirFuture;
  Future<void> _writeChain = Future<void>.value();

  /// Ожидание фоновых записей дискового кэша (используется в тестах).
  @visibleForTesting
  Future<void> get cacheWriteDone => _writeChain;

  /// Размер и количество файлов дискового кэша текстов.
  Future<({int bytes, int count})> cacheStats() async {
    try {
      final dir = await _cacheFolder();
      if (dir == null) return (bytes: 0, count: 0);
      var bytes = 0;
      var count = 0;
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is File) {
          bytes += (await entity.stat()).size;
          count++;
        }
      }
      return (bytes: bytes, count: count);
    } catch (_) {
      return (bytes: 0, count: 0);
    }
  }

  /// Очищает память и все сохранённые тексты на диске.
  Future<void> clearCache() async {
    // Не даём отложенной записи восстановить файлы после очистки.
    try {
      await _writeChain;
    } catch (_) {}
    _memory.clear();
    _recent.clear();
    try {
      final dir = await _cacheFolder();
      if (dir == null) return;
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is File) await entity.delete();
      }
    } catch (_) {}
  }

  @override
  Future<LyricsFetchResult> fetch(LyricsQuery query) {
    if (!query.valid) {
      return Future<LyricsFetchResult>.value(
        const LyricsFetchResult.notFound(),
      );
    }

    final key = query.key;
    final cached = _fromMemory(key);
    if (cached != null) {
      return Future<LyricsFetchResult>.value(LyricsFetchResult.ok(cached));
    }

    final active = _inFlight[key];
    if (active != null) return active.future;

    final completer = Completer<LyricsFetchResult>();
    _inFlight[key] = completer;
    _resolve(key, query).then(
      (result) {
        _inFlight.remove(key);
        if (!completer.isCompleted) completer.complete(result);
      },
      onError: (Object error) {
        _inFlight.remove(key);
        debugPrint('Lyrics: unexpected failure: $error');
        if (!completer.isCompleted) {
          completer.complete(const LyricsFetchResult.error());
        }
      },
    );
    return completer.future;
  }

  Lyrics? _fromMemory(String key) {
    final value = _memory[key];
    if (value != null) {
      _recent
        ..remove(key)
        ..addLast(key);
    }
    return value;
  }

  void _toMemory(String key, Lyrics lyrics) {
    _memory[key] = lyrics;
    _recent
      ..remove(key)
      ..addLast(key);
    while (_recent.length > _memoryLimit) {
      _memory.remove(_recent.removeFirst());
    }
  }

  Future<LyricsFetchResult> _resolve(String key, LyricsQuery query) async {
    final disk = await _readDisk(key);
    if (disk != null) {
      _toMemory(key, disk);
      return LyricsFetchResult.ok(disk);
    }

    var transportFailed = false;

    LyricsHit? primary;
    try {
      primary = await _askLrclib(query);
    } catch (error) {
      transportFailed = true;
      debugPrint('Lyrics: LRCLIB request failed: $error');
    }

    Lyrics? chosen;
    if (primary != null &&
        (primary.lyrics.synced || primary.lyrics.instrumental)) {
      chosen = primary.lyrics;
    } else {
      LyricsHit? secondary;
      try {
        secondary = await _askLrcmux(query);
      } catch (error) {
        transportFailed = true;
        debugPrint('Lyrics: lrcmux request failed: $error');
      }

      if (secondary != null && (secondary.lyrics.synced || primary == null)) {
        chosen = secondary.lyrics;
        if (primary != null && secondary.lyrics.synced) {
          final merged = _mergePunctuation(secondary.lyrics, primary.lyrics);
          if (merged != null) chosen = merged;
        }
      } else if (primary != null) {
        chosen = primary.lyrics;
      }
    }

    // Genius идёт последним и только когда остальные источники ничего не
    // дали. Если хоть какой-то текст уже найден — лишний запрос не делаем.
    if (chosen == null) {
      try {
        final genius = await _genius.fetch(query);
        if (genius != null && !genius.instrumental && !genius.isEmpty) {
          // Genius не умеет синхронизировать: даже фейк не должен вернуть
          // synced-результат в этот слой.
          chosen = genius.synced ? _asPlain(genius) : genius;
        }
      } catch (error) {
        transportFailed = true;
        debugPrint('Lyrics: Genius request failed: $error');
      }
    }

    if (chosen == null) {
      return transportFailed
          ? const LyricsFetchResult.error()
          : const LyricsFetchResult.notFound();
    }

    final resultLyrics = chosen;
    _toMemory(key, resultLyrics);
    // Найденный текст кэшируется независимо от того, упал ли другой
    // источник: resultLyrics уже валиден, а отказ второго апстрима не
    // должен лишать пользователя офлайн-доступа к найденному. Флаг
    // transportFailed влияет только на choice error/notFound, когда
    // ни один источник не дал результата (см. выше).
    _writeChain = _writeChain.then((_) => _writeDisk(key, resultLyrics));
    return LyricsFetchResult.ok(resultLyrics);
  }

  // ── LRCLIB ────────────────────────────────────────────────────────────────

  Future<LyricsHit?> _askLrclib(LyricsQuery query) async {
    final title = query.title;
    if (title == null) return null;

    if (query.artist != null) {
      final response = await _json(_lrclibGet, {
        'artist_name': query.artist,
        'track_name': title,
        if (query.album != null) 'album_name': query.album,
        if (query.durationSeconds > 0) 'duration': query.durationSeconds,
      });
      final hit = _fromLrclib(response);
      if (hit != null) return hit;
    }

    final response = await _json(_lrclibSearch, {
      'track_name': title,
      if (query.artist != null) 'artist_name': query.artist,
    });
    if (response is! List) return null;

    LyricsHit? best;
    var bestScore = -1000000;
    for (final entry in response) {
      final hit = _fromLrclib(entry);
      if (hit == null) continue;

      var score = hit.lyrics.synced ? 40 : 0;
      final object = _asMap(entry);
      final duration = (object?['duration'] as num?)?.round();
      if (query.durationSeconds > 0 && duration != null) {
        final diff = (duration - query.durationSeconds).abs();
        score -= diff <= 3 ? diff : 20 + math.min(diff, 60);
      }
      if (best == null || score > bestScore) {
        best = hit;
        bestScore = score;
      }
    }
    return best;
  }

  LyricsHit? _fromLrclib(Object? raw) {
    final object = _asMap(raw);
    if (object == null) return null;

    if (object['instrumental'] == true) {
      return LyricsHit(Lyrics.instrumental(provider: _lrclibName));
    }

    final timed = Lyrics.parse(
      _string(object['syncedLyrics']),
      provider: _lrclibName,
    );
    if (timed != null && timed.synced) return LyricsHit(timed);

    final plain = Lyrics.parse(
      _string(object['plainLyrics']),
      provider: _lrclibName,
    );
    if (plain != null) return LyricsHit(plain);

    return timed == null ? null : LyricsHit(timed);
  }

  // ── lrcmux ────────────────────────────────────────────────────────────────

  Future<LyricsHit?> _askLrcmux(LyricsQuery query) async {
    final title = query.title;
    if (title == null) return null;

    final response = await _json(_lrcmuxGet, {
      'title': title,
      'level': 'line',
      'format': 'json',
      if (query.artist != null) 'artist': query.artist,
      if (query.album != null) 'album': query.album,
      if (query.durationSeconds > 0) 'duration': query.durationSeconds,
    });
    final object = _asMap(response);
    if (object == null) return null;

    final track = _asMap(object['track']);
    if (query.durationSeconds > 0 && track != null) {
      final duration = (track['duration'] as num?)?.toInt() ?? 0;
      if (duration > 0 && (duration - query.durationSeconds).abs() > 5) {
        return null;
      }
    }

    final meta = _asMap(object['meta']);
    final source = meta == null ? null : _asMap(meta['source']);
    final sourceName = source == null ? null : _string(source['name']);
    final provider = sourceName == null ? 'lrcmux' : 'lrcmux · $sourceName';

    if (meta != null && meta['instrumental'] == true) {
      return LyricsHit(Lyrics.instrumental(provider: provider));
    }

    final lines = object['lines'];
    if (lines is! List || lines.isEmpty) return null;

    final timed = meta != null && meta['level'] != 'none';
    final buffer = StringBuffer();
    for (final entry in lines) {
      final line = _asMap(entry);
      if (line == null) continue;
      if (timed) {
        final start = math.max(0, (line['start'] as num?)?.toInt() ?? 0);
        buffer.write(_stamp(start));
      }
      buffer
        ..write(line['text'] ?? '')
        ..write('\n');
    }

    final lyrics = Lyrics.parse(buffer.toString(), provider: provider);
    return lyrics == null ? null : LyricsHit(lyrics);
  }

  /// Добавляет знаки препинания обычного текста к словам синхронного.
  ///
  /// Регистр остаётся от синхронного текста; если совпало менее 90% слов,
  /// результат не используется — лучше оставить исходный вариант.
  Lyrics? _mergePunctuation(Lyrics timed, Lyrics plain) {
    final entries = <_PlainWord>[];
    for (final line in plain.lines) {
      for (final word in line.text.split(RegExp(r'\s+'))) {
        final key = _wordKey(word);
        if (key.isEmpty) continue;
        final punctuation = StringBuffer();
        for (final match in _nonWord.allMatches(word)) {
          punctuation.write(match.group(0));
        }
        entries.add(_PlainWord(key, punctuation.toString()));
      }
    }
    if (entries.isEmpty) return null;

    var cursor = 0;
    var total = 0;
    var matched = 0;
    final out = <LyricsLine>[];

    for (final line in timed.lines) {
      final words = <String>[];
      for (final word in line.text.split(RegExp(r'\s+'))) {
        if (word.isEmpty) continue;
        final key = _wordKey(word);
        if (key.isEmpty) {
          words.add(word);
          continue;
        }
        total++;
        final limit = math.min(cursor + _alignWindow, entries.length);
        var found = -1;
        for (var i = cursor; i < limit; i++) {
          if (entries[i].key == key) {
            found = i;
            break;
          }
        }
        if (found < 0) {
          words.add(word);
          continue;
        }
        matched++;
        words.add('$word${entries[found].punctuation}');
        cursor = found + 1;
      }
      out.add(LyricsLine(time: line.time, text: words.join(' ')));
    }

    if (total == 0 || matched < total * _minAligned) return null;
    return Lyrics(
      lines: out,
      synced: true,
      source: timed.source,
      provider: '${timed.provider} + $_lrclibName',
    );
  }

  static String _wordKey(String value) {
    return value.toLowerCase().replaceAll(_nonWord, '');
  }

  /// Принудительно делает результат plain (страховка от фейков/будущих
  /// источников, которые могут вернуть тайминги вместо Genius-текста).
  static Lyrics _asPlain(Lyrics lyrics) {
    return Lyrics(
      lines: lyrics.lines,
      synced: false,
      source: lyrics.source,
      provider: lyrics.provider,
    );
  }

  // ── HTTP ──────────────────────────────────────────────────────────────────

  static Dio _createDio(String userAgent) {
    return Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 15),
        sendTimeout: const Duration(seconds: 10),
        headers: {'Accept': 'application/json', 'User-Agent': userAgent},
      ),
    );
  }

  Future<Object?> _json(String url, Map<String, dynamic> params) async {
    try {
      final response = await _dio.get<Object?>(url, queryParameters: params);
      final code = response.statusCode ?? 0;
      if (code == 404) return null;
      if (code < 200 || code >= 300) {
        throw LyricsHttpException(code, url);
      }
      final data = response.data;
      if (data is String) {
        return data.isEmpty ? null : jsonDecode(data);
      }
      return data;
    } on DioException catch (error) {
      if (error.response?.statusCode == 404) return null;
      rethrow;
    }
  }

  static Map<String, dynamic>? _asMap(Object? value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return Map<String, dynamic>.from(value);
    return null;
  }

  static String? _string(Object? value) {
    if (value is! String || value.isEmpty) return null;
    return value;
  }

  static String _stamp(int milliseconds) {
    final value = math.max(0, milliseconds);
    final minutes = value ~/ 60000;
    final seconds = (value ~/ 1000) % 60;
    final hundredths = (value % 1000) ~/ 10;
    return '[${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}.'
        '${hundredths.toString().padLeft(2, '0')}]';
  }

  // ── Дисковый кэш ──────────────────────────────────────────────────────────

  static Future<Directory?> _platformCacheDirectory() async {
    try {
      return await AppPaths.cacheDir();
    } catch (error) {
      debugPrint('Lyrics: cache directory unavailable: $error');
      return null;
    }
  }

  Future<Directory?> _cacheFolder() {
    return _dirFuture ??= _prepareCacheFolder();
  }

  Future<Directory?> _prepareCacheFolder() async {
    try {
      final base = await _cacheDirectory();
      if (base == null) return null;
      final folder = Directory(p.join(base.path, 'lyrics'));
      if (!await folder.exists()) await folder.create(recursive: true);
      _resolvedDir = folder;
    } catch (error) {
      debugPrint('Lyrics: cache folder init failed: $error');
    }
    return _resolvedDir;
  }

  Future<File?> _cacheFile(String key) async {
    final folder = await _cacheFolder();
    if (folder == null) return null;
    return File(p.join(folder.path, '${md5.convert(utf8.encode(key))}.json'));
  }

  Future<Lyrics?> _readDisk(String key) async {
    try {
      final file = await _cacheFile(key);
      if (file == null || !await file.exists()) return null;
      final object = _asMap(jsonDecode(await file.readAsString()));
      if (object == null) return null;

      final version = (object['v'] as num?)?.toInt() ?? 1;
      if (version < 2) return null;
      final provider = object['provider'] as String? ?? _lrclibName;
      if (version < _version && provider != _lrclibName) return null;

      if (object['instrumental'] == true) {
        return Lyrics.instrumental(provider: provider);
      }
      return Lyrics.parse(object['text'] as String?, provider: provider);
    } catch (error) {
      debugPrint('Lyrics: cache read failed: $error');
      return null;
    }
  }

  Future<void> _writeDisk(String key, Lyrics lyrics) async {
    try {
      final file = await _cacheFile(key);
      if (file == null) return;
      final payload = <String, dynamic>{
        'v': _version,
        'provider': lyrics.provider,
        'instrumental': lyrics.instrumental,
        'text': lyrics.toText(),
      };
      await file.writeAsString(jsonEncode(payload), flush: true);
    } catch (error) {
      debugPrint('Lyrics: cache write failed: $error');
    }
  }

  /// Закрывает HTTP-клиент; вызывается провайдером при уничтожении.
  void dispose() {
    _dio.close(force: true);
  }
}

class LyricsHit {
  const LyricsHit(this.lyrics);

  final Lyrics lyrics;
}

class _PlainWord {
  const _PlainWord(this.key, this.punctuation);

  final String key;
  final String punctuation;
}

class LyricsHttpException implements Exception {
  const LyricsHttpException(this.statusCode, this.url);

  final int statusCode;
  final String url;

  @override
  String toString() => 'LyricsHttpException($statusCode, $url)';
}
