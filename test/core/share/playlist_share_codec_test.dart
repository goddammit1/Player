// Формат «Share link»: что уходит на сервер и как разбирается ответ.

import 'dart:convert';
import 'dart:io' show gzip;

import 'package:flutter_test/flutter_test.dart';

import 'package:player/core/share/playlist_share_codec.dart';
import 'package:player/models/playlist.dart';
import 'package:player/models/track.dart';

Track _t(
  String id, {
  String source = 'youtube',
  Map<String, dynamic> extra = const {},
  String? art,
}) => Track(
  id: id,
  sourceId: source,
  title: 'Song $id',
  artist: 'Artist $id',
  duration: const Duration(seconds: 200),
  artworkUrl: art,
  extra: extra,
);

Playlist _p(List<Track> tracks, {List<String>? manualOrder, String? cover}) =>
    Playlist(
      id: 'local-id',
      name: '  Road trip ',
      tracks: tracks,
      manualOrder: manualOrder,
      coverCustomUrl: cover,
      createdAt: DateTime(2024),
    );

List<int> _gzipJson(Object json) => gzip.encode(utf8.encode(jsonEncode(json)));

void main() {
  group('PlaylistShareCodec.toShareJson', () {
    test('keeps only portable playlist fields', () {
      final json = PlaylistShareCodec.toShareJson(
        _p([_t('a')], cover: r'C:\Users\me\covers\p.jpg'),
      );
      expect(json['format'], 'player_playlist_share');
      expect(json['version'], 1);
      final playlist = json['playlist'] as Map<String, dynamic>;
      expect(playlist.keys, unorderedEquals(['name', 'tracks']));
      expect(playlist['name'], 'Road trip');
    });

    test('applies manual order to tracks', () {
      final json = PlaylistShareCodec.toShareJson(
        _p(
          [_t('a'), _t('b'), _t('c')],
          manualOrder: ['youtube:c', 'youtube:a'],
        ),
      );
      final ids = ((json['playlist'] as Map)['tracks'] as List).map(
        (t) => t['id'],
      );
      expect(ids, ['c', 'a', 'b']);
    });

    test('drops local artwork paths, keeps http ones; omits nulls', () {
      final json = PlaylistShareCodec.toShareJson(
        _p([
          _t('a', art: '/data/user/0/covers/a.jpg'),
          _t('b', art: 'https://img/b.jpg'),
        ]),
      );
      final tracks = (json['playlist'] as Map)['tracks'] as List;
      expect((tracks[0] as Map).containsKey('artwork_url'), isFalse);
      expect(tracks[1]['artwork_url'], 'https://img/b.jpg');
      expect((tracks[0] as Map).containsKey('quality_score'), isFalse);
      expect((tracks[0] as Map).containsKey('extra'), isFalse);
      expect(tracks[0]['duration_ms'], 200000);
    });

    test('keeps source data needed to play, drops volatile Soulseek keys', () {
      final json = PlaylistShareCodec.toShareJson(
        _p([
          _t('m', source: 'muzmo', extra: {'streamUrl': 'https://muzmo/1.mp3'}),
          _t(
            's',
            source: 'soulseek',
            extra: {
              'peerUsername': 'alice',
              'remoteFilename': r'Music\a.flac',
              'sizeBytes': 123,
              'extension': 'flac',
              'cacheKey': 'abc',
              'queueLength': 4,
              'uploadSpeed': 1000,
              'hasFreeUploadSlot': true,
              'alternates': [
                {
                  'peerUsername': 'bob',
                  'remoteFilename': r'x\a.flac',
                  'sizeBytes': 123,
                },
              ],
              'notJson': DateTime(2024),
            },
          ),
        ]),
      );
      final tracks = (json['playlist'] as Map)['tracks'] as List;
      expect(tracks[0]['extra'], {'streamUrl': 'https://muzmo/1.mp3'});
      final soulseek = tracks[1]['extra'] as Map;
      expect(
        soulseek.keys,
        unorderedEquals([
          'peerUsername',
          'remoteFilename',
          'sizeBytes',
          'extension',
          'alternates',
        ]),
      );
    });

    test('keeps SoundCloud transcodings but drops the temporary token', () {
      final json = PlaylistShareCodec.toShareJson(
        _p([
          _t(
            'sc',
            source: 'soundcloud',
            extra: {
              'transcodings': [
                {
                  'url': 'https://api.example/t/1',
                  'format': {'protocol': 'progressive'},
                },
              ],
              'trackAuthorization': 'secret-token',
            },
          ),
        ]),
      );
      final extra =
          ((json['playlist'] as Map)['tracks'] as List).first['extra'] as Map;
      expect(extra.keys, ['transcodings']);
      expect(extra.containsKey('trackAuthorization'), isFalse);
    });

    test('drops extra for sources without a publishing allowlist', () {
      final json = PlaylistShareCodec.toShareJson(
        _p([
          _t('x', source: 'unknown', extra: {'secret': 'value'}),
        ]),
      );
      final track = ((json['playlist'] as Map)['tracks'] as List).first;
      expect(track.containsKey('extra'), isFalse);
    });
  });

  group('PlaylistShareCodec validation', () {
    Playlist one(Track track, {String name = 'Road trip'}) => Playlist(
      id: 'p',
      name: name,
      tracks: [track],
      createdAt: DateTime(2024),
    );

    test('rejects a name longer than 200 characters', () {
      expect(
        () => PlaylistShareCodec.encodeForUpload(one(_t('a'), name: 'x' * 201)),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('name is too long'),
          ),
        ),
      );
    });

    test('rejects extra data beyond depth, key, node and string limits', () {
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
        final track = _t(
          'a',
          source: 'soulseek',
          extra: {'alternates': entry.key},
        );
        expect(
          () => PlaylistShareCodec.encodeForUpload(one(track)),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              contains(entry.value),
            ),
          ),
          reason: entry.value,
        );
      }
    });

    test('checks the JSON limit before compressing', () {
      expect(
        () =>
            PlaylistShareCodec.encodeForUpload(one(_t('a')), maxJsonBytes: 10),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('too large'),
          ),
        ),
      );
    });

    test('accepts 3000 tracks with Soulseek and SoundCloud metadata', () {
      final tracks = [
        for (var i = 0; i < 1500; i++)
          _t(
            's$i',
            source: 'soulseek',
            extra: {
              'peerUsername': 'peer$i',
              'remoteFilename': 'Music/$i.flac',
              'sizeBytes': 1000000 + i,
              'alternates': [
                {
                  'peerUsername': 'alt$i',
                  'remoteFilename': 'Other/$i.flac',
                  'sizeBytes': 1000000 + i,
                },
              ],
            },
          ),
        for (var i = 0; i < 1500; i++)
          _t(
            'c$i',
            source: 'soundcloud',
            extra: {
              'transcodings': [
                {
                  'url': 'https://api.example/t/$i',
                  'format': {'protocol': 'progressive'},
                },
              ],
            },
          ),
      ];
      final encoded = PlaylistShareCodec.encodeForUpload(_p(tracks));
      expect(encoded.jsonBytes, lessThanOrEqualTo(4 * 1024 * 1024));
      expect(encoded.body, isNotEmpty);
    });
  });

  group('PlaylistShareCodec encode/decode', () {
    test('round-trips through gzip', () {
      final original = _p([
        _t('a', art: 'https://img/a.jpg'),
        _t('m', source: 'muzmo', extra: {'streamUrl': 'https://muzmo/1.mp3'}),
      ]);
      final decoded = PlaylistShareCodec.decode(
        PlaylistShareCodec.encode(original),
      );
      expect(decoded.name, 'Road trip');
      expect(decoded.coverCustomUrl, isNull);
      expect(decoded.manualOrder, isNull);
      expect(decoded.tracks.map((t) => t.globalId), ['youtube:a', 'muzmo:m']);
      expect(decoded.tracks[0].artworkUrl, 'https://img/a.jpg');
      expect(decoded.tracks[0].duration, const Duration(seconds: 200));
      expect(decoded.tracks[1].extra['streamUrl'], 'https://muzmo/1.mp3');
    });

    test('compresses repetitive playlists well', () {
      final big = _p(
        List.generate(
          2000,
          (i) => _t('id$i', art: 'https://i.ytimg.com/vi/id$i/hq.jpg'),
        ),
      );
      final raw = utf8
          .encode(jsonEncode(PlaylistShareCodec.toShareJson(big)))
          .length;
      final packed = PlaylistShareCodec.encode(big).length;
      expect(packed, lessThan(raw ~/ 4));
    });

    test('reports the uncompressed JSON size for the server limit', () {
      final p = _p(List.generate(10, (i) => _t('id$i')));
      final encoded = PlaylistShareCodec.encodeForUpload(p);
      final raw = utf8
          .encode(jsonEncode(PlaylistShareCodec.toShareJson(p)))
          .length;
      expect(encoded.jsonBytes, raw);
      expect(encoded.body, PlaylistShareCodec.encode(p));
    });

    test('rejects data that is not gzip', () {
      expect(
        () => PlaylistShareCodec.decode(utf8.encode('{}')),
        throwsFormatException,
      );
    });

    test('rejects a foreign format', () {
      expect(
        () => PlaylistShareCodec.decode(
          _gzipJson({'format': 'player_playlists_backup', 'version': 1}),
        ),
        throwsFormatException,
      );
    });

    test('asks to update the app for a newer version', () {
      expect(
        () => PlaylistShareCodec.decode(
          _gzipJson({
            'format': 'player_playlist_share',
            'version': 2,
            'playlist': {'name': 'x', 'tracks': []},
          }),
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('update'),
          ),
        ),
      );
    });

    test('rejects tracks without required fields', () {
      expect(
        () => PlaylistShareCodec.decode(
          _gzipJson({
            'format': 'player_playlist_share',
            'version': 1,
            'playlist': {
              'name': 'x',
              'tracks': [
                {'id': 'a'},
              ],
            },
          }),
        ),
        throwsFormatException,
      );
    });
  });
}
