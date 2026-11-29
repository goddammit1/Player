import 'package:flutter_test/flutter_test.dart';
import 'package:player/core/repositories/playlist_repository.dart';
import 'package:player/core/repositories/track_metadata_repository.dart';
import 'package:player/models/playlist.dart';
import 'package:player/models/track.dart';

import '../setup/test_harness.dart';

const _track = Track(
  id: 'meta-track',
  sourceId: 'youtube',
  title: 'Old title',
  artist: 'Old artist',
);

const _other = Track(
  id: 'other-track',
  sourceId: 'youtube',
  title: 'Untouched',
  artist: 'Other',
);

void main() {
  TestHarness.ensureInitialized();

  setUp(() async {
    await TestHarness.setUpDb();
    TrackMetadataRepository.instance.resetForTesting();
    await PlaylistRepository.instance.resetForTesting();
  });

  tearDown(() async {
    await PlaylistRepository.instance.flush();
    await TestHarness.tearDownDb();
  });

  test(
    'updateTrackMetadata changes every occurrence in every playlist',
    () async {
      final a = PlaylistRepository.instance.create('A');
      final b = PlaylistRepository.instance.create('B');
      PlaylistRepository.instance.addTrackToMany([a.id, b.id], _track);
      PlaylistRepository.instance.addTrack(a.id, _other);
      PlaylistRepository.instance.addTrack(a.id, _track);

      await PlaylistRepository.instance.updateTrackMetadata(
        _track.globalId,
        title: 'New title',
        artist: 'New artist',
      );

      final playlists = PlaylistRepository.instance.current;
      expect(playlists.length, 2);
      for (final p in playlists) {
        for (final t in p.tracks.where((t) => t.id == _track.id)) {
          expect(t.title, 'New title');
          expect(t.artist, 'New artist');
        }
      }
      expect(
        playlists
            .firstWhere((p) => p.name == 'A')
            .tracks
            .firstWhere((t) => t.id == _other.id)
            .title,
        'Untouched',
      );
    },
  );

  test('manualOrder survives a rename', () async {
    final p = PlaylistRepository.instance.create('Ordered');
    PlaylistRepository.instance.addTrack(p.id, _track);
    PlaylistRepository.instance.addTrack(p.id, _other);
    PlaylistRepository.instance.reorderTracks(p.id, 0, 2);

    final before = PlaylistRepository.instance.findById(p.id)!.manualOrder;
    expect(before, isNotNull);
    await PlaylistRepository.instance.updateTrackMetadata(
      _track.globalId,
      title: 'New',
      artist: 'New',
    );
    expect(PlaylistRepository.instance.findById(p.id)!.manualOrder, before);
  });

  test('load applies overrides from settings', () async {
    await TrackMetadataRepository.instance.save(
      _track,
      title: 'Persisted title',
      artist: 'Persisted artist',
    );

    final p = PlaylistRepository.instance.create('P');
    PlaylistRepository.instance.addTrack(p.id, _track);
    await PlaylistRepository.instance.flush();
    await PlaylistRepository.instance.reload();

    final loaded = PlaylistRepository.instance.current.single;
    expect(loaded.tracks.single.title, 'Persisted title');
    expect(loaded.tracks.single.artist, 'Persisted artist');
  });

  test('importPlaylists applies overrides', () async {
    await TrackMetadataRepository.instance.save(
      _track,
      title: 'Imported title',
      artist: 'Imported artist',
    );
    final incoming = [
      Playlist(
        id: 'foreign',
        name: 'Imported',
        tracks: const [_track, _other],
        createdAt: DateTime.now(),
      ),
    ];

    final result = await PlaylistRepository.instance.importPlaylists(incoming);
    expect(result.added, 1);
    final imported = PlaylistRepository.instance.current.single;
    expect(imported.tracks.first.title, 'Imported title');
    expect(imported.tracks.last.title, 'Untouched');
  });
}
