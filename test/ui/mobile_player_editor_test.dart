import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart' show LoopMode;
import 'package:player/core/lyrics/lyrics.dart';

import 'package:player/core/lyrics/lyrics_providers.dart';
import 'package:player/core/lyrics/lyrics_query.dart';
import 'package:player/core/lyrics/lyrics_service.dart';
import 'package:player/core/mobile_player/player_layout.dart';
import 'package:player/core/mobile_player/player_layout_library.dart';
import 'package:player/core/player_service_interface.dart';
import 'package:player/core/providers.dart';
import 'package:player/core/providers/mobile_player_layout_provider.dart';
import 'package:player/l10n/app_localizations.dart';
import 'package:player/models/track.dart';
import 'package:player/ui/pages/player/layout/mobile_player_editor_page.dart';
import 'package:player/ui/pages/player/layout/player_layout_canvas.dart';
import 'package:player/ui/pages/player/layout/player_layout_elements.dart';
import 'package:player/ui/pages/player/player_interactive_artwork.dart';
import 'package:player/ui/pages/player/player_lyrics_panel.dart';
import 'package:player/ui/pages/player/player_progress_bar.dart';
import 'package:player/ui/pages/player/player_title_scroller.dart';
import 'package:player/ui/pages/player_page.dart';

import '../support/fake_lyrics_overrides.dart';

const _item = MediaItem(
  id: 'editor-track',
  title: 'Song',
  artist: 'Artist',
  duration: Duration(seconds: 200),
);

class _FakePlayer implements PlayerServiceInterface {
  final _media = StreamController<MediaItem?>.broadcast();
  final _position = StreamController<Duration>.broadcast();
  final _duration = StreamController<Duration?>.broadcast();
  final _state = StreamController<PlaybackState>.broadcast();
  final _loop = StreamController<LoopMode>.broadcast();

  final List<Duration> seeks = <Duration>[];
  int loopCycles = 0;

  _FakePlayer() {
    _media.add(_item);
  }

  @override
  Future<void> seek(Duration position) async {
    seeks.add(position);
  }

  @override
  Future<void> cycleLoopMode() async {
    loopCycles++;
  }

  @override
  Stream<MediaItem?> get mediaItem => _media.stream;

  @override
  Stream<Duration> get positionStream => _position.stream;

  @override
  Stream<Duration?> get durationStream => _duration.stream;

  @override
  Stream<PlaybackState> get playbackState => _state.stream;

  @override
  Stream<bool> get playingStream => _state.stream.map((state) => state.playing);

  @override
  List<Track> get trackQueue => const [];

  @override
  Stream<List<Track>> get trackQueueStream => const Stream.empty();

  @override
  int get currentIndex => 0;

  @override
  Stream<int> get currentIndexStream => const Stream.empty();

  @override
  Stream<LoopMode> get loopModeStream => _loop.stream;

  @override
  LoopMode get loopMode => LoopMode.off;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _EmptyLyricsService extends LyricsService {
  @override
  Future<LyricsFetchResult> fetch(LyricsQuery query) async =>
      const LyricsFetchResult.notFound();
}

class _SyncedLyricsService extends LyricsService {
  @override
  Future<LyricsFetchResult> fetch(LyricsQuery query) async =>
      const LyricsFetchResult.ok(
        Lyrics(
          lines: [
            LyricsLine(time: Duration.zero, text: 'First line'),
            LyricsLine(time: Duration(seconds: 10), text: 'Second line'),
            LyricsLine(time: Duration(seconds: 20), text: 'Third line'),
          ],
          synced: true,
        ),
      );
}

class _RecordingNotifier extends MobilePlayerLayoutNotifier {
  _RecordingNotifier(MobilePlayerLayout initial) : super(initialState: initial);

  MobilePlayerLayout? saved;
  bool failNext = false;
  int writes = 0;
  int _newCounter = 0;

  void _store(
    String configId,
    MobilePlayerLayout layout, {
    MobilePlayerLayout? lyricsLayout,
  }) {
    final normalized = layout.sanitized();
    saved = normalized;
    writes++;
    final exists = state.byId(configId) != null;
    final configs = [
      for (final config in state.configs)
        config.id == configId
            ? config.copyWith(
                layout: normalized,
                lyricsLayout: lyricsLayout,
                clearLyricsLayout: lyricsLayout == null,
              )
            : config,
    ];
    if (!exists) {
      configs.add(
        MobilePlayerLayoutConfig(
          id: configId,
          name: '',
          layout: normalized,
          lyricsLayout: lyricsLayout,
        ),
      );
    }
    state = state.copyWith(
      configs: configs,
      activeId: configId,
      loaded: true,
      hasStoredLayout: true,
      clearNotice: true,
    );
  }

  @override
  Future<void> apply(MobilePlayerLayout layout) async {
    if (failNext) {
      failNext = false;
      throw StateError('sqlite write failed');
    }
    _store(state.activeId, layout);
  }

  @override
  Future<void> applyToConfig(
    String configId,
    MobilePlayerLayout layout, {
    MobilePlayerLayout? lyricsLayout,
  }) async {
    if (failNext) {
      failNext = false;
      throw StateError('sqlite write failed');
    }
    final initial = state.initialConfig;
    if (configId == initial.id &&
        (lyricsLayout != null ||
            !sameLayoutGeometry(layout.sanitized(), initial.layout))) {
      _store('cfg-test-${++_newCounter}', layout, lyricsLayout: lyricsLayout);
      return;
    }
    _store(configId, layout, lyricsLayout: lyricsLayout);
  }

  @override
  Future<String> saveAsNew(
    String name,
    MobilePlayerLayout layout, {
    bool activate = false,
    MobilePlayerLayout? lyricsLayout,
  }) async {
    final id = 'cfg-test-${++_newCounter}';
    final normalized = layout.sanitized();
    saved = normalized;
    writes++;
    state = state.copyWith(
      configs: [
        ...state.configs,
        MobilePlayerLayoutConfig(
          id: id,
          name: name,
          layout: normalized,
          lyricsLayout: lyricsLayout,
        ),
      ],
      activeId: activate ? id : state.activeId,
    );
    return id;
  }

  @override
  Future<void> updateConfig(
    String id, {
    String? name,
    MobilePlayerLayout? layout,
    bool? activate,
  }) async {
    writes++;
    state = state.copyWith(
      configs: [
        for (final config in state.configs)
          config.id == id
              ? config.copyWith(name: name?.trim(), layout: layout?.sanitized())
              : config,
      ],
      activeId: (activate ?? false) ? id : state.activeId,
    );
  }

  @override
  Future<void> deleteConfig(String id) async {
    writes++;
    state = state.copyWith(
      configs: state.configs.where((config) => config.id != id).toList(),
      activeId: state.activeId == id
          ? MobilePlayerLayoutConfig.initialId
          : state.activeId,
      clearNotice: true,
    );
  }

  @override
  Future<void> activateConfig(String id) async {
    writes++;
    state = state.copyWith(activeId: id, clearNotice: true);
  }
}

Widget _host({
  required _RecordingNotifier notifier,
  required _FakePlayer player,
  Widget? page,
  Locale? locale,
  LyricsService? lyricsService,
}) {
  return ProviderScope(
    overrides: [
      playerServiceProvider.overrideWithValue(player),
      lyricsServiceProvider.overrideWithValue(
        lyricsService ?? _EmptyLyricsService(),
      ),
      lyricsOverridesProvider.overrideWithValue(const NoopLyricsOverrides()),
      mobilePlayerLayoutProvider.overrideWith((ref) => notifier),
    ],
    child: MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home:
          page ??
          MobilePlayerEditorPage(
            initialLayout: notifier.state.layout,
            previewItem: _item,
          ),
    ),
  );
}

double _elementTopDp(WidgetTester tester, String id) {
  final canvas = tester.getRect(find.byType(PlayerLayoutCanvas));
  final element = tester.getRect(
    find.byKey(ValueKey('player_layout_element_$id')),
  );
  return (element.top - canvas.top) / (canvas.width / 400);
}

Future<void> _expandPanel(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('player_layout_panel_toggle')));
  await tester.pumpAndSettle();
}

void main() {
  MobilePlayerLayout draftOf(WidgetTester tester) =>
      tester.widget<PlayerLayoutCanvas>(find.byType(PlayerLayoutCanvas)).layout;

  setUp(() {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    binding.platformDispatcher.textScaleFactorTestValue = 1.0;
  });
  tearDown(() {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    binding.platformDispatcher.clearTextScaleFactorTestValue();
  });

  for (final width in [320.0, 360.0, 430.0]) {
    testWidgets('stock reference fits its content at $width dp and 200% text', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, width * 2.2);
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(top: 36, bottom: 42);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      final notifier = _RecordingNotifier(
        MobilePlayerLayoutTemplates.current(),
      );
      await tester.pumpWidget(
        _host(
          notifier: notifier,
          player: _FakePlayer(),
          locale: const Locale('ru'),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final playerScroll = find
          .descendant(
            of: find.byType(PlayerContent),
            matching: find.byType(Scrollable),
          )
          .first;
      expect(
        tester.state<ScrollableState>(playerScroll).position.maxScrollExtent,
        closeTo(0, 0.1),
      );
      expect(
        tester.getSize(find.byType(PlayerTitleScroller)).height,
        greaterThan(30),
      );
      final mode = find.byKey(const Key('player_layout_mode_lyrics'));
      expect(tester.getRect(mode).right, lessThan(width));
      expect(tester.getSize(mode), const Size(48, 48));
      expect(find.byTooltip('С текстом песни'), findsOneWidget);
      final viewport = find.byKey(
        const ValueKey('player_layout_canvas_viewport'),
      );
      expect(
        tester.getRect(viewport).top -
            tester.getRect(find.byType(AppBar)).bottom,
        56,
      );

      final more = find.byKey(const Key('player_layout_element_more'));
      await tester.ensureVisible(more);
      await tester.pumpAndSettle();
      expect(tester.getRect(viewport).contains(tester.getCenter(more)), isTrue);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the live custom canvas receives the editor content width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final notifier = _RecordingNotifier(MobilePlayerLayoutTemplates.vertical());
    final player = _FakePlayer();
    await tester.pumpWidget(
      _host(notifier: notifier, player: player, page: const PlayerPage()),
    );
    player._media.add(_item);
    await tester.pumpAndSettle();

    final artwork = tester.getRect(find.byType(PlayerLayoutArtwork));
    expect(artwork.left, MobilePlayerBounds.contentPadding);
    expect(artwork.width, 360 - MobilePlayerBounds.contentPadding * 2);
  });

  testWidgets('landscape gutters scroll past a full-height lyrics panel', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 880);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final normal = MobilePlayerLayoutTemplates.current().copyWith(
      template: MobilePlayerLayoutTemplate.custom,
    );
    final lyrics = MobilePlayerLayoutTemplates.lyrics();
    const panel = MobilePlayerElementId.lyricsPanel;
    final notifier = _RecordingNotifier(normal);
    await notifier.applyToConfig(
      notifier.state.activeId,
      normal,
      lyricsLayout: lyrics.withElement(
        panel,
        lyrics[panel].copyWith(
          variant: PlayerElementVariants.lyricsPanelCompact,
        ),
      ),
    );
    final player = _FakePlayer();
    await tester.pumpWidget(
      _host(notifier: notifier, player: player, page: const PlayerPage()),
    );
    player._media.add(_item);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('player_bottom_row_lyrics')));
    await tester.pumpAndSettle();

    tester.view.physicalSize = const Size(800, 280);
    await tester.pumpAndSettle();
    final panelFinder = find.byKey(
      const Key('player_layout_element_lyrics_panel'),
    );
    final before = tester.getRect(panelFinder);
    expect(before.width, 480);
    expect(before.center.dx, 400);

    await tester.dragFrom(Offset(before.left - 48, 220), const Offset(0, -160));
    await tester.pumpAndSettle();
    final after = tester.getRect(panelFinder);
    expect(after.top, lessThan(before.top - 100));
    expect(after.left, before.left);
  });

  testWidgets('first drag keeps artwork, artist and time labels stable', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final player = _FakePlayer();
    await tester.pumpWidget(
      _host(
        notifier: _RecordingNotifier(MobilePlayerLayoutTemplates.current()),
        player: player,
      ),
    );
    player._state.add(
      PlaybackState(processingState: AudioProcessingState.ready),
    );
    await tester.pumpAndSettle();

    final previous = find.byKey(const Key('player_layout_gesture_previous'));
    await tester.ensureVisible(previous);
    await tester.pumpAndSettle();
    final track = find.byKey(const Key('player_layout_content_box_track'));
    final stockPainter = tester
        .widget<CustomPaint>(
          find
              .descendant(
                of: find.byType(PlayerProgressBar),
                matching: find.byType(CustomPaint),
              )
              .first,
        )
        .painter;
    final artwork = find.byType(PlayerInteractiveArtwork);
    final before = tester.getRect(artwork);
    final titleZone = find.byKey(const Key('player_layout_gesture_title'));
    final titleBefore = tester.getRect(titleZone);
    final artist = find.byKey(const Key('player_layout_gesture_artist'));
    final artistBefore = tester.getRect(artist);
    final elapsedZone = find.byKey(const Key('player_layout_gesture_elapsed'));
    final elapsedZoneBefore = tester.getRect(elapsedZone);
    final remainingZone = find.byKey(
      const Key('player_layout_gesture_remaining'),
    );
    final remainingZoneBefore = tester.getRect(remainingZone);
    final elapsed = find.text('00:00');
    final duration = find.text('03:20');
    final elapsedLeft = tester.getRect(elapsed).left;
    final durationRight = tester.getRect(duration).right;
    FontWeight? effectiveWeight(Finder label) {
      final text = tester.widget<Text>(label);
      return DefaultTextStyle.of(
        tester.element(label),
      ).style.merge(text.style).fontWeight;
    }

    final timeWeights = (effectiveWeight(elapsed), effectiveWeight(duration));

    void expectTimeAnchors() {
      expect(elapsed, findsOneWidget);
      expect(duration, findsOneWidget);
      expect(tester.getRect(elapsed).left, closeTo(elapsedLeft, 0.1));
      expect(tester.getRect(duration).right, closeTo(durationRight, 0.1));
      expect((
        effectiveWeight(elapsed),
        effectiveWeight(duration),
      ), timeWeights);
    }

    void expectRectStable(Finder finder, Rect expected, String label) {
      final actual = tester.getRect(finder);
      expect(actual.left, closeTo(expected.left, 0.1), reason: '$label left');
      expect(actual.top, closeTo(expected.top, 0.1), reason: '$label top');
      expect(
        actual.width,
        closeTo(expected.width, 0.1),
        reason: '$label width',
      );
      expect(
        actual.height,
        closeTo(expected.height, 0.1),
        reason: '$label height',
      );
    }

    final gesture = await tester.startGesture(tester.getCenter(previous));
    await gesture.moveBy(const Offset(0, -26));
    await gesture.moveBy(const Offset(0, -10));
    await tester.pump();

    final during = tester.getRect(artwork);
    expect(during.width, closeTo(before.width, 0.1));
    expect(during.top, closeTo(before.top, 0.1));
    expect(tester.getRect(artist).width, closeTo(artistBefore.width, 0.1));
    expect(
      tester.getRect(artist).center.dx,
      closeTo(artistBefore.center.dx, 0.1),
    );
    expectTimeAnchors();
    expectRectStable(titleZone, titleBefore, 'title');
    expectRectStable(elapsedZone, elapsedZoneBefore, 'elapsed');
    expectRectStable(remainingZone, remainingZoneBefore, 'remaining');
    final painters = tester.widgetList<CustomPaint>(
      find.descendant(of: track, matching: find.byType(CustomPaint)),
    );
    expect(
      painters.map((widget) => widget.painter.runtimeType),
      contains(stockPainter.runtimeType),
    );
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.getRect(artwork).top, closeTo(before.top, 0.1));
    expect(tester.getRect(artist).width, closeTo(artistBefore.width, 0.1));
    expectTimeAnchors();
    expectRectStable(titleZone, titleBefore, 'title after');
    expectRectStable(elapsedZone, elapsedZoneBefore, 'elapsed after');
    expectRectStable(remainingZone, remainingZoneBefore, 'remaining after');
  });

  testWidgets('changing title alignment keeps the original cover frame', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _host(
        notifier: _RecordingNotifier(MobilePlayerLayoutTemplates.current()),
        player: _FakePlayer(),
      ),
    );
    await tester.pumpAndSettle();
    await _expandPanel(tester);
    await tester.tap(find.text('Track title').first);
    await tester.pumpAndSettle();
    final alignLeft = find.byIcon(Icons.format_align_left_rounded);
    await tester.ensureVisible(alignLeft);
    final artwork = find.byType(PlayerInteractiveArtwork);
    final width = tester.getSize(artwork).width;
    double artworkTop() =>
        tester.getTopLeft(artwork).dy -
        tester.getTopLeft(find.byType(PlayerLayoutCanvas)).dy;
    final top = artworkTop();
    double artistTop() =>
        tester.getTopLeft(find.text(_item.artist!).first).dy -
        tester.getTopLeft(find.byType(PlayerLayoutCanvas)).dy;
    final artistBefore = artistTop();

    await tester.tap(alignLeft);
    await tester.pumpAndSettle();
    expect(
      tester.widget<PlayerLayoutTitle>(find.byType(PlayerLayoutTitle)).align,
      'left',
    );
    expect(tester.getSize(artwork).width, closeTo(width, 0.1));
    expect(artworkTop(), closeTo(top, 0.1));
    expect(artistTop(), closeTo(artistBefore, 0.1));
  });

  for (final id in ['previous', 'next']) {
    testWidgets('dragging $id preserves its stock shape on a narrow screen', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(272, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _host(
          notifier: _RecordingNotifier(MobilePlayerLayoutTemplates.current()),
          player: _FakePlayer(),
        ),
      );
      await tester.pumpAndSettle();

      final target = find.byKey(Key('player_layout_gesture_$id'));
      final before = tester.getRect(target);
      final surface = find.descendant(
        of: find.byKey(Key('player_layout_content_box_$id')),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is DecoratedBox &&
              widget.decoration is BoxDecoration &&
              (widget.decoration as BoxDecoration).borderRadius != null,
        ),
      );

      void expectMovedWithoutResizing() {
        final moved = tester.getRect(surface);
        final gestureBounds = tester.getRect(target);
        final border = find.byKey(Key('player_layout_border_$id'));
        expect(gestureBounds, moved);
        expect(tester.getRect(border), moved);
        expect(moved.width, closeTo(before.width, 0.1));
        expect(moved.height, closeTo(before.height, 0.1));
        expect(moved.left, closeTo(before.left, 0.1));
        expect(moved.top, greaterThan(before.top));
      }

      final gesture = await tester.startGesture(before.center);
      await gesture.moveBy(const Offset(0, 20));
      await gesture.moveBy(const Offset(0, 10));
      await tester.pump();
      expectMovedWithoutResizing();
      await gesture.up();
      await tester.pumpAndSettle();
      expectMovedWithoutResizing();

      final layout = draftOf(tester);
      final element = MobilePlayerElementId.fromId(id)!;
      expect(layout.sanitized()[element], layout[element]);
    });
  }

  testWidgets('editing artwork keeps the unedited lyrics scene in place', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final notifier = _RecordingNotifier(MobilePlayerLayoutTemplates.current());
    await tester.pumpWidget(_host(notifier: notifier, player: _FakePlayer()));
    await tester.pumpAndSettle();

    final lyrics = find.byKey(const Key('player_layout_mode_lyrics'));
    final normal = find.byKey(const Key('player_layout_mode_player'));
    final lyricsField = find.byType(PlayerLyricsField);
    final miniArtwork = find.byKey(const Key('player_layout_gesture_artwork'));
    await tester.tap(lyrics);
    await tester.pumpAndSettle();
    final fieldBefore = tester.getRect(lyricsField);
    final miniBefore = tester.getRect(miniArtwork);
    await tester.tap(normal);
    await tester.pumpAndSettle();

    final artwork = find.byType(PlayerInteractiveArtwork);
    final artworkWidth = tester.getSize(artwork).width;
    final handle = find.byKey(const Key('player_layout_resize_handle'));
    await tester.ensureVisible(handle);
    final resize = await tester.startGesture(tester.getCenter(handle));
    await resize.moveBy(const Offset(-35, -35));
    await resize.moveBy(const Offset(-30, -30));
    await tester.pump();
    expect(tester.getSize(artwork).width, lessThan(artworkWidth));
    await resize.up();
    await tester.pumpAndSettle();

    await tester.tap(lyrics);
    await tester.pumpAndSettle();
    expect(tester.getRect(lyricsField), fieldBefore);
    expect(tester.getRect(miniArtwork), miniBefore);
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(notifier.state.activeConfig.lyricsLayout, isNull);
    expect(notifier.state.layout.independentActions, isFalse);

    final applied = _RecordingNotifier(notifier.state.layout);
    final player = _FakePlayer();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      _host(notifier: applied, player: player, page: const PlayerPage()),
    );
    player._media.add(_item);
    await tester.pumpAndSettle();
    expect(find.byType(PlayerLayoutCanvas), findsOneWidget);
    await tester.tap(find.byKey(const Key('player_bottom_row_lyrics')));
    await tester.pumpAndSettle();
    expect(lyricsField, findsOneWidget);
    expect(find.byType(PlayerLayoutCanvas), findsNothing);
  });

  testWidgets(
    'first lyrics drag retains the panel, nav icons and text styles',
    (tester) async {
      tester.view.physicalSize = const Size(400, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _host(
          notifier: _RecordingNotifier(MobilePlayerLayoutTemplates.current()),
          player: _FakePlayer(),
          lyricsService: _SyncedLyricsService(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('player_layout_mode_lyrics')));
      await tester.pumpAndSettle();

      final field = find.byType(PlayerLyricsField);
      final stockRow = find.byType(PlayerLyricsTrackRow);
      final title = find.descendant(
        of: stockRow,
        matching: find.text(_item.title),
      );
      final artist = find.descendant(
        of: stockRow,
        matching: find.text(_item.artist!),
      );
      final previous = find.byIcon(Icons.skip_previous_rounded);
      final next = find.byIcon(Icons.skip_next_rounded);
      final before = (
        tester.widget<Text>(title.first).style!.fontSize,
        tester.widget<Text>(artist.first).style!.fontSize,
        tester.widget<Icon>(previous).size,
        tester.widget<Icon>(next).size,
      );
      final previousSurfaceSize = tester.getSize(previous);
      final nextSurfaceSize = tester.getSize(next);
      final decorationFinder = find.descendant(
        of: stockRow,
        matching: find.byWidgetPredicate(
          (widget) => widget is Container && widget.decoration is BoxDecoration,
        ),
      );
      final stockDecoration =
          tester.widget<Container>(decorationFinder).decoration!
              as BoxDecoration;
      final surfaceColor = tester
          .widget<PlayerLyricsField>(field)
          .colors
          .elevated;
      final coloredPanel = find.ancestor(
        of: field,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is ColoredBox &&
              widget.color ==
                  tester.widget<PlayerLyricsField>(field).colors.elevated,
        ),
      );
      expect(coloredPanel, findsNothing);
      final lyricsState = tester.state(field);
      final firstLine = find.byWidgetPredicate(
        (widget) =>
            widget is Semantics && widget.properties.label == 'First line',
      );
      expect(firstLine, findsWidgets);
      final titleZone = find.byKey(const Key('player_layout_gesture_title'));
      final titleBefore = tester.getRect(titleZone);
      final artistZone = find.byKey(const Key('player_layout_gesture_artist'));
      final artistBefore = tester.getRect(artistZone);
      final elapsedZone = find.byKey(
        const Key('player_layout_gesture_elapsed'),
      );
      final elapsedBefore = tester.getRect(elapsedZone);
      final remainingZone = find.byKey(
        const Key('player_layout_gesture_remaining'),
      );
      final remainingBefore = tester.getRect(remainingZone);
      final repeat = find.byKey(const Key('player_layout_gesture_repeat'));
      await tester.ensureVisible(repeat);
      final start = tester.getCenter(repeat);
      final gesture = await tester.startGesture(start);
      await gesture.moveBy(const Offset(0, -26));
      await gesture.moveBy(const Offset(0, -10));
      await tester.pump();
      expect(tester.getCenter(repeat).dy, lessThan(start.dy));

      void expectStableAppearance() {
        expect(tester.state(field), same(lyricsState));
        expect(firstLine, findsWidgets);
        expect(find.text('Searching for lyrics…'), findsNothing);
        final artistFrame = tester.getRect(artistZone);
        expect(artistFrame.left, closeTo(artistBefore.left, 0.1));
        expect(artistFrame.width, closeTo(artistBefore.width, 0.1));
        for (final (finder, expected, label) in [
          (titleZone, titleBefore, 'lyrics title'),
          (elapsedZone, elapsedBefore, 'lyrics elapsed'),
          (remainingZone, remainingBefore, 'lyrics remaining'),
        ]) {
          final actual = tester.getRect(finder);
          expect(actual.left, closeTo(expected.left, 0.1), reason: '$label l');
          expect(actual.top, closeTo(expected.top, 0.1), reason: '$label t');
          expect(
            actual.width,
            closeTo(expected.width, 0.1),
            reason: '$label w',
          );
          expect(
            actual.height,
            closeTo(expected.height, 0.1),
            reason: '$label h',
          );
        }
        expect(
          tester.widget<Text>(find.text(_item.title)).style!.fontSize,
          before.$1,
        );
        expect(
          tester.widget<Text>(find.text(_item.artist!)).style!.fontSize,
          before.$2,
        );
        expect(tester.widget<Icon>(previous).size, closeTo(before.$3!, 0.1));
        expect(tester.widget<Icon>(next).size, closeTo(before.$4!, 0.1));
        Size navSurfaceSize(String id) => tester.getSize(
          find.descendant(
            of: find.byKey(ValueKey('player_layout_content_box_$id')),
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is DecoratedBox &&
                  widget.decoration is BoxDecoration &&
                  (widget.decoration as BoxDecoration).color == surfaceColor,
            ),
          ),
        );
        expect(navSurfaceSize('previous'), previousSurfaceSize);
        expect(navSurfaceSize('next'), nextSurfaceSize);
        expect(coloredPanel, findsNothing);
        final artwork = find.byType(PlayerLayoutArtwork);
        final roundedArtwork = find.descendant(
          of: artwork,
          matching: find.byType(AnimatedContainer),
        );
        final decoration =
            tester.widget<AnimatedContainer>(roundedArtwork).decoration!
                as BoxDecoration;
        expect(decoration.borderRadius, stockDecoration.borderRadius);
        expect(decoration.boxShadow ?? [], isEmpty);
      }

      expectStableAppearance();
      await gesture.up();
      await tester.pumpAndSettle();
      expectStableAppearance();

      final undo = find.byKey(const Key('player_layout_undo'));
      await tester.tap(undo);
      await tester.pump();
      expect(tester.state(field), same(lyricsState));
      expect(firstLine, findsWidgets);

      final redo = find.byKey(const Key('player_layout_redo'));
      await tester.tap(redo);
      await tester.pump();
      expectStableAppearance();
    },
  );

  testWidgets('custom player and stock lyrics overlap during playback', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final player = _FakePlayer();
    final notifier = _RecordingNotifier(
      MobilePlayerLayoutTemplates.current().copyWith(
        template: MobilePlayerLayoutTemplate.custom,
      ),
    );
    await tester.pumpWidget(
      _host(
        notifier: notifier,
        player: player,
        page: const PlayerPage(),
        lyricsService: _SyncedLyricsService(),
      ),
    );
    player._media.add(_item);
    player._state.add(
      PlaybackState(playing: true, processingState: AudioProcessingState.ready),
    );
    player._position.add(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    final custom = find.byType(PlayerLayoutCanvas);
    final stock = find.byType(PlayerLyricsField);
    final transition =
        tester
                .widget<AnimatedBuilder>(
                  find
                      .descendant(
                        of: find.byType(PlayerContent),
                        matching: find.byType(AnimatedBuilder),
                      )
                      .first,
                )
                .animation
            as AnimationController;
    double sceneOpacity(Finder scene) => tester
        .widgetList<Opacity>(
          find.ancestor(of: scene, matching: find.byType(Opacity)),
        )
        .fold(1.0, (opacity, widget) => opacity * widget.opacity);

    Future<void> pumpMidpoint() async {
      await tester.pump();
      // Pin the animation frame on real devices, where a delayed vsync can
      // otherwise advance the controller beyond the requested pump duration.
      transition.value = 0.5;
      await tester.pump();
    }

    await tester.tap(find.byKey(const Key('player_bottom_row_lyrics')));
    await pumpMidpoint();
    expect(custom, findsOneWidget);
    expect(stock, findsOneWidget);
    expect(sceneOpacity(custom), greaterThan(0.4));
    expect(sceneOpacity(stock), greaterThan(0.4));
    unawaited(transition.forward());
    await tester.pumpAndSettle();
    expect(custom, findsNothing);
    expect(stock, findsOneWidget);

    await tester.tap(find.byKey(const Key('player_bottom_row_lyrics')));
    await pumpMidpoint();
    expect(sceneOpacity(custom), greaterThan(0.4));
    expect(sceneOpacity(stock), greaterThan(0.4));
    unawaited(transition.reverse());
    await tester.pumpAndSettle();
    expect(custom, findsOneWidget);
    expect(stock, findsNothing);
  });

  testWidgets('the lyrics bottom row keeps its scroll range during a drag', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 880);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _host(
        notifier: _RecordingNotifier(MobilePlayerLayoutTemplates.vertical()),
        player: _FakePlayer(),
      ),
    );
    await tester.pumpAndSettle();
    await _expandPanel(tester);
    await tester.tap(find.byKey(const Key('player_layout_mode_lyrics')));
    await tester.pumpAndSettle();

    final scroll = find
        .descendant(
          of: find.byKey(const Key('player_layout_canvas_viewport')),
          matching: find.byType(Scrollable),
        )
        .first;
    final position = tester.state<ScrollableState>(scroll).position;
    final beforeMax = position.maxScrollExtent;
    expect(beforeMax, greaterThan(0));
    position.jumpTo(beforeMax);
    await tester.pump();
    final repeat = find.byKey(const Key('player_layout_gesture_repeat'));
    final start = tester.getCenter(repeat);
    final gesture = await tester.startGesture(start);
    await gesture.moveBy(const Offset(0, -26));
    await gesture.moveBy(const Offset(0, -10));
    await tester.pump();

    expect(tester.getCenter(repeat).dy, lessThan(start.dy));
    expect(position.maxScrollExtent, closeTo(beforeMax, 1));
    expect(position.pixels, closeTo(beforeMax, 1));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(position.pixels, closeTo(beforeMax, 1));
  });

  testWidgets(
    'loading synced lyrics during the first edit keeps the bottom visible',
    (tester) async {
      tester.view.physicalSize = const Size(400, 880);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _host(
          notifier: _RecordingNotifier(MobilePlayerLayoutTemplates.current()),
          player: _FakePlayer(),
          lyricsService: _SyncedLyricsService(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('player_layout_mode_lyrics')));
      await tester.pumpAndSettle();
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Semantics && widget.properties.label == 'First line',
        ),
        findsWidgets,
      );

      final scroll = find
          .descendant(
            of: find.byKey(const Key('player_layout_canvas_viewport')),
            matching: find.byType(Scrollable),
          )
          .first;
      final position = tester.state<ScrollableState>(scroll).position;
      position.jumpTo(position.maxScrollExtent);
      await tester.pump();
      final repeat = find.byKey(const Key('player_layout_gesture_repeat'));
      final start = tester.getCenter(repeat);
      final gesture = await tester.startGesture(start);
      await gesture.moveBy(const Offset(0, 27));
      await gesture.moveBy(const Offset(0, 8));
      await tester.pumpAndSettle();
      expect(position.pixels, closeTo(position.maxScrollExtent, 4));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(position.pixels, closeTo(position.maxScrollExtent, 4));
      final viewport = tester.getRect(
        find.byKey(const Key('player_layout_canvas_viewport')),
      );
      expect(viewport.contains(tester.getCenter(repeat)), isTrue);
    },
  );

  testWidgets('the lyrics state edits its mini artwork independently', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final normal = MobilePlayerLayoutTemplates.vertical();
    final notifier = _RecordingNotifier(normal);
    await tester.pumpWidget(_host(notifier: notifier, player: _FakePlayer()));
    await tester.pumpAndSettle();
    await _expandPanel(tester);

    await tester.tap(find.byKey(const Key('player_layout_mode_lyrics')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('player_layout_element_lyrics_panel')),
      findsOneWidget,
    );
    final mini = find.text('Mini artwork');
    await tester.ensureVisible(mini);
    await tester.tap(mini);
    await tester.pumpAndSettle();
    final artworkTop = _elementTopDp(tester, 'artwork');
    final up = find.byIcon(Icons.arrow_upward_rounded);
    await tester.ensureVisible(up);
    await tester.tap(up);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('player_layout_mode_player')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('player_layout_element_lyrics_panel')),
      findsNothing,
    );
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();

    expect(notifier.state.layout, normal);
    expect(notifier.state.activeConfig.lyricsLayout, isNotNull);
    expect(
      notifier
          .state
          .activeConfig
          .lyricsLayout![MobilePlayerElementId.artwork]
          .y,
      lessThan(artworkTop),
    );
  });

  testWidgets('changing a single element and applying saves the draft', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 880);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final player = _FakePlayer();
    final notifier = _RecordingNotifier(MobilePlayerLayoutTemplates.current());
    await tester.pumpWidget(_host(notifier: notifier, player: player));
    await tester.pump();
    await _expandPanel(tester);

    await tester.tap(find.text('Track title').first);
    await tester.pump();
    await tester.tap(find.text('Two lines'));
    await tester.pump();

    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();

    expect(notifier.saved, isNotNull);
    expect(
      notifier.saved![MobilePlayerElementId.title].variant,
      PlayerElementVariants.titleTwoLines,
    );
    // Остальные элементы не изменились.
    expect(
      notifier.saved![MobilePlayerElementId.artist].variant,
      PlayerElementVariants.artistCenter,
    );
  });

  testWidgets('the editor opens the active config without starter templates', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 880);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final player = _FakePlayer();
    final notifier = _RecordingNotifier(MobilePlayerLayoutTemplates.vertical());
    await tester.pumpWidget(_host(notifier: notifier, player: player));
    await tester.pump();

    expect(find.text('Mosaic'), findsNothing);
    expect(find.text('Vertical'), findsNothing);
    expect(find.text('Start from'), findsNothing);
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();

    expect(notifier.saved!.template, MobilePlayerLayoutTemplate.vertical);
    expect(notifier.saved![MobilePlayerElementId.artwork].w, 1);
    expect(notifier.saved, MobilePlayerLayoutTemplates.vertical());
  });

  testWidgets('hiding an element is saved', (tester) async {
    tester.view.physicalSize = const Size(400, 880);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final player = _FakePlayer();
    final notifier = _RecordingNotifier(MobilePlayerLayoutTemplates.current());
    await tester.pumpWidget(_host(notifier: notifier, player: player));
    await tester.pump();
    await _expandPanel(tester);

    await tester.tap(
      find
          .descendant(
            of: find.byKey(const Key('player_layout_editor_panel')),
            matching: find.text('Artist'),
          )
          .first,
    );
    await tester.pump();
    await tester.tap(find.text('Hide'));
    await tester.pump();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();

    expect(notifier.saved![MobilePlayerElementId.artist].visible, isFalse);
    expect(notifier.saved![MobilePlayerElementId.title].visible, isTrue);
  });

  testWidgets('cancelling leaves the applied layout untouched', (tester) async {
    tester.view.physicalSize = const Size(400, 880);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final player = _FakePlayer();
    final initial = MobilePlayerLayoutTemplates.current();
    final notifier = _RecordingNotifier(initial);
    await tester.pumpWidget(_host(notifier: notifier, player: player));
    await tester.pump();
    await _expandPanel(tester);

    await tester.tap(find.text('Track title').first);
    await tester.pump();
    await tester.tap(find.text('Two lines'));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();

    expect(notifier.saved, isNull);
    expect(notifier.state.layout, initial);
  });

  testWidgets('failed write keeps the draft and can be retried', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 880);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final player = _FakePlayer();
    final notifier = _RecordingNotifier(MobilePlayerLayoutTemplates.current());
    notifier.failNext = true;
    await tester.pumpWidget(_host(notifier: notifier, player: player));
    await tester.pump();
    await _expandPanel(tester);

    await tester.tap(find.text('Track title').first);
    await tester.pump();
    await tester.tap(find.text('Two lines'));
    await tester.pump();
    await tester.tap(find.text('Apply'));
    await tester.pump();
    await tester.pump();

    expect(find.text('Could not save the layout'), findsOneWidget);
    expect(find.byType(MobilePlayerEditorPage), findsOneWidget);
    expect(notifier.saved, isNull);

    // Повторная отправка того же черновика проходит.
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(notifier.saved, isNotNull);
    expect(
      notifier.saved![MobilePlayerElementId.title].variant,
      PlayerElementVariants.titleTwoLines,
    );
  });

  testWidgets('preview removes editing chrome and switches states', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 880);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final player = _FakePlayer();
    final notifier = _RecordingNotifier(MobilePlayerLayoutTemplates.current());
    await tester.pumpWidget(_host(notifier: notifier, player: player));
    await tester.pump();
    expect(find.byKey(const Key('player_layout_grid')), findsOneWidget);

    await tester.tap(find.byIcon(Icons.play_circle_outline_rounded).first);
    await tester.pump();

    expect(find.byKey(const Key('player_layout_grid')), findsNothing);
    expect(find.byKey(const Key('player_layout_editor_panel')), findsNothing);
    expect(find.text('Playing'), findsOneWidget);
    final loading = find.text('Loading');
    await tester.ensureVisible(loading);
    await tester.pump();
    await tester.tap(loading);
    await tester.pump();
    expect(
      find.descendant(
        of: find.byType(PlayerLayoutCanvas),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsOneWidget,
    );
  });

  testWidgets('the shared bottom row selects its buttons in the editor', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 880);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final notifier = _RecordingNotifier(MobilePlayerLayoutTemplates.current());
    await tester.pumpWidget(_host(notifier: notifier, player: _FakePlayer()));
    await tester.pumpAndSettle();

    // Прокручиваем холст до нижнего ряда тем же ползунком.
    final rail = find.byKey(const Key('player_layout_scroll_rail'));
    final railRect = tester.getRect(rail);
    await tester.dragFrom(
      Offset(railRect.center.dx, railRect.top + 24),
      Offset(0, railRect.height),
    );
    await tester.pumpAndSettle();

    final repeat = find.byKey(const Key('player_bottom_row_repeat'));
    expect(repeat, findsOneWidget);
    final visual = tester.getRect(repeat);
    final selection = tester.getRect(
      find.byKey(const ValueKey('player_layout_element_repeat')),
    );
    expect(selection.center.dx, closeTo(visual.center.dx, 0.6));
    expect(selection.center.dy, closeTo(visual.center.dy, 0.6));
    expect(selection.width, closeTo(visual.width, 0.6));

    await tester.tap(
      find.byKey(const ValueKey('player_layout_element_repeat')),
    );
    await tester.pumpAndSettle();
    final element = tester.widget<Text>(
      find.byKey(const Key('player_layout_handle_element')),
    );
    expect(element.data, 'Repeat');
    expect(
      find.text('Outlined square'),
      findsWidgets,
      reason: 'панель показывает вариант выбранной кнопки',
    );
  });

  testWidgets('dragging one bottom action leaves the others in place', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 880);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final notifier = _RecordingNotifier(MobilePlayerLayoutTemplates.current());
    await tester.pumpWidget(_host(notifier: notifier, player: _FakePlayer()));
    await tester.pumpAndSettle();

    final rail = find.byKey(const Key('player_layout_scroll_rail'));
    final railRect = tester.getRect(rail);
    await tester.dragFrom(
      Offset(railRect.center.dx, railRect.top + 24),
      Offset(0, railRect.height),
    );
    await tester.pumpAndSettle();

    final before = _elementTopDp(tester, 'repeat');
    final moreBefore = _elementTopDp(tester, 'more');
    final repeat = find.byKey(const Key('player_layout_gesture_repeat'));
    await tester.drag(repeat, const Offset(0, 76));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('player_bottom_row_repeat')), findsOneWidget);
    expect(find.byKey(const Key('player_bottom_row_pill')), findsOneWidget);
    expect(find.byType(PlayerLayoutRepeatButton), findsNothing);
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(notifier.saved, isNotNull);
    final saved = notifier.saved!;
    expect(saved.independentActions, isTrue);
    expect(saved[MobilePlayerElementId.repeat].y, greaterThan(before));
    expect(saved[MobilePlayerElementId.lyrics].y, closeTo(before, 0.01));
    expect(saved[MobilePlayerElementId.queue].y, closeTo(before, 0.01));
    expect(saved[MobilePlayerElementId.more].y, closeTo(moreBefore, 0.01));
  });

  for (final id in [MobilePlayerElementId.queue, MobilePlayerElementId.more]) {
    testWidgets('resizing ${id.id} keeps the others and their stock surfaces', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(400, 960);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final notifier = _RecordingNotifier(
        MobilePlayerLayoutTemplates.current(),
      );
      await tester.pumpWidget(_host(notifier: notifier, player: _FakePlayer()));
      await tester.pumpAndSettle();
      final rail = tester.getRect(
        find.byKey(const Key('player_layout_scroll_rail')),
      );
      await tester.tapAt(rail.bottomCenter - const Offset(0, 10));
      await tester.pumpAndSettle();
      const actions = [
        MobilePlayerElementId.repeat,
        MobilePlayerElementId.lyrics,
        MobilePlayerElementId.queue,
        MobilePlayerElementId.more,
      ];
      Finder button(MobilePlayerElementId id) =>
          find.byKey(Key('player_bottom_row_${id.id}'));
      await tester.tap(find.byKey(ValueKey('player_layout_gesture_${id.id}')));
      await tester.pumpAndSettle();
      final before = {for (final id in actions) id: tester.getSize(button(id))};
      final handle = find.byKey(const Key('player_layout_resize_handle'));
      await tester.drag(handle, const Offset(0, 39));
      await tester.pumpAndSettle();
      expect(
        tester.getSize(button(id)).height,
        greaterThan(before[id]!.height),
      );
      for (final other in actions.where((other) => other != id)) {
        expect(
          tester.getSize(button(other)).width,
          closeTo(before[other]!.width, 0.01),
        );
        expect(
          tester.getSize(button(other)).height,
          closeTo(before[other]!.height, 0.01),
        );
      }
      expect(find.byKey(const Key('player_bottom_row_pill')), findsOneWidget);
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      final saved = notifier.saved!;
      expect(saved.independentActions, isTrue);
      final bottomInCells =
          (saved[id].y + saved[id].h) / MobilePlayerBounds.gridStep;
      expect(bottomInCells, closeTo(bottomInCells.round(), 0.001));
      expect(MobilePlayerLayout.decode(saved.encode()).sanitized(), saved);
      for (final action in actions) {
        expect(
          saved[action].variant,
          MobilePlayerLayoutTemplates.current()[action].variant,
        );
      }
    });
  }

  testWidgets(
    'preview bottom row repeats locally without commanding the player',
    (tester) async {
      tester.view.physicalSize = const Size(400, 880);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final player = _FakePlayer();
      final notifier = _RecordingNotifier(
        MobilePlayerLayoutTemplates.current(),
      );
      await tester.pumpWidget(_host(notifier: notifier, player: player));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.play_circle_outline_rounded).first);
      await tester.pumpAndSettle();

      final repeat = find.byKey(const Key('player_bottom_row_repeat'));
      await tester.ensureVisible(repeat);
      await tester.pumpAndSettle();
      expect(find.text('Off'), findsOneWidget);
      await tester.tap(repeat);
      await tester.pumpAndSettle();
      expect(find.text('All'), findsOneWidget);
      expect(player.loopCycles, 0, reason: 'предпросмотр не командует плееру');
      await tester.tap(repeat);
      await tester.pumpAndSettle();
      expect(find.text('One'), findsOneWidget);
    },
  );

  testWidgets('reset does not move a neighbour out of an occupied slot', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 880);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final base = MobilePlayerLayoutTemplates.current();
    final initial = base
        .withElement(
          MobilePlayerElementId.lyrics,
          base[MobilePlayerElementId.lyrics].copyWith(visible: false),
        )
        .withElement(
          MobilePlayerElementId.previous,
          base[MobilePlayerElementId.previous].copyWith(x: 0.25, y: 560),
        );
    final player = _FakePlayer();
    final notifier = _RecordingNotifier(initial);
    await tester.pumpWidget(_host(notifier: notifier, player: player));
    await tester.pump();
    await _expandPanel(tester);

    final catalogList = find
        .byWidgetPredicate(
          (widget) =>
              widget is ListView && widget.scrollDirection == Axis.horizontal,
        )
        .first;
    final catalog = find
        .ancestor(
          of: find.descendant(of: catalogList, matching: find.text('Cover')),
          matching: find.byType(Scrollable),
        )
        .first;
    final catalogState = tester.state<ScrollableState>(catalog);
    catalogState.position.jumpTo(catalogState.position.maxScrollExtent * 0.55);
    await tester.pump();
    expect(find.text('Lyrics'), findsWidgets);
    await tester.tap(find.text('Lyrics').last);
    await tester.pump();

    await tester.tap(find.byIcon(Icons.restart_alt_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('Elements overlap'), findsOneWidget);

    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(notifier.saved, isNotNull);
    expect(notifier.saved![MobilePlayerElementId.previous].x, 0.25);
    expect(notifier.saved![MobilePlayerElementId.lyrics].visible, isFalse);
  });

  testWidgets('nudge starts from the displayed row under a grown cover', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 880);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final player = _FakePlayer();
    final spacing = MobilePlayerLayoutTemplates.current();
    final spaced = spacing
        .withElement(
          MobilePlayerElementId.artist,
          spacing[MobilePlayerElementId.artist].copyWith(visible: false),
        )
        .withElement(
          MobilePlayerElementId.title,
          spacing[MobilePlayerElementId.title].copyWith(y: 60),
        );
    final notifier = _RecordingNotifier(spaced);
    await tester.pumpWidget(_host(notifier: notifier, player: player));
    await tester.pump();
    await _expandPanel(tester);

    await tester.tap(find.text('Track title').first);
    await tester.pumpAndSettle();

    final down = find.byIcon(Icons.arrow_downward_rounded);
    await tester.ensureVisible(down);
    await tester.pumpAndSettle();

    final before = tester.getTopLeft(find.text(_item.title)).dy;
    await tester.tap(down);
    await tester.pumpAndSettle();
    final after = tester.getTopLeft(find.text(_item.title)).dy;

    expect(
      after,
      greaterThan(before + 4),
      reason:
          'первый шаг вниз должен сдвигать видимую строку, '
          'а не тратиться на разрыв с сохранённой позицией',
    );
  });

  testWidgets('bottom row can be selected and moved with the panel open', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 880);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final player = _FakePlayer();
    final notifier = _RecordingNotifier(MobilePlayerLayoutTemplates.current());
    await tester.pumpWidget(_host(notifier: notifier, player: player));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await _expandPanel(tester);

    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byKey(const Key('player_layout_scroll_down')));
      await tester.pump(const Duration(milliseconds: 250));
    }

    final catalog = find
        .byWidgetPredicate(
          (widget) =>
              widget is ListView && widget.scrollDirection == Axis.horizontal,
        )
        .first;
    final catalogScrollable = find
        .descendant(of: catalog, matching: find.byType(Scrollable))
        .first;
    await tester.scrollUntilVisible(
      find.text('More'),
      120,
      scrollable: catalogScrollable,
      maxScrolls: 40,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('More').last);
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byIcon(Icons.arrow_upward_rounded));
    await tester.pumpAndSettle();
    final before = _elementTopDp(tester, 'more');
    await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();

    expect(notifier.saved, isNotNull);
    expect(
      notifier.saved![MobilePlayerElementId.more].y,
      closeTo(before - 8, 0.01),
    );
  });

  testWidgets('preview seeking is local and does not command the player', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 880);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final player = _FakePlayer();
    final notifier = _RecordingNotifier(MobilePlayerLayoutTemplates.current());
    await tester.pumpWidget(_host(notifier: notifier, player: player));
    await tester.pump();

    await tester.tap(find.byIcon(Icons.play_circle_outline_rounded).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    final progress = find.byType(PlayerProgressBar);
    await tester.ensureVisible(progress);
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getCenter(progress));
    await tester.pump();

    expect(player.seeks, isEmpty);
    expect(find.text('01:40'), findsOneWidget);
  });

  testWidgets('narrow screen and 200% text do not overflow', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final player = _FakePlayer();
    final notifier = _RecordingNotifier(MobilePlayerLayoutTemplates.mosaic());
    await tester.pumpWidget(_host(notifier: notifier, player: player));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    final firstError = tester.takeException();
    expect(firstError, isNull);
    expect(find.byType(MobilePlayerEditorPage), findsOneWidget);
    await _expandPanel(tester);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const Key('player_layout_panel_toggle')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byIcon(Icons.keyboard_arrow_up_rounded), findsWidgets);
  });

  testWidgets('landscape editor reserves a usable canvas with large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 360);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 32, bottom: 48);
    tester.view.viewPadding = tester.view.padding;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
      _host(
        notifier: _RecordingNotifier(MobilePlayerLayoutTemplates.mosaic()),
        player: _FakePlayer(),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(
      tester
          .getSize(find.byKey(const Key('player_layout_canvas_viewport')))
          .height,
      greaterThanOrEqualTo(128),
    );
    expect(find.byKey(const Key('player_layout_scroll_rail')), findsOneWidget);
  });

  testWidgets('compact side panel at 520x360 and 200% has no overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(520, 360);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 24, bottom: 32);
    tester.view.viewPadding = tester.view.padding;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
      _host(
        notifier: _RecordingNotifier(MobilePlayerLayoutTemplates.current()),
        player: _FakePlayer(),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('player_layout_panel_handle')), findsOneWidget);
  });

  testWidgets(
    'a saved mosaic opens as a custom layout without a template chip',
    (tester) async {
      tester.view.physicalSize = const Size(400, 880);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final initial = MobilePlayerLayoutTemplates.mosaic().copyWith(
        template: MobilePlayerLayoutTemplate.custom,
      );
      final notifier = _RecordingNotifier(initial);
      await tester.pumpWidget(_host(notifier: notifier, player: _FakePlayer()));
      await tester.pumpAndSettle();

      expect(find.text('Mosaic'), findsNothing);
      expect(find.text('As now'), findsNothing);
      expect(find.text('Vertical'), findsNothing);
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      expect(notifier.saved!.template, MobilePlayerLayoutTemplate.custom);
      expect(notifier.saved![MobilePlayerElementId.title].x, 0.5);
    },
  );

  testWidgets('undo and redo restore a nudge and apply the redone draft', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 880);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final initial = MobilePlayerLayoutTemplates.current();
    final notifier = _RecordingNotifier(
      initial.withElement(
        MobilePlayerElementId.artist,
        initial[MobilePlayerElementId.artist].copyWith(visible: false),
      ),
    );
    await tester.pumpWidget(_host(notifier: notifier, player: _FakePlayer()));
    await tester.pumpAndSettle();
    await _expandPanel(tester);

    await tester.tap(find.text('Track title').first);
    await tester.pumpAndSettle();
    double titleOffset() => _elementTopDp(tester, 'title');
    final before = titleOffset();

    final down = find.byIcon(Icons.arrow_downward_rounded);
    await tester.ensureVisible(down);
    await tester.pumpAndSettle();
    await tester.tap(down);
    await tester.pumpAndSettle();
    final after = titleOffset();
    expect(after, greaterThan(before + 4));

    await tester.tap(find.byKey(const Key('player_layout_undo')));
    await tester.pumpAndSettle();
    expect(titleOffset(), closeTo(before, 0.5));

    await tester.tap(find.byKey(const Key('player_layout_redo')));
    await tester.pumpAndSettle();
    expect(titleOffset(), closeTo(after, 0.5));

    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(
      notifier.saved![MobilePlayerElementId.title].y,
      closeTo(before + 8, 0.01),
    );
  });

  testWidgets('multi-select aligns both arrows to the same left edge', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 880);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final initial = MobilePlayerLayoutTemplates.current();
    final notifier = _RecordingNotifier(
      initial.withElement(
        MobilePlayerElementId.more,
        initial[MobilePlayerElementId.more].copyWith(y: 648),
      ),
    );
    await tester.pumpWidget(_host(notifier: notifier, player: _FakePlayer()));
    await tester.pumpAndSettle();
    await _expandPanel(tester);

    await tester.tap(find.byKey(const Key('player_layout_multi_select')));
    await tester.pumpAndSettle();

    final catalog = find
        .byWidgetPredicate(
          (widget) =>
              widget is ListView && widget.scrollDirection == Axis.horizontal,
        )
        .first;
    final catalogScrollable = find
        .descendant(of: catalog, matching: find.byType(Scrollable))
        .first;
    for (final label in ['Previous track', 'More']) {
      await tester.scrollUntilVisible(
        find.descendant(of: catalog, matching: find.text(label)),
        120,
        scrollable: catalogScrollable,
        maxScrolls: 40,
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: catalog, matching: find.text(label)),
      );
      await tester.pumpAndSettle();
    }

    final left = find.byTooltip('Left');
    await tester.ensureVisible(left);
    await tester.pumpAndSettle();
    await tester.tap(left);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();

    expect(
      notifier.saved![MobilePlayerElementId.previous].x,
      closeTo(notifier.saved![MobilePlayerElementId.more].x, 0.0001),
    );
  });

  testWidgets('one dp step moves the visible element by one dp', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 880);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final initial = MobilePlayerLayoutTemplates.current();
    final notifier = _RecordingNotifier(
      initial.withElement(
        MobilePlayerElementId.artist,
        initial[MobilePlayerElementId.artist].copyWith(visible: false),
      ),
    );
    await tester.pumpWidget(_host(notifier: notifier, player: _FakePlayer()));
    await tester.pumpAndSettle();
    await _expandPanel(tester);

    await tester.tap(find.text('Track title').first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('1 dp'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1 dp'));
    await tester.pumpAndSettle();
    final down = find.byIcon(Icons.arrow_downward_rounded);
    await tester.ensureVisible(down);
    await tester.pumpAndSettle();
    final before = _elementTopDp(tester, 'title');
    await tester.tap(down);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();

    expect(
      notifier.saved![MobilePlayerElementId.title].y,
      closeTo(before + 1, 0.01),
    );
  });

  testWidgets('text height can be switched from auto to fixed', (tester) async {
    tester.view.physicalSize = const Size(400, 880);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final notifier = _RecordingNotifier(MobilePlayerLayoutTemplates.current());
    await tester.pumpWidget(_host(notifier: notifier, player: _FakePlayer()));
    await tester.pumpAndSettle();
    await _expandPanel(tester);

    final catalog = find
        .byWidgetPredicate(
          (widget) =>
              widget is ListView && widget.scrollDirection == Axis.horizontal,
        )
        .first;
    await tester.tap(
      find.descendant(of: catalog, matching: find.text('Artist')),
    );
    await tester.pumpAndSettle();
    final auto = find.text('Auto height');
    await tester.ensureVisible(auto);
    await tester.pumpAndSettle();
    await tester.tap(auto);
    await tester.pumpAndSettle();
    expect(find.text('Fixed height'), findsOneWidget);

    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(notifier.saved![MobilePlayerElementId.artist].autoHeight, isFalse);
    expect(notifier.saved![MobilePlayerElementId.artist].h, greaterThan(0));
  });

  testWidgets('the editor panel starts collapsed and opens by tap or drag', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 880);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _host(
        notifier: _RecordingNotifier(MobilePlayerLayoutTemplates.current()),
        player: _FakePlayer(),
      ),
    );
    await tester.pumpAndSettle();

    final panel = find.byKey(const Key('player_layout_editor_panel'));
    final handle = find.byKey(const Key('player_layout_panel_handle'));
    final collapsedHeight = tester.getSize(panel).height;
    expect(collapsedHeight, 56);
    expect(
      find.byKey(const Key('player_layout_undo')).hitTestable(),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('player_layout_redo')).hitTestable(),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.restart_alt_rounded), findsNothing);

    await _expandPanel(tester);
    final expandedHeight = tester.getSize(panel).height;
    expect(expandedHeight, greaterThan(200));

    await tester.drag(handle, const Offset(0, 220));
    await tester.pumpAndSettle();
    expect(tester.getSize(panel).height, collapsedHeight);

    await tester.drag(handle, const Offset(0, -220));
    await tester.pumpAndSettle();
    expect(tester.getSize(panel).height, expandedHeight);
  });

  testWidgets('selecting a bottom element scrolls the canvas to it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
      _host(
        notifier: _RecordingNotifier(MobilePlayerLayoutTemplates.current()),
        player: _FakePlayer(),
      ),
    );
    await tester.pumpAndSettle();
    await _expandPanel(tester);

    final catalog = find
        .byWidgetPredicate(
          (widget) =>
              widget is ListView && widget.scrollDirection == Axis.horizontal,
        )
        .first;
    final catalogScrollable = find
        .descendant(of: catalog, matching: find.byType(Scrollable))
        .first;
    await tester.scrollUntilVisible(
      find.text('More'),
      120,
      scrollable: catalogScrollable,
      maxScrolls: 40,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('More').last);
    await tester.pumpAndSettle();

    final viewport = find.byKey(const Key('player_layout_canvas_viewport'));
    final canvasScrollable = find
        .descendant(of: viewport, matching: find.byType(Scrollable))
        .first;
    final position = tester.state<ScrollableState>(canvasScrollable).position;
    expect(position.pixels, greaterThan(0));
    expect(position.maxScrollExtent, greaterThan(0));
  });

  MobilePlayerLayout layoutWithFreeSpace() {
    final initial = MobilePlayerLayoutTemplates.current();
    return initial
        .withElement(
          MobilePlayerElementId.artwork,
          initial[MobilePlayerElementId.artwork].copyWith(w: 120 / 352, h: 120),
        )
        .withElement(
          MobilePlayerElementId.previous,
          initial[MobilePlayerElementId.previous].copyWith(
            x: 16 / 352,
            y: 154,
            w: 48 / 352,
            h: 48,
          ),
        )
        .withElement(
          MobilePlayerElementId.next,
          initial[MobilePlayerElementId.next].copyWith(
            x: 104 / 352,
            y: 154,
            w: 48 / 352,
            h: 48,
          ),
        );
  }

  for (final (locale, overlap, outside) in [
    (const Locale('en'), 'Elements overlap', 'Outside the layout'),
    (const Locale('ru'), 'Элементы пересекаются', 'За границей раскладки'),
  ]) {
    testWidgets(
      'shows why a grid position is blocked in ${locale.languageCode}',
      (tester) async {
        tester.view.physicalSize = const Size(400, 1080);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final initial = layoutWithFreeSpace();
        final notifier = _RecordingNotifier(initial);
        await tester.pumpWidget(
          _host(notifier: notifier, player: _FakePlayer(), locale: locale),
        );
        await tester.pumpAndSettle();
        final previous = find.byKey(
          const Key('player_layout_gesture_previous'),
        );
        final next = find.byKey(const Key('player_layout_gesture_next'));
        final beforePrevious = tester.getRect(previous);
        final beforeNext = tester.getRect(next);
        final unit =
            tester.getRect(find.byType(PlayerLayoutCanvas)).width / 400;
        expect(find.byKey(const Key('player_layout_grid')), findsOneWidget);
        expect(_elementTopDp(tester, 'previous'), closeTo(154, 0.01));

        var drag = await tester.startGesture(beforePrevious.center);
        await drag.moveBy(Offset(24 * unit, 0));
        await drag.moveBy(Offset(88 * unit, 0));
        await tester.pump();
        expect(find.text(overlap), findsOneWidget);
        expect(
          tester
              .widget<PlayerLayoutCanvas>(find.byType(PlayerLayoutCanvas))
              .invalid,
          containsAll([
            MobilePlayerElementId.previous,
            MobilePlayerElementId.next,
          ]),
        );
        expect(tester.getRect(next), beforeNext);
        await drag.up();
        await tester.pumpAndSettle();
        expect(tester.getRect(previous), beforePrevious);
        expect(tester.getRect(next), beforeNext);

        drag = await tester.startGesture(beforePrevious.center);
        await drag.moveBy(Offset(-24 * unit, 0));
        await drag.moveBy(Offset(-40 * unit, 0));
        await tester.pump();
        expect(find.text(outside), findsOneWidget);
        expect(find.text(overlap), findsNothing);
        expect(
          tester
              .widget<PlayerLayoutCanvas>(find.byType(PlayerLayoutCanvas))
              .invalid,
          {MobilePlayerElementId.previous},
        );
        await drag.up();
        await tester.pumpAndSettle();
        expect(tester.getRect(previous), beforePrevious);
        expect(tester.getRect(next), beforeNext);
        expect(draftOf(tester), initial.sanitized());
      },
    );
  }

  testWidgets('dragging a selected control moves the whole selection', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final initial = layoutWithFreeSpace();
    final notifier = _RecordingNotifier(initial);
    await tester.pumpWidget(_host(notifier: notifier, player: _FakePlayer()));
    await tester.pumpAndSettle();

    final next = find.byKey(const Key('player_layout_gesture_next'));
    final previous = find.byKey(const Key('player_layout_gesture_previous'));
    await tester.tap(next);
    await tester.tap(find.byKey(const Key('player_layout_multi_select')));
    await tester.tap(previous);
    await tester.pumpAndSettle();

    final unit = tester.getRect(find.byType(PlayerLayoutCanvas)).width / 400;
    final drag = await tester.startGesture(tester.getCenter(previous));
    await drag.moveBy(Offset(0, 24 * unit));
    await drag.moveBy(Offset(0, 47 * unit));
    await tester.pump();
    expect(_elementTopDp(tester, 'previous'), closeTo(200, 0.01));
    expect(_elementTopDp(tester, 'next'), closeTo(200, 0.01));

    await drag.up();
    await tester.pumpAndSettle();
    expect(draftOf(tester)[MobilePlayerElementId.previous].y, 200);
    expect(draftOf(tester)[MobilePlayerElementId.next].y, 200);
    await tester.tap(find.byKey(const Key('player_layout_undo')));
    await tester.pumpAndSettle();
    expect(draftOf(tester), initial.sanitized());
  });

  for (final (id, verticalStep) in [
    (MobilePlayerElementId.artwork, MobilePlayerBounds.gridStep),
    (MobilePlayerElementId.track, -MobilePlayerBounds.gridStep),
  ]) {
    testWidgets(
      'a full-width ${id.id} moves one grid step with sideways drift',
      (tester) async {
        tester.view.physicalSize = const Size(400, 1080);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final notifier = _RecordingNotifier(
          MobilePlayerLayoutTemplates.current(),
        );
        await tester.pumpWidget(
          _host(notifier: notifier, player: _FakePlayer()),
        );
        await tester.pumpAndSettle();

        final element = find.byKey(Key('player_layout_gesture_${id.id}'));
        final before = tester.getRect(element);
        final top = _elementTopDp(tester, id.id);
        final unit =
            tester.getRect(find.byType(PlayerLayoutCanvas)).width / 400;
        final step = MobilePlayerBounds.gridStep;
        final target = ((top + verticalStep) / step).round() * step;
        final drag = await tester.startGesture(before.center);
        await drag.moveBy(Offset(0, 24 * unit * verticalStep.sign));
        await drag.moveBy(Offset(step * unit, verticalStep * unit));
        await tester.pump();

        expect(find.text('Outside the layout'), findsNothing);
        expect(_elementTopDp(tester, id.id), closeTo(target, 0.01));
        expect(tester.getRect(element).left, closeTo(before.left, 0.01));
        expect(tester.getRect(element).width, closeTo(before.width, 0.01));
        await drag.up();
        await tester.pumpAndSettle();
        expect(_elementTopDp(tester, id.id), closeTo(target, 0.01));

        await tester.tap(find.text('Apply'));
        await tester.pumpAndSettle();
        expect(notifier.saved![id].x, 0);
        expect(notifier.saved![id].w, 1);
        expect(notifier.saved![id].y, closeTo(target, 0.01));
      },
    );
  }

  testWidgets('a vertical drag preserves an off-grid horizontal position', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final free = layoutWithFreeSpace();
    final initial = free
        .withElement(
          MobilePlayerElementId.previous,
          free[MobilePlayerElementId.previous].copyWith(x: 21 / 352),
        )
        .withElement(
          MobilePlayerElementId.next,
          free[MobilePlayerElementId.next].copyWith(x: 71 / 352, y: 200),
        );
    final notifier = _RecordingNotifier(initial);
    await tester.pumpWidget(_host(notifier: notifier, player: _FakePlayer()));
    await tester.pumpAndSettle();

    final previous = find.byKey(const Key('player_layout_gesture_previous'));
    final unit = tester.getRect(find.byType(PlayerLayoutCanvas)).width / 400;
    final drag = await tester.startGesture(tester.getCenter(previous));
    await drag.moveBy(Offset(0, 24 * unit));
    await drag.moveBy(Offset(2 * unit, 47 * unit));
    await tester.pump();
    expect(find.text('Elements overlap'), findsNothing);
    expect(draftOf(tester)[MobilePlayerElementId.previous].x, 21 / 352);
    expect(_elementTopDp(tester, 'previous'), closeTo(200, 0.01));

    await drag.up();
    await tester.pumpAndSettle();
    expect(draftOf(tester)[MobilePlayerElementId.previous].x, 21 / 352);
    expect(draftOf(tester)[MobilePlayerElementId.previous].y, 200);
  });

  testWidgets(
    'a measured title fits in a gap shorter than its fallback height',
    (tester) async {
      tester.view.physicalSize = const Size(400, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final free = layoutWithFreeSpace();
      final initial = free
          .withElement(
            MobilePlayerElementId.title,
            free[MobilePlayerElementId.title].copyWith(y: 272, h: 70),
          )
          .withElement(
            MobilePlayerElementId.artist,
            free[MobilePlayerElementId.artist].copyWith(y: 396),
          );
      final notifier = _RecordingNotifier(initial);
      await tester.pumpWidget(_host(notifier: notifier, player: _FakePlayer()));
      await tester.pumpAndSettle();
      final title = find.byKey(const Key('player_layout_gesture_title'));
      final unit = tester.getRect(find.byType(PlayerLayoutCanvas)).width / 400;
      final drag = await tester.startGesture(tester.getCenter(title));
      await drag.moveBy(Offset(0, 24 * unit));
      await drag.moveBy(Offset(0, 80 * unit));
      await tester.pump();
      expect(find.text('Elements overlap'), findsNothing);
      expect(_elementTopDp(tester, 'title'), closeTo(352, 0.01));
      await drag.up();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();

      final saved = notifier.saved!;
      expect(saved[MobilePlayerElementId.title].y, 352);
      expect(saved[MobilePlayerElementId.title].autoHeight, isTrue);
      expect(saved[MobilePlayerElementId.artist].y, 396);
      expect(MobilePlayerLayout.decode(saved.encode()).sanitized(), saved);
    },
  );

  testWidgets('a free drag snaps immediately and saves only the moved slot', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final free = layoutWithFreeSpace();
    final initial = free.withElement(
      MobilePlayerElementId.next,
      free[MobilePlayerElementId.next].copyWith(x: 120 / 352, y: 160),
    );
    final notifier = _RecordingNotifier(initial);
    await tester.pumpWidget(_host(notifier: notifier, player: _FakePlayer()));
    await tester.pumpAndSettle();

    final previous = find.byKey(const Key('player_layout_gesture_previous'));
    final unit = tester.getRect(find.byType(PlayerLayoutCanvas)).width / 400;
    final drag = await tester.startGesture(tester.getCenter(previous));
    await drag.moveBy(Offset(24 * unit, 0));
    await drag.moveBy(Offset(56 * unit, 7 * unit));
    await tester.pump();
    final top = _elementTopDp(tester, 'previous');
    final grid = find.byKey(const Key('player_layout_grid'));
    final slot = find.byKey(const Key('player_layout_element_previous'));
    final left = (tester.getRect(slot).left - tester.getRect(grid).left) / unit;
    expect(left, closeTo(72, 0.01));
    expect(top, closeTo(160, 0.01));
    expect(_elementTopDp(tester, 'next'), closeTo(160, 0.01));

    await drag.up();
    await tester.pumpAndSettle();
    expect(_elementTopDp(tester, 'previous'), closeTo(top, 0.01));
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    final saved = notifier.saved!;
    expect(saved[MobilePlayerElementId.previous].x, closeTo(left / 352, 0.01));
    expect(saved[MobilePlayerElementId.previous].y, closeTo(top, 0.01));
    expect(
      saved[MobilePlayerElementId.next],
      initial[MobilePlayerElementId.next],
    );
    expect(MobilePlayerLayout.decode(saved.encode()).sanitized(), saved);
  });

  testWidgets('cancelling a drag restores the gesture snapshot', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 880);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final notifier = _RecordingNotifier(MobilePlayerLayoutTemplates.current());
    await tester.pumpWidget(_host(notifier: notifier, player: _FakePlayer()));
    await tester.pumpAndSettle();
    await _expandPanel(tester);

    final catalog = find
        .byWidgetPredicate(
          (widget) =>
              widget is ListView && widget.scrollDirection == Axis.horizontal,
        )
        .first;
    final catalogScrollable = find
        .descendant(of: catalog, matching: find.byType(Scrollable))
        .first;
    await tester.scrollUntilVisible(
      find.descendant(of: catalog, matching: find.text('Next track')),
      120,
      scrollable: catalogScrollable,
      maxScrolls: 40,
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: catalog, matching: find.text('Next track')),
    );
    await tester.pumpAndSettle();

    final nextIcon = find.descendant(
      of: find.byType(PlayerLayoutCanvas),
      matching: find.byIcon(Icons.skip_next_rounded),
    );
    final gesture = await tester.startGesture(tester.getCenter(nextIcon));
    await gesture.moveBy(const Offset(-120, 0));
    await tester.pump();
    await gesture.cancel();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(notifier.saved![MobilePlayerElementId.next].x, closeTo(0.75, 0.001));
  });

  Future<void> chooseConfig(WidgetTester tester, String id) async {
    await tester.tap(find.byKey(const Key('player_layout_config_selector')));
    await tester.pumpAndSettle();
    final item = find.byKey(ValueKey('player_layout_config_item_$id'));
    await tester.tap(
      find.descendant(of: item, matching: find.byType(Text)).first,
    );
    await tester.pumpAndSettle();
  }

  Future<void> chooseConfigAction(WidgetTester tester, Key item) async {
    await tester.tap(find.byKey(const Key('player_layout_config_menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(item));
    await tester.pumpAndSettle();
  }

  testWidgets('manual edit marks modified and undo restores the config draft', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 880);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final semantics = tester.ensureSemantics();

    final notifier = _RecordingNotifier(MobilePlayerLayoutTemplates.current());
    await tester.pumpWidget(_host(notifier: notifier, player: _FakePlayer()));
    await tester.pumpAndSettle();
    await _expandPanel(tester);

    expect(find.byKey(const Key('player_layout_modified')), findsNothing);
    expect(draftOf(tester), MobilePlayerLayoutTemplates.current());

    await tester.tap(find.text('Track title').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Two lines'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('player_layout_modified')), findsOneWidget);
    expect(draftOf(tester), isNot(MobilePlayerLayoutTemplates.current()));
    expect(
      tester
          .widget<DropdownButton<String>>(
            find.byKey(const Key('player_layout_config_selector')),
          )
          .value,
      'test',
      reason: 'выбранный конфиг остаётся выбранным, но помечен изменённым',
    );

    await tester.tap(find.byKey(const Key('player_layout_undo')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('player_layout_modified')), findsNothing);
    expect(draftOf(tester), MobilePlayerLayoutTemplates.current());
    semantics.dispose();
  });

  testWidgets('reset to Initial asks for confirmation and loads it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 880);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final semantics = tester.ensureSemantics();
    final notifier = _RecordingNotifier(MobilePlayerLayoutTemplates.vertical());
    await tester.pumpWidget(_host(notifier: notifier, player: _FakePlayer()));
    await tester.pumpAndSettle();

    expect(draftOf(tester), MobilePlayerLayoutTemplates.vertical());

    await chooseConfigAction(tester, const Key('player_layout_menu_reset'));
    expect(find.byKey(const Key('player_layout_confirm_ok')), findsOneWidget);
    await tester.tap(find.byKey(const Key('player_layout_confirm_cancel')));
    await tester.pumpAndSettle();
    expect(
      draftOf(tester),
      MobilePlayerLayoutTemplates.vertical(),
      reason: 'отмена сброса не меняет черновик',
    );

    await chooseConfigAction(tester, const Key('player_layout_menu_reset'));
    await tester.tap(find.byKey(const Key('player_layout_confirm_ok')));
    await tester.pumpAndSettle();
    expect(draftOf(tester), MobilePlayerLayoutTemplates.current());
    expect(
      tester
          .widget<DropdownButton<String>>(
            find.byKey(const Key('player_layout_config_selector')),
          )
          .value,
      MobilePlayerLayoutConfig.initialId,
    );
    expect(find.byKey(const Key('player_layout_modified')), findsNothing);

    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(notifier.state.activeId, MobilePlayerLayoutConfig.initialId);
    expect(notifier.saved, MobilePlayerLayoutTemplates.current().sanitized());
    semantics.dispose();
  });

  testWidgets('save as new creates and applies a named layout', (tester) async {
    tester.view.physicalSize = const Size(400, 880);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final semantics = tester.ensureSemantics();

    final notifier = _RecordingNotifier(MobilePlayerLayoutTemplates.current());
    await tester.pumpWidget(_host(notifier: notifier, player: _FakePlayer()));
    await tester.pumpAndSettle();

    await chooseConfigAction(tester, const Key('player_layout_menu_new'));
    await tester.enterText(
      find.byKey(const Key('player_layout_name_field')),
      'My setup',
    );
    await tester.tap(find.byKey(const Key('player_layout_name_ok')));
    await tester.pumpAndSettle();

    final created = notifier.state.userConfigs
        .where((config) => config.name == 'My setup')
        .single;
    expect(created.name, 'My setup');
    expect(find.text('My setup'), findsOneWidget);
    expect(
      tester
          .widget<DropdownButton<String>>(
            find.byKey(const Key('player_layout_config_selector')),
          )
          .value,
      created.id,
    );
    expect(notifier.state.activeId, 'test');

    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(notifier.state.activeId, created.id);
    semantics.dispose();
  });

  testWidgets('rename and delete a user layout from the editor', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 880);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final notifier = _RecordingNotifier(MobilePlayerLayoutTemplates.current());
    await tester.pumpWidget(_host(notifier: notifier, player: _FakePlayer()));
    await tester.pumpAndSettle();

    await chooseConfigAction(tester, const Key('player_layout_menu_rename'));
    await tester.enterText(
      find.byKey(const Key('player_layout_name_field')),
      'Renamed',
    );
    await tester.tap(find.byKey(const Key('player_layout_name_ok')));
    await tester.pumpAndSettle();
    expect(notifier.state.byId('test')?.name, 'Renamed');
    expect(find.text('Renamed'), findsOneWidget);

    await chooseConfigAction(tester, const Key('player_layout_menu_delete'));
    await tester.tap(find.byKey(const Key('player_layout_confirm_ok')));
    await tester.pumpAndSettle();
    expect(notifier.state.byId('test'), isNull);
    expect(notifier.state.activeId, MobilePlayerLayoutConfig.initialId);
    expect(
      tester
          .widget<DropdownButton<String>>(
            find.byKey(const Key('player_layout_config_selector')),
          )
          .value,
      MobilePlayerLayoutConfig.initialId,
    );

    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(notifier.saved, MobilePlayerLayoutTemplates.current().sanitized());
  });

  testWidgets('selecting a saved layout loads it into the draft', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 880);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final semantics = tester.ensureSemantics();

    final notifier = _RecordingNotifier(MobilePlayerLayoutTemplates.current());
    final verticalId = await notifier.saveAsNew(
      'Vertical saved',
      MobilePlayerLayoutTemplates.vertical(),
      activate: true,
    );
    await tester.pumpWidget(_host(notifier: notifier, player: _FakePlayer()));
    await tester.pumpAndSettle();

    expect(draftOf(tester), MobilePlayerLayoutTemplates.vertical());
    await chooseConfig(tester, MobilePlayerLayoutConfig.initialId);
    expect(draftOf(tester), MobilePlayerLayoutTemplates.current());
    await chooseConfig(tester, verticalId);
    expect(draftOf(tester), MobilePlayerLayoutTemplates.vertical());

    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(notifier.state.activeId, verticalId);
    semantics.dispose();
  });

  testWidgets('scroll rail drags, jumps, takes keyboard and disables itself', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 880);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final semantics = tester.ensureSemantics();
    final base = MobilePlayerLayoutTemplates.current();
    final long = base.withElement(
      MobilePlayerElementId.more,
      base[MobilePlayerElementId.more].copyWith(y: 1400),
    );
    final notifier = _RecordingNotifier(long);
    await tester.pumpWidget(_host(notifier: notifier, player: _FakePlayer()));
    await tester.pumpAndSettle();

    final rail = find.byKey(const Key('player_layout_scroll_rail'));
    expect(rail, findsOneWidget);
    final descender = find.descendant(
      of: find.byKey(const ValueKey('player_layout_canvas_viewport')),
      matching: find.byType(Scrollable),
    );
    final position = tester.state<ScrollableState>(descender.first).position;
    expect(position.maxScrollExtent, greaterThan(0));

    final railRect = tester.getRect(rail);
    final trackTop = railRect.top + 8;
    final trackHeight = railRect.height - 16;
    final start = Offset(railRect.center.dx, trackTop + 8);
    final drag = await tester.startGesture(start);
    var previous = position.pixels;
    for (var i = 0; i < 8; i++) {
      await drag.moveBy(Offset(0, trackHeight / 4));
      await tester.pump();
      expect(
        position.pixels,
        greaterThanOrEqualTo(previous),
        reason: 'ползунок должен прокручивать монотонно',
      );
      previous = position.pixels;
    }
    await drag.up();
    await tester.pump();
    expect(position.pixels, closeTo(position.maxScrollExtent, 2));

    // Тап по дорожке ниже бегунка переводит к позиции.
    await tester.tapAt(
      Offset(railRect.center.dx, trackTop + trackHeight * 0.35),
    );
    await tester.pump();
    expect(
      position.pixels,
      closeTo(position.maxScrollExtent * 0.35, position.maxScrollExtent * 0.08),
    );

    final focus = tester
        .widget<Focus>(find.byKey(const Key('player_layout_scroll_rail_focus')))
        .focusNode!;
    focus.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pump();
    expect(position.pixels, closeTo(position.maxScrollExtent, 0.6));
    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.pump();
    expect(position.pixels, 0);

    final railSemantics = tester.getSemantics(rail);
    expect(railSemantics.label, contains('scroll'));
    expect(railSemantics.flagsCollection.isEnabled, Tristate.isTrue);

    // Свёрнутая панель меняет метрики, но ползунок остаётся на месте.
    await tester.tap(find.byKey(const Key('player_layout_panel_toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('player_layout_scroll_rail')), findsOneWidget);
    expect(position.maxScrollExtent, greaterThan(0));
    expect(
      tester.getSemantics(rail).flagsCollection.isEnabled,
      Tristate.isTrue,
    );
    await tester.tap(find.byKey(const Key('player_layout_panel_toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('player_layout_scroll_rail')), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('scroll rail is inactive when the canvas fits', (tester) async {
    tester.view.physicalSize = const Size(400, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final semantics = tester.ensureSemantics();
    final notifier = _RecordingNotifier(MobilePlayerLayoutTemplates.current());
    await tester.pumpWidget(_host(notifier: notifier, player: _FakePlayer()));
    await tester.pumpAndSettle();

    final rail = find.byKey(const Key('player_layout_scroll_rail'));
    final descender = find.descendant(
      of: find.byKey(const ValueKey('player_layout_canvas_viewport')),
      matching: find.byType(Scrollable),
    );
    final position = tester.state<ScrollableState>(descender.first).position;
    expect(position.maxScrollExtent, 0);
    expect(
      tester.getSemantics(rail).flagsCollection.isEnabled,
      Tristate.isFalse,
    );
    await tester.drag(rail, const Offset(0, 80));
    await tester.pump();
    expect(position.pixels, 0);
    semantics.dispose();
  });

  testWidgets('handle shows the full element and variant at 360 and 200%', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 793);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final semantics = tester.ensureSemantics();

    final notifier = _RecordingNotifier(MobilePlayerLayoutTemplates.current());
    await tester.pumpWidget(_host(notifier: notifier, player: _FakePlayer()));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final element = tester.widget<Text>(
      find.byKey(const Key('player_layout_handle_element')),
    );
    final variant = tester.widget<Text>(
      find.byKey(const Key('player_layout_handle_variant')),
    );
    expect(element.data, 'Cover');
    expect(variant.data, 'Rounded card');
    expect(element.maxLines, 1);

    final handle = tester.getSemantics(
      find.byKey(const Key('player_layout_handle_label')),
    );
    expect(handle.label, contains('Cover'));
    expect(handle.label, contains('Rounded card'));
    expect(handle.label, contains('Show'));
    semantics.dispose();
  });

  testWidgets('rail keeps its gutter after rotation', (tester) async {
    tester.view.physicalSize = const Size(400, 880);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final notifier = _RecordingNotifier(MobilePlayerLayoutTemplates.current());
    await tester.pumpWidget(_host(notifier: notifier, player: _FakePlayer()));
    await tester.pumpAndSettle();
    final portrait = tester.getSize(
      find.byKey(const Key('player_layout_scroll_rail')),
    );

    tester.view.physicalSize = const Size(880, 400);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final landscape = tester.getSize(
      find.byKey(const Key('player_layout_scroll_rail')),
    );
    expect(landscape.width, portrait.width);
    expect(landscape.height, greaterThan(0));
  });

  testWidgets('choosing a new artwork frame adds one undo step and applies', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final notifier = _RecordingNotifier(MobilePlayerLayoutTemplates.vertical());
    await tester.pumpWidget(_host(notifier: notifier, player: _FakePlayer()));
    await tester.pumpAndSettle();
    await _expandPanel(tester);

    final before = <MobilePlayerElementId, Rect>{
      for (final id in MobilePlayerElementId.values)
        if (find
            .byKey(ValueKey('player_layout_element_${id.id}'))
            .evaluate()
            .isNotEmpty)
          id: tester.getRect(
            find.byKey(ValueKey('player_layout_element_${id.id}')),
          ),
    };
    final frameCard = find.text('In frame');
    await tester.ensureVisible(frameCard);
    await tester.tap(frameCard);
    await tester.pumpAndSettle();

    expect(
      draftOf(tester)[MobilePlayerElementId.artwork].variant,
      PlayerElementVariants.artworkFrame,
    );
    // В пользовательской раскладке смена оформления не двигает соседние
    // рамки: меняется только рисунок выбранного элемента.
    for (final entry in before.entries) {
      if (entry.key == MobilePlayerElementId.artwork) continue;
      final after = tester.getRect(
        find.byKey(ValueKey('player_layout_element_${entry.key.id}')),
      );
      expect(
        after,
        entry.value,
        reason: 'the ${entry.key.id} frame must not move',
      );
    }

    await tester.tap(find.byKey(const Key('player_layout_undo')));
    await tester.pumpAndSettle();
    expect(
      draftOf(tester)[MobilePlayerElementId.artwork].variant,
      PlayerElementVariants.artworkCard,
    );
    await tester.tap(find.byKey(const Key('player_layout_redo')));
    await tester.pumpAndSettle();
    expect(
      draftOf(tester)[MobilePlayerElementId.artwork].variant,
      PlayerElementVariants.artworkFrame,
    );

    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(
      notifier.saved![MobilePlayerElementId.artwork].variant,
      PlayerElementVariants.artworkFrame,
    );
  });

  testWidgets('time capsule card follows the independent right label mode', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const right = MobilePlayerElementId.remaining;
    final layout = MobilePlayerLayoutTemplates.vertical();
    final notifier = _RecordingNotifier(
      layout.withElement(
        right,
        layout[right].copyWith(variant: PlayerElementVariants.timePill),
      ),
    );
    await tester.pumpWidget(_host(notifier: notifier, player: _FakePlayer()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('player_layout_gesture_remaining')));
    await tester.pumpAndSettle();
    await _expandPanel(tester);

    Finder example(String card, String time) => find.descendant(
      of: find.widgetWithText(InkWell, card),
      matching: find.text(time),
    );

    expect(example('Full duration', '02:15'), findsOneWidget);
    expect(example('Remaining', '-01:26'), findsOneWidget);
    expect(example('Time in capsule', '02:15'), findsOneWidget);

    final remainingMode = find.text('Remaining').last;
    await tester.ensureVisible(remainingMode);
    await tester.pumpAndSettle();
    await tester.tap(remainingMode);
    await tester.pumpAndSettle();

    final placement = draftOf(tester)[right];
    expect(placement.variant, PlayerElementVariants.timePill);
    expect(placement.timeMode, PlayerElementVariants.timeRemaining);
    expect(example('Time in capsule', '-01:26'), findsOneWidget);
  });

  testWidgets('track settings link to the marker variants', (tester) async {
    tester.view.physicalSize = const Size(400, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final notifier = _RecordingNotifier(MobilePlayerLayoutTemplates.current());
    await tester.pumpWidget(_host(notifier: notifier, player: _FakePlayer()));
    await tester.pumpAndSettle();
    await _expandPanel(tester);

    final catalog = find
        .byWidgetPredicate(
          (widget) =>
              widget is ListView && widget.scrollDirection == Axis.horizontal,
        )
        .first;
    final catalogScrollable = find.descendant(
      of: catalog,
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      find.text('Progress track'),
      120,
      scrollable: catalogScrollable,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Progress track'));
    await tester.pumpAndSettle();
    expect(find.text('Progress track'), findsWidgets);

    final markerSettings = find.byKey(
      const Key('player_layout_marker_settings'),
    );
    await tester.ensureVisible(markerSettings);
    await tester.pumpAndSettle();
    await tester.tap(markerSettings);
    await tester.pumpAndSettle();

    final handle = tester.widget<Text>(
      find.byKey(const Key('player_layout_handle_element')),
    );
    expect(handle.data, 'Position marker');
    expect(find.text('Ring'), findsOneWidget);
    expect(find.text('Short capsule'), findsOneWidget);

    await tester.ensureVisible(find.text('Ring'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ring'));
    await tester.pumpAndSettle();
    expect(
      draftOf(tester)[MobilePlayerElementId.marker].variant,
      PlayerElementVariants.markerRing,
    );
  });
}
