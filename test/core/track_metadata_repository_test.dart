import 'package:flutter_test/flutter_test.dart';
import 'package:player/core/database/app_database.dart';
import 'package:player/core/repositories/track_metadata_repository.dart';
import 'package:player/models/track.dart';

import '../setup/test_harness.dart';

const _track = Track(
  id: 'cache-key',
  sourceId: 'soulseek',
  title: 'The Gray Capter - 02 - Sarcastrophe',
  artist: 'Slipknot  5',
);

void main() {
  TestHarness.ensureInitialized();

  setUp(() async {
    await TestHarness.setUpDb();
    TrackMetadataRepository.instance.resetForTesting();
  });

  tearDown(() async {
    await TestHarness.tearDownDb();
  });

  test('save writes settings key and apply renames the track', () async {
    final repo = TrackMetadataRepository.instance;
    final record = await repo.save(
      _track,
      title: ' Sarcastrophe ',
      artist: ' Slipknot ',
    );

    expect(record.title, 'Sarcastrophe');
    expect(record.artist, 'Slipknot');
    expect(record.originalTitle, _track.title);
    expect(record.originalArtist, _track.artist);

    final applied = repo.apply(_track);
    expect(applied.title, 'Sarcastrophe');
    expect(applied.artist, 'Slipknot');
    // Уже применённый трек не пересоздаётся.
    expect(identical(repo.apply(applied), applied), isTrue);

    final raw = await AppDatabase.instance.getSetting(
      '${TrackMetadataRepository.keyPrefix}${_track.globalId}',
    );
    expect(raw, isNotNull);
    expect(raw, contains('Sarcastrophe'));
  });

  test('second save keeps the originals from the first one', () async {
    final repo = TrackMetadataRepository.instance;
    await repo.save(_track, title: 'First', artist: 'Artist 1');
    final second = await repo.save(_track, title: 'Second', artist: 'Artist 2');

    expect(second.originalTitle, _track.title);
    expect(second.originalArtist, _track.artist);
    expect(repo.apply(_track).title, 'Second');
  });

  test(
    'override with literal Unknown clears the source fallback flag',
    () async {
      final repo = TrackMetadataRepository.instance;
      final fallback = _track.copyWith(
        artist: 'Unknown',
        extra: const {'artistUnknown': true},
      );
      expect(fallback.artistIsFallback, isTrue);

      await repo.save(fallback, title: _track.title, artist: 'Unknown');
      final applied = repo.apply(fallback);

      expect(applied.artist, 'Unknown');
      expect(applied.artistIsFallback, isFalse);
    },
  );

  test('reset removes override and returns original values', () async {
    final repo = TrackMetadataRepository.instance;
    await repo.save(_track, title: 'Renamed', artist: 'Renamed artist');

    final removed = await repo.reset(_track.globalId);
    expect(removed?.title, 'Renamed');
    expect(removed?.originalTitle, _track.title);

    expect(repo.hasOverride(_track.globalId), isFalse);
    expect(identical(repo.apply(_track), _track), isTrue);
    expect(
      await AppDatabase.instance.getSetting(
        '${TrackMetadataRepository.keyPrefix}${_track.globalId}',
      ),
      isNull,
    );
  });

  test('reload restores overrides from DB', () async {
    final repo = TrackMetadataRepository.instance;
    await repo.save(_track, title: 'Persisted', artist: 'Persisted artist');

    repo.resetForTesting();
    expect(identical(repo.apply(_track), _track), isTrue);

    await repo.reload();
    expect(repo.apply(_track).title, 'Persisted');
  });

  test('bad JSON and empty title are ignored', () async {
    final key = '${TrackMetadataRepository.keyPrefix}${_track.globalId}';
    await AppDatabase.instance.setSetting(key, 'not a json');
    await AppDatabase.instance.setSetting(
      '${TrackMetadataRepository.keyPrefix}other:bad',
      '{"title":"","artist":"X"}',
    );

    final repo = TrackMetadataRepository.instance;
    await repo.reload();
    expect(identical(repo.apply(_track), _track), isTrue);
    expect(repo.hasOverride(_track.globalId), isFalse);
  });

  test('changes emits globalId after save and reset', () async {
    final repo = TrackMetadataRepository.instance;
    final events = <String>[];
    final sub = repo.changes.listen(events.add);

    await repo.save(_track, title: 'Renamed', artist: 'Artist');
    await repo.reset(_track.globalId);
    await Future<void>.delayed(Duration.zero);

    expect(events, [_track.globalId, _track.globalId]);
    await sub.cancel();
  });

  test('empty title is rejected', () async {
    expect(
      () => TrackMetadataRepository.instance.save(
        _track,
        title: '   ',
        artist: 'Artist',
      ),
      throwsArgumentError,
    );
  });
}
