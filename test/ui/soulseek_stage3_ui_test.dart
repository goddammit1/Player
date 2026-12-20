// Widget-тесты Этапа 3 серии 02 (UI):
//   - CACHE-UI-01: единый список кэш-треков (Soulseek + стриминговый кэш):
//     тап → setQueue из trackFromCacheEntry, long-press → track settings
//     sheet, группировка по дате кэширования, свайп-удаление;
//   - PLAYER-DL-01: source-aware тайл Download (native cache hit → «Cached»,
//     prefetch по тапу без dio-двойной загрузки, прогресс/завершение из
//     transferEvents, сброс после failed, не-Soulseek путь не тронут);
//   - QUALITY-01: детали трека показывают точный битрейт либо метку
//     качества («FLAC 24/96»), «unavailable» только при полном отсутствии
//     данных.
//
// Подмены (паттерны soulseek_source_test.dart / playlist_cache_menu_test.dart):
//   - SoulseekSource с DI fake-каналом (SoulseekChannel) регистрируется в
//     SourceRegistry — нативные MethodChannel/EventChannel не задействованы;
//   - playerServiceProvider → _FakePlayer (animatedPaletteProvider слушает
//     mediaItem-поток плеера);
//   - YoutubeCache audio dir → temp-каталог (не-Soulseek ветка проверки кэша);
//   - ArtworkHelper.disableDbReadsForTesting (нет path_provider в тестах).
//
// pumpAndSettle используется аккуратно: после тапов, порождающих SnackBar,
// таймеры выхолаживаются явным pump(Duration(seconds: 3)).

import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:rxdart/rxdart.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:player/core/artwork_helper.dart';
import 'package:player/core/database/app_database.dart';
import 'package:player/core/lyrics/lyrics_providers.dart';
import 'package:player/core/lyrics/lyrics_timing.dart';
import 'package:player/core/player_service_interface.dart';
import 'package:player/core/providers.dart';
import 'package:player/core/youtube_cache.dart';
import 'package:player/l10n/app_localizations.dart';
import 'package:player/models/track.dart';
import 'package:player/sources/artwork_provider.dart';
import 'package:player/sources/soulseek_models.dart';
import 'package:player/sources/soulseek_source.dart';
import 'package:player/sources/source_registry.dart';
import 'package:player/ui/pages/downloads_page.dart';
import 'package:player/ui/pages/player/player_bottom_actions.dart';
import 'package:player/ui/widgets/artwork.dart';
import 'package:player/ui/widgets/queue_sheet.dart';
import 'package:player/ui/widgets/track_details_sheet.dart';
import 'package:player/ui/widgets/track_settings_sheet.dart';

import '../setup/test_harness.dart';

// ═══════════════════════════════════════════════════════════════════════════
//  Fakes
// ═══════════════════════════════════════════════════════════════════════════

/// Fake SoulseekChannel (паттерн soulseek_source_test.dart).
class _TestChannel implements SoulseekChannel {
  @override
  bool isAvailable = true;

  List<SoulseekCacheEntry> cacheEntries = const [];
  SoulseekCacheEntry? cacheEntry;
  SoulseekTransferInfo? transferInfo;
  final List<Map<String, dynamic>> startDownloadCalls = [];

  final StreamController<SoulseekTransferEvent> _transferController =
      StreamController<SoulseekTransferEvent>.broadcast();

  @override
  Future<List<SoulseekSearchResult>> search({
    required String requestId,
    required String query,
    required int timeoutMs,
    required int idleTimeoutMs,
    required int responseLimit,
    required int fileLimit,
    required SoulseekSearchFilters filters,
  }) async => const [];

  @override
  Future<SoulseekCacheEntry?> getCacheEntry(String cacheKey) async =>
      cacheEntry;

  @override
  Future<List<SoulseekCacheEntry>> getCacheEntries() async => cacheEntries;

  @override
  Future<SoulseekDownloadResult> startDownload({
    required String downloadId,
    required String peerUsername,
    required String remoteFilename,
    required int sizeBytes,
    required String cacheKey,
    required String fileExtension,
    String? title,
    String? artist,
    int? durationSeconds,
  }) async {
    startDownloadCalls.add({
      'downloadId': downloadId,
      'peerUsername': peerUsername,
      'remoteFilename': remoteFilename,
      'sizeBytes': sizeBytes,
      'cacheKey': cacheKey,
      'fileExtension': fileExtension,
    });
    return SoulseekDownloadResult(
      downloadId: downloadId,
      result: downloadId,
      cacheHit: false,
    );
  }

  @override
  Future<SoulseekTransferInfo?> getTransfer(String downloadId) async =>
      transferInfo;

  @override
  Stream<SoulseekSearchProgressEvent> get searchProgress =>
      const Stream.empty();

  @override
  Future<void> cancelSearch(String requestId) async {}

  @override
  Future<List<SoulseekSearchResult>> getDirectoryContents({
    required String username,
    required String directory,
    int timeoutMs = 20000,
  }) async => const [];

  @override
  Stream<SoulseekTransferEvent> get transferEvents =>
      _transferController.stream;

  @override
  Future<bool> cancelDownload(String downloadId) async => true;

  @override
  Future<bool> retryDownload(String downloadId) async => true;

  @override
  Future<int> clearFinishedTransfers() async => 0;

  void emitTransfer(SoulseekTransferInfo info) {
    _transferController.add(SoulseekTransferEvent(info));
  }

  void close() => _transferController.close();
}

/// Минимальный фейковый плеер (паттерн playlist_cache_menu_test.dart) с
/// записью вызовов setQueue.
class _FakePlayer implements PlayerServiceInterface {
  @override
  Future<void> updateTrackMetadata(
    String globalId, {
    required String title,
    required String artist,
    String? artworkUrl,
  }) async {}
  final List<(List<Track>, int)> setQueueCalls = [];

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
  Stream<MediaItem?> get mediaItem =>
      BehaviorSubject<MediaItem?>.seeded(null).stream;

  @override
  MediaItem? get mediaItemValue => null;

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
  Future<void> setQueue(List<Track> tracks, {int startIndex = 0}) async {
    setQueueCalls.add((List.of(tracks), startIndex));
  }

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

// ═══════════════════════════════════════════════════════════════════════════
//  Helpers
// ═══════════════════════════════════════════════════════════════════════════

SoulseekCacheEntry _entry(
  String cacheKey,
  String title, {
  bool complete = true,
  String extension = 'flac',
  DateTime? cachedAt,
}) {
  return SoulseekCacheEntry(
    cacheKey: cacheKey,
    localPath: '/data/cache/$cacheKey.$extension',
    sizeBytes: 1000,
    complete: complete,
    pinned: false,
    title: title,
    artist: 'Artist',
    durationSeconds: 180,
    extension: extension,
    cachedAt: cachedAt,
  );
}

/// Тапает «open» и ждёт загрузки списка. Страница читает файлы аудио-кэша
/// и SQLite-индекс — реальный I/O, который в fake-async зоне testWidgets
/// не завершается, поэтому ожидание идёт в runAsync (как в тесте
/// YoutubeCache-пути Download-тайла).
Future<void> _openAndLoad(WidgetTester tester) async {
  await tester.runAsync(() async {
    await tester.tap(find.text('open'));
    await tester.pump();
    for (var i = 0; i < 100; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await tester.pump();
      final loading = find.byType(CircularProgressIndicator).evaluate();
      if (i > 0 && loading.isEmpty) break;
    }
  });
  await tester.pumpAndSettle();
}

/// Открывает единый список кэш-треков (бывшая Soulseek cache sheet).
Future<void> _openCachedTracks(BuildContext context) => Navigator.of(
  context,
).push(MaterialPageRoute<void>(builder: (_) => const DownloadsPage()));

/// Soulseek-трек с полным extra (как из поиска) — для Download-тайла.
Track _soulseekTrack({String cacheKey = 'ck1'}) {
  return Track(
    id: 'res_1',
    sourceId: 'soulseek',
    title: 'Soul Track',
    artist: 'Peer Artist',
    duration: const Duration(seconds: 200),
    qualityLabel: 'FLAC 24/96',
    extra: {
      'cacheKey': cacheKey,
      'peerUsername': 'peer1',
      'remoteFilename': 'Music/Soul Track.flac',
      'sizeBytes': 51000000,
      'extension': 'flac',
    },
  );
}

/// Хост-виджет: кнопка открывает тестируемую шторку поверх корневой
/// страницы (контекст с Navigator'ом).
Widget _host(
  Future<void> Function(BuildContext) opener,
  _FakePlayer player, {
  Locale? locale,
  Duration timingOffset = Duration.zero,
}) {
  return ProviderScope(
    overrides: [
      playerServiceProvider.overrideWithValue(player),
      // Без чтения настройки из БД: плитки списка зовут HapticHelper,
      // а lazy-load переживал бы dispose ProviderScope.
      vibrationEnabledProvider.overrideWith(
        (ref) => VibrationNotifier.seeded(false),
      ),
      // Через lyricsTimingProvider идёт подписка на audio_session
      // (платформенный канал): в виджет-тесте она не завершается и держит
      // незавершённую async-работу между тестами. Фиксируем состояние.
      lyricsTimingProvider.overrideWith(
        (ref) => LyricsTimingNotifier.seeded(
          LyricsTimingState(
            output: AudioOutputKind.wired,
            manualOffset: timingOffset,
          ),
        ),
      ),
    ],
    child: MaterialApp(
      locale: locale,
      localizationsDelegates: locale == null
          ? null
          : AppLocalizations.localizationsDelegates,
      supportedLocales: locale == null
          ? const [Locale('en')]
          : AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Builder(
          builder: (ctx) => ElevatedButton(
            onPressed: () => opener(ctx),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
}

// ═══════════════════════════════════════════════════════════════════════════
//  Tests
// ═══════════════════════════════════════════════════════════════════════════

void main() {
  TestHarness.ensureInitialized(noIsolate: true);

  late _TestChannel channel;
  late SoulseekSource source;
  late _FakePlayer player;
  late Directory tempDir;

  // Кэш-шторка читает записи напрямую через SoulseekPlatformChannel
  // (P1-каскад: источник истины — нативная БД). Мокаем MethodChannel,
  // чтобы getCacheEntries возвращал те же записи, что и DI-канал, —
  // иначе real-канал кидает MissingPluginException, а шторка крутит
  // indeterminate-спиннер бесконечно (pumpAndSettle timeout).
  const methodsChannel = MethodChannel('soulseek/methods');

  Map<String, dynamic> entryToMap(SoulseekCacheEntry e) => {
    'cacheKey': e.cacheKey,
    'localPath': e.localPath,
    'sizeBytes': e.sizeBytes,
    'complete': e.complete,
    'pinned': e.pinned,
    'title': e.title,
    'artist': e.artist,
    'durationSeconds': e.durationSeconds,
    'extension': e.extension,
    'cachedAt': e.cachedAt?.millisecondsSinceEpoch,
  };

  // Вызовы MethodChannel (removeCache / pinCache) для проверок действий.
  late List<MethodCall> methodCalls;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ArtworkHelper.disableDbReadsForTesting = true;

    channel = _TestChannel();
    source = SoulseekSource(channel: channel);
    SourceRegistry.instance.register(source);

    player = _FakePlayer();

    tempDir = Directory.systemTemp.createTempSync('soulseek_stage3_ui_');
    YoutubeCache.instance.setAudioDirForTesting(tempDir);

    // animatedPaletteProvider → appThemeModeProvider читают настройки из
    // AppDatabase; без testDbPath он лезет в path_provider (в тестах
    // плагина нет → MissingPluginException). Подключаем БД к temp-каталогу.
    await TestHarness.setUpDb();

    // Downloads слушает transfer-события платформенного канала.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockStreamHandler(
          const EventChannel('soulseek/events'),
          MockStreamHandler.inline(onListen: (_, _) {}),
        );
    methodCalls = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodsChannel, (call) async {
          methodCalls.add(call);
          switch (call.method) {
            case 'getCacheEntries':
              return channel.cacheEntries.map(entryToMap).toList();
            case 'removeCache':
              return true;
            default:
              return null;
          }
        });
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockStreamHandler(const EventChannel('soulseek/events'), null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodsChannel, null);
    ArtworkHelper.disableDbReadsForTesting = false;
    YoutubeCache.instance.setAudioDirForTesting(null);
    await SourceRegistry.instance.disposeAll();
    channel.close();
    await TestHarness.tearDownDb();
    try {
      tempDir.deleteSync(recursive: true);
    } catch (_) {}
  });

  // ── CACHE-UI-01 ────────────────────────────────────────────────────────

  group('CACHE-UI-01: единый список кэш-треков', () {
    testWidgets('тап по плитке вызывает setQueue с Track.extra.cacheKey', (
      tester,
    ) async {
      channel.cacheEntries = [
        _entry('ck1', 'Title A'),
        _entry('ck2', 'Title B'),
        _entry('ck3', 'Broken', complete: false),
      ];

      await tester.pumpWidget(_host(_openCachedTracks, player));
      await _openAndLoad(tester);

      expect(find.text('Title A'), findsOneWidget);
      // Незавершённые загрузки в списке не показываются.
      expect(find.text('Broken'), findsNothing);

      await tester.tap(find.text('Title B'));
      await tester.pumpAndSettle();

      // Очередь = все треки списка, старт со второго.
      expect(player.setQueueCalls, hasLength(1));
      final (tracks, startIndex) = player.setQueueCalls.single;
      expect(tracks, hasLength(2));
      expect(startIndex, 1);
      // Track построен через trackFromCacheEntry: cacheKey в extra —
      // мгновенный cache hit в resolveStreamUrl.
      expect(tracks[0].extra['cacheKey'], 'ck1');
      expect(tracks[1].extra['cacheKey'], 'ck2');
      expect(tracks[0].sourceId, SoulseekSource.sourceId);
    });

    testWidgets('группирует по дате и показывает треки общего кэша', (
      tester,
    ) async {
      final now = DateTime.now();
      channel.cacheEntries = [
        _entry('old', 'Old Soul', cachedAt: DateTime(2025, 1, 15, 12)),
        _entry('new', 'Fresh Soul', cachedAt: now),
      ];
      // Стриминговый трек: файл в аудио-кэше + запись индекса.
      File('${tempDir.path}/muzmo_9.mp3').writeAsStringSync('x' * 2048);
      await tester.runAsync(
        () => AppDatabase.instance.upsertAudioCacheEntry(
          'muzmo_9',
          const Track(
            id: '9',
            sourceId: 'muzmo',
            title: 'Muzmo Song',
            artist: 'Streamer',
          ),
          cachedAt: now.subtract(const Duration(minutes: 1)),
        ),
      );

      await tester.pumpWidget(_host(_openCachedTracks, player));
      await _openAndLoad(tester);

      expect(find.text('3 tracks · 4.0 KB'), findsOneWidget);
      expect(find.text('Today'), findsOneWidget);
      expect(find.text('January 15, 2025'), findsOneWidget);
      expect(find.text('Muzmo Song'), findsOneWidget);

      // Порядок: новые сверху.
      final freshY = tester.getTopLeft(find.text('Fresh Soul')).dy;
      final muzmoY = tester.getTopLeft(find.text('Muzmo Song')).dy;
      final oldY = tester.getTopLeft(find.text('Old Soul')).dy;
      expect(freshY, lessThan(muzmoY));
      expect(muzmoY, lessThan(oldY));
    });

    testWidgets('свайп влево удаляет Soulseek-трек из нативного кэша', (
      tester,
    ) async {
      channel.cacheEntries = [_entry('ck1', 'Title A')];

      await tester.pumpWidget(_host(_openCachedTracks, player));
      await _openAndLoad(tester);

      await tester.drag(find.text('Title A'), const Offset(-600, 0));
      await tester.pumpAndSettle();

      expect(find.text('Title A'), findsNothing);
      final remove = methodCalls.where((c) => c.method == 'removeCache');
      expect(remove.single.arguments, {'cacheKey': 'ck1'});

      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('long-press открывает track settings sheet', (tester) async {
      channel.cacheEntries = [_entry('ck1', 'Title A')];

      await tester.pumpWidget(_host(_openCachedTracks, player));
      await _openAndLoad(tester);

      await tester.longPress(find.text('Title A'));
      await tester.pumpAndSettle();

      // Settings sheet с действиями как у плиток поиска.
      expect(find.text('Add to playlist'), findsOneWidget);
      expect(find.text('Play Next'), findsOneWidget);
      expect(find.text('Details'), findsOneWidget);
    });

    testWidgets(
      'ART-CACHE-01: long-press sheet подхватывает обложку из mem-кэша '
      '(трек играл в этой сессии)',
      (tester) async {
        final ap = ArtworkProvider.instance;
        ap.clearMemCache();
        addTearDown(ap.clearMemCache);

        channel.cacheEntries = [_entry('ck1', 'Title A')];

        await tester.pumpWidget(_host(_openCachedTracks, player));
        await _openAndLoad(tester);
        // Трек уже играл: findArtwork при воспроизведении положил найденный
        // URL в mem-кэш — эмулируем это тестовым хуком (сеть не трогаем).
        // Кладём после загрузки списка, чтобы плитка списка не тянула
        // CachedNetworkImage (в тестах нет path_provider): проверяется
        // обогащение именно в settings sheet.
        ap.cacheArtworkForTesting('Artist', 'Title A', 'https://img/cov.jpg');

        await tester.longPress(find.text('Title A'));
        await tester.pumpAndSettle();

        // trackFromCacheEntry не несёт artworkUrl; sheet обязан обогатить
        // трек синхронно из mem-кэша — Artwork получает URL вместо null.
        final artworks = tester
            .widgetList<Artwork>(find.byType(Artwork))
            .toList();
        expect(
          artworks.any((a) => a.url == 'https://img/cov.jpg'),
          isTrue,
          reason: 'settings sheet должен передать Artwork URL из mem-кэша',
        );
      },
    );
  });

  // ── PLAYER-DL-01 ───────────────────────────────────────────────────────

  group('PLAYER-DL-01: source-aware тайл Download', () {
    testWidgets('native cache hit → «Cached»', (tester) async {
      channel.cacheEntry = _entry('ck1', 'Soul Track');

      await tester.pumpWidget(
        _host(
          (ctx) => showTrackSettingsSheet(ctx, track: _soulseekTrack()),
          player,
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('Cached'), findsOneWidget);
      expect(find.text('Download'), findsNothing);
    });

    testWidgets(
      'тап Download → prefetch (native startDownload), прогресс и Cached из transferEvents',
      (tester) async {
        // Не в кэше, активного трансфера нет.
        channel.cacheEntry = null;
        channel.transferInfo = null;

        await tester.pumpWidget(
          _host(
            (ctx) => showTrackSettingsSheet(ctx, track: _soulseekTrack()),
            player,
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();

        expect(find.text('Download'), findsOneWidget);

        await tester.tap(find.text('Download'));
        await tester.pump();

        // Prefetch запустил нативную загрузку (dedupe downloadId = dl_ck1).
        expect(channel.startDownloadCalls, hasLength(1));
        expect(channel.startDownloadCalls.single['downloadId'], 'dl_ck1');

        // Прогресс из transferEvents → «Downloading… N%».
        channel.emitTransfer(
          const SoulseekTransferInfo(
            downloadId: 'dl_ck1',
            state: SoulseekTransferState.downloading,
            bytesReceived: 25500000,
            totalBytes: 51000000,
          ),
        );
        await tester.pump();
        expect(find.text('Downloading… 50%'), findsOneWidget);

        // Завершение → «Cached».
        channel.emitTransfer(
          const SoulseekTransferInfo(
            downloadId: 'dl_ck1',
            state: SoulseekTransferState.completed,
            bytesReceived: 51000000,
            totalBytes: 51000000,
            localPath: '/data/cache/ck1.flac',
          ),
        );
        await tester.pump();
        expect(find.text('Cached'), findsOneWidget);
      },
    );

    testWidgets(
      'скорость загрузки — подпись под прогрессом; queued без скорости',
      (tester) async {
        channel.cacheEntry = null;
        channel.transferInfo = null;

        await tester.pumpWidget(
          _host(
            (ctx) => showTrackSettingsSheet(ctx, track: _soulseekTrack()),
            player,
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Download'));
        await tester.pump();

        channel.emitTransfer(
          const SoulseekTransferInfo(
            downloadId: 'dl_ck1',
            state: SoulseekTransferState.queued,
          ),
        );
        await tester.pump();
        expect(find.text('Downloading…'), findsOneWidget);
        expect(find.text('Queued'), findsOneWidget);

        channel.emitTransfer(
          const SoulseekTransferInfo(
            downloadId: 'dl_ck1',
            state: SoulseekTransferState.downloading,
            bytesReceived: 25500000,
            totalBytes: 51000000,
            bytesPerSecond: 1258291,
          ),
        );
        await tester.pump();
        expect(find.text('Downloading… 50%'), findsOneWidget);
        expect(find.text('1.2 MB/s'), findsOneWidget);
      },
    );

    testWidgets('загрузка на паузе: меню показывает её как живую, «Paused»', (
      tester,
    ) async {
      channel.cacheEntry = null;
      channel.transferInfo = const SoulseekTransferInfo(
        downloadId: 'dl_ck1',
        state: SoulseekTransferState.paused,
        bytesReceived: 30,
        totalBytes: 100,
      );

      await tester.pumpWidget(
        _host(
          (ctx) => showTrackSettingsSheet(ctx, track: _soulseekTrack()),
          player,
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      // Не «Download» (повторный старт), а живая загрузка, ведущая в список.
      expect(find.text('Download'), findsNothing);
      expect(find.text('Downloading… 30%'), findsOneWidget);
      expect(find.text('Paused'), findsOneWidget);
      expect(find.byKey(const Key('track_download_progress')), findsOneWidget);
    });

    testWidgets('тап по идущей загрузке открывает список загрузок Soulseek', (
      tester,
    ) async {
      channel.cacheEntry = null;
      channel.transferInfo = null;

      await tester.pumpWidget(
        _host(
          (ctx) => showTrackSettingsSheet(ctx, track: _soulseekTrack()),
          player,
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Download'));
      await tester.pump();
      channel.emitTransfer(
        const SoulseekTransferInfo(
          downloadId: 'dl_ck1',
          state: SoulseekTransferState.downloading,
          bytesReceived: 100,
          totalBytes: 1000,
        ),
      );
      await tester.pump();

      await tester.tap(find.byKey(const Key('track_download_progress')));
      // Кэш читается из sqflite — под FakeAsync не завершается, поэтому
      // без pumpAndSettle (спиннер крутится).
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      // Шторка трека закрыта, вместо неё — страница Downloads.
      expect(find.text('Add to playlist'), findsNothing);
      expect(find.byType(DownloadsPage), findsOneWidget);
    });

    testWidgets('failed-событие сбрасывает состояние и показывает ошибку', (
      tester,
    ) async {
      channel.cacheEntry = null;
      channel.transferInfo = null;

      await tester.pumpWidget(
        _host(
          (ctx) => showTrackSettingsSheet(ctx, track: _soulseekTrack()),
          player,
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Download'));
      await tester.pump();

      channel.emitTransfer(
        const SoulseekTransferInfo(
          downloadId: 'dl_ck1',
          state: SoulseekTransferState.failed,
          errorCode: 'PEER_DISCONNECTED',
          message: 'peer gone',
        ),
      );
      await tester.pump();

      expect(find.textContaining('Download failed'), findsOneWidget);
      // Выхолаживаем SnackBar-таймер (иначе pending timer уронит тест).
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      // Кнопка вернулась в исходное состояние.
      expect(find.text('Download'), findsOneWidget);
    });

    testWidgets(
      'не-Soulseek трек: YoutubeCache-путь без native startDownload',
      (tester) async {
        const track = Track(
          id: 'mz_1',
          sourceId: 'muzmo',
          title: 'Web Track',
          artist: 'Artist',
        );

        await tester.pumpWidget(
          _host((ctx) => showTrackSettingsSheet(ctx, track: track), player),
        );
        // Запускаем построение sheet и файловую проверку в реальной async-зоне.
        await tester.runAsync(() async {
          await tester.tap(find.text('open'));
          await tester.pump();
          for (var i = 0; i < 50; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 20));
            await tester.pump();
            if (find.text('Download').evaluate().isNotEmpty) break;
          }
        });
        await tester.pumpAndSettle();

        // YoutubeCache пуст → «Download», soulseek-канал не тронут.
        expect(find.text('Download'), findsOneWidget);
        expect(channel.startDownloadCalls, isEmpty);
      },
    );
  });

  // ── QUALITY-01 ─────────────────────────────────────────────────────────

  group('UX-01: меню трека на крупном шрифте', () {
    testWidgets('360×800 при 200% не переполняет кнопки и плитки', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      channel.cacheEntry = null;
      channel.transferInfo = null;

      await tester.pumpWidget(
        _host(
          (ctx) => showTrackSettingsSheet(ctx, track: _soulseekTrack()),
          player,
          locale: const Locale('ru'),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Добавить в плейлист'), findsOneWidget);
      expect(find.text('Играть следующим'), findsOneWidget);
      expect(find.text('Изменить данные'), findsOneWidget);
    });
  });

  group('QUALITY-01: качество в деталях трека', () {
    testWidgets('qualityScore показывается как «N kbps»', (tester) async {
      const track = Track(
        id: 'mz_1',
        sourceId: 'muzmo',
        title: 'Web Track',
        artist: 'Artist',
        qualityScore: 320,
      );

      await tester.pumpWidget(
        _host((ctx) => showTrackDetailsSheet(ctx, track), player),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('320 kbps'), findsOneWidget);
      expect(find.text('unavailable'), findsNothing);
    });

    testWidgets('ru: дробная частота и задержка используют локаль', (
      tester,
    ) async {
      const track = Track(
        id: 'mz_3',
        sourceId: 'muzmo',
        title: 'Web Track',
        artist: 'Artist',
        extra: {'extension': 'flac', 'bitDepth': 16, 'sampleRate': 44100},
      );

      await tester.pumpWidget(
        _host(
          (ctx) => showTrackDetailsSheet(ctx, track),
          player,
          locale: const Locale('ru'),
          timingOffset: const Duration(milliseconds: 500),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('FLAC 16/44,1'), findsOneWidget);
      expect(find.textContaining('+500 мс'), findsOneWidget);
    });

    testWidgets(
      'без qualityScore → qualityLabel «FLAC 24/96» вместо unavailable',
      (tester) async {
        final track = _soulseekTrack();

        await tester.pumpWidget(
          _host((ctx) => showTrackDetailsSheet(ctx, track), player),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();

        expect(find.text('FLAC 24/96'), findsOneWidget);
        expect(find.text('unavailable'), findsNothing);
      },
    );

    testWidgets('кэш-трек: метка из extension (extra), без точного битрейта', (
      tester,
    ) async {
      final track = source.trackFromCacheEntry(_entry('ck9', 'Cache Track'));

      await tester.pumpWidget(
        _host((ctx) => showTrackDetailsSheet(ctx, track), player),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      // trackFromCacheEntry строит метку из extension («FLAC»).
      expect(find.text('FLAC'), findsOneWidget);
      expect(find.text('unavailable'), findsNothing);
    });

    testWidgets('нет данных качества → честное «unavailable»', (tester) async {
      const track = Track(
        id: 'mz_2',
        sourceId: 'muzmo',
        title: 'No Quality',
        artist: 'Artist',
      );

      await tester.pumpWidget(
        _host((ctx) => showTrackDetailsSheet(ctx, track), player),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('unavailable'), findsOneWidget);
    });
  });

  // ── Точка на кнопке меню плеера ───────────────────────────────────────

  group('Player menu badge: загрузка текущего трека', () {
    const badge = Key('player_menu_badge');

    MediaItem itemFor(Track t) => MediaItem(
      id: t.globalId,
      title: t.title,
      artist: t.artist,
      extras: {'sourceId': t.sourceId, 'trackId': t.id, ...t.extra},
    );

    // Событие доставляется в микротаске после кадра pump — setState
    // рисуется следующим кадром.
    Future<void> settle(WidgetTester tester) async {
      await tester.pump();
      await tester.pump();
    }

    Future<void> pumpActions(WidgetTester tester, Track track) async {
      final queueCtrl = QueueSheetController(vsync: tester);
      addTearDown(queueCtrl.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playerServiceProvider.overrideWithValue(player),
            // См. _host: не даём виджету тянуть audio_session/SQLite.
            lyricsTimingProvider.overrideWith(
              (ref) => LyricsTimingNotifier.seeded(
                const LyricsTimingState(output: AudioOutputKind.wired),
              ),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: PlayerBottomActions(
                player: player,
                item: itemFor(track),
                queueCtrl: queueCtrl,
                colors: AppColors.fixed,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('transfer-события текущего трека включают и гасят точку', (
      tester,
    ) async {
      channel.cacheEntry = null;
      channel.transferInfo = null;
      await pumpActions(tester, _soulseekTrack());
      expect(find.byKey(badge), findsNothing);

      channel.emitTransfer(
        const SoulseekTransferInfo(
          downloadId: 'dl_ck1',
          state: SoulseekTransferState.downloading,
          bytesReceived: 10,
          totalBytes: 100,
        ),
      );
      await settle(tester);
      expect(find.byKey(badge), findsOneWidget);

      // Чужая загрузка не влияет.
      channel.emitTransfer(
        const SoulseekTransferInfo(
          downloadId: 'dl_other',
          state: SoulseekTransferState.completed,
        ),
      );
      await settle(tester);
      expect(find.byKey(badge), findsOneWidget);

      channel.emitTransfer(
        const SoulseekTransferInfo(
          downloadId: 'dl_ck1',
          state: SoulseekTransferState.completed,
        ),
      );
      await settle(tester);
      expect(find.byKey(badge), findsNothing);
    });

    testWidgets(
      'точка красная и держится на паузе; гаснет на ручной отмене и на '
      'обрыве пира',
      (tester) async {
        channel.cacheEntry = null;
        channel.transferInfo = null;
        await pumpActions(tester, _soulseekTrack());

        Future<void> emit(
          SoulseekTransferState state, {
          String? errorCode,
        }) async {
          channel.emitTransfer(
            SoulseekTransferInfo(
              downloadId: 'dl_ck1',
              state: state,
              errorCode: errorCode,
            ),
          );
          await settle(tester);
        }

        Color dotColor() {
          final box = tester.widget<Container>(find.byKey(badge));
          return (box.decoration! as BoxDecoration).color!;
        }

        await emit(SoulseekTransferState.downloading);
        expect(dotColor(), Colors.redAccent);

        // Пауза — загрузка жива, её возобновят.
        await emit(SoulseekTransferState.paused);
        expect(find.byKey(badge), findsOneWidget);

        // Временный сбой → менеджер возвращает в очередь (ретрай).
        await emit(SoulseekTransferState.queued);
        expect(find.byKey(badge), findsOneWidget);

        await emit(SoulseekTransferState.cancelled);
        expect(find.byKey(badge), findsNothing);

        await emit(SoulseekTransferState.downloading);
        expect(find.byKey(badge), findsOneWidget);
        await emit(SoulseekTransferState.failed, errorCode: 'PEER_OFFLINE');
        expect(find.byKey(badge), findsNothing);
      },
    );

    testWidgets('пауза до открытия плеера — точка по снимку', (tester) async {
      channel.cacheEntry = null;
      channel.transferInfo = const SoulseekTransferInfo(
        downloadId: 'dl_ck1',
        state: SoulseekTransferState.paused,
      );
      await pumpActions(tester, _soulseekTrack());
      await settle(tester);
      expect(find.byKey(badge), findsOneWidget);
    });

    testWidgets('загрузка шла до открытия плеера — точка по снимку', (
      tester,
    ) async {
      channel.cacheEntry = null;
      channel.transferInfo = const SoulseekTransferInfo(
        downloadId: 'dl_ck1',
        state: SoulseekTransferState.queued,
      );
      await pumpActions(tester, _soulseekTrack());
      await settle(tester);
      expect(find.byKey(badge), findsOneWidget);
    });

    testWidgets('смена трека переподписывает: точка гаснет', (tester) async {
      channel.cacheEntry = null;
      channel.transferInfo = null;
      await pumpActions(tester, _soulseekTrack());
      channel.emitTransfer(
        const SoulseekTransferInfo(
          downloadId: 'dl_ck1',
          state: SoulseekTransferState.downloading,
        ),
      );
      await settle(tester);
      expect(find.byKey(badge), findsOneWidget);

      // Следующий трек (другой cacheKey) не качается.
      final next = _soulseekTrack(cacheKey: 'ck2');
      await pumpActions(
        tester,
        Track(
          id: 'res_2',
          sourceId: next.sourceId,
          title: 'Next',
          artist: next.artist,
          extra: next.extra,
        ),
      );
      await settle(tester);
      expect(find.byKey(badge), findsNothing);

      // События прошлого трека больше не влияют.
      channel.emitTransfer(
        const SoulseekTransferInfo(
          downloadId: 'dl_ck1',
          state: SoulseekTransferState.downloading,
        ),
      );
      await settle(tester);
      expect(find.byKey(badge), findsNothing);
    });

    testWidgets('не-Soulseek трек: точки нет', (tester) async {
      await pumpActions(
        tester,
        const Track(id: 'mz_1', sourceId: 'muzmo', title: 'Web', artist: 'A'),
      );
      expect(find.byKey(badge), findsNothing);
    });
  });
}
