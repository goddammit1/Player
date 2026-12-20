import 'package:flutter_test/flutter_test.dart';
import 'package:player/core/artwork_helper.dart';
import 'package:player/core/playback/queue_engine.dart';
import 'package:player/core/repositories/track_metadata_repository.dart';

import '../../setup/test_harness.dart';
import 'fakes.dart';

Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  TestHarness.ensureInitialized();

  late FakeBackend backend;
  late FakeEnvironment env;
  late QueueEngine engine;

  Future<QueueEngine> create() async {
    final e = QueueEngine(
      backend: backend,
      environment: env,
      persistVolume: false,
    );
    await e.ready;
    return e;
  }

  setUp(() async {
    await TestHarness.setUpDb();
    TrackMetadataRepository.instance.resetForTesting();
    backend = FakeBackend();
    env = FakeEnvironment();
    engine = await create();
  });

  tearDown(() async {
    final ids = engine.trackQueue.map((track) => track.id).toSet();
    await engine.dispose();
    // MediaItem conversion starts lazy artwork reads. Join them before
    // removing the temporary database.
    await Future.wait(ids.map(ArtworkHelper.getCustomArtwork));
    await TestHarness.tearDownDb();
  });

  test('setQueue applies an override to the incoming tracks', () async {
    final a = track('a');
    await TrackMetadataRepository.instance.save(
      a,
      title: 'Renamed a',
      artist: 'Renamed artist',
    );

    await engine.setQueue([a], startIndex: 0);
    expect(engine.trackQueue.single.title, 'Renamed a');
    expect(engine.trackQueue.single.artist, 'Renamed artist');
    expect(engine.mediaItemValue?.title, 'Renamed a');
  });

  test('addToQueue applies an override', () async {
    final b = track('b');
    await TrackMetadataRepository.instance.save(
      b,
      title: 'Renamed b',
      artist: 'X',
    );
    await engine.addToQueue(b);
    expect(engine.trackQueue.single.title, 'Renamed b');
  });

  test(
    'updateTrackMetadata changes all occurrences and re-emits MediaItem',
    () async {
      final a = track('a');
      final b = track('b');
      await engine.setQueue([a, a, b], startIndex: 0);
      await _settle();

      final emitted = <String>[];
      final sub = engine.mediaItem.listen((item) {
        if (item != null) emitted.add(item.title);
      });

      await engine.updateTrackMetadata(
        a.globalId,
        title: 'New title',
        artist: 'New artist',
      );

      expect(
        engine.trackQueue
            .where((t) => t.globalId == a.globalId)
            .every((t) => t.title == 'New title' && t.artist == 'New artist'),
        isTrue,
      );
      expect(engine.trackQueue.last.title, 'Title b');
      expect(emitted.last, 'New title');
      await sub.cancel();
    },
  );

  test('updateTrackMetadata with unknown globalId is a no-op', () async {
    final a = track('a');
    await engine.setQueue([a]);
    await _settle();
    var emits = 0;
    final sub = engine.mediaItem.listen((_) => emits++);
    // BehaviorSubject может сразу отдать текущий MediaItem подписчику.
    await _settle();
    emits = 0;

    await engine.updateTrackMetadata(
      'fake:missing',
      title: 'Anything',
      artist: 'Anyone',
    );

    expect(engine.trackQueue.single.title, 'Title a');
    expect(emits, 0);
    await sub.cancel();
  });

  test('restored session applies overrides', () async {
    final a = track('a');
    await TrackMetadataRepository.instance.save(
      a,
      title: 'Restored',
      artist: 'R',
    );
    await engine.dispose();

    env.session = (queue: [a], currentIndex: 0, positionMs: 0);
    engine = await create();
    expect(engine.trackQueue.single.title, 'Restored');
    expect(engine.mediaItemValue?.title, 'Restored');
  });
}
