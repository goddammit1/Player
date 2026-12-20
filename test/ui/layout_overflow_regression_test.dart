import 'dart:async';
import 'dart:ui' show SemanticsAction;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:rxdart/rxdart.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:player/core/artwork_helper.dart';
import 'package:player/core/cached_tracks_service.dart';
import 'package:player/core/license_catalog.dart';
import 'package:player/core/license_kind.dart';
import 'package:player/core/network/network_proxy_repository.dart';
import 'package:player/core/network/proxy_settings.dart';
import 'package:player/core/player_service_interface.dart';
import 'package:player/core/providers.dart';
import 'package:player/core/repositories/history_repository.dart';
import 'package:player/l10n/app_localizations.dart';
import 'package:player/l10n/l10n.dart';
import 'package:player/models/playlist.dart';
import 'package:player/models/track.dart';
import 'package:player/ui/desktop/desktop_frame.dart';
import 'package:player/ui/desktop/desktop_home_page.dart';
import 'package:player/ui/desktop/desktop_shell.dart';
import 'package:player/ui/effects/motion.dart';
import 'package:player/ui/pages/about_page.dart';
import 'package:player/ui/pages/appearance/appearance_bottom_nav.dart';
import 'package:player/ui/pages/appearance/appearance_choice_sheet.dart';
import 'package:player/ui/pages/appearance_page.dart';
import 'package:player/ui/pages/backup_page.dart';
import 'package:player/ui/pages/cache_page.dart';
import 'package:player/ui/pages/downloads_page.dart';
import 'package:player/ui/pages/history_page.dart';
import 'package:player/ui/pages/home_page.dart';
import 'package:player/ui/pages/licenses_page.dart';
import 'package:player/ui/pages/network_page.dart';
import 'package:player/ui/pages/player/player_morph.dart';
import 'package:player/ui/pages/player_page.dart';
import 'package:player/ui/pages/playlist_page.dart';
import 'package:player/ui/pages/search_history_page.dart';
import 'package:player/ui/pages/search_page.dart';
import 'package:player/ui/pages/settings_page.dart';
import 'package:player/ui/pages/soulseek_settings_page.dart';
import 'package:player/ui/pages/sources_page.dart';
import 'package:player/ui/widgets/add_to_playlist_sheet.dart';
import 'package:player/ui/widgets/app_dialogs.dart';
import 'package:player/ui/widgets/mobile_viewport.dart';
import 'package:player/ui/widgets/now_playing_overlay.dart';
import 'package:player/ui/widgets/queue_sheet.dart';
import 'package:player/ui/widgets/sleep_timer_sheet.dart';
import 'package:player/ui/widgets/soulseek_folder_sheet.dart';
import 'package:player/ui/widgets/track_details_sheet.dart';
import 'package:player/ui/widgets/track_edit_sheet.dart';
import 'package:player/ui/widgets/track_settings_sheet.dart';
import 'package:player/ui/widgets/wave_bars.dart';

import '../setup/test_harness.dart';

class _FakePlayer implements PlayerServiceInterface {
  _FakePlayer({MediaItem? initialItem, this.trackQueue = const []})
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
  final List<Track> trackQueue;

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

class _DirectNetwork extends NetworkProxyRepository {
  @override
  Future<ProxyLoadResult> loadAndApply() async => const ProxyLoadResult(
    stored: ProxySettings.direct(),
    applied: ProxySettings.direct(),
  );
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

class _SeededOverlayStyle extends PlayerOverlayAnimationNotifier {
  _SeededOverlayStyle(PlayerOverlayAnimation style) {
    state = style;
  }
}

Future<void> _pumpApp(
  WidgetTester tester, {
  required Widget home,
  required Locale locale,
  bool pushed = false,
  double textScale = 2.0,
  Size size = const Size(320, 700),
  EdgeInsets? viewInsets,
  MediaItem? playingItem,
  PlayerOverlayAnimation? overlayStyle,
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

  final fakePlayer = _FakePlayer(
    initialItem: playingItem,
    trackQueue: home is DesktopShell ? const [_sampleTrack] : const [],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        playerServiceProvider.overrideWithValue(fakePlayer),
        if (overlayStyle != null)
          playerOverlayAnimationProvider.overrideWith(
            (_) => _SeededOverlayStyle(overlayStyle),
          ),
        if (home is NetworkPage)
          networkProxyRepositoryProvider.overrideWithValue(_DirectNetwork()),
        vibrationEnabledProvider.overrideWith(
          (_) => VibrationNotifier.seeded(false),
        ),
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
            child: home is DesktopShell
                ? DesktopFrame(child: child)
                : MobileViewport(child: child!),
          );
        },
        initialRoute: pushed ? '/screen' : '/',
        routes: {'/screen': (_) => home},
        home: pushed ? const SizedBox.shrink() : home,
      ),
    ),
  );
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  TestHarness.ensureInitialized(noIsolate: true);

  final androidVariant = TargetPlatformVariant.only(TargetPlatform.android);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockStreamHandler(
          const EventChannel('soulseek/events'),
          MockStreamHandler.inline(onListen: (_, _) {}),
        );
    ArtworkHelper.disableDbReadsForTesting = true;
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockStreamHandler(const EventChannel('soulseek/events'), null);
    ArtworkHelper.disableDbReadsForTesting = false;
  });

  for (final style in PlayerOverlayAnimation.values) {
    testWidgets(
      'overlay accessibility follows player and queue: $style',
      variant: androidVariant,
      (tester) async {
        await tester.runAsync(TestHarness.setUpDb);
        addTearDown(TestHarness.tearDownDb);
        var rootBacks = 0;
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(SystemChannels.platform, (
          call,
        ) async {
          if (call.method == 'SystemNavigator.pop') rootBacks++;
          return null;
        });
        addTearDown(
          () =>
              messenger.setMockMethodCallHandler(SystemChannels.platform, null),
        );
        const item = MediaItem(id: 'a11y', title: 'Smoke track');
        await _pumpApp(
          tester,
          home: const HomePage(),
          locale: const Locale('en'),
          size: const Size(393, 850),
          textScale: 1,
          playingItem: item,
          overlayStyle: style,
        );
        final home = find.byType(HomePage);
        final context = tester.element(home);
        await tester.pumpAndSettle();
        final l = context.l10n;
        final search = find.semantics.byLabel(l.homeSearch);
        bool homeCanFocus() =>
            Focus.of(tester.element(find.text(l.homeSearch))).canRequestFocus;
        final previous = find.semantics.byLabel(l.previousTrack);
        final dismissQueue = find.semantics.byPredicate(
          (node) =>
              node.label == l.queue &&
              node.getSemanticsData().hasAction(SemanticsAction.dismiss),
        );
        expect(search, findsOne);
        expect(homeCanFocus(), isTrue);
        expect(previous, findsNothing);
        expect(dismissQueue, findsNothing);

        await tester.tap(find.text(item.title).hitTestable().first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        expect(search, findsOne);
        await tester.pumpAndSettle();
        expect(search, findsNothing);
        expect(
          find.byType(PlayerMorphCard),
          style == PlayerOverlayAnimation.morphing ? findsOne : findsNothing,
        );
        expect(homeCanFocus(), isFalse);
        expect(previous, findsOne);

        await tester.tap(find.bySemanticsLabel(l.queue));
        await tester.pumpAndSettle();
        final controller = tester
            .widget<QueueSheet>(find.byType(QueueSheet))
            .controller;
        expect(controller.value, QueueSheetController.partPosition);
        expect(previous, findsNothing);
        expect(search, findsNothing);
        expect(dismissQueue, findsOne);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(rootBacks, 1);
        expect(controller.value, QueueSheetController.partPosition);
        expect(dismissQueue, findsOne);

        await tester.flingFrom(
          const Offset(192, 335),
          const Offset(0, -235),
          1250,
        );
        await tester.pumpAndSettle();
        expect(controller.isFull, isTrue);
        expect(previous, findsNothing);
        expect(search, findsNothing);
        expect(dismissQueue, findsOne);

        await tester.flingFrom(
          const Offset(192, 48),
          const Offset(0, 200),
          1250,
        );
        await tester.pumpAndSettle();
        expect(controller.value, QueueSheetController.partPosition);
        await tester.tapAt(const Offset(192, 72));
        await tester.pumpAndSettle();
        expect(controller.isClosed, isTrue);
        expect(previous, findsOne);
        expect(dismissQueue, findsNothing);
        expect(search, findsNothing);

        // Start on the side margin, outside the player's scrollable content.
        await tester.timedDragFrom(
          const Offset(6, 125),
          const Offset(0, 560),
          const Duration(milliseconds: 430),
        );
        await tester.pumpAndSettle();
        expect(search, findsOne);
        expect(homeCanFocus(), isTrue);
        expect(previous, findsNothing);
      },
    );
  }

  for (final (size, scale) in const [
    (Size(1024, 640), 1.0),
    (Size(1024, 640), 2.0),
    (Size(1280, 720), 2.0),
  ]) {
    testWidgets(
      'Windows shell at $size with ${scale}x text',
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
      (tester) async {
        await TestHarness.setUpDb();
        addTearDown(TestHarness.tearDownDb);
        await _pumpApp(
          tester,
          home: const DesktopShell(),
          locale: const Locale('ru'),
          size: size,
          textScale: scale,
          playlists: [_samplePlaylist],
          playingItem: _sampleMediaItem,
        );
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pump();
        final home = find.byType(DesktopHomePage);
        final labels = tester.element(home).l10n;
        for (final label in [labels.playlistsTitle, labels.newPlaylist]) {
          final text = find.descendant(of: home, matching: find.text(label));
          await tester.ensureVisible(text);
          await tester.pump();
          expect(text.hitTestable(), findsOneWidget);
          final paragraph = tester.renderObject<RenderParagraph>(text);
          expect(paragraph.didExceedMaxLines, isFalse, reason: label);
        }
        for (final section in ['history', 'settings', 'playlists']) {
          final item = find.byKey(ValueKey('nav_item_$section'));
          await tester.ensureVisible(item);
          await tester.pump();
          await tester.tap(item);
          await tester.pump(const Duration(milliseconds: 350));
        }
        await tester.tap(find.byKey(const Key('bar_track_info')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
      },
    );
  }

  group('Android system bars', () {
    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      await LicenseCatalog.load();
    });

    setUp(() async {
      await TestHarness.setUpDb();
      PackageInfo.setMockInitialValues(
        appName: 'Player',
        packageName: 'io.github.goddammit1.player',
        version: 'test',
        buildNumber: '0',
        buildSignature: '',
      );
    });
    tearDown(TestHarness.tearDownDb);

    final screens = <Widget>[
      const HomePage(),
      const SettingsPage(),
      const AboutPage(),
      const AppearancePage(),
      const BackupPage(),
      const SourcesPage(),
      const NetworkPage(),
      const SoulseekSettingsPage(),
      const LicensesPage(),
      const LicenseDetailPage(
        package: LicensePackage(
          name: 'long_package_name_for_display',
          version: '1.2.3',
          direct: true,
          licenses: [
            LicenseText(text: 'MIT license', kind: LicenseKind.mit),
            LicenseText(text: 'Apache license', kind: LicenseKind.apache2),
          ],
        ),
      ),
      const HistoryPage(),
      const DownloadsPage(),
      const SearchPage(),
      const SearchHistoryPage(),
      PlaylistPage(playlistId: _samplePlaylist.id),
      const PlayerPage(),
      const CachePage(),
    ];
    for (final (size, padding, scale) in const [
      (Size(320, 568), FakeViewPadding(top: 32, bottom: 48), 2.0),
      (Size(360, 780), FakeViewPadding(top: 24, bottom: 24), 1.0),
      (Size(430, 932), FakeViewPadding(top: 44, bottom: 34), 2.0),
      (Size(690, 320), FakeViewPadding(top: 24, left: 36, right: 48), 2.0),
    ]) {
      for (final screen in screens) {
        testWidgets(
          '${screen.runtimeType} at ${size.width}×${size.height}, ${scale}x',
          variant: androidVariant,
          (tester) async {
            tester.view.padding = padding;
            tester.view.viewPadding = padding;
            addTearDown(tester.view.reset);
            await _pumpApp(
              tester,
              home: screen,
              pushed: screen is! HomePage,
              locale: const Locale('ru'),
              size: size,
              textScale: scale,
              playlists: [_samplePlaylist],
              playingItem: _sampleMediaItem,
              history: [
                HistoryEntry(
                  track: _sampleTrack,
                  playedAt: DateTime(2026, 12, 7),
                ),
              ],
              searchHistory: List.generate(15, (i) => 'Daft Punk $i'),
              cachedTracksService: _FakeCachedTracksService([
                CachedTrack(
                  key: 'muzmo:t1',
                  store: CacheStore.streaming,
                  track: _sampleTrack,
                  sizeBytes: 3800000,
                  cachedAt: DateTime(2026, 12, 7),
                  pinned: false,
                ),
              ]),
            );
            await tester.pump(const Duration(milliseconds: 600));
            await tester.pump();
            if (screen is AppearancePage) {
              final nav = tester.getRect(find.byType(AppearanceBottomNav));
              expect(
                nav.bottom,
                lessThanOrEqualTo(size.height - padding.bottom),
              );
              expect(nav.right, lessThanOrEqualTo(size.width - padding.right));
              expect(nav.left, greaterThanOrEqualTo(padding.left));
            }
            final overlay = find.byType(NowPlayingOverlay);
            final mini = find
                .descendant(
                  of: overlay,
                  matching: find.byIcon(Icons.play_arrow_rounded),
                )
                .hitTestable();
            if (overlay.evaluate().isNotEmpty) {
              final play = tester.getRect(mini);
              final limit = screen is AppearancePage
                  ? tester.getTopLeft(find.byType(AppearanceBottomNav)).dy
                  : size.height - padding.bottom;
              expect(play.bottom, lessThanOrEqualTo(limit));
              expect(play.right, lessThanOrEqualTo(size.width - padding.right));
            }
            if (screen is AppearancePage) {
              for (final icon in [
                Icons.animation_rounded,
                Icons.settings_outlined,
                Icons.album_rounded,
              ]) {
                final tab = find.descendant(
                  of: find.byType(AppearanceBottomNav),
                  matching: find.byIcon(icon),
                );
                await tester.tap(tab);
                await tester.pump();
                await tester.pump(const Duration(milliseconds: 350));
              }
            }
            final appBar = find.byType(AppBar);
            if (screen is CachePage) {
              final refresh = find.byIcon(Icons.refresh_rounded).hitTestable();
              expect(refresh, findsOneWidget);
              await tester.tap(refresh);
              await tester.pump();
            }
            final scrolls = tester
                .stateList<ScrollableState>(find.byType(Scrollable))
                .where((state) => state.position.axis == Axis.vertical);
            if (scrolls.isNotEmpty) {
              final position = scrolls.first.position;
              for (var i = 0; i < 80 && position.extentAfter > 0.1; i++) {
                position.jumpTo(
                  position.pixels + position.extentAfter.clamp(0, 180),
                );
                await tester.pump();
              }
              await tester.pump(const Duration(milliseconds: 500));
              await tester.pump();
            }
            if (screen is PlayerPage) {
              final menu = find.byIcon(Icons.more_horiz_rounded).hitTestable();
              expect(menu, findsOneWidget);
              expect(
                tester.getRect(menu).bottom,
                lessThanOrEqualTo(size.height - padding.bottom),
              );
            }
            if (screen is SearchHistoryPage) {
              expect(
                tester.getRect(find.text('Daft Punk 14')).bottom,
                lessThanOrEqualTo(size.height - padding.bottom),
              );
            }
            final l10n = tester.element(find.byType(screen.runtimeType)).l10n;
            if (screen is AppearancePage) {
              final nav = tester.getRect(find.byType(AppearanceBottomNav));
              expect(
                nav.bottom <= size.height - padding.bottom ||
                    nav.top >= size.height,
                isTrue,
                reason: 'Tab bar must be fully shown or fully hidden: $nav',
              );
              expect(find.text(l10n.ambientGlow).hitTestable(), findsOneWidget);
            }
            final last = switch (screen) {
              HomePage() => find.text(l10n.homeAddNew),
              AboutPage() => find.text(l10n.aboutDisclaimerSubtitle),
              BackupPage() => find.text(l10n.backupImportSubtitle),
              PlaylistPage() => find.byType(Dismissible).last,
              _ => null,
            };
            if (last != null) {
              final lastBottom = tester.getBottomLeft(last).dy;
              final miniTop =
                  size.height -
                  NowPlayingOverlay.bottomSpace(tester.element(overlay));
              expect(lastBottom, lessThanOrEqualTo(miniTop + 0.5));
            }
            final back = find.byIcon(Icons.chevron_left_rounded);
            if (back.evaluate().isNotEmpty && appBar.evaluate().isNotEmpty) {
              final rect = tester.getRect(back.first);
              expect(rect.top, greaterThanOrEqualTo(padding.top));
              expect(rect.left, greaterThanOrEqualTo(padding.left));
            }
            if (appBar.evaluate().isNotEmpty) {
              final box = tester.getRect(appBar);
              for (final e
                  in find
                      .descendant(of: appBar, matching: find.byType(Text))
                      .evaluate()) {
                final label = tester.getRect(find.byWidget(e.widget).first);
                expect(label.top, greaterThanOrEqualTo(padding.top));
                expect(
                  label.bottom,
                  lessThanOrEqualTo(box.bottom + 0.5),
                  reason: (e.widget as Text).data,
                );
              }
            }
          },
        );
      }
    }
  });

  for (final (size, padding) in const [
    (Size(320, 568), FakeViewPadding(top: 32, bottom: 48)),
    (Size(690, 320), FakeViewPadding(top: 24, left: 36, right: 48)),
  ]) {
    testWidgets('playlist selection sheet $size', variant: androidVariant, (
      tester,
    ) async {
      tester.view.padding = padding;
      tester.view.viewPadding = padding;
      addTearDown(tester.view.reset);
      late BuildContext context;
      await _pumpApp(
        tester,
        size: size,
        locale: const Locale('ru'),
        playlists: [_samplePlaylist],
        home: Builder(
          builder: (ctx) {
            context = ctx;
            return const Scaffold();
          },
        ),
      );
      unawaited(showAddToPlaylistSheet(context, _soulseekTrack));
      await tester.pumpAndSettle();
      final keyboard = size.height > 320 ? 240.0 : 132.0;
      await tester.enterText(find.byType(TextField), 'длинное');
      tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
      tester.view.padding = FakeViewPadding(
        top: padding.top,
        left: padding.left,
        right: padding.right,
      );
      await tester.pumpAndSettle();
      final tile = find.text(_samplePlaylist.name);
      await tester.scrollUntilVisible(
        tile,
        80,
        scrollable: find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pumpAndSettle();
      final done = find.text(context.l10n.done);
      await tester.ensureVisible(done);
      await tester.pumpAndSettle();
      expect(done.hitTestable(), findsOneWidget);
      expect(
        tester.getRect(done).bottom,
        lessThanOrEqualTo(size.height - keyboard),
      );
    });
    testWidgets('queue system bars $size', variant: androidVariant, (
      tester,
    ) async {
      tester.view.padding = padding;
      tester.view.viewPadding = padding;
      addTearDown(tester.view.reset);
      final controller = QueueSheetController(vsync: tester)..setValue(1);
      addTearDown(controller.dispose);
      await _pumpApp(
        tester, size: size, locale: const Locale('ru'),
        home: Scaffold(body: Stack(children: [
          QueueSheet(
            controller: controller,
            player: _FakePlayer(initialItem: _sampleMediaItem, trackQueue: const [_sampleTrack]),
          ),
        ])),
      );
      await tester.pump(const Duration(milliseconds: 600));
      controller.setValue(QueueSheetController.partPosition);
      await tester.pump();
    });
  }

  final sheets =
      <
        ({
          String name,
          Future<Object?> Function(BuildContext) open,
          String Function(AppLocalizations) action,
        })
      >[
        (
          name: 'Track settings',
          open: (context) =>
              showTrackSettingsSheet(context, track: _sampleTrack),
          action: (l10n) => l10n.trackPlayNext,
        ),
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
          final padding = size.height > 320
              ? const FakeViewPadding(top: 32, bottom: 48)
              : const FakeViewPadding(top: 24, left: 36, right: 48);
          tester.view.padding = padding;
          tester.view.viewPadding = padding;
          addTearDown(tester.view.reset);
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
          Future<void> settleSheet() async {
            if (sheet.name == 'Track settings') {
              // The cache check uses real I/O and its spinner may stay active
              // under FakeAsync. Pump through the route animation.
              await tester.pump();
              await tester.pump(const Duration(milliseconds: 600));
              await tester.pump();
            } else {
              await tester.pumpAndSettle();
            }
          }

          unawaited(sheet.open(context));
          await settleSheet();
          expect(tester.takeException(), isNull);

          final action = find.text(sheet.action(context.l10n));
          if (sheet.name == 'Soulseek folder with matching tracks') {
            await tester.scrollUntilVisible(action, 80);
          }
          expect(action, findsOneWidget);
          await tester.ensureVisible(action);
          await settleSheet();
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
