// Regression-тест фильтра поиска по источникам (SearchFilterChips).
//
// История бага: когда пользователь выбирал конкретный источник, а по нему
// не было результатов, панель фильтров целиком скрывалась (условие
// `results.isNotEmpty || loading` в SearchPage). Из-за этого вернуться к
// «все источники» (тап по активному чипу) становилось невозможно — только
// сброс данных приложения.
//
// Тест рендерит настоящий SearchPage с настоящим SearchController (объявлен
// в ProviderScope без override), заводит состояние «выбран источник,
// результатов 0» и проверяет:
//   1) иконки фильтров по-прежнему видны;
//   2) тап по активному чипу возвращает источник на kAllSourcesId.
import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:rxdart/rxdart.dart';

import 'package:player/core/player_service_interface.dart';
import 'package:player/core/providers.dart';
import 'package:player/models/track.dart';
import 'package:player/search/search.dart' as search;
import 'package:player/sources/soulseek_models.dart';
import 'package:player/sources/source_registry.dart';
import 'package:player/sources/track_source.dart';
import 'package:player/ui/pages/search/search_bar_widgets.dart';
import 'package:player/ui/pages/search_page.dart';
import 'package:player/ui/pages/soulseek_settings_page.dart';

import '../setup/test_harness.dart';

/// Fake-плеер: только чтобы playerServiceProvider был валиден в ProviderScope.
class _FakePlayer implements PlayerServiceInterface {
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

/// Fake-источник поиска (без сети): всегда возвращает пустой результат.
class _EmptySource extends TrackSource {
  _EmptySource({required this.id, this.displayName = ''});

  @override
  final String id;

  @override
  final String displayName;

  @override
  Future<List<Track>> search(String query, {int limit = 20}) async => const [];

  @override
  Future<String> resolveStreamUrl(Track track) async =>
      'https://example.com/stream.mp3';

  @override
  Future<void> dispose() async {}
}

/// Fake-источник, который падает по сети (SRC-03 warning dot).
class _FailingSource extends _EmptySource {
  _FailingSource({required super.id, super.displayName});

  @override
  Future<List<Track>> search(String query, {int limit = 20}) async {
    throw SocketException('offline');
  }
}

class _RecordingSource extends _EmptySource {
  _RecordingSource({required super.id, required super.displayName});

  final queries = <String>[];
  bool available = true;

  @override
  Future<List<Track>> search(String query, {int limit = 20}) async {
    queries.add(query);
    if (!available) return const [];
    return [
      Track(
        id: '1',
        sourceId: id,
        title: '$displayName result',
        artist: 'Test',
      ),
    ];
  }
}

void main() {
  TestHarness.ensureInitialized(noIsolate: true);

  setUp(() async => await TestHarness.setUpDb());
  tearDown(() async => await TestHarness.tearDownDb());

  testWidgets(
    'filter chips stay visible when the selected source has 0 results and '
    'allow returning to all sources',
    (tester) async {
      // Два зарегистрированных источника — из них строятся чипы фильтров.
      final sourceA = _EmptySource(id: 'fake_a', displayName: 'Fake A');
      final sourceB = _EmptySource(id: 'fake_b', displayName: 'Fake B');
      SourceRegistry.instance.register(sourceA);
      SourceRegistry.instance.register(sourceB);
      addTearDown(() async => await SourceRegistry.instance.disposeAll());

      await tester.pumpWidget(
        ProviderScope(
          overrides: [playerServiceProvider.overrideWithValue(_FakePlayer())],
          child: const MaterialApp(
            home: SearchPage(
              showNowPlayingOverlay: false,
              showInPageSearchBar: true,
            ),
          ),
        ),
      );

      // Доступ к реальному контроллеру поиска через контейнер провайдеров.
      final container = ProviderScope.containerOf(
        tester.element(find.byType(SearchPage)),
      );
      final controller = container.read(searchProvider.notifier);

      // Заводим состояние «выбран источник, результатов 0»: ищем в источнике,
      // который всегда возвращает пустой список.
      controller.setSourceId('fake_a');
      await controller.search('nothing matches');
      // В testWidgets нельзя `await Future.delayed` в теле теста (таймер в
      // FakeAsync-зоне продвигается только через tester.pump), поэтому
      // просто рисуем следующий кадр, чтобы чипы отрисовались.
      await tester.pump();

      expect(container.read(searchProvider).results, isEmpty);
      expect(container.read(searchProvider).loading, false);
      expect(container.read(searchProvider).sourceId, 'fake_a');

      // 1) Чипы фильтров видны, даже несмотря на 0 результатов по источнику.
      expect(
        find.byKey(const ValueKey<String>('search-filter-fake_a')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('search-filter-fake_b')),
        findsOneWidget,
      );

      // 2) Тап по активному чипу возвращает на «все источники» (kAllSourcesId).
      await tester.tap(
        find.byKey(const ValueKey<String>('search-filter-fake_a')),
      );
      await tester.pump();
      expect(container.read(searchProvider).sourceId, search.kAllSourcesId);

      // После сброса фильтра чипы остаются видимыми.
      expect(
        find.byKey(const ValueKey<String>('search-filter-fake_a')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('search-filter-fake_b')),
        findsOneWidget,
      );
    },
  );

  testWidgets('a source that failed by network gets a warning dot (SRC-03)', (
    tester,
  ) async {
    SourceRegistry.instance.register(
      _EmptySource(id: 'fake_ok', displayName: 'Fake OK'),
    );
    SourceRegistry.instance.register(
      _FailingSource(id: 'fake_down', displayName: 'Fake Down'),
    );
    addTearDown(() async => await SourceRegistry.instance.disposeAll());

    await tester.pumpWidget(
      ProviderScope(
        overrides: [playerServiceProvider.overrideWithValue(_FakePlayer())],
        child: const MaterialApp(
          home: SearchPage(
            showNowPlayingOverlay: false,
            showInPageSearchBar: true,
          ),
        ),
      ),
    );

    final container = ProviderScope.containerOf(
      tester.element(find.byType(SearchPage)),
    );
    await container.read(searchProvider.notifier).search('anything');
    await tester.pump();
    await tester.pump();

    expect(container.read(searchProvider).failedSourceIds, {'fake_down'});
    expect(
      find.byKey(const ValueKey<String>('search-filter-warning-fake_down')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('search-filter-warning-fake_ok')),
      findsNothing,
    );
    expect(
      find.byTooltip(
        'Last search failed: network error. Select the source to retry.',
      ),
      findsOneWidget,
    );
  });

  testWidgets(
    'when every source fails the empty state explains it and links to Network',
    (tester) async {
      SourceRegistry.instance.register(_FailingSource(id: 'fake_a'));
      SourceRegistry.instance.register(_FailingSource(id: 'fake_b'));
      addTearDown(() async => await SourceRegistry.instance.disposeAll());

      await tester.pumpWidget(
        ProviderScope(
          overrides: [playerServiceProvider.overrideWithValue(_FakePlayer())],
          child: const MaterialApp(
            home: SearchPage(
              showNowPlayingOverlay: false,
              showInPageSearchBar: true,
            ),
          ),
        ),
      );

      final container = ProviderScope.containerOf(
        tester.element(find.byType(SearchPage)),
      );
      await container.read(searchProvider.notifier).search('anything');
      await tester.pump();
      await tester.pump();

      expect(find.textContaining("Couldn't reach any source"), findsOneWidget);
      expect(find.text('Network settings'), findsOneWidget);
    },
  );

  testWidgets(
    'a selected source with no matches ignores failures of other sources',
    (tester) async {
      SourceRegistry.instance.register(
        _FailingSource(id: 'fake_down', displayName: 'Fake Down'),
      );
      SourceRegistry.instance.register(
        _EmptySource(id: 'fake_ok', displayName: 'Fake OK'),
      );
      addTearDown(() async => await SourceRegistry.instance.disposeAll());

      await tester.pumpWidget(
        ProviderScope(
          overrides: [playerServiceProvider.overrideWithValue(_FakePlayer())],
          child: const MaterialApp(
            home: SearchPage(
              showNowPlayingOverlay: false,
              showInPageSearchBar: true,
            ),
          ),
        ),
      );

      final container = ProviderScope.containerOf(
        tester.element(find.byType(SearchPage)),
      );
      final controller = container.read(searchProvider.notifier);

      // «Все»: Fake Down падает, Fake OK отвечает пусто.
      await controller.search('anything');
      await tester.pump();
      await tester.pump();
      expect(container.read(searchProvider).failedSourceIds, {'fake_down'});

      // Выбираем исправный источник с пустой выдачей.
      controller.setSourceId('fake_ok');
      await controller.search('anything');
      await tester.pump();
      await tester.pump();

      expect(container.read(searchProvider).failedSourceIds, {'fake_down'});
      expect(find.text('No matches found. Try another query.'), findsOneWidget);
      expect(
        find.textContaining("Some sources couldn't be reached"),
        findsNothing,
      );
    },
  );

  group('Soulseek filter connection state', () {
    const soulseekChip = ValueKey<String>('search-filter-soulseek');

    /// SearchPage с источниками `fake_a` + `soulseek` и подменённым статусом
    /// соединения; возвращает контейнер провайдеров.
    Future<ProviderContainer> pumpSearch(
      WidgetTester tester,
      SoulseekConnectionState? state, {
      bool unknown = false,
    }) async {
      SourceRegistry.instance.register(_EmptySource(id: 'fake_a'));
      SourceRegistry.instance.register(_EmptySource(id: 'soulseek'));
      addTearDown(() async => await SourceRegistry.instance.disposeAll());

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playerServiceProvider.overrideWithValue(_FakePlayer()),
            soulseekConnectionProvider.overrideWith(
              (ref) => unknown
                  ? const Stream<SoulseekConnectionEvent?>.empty()
                  : Stream.value(
                      state == null
                          ? null
                          : SoulseekConnectionEvent(state: state),
                    ),
            ),
          ],
          child: const MaterialApp(
            home: SearchPage(
              showNowPlayingOverlay: false,
              showInPageSearchBar: true,
            ),
          ),
        ),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(SearchPage)),
      );
      await container.read(searchProvider.notifier).search('anything');
      await tester.pump();
      await tester.pump();
      return container;
    }

    bool isDashed(WidgetTester tester) => tester
        .widgetList<CustomPaint>(
          find.descendant(
            of: find.byKey(soulseekChip),
            matching: find.byType(CustomPaint),
          ),
        )
        .any((p) => p.painter is DashedCirclePainter);

    for (final state in [
      SoulseekConnectionState.disconnected,
      SoulseekConnectionState.connecting,
      SoulseekConnectionState.reconnecting,
      SoulseekConnectionState.failed,
    ]) {
      testWidgets('${state.name}: dashed outline', (tester) async {
        await pumpSearch(tester, state);
        expect(find.byKey(soulseekChip), findsOneWidget);
        expect(isDashed(tester), isTrue);
      });
    }

    testWidgets('connected: solid outline, tap selects the source', (
      tester,
    ) async {
      final container = await pumpSearch(
        tester,
        SoulseekConnectionState.connected,
      );
      expect(isDashed(tester), isFalse);

      await tester.tap(find.byKey(soulseekChip));
      await tester.pump();
      expect(container.read(searchProvider).sourceId, 'soulseek');
    });

    testWidgets('state not known yet (UNKNOWN): dashed outline', (
      tester,
    ) async {
      await pumpSearch(tester, null, unknown: true);
      expect(isDashed(tester), isTrue);
    });

    testWidgets('unavailable on platform (null): solid outline', (
      tester,
    ) async {
      await pumpSearch(tester, null);
      expect(isDashed(tester), isFalse);
    });

    testWidgets(
      'disconnected: tap opens Soulseek settings at Connection instead of '
      'selecting',
      (tester) async {
        // Низкий экран: секция Connection изначально вне viewport/cacheExtent.
        tester.view.physicalSize = const Size(400, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final container = await pumpSearch(
          tester,
          SoulseekConnectionState.disconnected,
        );

        await tester.tap(find.byKey(soulseekChip));
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }

        // Страница показывает карточку статуса: кнопка Connect на экране.
        final header = find.text('Connect');
        expect(header, findsOneWidget);
        final y = tester.getTopLeft(header).dy;
        expect(y, inInclusiveRange(0, 640));

        final page = tester.widget<SoulseekSettingsPage>(
          find.byType(SoulseekSettingsPage),
        );
        expect(page.initialSection, SoulseekSettingsSection.connection);
        expect(container.read(searchProvider).sourceId, search.kAllSourcesId);
      },
    );

    testWidgets('disconnected but selected: tap still deselects', (
      tester,
    ) async {
      final container = await pumpSearch(
        tester,
        SoulseekConnectionState.disconnected,
      );
      container.read(searchProvider.notifier).setSourceId('soulseek');
      await tester.pump();

      await tester.tap(find.byKey(soulseekChip));
      await tester.pump();
      expect(find.byType(SoulseekSettingsPage), findsNothing);
      expect(container.read(searchProvider).sourceId, search.kAllSourcesId);
    });

    testWidgets('connecting from the filter resumes the active query', (
      tester,
    ) async {
      final regular = _RecordingSource(id: 'fake_a', displayName: 'Fake A');
      final soulseek = _RecordingSource(id: 'soulseek', displayName: 'Soulseek')
        ..available = false;
      SourceRegistry.instance.register(regular);
      SourceRegistry.instance.register(soulseek);
      addTearDown(() async => await SourceRegistry.instance.disposeAll());

      final connection = StreamController<SoulseekConnectionEvent?>();
      addTearDown(connection.close);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playerServiceProvider.overrideWithValue(_FakePlayer()),
            soulseekConnectionProvider.overrideWith((ref) => connection.stream),
          ],
          child: const MaterialApp(
            home: SearchPage(showNowPlayingOverlay: false),
          ),
        ),
      );
      connection.add(
        const SoulseekConnectionEvent(
          state: SoulseekConnectionState.disconnected,
        ),
      );
      await tester.pump();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(SearchPage)),
      );
      const query = 'Daft Punk';
      await container.read(searchProvider.notifier).search(query);
      await tester.pumpAndSettle();
      final regularResults = container.read(searchProvider).results;
      expect(regularResults.single.sourceId, regular.id);
      expect(container.read(searchProvider).isolatedResults, isEmpty);

      await tester.tap(find.byKey(soulseekChip));
      await tester.pumpAndSettle();
      expect(find.byType(SoulseekSettingsPage), findsOneWidget);

      const connected = SoulseekConnectionEvent(
        state: SoulseekConnectionState.connected,
      );
      soulseek.available = true;
      connection.add(connected);
      await tester.pump();
      connection.add(connected);
      await tester.pump();
      expect(
        container.read(searchProvider).isolatedResults.map((t) => t.sourceId),
        [soulseek.id],
      );

      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();
      final state = container.read(searchProvider);
      expect(state.query, query);
      expect(state.sourceId, search.kAllSourcesId);
      expect(state.results, same(regularResults));
      expect(state.isolatedLoading, isFalse);
      expect(regular.queries, [query]);
      expect(soulseek.queries, [query]);
      expect(find.text('Soulseek result'), findsOneWidget);
    });
  });
}
