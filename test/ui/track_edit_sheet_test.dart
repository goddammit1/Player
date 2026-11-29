import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player/core/artwork_helper.dart';
import 'package:player/core/player_service_interface.dart';
import 'package:player/core/providers.dart';
import 'package:player/core/repositories/track_metadata_repository.dart';
import 'package:player/core/track_artwork_refresh_service.dart';
import 'package:player/core/track_metadata_service.dart';
import 'package:player/models/track.dart';
import 'package:player/sources/soulseek_artwork_query.dart';
import 'package:player/ui/widgets/track_edit_sheet.dart';

class _FakePlayer extends Fake implements PlayerServiceInterface {
  @override
  Future<void> updateTrackMetadata(
    String globalId, {
    required String title,
    required String artist,
    String? artworkUrl,
  }) async {}
}

/// Widget-тест проверяет только форму: persistence и распространение
/// покрываются track_metadata_service_test.dart.
class _FakeMetadataService extends TrackMetadataService {
  _FakeMetadataService({required super.player, required super.artworkRefresh});

  final renames = <({String title, String artist})>[];
  int resets = 0;

  @override
  Future<Track> rename({
    required Track track,
    required String title,
    required String artist,
  }) async {
    renames.add((title: title.trim(), artist: artist.trim()));
    return track.copyWith(title: title.trim(), artist: artist.trim());
  }

  @override
  Future<Track?> reset(Track track) async {
    resets++;
    return _track;
  }
}

const _remote = 'Slipknot  5 - The Gray Capter - 02 - Sarcastrophe.flac';

final _track = Track(
  id: 'file-key',
  sourceId: 'soulseek',
  title: 'The Gray Capter - 02 - Sarcastrophe',
  artist: 'Slipknot  5',
  artworkUrl: 'https://img.example.com/art.jpg',
  extra: {'remoteFilename': _remote},
);

void main() {
  late _FakePlayer player;
  late _FakeMetadataService metadata;
  Track? result;

  setUp(() {
    TrackMetadataRepository.instance.resetForTesting();
    ArtworkHelper.disableDbReadsForTesting = true;
    player = _FakePlayer();
    final refresh = TrackArtworkRefreshService(
      player: player,
      debounce: const Duration(days: 1),
      findArtwork: (t) async => null,
    );
    metadata = _FakeMetadataService(player: player, artworkRefresh: refresh);
    result = null;
  });

  tearDown(() {
    ArtworkHelper.disableDbReadsForTesting = false;
  });

  Widget host() {
    return ProviderScope(
      overrides: [
        playerServiceProvider.overrideWithValue(player),
        trackArtworkRefreshProvider.overrideWithValue(metadata.artworkRefresh),
        trackMetadataServiceProvider.overrideWithValue(metadata),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () async {
                result = await showTrackEditSheet(ctx, track: _track);
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(host());
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('fields are prefilled and a filename suggestion can be used', (
    tester,
  ) async {
    await open(tester);

    final artistField = find.byKey(const Key('track_edit_artist_field'));
    final titleField = find.byKey(const Key('track_edit_title_field'));
    expect(
      tester.widget<TextField>(artistField).controller!.text,
      _track.artist,
    );
    expect(tester.widget<TextField>(titleField).controller!.text, _track.title);

    final expected = soulseekArtworkQuery(
      _remote,
      fallbackArtist: _track.artist,
      fallbackTitle: _track.title,
    );
    expect(find.text('From filename'), findsOneWidget);
    await tester.tap(find.byKey(const Key('track_edit_suggestion_use')));
    await tester.pumpAndSettle();

    expect(
      tester.widget<TextField>(artistField).controller!.text,
      expected.artist,
    );
    expect(
      tester.widget<TextField>(titleField).controller!.text,
      expected.title,
    );
    expect(metadata.renames, isEmpty);
  });

  testWidgets('empty title shows an error and does not save', (tester) async {
    await open(tester);
    await tester.enterText(find.byKey(const Key('track_edit_title_field')), '');
    await tester.tap(find.byKey(const Key('track_edit_save')));
    await tester.pumpAndSettle();

    expect(find.text('Title cannot be empty'), findsOneWidget);
    expect(result, isNull);
    expect(metadata.renames, isEmpty);
  });

  testWidgets('save returns the renamed track', (tester) async {
    await open(tester);
    await tester.enterText(
      find.byKey(const Key('track_edit_artist_field')),
      'Slipknot',
    );
    await tester.enterText(
      find.byKey(const Key('track_edit_title_field')),
      'Sarcastrophe',
    );
    await tester.tap(find.byKey(const Key('track_edit_save')));
    await tester.pumpAndSettle();

    expect(result?.title, 'Sarcastrophe');
    expect(result?.artist, 'Slipknot');
    expect(metadata.renames.single.title, 'Sarcastrophe');
    expect(metadata.renames.single.artist, 'Slipknot');
  });

  testWidgets('reset restores original values in the form', (tester) async {
    TrackMetadataRepository.instance.putForTesting(
      _track.globalId,
      TrackMetadataOverride(
        title: 'Renamed',
        artist: 'Renamed artist',
        originalTitle: _track.title,
        originalArtist: _track.artist,
        updatedAt: DateTime.now(),
      ),
    );
    await open(tester);

    expect(find.byKey(const Key('track_edit_reset')), findsOneWidget);
    await tester.tap(find.byKey(const Key('track_edit_reset')));
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<TextField>(find.byKey(const Key('track_edit_artist_field')))
          .controller!
          .text,
      _track.artist,
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('track_edit_title_field')))
          .controller!
          .text,
      _track.title,
    );
    expect(metadata.resets, 1);
  });
}
