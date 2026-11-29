import 'package:flutter_test/flutter_test.dart';
import 'package:player/core/database/app_database.dart';
import 'package:player/core/player_service_interface.dart';
import 'package:player/core/repositories/history_repository.dart';
import 'package:player/core/repositories/playlist_repository.dart';
import 'package:player/core/repositories/track_metadata_repository.dart';
import 'package:player/core/track_artwork_refresh_service.dart';
import 'package:player/core/track_metadata_service.dart';
import 'package:player/models/track.dart';

import '../setup/test_harness.dart';

class _Player extends Fake implements PlayerServiceInterface {
  final updates = <({String globalId, String title, String artist})>[];

  @override
  Future<void> updateTrackMetadata(
    String globalId, {
    required String title,
    required String artist,
    String? artworkUrl,
  }) async {
    updates.add((globalId: globalId, title: title, artist: artist));
  }
}

const _track = Track(
  id: 'file-key',
  sourceId: 'soulseek',
  title: 'The Gray Capter - 02 - Sarcastrophe',
  artist: 'Slipknot  5',
  artworkUrl: 'https://img.example.com/art.jpg',
);

void main() {
  TestHarness.ensureInitialized();

  late _Player player;
  late TrackArtworkRefreshService refresh;
  late TrackMetadataService service;

  setUp(() async {
    await TestHarness.setUpDb();
    TrackMetadataRepository.instance.resetForTesting();
    await PlaylistRepository.instance.resetForTesting();
    await HistoryRepository.instance.reload();

    player = _Player();
    refresh = TrackArtworkRefreshService(
      player: player,
      debounce: const Duration(days: 1),
      findArtwork: (t) async => null,
    );
    service = TrackMetadataService(player: player, artworkRefresh: refresh);
  });

  tearDown(() async {
    refresh.dispose();
    await PlaylistRepository.instance.flush();
    await HistoryRepository.instance.resetForTesting();
    await TestHarness.tearDownDb();
  });

  Future<void> seed() async {
    final p = PlaylistRepository.instance.create('Test');
    PlaylistRepository.instance.addTrack(p.id, _track);
    await HistoryRepository.instance.add(_track);
  }

  test('rename updates override, playlists, history and player', () async {
    await seed();

    final updated = await service.rename(
      track: _track,
      title: ' Sarcastrophe ',
      artist: ' Slipknot ',
    );

    expect(updated.title, 'Sarcastrophe');
    expect(updated.artist, 'Slipknot');
    expect(
      TrackMetadataRepository.instance.apply(_track).title,
      'Sarcastrophe',
    );

    final playlist = PlaylistRepository.instance.current.single;
    expect(playlist.tracks.single.title, 'Sarcastrophe');
    expect(playlist.tracks.single.artist, 'Slipknot');

    expect(
      HistoryRepository.instance.current.single.track.title,
      'Sarcastrophe',
    );
    expect(player.updates.single.title, 'Sarcastrophe');

    final rows = await AppDatabase.instance.loadListenHistory(10);
    expect(rows.single.track.title, 'Sarcastrophe');
    expect(rows.single.track.artist, 'Slipknot');
  });

  test('reset restores the original names everywhere', () async {
    await seed();
    await service.rename(
      track: _track,
      title: 'Renamed',
      artist: 'Renamed artist',
    );

    final restored = await service.reset(_track);
    expect(restored?.title, _track.title);
    expect(restored?.artist, _track.artist);
    expect(
      TrackMetadataRepository.instance.hasOverride(_track.globalId),
      isFalse,
    );
    expect(
      PlaylistRepository.instance.current.single.tracks.single.title,
      _track.title,
    );
    expect(
      HistoryRepository.instance.current.single.track.artist,
      _track.artist,
    );
  });

  test('entering original values manually removes the override', () async {
    await seed();
    await service.rename(track: _track, title: 'Renamed', artist: 'Artist');

    final back = await service.rename(
      track: _track,
      title: _track.title,
      artist: _track.artist,
    );
    expect(back.title, _track.title);
    expect(
      TrackMetadataRepository.instance.hasOverride(_track.globalId),
      isFalse,
    );
  });

  test('empty title is rejected', () async {
    expect(
      () => service.rename(track: _track, title: '  ', artist: 'A'),
      throwsArgumentError,
    );
  });
}
