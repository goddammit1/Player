import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:rxdart/rxdart.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:player/core/artwork_helper.dart';
import 'package:player/core/cached_tracks_service.dart';
import 'package:player/core/player_service_interface.dart';
import 'package:player/core/providers.dart';
import 'package:player/core/repositories/history_repository.dart';
import 'package:player/l10n/app_localizations.dart';
import 'package:player/l10n/l10n.dart';
import 'package:player/models/playlist.dart';
import 'package:player/models/track.dart';
import 'package:player/ui/effects/motion.dart';
import 'package:player/ui/pages/appearance/appearance_choice_sheet.dart';
import 'package:player/ui/pages/downloads_page.dart';
import 'package:player/ui/pages/history_page.dart';
import 'package:player/ui/pages/home_page.dart';
import 'package:player/ui/pages/player/player_morph.dart';
import 'package:player/ui/pages/playlist_page.dart';
import 'package:player/ui/pages/search_history_page.dart';
import 'package:player/ui/pages/soulseek_settings_page.dart';
import 'package:player/ui/widgets/app_dialogs.dart';
import 'package:player/ui/widgets/now_playing_overlay.dart';
import 'package:player/ui/widgets/sleep_timer_sheet.dart';
import 'package:player/ui/widgets/soulseek_folder_sheet.dart';
import 'package:player/ui/widgets/track_details_sheet.dart';
import 'package:player/ui/widgets/track_edit_sheet.dart';
import 'package:player/ui/widgets/wave_bars.dart';

import '../setup/test_harness.dart';

class _FakePlayer implements PlayerServiceInterface {
  _FakePlayer({MediaItem? initialItem})
    : _mediaItem = BehaviorSubject<MediaItem?>.seeded(initialItem);

  final BehaviorSubject<MediaItem?> _mediaItem;

  @override
  Future<void> updateTrackMetadata(
    String globalId, {
    required String title,
    required String artist,
    String? artworkUrl,
  }) async {}

  @override
  bool get isLoading => false;

  @override
  int get currentIndex => 0;

  @override
  Stream<int> get currentIndexStream => BehaviorSubject.seeded(0).stream;

  @override
  double get boostDb => 0;

  @override
  Stream<double> get boostDbStream => BehaviorSubject.seeded(0.0).stream;

  @override
  void setBoost(double db) {}

  @override
  double get volume => 1.0;

  @override
  Stream<double> get volumeStream => BehaviorSubject.seeded(1.0).stream;

  @override
  Future<void> setVolume(double volume) async {}

  @override
  LoopMode get loopMode => LoopMode.off;

  @override
  Stream<LoopMode> get loopModeStream =>
      BehaviorSubject.seeded(LoopMode.off).stream;

  @override
  Future<void> setLoopMode(LoopMode mode) async {}

  @override
  Future<void> cycleLoopMode() async {}

  @override
  SleepTimerMode get sleepTimerMode => SleepTimerMode.off;

  @override
  Stream<SleepTimerMode> get sleepTimerModeStream =>
      BehaviorSubject.seeded(SleepTimerMode.off).stream;

  @override
  DateTime? get sleepTimerEndTime => null;

  @override
  Stream<DateTime?> get sleepTimerEndTimeStream =>
      BehaviorSubject<DateTime?>.seeded(null).stream;

  @override
  void startSleepTimer(Duration duration) {}

  @override
  Future<void> setStopAtEndOfSong() async {}

  @override
  void cancelSleepTimer() {}

  @override
  Stream<MediaItem?> get mediaItem => _mediaItem.stream;

  @override
  MediaItem? get mediaItemValue => _mediaItem.valueOrNull;

  @override
  Stream<PlaybackState> get playbackState =>
      BehaviorSubject.seeded(PlaybackState()).stream;

  @override
  Stream<Duration> get positionStream =>
      BehaviorSubject.seeded(Duration.zero).stream;

  @override
  Stream<Duration?> get durationStream =>
      BehaviorSubject<Duration?>.seeded(null).stream;

  @override
  Stream<bool> get playingStream => BehaviorSubject.seeded(false).stream;

  @override
  Future<void> play() async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> seek(Duration position) async {}

  @override
  Future<void> skipToNext() async {}

  @override
  Future<void> skipToPrevious() async {}

  @override
  Future<void> skipToQueueItem(int index) async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> setQueue(List<Track> tracks, {int startIndex = 0}) async {}

  @override
  Future<void> playIndex(int index) async {}

  @override
  Future<void> addToQueue(Track track) async {}

  @override
  Future<void> insertToQueue(Track track) async {}

  @override
  Future<void> removeFromQueue(int index) async {}

  @override
  Future<void> reorderQueueItem(int oldIndex, int newIndex) async {}

  @override
  Future<void> shuffleQueue() async {}

  @override
  Future<void> updateCustomArtwork(String trackId, String newPath) async {}

  @override
  Future<void> resetCustomArtwork(String trackId) async {}

  @override
  Future<void> saveSession() async {}

  @override
  List<Track> get trackQueue => const [];

  @override
  Stream<List<Track>> get trackQueueStream =>
      Stream<List<Track>>.value(trackQueue);

  @override
  Future<void> clearQueue() async {}
}

class _FakeCachedTracksService extends CachedTracksService {
  _FakeCachedTracksService(this.items);
  final List<CachedTrack> items;

  @override
  Future<List<CachedTrack>> loadAll() async => items;
}

const _sampleTrack = Track(
  id: 't1',
  sourceId: 'muzmo',
  title: 'One More Time (Extended Club Mix)',
  artist: 'Daft Punk & Friends',
  duration: Duration(minutes: 3, seconds: 55),
);

final _samplePlaylist = Playlist(
  id: 'p1',
  name: 'Очень длинное название плейлиста',
  tracks: const [_sampleTrack],
  createdAt: DateTime(2026, 12, 1),
);

final _sampleMediaItem = MediaItem(
  id: 'muzmo:t1',
  title: 'One More Time (Extended Club Mix)',
  artist: 'Daft Punk & Friends',
  duration: const Duration(minutes: 3, seconds: 55),
);

const _soulseekTrack = Track(
  id: 's1',
  sourceId: 'soulseek',
  title: 'Symphony No. 9 — Complete Live Recording',
  artist: 'London Symphony Orchestra',
  extra: {
    'peerUsername': 'long_soulseek_username',
    'remoteFilename': r'Music\London Symphony Orchestra\Artist - Song.flac',
  },
);

Future<void> _pumpApp(
  WidgetTester tester, {
  required Widget home,
  required Locale locale,
  double textScale = 2.0,
  Size size = const Size(320, 700),
  EdgeInsets viewInsets = EdgeInsets.zero,
  MediaItem? playingItem,
  List<Playlist> playlists = const [],
  List<HistoryEntry> history = const [],
  List<String> searchHistory = const [],
  CachedTracksService? cachedTracksService,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  final fakePlayer = _FakePlayer(initialItem: playingItem);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        playerServiceProvider.overrideWithValue(fakePlayer),
        playlistsProvider.overrideWith((ref) => Stream.value(playlists)),
        listenHistoryProvider.overrideWith((ref) => Stream.value(history)),
        playlistSortModeProvider.overrideWith(
          (_) => PlaylistSortModeNotifier.seeded(PlaylistSortMode.date),
        ),
        searchHistoryProvider.overrideWith(
          (_) => SearchHistoryNotifier.seeded(searchHistory),
        ),
        if (cachedTracksService != null)
          cachedTracksServiceProvider.overrideWithValue(cachedTracksService),
      ],
      child: MaterialApp(
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) {
          final mq = MediaQuery.of(context);
          return MediaQuery(
            data: mq.copyWith(
              textScaler: TextScaler.linear(textScale),
              viewInsets: viewInsets,
            ),
            child: child!,
          );
        },
        home: home,
      ),
    ),
  );
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  TestHarness.ensureInitialized();

  final androidVariant = TargetPlatformVariant.only(TargetPlatform.android);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ArtworkHelper.disableDbReadsForTesting = true;
  });

  tearDown(() {
    ArtworkHelper.disableDbReadsForTesting = false;
  });

  final sheets =
      <
        ({
          String name,
          Future<Object?> Function(BuildContext) open,
          String Function(AppLocalizations) action,
        })
      >[
        (
          name: 'Sleep timer',
          open: showSleepTimerSheet,
          action: (l10n) => l10n.set,
        ),
        (
          name: 'Track details with unknown bitrate',
          open: (context) => showTrackDetailsSheet(context, _soulseekTrack),
          action: (l10n) => l10n.output,
        ),
        (
          name: 'Edit track with filename suggestion and keyboard',
          open: (context) => showTrackEditSheet(context, track: _soulseekTrack),
          action: (l10n) => l10n.save,
        ),
        (
          name: 'Soulseek folder with matching tracks',
          open: (context) => showSoulseekFolderSheet(
            context,
            [_soulseekTrack],
            targets: [_soulseekTrack],
          ),
          action: (l10n) => _soulseekTrack.title,
        ),
        (
          name: 'Appearance choice',
          open: (context) => showAppearanceChoiceSheet(
            context: context,
            colors: AppColors.fixed,
            title: context.l10n.appearanceTitle,
            options: [
              (value: 0, label: 'First option', description: null),
              (
                value: 1,
                label: 'Last option',
                description: context.l10n.aboutDisclaimerBody.substring(0, 140),
              ),
            ],
            selected: 0,
          ),
          action: (l10n) => 'Last option',
        ),
      ];
  for (final size in const [Size(320, 690), Size(690, 320)]) {
    for (final sheet in sheets) {
      testWidgets(
        '${sheet.name} at ${size.width}×${size.height}, 2.0× RU',
        variant: androidVariant,
        (tester) async {
          late BuildContext context;
          await _pumpApp(
            tester,
            size: size,
            locale: const Locale('ru'),
            viewInsets: sheet.name.startsWith('Edit track')
                ? EdgeInsets.only(bottom: size.height > 320 ? 240 : 130)
                : EdgeInsets.zero,
            home: Builder(
              builder: (ctx) {
                context = ctx;
                return const Scaffold();
              },
            ),
          );
          unawaited(sheet.open(context));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          final action = find.text(sheet.action(context.l10n));
          if (sheet.name == 'Soulseek folder with matching tracks') {
            await tester.scrollUntilVisible(action, 80);
          }
          expect(action, findsOneWidget);
          await tester.ensureVisible(action);
          await tester.pumpAndSettle();
          expect(action.hitTestable(), findsOneWidget);
        },
      );
    }
  }

  testWidgets('WaveBars can mount while playback is active', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MotionScope(
          speed: 1,
          reduceMotion: false,
          child: WaveBars(color: Colors.white, playing: true),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });

  for (final locale in const [Locale('ru'), Locale('en')]) {
    group('320dp 2.0x [${locale.languageCode}]', () {
      testWidgets(
        'HomePage with Add tile, playlist card, and Add sheet',
        variant: androidVariant,
        (tester) async {
          await _pumpApp(
            tester,
            locale: locale,
            playlists: [_samplePlaylist],
            playingItem: _sampleMediaItem,
            home: const HomePage(),
          );
          expect(tester.takeException(), isNull);

          // Open Add New bottom sheet
          final addFinder = find.text(
            locale.languageCode == 'ru' ? 'Добавить' : 'Add new',
          );
          await tester.ensureVisible(addFinder);
          await tester.pump();
          await tester.tap(addFinder);
          for (var i = 0; i < 6; i++) {
            await tester.pump(const Duration(milliseconds: 50));
          }
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'PlaylistPage header, buttons, track tile, menu & sort sheets',
        variant: androidVariant,
        (tester) async {
          await _pumpApp(
            tester,
            locale: locale,
            playlists: [_samplePlaylist],
            playingItem: _sampleMediaItem,
            home: PlaylistPage(playlistId: _samplePlaylist.id),
          );
          expect(tester.takeException(), isNull);

          // Scroll slightly so Play/Shuffle/Menu row is above the mini-player bar
          await tester.drag(
            find.byType(CustomScrollView).first,
            const Offset(0, -150),
          );
          await tester.pump();
          // Open Playlist menu sheet (first more_vert icon belongs to PlaylistPage)
          await tester.tap(find.byIcon(Icons.more_vert_rounded).first);
          for (var i = 0; i < 6; i++) {
            await tester.pump(const Duration(milliseconds: 50));
          }
          expect(tester.takeException(), isNull);

          // Close menu sheet and open Sort picker sheet
          Navigator.of(tester.element(find.byType(PlaylistPage))).pop();
          for (var i = 0; i < 6; i++) {
            await tester.pump(const Duration(milliseconds: 50));
          }
          final sortFinder = find.text(
            locale.languageCode == 'ru' ? 'По дате' : 'By date',
          );
          await tester.ensureVisible(sortFinder);
          await tester.pump();
          await tester.tap(sortFinder);
          for (var i = 0; i < 6; i++) {
            await tester.pump(const Duration(milliseconds: 50));
          }
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'HistoryPage populated with track tile and Clear button',
        variant: androidVariant,
        (tester) async {
          await _pumpApp(
            tester,
            locale: locale,
            playingItem: _sampleMediaItem,
            history: [
              HistoryEntry(
                track: _sampleTrack,
                playedAt: DateTime(2026, 12, 7, 22, 0),
              ),
            ],
            home: const HistoryPage(),
          );
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'DownloadsPage populated with cached track and Clear button',
        variant: androidVariant,
        (tester) async {
          final fakeCache = _FakeCachedTracksService([
            CachedTrack(
              key: 'muzmo:t1',
              store: CacheStore.streaming,
              track: _sampleTrack,
              sizeBytes: 3800000,
              cachedAt: DateTime(2026, 12, 7, 22, 0),
              pinned: false,
            ),
          ]);
          await _pumpApp(
            tester,
            locale: locale,
            playingItem: _sampleMediaItem,
            cachedTracksService: fakeCache,
            home: const DownloadsPage(),
          );
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'SearchHistoryPage header with Clear all',
        variant: androidVariant,
        (tester) async {
          await _pumpApp(
            tester,
            locale: locale,
            searchHistory: const ['daft punk', 'justice'],
            home: const SearchHistoryPage(),
          );
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'AppDialogs input with keyboard & long disclaimer info dialog',
        variant: androidVariant,
        (tester) async {
          late BuildContext rootCtx;
          await _pumpApp(
            tester,
            locale: locale,
            viewInsets: const EdgeInsets.only(bottom: 240),
            home: Builder(
              builder: (ctx) {
                rootCtx = ctx;
                return const Scaffold(body: SizedBox.shrink());
              },
            ),
          );

          unawaited(showAddPlaylistDialog(rootCtx));
          for (var i = 0; i < 6; i++) {
            await tester.pump(const Duration(milliseconds: 50));
          }
          expect(tester.takeException(), isNull);

          Navigator.of(rootCtx).pop();
          for (var i = 0; i < 6; i++) {
            await tester.pump(const Duration(milliseconds: 50));
          }

          unawaited(
            showAppInfoDialog(
              context: rootCtx,
              title: AppLocalizations.of(rootCtx)!.aboutDisclaimer,
              subtitle: AppLocalizations.of(rootCtx)!.aboutDisclaimerBody,
            ),
          );
          for (var i = 0; i < 6; i++) {
            await tester.pump(const Duration(milliseconds: 50));
          }
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'SoulseekSettingsPage rows and maxFileSize slider labels',
        variant: androidVariant,
        (tester) async {
          await _pumpApp(
            tester,
            locale: locale,
            playingItem: _sampleMediaItem,
            home: const SoulseekSettingsPage(),
          );
          expect(tester.takeException(), isNull);

          await tester.drag(find.byType(ListView).first, const Offset(0, -600));
          await tester.pump(const Duration(milliseconds: 100));
          expect(tester.takeException(), isNull);
        },
      );
    });
  }

  testWidgets(
    'MorphStart.barHeightFor keeps 64 at 1.0x and grows at 2.0x',
    variant: androidVariant,
    (tester) async {
      late double height1x;
      await _pumpApp(
        tester,
        locale: const Locale('ru'),
        textScale: 1.0,
        playingItem: _sampleMediaItem,
        home: Builder(
          builder: (context) {
            height1x = MorphStart.barHeightFor(context);
            return const Scaffold(body: Stack(children: [NowPlayingOverlay()]));
          },
        ),
      );
      expect(height1x, 64.0);
      expect(tester.takeException(), isNull);

      late double height2x;
      await _pumpApp(
        tester,
        locale: const Locale('ru'),
        textScale: 2.0,
        playingItem: _sampleMediaItem,
        home: Builder(
          builder: (context) {
            height2x = MorphStart.barHeightFor(context);
            return const Scaffold(body: Stack(children: [NowPlayingOverlay()]));
          },
        ),
      );
      expect(height2x, greaterThan(64.0));
      expect(tester.takeException(), isNull);
    },
  );
}
