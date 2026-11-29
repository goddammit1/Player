import 'package:flutter_test/flutter_test.dart';
import 'package:player/core/database/app_database.dart';
import 'package:player/sources/artwork_provider.dart';

import '../setup/test_harness.dart';

void main() {
  TestHarness.ensureInitialized();

  setUp(() async {
    await TestHarness.setUpDb();
    ArtworkProvider.instance.clearMemCache();
  });

  tearDown(() async {
    ArtworkProvider.instance.clearMemCache();
    await TestHarness.tearDownDb();
  });

  test('forgetCachedArtwork clears memory and SQLite entries', () async {
    const artist = 'Old Artist';
    const title = 'Old Title';
    final provider = ArtworkProvider.instance;
    final key = provider.cacheKeyForTesting(artist, title);

    provider.cacheArtworkForTesting(artist, title, 'https://art/old.jpg');
    await provider.cacheArtworkToDbForTesting(
      artist,
      title,
      'https://art/old.jpg',
      DateTime.now(),
    );

    expect(
      provider.getMemCachedArtworkUrl(artist, title),
      'https://art/old.jpg',
    );
    expect(await AppDatabase.instance.getSetting(key), isNotNull);

    await provider.forgetCachedArtwork(artist, title);

    expect(provider.getMemCachedArtworkUrl(artist, title), isNull);
    expect(await AppDatabase.instance.getSetting(key), isNull);
    expect(await provider.getFreshCachedArtworkUrl(artist, title), isNull);
  });
}
