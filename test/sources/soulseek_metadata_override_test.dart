import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:player/core/repositories/track_metadata_repository.dart';
import 'package:player/models/track.dart';
import 'package:player/sources/soulseek_models.dart';
import 'package:player/sources/soulseek_source.dart';

import '../setup/test_harness.dart';

class _Channel extends Fake implements SoulseekChannel {}

const _remote = 'Slipknot  5 - The Gray Capter - 02 - Sarcastrophe.flac';

void main() {
  TestHarness.ensureInitialized();

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await TestHarness.setUpDb();
    TrackMetadataRepository.instance.resetForTesting();
  });

  tearDown(() async {
    await TestHarness.tearDownDb();
  });

  test('artworkQuery prefers a manual override over the filename', () async {
    final track = Track(
      id: 'cache-key',
      sourceId: SoulseekSource.sourceId,
      title: 'The Gray Capter - 02 - Sarcastrophe',
      artist: 'Slipknot  5',
      extra: {'remoteFilename': _remote},
    );

    final before = SoulseekSource.artworkQuery(track);
    expect(before.artist, isNot('Slipknot'));

    await TrackMetadataRepository.instance.save(
      track,
      title: 'Sarcastrophe',
      artist: 'Slipknot',
    );
    final after = SoulseekSource.artworkQuery(track);
    expect(after.artist, 'Slipknot');
    expect(after.title, 'Sarcastrophe');
  });

  test('trackFromCacheEntry applies the override', () async {
    final source = SoulseekSource(channel: _Channel());
    const entry = SoulseekCacheEntry(
      cacheKey: 'cache-key',
      localPath: '/music/cache-key.flac',
      sizeBytes: 1024,
      complete: true,
      pinned: false,
      title: 'Raw title',
      artist: 'Raw artist',
      remoteFilename: _remote,
    );

    final original = source.trackFromCacheEntry(entry);
    expect(original.title, 'Raw title');

    await TrackMetadataRepository.instance.save(
      original,
      title: 'Fixed title',
      artist: 'Fixed artist',
    );
    final applied = source.trackFromCacheEntry(entry);
    expect(applied.title, 'Fixed title');
    expect(applied.artist, 'Fixed artist');
    // extra не теряется — remoteFilename нужен для папок и подсказок.
    expect(applied.extra['remoteFilename'], _remote);
  });
}
