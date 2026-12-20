import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart' show LoopMode;

import 'package:player/core/mobile_player/player_layout.dart';
import 'package:player/core/mobile_player/player_layout_solver.dart';
import 'package:player/core/mobile_player/player_zone_layout.dart';
import 'package:player/core/lyrics/lyrics_providers.dart';
import 'package:player/core/player_service_interface.dart';
import 'package:player/core/providers.dart';
import 'package:player/core/providers/perceptual_colors.dart';
import 'package:player/ui/pages/player/layout/player_layout_canvas.dart';
import 'package:player/ui/pages/player/layout/player_layout_elements.dart';
import 'package:player/ui/pages/player/layout/player_layout_playback.dart';
import 'package:player/ui/pages/player/layout/player_layout_track.dart';
import 'package:player/ui/pages/player/play_pause_icon.dart';
import 'package:player/ui/pages/player/player_background.dart';
import 'package:player/ui/pages/player/player_interactive_artwork.dart';
import 'package:player/ui/pages/player/player_progress_bar.dart';
import 'package:player/ui/widgets/queue_sheet.dart';

const _item = MediaItem(
  id: 'layout-track',
  title: 'Song',
  artist: 'Artist',
  duration: Duration(seconds: 200),
);

const _item2 = MediaItem(
  id: 'layout-track-2',
  title: 'Another song',
  artist: 'Artist',
  duration: Duration(seconds: 180),
);

class _FakePlayer implements PlayerServiceInterface {
  final _position = StreamController<Duration>.broadcast();
  final _duration = StreamController<Duration?>.broadcast();
  final _state = StreamController<PlaybackState>.broadcast();
  final _loop = StreamController<LoopMode>.broadcast();

  int plays = 0;
  int pauses = 0;
  int next = 0;
  int previous = 0;
  final List<Duration> seeks = <Duration>[];

  @override
  Stream<Duration> get positionStream => _position.stream;

  @override
  Stream<Duration?> get durationStream => _duration.stream;

  @override
  Stream<PlaybackState> get playbackState => _state.stream;

  @override
  Stream<LoopMode> get loopModeStream => _loop.stream;

  @override
  LoopMode get loopMode => LoopMode.off;

  @override
  Future<void> play() async => plays++;

  @override
  Future<void> pause() async => pauses++;

  @override
  Future<void> seek(Duration position) async => seeks.add(position);

  @override
  Future<void> skipToNext() async => next++;

  @override
  Future<void> skipToPrevious() async => previous++;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

PlayerLayoutPlayback _playback(_FakePlayer player) {
  return PlayerLayoutPlayback(
    playback: PlaybackState(
      playing: true,
      processingState: AudioProcessingState.ready,
    ),
    position: const Duration(seconds: 50),
    duration: const Duration(seconds: 200),
    loopMode: LoopMode.off,
    interactive: true,
    playbackStream: player.playbackState,
    positionStream: player.positionStream,
    durationStream: player.durationStream,
    loopModeStream: player.loopModeStream,
    dragFraction: ValueNotifier<double?>(null),
  );
}

Widget _host(Widget child, {double height = 720}) {
  return ProviderScope(
    overrides: [
      vibrationEnabledProvider.overrideWith(
        (ref) => VibrationNotifier.seeded(true),
      ),
    ],
    child: MaterialApp(
      home: Scaffold(
        body: SizedBox(width: 360, height: height, child: child),
      ),
    ),
  );
}

void main() {
  testWidgets('only a released user pull at the top dismisses the canvas', (
    tester,
  ) async {
    final player = _FakePlayer();
    final queueCtrl = QueueSheetController(vsync: tester);
    addTearDown(queueCtrl.dispose);
    var dismisses = 0;
    await tester.pumpWidget(
      _host(
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            height: 360,
            child: PlayerLayoutCanvas(
              layout: MobilePlayerLayoutTemplates.vertical(),
              item: _item,
              player: player,
              colors: AppColors.fixed,
              playback: _playback(player),
              queueCtrl: queueCtrl,
              lyricsActive: false,
              onLyricsToggle: () {},
              onDismiss: () => dismisses++,
            ),
          ),
        ),
      ),
    );
    final scroll = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    const origin = Offset(160, 80);

    await tester.dragFrom(origin, const Offset(0, 40));
    await tester.pumpAndSettle();
    expect(dismisses, 0);

    scroll.jumpTo(80);
    await tester.pumpAndSettle();
    await tester.dragFrom(origin, const Offset(0, 210));
    await tester.pumpAndSettle();
    expect(scroll.pixels, 0);
    expect(dismisses, 0);

    final cancelled = await tester.startGesture(origin);
    await cancelled.moveBy(const Offset(0, 40));
    await cancelled.moveBy(const Offset(0, 40));
    await cancelled.moveBy(const Offset(0, 40));
    await cancelled.cancel();
    await tester.pumpAndSettle();
    expect(dismisses, 0);

    scroll.jumpTo(scroll.maxScrollExtent);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(PlayerLayoutTrack), const Offset(45, 0));
    await tester.pumpAndSettle();
    expect(player.seeks, hasLength(1));
    final beforeQueueGesture = scroll.pixels;
    await tester.drag(
      find.byType(PlayerLayoutQueueButton),
      const Offset(0, -100),
    );
    await tester.pumpAndSettle();
    expect(queueCtrl.value, greaterThan(0));
    expect(scroll.pixels, beforeQueueGesture);
    expect(dismisses, 0);

    scroll.jumpTo(0);
    await tester.pumpAndSettle();
    final longPull = await tester.startGesture(origin);
    for (var i = 0; i < 4; i++) {
      await longPull.moveBy(const Offset(0, 24));
    }
    expect(dismisses, 0);
    await longPull.up();
    await tester.pumpAndSettle();
    expect(dismisses, 1);
  });

  testWidgets('current template renders all visible elements', (tester) async {
    final player = _FakePlayer();
    final queueCtrl = QueueSheetController(vsync: tester);
    addTearDown(queueCtrl.dispose);

    await tester.pumpWidget(
      _host(
        PlayerLayoutCanvas(
          layout: MobilePlayerLayoutTemplates.current(),
          item: _item,
          player: player,
          colors: AppColors.fixed,
          playback: _playback(player),
          queueCtrl: queueCtrl,
          lyricsActive: false,
          onLyricsToggle: () {},
        ),
      ),
    );
    await tester.pump();

    expect(find.text(_item.title), findsOneWidget);
    expect(find.text('Artist'), findsOneWidget);
    expect(find.byType(PlayerLayoutTrack), findsOneWidget);
    expect(find.byIcon(Icons.skip_previous_rounded), findsOneWidget);
    expect(find.byIcon(Icons.skip_next_rounded), findsOneWidget);
    expect(find.byType(PlayPauseIcon), findsOneWidget);
    expect(find.byIcon(Icons.repeat_rounded), findsOneWidget);
    expect(find.byIcon(Icons.format_quote_rounded), findsOneWidget);
    expect(find.byIcon(Icons.queue_music_rounded), findsOneWidget);
    expect(find.byIcon(Icons.more_horiz_rounded), findsOneWidget);
    expect(find.text('00:50'), findsOneWidget);
    expect(find.text('03:20'), findsOneWidget);
  });

  testWidgets('play and next send exactly one command per tap', (tester) async {
    final player = _FakePlayer();
    final queueCtrl = QueueSheetController(vsync: tester);
    addTearDown(queueCtrl.dispose);

    await tester.pumpWidget(
      _host(
        PlayerLayoutCanvas(
          layout: MobilePlayerLayoutTemplates.current(),
          item: _item,
          player: player,
          colors: AppColors.fixed,
          playback: _playback(player),
          queueCtrl: queueCtrl,
          lyricsActive: false,
          onLyricsToggle: () {},
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.byType(PlayPauseIcon));
    await tester.pump();
    expect(player.pauses, 1);
    expect(player.plays, 0);

    await tester.tap(find.byIcon(Icons.skip_next_rounded));
    await tester.pump();
    expect(player.next, 1);
    expect(player.previous, 0);
  });

  testWidgets('hiding artwork keeps the rest of the composition', (
    tester,
  ) async {
    final player = _FakePlayer();
    final queueCtrl = QueueSheetController(vsync: tester);
    addTearDown(queueCtrl.dispose);
    final layout = MobilePlayerLayoutTemplates.current().withElement(
      MobilePlayerElementId.artwork,
      MobilePlayerLayoutTemplates.current()[MobilePlayerElementId.artwork]
          .copyWith(visible: false),
    );

    await tester.pumpWidget(
      _host(
        PlayerLayoutCanvas(
          layout: layout,
          item: _item,
          player: player,
          colors: AppColors.fixed,
          playback: _playback(player),
          queueCtrl: queueCtrl,
          lyricsActive: false,
          onLyricsToggle: () {},
        ),
      ),
    );
    await tester.pump();

    expect(find.text(_item.title), findsOneWidget);
    expect(find.byType(PlayerLayoutTrack), findsOneWidget);
    expect(find.byIcon(Icons.skip_next_rounded), findsOneWidget);
  });

  testWidgets('tap on the track seeks to the working position', (tester) async {
    final player = _FakePlayer();
    final queueCtrl = QueueSheetController(vsync: tester);
    addTearDown(queueCtrl.dispose);

    await tester.pumpWidget(
      _host(
        PlayerLayoutCanvas(
          layout: MobilePlayerLayoutTemplates.current(),
          item: _item,
          player: player,
          colors: AppColors.fixed,
          playback: _playback(player),
          queueCtrl: queueCtrl,
          lyricsActive: false,
          onLyricsToggle: () {},
        ),
      ),
    );
    await tester.pump();

    final trackRect = tester.getRect(find.byType(PlayerLayoutTrack));
    // Рабочая шкала: рамка минус 16 dp с каждой стороны.
    final workingLeft = trackRect.left + 16;
    final workingWidth = trackRect.width - 32;
    await tester.tapAt(
      Offset(workingLeft + workingWidth * 0.25, trackRect.center.dy),
    );
    await tester.pump();

    expect(player.seeks, hasLength(1));
    expect(player.seeks.single.inMilliseconds, closeTo(50000, 300));
  });

  testWidgets('drag seeks once on release', (tester) async {
    final player = _FakePlayer();
    final queueCtrl = QueueSheetController(vsync: tester);
    addTearDown(queueCtrl.dispose);

    await tester.pumpWidget(
      _host(
        PlayerLayoutCanvas(
          layout: MobilePlayerLayoutTemplates.current(),
          item: _item,
          player: player,
          colors: AppColors.fixed,
          playback: _playback(player),
          queueCtrl: queueCtrl,
          lyricsActive: false,
          onLyricsToggle: () {},
        ),
      ),
    );
    await tester.pump();

    final trackRect = tester.getRect(find.byType(PlayerLayoutTrack));
    final gesture = await tester.startGesture(
      Offset(trackRect.left + 16, trackRect.center.dy),
    );
    await gesture.moveBy(const Offset(80, 0));
    await tester.pump();
    expect(player.seeks, isEmpty);
    await gesture.up();
    await tester.pump();

    expect(player.seeks, hasLength(1));
    expect(player.seeks.single, greaterThan(const Duration(seconds: 50)));
  });

  testWidgets('cancelled drag does not seek', (tester) async {
    final player = _FakePlayer();
    final queueCtrl = QueueSheetController(vsync: tester);
    addTearDown(queueCtrl.dispose);

    await tester.pumpWidget(
      _host(
        PlayerLayoutCanvas(
          layout: MobilePlayerLayoutTemplates.current(),
          item: _item,
          player: player,
          colors: AppColors.fixed,
          playback: _playback(player),
          queueCtrl: queueCtrl,
          lyricsActive: false,
          onLyricsToggle: () {},
        ),
      ),
    );
    await tester.pump();

    final trackRect = tester.getRect(find.byType(PlayerLayoutTrack));
    final gesture = await tester.startGesture(
      Offset(trackRect.left + 16, trackRect.center.dy),
    );
    await gesture.moveBy(const Offset(80, 0));
    await gesture.cancel();
    await tester.pump();

    expect(player.seeks, isEmpty);
  });

  testWidgets('changing the track during a drag does not seek', (tester) async {
    final player = _FakePlayer();
    final queueCtrl = QueueSheetController(vsync: tester);
    addTearDown(queueCtrl.dispose);
    final playback = _playback(player);

    Widget build(MediaItem item) => _host(
      PlayerLayoutCanvas(
        layout: MobilePlayerLayoutTemplates.current(),
        item: item,
        player: player,
        colors: AppColors.fixed,
        playback: playback,
        queueCtrl: queueCtrl,
        lyricsActive: false,
        onLyricsToggle: () {},
      ),
    );

    await tester.pumpWidget(build(_item));
    await tester.pump();
    final trackRect = tester.getRect(find.byType(PlayerLayoutTrack));
    final gesture = await tester.startGesture(
      Offset(trackRect.left + 16, trackRect.center.dy),
    );
    await gesture.moveBy(const Offset(80, 0));
    await tester.pump();

    await tester.pumpWidget(build(_item2));
    await tester.pump();
    await gesture.up();
    await tester.pump();

    expect(player.seeks, isEmpty);
  });

  testWidgets('changing the track between tap down and up does not seek', (
    tester,
  ) async {
    final player = _FakePlayer();
    final queueCtrl = QueueSheetController(vsync: tester);
    addTearDown(queueCtrl.dispose);
    final playback = _playback(player);

    Widget build(MediaItem item) => _host(
      PlayerLayoutCanvas(
        layout: MobilePlayerLayoutTemplates.current(),
        item: item,
        player: player,
        colors: AppColors.fixed,
        playback: playback,
        queueCtrl: queueCtrl,
        lyricsActive: false,
        onLyricsToggle: () {},
      ),
    );

    await tester.pumpWidget(build(_item));
    await tester.pump();
    final trackRect = tester.getRect(find.byType(PlayerLayoutTrack));
    final gesture = await tester.startGesture(trackRect.center);
    await tester.pump();

    await tester.pumpWidget(build(_item2));
    await tester.pump();
    await gesture.up();
    await tester.pump();

    expect(player.seeks, isEmpty);
  });

  testWidgets('resize handle is hittable at its centre and four sides', (
    tester,
  ) async {
    final player = _FakePlayer();
    final queueCtrl = QueueSheetController(vsync: tester);
    addTearDown(queueCtrl.dispose);
    var resizeCalls = 0;

    await tester.pumpWidget(
      _host(
        PlayerLayoutCanvas(
          layout: MobilePlayerLayoutTemplates.current(),
          item: _item,
          player: player,
          colors: AppColors.fixed,
          playback: _playback(player),
          queueCtrl: queueCtrl,
          lyricsActive: false,
          onLyricsToggle: () {},
          editable: true,
          selectedIds: {MobilePlayerElementId.artwork},
          onSelect: (_) {},
          onMoveTo: (_, _, _) {},
          onResizeTo: (_, _, _, _) => resizeCalls++,
          onDragEnd: () {},
        ),
      ),
    );
    await tester.pump();

    final handle = find.byKey(const Key('player_layout_resize_handle'));
    expect(handle, findsOneWidget);
    final rect = tester.getRect(handle);
    expect(rect.width, 48);
    expect(rect.height, 48);

    for (final offset in const [
      Offset.zero,
      Offset(-20, 0),
      Offset(20, 0),
      Offset(0, -20),
      Offset(0, 20),
    ]) {
      final before = resizeCalls;
      final gesture = await tester.startGesture(rect.center + offset);
      await gesture.moveBy(const Offset(50, 0));
      await tester.pump();
      await gesture.up();
      await tester.pump();
      expect(
        resizeCalls,
        greaterThan(before),
        reason: 'handle gesture at $offset',
      );
    }
  });

  testWidgets('drag starts from the displayed frame under a grown cover', (
    tester,
  ) async {
    final player = _FakePlayer();
    final queueCtrl = QueueSheetController(vsync: tester);
    addTearDown(queueCtrl.dispose);
    final moves = <(MobilePlayerElementId, double, double)>[];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          vibrationEnabledProvider.overrideWith(
            (ref) => VibrationNotifier.seeded(false),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              height: 800,
              child: PlayerLayoutCanvas(
                layout: MobilePlayerLayoutTemplates.current(),
                item: _item,
                player: player,
                colors: AppColors.fixed,
                playback: _playback(player),
                queueCtrl: queueCtrl,
                lyricsActive: false,
                onLyricsToggle: () {},
                editable: true,
                selectedIds: {MobilePlayerElementId.title},
                onSelect: (_) {},
                onMoveTo: (id, x, y) => moves.add((id, x, y)),
                onResizeTo: (_, _, _, _) {},
                onDragEnd: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    // Квадратная обложка на 400 dp выше сохранённых 39 строк, поэтому
    // заголовок нарисован ниже сохранённой позиции.
    final artBottom = tester.getBottomLeft(find.byType(PlayerLayoutArtwork)).dy;
    final titleTop = tester.getTopLeft(find.text(_item.title)).dy;
    expect(titleTop, greaterThanOrEqualTo(artBottom - 0.5));

    final gesture = await tester.startGesture(
      tester.getCenter(find.text(_item.title)),
    );
    // Первый сдвиг выбирает жест, второй уже приходит в onPanUpdate.
    await gesture.moveBy(const Offset(0, 40));
    await tester.pump();
    await gesture.moveBy(const Offset(0, 8));
    await tester.pump();
    await gesture.up();
    await tester.pump();

    expect(moves, isNotEmpty);
    expect(moves.last.$1, MobilePlayerElementId.title);
    expect(
      moves.last.$3,
      closeTo(360, 0.01),
      reason: 'шаг считается от видимой позиции 352, а не от сохранённой 328',
    );
  });

  testWidgets('remaining mode shows the time left', (tester) async {
    final player = _FakePlayer();
    final queueCtrl = QueueSheetController(vsync: tester);
    addTearDown(queueCtrl.dispose);
    final layout = MobilePlayerLayoutTemplates.current().withElement(
      MobilePlayerElementId.remaining,
      MobilePlayerLayoutTemplates.current()[MobilePlayerElementId.remaining]
          .copyWith(
            variant: PlayerElementVariants.timeRemaining,
            timeMode: PlayerElementVariants.timeRemaining,
          ),
    );

    await tester.pumpWidget(
      _host(
        PlayerLayoutCanvas(
          layout: layout,
          item: _item,
          player: player,
          colors: AppColors.fixed,
          playback: _playback(player),
          queueCtrl: queueCtrl,
          lyricsActive: false,
          onLyricsToggle: () {},
        ),
      ),
    );
    await tester.pump();

    expect(find.text('-02:30'), findsOneWidget);
  });

  testWidgets('unknown duration disables seeking and shows dashes', (
    tester,
  ) async {
    final player = _FakePlayer();
    final queueCtrl = QueueSheetController(vsync: tester);
    addTearDown(queueCtrl.dispose);
    const unknownItem = MediaItem(
      id: 'unknown',
      title: 'No duration',
      artist: 'Artist',
    );
    final playback = PlayerLayoutPlayback(
      playback: PlaybackState(
        playing: false,
        processingState: AudioProcessingState.ready,
      ),
      position: Duration.zero,
      duration: null,
      loopMode: LoopMode.off,
      interactive: true,
      playbackStream: player.playbackState,
      positionStream: player.positionStream,
      durationStream: player.durationStream,
      loopModeStream: player.loopModeStream,
      dragFraction: ValueNotifier<double?>(null),
    );

    await tester.pumpWidget(
      _host(
        PlayerLayoutCanvas(
          layout: MobilePlayerLayoutTemplates.current(),
          item: unknownItem,
          player: player,
          colors: AppColors.fixed,
          playback: playback,
          queueCtrl: queueCtrl,
          lyricsActive: false,
          onLyricsToggle: () {},
        ),
      ),
    );
    await tester.pump();

    expect(find.text('—:—'), findsOneWidget);
    final trackRect = tester.getRect(find.byType(PlayerLayoutTrack));
    await tester.tapAt(trackRect.center);
    await tester.pump();
    expect(player.seeks, isEmpty);
  });

  testWidgets('mosaic keeps next and previous variants independent', (
    tester,
  ) async {
    final player = _FakePlayer();
    final queueCtrl = QueueSheetController(vsync: tester);
    addTearDown(queueCtrl.dispose);
    final layout = MobilePlayerLayoutTemplates.mosaic().withElement(
      MobilePlayerElementId.next,
      MobilePlayerLayoutTemplates.mosaic()[MobilePlayerElementId.next].copyWith(
        variant: PlayerElementVariants.navArrowBare,
      ),
    );

    await tester.pumpWidget(
      _host(
        PlayerLayoutCanvas(
          layout: layout,
          item: _item,
          player: player,
          colors: AppColors.fixed,
          playback: _playback(player),
          queueCtrl: queueCtrl,
          lyricsActive: false,
          onLyricsToggle: () {},
        ),
      ),
    );
    await tester.pump();

    // Обе стрелки на месте; «Вперёд» без фона не меняет «Назад».
    expect(find.byIcon(Icons.skip_previous_rounded), findsOneWidget);
    expect(find.byIcon(Icons.skip_next_rounded), findsOneWidget);
  });

  testWidgets('mosaic at 320 dp and 200% does not clip time labels', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    const fontFamily = 'PlayerLayoutTestGeist';
    await tester.runAsync(() async {
      final loader = FontLoader(fontFamily)
        ..addFont(rootBundle.load('assets/fonts/Geist-Medium.ttf'));
      await loader.load();
    });

    final player = _FakePlayer();
    final queueCtrl = QueueSheetController(vsync: tester);
    addTearDown(queueCtrl.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          vibrationEnabledProvider.overrideWith(
            (ref) => VibrationNotifier.seeded(false),
          ),
        ],
        child: MaterialApp(
          theme: ThemeData(useMaterial3: true, fontFamily: fontFamily),
          home: Scaffold(
            body: SizedBox(
              width: 320,
              height: 640,
              child: PlayerLayoutCanvas(
                layout: MobilePlayerLayoutTemplates.mosaic(),
                item: _item,
                player: player,
                colors: AppColors.fixed,
                playback: _playback(player),
                queueCtrl: queueCtrl,
                lyricsActive: false,
                onLyricsToggle: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    for (final label in ['00:50', '03:20']) {
      final paragraph = tester.renderObject<RenderParagraph>(find.text(label));
      expect(paragraph.text.style?.fontFamily, fontFamily);
      final naturalSize = TextPainter(
        text: paragraph.text,
        textDirection: paragraph.textDirection,
        textScaler: paragraph.textScaler,
        maxLines: paragraph.maxLines,
        textHeightBehavior: paragraph.textHeightBehavior,
        ellipsis: '…',
      )..layout(maxWidth: paragraph.size.width);
      expect(naturalSize.didExceedMaxLines, isFalse);
      expect(
        paragraph.size.height,
        greaterThanOrEqualTo(naturalSize.height),
        reason: 'The full line height of $label must fit its layout slot.',
      );
      naturalSize.dispose();
    }
  });

  testWidgets('fixed text slots keep whole lines at 200% text', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final player = _FakePlayer();
    final queueCtrl = QueueSheetController(vsync: tester);
    addTearDown(queueCtrl.dispose);
    var layout = MobilePlayerLayoutTemplates.current();
    const labels = {
      MobilePlayerElementId.title: 'Song',
      MobilePlayerElementId.artist: 'Artist',
      MobilePlayerElementId.elapsed: '00:50',
      MobilePlayerElementId.remaining: '03:20',
    };
    for (final id in labels.keys) {
      layout = layout.withElement(
        id,
        layout[id].copyWith(autoHeight: false, h: 16),
      );
    }
    await tester.pumpWidget(
      _host(
        PlayerLayoutCanvas(
          layout: layout,
          item: _item,
          player: player,
          colors: AppColors.fixed,
          playback: _playback(player),
          queueCtrl: queueCtrl,
          lyricsActive: false,
          onLyricsToggle: () {},
        ),
      ),
    );
    await tester.pump();
    for (final entry in labels.entries) {
      final slot = find.byKey(Key('player_layout_element_${entry.key.id}'));
      expect(tester.getSize(slot).height, 16);
      final paragraph = tester.renderObject<RenderParagraph>(find.text(entry.value));
      expect(
        paragraph.size.height,
        greaterThanOrEqualTo(paragraph.getMaxIntrinsicHeight(paragraph.size.width)),
        reason: entry.value,
      );
    }
  });

  testWidgets('two-line title at 200% keeps the artist below it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    const item = MediaItem(
      id: 'two-line-title',
      title: 'Очень длинное название песни для двух строк',
      artist: 'Artist',
      duration: Duration(minutes: 2, seconds: 15),
    );
    final base = MobilePlayerLayoutTemplates.current();
    final layout = base.withElement(
      MobilePlayerElementId.title,
      base[MobilePlayerElementId.title].copyWith(
        variant: PlayerElementVariants.titleTwoLines,
        h: 8,
      ),
    );
    final player = _FakePlayer();
    final queueCtrl = QueueSheetController(vsync: tester);
    addTearDown(queueCtrl.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          vibrationEnabledProvider.overrideWith(
            (ref) => VibrationNotifier.seeded(false),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 320,
              height: 700,
              child: PlayerLayoutCanvas(
                layout: layout,
                item: item,
                player: player,
                colors: AppColors.fixed,
                playback: _playback(player),
                queueCtrl: queueCtrl,
                lyricsActive: false,
                onLyricsToggle: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    final titleRect = tester.getRect(find.text(item.title));
    final artistRect = tester.getRect(find.text('Artist'));
    expect(
      titleRect.bottom,
      lessThanOrEqualTo(artistRect.top + 0.5),
      reason: 'двухстрочный заголовок не должен наезжать на исполнителя',
    );
  });

  testWidgets('landscape keeps transport on the first screen', (tester) async {
    tester.view.physicalSize = const Size(800, 360);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final player = _FakePlayer();
    final queueCtrl = QueueSheetController(vsync: tester);
    addTearDown(queueCtrl.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          vibrationEnabledProvider.overrideWith(
            (ref) => VibrationNotifier.seeded(false),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 800,
              height: 360,
              child: PlayerLayoutCanvas(
                layout: MobilePlayerLayoutTemplates.vertical(),
                item: _item,
                player: player,
                colors: AppColors.fixed,
                playback: _playback(player),
                queueCtrl: queueCtrl,
                lyricsActive: false,
                onLyricsToggle: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    final playRect = tester.getRect(find.byType(PlayPauseIcon));
    expect(playRect.top, lessThan(360));
    expect(playRect.bottom, lessThanOrEqualTo(360));
  });

  testWidgets('queue wide capsule has no label, labelled capsule has it', (
    tester,
  ) async {
    final player = _FakePlayer();
    final queueCtrl = QueueSheetController(vsync: tester);
    addTearDown(queueCtrl.dispose);
    final base = MobilePlayerLayoutTemplates.mosaic();
    expect(
      base[MobilePlayerElementId.queue].variant,
      PlayerElementVariants.queueWidePill,
    );

    Future<void> pumpVariant(String variant) async {
      await tester.pumpWidget(
        _host(
          PlayerLayoutCanvas(
            layout: base.withElement(
              MobilePlayerElementId.queue,
              base[MobilePlayerElementId.queue].copyWith(variant: variant),
            ),
            item: _item,
            player: player,
            colors: AppColors.fixed,
            playback: _playback(player),
            queueCtrl: queueCtrl,
            lyricsActive: false,
            onLyricsToggle: () {},
          ),
        ),
      );
      await tester.pump();
    }

    await pumpVariant(PlayerElementVariants.queueWidePill);
    expect(find.text('Queue'), findsNothing);
    await pumpVariant(PlayerElementVariants.queuePill);
    expect(find.text('Queue'), findsOneWidget);
  });

  for (final style in PlayerBackgroundStyle.values) {
    testWidgets(
      'thin track matches stock colors over a ${style.name} background',
      (tester) async {
        tester.view.physicalSize = const Size(320, 180);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final player = _FakePlayer();
        final playback = _playback(player);
        addTearDown(playback.dragFraction.dispose);
        final screenshot = GlobalKey();
        final useStock = ValueNotifier(false);
        addTearDown(useStock.dispose);
        const trackKey = Key('color_test_track');
        final usesCover = style == PlayerBackgroundStyle.blur;
        final colors = usesCover
            ? AppColors.fromPerceptualPalette(
                buildPerceptualPalette(0xFFDA5E18, const []),
              )
            : AppColors.fixed;
        // One opaque white pixel exercises the brightest blurred cover.
        final cover = MemoryImage(
          base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAAXNSR0IArs4c6QAA'
            'AARnQU1BAACxjwv8YQUAAAAJcEhZcwAADsMAAA7DAcdvqGQAAAANSURBVBhXY/j///9/'
            'AAn7A/0FQ0XKAAAAAElFTkSuQmCC',
          ),
        );
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: RepaintBoundary(
                key: screenshot,
                child: PlayerBackground(
                  style: style,
                  colors: colors,
                  artwork: usesCover ? cover : null,
                  child: Center(
                    child: SizedBox(
                      key: trackKey,
                      width: 240,
                      height: 48,
                      child: ValueListenableBuilder<bool>(
                        valueListenable: useStock,
                        builder: (context, stock, _) => stock
                            ? CustomPaint(
                                painter: PlayerSplitTrackPainter(
                                  fraction: 0.25,
                                  thumbAnim: const AlwaysStoppedAnimation(0),
                                  colors: colors,
                                ),
                              )
                            : PlayerLayoutTrack(
                                item: _item,
                                player: player,
                                playback: playback,
                                colors: colors,
                                trackVariant:
                                    PlayerElementVariants.trackThinLine,
                                markerVariant: PlayerElementVariants.markerBar,
                                markerVisible: false,
                                fallbackDuration: _item.duration,
                              ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        if (usesCover) {
          await tester.runAsync(
            () => precacheImage(
              ResizeImage(cover, width: 48),
              tester.element(find.byType(PlayerBackground)),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));
        }

        final track = tester.getRect(find.byKey(trackKey));
        Future<({Color played, Color unplayed, Color edge, Color background})?>
        sampleTrack() => tester.runAsync(() async {
          final boundary = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(screenshot),
          );
          final image = await boundary.toImage();
          try {
            final pixels = (await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!;
            Color sample(double x, double y) {
              final index = (y.toInt() * image.width + x.toInt()) * 4;
              return Color.fromARGB(
                255,
                pixels.getUint8(index),
                pixels.getUint8(index + 1),
                pixels.getUint8(index + 2),
              );
            }

            final midline = track.center.dy;
            final unplayedX = track.right - 48;
            return (
              played: sample(track.left + 48, midline),
              unplayed: sample(unplayedX, midline),
              edge: sample(unplayedX, midline - 3),
              background: sample(unplayedX, midline - 20),
            );
          } finally {
            image.dispose();
          }
        });

        final variant = (await sampleTrack())!;
        useStock.value = true;
        await tester.pump();
        final stock = (await sampleTrack())!;

        expect(tester.takeException(), isNull);
        if (usesCover) {
          expect(
            variant.background.computeLuminance(),
            closeTo(const Color(0xFF666666).computeLuminance(), 0.02),
          );
        }
        expect(variant.played, stock.played);
        expect(variant.unplayed, stock.unplayed);
        expect(variant.edge, colors.background);
        expect(variant.edge, isNot(variant.background));
        expect(variant.edge, isNot(variant.unplayed));
      },
    );
  }

  testWidgets('repeat pill follows the loop mode', (tester) async {
    final player = _FakePlayer();
    final queueCtrl = QueueSheetController(vsync: tester);
    addTearDown(queueCtrl.dispose);
    final base = MobilePlayerLayoutTemplates.current();
    final layout = base.withElement(
      MobilePlayerElementId.repeat,
      base[MobilePlayerElementId.repeat].copyWith(
        variant: PlayerElementVariants.repeatPill,
      ),
    );

    await tester.pumpWidget(
      _host(
        PlayerLayoutCanvas(
          layout: layout,
          item: _item,
          player: player,
          colors: AppColors.fixed,
          playback: _playback(player),
          queueCtrl: queueCtrl,
          lyricsActive: false,
          onLyricsToggle: () {},
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Off'), findsOneWidget);

    player._loop.add(LoopMode.all);
    await tester.pump();
    await tester.pump();
    expect(find.text('All'), findsOneWidget);

    player._loop.add(LoopMode.one);
    await tester.pump();
    await tester.pump();
    expect(find.text('One'), findsOneWidget);
  });

  testWidgets('dragging updates both time labels and cancel restores', (
    tester,
  ) async {
    final player = _FakePlayer();
    final queueCtrl = QueueSheetController(vsync: tester);
    addTearDown(queueCtrl.dispose);
    final base = MobilePlayerLayoutTemplates.current();
    final layout = base
        .withElement(
          MobilePlayerElementId.elapsed,
          base[MobilePlayerElementId.elapsed].copyWith(
            variant: PlayerElementVariants.timeLabeled,
          ),
        )
        .withElement(
          MobilePlayerElementId.remaining,
          base[MobilePlayerElementId.remaining].copyWith(
            variant: PlayerElementVariants.timeRemaining,
            timeMode: PlayerElementVariants.timeRemaining,
          ),
        );

    await tester.pumpWidget(
      _host(
        PlayerLayoutCanvas(
          layout: layout,
          item: _item,
          player: player,
          colors: AppColors.fixed,
          playback: _playback(player),
          queueCtrl: queueCtrl,
          lyricsActive: false,
          onLyricsToggle: () {},
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Elapsed 00:50'), findsOneWidget);
    expect(find.text('-02:30'), findsOneWidget);

    final trackRect = tester.getRect(find.byType(PlayerLayoutTrack));
    final gesture = await tester.startGesture(
      Offset(trackRect.left + 16, trackRect.center.dy),
    );
    await gesture.moveTo(Offset(trackRect.center.dx, trackRect.center.dy));
    await tester.pump();
    expect(find.text('Elapsed 01:40'), findsOneWidget);
    expect(find.text('-01:40'), findsOneWidget);

    await gesture.cancel();
    await tester.pump();
    expect(find.text('Elapsed 00:50'), findsOneWidget);
    expect(find.text('-02:30'), findsOneWidget);
    expect(player.seeks, isEmpty);
  });

  testWidgets('track variants seek with every marker and without one', (
    tester,
  ) async {
    const trackId = MobilePlayerElementId.track;
    const markerId = MobilePlayerElementId.marker;
    final base = MobilePlayerLayoutTemplates.current();
    final combinations = [
      for (final track in specFor(trackId).variants)
        for (final marker in [null, ...specFor(markerId).variants])
          (track, marker),
    ];
    for (final (variant, marker) in combinations) {
      final player = _FakePlayer();
      final queueCtrl = QueueSheetController(vsync: tester);
      addTearDown(queueCtrl.dispose);
      final layout = base
          .withElement(
            trackId,
            base[trackId].copyWith(
              variant: variant,
              w: specFor(trackId).minWidth / MobilePlayerBounds.referenceWidth,
            ),
          )
          .withElement(
            markerId,
            base[markerId].copyWith(variant: marker, visible: marker != null),
          );

      await tester.pumpWidget(
        _host(
          PlayerLayoutCanvas(
            layout: layout,
            item: _item,
            player: player,
            colors: AppColors.fixed,
            playback: _playback(player),
            queueCtrl: queueCtrl,
            lyricsActive: false,
            onLyricsToggle: () {},
          ),
        ),
      );
      await tester.pump();

      final track = find.byType(PlayerLayoutTrack);
      final trackRect = tester.getRect(track);
      final inset = tester.widget<PlayerLayoutTrack>(track).inset;
      final left = trackRect.left + inset;
      final width = trackRect.width - 2 * inset;
      await tester.tapAt(Offset(left + width * 0.05, trackRect.center.dy));
      await tester.pump();
      await tester.tapAt(Offset(left + width * 0.95, trackRect.center.dy));
      await tester.pump();

      final reason = '$variant with marker $marker';
      expect(player.seeks, hasLength(2), reason: reason);
      expect(
        player.seeks.first.inMilliseconds,
        closeTo(10000, 300),
        reason: reason,
      );
      expect(
        player.seeks.last.inMilliseconds,
        closeTo(190000, 300),
        reason: reason,
      );
    }
  });

  testWidgets('ring and capsule markers are visible at both ends and middle', (
    tester,
  ) async {
    final colors = AppColors.fromPerceptualPalette(
      buildPerceptualPalette(0xFFDA5E18, const []),
    );
    for (final variant in [
      PlayerElementVariants.markerRing,
      PlayerElementVariants.markerCapsule,
    ]) {
      for (final position in [
        Duration.zero,
        const Duration(seconds: 100),
        const Duration(seconds: 200),
      ]) {
        final player = _FakePlayer();
        final dragFraction = ValueNotifier<double?>(null);
        addTearDown(dragFraction.dispose);
        final playback = PlayerLayoutPlayback(
          playback: PlaybackState(
            playing: true,
            processingState: AudioProcessingState.ready,
          ),
          position: position,
          duration: const Duration(seconds: 200),
          loopMode: LoopMode.off,
          interactive: true,
          dragFraction: dragFraction,
        );
        final boundary = GlobalKey();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              vibrationEnabledProvider.overrideWith(
                (ref) => VibrationNotifier.seeded(false),
              ),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: Center(
                  child: RepaintBoundary(
                    key: boundary,
                    child: SizedBox(
                      width: 240,
                      height: 48,
                      child: PlayerLayoutTrack(
                        item: _item,
                        player: player,
                        playback: playback,
                        colors: colors,
                        trackVariant: PlayerElementVariants.trackThinLine,
                        markerVariant: variant,
                        markerVisible: true,
                        fallbackDuration: _item.duration,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        final rect = tester.getRect(find.byType(PlayerLayoutTrack));
        final fraction = position.inMilliseconds / 200000;
        final local = Offset(
          rect.left + 16 + (rect.width - 32) * fraction - rect.left,
          rect.center.dy - rect.top,
        );
        final marker = await tester.runAsync(() async {
          final image = await tester
              .renderObject<RenderRepaintBoundary>(find.byKey(boundary))
              .toImage();
          try {
            final bytes = (await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!;
            Color sample(int y) {
              final index = (y * image.width + local.dx.round()) * 4;
              return Color.fromARGB(
                255,
                bytes.getUint8(index),
                bytes.getUint8(index + 1),
                bytes.getUint8(index + 2),
              );
            }

            return (
              center: sample(local.dy.round()),
              top: sample(local.dy.round() - 7),
            );
          } finally {
            image.dispose();
          }
        });
        final ring = variant == PlayerElementVariants.markerRing;
        expect(
          marker!.center,
          ring ? colors.background : colors.elevatedHi,
          reason: '$variant at $fraction',
        );
        if (ring) expect(marker.top, colors.elevatedHi);
      }
    }
  });

  testWidgets('framed artwork keeps its inset and responds at the edge', (
    tester,
  ) async {
    final player = _FakePlayer();
    final queueCtrl = QueueSheetController(vsync: tester);
    addTearDown(queueCtrl.dispose);
    final base = MobilePlayerLayoutTemplates.current();
    final layout = base.withElement(
      MobilePlayerElementId.artwork,
      base[MobilePlayerElementId.artwork].copyWith(
        variant: PlayerElementVariants.artworkFrame,
      ),
    );

    await tester.pumpWidget(
      _host(
        PlayerLayoutCanvas(
          layout: layout,
          item: _item,
          player: player,
          colors: AppColors.fixed,
          playback: _playback(player),
          queueCtrl: queueCtrl,
          lyricsActive: false,
          onLyricsToggle: () {},
        ),
      ),
    );
    await tester.pump();

    final frame = tester.getRect(find.byType(PlayerLayoutArtwork));
    final artwork = find.byType(PlayerInteractiveArtwork);
    final artworkWidget = tester.widget<PlayerInteractiveArtwork>(artwork);
    expect(tester.getRect(artwork), frame);
    expect(artworkWidget.inset, MobilePlayerLayoutSolver.artworkFrameInset);
    final overlay = find.descendant(
      of: artwork,
      matching: find.byType(AnimatedOpacity),
    );
    expect(tester.widget<AnimatedOpacity>(overlay).opacity, 0);
    await tester.tapAt(
      Offset(frame.left + artworkWidget.inset / 2, frame.center.dy),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<AnimatedOpacity>(overlay).opacity, 1);
  });

  testWidgets('title backing and both time capsules render independently', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 840);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final player = _FakePlayer();
    final queueCtrl = QueueSheetController(vsync: tester);
    addTearDown(queueCtrl.dispose);
    final base = MobilePlayerLayoutTemplates.current();
    const title = MobilePlayerElementId.title;
    const elapsed = MobilePlayerElementId.elapsed;
    const remaining = MobilePlayerElementId.remaining;
    final layout = base
        .withElement(
          title,
          base[title].copyWith(variant: PlayerElementVariants.titleBadge),
        )
        .withElement(
          elapsed,
          base[elapsed].copyWith(variant: PlayerElementVariants.timePill),
        )
        .withElement(
          remaining,
          base[remaining].copyWith(
            variant: PlayerElementVariants.timePill,
            timeMode: PlayerElementVariants.timeRemaining,
          ),
        );
    await tester.pumpWidget(
      _host(
        PlayerLayoutCanvas(
          layout: layout,
          item: _item,
          player: player,
          colors: AppColors.fixed,
          playback: _playback(player),
          queueCtrl: queueCtrl,
          lyricsActive: false,
          onLyricsToggle: () {},
        ),
      ),
    );
    final badge = find.byKey(const Key('player_title_badge'));
    expect(badge, findsOneWidget);
    expect(
      tester.getSize(badge).width,
      lessThan(tester.getSize(find.byType(PlayerLayoutTitle)).width),
    );
    expect(find.byKey(const Key('player_time_pill_elapsed')), findsOneWidget);
    expect(find.byKey(const Key('player_time_pill_remaining')), findsOneWidget);
    expect(find.text('-02:30'), findsOneWidget);
    expect(
      tester
          .renderObject<RenderParagraph>(find.text('-02:30'))
          .didExceedMaxLines,
      isFalse,
    );
  });

  testWidgets('filled navigation variants keep their shapes and stock colors', (
    tester,
  ) async {
    final player = _FakePlayer();
    final playback = _playback(player);
    addTearDown(playback.dragFraction.dispose);
    final colors = AppColors.fromPerceptualPalette(
      buildPerceptualPalette(0xFFDA5E18, const []),
    );

    for (final (variant, shape) in [
      (PlayerElementVariants.navFilledSquare, BoxShape.circle),
      (PlayerElementVariants.navAccentSquare, BoxShape.rectangle),
    ]) {
      await tester.pumpWidget(
        _host(
          Center(
            child: SizedBox(
              width: 64,
              height: 64,
              child: PlayerLayoutNavButton(
                forward: true,
                variant: variant,
                player: player,
                playback: playback,
                colors: colors,
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final button = find.byType(PlayerLayoutNavButton);
      final fill = tester
          .widgetList<DecoratedBox>(
            find.descendant(of: button, matching: find.byType(DecoratedBox)),
          )
          .map((box) => box.decoration)
          .whereType<BoxDecoration>()
          .singleWhere((decoration) => decoration.color != null);
      final icon = tester.widget<Icon>(
        find.descendant(of: button, matching: find.byType(Icon)),
      );
      expect(fill.shape, shape);
      expect(fill.color, colors.elevatedHi);
      expect(icon.color, colors.textPrimary);
    }
  });

  testWidgets('accent play square uses stock fill and spinner colors', (
    tester,
  ) async {
    final player = _FakePlayer();
    final dragFraction = ValueNotifier<double?>(null);
    addTearDown(dragFraction.dispose);
    final colors = AppColors.fromPerceptualPalette(
      buildPerceptualPalette(0xFFDA5E18, const []),
    );
    final playback = PlayerLayoutPlayback(
      playback: PlaybackState(
        playing: false,
        processingState: AudioProcessingState.loading,
      ),
      position: Duration.zero,
      duration: const Duration(seconds: 200),
      loopMode: LoopMode.off,
      interactive: false,
      dragFraction: dragFraction,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          vibrationEnabledProvider.overrideWith(
            (ref) => VibrationNotifier.seeded(false),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 120,
                height: 64,
                child: PlayerLayoutPlayPause(
                  variant: PlayerElementVariants.playAccentSquare,
                  player: player,
                  playback: playback,
                  colors: colors,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final indicator = tester.widget<CircularProgressIndicator>(
      find.byType(CircularProgressIndicator),
    );
    expect(indicator.color, colors.textPrimary);
    final decoration = tester
        .widgetList<DecoratedBox>(
          find.descendant(
            of: find.byType(PlayerLayoutPlayPause),
            matching: find.byType(DecoratedBox),
          ),
        )
        .map((box) => box.decoration)
        .whereType<BoxDecoration>()
        .singleWhere((decoration) => decoration.color != null);
    expect(decoration.color, colors.elevatedHi);
    expect(decoration.shape, BoxShape.rectangle);
  });

  testWidgets('narrow screen and 200% text do not overflow', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final player = _FakePlayer();
    final queueCtrl = QueueSheetController(vsync: tester);
    addTearDown(queueCtrl.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          vibrationEnabledProvider.overrideWith(
            (ref) => VibrationNotifier.seeded(false),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 320,
              height: 640,
              child: PlayerLayoutCanvas(
                layout: MobilePlayerLayoutTemplates.current(),
                item: _item,
                player: player,
                colors: AppColors.fixed,
                playback: _playback(player),
                queueCtrl: queueCtrl,
                lyricsActive: false,
                onLyricsToggle: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text(_item.title), findsOneWidget);
    expect(find.byType(PlayerLayoutTrack), findsOneWidget);
  });

  testWidgets('play button activates from the keyboard', (tester) async {
    final player = _FakePlayer();
    final playback = _playback(player);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          vibrationEnabledProvider.overrideWith(
            (ref) => VibrationNotifier.seeded(false),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 120,
                height: 64,
                child: PlayerLayoutPlayPause(
                  variant: PlayerElementVariants.playCapsule,
                  player: player,
                  playback: playback,
                  colors: AppColors.fixed,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();

    expect(player.pauses, 1);
  });

  testWidgets('track seeks with arrow keys from the keyboard', (tester) async {
    final player = _FakePlayer();
    final playback = _playback(player);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          vibrationEnabledProvider.overrideWith(
            (ref) => VibrationNotifier.seeded(false),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 320,
              height: 48,
              child: PlayerLayoutTrack(
                item: _item,
                player: player,
                playback: playback,
                colors: AppColors.fixed,
                trackVariant: PlayerElementVariants.trackSplitBar,
                markerVariant: PlayerElementVariants.markerBar,
                markerVisible: true,
                fallbackDuration: _item.duration,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final focus = tester.widget<FocusableActionDetector>(
      find.byKey(const Key('player_layout_track_focus')),
    );
    focus.focusNode!.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();

    expect(player.seeks, [const Duration(seconds: 55)]);
  });

  testWidgets('sync mode exposes ±5 when arrows are hidden', (tester) async {
    final player = _FakePlayer();
    final queueCtrl = QueueSheetController(vsync: tester);
    addTearDown(queueCtrl.dispose);
    final base = MobilePlayerLayoutTemplates.mosaic();
    final layout = base
        .withElement(
          MobilePlayerElementId.previous,
          base[MobilePlayerElementId.previous].copyWith(visible: false),
        )
        .withElement(
          MobilePlayerElementId.next,
          base[MobilePlayerElementId.next].copyWith(visible: false),
        );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          vibrationEnabledProvider.overrideWith(
            (ref) => VibrationNotifier.seeded(false),
          ),
          lyricsSyncModeProvider.overrideWith((ref) => true),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 360,
              height: 720,
              child: PlayerLayoutCanvas(
                layout: layout,
                item: _item,
                player: player,
                colors: AppColors.fixed,
                playback: _playback(player),
                queueCtrl: queueCtrl,
                lyricsActive: false,
                onLyricsToggle: () {},
                syncMode: true,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(const Key('player_layout_sync_row')), findsOneWidget);
    expect(find.byIcon(Icons.replay_5_rounded), findsOneWidget);
    expect(find.byIcon(Icons.forward_5_rounded), findsOneWidget);

    await tester.tap(find.byIcon(Icons.forward_5_rounded));
    await tester.pump();
    expect(player.seeks, [const Duration(seconds: 55)]);
  });

  testWidgets('dragging follows the finger every frame without grid snapping', (
    tester,
  ) async {
    final player = _FakePlayer();
    final queueCtrl = QueueSheetController(vsync: tester);
    addTearDown(queueCtrl.dispose);
    final moves = <(double x, double y)>[];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          vibrationEnabledProvider.overrideWith(
            (ref) => VibrationNotifier.seeded(false),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              height: 900,
              child: PlayerLayoutCanvas(
                layout: MobilePlayerLayoutTemplates.current(),
                item: _item,
                player: player,
                colors: AppColors.fixed,
                playback: _playback(player),
                queueCtrl: queueCtrl,
                lyricsActive: false,
                onLyricsToggle: () {},
                editable: true,
                selectedIds: {MobilePlayerElementId.title},
                onSelect: (_) {},
                onMoveTo: (_, x, y) => moves.add((x, y)),
                onResizeTo: (_, _, _, _) {},
                onDragEnd: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final gesture = await tester.startGesture(
      tester.getCenter(find.text(_item.title)),
    );
    // Первый сдвиг выбирает жест, он не считается перемещением.
    await gesture.moveBy(const Offset(0, 20));
    await tester.pump();
    moves.clear();
    for (var i = 0; i < 12; i++) {
      await gesture.moveBy(const Offset(0, 20));
      await tester.pump();
    }
    await gesture.up();
    await tester.pump();

    expect(moves, hasLength(12));
    for (var i = 1; i < moves.length; i++) {
      expect(
        moves[i].$2 - moves[i - 1].$2,
        closeTo(20, 0.01),
        reason: 'кадр $i должен следовать за пальцем без округления',
      );
    }
  });

  testWidgets('artwork resizes continuously from 120 to about 300 dp', (
    tester,
  ) async {
    final player = _FakePlayer();
    final queueCtrl = QueueSheetController(vsync: tester);
    addTearDown(queueCtrl.dispose);
    final widths = <double>[];
    final base = MobilePlayerLayoutTemplates.current();
    final layout = base.withElement(
      MobilePlayerElementId.artwork,
      base[MobilePlayerElementId.artwork].copyWith(w: 120 / 352),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          vibrationEnabledProvider.overrideWith(
            (ref) => VibrationNotifier.seeded(false),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              height: 900,
              child: PlayerLayoutCanvas(
                layout: layout,
                item: _item,
                player: player,
                colors: AppColors.fixed,
                playback: _playback(player),
                queueCtrl: queueCtrl,
                lyricsActive: false,
                onLyricsToggle: () {},
                editable: true,
                selectedIds: {MobilePlayerElementId.artwork},
                onSelect: (_) {},
                onMoveTo: (_, _, _) {},
                onResizeTo: (_, w, _, _) => widths.add(w * 352),
                onDragEnd: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final handle = find.byKey(const Key('player_layout_resize_handle'));
    final gesture = await tester.startGesture(tester.getCenter(handle));
    await gesture.moveBy(const Offset(10, 10));
    await tester.pump();
    widths.clear();
    for (var i = 0; i < 18; i++) {
      await gesture.moveBy(const Offset(10, 10));
      await tester.pump();
    }
    await gesture.up();
    await tester.pump();

    expect(widths, isNotEmpty);
    expect(widths.last, closeTo(300, 12));
    for (var i = 1; i < widths.length; i++) {
      expect(
        widths[i],
        greaterThan(widths[i - 1]),
        reason: 'ширина должна расти на каждом кадре',
      );
    }
  });

  testWidgets('current layout uses one shared bottom row', (tester) async {
    final player = _FakePlayer();
    final queueCtrl = QueueSheetController(vsync: tester);
    addTearDown(queueCtrl.dispose);
    final layout = MobilePlayerLayoutTemplates.current();

    await tester.pumpWidget(
      _host(
        PlayerLayoutCanvas(
          layout: layout,
          item: _item,
          player: player,
          colors: AppColors.fixed,
          playback: _playback(player),
          queueCtrl: queueCtrl,
          lyricsActive: false,
          onLyricsToggle: () {},
        ),
      ),
    );
    await tester.pump();

    final row = tester.getRect(
      find.byKey(const Key('player_layout_bottom_row')),
    );
    expect(row.left, 24);
    expect(row.top, 560);
    expect(row.width, 240);
    expect(row.height, 64);

    final canonical = canonicalBottomRow(layout, 312)!;
    expect(canonical.includesMore, isTrue);
    final expected = {
      const Key('player_bottom_row_repeat'): (
        canonical.repeat,
        const Size(48, 48),
      ),
      const Key('player_bottom_row_lyrics'): (
        canonical.lyrics,
        const Size(48, 48),
      ),
      const Key('player_bottom_row_queue'): (
        canonical.queue,
        const Size(120, 48),
      ),
      const Key('player_bottom_row_more'): (
        canonical.more!,
        const Size(64, 64),
      ),
    };
    for (final entry in expected.entries) {
      final rect = tester.getRect(find.byKey(entry.key));
      final (frame, size) = entry.value;
      expect(
        rect.left,
        closeTo(24 + frame.left, 0.6),
        reason: '${entry.key} left',
      );
      expect(
        rect.width,
        closeTo(size.width, 0.6),
        reason: '${entry.key} width',
      );
      expect(
        rect.height,
        closeTo(size.height, 0.6),
        reason: '${entry.key} height',
      );
    }
    expect(find.byType(PlayerLayoutRepeatButton), findsNothing);
    expect(find.byType(PlayerLayoutQueueButton), findsNothing);
  });

  testWidgets('a changed row uses separate surfaces like the live player', (
    tester,
  ) async {
    final player = _FakePlayer();
    final queueCtrl = QueueSheetController(vsync: tester);
    addTearDown(queueCtrl.dispose);
    final base = MobilePlayerLayoutTemplates.current();

    Widget host(MobilePlayerLayout layout) => _host(
      PlayerLayoutCanvas(
        layout: layout,
        item: _item,
        player: player,
        colors: AppColors.fixed,
        playback: _playback(player),
        queueCtrl: queueCtrl,
        lyricsActive: false,
        onLyricsToggle: () {},
      ),
    );

    final broken = base.withElement(
      MobilePlayerElementId.queue,
      base[MobilePlayerElementId.queue].copyWith(w: 0.30),
    );
    await tester.pumpWidget(host(broken));
    await tester.pump();
    expect(find.byKey(const Key('player_layout_bottom_row')), findsNothing);
    expect(find.byType(PlayerLayoutRepeatButton), findsOneWidget);
    expect(find.byType(PlayerLayoutLyricsButton), findsOneWidget);
    expect(find.byType(PlayerLayoutQueueButton), findsOneWidget);

    // Перемещение тройки сохраняет общую подложку; more остаётся
    // самостоятельным и рисуется отдельно.
    var moved = base;
    for (final id in [
      MobilePlayerElementId.repeat,
      MobilePlayerElementId.lyrics,
      MobilePlayerElementId.queue,
    ]) {
      moved = moved.withElement(id, moved[id].copyWith(y: moved[id].y + 8));
    }
    await tester.pumpWidget(host(moved));
    await tester.pump();
    final row = find.byKey(const Key('player_layout_bottom_row'));
    expect(row, findsOneWidget);
    expect(tester.getRect(row).top, 568);
    expect(tester.getRect(row).width, 240);
    expect(find.byKey(const Key('player_bottom_row_more')), findsOneWidget);

    final hidden = base.withElement(
      MobilePlayerElementId.lyrics,
      base[MobilePlayerElementId.lyrics].copyWith(visible: false),
    );
    await tester.pumpWidget(host(hidden));
    await tester.pump();
    expect(find.byKey(const Key('player_layout_bottom_row')), findsNothing);
    expect(find.byType(PlayerLayoutQueueButton), findsOneWidget);
  });

  testWidgets('lyrics occupies the artwork slot and keeps every other frame', (
    tester,
  ) async {
    final player = _FakePlayer();
    final queueCtrl = QueueSheetController(vsync: tester);
    addTearDown(queueCtrl.dispose);
    final base = MobilePlayerLayoutTemplates.current();
    const elementKeys = [
      MobilePlayerElementId.title,
      MobilePlayerElementId.artist,
      MobilePlayerElementId.previous,
      MobilePlayerElementId.playPause,
      MobilePlayerElementId.next,
      MobilePlayerElementId.track,
      MobilePlayerElementId.elapsed,
      MobilePlayerElementId.remaining,
    ];

    for (final side in [120.0, 300.0]) {
      final layout = base.withElement(
        MobilePlayerElementId.artwork,
        base[MobilePlayerElementId.artwork].copyWith(w: side / 312),
      );
      Widget build({required double fraction, required Widget? lyrics}) {
        return _host(
          PlayerLayoutCanvas(
            layout: layout,
            item: _item,
            player: player,
            colors: AppColors.fixed,
            playback: _playback(player),
            queueCtrl: queueCtrl,
            lyricsActive: fraction > 0,
            onLyricsToggle: () {},
            lyricsChild: lyrics,
            lyricsFraction: fraction,
          ),
        );
      }

      await tester.pumpWidget(build(fraction: 0, lyrics: null));
      await tester.pump();
      final artwork = tester.getRect(
        find.byKey(const ValueKey('player_layout_element_artwork')),
      );
      expect(artwork.width, closeTo(side, 0.6));
      final before = {
        for (final id in elementKeys)
          id: tester.getRect(
            find.byKey(ValueKey('player_layout_element_${id.id}')),
          ),
      };

      // Полукадр и полный кадр: поле текста занимает ровно слот обложки,
      // соседние элементы не переезжают ни на пиксель.
      for (final fraction in [0.5, 1.0]) {
        await tester.pumpWidget(
          build(
            fraction: fraction,
            lyrics: Container(key: const Key('fake_lyrics')),
          ),
        );
        await tester.pump();
        expect(
          tester.getRect(find.byKey(const Key('fake_lyrics'))),
          artwork,
          reason: 'слот текста должен совпасть с обложкой ${side}dp',
        );
        for (final id in elementKeys) {
          expect(
            tester.getRect(
              find.byKey(ValueKey('player_layout_element_${id.id}')),
            ),
            before[id],
            reason: '${id.id} не должен двигаться (${side}dp, $fraction)',
          );
        }
      }
    }
  });

  testWidgets(
    'hidden artwork gives lyrics a temporary area and restores scroll',
    (tester) async {
      final player = _FakePlayer();
      final queueCtrl = QueueSheetController(vsync: tester);
      addTearDown(queueCtrl.dispose);
      final base = MobilePlayerLayoutTemplates.current();
      final layout = base.withElement(
        MobilePlayerElementId.artwork,
        base[MobilePlayerElementId.artwork].copyWith(visible: false),
      );

      Widget host({required double fraction, required Widget? lyrics}) {
        return ProviderScope(
          overrides: [
            vibrationEnabledProvider.overrideWith(
              (ref) => VibrationNotifier.seeded(false),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 360,
                height: 250,
                child: PlayerLayoutCanvas(
                  layout: layout,
                  item: _item,
                  player: player,
                  colors: AppColors.fixed,
                  playback: _playback(player),
                  queueCtrl: queueCtrl,
                  lyricsActive: fraction > 0,
                  onLyricsToggle: () {},
                  lyricsChild: lyrics,
                  lyricsFraction: fraction,
                ),
              ),
            ),
          ),
        );
      }

      await tester.pumpWidget(host(fraction: 0, lyrics: null));
      await tester.pump();
      final scroll = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      scroll.jumpTo(20);
      await tester.pump();

      await tester.pumpWidget(
        host(fraction: 1, lyrics: Container(key: const Key('fake_lyrics'))),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        find.byKey(const ValueKey('player_layout_hidden_lyrics')),
        findsOneWidget,
      );
      expect(scroll.pixels, greaterThan(100));
      final tempTop = tester
          .getTopLeft(find.byKey(const ValueKey('player_layout_hidden_lyrics')))
          .dy;
      final lastBottom = tester
          .getBottomLeft(find.byKey(const Key('player_layout_bottom_row')))
          .dy;
      expect(tempTop, greaterThan(lastBottom));
      expect(tempTop - lastBottom, lessThan(24));

      await tester.pumpWidget(host(fraction: 0, lyrics: null));
      await tester.pump();
      await tester.pump();
      expect(
        find.byKey(const ValueKey('player_layout_hidden_lyrics')),
        findsNothing,
      );
      expect(scroll.pixels, closeTo(20, 0.6));
    },
  );

  testWidgets('guides are visible only while moving or resizing', (
    tester,
  ) async {
    final player = _FakePlayer();
    final queueCtrl = QueueSheetController(vsync: tester);
    addTearDown(queueCtrl.dispose);

    await tester.pumpWidget(
      _host(
        PlayerLayoutCanvas(
          layout: MobilePlayerLayoutTemplates.current(),
          item: _item,
          player: player,
          colors: AppColors.fixed,
          playback: _playback(player),
          queueCtrl: queueCtrl,
          lyricsActive: false,
          onLyricsToggle: () {},
          editable: true,
          selectedIds: {MobilePlayerElementId.artwork},
          onSelect: (_) {},
          onMoveTo: (_, _, _) {},
          onResizeTo: (_, _, _, _) {},
          onDragEnd: () {},
        ),
      ),
    );
    await tester.pump();

    Opacity guides() => tester.widget<Opacity>(
      find
          .ancestor(
            of: find.byKey(const Key('player_layout_guides')),
            matching: find.byType(Opacity),
          )
          .first,
    );
    expect(guides().opacity, 0);

    await tester.tap(
      find.byKey(const ValueKey('player_layout_element_artwork')),
    );
    await tester.pump();
    expect(
      guides().opacity,
      0,
      reason: 'выбор без движения не показывает линии',
    );

    final art = tester.getCenter(
      find.byKey(const ValueKey('player_layout_element_artwork')),
    );
    final drag = await tester.startGesture(art);
    await drag.moveBy(const Offset(12, 18));
    await tester.pump();
    expect(guides().opacity, 1);

    await drag.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(guides().opacity, 0, reason: 'после отпускания линии исчезают');

    final handle = find.byKey(const Key('player_layout_resize_handle'));
    final resize = await tester.startGesture(tester.getCenter(handle));
    await resize.moveBy(const Offset(10, 10));
    await tester.pump();
    expect(guides().opacity, 1);
    await resize.cancel();
    await tester.pump();
    expect(guides().opacity, 0, reason: 'отмена жеста тоже убирает линии');
  });

  testWidgets('lyrics close appears only when the lyrics button is hidden', (
    tester,
  ) async {
    final player = _FakePlayer();
    final queueCtrl = QueueSheetController(vsync: tester);
    addTearDown(queueCtrl.dispose);
    var toggles = 0;

    Widget host(MobilePlayerLayout layout) {
      return _host(
        PlayerLayoutCanvas(
          layout: layout,
          item: _item,
          player: player,
          colors: AppColors.fixed,
          playback: _playback(player),
          queueCtrl: queueCtrl,
          lyricsActive: true,
          onLyricsToggle: () => toggles++,
          lyricsChild: Container(key: const Key('fake_lyrics')),
          lyricsFraction: 1,
        ),
      );
    }

    await tester.pumpWidget(host(MobilePlayerLayoutTemplates.current()));
    await tester.pump();
    expect(find.byKey(const Key('player_layout_lyrics_close')), findsNothing);

    final vertical = MobilePlayerLayoutTemplates.vertical();
    await tester.pumpWidget(host(vertical));
    await tester.pump();
    final close = find.byKey(const Key('player_layout_lyrics_close'));
    expect(close, findsOneWidget);
    expect(vertical[MobilePlayerElementId.lyrics].visible, isFalse);
    await tester.tap(close);
    await tester.pump();
    expect(toggles, 1);
  });

  testWidgets(
    'transport row expands on press in a custom scene, for every preset',
    (tester) async {
      // Раскрытие транспортной строки жило только в `PlayerControls`, поэтому
      // любая пользовательская раскладка (и lyrics-сцена) теряла анимацию.
      // Теперь ряд анимируется самим холстом через `PlayerTransportPress`.
      final player = _FakePlayer();
      final playback = _playback(player);
      addTearDown(playback.dragFraction.dispose);
      final queueCtrl = QueueSheetController(vsync: tester);
      addTearDown(queueCtrl.dispose);

      MobilePlayerLayout scene({
        required bool lyrics,
        required int preset,
      }) {
        final zones = PlayerZoneState.defaults(
          lyrics: lyrics,
        ).withPreset(PlayerZone.controls, preset);
        return PlayerZoneComposer.compose(
          zones,
          const PlayerZoneMetrics(
            contentWidth: 312,
            availableHeight: 720,
            dataHeight: 0,
          ),
          lyrics: lyrics,
        ).layout;
      }

      Future<void> expectPressExpands({
        required bool lyrics,
        required int preset,
      }) async {
        await tester.pumpWidget(
          _host(
            PlayerLayoutCanvas(
              layout: scene(lyrics: lyrics, preset: preset),
              item: _item,
              player: player,
              colors: AppColors.fixed,
              playback: playback,
              queueCtrl: queueCtrl,
              lyricsActive: lyrics,
              onLyricsToggle: () {},
            ),
          ),
        );
        await tester.pump();

        final playKey = find.byKey(
          const ValueKey('player_layout_element_play_pause'),
        );
        final prevKey = find.byKey(
          const ValueKey('player_layout_element_previous'),
        );
        final nextKey = find.byKey(
          const ValueKey('player_layout_element_next'),
        );
        final basePlay = tester.getRect(playKey).width;
        final basePrev = tester.getRect(prevKey).width;
        final baseNext = tester.getRect(nextKey).width;

        final gesture = await tester.startGesture(tester.getCenter(playKey));
        // Первый кадр запускает тикер, второй — доводит нажатие до конца.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(
          tester.getRect(playKey).width,
          greaterThan(basePlay + 20),
          reason: 'play expands (lyrics: $lyrics, preset: $preset)',
        );
        expect(
          tester.getRect(prevKey).width,
          lessThan(basePrev - 8),
          reason: 'previous gives room (lyrics: $lyrics, preset: $preset)',
        );
        expect(
          tester.getRect(nextKey).width,
          lessThan(baseNext - 8),
          reason: 'next gives room (lyrics: $lyrics, preset: $preset)',
        );

        await gesture.up();
        await tester.pumpAndSettle();
        expect(
          tester.getRect(playKey).width,
          closeTo(basePlay, 1),
          reason: 'play returns (lyrics: $lyrics, preset: $preset)',
        );
        expect(
          tester.getRect(prevKey).width,
          closeTo(basePrev, 1),
          reason: 'previous returns (lyrics: $lyrics, preset: $preset)',
        );
      }

      for (final lyrics in [false, true]) {
        for (final preset in [0, 1, 2]) {
          await expectPressExpands(lyrics: lyrics, preset: preset);
        }
      }
    },
  );

  testWidgets(
    'custom composition stays pinned to the bottom when the viewport grows',
    (tester) async {
      // Режим системной навигации меняет высоту безопасной области: с
      // панелью из трёх кнопок она на 48 dp меньше, чем с жестами. Нижний
      // ряд не должен «всплывать» вверх и оставлять пустую полосу снизу.
      final player = _FakePlayer();
      final queueCtrl = QueueSheetController(vsync: tester);
      addTearDown(queueCtrl.dispose);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.binding.setSurfaceSize(const Size(360, 800));
      final more = find.byKey(const ValueKey('player_layout_element_more'));

      for (final height in [692.0, 740.0]) {
        await tester.pumpWidget(
          _host(
            PlayerLayoutCanvas(
              layout: MobilePlayerLayoutTemplates.vertical(),
              item: _item,
              player: player,
              colors: AppColors.fixed,
              playback: _playback(player),
              queueCtrl: queueCtrl,
              lyricsActive: false,
              onLyricsToggle: () {},
            ),
            height: height,
          ),
        );
        await tester.pump();

        final viewport = tester.getRect(find.byType(PlayerLayoutCanvas));
        expect(viewport.height, height);
        expect(
          tester.getRect(more).bottom,
          closeTo(viewport.bottom, 0.5),
          reason: 'viewport $height',
        );
      }
    },
  );
}
