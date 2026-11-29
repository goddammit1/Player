// Тесты онлайн-поиска текстов: LRCLIB → lrcmux, выравнивание пунктуации,
// память/диск/дедупликация запросов.

import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http_mock_adapter/http_mock_adapter.dart';
import 'package:path/path.dart' as p;
import 'package:player/core/lyrics/genius_lyrics.dart';
import 'package:player/core/lyrics/lyrics.dart';
import 'package:player/core/lyrics/lyrics_query.dart';
import 'package:player/core/lyrics/lyrics_service.dart';

const _lrclibGet = 'https://lrclib.net/api/get';
const _lrclibSearch = 'https://lrclib.net/api/search';
const _lrcmux = 'https://api.lrcmux.dev/get';

class _FakeGenius implements GeniusLyricsRepository {
  _FakeGenius({this.result, this.error});

  Lyrics? result;
  Object? error;
  int calls = 0;

  @override
  Future<Lyrics?> fetch(LyricsQuery query) async {
    calls++;
    if (error != null) throw error!;
    return result;
  }
}

LyricsQuery _query({int seconds = 200}) {
  return LyricsQuery(
    artist: 'Artist',
    title: 'Song',
    album: 'Album',
    duration: Duration(seconds: seconds),
  );
}

Map<String, dynamic> _syncedBody() {
  return {
    'trackName': 'Song',
    'artistName': 'Artist',
    'duration': 200,
    'instrumental': false,
    'plainLyrics': 'Hello\nWorld',
    'syncedLyrics': '[00:01.00]Hello\n[00:05.00]World',
  };
}

Map<String, dynamic> _lrcmuxBody({
  int duration = 200,
  String level = 'line',
  List<Map<String, dynamic>> lines = const [
    {'start': 1000, 'text': 'hello world'},
    {'start': 5000, 'text': 'second line'},
  ],
}) {
  return {
    'track': {'duration': duration},
    'meta': {
      'level': level,
      'instrumental': false,
      'source': {'name': 'QQ Music'},
    },
    'lines': lines,
  };
}

void main() {
  late Dio dio;
  late DioAdapter adapter;
  late LyricsService service;

  setUp(() {
    dio = Dio();
    adapter = DioAdapter(dio: dio);
    service = LyricsService(
      dio: dio,
      cacheDirectory: () async => null,
      genius: _FakeGenius(),
    );
  });

  tearDown(() {
    service.dispose();
  });

  group('LRCLIB', () {
    test('synced-текст возвращается без fallback-запроса', () async {
      adapter.onGet(_lrclibGet, (server) => server.reply(200, _syncedBody()));

      final result = await service.fetch(_query());

      expect(result.status, LyricsFetchStatus.ok);
      expect(result.lyrics!.synced, isTrue);
      expect(result.lyrics!.provider, 'LRCLIB');
      expect(result.lyrics!.lines.map((line) => line.text), ['Hello', 'World']);
      expect(result.lyrics!.lines[1].time, const Duration(seconds: 5));
    });

    test('instrumental-трек', () async {
      adapter.onGet(
        _lrclibGet,
        (server) => server.reply(200, {'instrumental': true}),
      );

      final result = await service.fetch(_query());

      expect(result.status, LyricsFetchStatus.ok);
      expect(result.lyrics!.instrumental, isTrue);
      expect(result.lyrics!.provider, 'LRCLIB');
    });

    test('search выбирает synced-вариант среди plain', () async {
      adapter.onGet(
        _lrclibGet,
        (server) => server.reply(404, {'message': 'not found'}),
      );
      adapter.onGet(
        _lrclibSearch,
        (server) => server.reply(200, [
          {'duration': 200, 'plainLyrics': 'Plain only'},
          _syncedBody(),
        ]),
      );

      final result = await service.fetch(_query());

      expect(result.status, LyricsFetchStatus.ok);
      expect(result.lyrics!.synced, isTrue);
      expect(result.lyrics!.lines.first.text, 'Hello');
    });

    test('ошибка сети при LRCLIB и пустой lrcmux — error', () async {
      adapter.onGet(
        _lrclibGet,
        (server) => server.reply(500, {'message': 'boom'}),
      );
      adapter.onGet(
        _lrcmux,
        (server) => server.reply(404, {'message': 'not found'}),
      );

      final result = await service.fetch(_query());

      expect(result.status, LyricsFetchStatus.error);
    });
  });

  group('lrcmux fallback', () {
    test('используется, когда LRCLIB не нашёл текст', () async {
      adapter.onGet(
        _lrclibGet,
        (server) => server.reply(404, {'message': 'not found'}),
      );
      adapter.onGet(
        _lrclibSearch,
        (server) => server.reply(404, {'message': 'not found'}),
      );
      adapter.onGet(_lrcmux, (server) => server.reply(200, _lrcmuxBody()));

      final result = await service.fetch(_query());

      expect(result.status, LyricsFetchStatus.ok);
      expect(result.lyrics!.synced, isTrue);
      expect(result.lyrics!.provider, 'lrcmux · QQ Music');
      expect(result.lyrics!.lines.first.text, 'hello world');
      expect(result.lyrics!.lines.first.time, const Duration(seconds: 1));
    });

    test(
      'пунктуация plain-текста LRCLIB переносится на synced (регистр — от synced)',
      () async {
        adapter.onGet(
          _lrclibGet,
          (server) => server.reply(200, {
            'duration': 200,
            'plainLyrics': 'Hello, World!\nSecond line.',
            'syncedLyrics': null,
          }),
        );
        adapter.onGet(_lrcmux, (server) => server.reply(200, _lrcmuxBody()));

        final result = await service.fetch(_query());

        expect(result.status, LyricsFetchStatus.ok);
        expect(result.lyrics!.synced, isTrue);
        // Знаки препинания берутся из обычного текста, регистр — из
        // синхронизированного (поэтому «hello, world!» в нижнем регистре).
        expect(result.lyrics!.lines.map((line) => line.text), [
          'hello, world!',
          'second line.',
        ]);
        expect(result.lyrics!.provider, 'lrcmux · QQ Music + LRCLIB');
      },
    );

    test('слишком большая разница длительности — notFound', () async {
      adapter.onGet(
        _lrclibGet,
        (server) => server.reply(404, {'message': 'not found'}),
      );
      adapter.onGet(
        _lrclibSearch,
        (server) => server.reply(404, {'message': 'not found'}),
      );
      adapter.onGet(
        _lrcmux,
        (server) => server.reply(200, _lrcmuxBody(duration: 300)),
      );

      final result = await service.fetch(_query());

      expect(result.status, LyricsFetchStatus.notFound);
    });
  });

  group('Genius fallback (plain only)', () {
    Lyrics geniusLyrics({bool synced = false}) {
      return Lyrics(
        lines: <LyricsLine>[
          LyricsLine(time: Duration.zero, text: 'Genius line'),
        ],
        synced: synced,
        provider: 'Genius',
      );
    }

    test('используется, когда LRCLIB и lrcmux ничего не нашли', () async {
      final genius = _FakeGenius(result: geniusLyrics());
      service = LyricsService(
        dio: dio,
        cacheDirectory: () async => null,
        genius: genius,
      );
      adapter.onGet(_lrclibGet, (server) => server.reply(404, {}));
      adapter.onGet(_lrclibSearch, (server) => server.reply(404, []));
      adapter.onGet(_lrcmux, (server) => server.reply(404, {}));

      final result = await service.fetch(_query());

      expect(result.status, LyricsFetchStatus.ok);
      expect(result.lyrics!.synced, isFalse);
      expect(result.lyrics!.provider, 'Genius');
      expect(genius.calls, 1);
    });

    test('synced-текст LRCLIB не дёргает Genius', () async {
      final genius = _FakeGenius(result: geniusLyrics());
      service = LyricsService(
        dio: dio,
        cacheDirectory: () async => null,
        genius: genius,
      );
      adapter.onGet(_lrclibGet, (server) => server.reply(200, _syncedBody()));

      final result = await service.fetch(_query());

      expect(result.status, LyricsFetchStatus.ok);
      expect(result.lyrics!.synced, isTrue);
      expect(genius.calls, 0);
    });

    test('plain-текст LRCLIB не заменяется Genius', () async {
      final genius = _FakeGenius(result: geniusLyrics());
      service = LyricsService(
        dio: dio,
        cacheDirectory: () async => null,
        genius: genius,
      );
      adapter.onGet(
        _lrclibGet,
        (server) => server.reply(200, {
          'plainLyrics': 'Hello\nWorld',
          'syncedLyrics': null,
        }),
      );
      adapter.onGet(_lrcmux, (server) => server.reply(404, {}));

      final result = await service.fetch(_query());

      expect(result.status, LyricsFetchStatus.ok);
      expect(result.lyrics!.provider, 'LRCLIB');
      expect(genius.calls, 0);
    });

    test(
      'Genius не может вернуть synced — результат понижается до plain',
      () async {
        final genius = _FakeGenius(result: geniusLyrics(synced: true));
        service = LyricsService(
          dio: dio,
          cacheDirectory: () async => null,
          genius: genius,
        );
        adapter.onGet(_lrclibGet, (server) => server.reply(404, {}));
        adapter.onGet(_lrclibSearch, (server) => server.reply(404, []));
        adapter.onGet(_lrcmux, (server) => server.reply(404, {}));

        final result = await service.fetch(_query());

        expect(result.status, LyricsFetchStatus.ok);
        expect(result.lyrics!.synced, isFalse);
      },
    );

    test('ошибка Genius без текстов даёт error', () async {
      final genius = _FakeGenius(
        error: const GeniusLyricsException(
          500,
          'https://api.genius.com/search',
        ),
      );
      service = LyricsService(
        dio: dio,
        cacheDirectory: () async => null,
        genius: genius,
      );
      adapter.onGet(_lrclibGet, (server) => server.reply(404, {}));
      adapter.onGet(_lrclibSearch, (server) => server.reply(404, []));
      adapter.onGet(_lrcmux, (server) => server.reply(404, {}));

      expect((await service.fetch(_query())).status, LyricsFetchStatus.error);
    });

    test('Genius без результата даёт notFound', () async {
      final genius = _FakeGenius();
      service = LyricsService(
        dio: dio,
        cacheDirectory: () async => null,
        genius: genius,
      );
      adapter.onGet(_lrclibGet, (server) => server.reply(404, {}));
      adapter.onGet(_lrclibSearch, (server) => server.reply(404, []));
      adapter.onGet(_lrcmux, (server) => server.reply(404, {}));

      expect(
        (await service.fetch(_query())).status,
        LyricsFetchStatus.notFound,
      );
    });

    test('результат Genius кэшируется и не запрашивается повторно', () async {
      final genius = _FakeGenius(result: geniusLyrics());
      service = LyricsService(
        dio: dio,
        cacheDirectory: () async => null,
        genius: genius,
      );
      adapter.onGet(_lrclibGet, (server) => server.reply(404, {}));
      adapter.onGet(_lrclibSearch, (server) => server.reply(404, []));
      adapter.onGet(_lrcmux, (server) => server.reply(404, {}));

      await service.fetch(_query());
      final second = await service.fetch(_query());

      expect(genius.calls, 1);
      expect(second.lyrics!.provider, 'Genius');
    });
  });

  group('кэш и дедупликация', () {
    test('память: повторный запрос не идёт в сеть', () async {
      var calls = 0;
      adapter.onGet(_lrclibGet, (server) {
        return server.replyCallback(200, (_) {
          calls++;
          return _syncedBody();
        });
      });

      final first = await service.fetch(_query());
      final second = await service.fetch(_query());

      expect(calls, 1);
      expect(first.lyrics, same(second.lyrics));
    });

    test('одновременные запросы объединяются в один', () async {
      var calls = 0;
      adapter.onGet(_lrclibGet, (server) {
        return server.replyCallback(200, (_) {
          calls++;
          return _syncedBody();
        });
      });

      final results = await Future.wait([
        service.fetch(_query()),
        service.fetch(_query()),
        service.fetch(_query()),
      ]);

      expect(calls, 1);
      expect(
        results.every((result) => result.status == LyricsFetchStatus.ok),
        isTrue,
      );
    });

    test('notFound не кэшируется', () async {
      var gets = 0;
      var searches = 0;
      var fallbacks = 0;
      // Счётчики — внутри replyCallback: колбэк onGet вызывается один раз
      // при регистрации мока, а не на каждый запрос.
      adapter.onGet(_lrclibGet, (server) {
        return server.replyCallback(404, (_) {
          gets++;
          return {'message': 'not found'};
        });
      });
      adapter.onGet(_lrclibSearch, (server) {
        return server.replyCallback(404, (_) {
          searches++;
          return {'message': 'not found'};
        });
      });
      adapter.onGet(_lrcmux, (server) {
        return server.replyCallback(404, (_) {
          fallbacks++;
          return {'message': 'not found'};
        });
      });

      expect(
        (await service.fetch(_query())).status,
        LyricsFetchStatus.notFound,
      );
      expect(
        (await service.fetch(_query())).status,
        LyricsFetchStatus.notFound,
      );

      expect(gets, 2);
      expect(searches, 2);
      expect(fallbacks, 2);
    });

    test('cacheStats/clearCache: размер и удаление файлов', () async {
      final temp = await Directory.systemTemp.createTemp('lyrics_clear_test_');
      addTearDown(() async {
        if (await temp.exists()) await temp.delete(recursive: true);
      });
      final file = File(p.join(temp.path, 'lyrics', 'one.json'))
        ..createSync(recursive: true)
        ..writeAsStringSync('{}');
      final service = LyricsService(dio: dio, cacheDirectory: () async => temp);
      addTearDown(service.dispose);

      final stats = await service.cacheStats();
      expect(stats.count, 1);
      expect(stats.bytes, greaterThan(0));

      await service.clearCache();
      expect(file.existsSync(), isFalse);
      expect((await service.cacheStats()).count, 0);
    });

    test('диск: сохранённый текст с тегами читается без тегов', () async {
      final temp = await Directory.systemTemp.createTemp('lyrics_tags_cache_');
      addTearDown(() async {
        if (await temp.exists()) await temp.delete(recursive: true);
      });

      final first = LyricsService(
        dio: dio,
        cacheDirectory: () async => temp,
        genius: _FakeGenius(),
      );
      addTearDown(first.dispose);
      adapter.onGet(_lrclibGet, (server) {
        return server.reply(200, <String, dynamic>{
          'plainLyrics': '[Chorus]\nHello\n[Verse 1]\nWorld',
          'syncedLyrics': null,
        });
      });
      adapter.onGet(
        _lrcmux,
        (server) => server.reply(404, <String, dynamic>{}),
      );

      final fetched = await first.fetch(_query());
      await first.cacheWriteDone;
      expect(fetched.lyrics!.lines.map((line) => line.text), <String>[
        'Hello',
        'World',
      ]);

      final second = LyricsService(
        dio: dio,
        cacheDirectory: () async => temp,
        genius: _FakeGenius(),
      );
      addTearDown(second.dispose);
      final cached = await second.fetch(_query());

      expect(cached.status, LyricsFetchStatus.ok);
      expect(cached.lyrics!.lines.map((line) => line.text), <String>[
        'Hello',
        'World',
      ]);
    });

    test('диск: второй экземпляр читает текст без сети', () async {
      final temp = await Directory.systemTemp.createTemp('lyrics_cache_test_');
      addTearDown(() async {
        if (await temp.exists()) await temp.delete(recursive: true);
      });

      final first = LyricsService(dio: dio, cacheDirectory: () async => temp);
      addTearDown(first.dispose);
      adapter.onGet(_lrclibGet, (server) => server.reply(200, _syncedBody()));

      final fetched = await first.fetch(_query());
      await first.cacheWriteDone;

      expect(fetched.status, LyricsFetchStatus.ok);
      final files = Directory(
        p.join(temp.path, 'lyrics'),
      ).listSync().whereType<File>().toList();
      expect(files, hasLength(1));

      final offlineDio = Dio();
      DioAdapter(dio: offlineDio);
      final second = LyricsService(
        dio: offlineDio,
        cacheDirectory: () async => temp,
      );
      addTearDown(second.dispose);

      final cached = await second.fetch(_query());

      expect(cached.status, LyricsFetchStatus.ok);
      expect(cached.lyrics!.synced, isTrue);
      expect(cached.lyrics!.provider, 'LRCLIB');
      expect(cached.lyrics!.lines.map((line) => line.text), ['Hello', 'World']);
    });

    test('диск: результат пишется, даже если второй источник упал', () async {
      final temp = await Directory.systemTemp.createTemp('lyrics_partial_');
      addTearDown(() async {
        if (await temp.exists()) await temp.delete(recursive: true);
      });

      final partial = LyricsService(dio: dio, cacheDirectory: () async => temp);
      addTearDown(partial.dispose);
      adapter.onGet(_lrclibGet, (server) {
        return server.reply(200, {
          'duration': 200,
          'plainLyrics': 'Hello\nWorld',
          'syncedLyrics': null,
        });
      });
      adapter.onGet(
        _lrcmux,
        (server) => server.reply(500, {'message': 'boom'}),
      );

      final fetched = await partial.fetch(_query());
      await partial.cacheWriteDone;

      expect(fetched.status, LyricsFetchStatus.ok);
      expect(fetched.lyrics!.synced, isFalse);
      final files = Directory(
        p.join(temp.path, 'lyrics'),
      ).listSync().whereType<File>().toList();
      expect(files, hasLength(1));

      // Свежий экземпляр без сети читает сохранённый результат с диска.
      final offlineDio = Dio();
      DioAdapter(dio: offlineDio);
      final offline = LyricsService(
        dio: offlineDio,
        cacheDirectory: () async => temp,
      );
      addTearDown(offline.dispose);
      final cached = await offline.fetch(_query());

      expect(cached.status, LyricsFetchStatus.ok);
      expect(cached.lyrics!.lines.map((line) => line.text), ['Hello', 'World']);
    });
  });
}
