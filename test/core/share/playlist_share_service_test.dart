// PlaylistShareService: HTTP-обмен с share-server и разбор ссылок.
// Сеть подменяется mock-Dio (http_mock_adapter).

import 'dart:convert';
import 'dart:io' show File, gzip;
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http_mock_adapter/http_mock_adapter.dart' hide Matcher;

import 'package:player/core/repositories/playlist_repository.dart';
import 'package:player/core/share/playlist_share_codec.dart';
import 'package:player/core/share/playlist_share_service.dart';
import 'package:player/core/share/share_server.dart';
import 'package:player/models/playlist.dart';
import 'package:player/models/track.dart';

import '../../setup/test_harness.dart';

const _gateway = ShareServer.gateway;
const _worker = ShareServer.worker;
const _base = 'http://share.test';
const _id = 'DpDuXoudAp';

Playlist _playlist([int count = 2]) => Playlist(
  id: 'p1',
  name: 'Road trip',
  tracks: [
    for (var i = 0; i < count; i++)
      Track(
        id: 't$i',
        sourceId: 'youtube',
        title: 'Song $i',
        artist: 'Artist $i',
      ),
  ],
  createdAt: DateTime(2024),
);

List<int> _snapshot() => PlaylistShareCodec.encode(_playlist());

Matcher _shareError(String text) => throwsA(
  isA<PlaylistShareException>().having(
    (e) => e.message,
    'message',
    contains(text),
  ),
);

void main() {
  late Dio dio;
  late DioAdapter adapter;
  late PlaylistShareService service;

  setUp(() {
    dio = Dio();
    adapter = DioAdapter(dio: dio);
    service = PlaylistShareService(dio: dio, baseUrl: '$_base/');
  });

  group('parseId', () {
    test('accepts links, app links, bare ids and text with a link', () {
      expect(PlaylistShareService.parseId(_id), _id);
      expect(
        PlaylistShareService.parseId(' https://share.example/p/$_id '),
        _id,
      );
      expect(PlaylistShareService.parseId('http://10.0.2.2:8787/p/$_id'), _id);
      expect(PlaylistShareService.parseId('playerapp://p/$_id'), _id);
      expect(
        PlaylistShareService.parseId('Listen: https://share.example/p/$_id!'),
        _id,
      );
    });

    test(
      'containsShareLink ignores bare ids (ordinary words in clipboard)',
      () {
        expect(PlaylistShareService.containsShareLink('everything'), isFalse);
        expect(PlaylistShareService.containsShareLink(_id), isFalse);
        expect(
          PlaylistShareService.containsShareLink(
            'https://share.example/p/$_id',
          ),
          isTrue,
        );
        expect(
          PlaylistShareService.containsShareLink('playerapp://p/$_id'),
          isTrue,
        );
      },
    );

    test('rejects everything else', () {
      expect(PlaylistShareService.parseId(''), isNull);
      expect(
        PlaylistShareService.parseId('https://share.example/p/short'),
        isNull,
      );
      expect(
        PlaylistShareService.parseId('https://share.example/p/${_id}X'),
        isNull,
      );
      expect(
        PlaylistShareService.parseId('https://youtube.com/watch?v=abc'),
        isNull,
      );
    });
  });

  group('parseExternalId', () {
    String? parse(String value, {String? host = 'share.example'}) =>
        PlaylistShareService.parseExternalId(
          Uri.parse(value),
          expectedHost: host,
        );

    test('accepts canonical https and playerapp links', () {
      expect(parse('https://share.example/p/$_id'), _id);
      expect(parse('playerapp://p/$_id'), _id);
    });

    test('keeps query parameters and fragments out of the id', () {
      expect(parse('https://share.example/p/$_id?utm_source=telegram'), _id);
      expect(parse('https://share.example/p/$_id#top'), _id);
    });

    test('rejects empty, short and extra path segments', () {
      expect(parse('https://share.example/p/'), isNull);
      expect(parse('https://share.example/p/short'), isNull);
      expect(parse('https://share.example/p/${_id}X'), isNull);
      expect(parse('https://share.example/p/$_id/extra'), isNull);
      expect(parse('playerapp://p/'), isNull);
      expect(parse('playerapp://p/$_id/extra'), isNull);
    });

    test('rejects another host, scheme, port and userinfo', () {
      expect(parse('https://other.example/p/$_id'), isNull);
      expect(parse('http://share.example/p/$_id'), isNull);
      expect(parse('https://share.example:8443/p/$_id'), isNull);
      expect(parse('https://user@share.example/p/$_id'), isNull);
      expect(parse('ftp://share.example/p/$_id'), isNull);
      expect(parse('playerapp://other/$_id'), isNull);
      expect(parse('playerapp://p:8443/$_id'), isNull);
    });

    test('accepts an explicit default https port', () {
      expect(parse('https://share.example:443/p/$_id'), _id);
    });

    test('linkForId produces a link both parsers accept', () {
      final link = PlaylistShareService.linkForId(_id);
      expect(link, 'playerapp://p/$_id');
      expect(PlaylistShareService.parseId(link), _id);
      expect(parse(link), _id);
    });

    test('service exposes the configured host', () {
      expect(service.baseHost, 'share.test');
      expect(PlaylistShareService(dio: dio, baseUrl: '').baseHost, isNull);
    });
  });

  group('production routing', () {
    late List<RequestOptions> requests;

    setUp(() {
      service = PlaylistShareService(dio: dio, baseUrl: '$_gateway/');
      requests = [];
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            // The mock adapter recalculates Content-Length as if gzip were text.
            requests.add(options.copyWith(headers: Map.of(options.headers)));
            handler.next(options);
          },
        ),
      );
    });

    test('origins match the Worker and gateway deployment', () {
      final config = File('share-server/wrangler.jsonc').readAsStringSync();
      expect(config, contains('"PUBLIC_BASE_URL": "$_gateway"'));
      final spec = File('share-server/gateway.yaml').readAsStringSync();
      expect(spec, contains('url: $_worker/api/p/{id}'));
      expect(spec, contains('url: $_worker/api/genius/search'));
      final proxy = File(
        'share-server/upload-proxy/index.js',
      ).readAsStringSync();
      expect(proxy, contains('"$_worker/api/p"'));
    });

    for (final type in [
      DioExceptionType.cancel,
      DioExceptionType.badCertificate,
    ]) {
      test('does not retry $type', () async {
        dio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (o, h) {
              h.reject(DioException(requestOptions: o, type: type));
            },
          ),
        );
        await expectLater(service.fetch(_id), _shareError('Could not reach'));
        expect(requests.single.path, '$_gateway/api/p/$_id');
      });
    }

    test('rejects a foreign share URL even after successful upload', () async {
      adapter.onPost(
        '$_gateway/api/p',
        (s) => s.reply(201, {'url': 'https://other.example/p/$_id'}),
        data: Matchers.any,
      );
      await expectLater(
        service.upload(_playlist()),
        _shareError('invalid response'),
      );
      expect(requests.single.path, '$_gateway/api/p');
    });

    test('replays the same gzip once and publishes a gateway link', () async {
      adapter.onPost(
        '$_gateway/api/p',
        (s) => s.reply(502, {'error': 'Bad gateway'}),
        data: Matchers.any,
      );
      adapter.onPost(
        '$_worker/api/p',
        (s) => s.reply(201, {'id': _id, 'url': '$_worker/p/$_id'}),
        data: Matchers.any,
      );

      final link = await service.upload(_playlist());
      expect(link.url.toString(), '$_gateway/p/$_id');
      expect(requests.map((r) => r.path), [
        '$_gateway/api/p',
        '$_worker/api/p',
      ]);
      expect(requests.last.data, requests.first.data);
      expect(requests.first.data, _snapshot());
      for (final request in requests) {
        expect(request.contentType, 'application/gzip');
        expect(
          request.headers[Headers.contentLengthHeader],
          _snapshot().length,
        );
      }
    });

    test('uses the gateway again after a connection failure', () async {
      var offline = true;
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (o, h) {
            if (offline && o.path.startsWith(_gateway)) {
              offline = false;
              return h.reject(
                DioException.connectionError(
                  requestOptions: o,
                  reason: 'offline',
                ),
              );
            }
            h.next(o);
          },
        ),
      );
      for (final base in [_gateway, _worker]) {
        adapter.onGet('$base/api/p/$_id', (s) => s.reply(200, _snapshot()));
      }
      expect((await service.fetch(_id)).name, 'Road trip');
      expect((await service.fetch(_id)).name, 'Road trip');
      expect(requests.map((r) => r.path), [
        '$_gateway/api/p/$_id',
        '$_worker/api/p/$_id',
        '$_gateway/api/p/$_id',
      ]);
    });

    test('returns the final error without a retry loop', () async {
      for (final base in [_gateway, _worker]) {
        adapter.onGet('$base/api/p/$_id', (s) => s.reply(504, []));
      }
      await expectLater(service.fetch(_id), _shareError('504'));
      expect(requests, hasLength(2));
    });

    for (final status in [400, 401, 403, 404, 413, 429, 503]) {
      test(
        'does not retry HTTP $status with backoff or client errors',
        () async {
          adapter.onPost(
            '$_gateway/api/p',
            (s) => s.reply(
              status,
              {},
              headers: {
                'content-type': ['application/json'],
                if (status == 503) 'retry-after': ['60'],
              },
            ),
            data: Matchers.any,
          );
          final message = switch (status) {
            404 => 'not found',
            413 => 'too large',
            429 => 'Too many',
            503 => 'temporarily unavailable',
            _ => '($status)',
          };
          await expectLater(service.upload(_playlist()), _shareError(message));
          expect(requests.single.path, '$_gateway/api/p');
        },
      );
    }

    test('a custom server never forwards playlists to production', () async {
      final custom = PlaylistShareService(dio: dio, baseUrl: _base);
      adapter.onPost(
        '$_base/api/p',
        (s) => s.reply(502, {}),
        data: Matchers.any,
      );
      await expectLater(custom.upload(_playlist()), _shareError('502'));
      expect(requests.single.path, '$_base/api/p');
    });
  });

  group('upload', () {
    test('posts gzip JSON and returns the link', () async {
      adapter.onPost(
        '$_base/api/p',
        (s) => s.reply(201, {
          'id': _id,
          'url': '$_base/p/$_id',
          'expires_at': '2027-05-29T14:08:55.682Z',
        }),
        data: Matchers.any,
      );
      final link = await service.upload(_playlist());
      expect(link.url.toString(), '$_base/p/$_id');
      expect(link.expiresAt, DateTime.utc(2027, 5, 29, 14, 8, 55, 682));
    });

    test('tolerates an older server without expires_at', () async {
      adapter.onPost(
        '$_base/api/p',
        (s) => s.reply(201, {'id': _id, 'url': '$_base/p/$_id'}),
        data: Matchers.any,
      );
      final link = await service.upload(_playlist());
      expect(link.expiresAt, isNull);
    });

    test('sends the codec payload', () async {
      List<int>? sent;
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (o, h) {
            sent = o.data as List<int>;
            expect(o.contentType, 'application/gzip');
            h.next(o);
          },
        ),
      );
      adapter.onPost(
        '$_base/api/p',
        (s) => s.reply(201, {'id': _id, 'url': 'u'}),
        data: Matchers.any,
      );
      await service.upload(_playlist());
      final json = jsonDecode(utf8.decode(gzip.decode(sent!)));
      expect(json['format'], 'player_playlist_share');
      expect(json['playlist']['tracks'], hasLength(2));
    });

    test('refuses an empty playlist without calling the server', () async {
      expect(service.upload(_playlist(0)), _shareError('empty'));
    });

    test('refuses more than 3000 tracks without calling the server', () async {
      expect(
        service.upload(_playlist(PlaylistShareService.maxTracks + 1)),
        _shareError('too many tracks'),
      );
    });

    test('refuses JSON above the server decompression limit', () async {
      // Лимиты полей соблюдены; 4 МиБ превышает именно общий JSON.
      final huge = Playlist(
        id: 'p1',
        name: 'Huge',
        tracks: [
          for (var i = 0; i < 2200; i++)
            Track(
              id: 't$i',
              sourceId: 'muzmo',
              title: 'Song $i',
              artist: 'Artist $i',
              extra: {'streamUrl': 'https://${'x' * 1990}'},
            ),
        ],
        createdAt: DateTime(2024),
      );
      expect(service.upload(huge), _shareError('too large'));
    });

    Playlist withTrack(Track track, {String name = 'Road trip'}) => Playlist(
      id: 'p1',
      name: name,
      tracks: [track],
      createdAt: DateTime(2024),
    );

    test('rejects a name longer than the server allows', () {
      final p = withTrack(_playlist().tracks.first, name: 'x' * 201);
      expect(service.upload(p), _shareError('name is too long'));
    });

    test('rejects a track title longer than the server allows', () {
      final p = withTrack(
        Track(
          id: 't0',
          sourceId: 'youtube',
          title: 'x' * 1001,
          artist: 'Artist',
        ),
      );
      expect(service.upload(p), _shareError('title: too long'));
    });

    test('rejects an artwork URL longer than the server allows', () {
      final p = withTrack(
        Track(
          id: 't0',
          sourceId: 'youtube',
          title: 'Song',
          artist: 'Artist',
          artworkUrl: 'https://${'x' * 2000}',
        ),
      );
      expect(service.upload(p), _shareError('artwork_url: invalid'));
    });

    test('rejects extra data beyond every server limit', () {
      final cases = <Object, String>{
        [
          [
            [
              [1],
            ],
          ],
        ]: 'nested too deeply',
        [
          {'k' * 101: 1},
        ]: 'invalid key',
        [
          {'peerUsername': 'x' * 2001},
        ]: 'too long',
        List.filled(33, 1): 'too many items',
        [for (var i = 0; i < 32; i++) List.filled(10, i)]: 'too many values',
      };
      for (final entry in cases.entries) {
        final p = withTrack(
          Track(
            id: 't0',
            sourceId: 'soulseek',
            title: 'Song',
            artist: 'Artist',
            extra: {'alternates': entry.key},
          ),
        );
        expect(
          service.upload(p),
          _shareError(entry.value),
          reason: entry.value,
        );
      }
    });

    test('refuses a body above the compressed limit', () async {
      final rnd = Random(42);
      String randomUrl() =>
          'https://'
          '${List.generate(1990, (_) => String.fromCharCode(33 + rnd.nextInt(90))).join()}';
      final p = Playlist(
        id: 'p1',
        name: 'Incompressible',
        tracks: [
          for (var i = 0; i < 400; i++)
            Track(
              id: 't$i',
              sourceId: 'muzmo',
              title: 'Song $i',
              artist: 'Artist $i',
              extra: {'streamUrl': randomUrl()},
            ),
        ],
        createdAt: DateTime(2024),
      );
      expect(service.upload(p), _shareError('too large'));
    });

    test('maps server errors to readable messages', () async {
      for (final (status, text) in [
        (413, 'too large'),
        (429, 'try again'),
        (400, 'Playlist is empty'),
      ]) {
        adapter.onPost(
          '$_base/api/p',
          (s) => s.reply(status, {'error': 'Playlist is empty'}),
          data: Matchers.any,
        );
        await expectLater(service.upload(_playlist()), _shareError(text));
      }
    });

    test('reports an unreachable server', () async {
      adapter.onPost(
        '$_base/api/p',
        (s) => s.throws(
          0,
          DioException.connectionError(
            requestOptions: RequestOptions(path: '/api/p'),
            reason: 'refused',
          ),
        ),
        data: Matchers.any,
      );
      expect(service.upload(_playlist()), _shareError('Could not reach'));
    });

    test('is disabled without a base URL', () {
      final off = PlaylistShareService(dio: dio, baseUrl: '');
      expect(off.isEnabled, isFalse);
      expect(off.upload(_playlist()), _shareError('not configured'));
    });
  });

  group('fetch', () {
    test('decodes the snapshot', () async {
      adapter.onGet('$_base/api/p/$_id', (s) => s.reply(200, _snapshot()));
      final p = await service.fetch(_id);
      expect(p.name, 'Road trip');
      expect(p.tracks, hasLength(2));
    });

    test('404 means a broken link', () async {
      adapter.onGet(
        '$_base/api/p/$_id',
        (s) => s.reply(404, {'error': 'Playlist not found'}),
      );
      expect(service.fetch(_id), _shareError('not found'));
    });

    test('corrupted data is reported, not thrown raw', () async {
      adapter.onGet(
        '$_base/api/p/$_id',
        (s) => s.reply(200, utf8.encode('garbage')),
      );
      expect(service.fetch(_id), _shareError('corrupted'));
    });

    test('fetchFromLink fetches by the id from a full link', () async {
      adapter.onGet('$_base/api/p/$_id', (s) => s.reply(200, _snapshot()));
      final p = await service.fetchFromLink(
        'Listen: https://share.example/p/$_id',
      );
      expect(p.name, 'Road trip');
    });

    test('fetchFromLink rejects non-links', () {
      expect(
        service.fetchFromLink('hello'),
        _shareError('not a playlist link'),
      );
    });
  });

  // Тот же путь, что у «Import from link» в UI: fetchFromLink → importPlaylists.
  group('import of a fetched playlist', () {
    TestHarness.ensureInitialized();

    setUp(() async {
      await TestHarness.setUpDb();
      await PlaylistRepository.instance.resetForTesting();
    });

    tearDown(() async {
      await TestHarness.tearDownDb();
    });

    test('adds the playlist as a new one', () async {
      adapter.onGet('$_base/api/p/$_id', (s) => s.reply(200, _snapshot()));
      await PlaylistRepository.instance.ensureLoaded();
      final before = PlaylistRepository.instance.current.length;

      final result = await PlaylistRepository.instance.importPlaylists([
        await service.fetchFromLink('https://share.example/p/$_id'),
      ]);

      expect(result.added, 1);
      final all = PlaylistRepository.instance.current;
      expect(all, hasLength(before + 1));
      final imported = all.firstWhere((p) => p.name == 'Road trip');
      expect(imported.id, isNot('shared'));
      expect(imported.tracks.map((t) => t.id), ['t0', 't1']);
    });
  });
}
