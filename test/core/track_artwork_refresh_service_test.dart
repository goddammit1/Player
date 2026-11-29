import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:player/core/player_service_interface.dart';
import 'package:player/core/track_artwork_refresh_service.dart';
import 'package:player/models/track.dart';

class _FakePlayer extends Fake implements PlayerServiceInterface {}

Track _track(String title) => Track(
  id: 'same-file',
  sourceId: 'soulseek',
  title: title,
  artist: 'Artist',
);

Future<void> _waitFor(bool Function() condition) async {
  for (var i = 0; i < 300; i++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  fail('condition was not met in time');
}

void main() {
  test('two saves in a row issue one lookup with the latest names', () async {
    final titles = <String>[];
    final persisted = <Track>[];
    final service = TrackArtworkRefreshService(
      player: _FakePlayer(),
      debounce: const Duration(milliseconds: 40),
      cooldown: Duration.zero,
      findArtwork: (t) async {
        titles.add(t.title);
        return 'https://art/${t.title}';
      },
      persistArtwork: (t, url) async => persisted.add(t),
    );
    final updates = <String>[];
    final sub = service.updates.listen((u) => updates.add(u.artworkUrl));

    service.schedule(_track('First'));
    await Future<void>.delayed(const Duration(milliseconds: 10));
    service.schedule(_track('Second'));
    await _waitFor(() => persisted.isNotEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 30));

    expect(titles, ['Second']);
    expect(persisted.map((t) => t.title), ['Second']);
    expect(updates, ['https://art/Second']);
    await sub.cancel();
    service.dispose();
  });

  test('cooldown postpones a repeated lookup', () async {
    final calls = <DateTime>[];
    const localCooldown = Duration(milliseconds: 150);
    final service = TrackArtworkRefreshService(
      player: _FakePlayer(),
      debounce: const Duration(milliseconds: 10),
      cooldown: localCooldown,
      findArtwork: (t) async {
        calls.add(DateTime.now());
        return 'https://art/x';
      },
      persistArtwork: (t, url) async {},
    );

    final track = _track('Title');
    service.schedule(track);
    await _waitFor(() => calls.length == 1);
    final first = service.lastLookupForTesting(track.globalId)!;

    // Повторное сохранение сразу после первого поиска не уходит в сеть.
    service.schedule(track);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(calls.length, 1);

    await _waitFor(() => calls.length == 2);
    final second = service.lastLookupForTesting(track.globalId)!;
    expect(
      second.difference(first) >= const Duration(milliseconds: 100),
      isTrue,
    );
    service.dispose();
  });

  test('stale in-flight result is not applied after a new schedule', () async {
    final gate = Completer<String?>();
    final persisted = <Track>[];
    final service = TrackArtworkRefreshService(
      player: _FakePlayer(),
      debounce: const Duration(milliseconds: 10),
      cooldown: Duration.zero,
      findArtwork: (t) =>
          t.title == 'Old' ? gate.future : Future.value('https://art/fresh'),
      persistArtwork: (t, url) async => persisted.add(t),
    );
    final old = _track('Old');
    final fresh = _track('Fresh');

    service.schedule(old);
    await _waitFor(() => service.isInFlightForTesting(old.globalId));
    // Переименовали ещё раз, пока старый запрос висит в сети.
    service.schedule(fresh);
    gate.complete('https://art/stale');

    await _waitFor(() => persisted.isNotEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(persisted.length, 1);
    expect(persisted.single.title, 'Fresh');
    service.dispose();
  });
}
