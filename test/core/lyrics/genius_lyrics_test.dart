// Тесты Genius-источника: поиск, strict-матчинг и парсинг HTML страницы.

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http_mock_adapter/http_mock_adapter.dart';
import 'package:player/core/lyrics/genius_lyrics.dart';
import 'package:player/core/lyrics/lyrics_query.dart';

const _searchUrl = 'https://api.genius.com/search';
const _songUrl = 'https://genius.com/Artist-song-lyrics';
const _remixUrl = 'https://genius.com/Artist-song-remix-lyrics';

const _html = r'''
<html><body>
<div data-lyrics-container="true">
  <div data-exclude-from-selection="true">478 Contributors &amp; Translations</div>
  [Verse 1]<br/>First <a href="#">line</a><br/>Second line<br/><br/>
</div>
<div data-lyrics-container="true"></div>
<div data-lyrics-container="true">
  [Chorus]<br/>Third &amp; final line
</div>
</body></html>
''';

LyricsQuery _query({String title = 'Song', String artist = 'Artist'}) {
  return LyricsQuery(
    artist: artist,
    title: title,
    duration: const Duration(seconds: 200),
  );
}

Map<String, dynamic> _searchBody({
  String title = 'Song',
  String artist = 'Artist',
  String? url,
  String state = 'complete',
  bool instrumental = false,
  List<Map<String, dynamic>>? extraHits,
}) {
  final hits = <Map<String, dynamic>>[
    <String, dynamic>{
      'result': <String, dynamic>{
        'id': 1,
        'title': title,
        'full_title': '$title by $artist',
        'url': url ?? _songUrl,
        'lyrics_state': state,
        'instrumental': instrumental,
        'primary_artist': <String, dynamic>{'name': artist},
      },
    },
    ...?extraHits,
  ];
  return <String, dynamic>{
    'response': <String, dynamic>{'hits': hits},
  };
}

Map<String, dynamic> _hit({
  required String title,
  String artist = 'Artist',
  String? url,
}) {
  return <String, dynamic>{
    'result': <String, dynamic>{
      'id': 2,
      'title': title,
      'url': url ?? _songUrl,
      'lyrics_state': 'complete',
      'primary_artist': <String, dynamic>{'name': artist},
    },
  };
}

void main() {
  late Dio dio;
  late DioAdapter adapter;
  late GeniusLyricsSource source;

  setUp(() {
    dio = Dio();
    adapter = DioAdapter(dio: dio);
    source = GeniusLyricsSource(dio: dio, token: 'test-token');
  });

  group('GeniusLyricsSource', () {
    test('без токена нет запросов и результата', () async {
      final disabled = GeniusLyricsSource(dio: dio, token: '');

      expect(disabled.enabled, isFalse);
      expect(await disabled.fetch(_query()), isNull);
    });

    test(
      'парсит страницу: шапка вырезана, контейнеры склеены, теги удалены',
      () async {
        adapter.onGet(_searchUrl, (server) => server.reply(200, _searchBody()));
        adapter.onGet(
          _songUrl,
          (server) => server.reply(
            200,
            _html,
            headers: const <String, List<String>>{
              'content-type': ['text/html'],
            },
          ),
        );

        final lyrics = await source.fetch(_query());

        expect(lyrics, isNotNull);
        expect(lyrics!.synced, isFalse);
        expect(lyrics.provider, 'Genius');
        expect(lyrics.lines.map((line) => line.text), <String>[
          'First line',
          'Second line',
          '',
          'Third & final line',
        ]);
      },
    );

    test(
      'поиск отвечает JSON-строкой (не Map) — результат всё равно находится',
      () async {
        adapter.onGet(
          _searchUrl,
          (server) => server.reply(
            200,
            jsonEncode(_searchBody()),
            // Без application/json Dio оставляет ответ строкой.
            headers: const <String, List<String>>{
              'content-type': ['text/html'],
            },
          ),
        );
        adapter.onGet(
          _songUrl,
          (server) => server.reply(
            200,
            _html,
            headers: const <String, List<String>>{
              'content-type': ['text/html'],
            },
          ),
        );

        final lyrics = await source.fetch(_query());

        expect(lyrics, isNotNull);
        expect(lyrics!.lines.map((line) => line.text), contains('First line'));
      },
    );

    test('ё/е и перевод в скобках в названии не мешают матчингу', () async {
      adapter.onGet(
        _searchUrl,
        (server) => server.reply(
          200,
          _searchBody(
            title: 'Проблемный ребёнок (A Problem Child)',
            artist: 'Owar1',
          ),
        ),
      );
      adapter.onGet(
        _songUrl,
        (server) => server.reply(
          200,
          _html,
          headers: const <String, List<String>>{
            'content-type': ['text/html'],
          },
        ),
      );

      final lyrics = await source.fetch(
        _query(artist: 'Owar1', title: 'Проблемный ребенок'),
      );

      expect(lyrics, isNotNull);
      expect(lyrics!.provider, 'Genius');
      expect(lyrics.lines.map((line) => line.text), contains('First line'));
    });

    test('артист с суффиксом в скобках (TEEN (RUS)) матчится', () async {
      adapter.onGet(
        _searchUrl,
        (server) => server.reply(
          200,
          _searchBody(
            title: 'часто срываюсь на крик (IOBDIS)',
            artist: 'TEEN (RUS)',
          ),
        ),
      );
      adapter.onGet(
        _songUrl,
        (server) => server.reply(
          200,
          _html,
          headers: const <String, List<String>>{
            'content-type': ['text/html'],
          },
        ),
      );

      final lyrics = await source.fetch(
        _query(artist: 'TEEN', title: 'часто срываюсь на крик'),
      );

      expect(lyrics, isNotNull);
      expect(lyrics!.lines.map((line) => line.text), contains('First line'));
    });

    test('несовпадение артиста — страница не скачивается', () async {
      adapter.onGet(
        _searchUrl,
        (server) => server.reply(200, _searchBody(artist: 'Other Artist')),
      );

      expect(await source.fetch(_query()), isNull);
    });

    test('версия трека не подменяется оригиналом', () async {
      adapter.onGet(
        _searchUrl,
        (server) => server.reply(
          200,
          _searchBody(
            title: 'Song',
            extraHits: <Map<String, dynamic>>[
              _hit(title: 'Song (Remix)', url: _remixUrl),
            ],
          ),
        ),
      );
      adapter.onGet(
        _remixUrl,
        (server) => server.reply(
          200,
          _html,
          headers: const <String, List<String>>{
            'content-type': ['text/html'],
          },
        ),
      );

      final lyrics = await source.fetch(_query(title: 'Song (Remix)'));

      expect(lyrics, isNotNull);
      expect(lyrics!.lines.map((line) => line.text), contains('First line'));
    });

    test('оригинал не берёт текст с единственной страницы ремикса', () async {
      adapter.onGet(
        _searchUrl,
        (server) => server.reply(200, <String, dynamic>{
          'response': <String, dynamic>{
            'hits': <Map<String, dynamic>>[
              <String, dynamic>{
                'result': <String, dynamic>{
                  'id': 2,
                  'title': 'Song (Remix)',
                  'url': _remixUrl,
                  'lyrics_state': 'complete',
                  'primary_artist': <String, dynamic>{'name': 'Artist'},
                },
              },
            ],
          },
        }),
      );
      adapter.onGet(
        _remixUrl,
        (server) => server.reply(
          200,
          _html,
          headers: const <String, List<String>>{
            'content-type': ['text/html'],
          },
        ),
      );

      expect(await source.fetch(_query(title: 'Song')), isNull);
    });

    test('ведущий артикль в имени артиста не мешает матчингу', () async {
      adapter.onGet(
        _searchUrl,
        (server) => server.reply(200, _searchBody(artist: 'Beatles')),
      );
      adapter.onGet(
        _songUrl,
        (server) => server.reply(
          200,
          _html,
          headers: const <String, List<String>>{
            'content-type': ['text/html'],
          },
        ),
      );

      final lyrics = await source.fetch(_query(artist: 'The Beatles'));

      expect(lyrics, isNotNull);
      expect(lyrics!.lines.map((line) => line.text), contains('First line'));
    });

    test('короткий тайтл не матчит любой подстрокой', () async {
      adapter.onGet(
        _searchUrl,
        (server) =>
            server.reply(200, _searchBody(title: 'Яблоко', artist: 'Artist')),
      );

      expect(await source.fetch(_query(title: 'Я')), isNull);
    });

    test('403 на странице даёт null', () async {
      adapter.onGet(_searchUrl, (server) => server.reply(200, _searchBody()));
      adapter.onGet(
        _songUrl,
        (server) => server.reply(403, <String, dynamic>{}),
      );

      expect(await source.fetch(_query()), isNull);
    });

    test('5xx на странице бросает исключение', () async {
      adapter.onGet(_searchUrl, (server) => server.reply(200, _searchBody()));
      adapter.onGet(
        _songUrl,
        (server) => server.reply(500, <String, dynamic>{}),
      );

      expect(source.fetch(_query()), throwsA(isA<GeniusLyricsException>()));
    });

    test('неполный/instrumental хит пропускается', () async {
      adapter.onGet(
        _searchUrl,
        (server) => server.reply(
          200,
          _searchBody(state: 'unreleased', instrumental: true),
        ),
      );

      expect(await source.fetch(_query()), isNull);
    });

    test('401/403/429 останавливают поиск без исключения', () async {
      adapter.onGet(
        _searchUrl,
        (server) => server.reply(403, <String, dynamic>{}),
      );

      expect(await source.fetch(_query()), isNull);
    });

    test('5xx поиска бросает исключение', () async {
      adapter.onGet(
        _searchUrl,
        (server) => server.reply(500, <String, dynamic>{}),
      );

      expect(source.fetch(_query()), throwsA(isA<GeniusLyricsException>()));
    });

    test('страница без контейнеров даёт null', () async {
      adapter.onGet(_searchUrl, (server) => server.reply(200, _searchBody()));
      adapter.onGet(
        _songUrl,
        (server) => server.reply(
          200,
          '<html><body>Nothing here</body></html>',
          headers: const <String, List<String>>{
            'content-type': ['text/html'],
          },
        ),
      );

      expect(await source.fetch(_query()), isNull);
    });
  });
}
