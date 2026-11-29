import 'package:flutter_test/flutter_test.dart';
import 'package:player/core/database/app_database.dart';
import 'package:player/core/repositories/history_repository.dart';
import 'package:player/core/repositories/track_metadata_repository.dart';
import 'package:player/models/track.dart';

import '../setup/test_harness.dart';

const _track = Track(
  id: 'meta-track',
  sourceId: 'youtube',
  title: 'Old title',
  artist: 'Old artist',
  artworkUrl: 'https://img.example.com/art.jpg',
);

void main() {
  TestHarness.ensureInitialized();

  setUp(() async {
    await TestHarness.setUpDb();
    TrackMetadataRepository.instance.resetForTesting();
    await HistoryRepository.instance.reload();
  });

  tearDown(() async {
    await HistoryRepository.instance.resetForTesting();
    await TestHarness.tearDownDb();
  });

  test('add applies an existing override', () async {
    await TrackMetadataRepository.instance.save(
      _track,
      title: 'Renamed',
      artist: 'Renamed artist',
    );
    await HistoryRepository.instance.add(_track);

    final entry = HistoryRepository.instance.current.single;
    expect(entry.track.title, 'Renamed');
    expect(entry.track.artist, 'Renamed artist');
  });

  test('updateTrackMetadata changes memory and SQLite rows', () async {
    await HistoryRepository.instance.add(_track);

    await HistoryRepository.instance.updateTrackMetadata(
      _track.globalId,
      title: 'New title',
      artist: 'New artist',
    );

    for (final e in HistoryRepository.instance.current) {
      expect(e.track.title, 'New title');
      expect(e.track.artist, 'New artist');
    }
    final rows = await AppDatabase.instance.loadListenHistory(10);
    expect(rows.length, 1);
    for (final e in rows) {
      expect(e.track.title, 'New title');
      expect(e.track.artist, 'New artist');
    }
  });

  test('load applies override after reload', () async {
    await HistoryRepository.instance.add(_track);
    await TrackMetadataRepository.instance.save(
      _track,
      title: 'Persisted title',
      artist: 'Persisted artist',
    );

    await HistoryRepository.instance.reload();
    final entry = HistoryRepository.instance.current.single;
    expect(entry.track.title, 'Persisted title');
    expect(entry.track.artist, 'Persisted artist');
  });

  test('updateTrackArtwork works after a rename', () async {
    await HistoryRepository.instance.add(_track);
    await HistoryRepository.instance.updateTrackMetadata(
      _track.globalId,
      title: 'Renamed',
      artist: 'Renamed artist',
    );
    await HistoryRepository.instance.updateTrackArtwork(
      _track.globalId,
      'https://img.example.com/new.jpg',
    );

    expect(
      HistoryRepository.instance.current.single.track.artworkUrl,
      'https://img.example.com/new.jpg',
    );
  });
}
