import 'dart:async';
import 'dart:ui' show SemanticsAction, Tristate;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show SystemChannels;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart' show LoopMode;

import 'package:player/core/lyrics/lyrics_providers.dart';
import 'package:player/core/lyrics/lyrics_query.dart';
import 'package:player/core/lyrics/lyrics_service.dart';
import 'package:player/core/mobile_player/player_layout.dart';
import 'package:player/core/mobile_player/player_layout_library.dart';
import 'package:player/core/mobile_player/player_zone_layout.dart';
import 'package:player/core/player_service_interface.dart';
import 'package:player/core/providers.dart';
import 'package:player/core/providers/mobile_player_layout_provider.dart';
import 'package:player/core/repositories/history_repository.dart';
import 'package:player/l10n/app_localizations.dart';
import 'package:player/models/track.dart';
import 'package:player/ui/pages/player/layout/editor/player_editor_pill.dart';
import 'package:player/ui/pages/player/layout/mobile_player_editor_page.dart';
import 'package:player/ui/pages/player/layout/player_layout_canvas.dart';
import 'package:player/ui/pages/player/player_lyrics_panel.dart';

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

  _FakePlayer() {
    _media.add(_item);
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
  Future<void> seek(Duration position) async {}

  @override
  Future<void> cycleLoopMode() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _EmptyLyricsService extends LyricsService {
  @override
  Future<LyricsFetchResult> fetch(LyricsQuery query) async =>
      const LyricsFetchResult.notFound();
}

class _RecordingNotifier extends MobilePlayerLayoutNotifier {
  _RecordingNotifier(MobilePlayerLayout initial) : super(initialState: initial);

  MobilePlayerLayout? savedNormal;
  MobilePlayerLayout? savedLyrics;
  int writes = 0;
  bool failNext = false;
  final List<String> activations = [];
  String? lastConfigId;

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
    writes++;
    savedNormal = layout;
    savedLyrics = lyricsLayout;
    final target = state.byId(configId);
    final id = target == null || target.isInitial
        ? 'cfg-test-$writes'
        : configId;
    final updated = MobilePlayerLayoutConfig(
      id: id,
      name: target?.name ?? '',
      layout: layout,
      lyricsLayout: lyricsLayout,
    );
    final exists = state.byId(id) != null;
    state = state.copyWith(
      configs: exists
          ? [
              for (final config in state.configs)
                config.id == id ? updated : config,
            ]
          : [...state.configs, updated],
      activeId: id,
    );
    lastConfigId = id;
  }

  @override
  Future<String> saveAsNew(
    String name,
    MobilePlayerLayout layout, {
    bool activate = false,
    MobilePlayerLayout? lyricsLayout,
  }) async {
    writes++;
    final id = 'cfg-new-$writes';
    savedNormal = layout;
    savedLyrics = lyricsLayout;
    final config = MobilePlayerLayoutConfig(
      id: id,
      name: name.trim(),
      layout: layout,
      lyricsLayout: lyricsLayout,
    );
    state = state.copyWith(
      configs: [...state.configs, config],
      activeId: activate ? id : state.activeId,
    );
    lastConfigId = id;
    return id;
  }

  void setNotice(MobilePlayerLayoutNotice notice, {String? name}) {
    state = state.copyWith(notice: notice, noticeName: name);
  }

  @override
  Future<void> activateConfig(String id) async {
    if (state.byId(id) == null || state.activeId == id) return;
    activations.add(id);
    state = state.copyWith(activeId: id);
  }

  @override
  Future<void> renameConfig(String id, String name) async {
    state = state.copyWith(
      configs: [
        for (final config in state.configs)
          config.id == id ? config.copyWith(name: name.trim()) : config,
      ],
    );
  }

  @override
  Future<void> deleteConfig(String id) async {
    state = state.copyWith(
      configs: state.configs.where((config) => config.id != id).toList(),
      activeId: state.activeId == id
          ? MobilePlayerLayoutConfig.initialId
          : state.activeId,
    );
  }

  void addConfig(MobilePlayerLayoutConfig config) {
    state = state.copyWith(configs: [...state.configs, config]);
  }

  void activateInitial() {
    state = state.copyWith(activeId: MobilePlayerLayoutConfig.initialId);
  }
}

class _FakePillStore implements PlayerEditorPillStore {
  PlayerEditorPillPosition? stored;
  int saves = 0;

  @override
  Future<PlayerEditorPillPosition?> load() async => stored;

  @override
  Future<void> save(PlayerEditorPillPosition position) async {
    stored = position;
    saves++;
  }
}

class _Launcher extends StatelessWidget {
  const _Launcher({required this.page});

  final Widget page;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: TextButton(
          key: const Key('open_editor'),
          onPressed: () => Navigator.of(
            context,
          ).push(MaterialPageRoute<void>(builder: (_) => page)),
          child: const Text('open'),
        ),
      ),
    );
  }
}

Widget _host({
  required _RecordingNotifier notifier,
  required _FakePlayer player,
  required _FakePillStore pillStore,
}) {
  return ProviderScope(
    overrides: [
      playerServiceProvider.overrideWithValue(player),
      lyricsServiceProvider.overrideWithValue(_EmptyLyricsService()),
      lyricsOverridesProvider.overrideWithValue(const NoopLyricsOverrides()),
      mobilePlayerLayoutProvider.overrideWith((ref) => notifier),
      playerEditorPillStoreProvider.overrideWithValue(pillStore),
      vibrationEnabledProvider.overrideWith(
        (ref) => VibrationNotifier.seeded(true),
      ),
      listenHistoryProvider.overrideWith(
        (ref) => Stream<List<HistoryEntry>>.value(const []),
      ),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: _Launcher(
        page: MobilePlayerEditorPage(
          initialLayout: notifier.state.layout,
          previewItem: _item,
        ),
      ),
    ),
  );
}

class _Harness {
  _Harness({MobilePlayerLayout? initial, _FakePillStore? pillStore})
    : notifier = _RecordingNotifier(
        initial ?? MobilePlayerLayoutTemplates.current(),
      ),
      player = _FakePlayer(),
      pillStore = pillStore ?? _FakePillStore();

  final _RecordingNotifier notifier;
  final _FakePlayer player;
  final _FakePillStore pillStore;
}

Future<void> _openEditor(
  WidgetTester tester,
  _Harness harness, {
  Size size = const Size(360, 780),
  FakeViewPadding padding = FakeViewPadding.zero,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.view.padding = padding;
  tester.view.viewPadding = padding;
  addTearDown(tester.view.reset);
  // Сбрасываем прошлое дерево: иначе Navigator сохранит открытый редактор
  // между итерациями одного теста.
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpWidget(
    _host(
      notifier: harness.notifier,
      player: harness.player,
      pillStore: harness.pillStore,
    ),
  );
  await tester.tap(find.byKey(const Key('open_editor')));
  await tester.pumpAndSettle();
}

Finder _zone(PlayerZone zone) =>
    find.byKey(Key('player_editor_zone_${zone.id}'));

double _zoneTop(WidgetTester tester, PlayerZone zone) =>
    tester.getRect(_zone(zone)).top;

Future<void> _swipePreset(WidgetTester tester, PlayerZone zone) async {
  await tester.drag(_zone(zone), const Offset(-50, 0));
  await tester.pumpAndSettle();
}

Future<void> _enterResizeMode(WidgetTester tester, PlayerZone zone) async {
  // 1-й тап выбирает зону и сразу показывает рамку, точки и уголок размера.
  await tester.tap(_zone(zone));
  await tester.pumpAndSettle();
}

Future<void> _openFocusOverlay(WidgetTester tester, PlayerZone zone) async {
  // 1-й тап выбирает зону, 2-й тап открывает фокус-оверлей.
  await tester.tap(_zone(zone));
  await tester.pumpAndSettle();
  await tester.tap(_zone(zone));
  await tester.pumpAndSettle();
}

Future<void> _swipeFocusElement(
  WidgetTester tester,
  MobilePlayerElementId id, {
  int times = 1,
  bool left = true,
}) async {
  final finder = find.byKey(Key('player_editor_focus_el_${id.id}'));
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  for (var i = 0; i < times; i++) {
    await tester.drag(finder, Offset(left ? -60 : 60, 0));
    await tester.pumpAndSettle();
  }
}

Future<void> _tapFocusOption(WidgetTester tester, String key) async {
  final finder = find.byKey(Key(key));
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('scene geometry uses equal zone gaps', (tester) async {
    final harness = _Harness();
    await _openEditor(tester, harness);

    final artwork = tester.getRect(_zone(PlayerZone.artwork));
    final data = tester.getRect(_zone(PlayerZone.data));
    final controls = tester.getRect(_zone(PlayerZone.controls));
    final slider = tester.getRect(_zone(PlayerZone.slider));
    final bottom = tester.getRect(_zone(PlayerZone.bottom));

    // Колонка и внешние отступы как `PlayerContent.contentInsets`:
    // 24 по бокам, 28 снизу от SafeArea.
    expect(artwork.left, closeTo(24, 0.5));
    expect(artwork.width, closeTo(312, 0.5));
    expect(bottom.bottom, closeTo(780 - 28, 0.5));
    // Рамки зон включают половины зазора 24 и поэтому соприкасаются: поля
    // вокруг содержимого выглядят одинаково у всех зон, а не 24 над зоной и
    // 0 под ней.
    expect(data.top, closeTo(artwork.bottom, 0.5));
    expect(controls.top, closeTo(data.bottom, 0.5));
    expect(slider.top, closeTo(controls.bottom, 0.5));
    expect(bottom.top, closeTo(slider.bottom, 0.5));

    // Холст рисует тот же ряд 5/56/10/170/10/56/5, что PlayerControls.
    Rect element(String id) =>
        tester.getRect(find.byKey(ValueKey('player_layout_element_$id')));
    final previous = element('previous');
    final play = element('play_pause');
    final next = element('next');
    expect(play.height, closeTo(64, 0.5));
    expect(previous.top, closeTo(controls.top + 12, 0.5));
    expect(previous.width, closeTo(56, 0.5));
    expect(previous.left, closeTo(24 + 5, 0.5));
    expect(play.left, closeTo(24 + 71, 0.5));
    expect(play.width, closeTo(170, 0.5));
    expect(next.left, closeTo(24 + 251, 0.5));
    expect(next.width, closeTo(56, 0.5));

    // Расширились только рамки: контентный прямоугольник — рамка без половин
    // зазоров (12 сверху, кроме первой зоны, и 12 снизу, кроме последней),
    // поэтому между содержимым соседних зон остаются те же 24 dp.
    Rect content(Rect frame, {bool first = false, bool last = false}) =>
        Rect.fromLTRB(
          frame.left,
          first ? frame.top : frame.top + 12,
          frame.right,
          last ? frame.bottom : frame.bottom - 12,
        );
    final artworkContent = content(artwork, first: true);
    final dataContent = content(data);
    final controlsContent = content(controls);
    final sliderContent = content(slider);
    final bottomContent = content(bottom, last: true);

    expect(artworkContent.height, closeTo(312, 0.5));
    expect(artworkContent.width, closeTo(312, 0.5));
    expect(dataContent.top, closeTo(artworkContent.bottom + 24, 0.5));
    expect(controlsContent.top, closeTo(dataContent.bottom + 24, 0.5));
    expect(sliderContent.top, closeTo(controlsContent.bottom + 24, 0.5));
    expect(bottomContent.top, closeTo(sliderContent.bottom + 24, 0.5));
    expect(controlsContent.height, closeTo(64, 0.5));
    expect(bottomContent.height, closeTo(64, 0.5));

    // Содержимое зон стоит там же, где стояло до расширения рамок.
    expect(element('artwork').top, closeTo(artworkContent.top, 0.5));
    expect(element('artwork').bottom, closeTo(artworkContent.bottom, 0.5));
    expect(element('title').top, closeTo(dataContent.top, 0.5));
    expect(play.top, closeTo(controlsContent.top, 0.5));
    final row = tester.getRect(
      find.byKey(const Key('player_layout_bottom_row')),
    );
    expect(row.top, closeTo(bottomContent.top, 0.5));
    expect(row.height, closeTo(64, 0.5));
    expect(row.width, closeTo(240, 0.5));
    expect(row.left, closeTo(24, 0.5));

    // Первая рамка не расширена сверху, последняя — снизу.
    expect(artwork.height - artworkContent.height, closeTo(12, 0.5));
    expect(bottom.height - bottomContent.height, closeTo(12, 0.5));
    expect(controls.height - controlsContent.height, closeTo(24, 0.5));
  });

  testWidgets('first tap selects zone, second tap opens focused editor, backdrop closes it', (
    tester,
  ) async {
    final harness = _Harness();
    await _openEditor(tester, harness);

    expect(
      find.byKey(const Key('player_editor_focus_overlay')),
      findsNothing,
    );
    expect(
      find.byKey(const Key('player_editor_selection_frame')),
      findsNothing,
    );

    // 1-й тап: выбор зоны, без открытия меню.
    await tester.tap(_zone(PlayerZone.artwork));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('player_editor_selection_frame')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('player_editor_focus_overlay')),
      findsNothing,
    );

    // 2-й тап: открытие фокус-оверлея.
    await tester.tap(_zone(PlayerZone.artwork));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('player_editor_focus_overlay')),
      findsOneWidget,
    );

    // Тап по размытому фону закрывает фокус-оверлей, не закрывая редактор.
    await tester.tapAt(const Offset(4, 20));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('player_editor_focus_overlay')),
      findsNothing,
    );
    expect(find.byKey(const Key('player_editor_back')), findsOneWidget);

    // В режиме выбора тап по пустому месту снимает рамку.
    await _enterResizeMode(tester, PlayerZone.artwork);
    expect(
      find.byKey(const Key('player_editor_selection_frame')),
      findsOneWidget,
    );
    await tester.tapAt(const Offset(4, 500));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('player_editor_selection_frame')),
      findsNothing,
    );
  });

  testWidgets('long-press drag reorders zones and invalid drop reverts', (
    tester,
  ) async {
    final harness = _Harness();
    await _openEditor(tester, harness);

    final startTop = _zoneTop(tester, PlayerZone.artwork);

    final gesture = await tester.startGesture(
      tester.getCenter(_zone(PlayerZone.artwork)),
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await gesture.moveBy(const Offset(0, 400));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    expect(_zoneTop(tester, PlayerZone.artwork), greaterThan(startTop + 100));

    final movedTop = _zoneTop(tester, PlayerZone.artwork);
    final invalid = await tester.startGesture(
      tester.getCenter(_zone(PlayerZone.artwork)),
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    // Уводим зону влево за границу контента: порядок успевает измениться,
    // но бросок невалиден и должен вернуть прежний.
    await invalid.moveBy(const Offset(-180, 210));
    await tester.pump();
    await invalid.up();
    await tester.pumpAndSettle();

    expect(_zoneTop(tester, PlayerZone.artwork), closeTo(movedTop, 1));
  });

  testWidgets('a lifted zone shows its content, not an abstract label', (
    tester,
  ) async {
    final harness = _Harness();
    await _openEditor(tester, harness);

    final before = tester.getRect(_zone(PlayerZone.artwork));
    final gesture = await tester.startGesture(
      tester.getCenter(_zone(PlayerZone.artwork)),
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await gesture.moveBy(const Offset(0, 60));
    await tester.pump();

    final lifted = find.byKey(const Key('player_editor_lifted_zone'));
    expect(lifted, findsOneWidget);
    expect(
      find.descendant(of: lifted, matching: find.byType(PlayerLayoutCanvas)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: lifted, matching: find.text('Artwork')),
      findsNothing,
    );
    final content = tester.getRect(
      find.descendant(
        of: lifted,
        matching: find.byKey(const ValueKey('player_layout_element_artwork')),
      ),
    );
    // Содержимое едет вместе с зоной, а не остаётся на месте.
    expect(content.left, closeTo(before.left, 8));
    expect(content.top, closeTo(before.top + 60, 8));

    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('lifted zone has no shadow and the frame stays visible', (
    tester,
  ) async {
    final harness = _Harness();
    await _openEditor(tester, harness);

    final gesture = await tester.startGesture(
      tester.getCenter(_zone(PlayerZone.artwork)),
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await gesture.moveBy(const Offset(0, 120));
    await tester.pump();

    final lifted = find.byKey(const Key('player_editor_lifted_zone'));
    expect(lifted, findsOneWidget);
    // Поднятая копия больше не бросает тень: зона читается по контенту и
    // рамке, а не по чёрному пятну вокруг.
    bool hasShadow(Widget widget) =>
        widget is DecoratedBox &&
        widget.decoration is BoxDecoration &&
        (((widget.decoration as BoxDecoration).boxShadow?.isNotEmpty) ??
            false);
    expect(
      find.ancestor(
        of: lifted,
        matching: find.byWidgetPredicate(hasShadow),
      ),
      findsNothing,
    );
    // Рамка выделения видна и во время переноса — вокруг целевой позиции.
    expect(
      find.byKey(const Key('player_editor_selection_frame')),
      findsOneWidget,
    );
    // Крестик на время переноса скрыт.
    expect(find.byKey(const Key('player_editor_zone_delete')), findsNothing);

    await gesture.up();
    await tester.pumpAndSettle();

    // После отпускания крестик возвращается.
    expect(find.byKey(const Key('player_editor_zone_delete')), findsOneWidget);
  });

  testWidgets('selection frame follows the dragged zone, then locks to it', (
    tester,
  ) async {
    final harness = _Harness();
    await _openEditor(tester, harness);

    final zoneStart = tester.getRect(_zone(PlayerZone.artwork));
    final gesture = await tester.startGesture(
      tester.getCenter(_zone(PlayerZone.artwork)),
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await gesture.moveBy(const Offset(0, 200));
    await tester.pump();

    Rect frame() => tester.getRect(
      find.byKey(const Key('player_editor_selection_frame')),
    );
    // Рамка с грипом и индикатором едет за пальцем, а не стоит в целевом
    // слоте, куда композер уже переставил зону при смене порядка.
    expect(frame().top, closeTo(zoneStart.top + 200, 0.5));
    expect(frame().left, closeTo(zoneStart.left, 0.5));
    expect(frame().size, zoneStart.size);
    expect(find.byKey(const Key('player_editor_zone_corner')), findsOneWidget);
    // Крестик на время переноса скрыт и рамку не сопровождает.
    expect(find.byKey(const Key('player_editor_zone_delete')), findsNothing);

    await gesture.moveBy(const Offset(0, -120));
    await tester.pump();
    expect(frame().top, closeTo(zoneStart.top + 80, 0.5));
    expect(frame().size, zoneStart.size);

    await gesture.up();
    await tester.pumpAndSettle();

    // После броска рамка снова считается композером и стоит на зоне.
    final dropped = frame();
    final zone = tester.getRect(_zone(PlayerZone.artwork));
    expect(dropped.left, closeTo(zone.left, 0.5));
    expect(dropped.top, closeTo(zone.top, 0.5));
    expect(dropped.width, closeTo(zone.width, 0.5));
    expect(dropped.height, closeTo(zone.height, 0.5));
  });

  testWidgets('preset dots never leave the capsule during the animation', (
    tester,
  ) async {
    final harness = _Harness();
    await _openEditor(tester, harness);

    await _enterResizeMode(tester, PlayerZone.artwork);
    await tester.pumpAndSettle();

    final capsule = tester.getRect(
      find.byKey(const Key('player_editor_preset_indicator')),
    );
    expect(capsule.width, 60);
    // Шаг между точками увеличен вместе с капсулой: центры соседних точек
    // разнесены на 12 dp вместо прежних 8.
    Rect dot(int index) => tester.getRect(
      find.byKey(ValueKey('player_editor_preset_dot_$index')),
    );
    expect(dot(1).center.dx - dot(0).center.dx, closeTo(12, 0.5));
    expect(dot(2).center.dx - dot(1).center.dx, closeTo(12, 0.5));

    void expectDotsInside(String moment) {
      for (var i = 0; i < PlayerZoneComposer.presetCountFor(PlayerZone.artwork, lyrics: false); i++) {
        final dot = tester.getRect(
          find.byKey(ValueKey('player_editor_preset_dot_$i')),
        );
        expect(
          dot.left,
          greaterThanOrEqualTo(capsule.left - 0.5),
          reason: 'dot $i ($moment) leaves the capsule on the left',
        );
        expect(
          dot.right,
          lessThanOrEqualTo(capsule.right + 0.5),
          reason: 'dot $i ($moment) leaves the capsule on the right',
        );
        expect(
          dot.top,
          greaterThanOrEqualTo(capsule.top - 0.5),
          reason: 'dot $i ($moment) leaves the capsule on the top',
        );
        expect(
          dot.bottom,
          lessThanOrEqualTo(capsule.bottom + 0.5),
          reason: 'dot $i ($moment) leaves the capsule on the bottom',
        );
      }
    }

    expectDotsInside('start');

    // Свайп переключает пресет и запускает 220 мс перекатывание: точки
    // сдвигаются, но капсулу не покидают — иначе `ClipRRect` оставлял от
    // крайней белый обрывок.
    await tester.drag(_zone(PlayerZone.artwork), const Offset(-50, 0));
    await tester.pump();
    expectDotsInside('start of animation');
    await tester.pump(const Duration(milliseconds: 90));
    expectDotsInside('middle of animation');
    await tester.pump(const Duration(milliseconds: 90));
    expectDotsInside('end of animation');
    await tester.pumpAndSettle();
    expectDotsInside('settled');
  });

  testWidgets('extended zone frames cover the scene without overlaps', (
    tester,
  ) async {
    final harness = _Harness();
    await _openEditor(tester, harness);

    final frames = [
      for (final zone in PlayerZoneState.normalOrder) tester.getRect(_zone(zone)),
    ]..sort((a, b) => a.top.compareTo(b.top));

    // Рамки соприкасаются: зазор 24 разделён пополам между соседями.
    for (var i = 0; i < frames.length - 1; i++) {
      expect(frames[i + 1].top, closeTo(frames[i].bottom, 0.5));
    }
    // Рамки не выходят за сцену: самая верхняя начинается не выше вставки,
    // нижняя кончается на её нижней границе. Между рамками нет дыр.
    expect(
      frames.first.top,
      greaterThanOrEqualTo(PlayerZoneComposer.sceneTopInset - 0.5),
    );
    expect(
      frames.last.bottom,
      closeTo(780 - PlayerZoneComposer.sceneBottomInset, 0.5),
    );
  });

  testWidgets('neighbouring zones reflow with animation during a drag', (
    tester,
  ) async {
    final harness = _Harness();
    await _openEditor(tester, harness);

    bool animated() => tester
        .widgetList<AnimatedPositioned>(
          find.descendant(
            of: find.byType(PlayerLayoutCanvas).first,
            matching: find.byType(AnimatedPositioned),
          ),
        )
        .any((widget) => widget.duration == const Duration(milliseconds: 180));

    expect(animated(), isFalse);

    final gesture = await tester.startGesture(
      tester.getCenter(_zone(PlayerZone.artwork)),
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await gesture.moveBy(const Offset(0, 400));
    await tester.pump();

    expect(animated(), isTrue);

    await gesture.up();
    await tester.pumpAndSettle();
    expect(animated(), isFalse);
  });

  testWidgets('done keeps a deleted zone out of the saved scene', (
    tester,
  ) async {
    final harness = _Harness();
    await _openEditor(tester, harness);

    await _enterResizeMode(tester, PlayerZone.artwork);
    await tester.tap(find.byKey(const Key('player_editor_zone_delete')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('player_editor_done')));
    await tester.pumpAndSettle();

    expect(harness.notifier.writes, 1);
    expect(
      harness.notifier.savedNormal!.zones!.order,
      isNot(contains(PlayerZone.artwork)),
    );
    expect(
      harness.notifier.savedNormal![MobilePlayerElementId.artwork].visible,
      isFalse,
    );
  });

  testWidgets(
    'swipe cycles the zone preset and done writes the changed scene',
    (tester) async {
      final harness = _Harness();
      await _openEditor(tester, harness);

      expect(find.byKey(const Key('player_editor_back')), findsOneWidget);

      await _swipePreset(tester, PlayerZone.artwork);
      expect(find.byKey(const Key('player_editor_done')), findsOneWidget);
      expect(
        find.byKey(const Key('player_editor_preset_indicator')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('player_editor_done')));
      await tester.pumpAndSettle();

      expect(harness.notifier.writes, 1);
      final normal = harness.notifier.savedNormal!;
      expect(normal.zones!.order.length, 5);
      expect(normal.zones!.preset[PlayerZone.artwork], 1);
      expect(
        normal[MobilePlayerElementId.artwork].variant,
        PlayerElementVariants.artworkSquare,
      );
      // Менялась только обычная сцена: lyrics записан как есть, без
      // пересборки композером.
      final lyrics = harness.notifier.savedLyrics!;
      expect(lyrics[MobilePlayerElementId.lyricsPanel].visible, isTrue);

      expect(find.byKey(const Key('player_editor_back')), findsOneWidget);
      expect(find.byKey(const Key('player_editor_done')), findsNothing);
    },
  );

  testWidgets(
    'done copies shared zone presets into the lyrics scene only',
    (tester) async {
      final harness = _Harness();
      final normal = harness.notifier.state.layout;
      // Lyrics-сцена со своими пресетами data и общих зон: после правки
      // обычной сцены controls/slider/bottom должны перейти из неё, а
      // data (с мини-обложкой) остаться прежним.
      final lyricsZones = PlayerZoneState.defaults(lyrics: true)
          .withPreset(PlayerZone.data, 2)
          .withPreset(PlayerZone.controls, 2)
          .withPreset(PlayerZone.slider, 2)
          .withPreset(PlayerZone.bottom, 2);
      harness.notifier.addConfig(
        MobilePlayerLayoutConfig(
          id: 'lyrics-sync',
          name: '',
          layout: normal,
          lyricsLayout: MobilePlayerLayoutTemplates.lyrics().copyWith(
            zones: lyricsZones,
          ),
        ),
      );
      harness.notifier.activateConfig('lyrics-sync');
      await _openEditor(tester, harness);

      // Меняем только обычную сцену: controls 0 → 1.
      await _swipePreset(tester, PlayerZone.controls);
      await tester.tap(find.byKey(const Key('player_editor_done')));
      await tester.pumpAndSettle();

      final savedNormal = harness.notifier.savedNormal!;
      expect(savedNormal.zones!.preset[PlayerZone.controls], 1);

      final savedLyrics = harness.notifier.savedLyrics!;
      final lyricsPresets = savedLyrics.zones!.preset;
      // Общие зоны взяты из обычной сцены.
      expect(lyricsPresets[PlayerZone.controls], 1);
      expect(lyricsPresets[PlayerZone.slider], 0);
      expect(lyricsPresets[PlayerZone.bottom], 0);
      // Собственный пресет data сохранён (мини-обложка — круг).
      expect(lyricsPresets[PlayerZone.data], 2);
      expect(
        savedLyrics[MobilePlayerElementId.playPause].variant,
        PlayerElementVariants.playAccentSquare,
      );
      expect(
        savedLyrics[MobilePlayerElementId.artwork].variant,
        PlayerElementVariants.artworkCircle,
      );
    },
  );

  testWidgets('undo and redo walk the draft history', (tester) async {
    final harness = _Harness();
    await _openEditor(tester, harness);

    await _swipePreset(tester, PlayerZone.artwork);
    expect(find.byKey(const Key('player_editor_done')), findsOneWidget);

    await tester.tap(find.byKey(const Key('player_editor_pill_undo')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('player_editor_back')), findsOneWidget);

    await tester.tap(find.byKey(const Key('player_editor_pill_redo')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('player_editor_done')), findsOneWidget);
  });

  testWidgets('long-press undo discards the whole draft', (tester) async {
    final harness = _Harness();
    await _openEditor(tester, harness);

    await _swipePreset(tester, PlayerZone.artwork);
    expect(find.byKey(const Key('player_editor_done')), findsOneWidget);

    await tester.longPress(find.byKey(const Key('player_editor_pill_undo')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('player_editor_back')), findsOneWidget);
    expect(find.text('All changes discarded'), findsOneWidget);
  });

  testWidgets('back leaves without writing', (tester) async {
    final harness = _Harness();
    await _openEditor(tester, harness);

    await tester.tap(find.byKey(const Key('player_editor_back')));
    await tester.pumpAndSettle();

    expect(harness.notifier.writes, 0);
    expect(find.byKey(const Key('open_editor')), findsOneWidget);
  });

  testWidgets('system back leaves a clean draft without writing', (
    tester,
  ) async {
    final harness = _Harness();
    await _openEditor(tester, harness);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(harness.notifier.writes, 0);
    expect(find.byKey(const Key('open_editor')), findsOneWidget);
  });

  testWidgets('system back on a dirty draft asks before discarding', (
    tester,
  ) async {
    final harness = _Harness();
    await _openEditor(tester, harness);
    await _swipePreset(tester, PlayerZone.artwork);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsOneWidget);

    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('player_editor_done')), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard all changes'));
    await tester.pumpAndSettle();

    expect(harness.notifier.writes, 0);
    expect(find.byKey(const Key('open_editor')), findsOneWidget);
  });

  testWidgets('pill drags from a button and clamps to the edge', (
    tester,
  ) async {
    final harness = _Harness();
    await _openEditor(tester, harness);

    // Тянем за центр группы — это область кнопок. Long-press больше не нужен.
    await tester.drag(
      find.byKey(const Key('player_editor_pill_drag')),
      const Offset(-1000, -1000),
    );
    await tester.pumpAndSettle();

    final pill = tester.getTopLeft(find.byType(PlayerEditorPill));
    expect(pill.dx, closeTo(PlayerEditorPillMetrics.edge, 0.5));
    expect(pill.dy, closeTo(PlayerEditorPillMetrics.edge, 0.5));
    expect(harness.pillStore.saves, 1);
    expect(harness.pillStore.stored, isNotNull);
  });

  testWidgets('invisible grab margin starts a pill drag', (tester) async {
    final harness = _Harness();
    await _openEditor(tester, harness);

    final start = tester.getTopLeft(find.byType(PlayerEditorPill));
    // Точка в невидимом поле слева-сверху от видимой пилюли. Пилюля стоит
    // в левом верхнем углу, поэтому тянем вниз, не упираясь в край.
    final gesture = await tester.startGesture(start - const Offset(6, 6));
    await gesture.moveBy(const Offset(0, 50));
    await tester.pump();
    final before = tester.getTopLeft(find.byType(PlayerEditorPill));
    await gesture.moveBy(const Offset(0, 30));
    await tester.pump();
    final after = tester.getTopLeft(find.byType(PlayerEditorPill));
    expect(after.dy, closeTo(before.dy + 30, 0.5));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(harness.pillStore.saves, 1);
  });

  testWidgets('undo stays tappable while a zone is selected', (tester) async {
    final harness = _Harness();
    await _openEditor(tester, harness);

    await _swipePreset(tester, PlayerZone.artwork);
    expect(find.byKey(const Key('player_editor_zone_delete')), findsOneWidget);

    // Пилюля слева, крестик удаления — в правом верхнем углу рамки:
    // их области касания не пересекаются.
    final pill = tester.getRect(find.byType(PlayerEditorPill));
    final delete = tester.getRect(
      find.byKey(const Key('player_editor_zone_delete')),
    );
    expect(pill.right, lessThan(delete.left));

    await tester.tap(find.byKey(const Key('player_editor_pill_undo')));
    await tester.pumpAndSettle();

    // Undo вернул чистый черновик, а не удалил выделенную зону.
    expect(find.byKey(const Key('player_editor_back')), findsOneWidget);
    expect(_zone(PlayerZone.artwork), findsOneWidget);
  });

  testWidgets('pill drag starts from its top while a zone is selected', (
    tester,
  ) async {
    final harness = _Harness();
    await _openEditor(tester, harness);

    await _enterResizeMode(tester, PlayerZone.artwork);
    expect(find.byKey(const Key('player_editor_zone_delete')), findsOneWidget);

    final start = tester.getTopLeft(find.byType(PlayerEditorPill));
    // Верхняя часть пилюли — над первым кнопочным рядом, где раньше
    // крестик перехватывал жест.
    final gesture = await tester.startGesture(start + const Offset(32, 10));
    await gesture.moveBy(const Offset(0, 60));
    await tester.pump();
    final moved = tester.getTopLeft(find.byType(PlayerEditorPill));

    expect(moved.dy, closeTo(start.dy + 60, 0.5));
    expect(_zone(PlayerZone.artwork), findsOneWidget);
    expect(find.byKey(const Key('player_editor_zone_delete')), findsOneWidget);

    await gesture.up();
    await tester.pumpAndSettle();
    expect(harness.pillStore.saves, 1);
  });

  testWidgets('zone tap and pill drag give haptic feedback', (tester) async {
    final harness = _Harness();
    await _openEditor(tester, harness);

    final types = <Object?>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') types.add(call.arguments);
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );

    await tester.tap(_zone(PlayerZone.artwork));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(4, 20));
    await tester.pumpAndSettle();
    await tester.drag(
      find.byKey(const Key('player_editor_pill_drag')),
      const Offset(-80, -80),
    );
    await tester.pumpAndSettle();

    expect(types, contains('HapticFeedbackType.lightImpact'));
    expect(types, contains('HapticFeedbackType.mediumImpact'));
  });

  testWidgets('stored pill position is restored on open', (tester) async {
    final store = _FakePillStore()
      ..stored = const PlayerEditorPillPosition(dx: 20, dy: 30);
    final harness = _Harness(pillStore: store);
    await _openEditor(tester, harness);

    final pill = tester.getTopLeft(find.byType(PlayerEditorPill));
    expect(pill.dx, closeTo(20, 0.5));
    expect(pill.dy, closeTo(30, 0.5));
  });

  testWidgets(
    'preset indicator has no text label and keeps the name in semantics',
    (tester) async {
      final handle = tester.ensureSemantics();
      final harness = _Harness();
      await _openEditor(tester, harness);

      await _enterResizeMode(tester, PlayerZone.artwork);

      expect(
        find.byKey(const Key('player_editor_preset_indicator')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('player_editor_preset_dot_1')),
        findsOneWidget,
      );
      expect(find.text('Rounded card'), findsNothing);
      expect(find.bySemanticsLabel('Rounded card'), findsOneWidget);

      // Крестик теперь удаляет зону, а не изображает несуществующее действие.
      expect(
        find.byKey(const Key('player_editor_zone_delete')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('player_editor_selection_close')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('player_editor_selection_corner')),
        findsNothing,
      );

      await _swipePreset(tester, PlayerZone.artwork);
      expect(find.text('Square'), findsNothing);
      expect(find.bySemanticsLabel('Square'), findsOneWidget);

      // Controls удалять нельзя: без транспорта плеером нельзя управлять.
      await _enterResizeMode(tester, PlayerZone.controls);
      expect(find.byKey(const Key('player_editor_zone_delete')), findsNothing);
      handle.dispose();
    },
  );

  testWidgets('selection frame matches the design sheet', (tester) async {
    final harness = _Harness();
    await _openEditor(tester, harness);

    await _enterResizeMode(tester, PlayerZone.artwork);

    final frame = tester.getRect(
      find.byKey(const Key('player_editor_selection_frame')),
    );
    final delete = tester.getRect(
      find.byKey(const Key('player_editor_zone_delete')),
    );
    // Крестик центрирован на правом верхнем углу рамки: видимый круг лежит
    // наполовину снаружи, наполовину внутри, как минусы на макете. Область
    // касания — честные 48×48 вокруг этого угла.
    expect(delete.size, const Size(48, 48));
    expect(delete.center.dx, closeTo(frame.right, 0.5));
    expect(delete.center.dy, closeTo(frame.top, 0.5));
    final badge = tester.getRect(
      find.byKey(const Key('player_editor_zone_delete_badge')),
    );
    expect(badge.size, const Size(28, 28));
    expect(badge.width, greaterThan(20));
    expect(badge.center.dx, closeTo(frame.right, 0.5));
    expect(badge.center.dy, closeTo(frame.top, 0.5));
    // Круг не обрезан сценой: целиком в пределах экрана.
    expect(badge.top, greaterThanOrEqualTo(-0.5));
    expect(badge.right, lessThanOrEqualTo(360.5));

    // Грип размера стоит на самой границе у правого нижнего угла и теперь
    // интерактивен для ресайза зоны.
    final corner = find.byKey(const Key('player_editor_zone_corner'));
    expect(corner, findsOneWidget);
    final cornerRect = tester.getRect(corner);
    expect(cornerRect.size, const Size(58, 58));
    expect(cornerRect.right, closeTo(frame.right, 0.5));
    expect(cornerRect.bottom, closeTo(frame.bottom, 0.5));
    expect(cornerRect.right + 4, lessThan(360.5));
    expect(cornerRect.bottom + 4, lessThan(780.5));
    final preset = tester.getRect(
      find.byKey(const Key('player_editor_preset_indicator')),
    );
    expect(cornerRect.overlaps(preset), isFalse);
    expect(cornerRect.overlaps(delete), isFalse);
    expect(corner.hitTestable(), findsOneWidget);

    // Тап по бейджу по-прежнему удаляет зону.
    await tester.tap(find.byKey(const Key('player_editor_zone_delete')));
    await tester.pumpAndSettle();
    expect(_zone(PlayerZone.artwork), findsNothing);
    expect(find.byKey(const Key('player_editor_done')), findsOneWidget);
  });

  testWidgets('pill uses the design sheet icons', (tester) async {
    final harness = _Harness();
    await _openEditor(tester, harness);

    final add = find.byKey(const Key('player_editor_pill_add'));
    final themes = find.byKey(const Key('player_editor_pill_themes'));

    expect(
      find.descendant(of: add, matching: find.byIcon(Icons.add)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: add, matching: find.byIcon(Icons.layers_outlined)),
      findsNothing,
    );
    expect(
      find.descendant(
        of: themes,
        matching: find.byIcon(Icons.palette_outlined),
      ),
      findsNothing,
    );
    // «Темы» — небольшой кастомный круг с заполненной четвертью, ровно
    // 32 dp: не растягивается до слота кнопки 48 dp.
    final themeIcon = find.descendant(
      of: themes,
      matching: find.byType(CustomPaint),
    );
    expect(themeIcon, findsOneWidget);
    expect(tester.getSize(themeIcon), const Size(32, 32));
  });

  testWidgets('zones expose preset and move actions to the screen reader', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final harness = _Harness();
    await _openEditor(tester, harness);

    final data = tester
        .getSemantics(_zone(PlayerZone.artwork))
        .getSemanticsData();
    expect(data.customSemanticsActionIds, isNotNull);
    expect(data.customSemanticsActionIds, hasLength(4));

    handle.dispose();
  });

  testWidgets('lyrics button switches the scene', (tester) async {
    final harness = _Harness();
    await _openEditor(tester, harness);

    expect(_zone(PlayerZone.artwork), findsOneWidget);

    await tester.tap(find.byKey(const Key('player_editor_lyrics_target')));
    await tester.pumpAndSettle();

    expect(_zone(PlayerZone.artwork), findsNothing);
    expect(_zone(PlayerZone.data), findsOneWidget);
    expect(_zone(PlayerZone.bottom), findsOneWidget);
  });

  testWidgets(
    'theme accessibility and touch select once, independently of More',
    (tester) async {
      final harness = _Harness();
      harness.notifier.addConfig(
        MobilePlayerLayoutConfig(
          id: 'cfg-accessibility',
          name: 'Mosaic',
          layout: MobilePlayerLayoutTemplates.mosaic(),
        ),
      );
      await _openEditor(tester, harness);
      await tester.tap(find.byKey(const Key('player_editor_pill_themes')));
      await tester.pumpAndSettle();

      final messenger = tester.binding.defaultBinaryMessenger;
      var presses = 0;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate' &&
            call.arguments == 'HapticFeedbackType.lightImpact') {
          presses++;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );

      final mosaic = find.semantics.byLabel('Mosaic');
      final defaults = find.semantics.byLabel('Default');
      final mosaicTile = find.byKey(
        const ValueKey('player_editor_config_cfg-accessibility'),
      );
      final more = find.descendant(
        of: find.ancestor(of: mosaicTile, matching: find.byType(Stack)).first,
        matching: find.byTooltip('More'),
      );
      expect(mosaic, findsOneWidget);
      expect(defaults, findsOneWidget);
      expect(more, findsOneWidget);
      expect(
        tester
            .getSemantics(more)
            .getSemanticsData()
            .hasAction(SemanticsAction.tap),
        isTrue,
      );
      await tester.tap(more);
      await tester.pumpAndSettle();
      expect(find.text('Rename'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Apply'), findsNothing);
      expect(presses, 0);

      final node = mosaic.evaluate().single;
      expect(
        node.getSemanticsData().flagsCollection.isSelected,
        Tristate.isFalse,
      );
      expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      tester.semantics.tap(mosaic);
      await tester.pumpAndSettle();
      expect(
        mosaic.evaluate().single.getSemanticsData().flagsCollection.isSelected,
        Tristate.isTrue,
      );
      expect(find.text('Apply'), findsOneWidget);
      expect(presses, 1);

      await tester.tap(find.text('Default'));
      await tester.pumpAndSettle();
      expect(
        defaults
            .evaluate()
            .single
            .getSemanticsData()
            .flagsCollection
            .isSelected,
        Tristate.isTrue,
      );
      expect(
        mosaic.evaluate().single.getSemanticsData().flagsCollection.isSelected,
        Tristate.isFalse,
      );
      expect(presses, 2);
      expect(harness.notifier.activations, isEmpty);
    },
  );

  testWidgets('theme selection stays in the draft until done', (tester) async {
    final harness = _Harness();
    await _openEditor(tester, harness);

    await tester.tap(find.byKey(const Key('player_editor_pill_themes')));
    await tester.pumpAndSettle();

    expect(find.text('Default'), findsOneWidget);
    expect(find.text('My layout'), findsOneWidget);

    await tester.tap(find.text('Default'));
    await tester.pumpAndSettle();
    expect(find.text('Apply'), findsOneWidget);

    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();

    // Выбор темы — правка черновика: в хранилище ничего не ушло, а
    // системный back спрашивает подтверждение и выходит без записи.
    expect(harness.notifier.writes, 0);
    expect(harness.notifier.activations, isEmpty);
    expect(find.text('Default'), findsNothing);
    expect(find.byKey(const Key('player_editor_done')), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsOneWidget);
    await tester.tap(find.text('Discard all changes'));
    await tester.pumpAndSettle();
    expect(harness.notifier.writes, 0);
    expect(harness.notifier.activations, isEmpty);
    expect(find.byKey(const Key('open_editor')), findsOneWidget);
  });

  testWidgets('done activates the chosen theme without rewriting it', (
    tester,
  ) async {
    final harness = _Harness();
    await _openEditor(tester, harness);

    await tester.tap(find.byKey(const Key('player_editor_pill_themes')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Default'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('player_editor_done')));
    await tester.pumpAndSettle();

    // Зоны не менялись, поэтому раскладку не пересобираем: только
    // переключаем активный конфиг.
    expect(harness.notifier.writes, 0);
    expect(
      harness.notifier.activations,
      contains(MobilePlayerLayoutConfig.initialId),
    );
  });

  testWidgets('done activates a saved theme without rewriting it', (
    tester,
  ) async {
    final harness = _Harness();
    final saved = MobilePlayerLayoutTemplates.mosaic();
    harness.notifier.addConfig(
      MobilePlayerLayoutConfig(
        id: 'cfg-theme',
        name: 'Mosaic',
        layout: saved,
        lyricsLayout: MobilePlayerLayoutTemplates.lyrics(),
      ),
    );
    await _openEditor(tester, harness);

    await tester.tap(find.byKey(const Key('player_editor_pill_themes')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('player_editor_config_cfg-theme')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('player_editor_done')));
    await tester.pumpAndSettle();

    expect(harness.notifier.writes, 0);
    expect(harness.notifier.activations, contains('cfg-theme'));
  });

  testWidgets('done creates a saved layout that appears in the theme sheet', (
    tester,
  ) async {
    final harness = _Harness()..notifier.activateInitial();
    await _openEditor(tester, harness);

    await _swipePreset(tester, PlayerZone.artwork);
    await tester.tap(find.byKey(const Key('player_editor_done')));
    await tester.pumpAndSettle();

    final created = harness.notifier.lastConfigId;
    expect(created, isNotNull);
    expect(harness.notifier.writes, 1);

    await tester.tap(find.byKey(const Key('player_editor_pill_themes')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(ValueKey('player_editor_config_$created')),
      findsOneWidget,
    );
  });

  testWidgets('applying a saved layout loads its zones into the draft', (
    tester,
  ) async {
    final harness = _Harness();
    harness.notifier.addConfig(
      MobilePlayerLayoutConfig(
        id: 'cfg-second',
        name: 'Second',
        layout: MobilePlayerLayoutTemplates.current().copyWith(
          zones: PlayerZoneState.defaults(
            lyrics: false,
          ).withPreset(PlayerZone.artwork, 2),
        ),
      ),
    );
    await _openEditor(tester, harness);

    await tester.tap(find.byKey(const Key('player_editor_pill_themes')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Second'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();

    // Активация происходит только при сохранении черновика.
    expect(harness.notifier.activations, isEmpty);

    // Загружен пресет 2; следующий свайп даёт 3 (artwork имеет 4 пресета).
    await _swipePreset(tester, PlayerZone.artwork);
    await tester.tap(find.byKey(const Key('player_editor_done')));
    await tester.pumpAndSettle();
    expect(harness.notifier.lastConfigId, 'cfg-second');
    expect(harness.notifier.savedNormal!.zones!.preset[PlayerZone.artwork], 3);
  });

  testWidgets('theme sheet renames a saved layout', (tester) async {
    final harness = _Harness();
    harness.notifier.addConfig(
      MobilePlayerLayoutConfig(
        id: 'cfg-rename',
        name: 'Old',
        layout: MobilePlayerLayoutTemplates.current(),
      ),
    );
    await _openEditor(tester, harness);

    await tester.tap(find.byKey(const Key('player_editor_pill_themes')));
    await tester.pumpAndSettle();
    // Пользовательские конфиги идут после «Исходной» и тестовой.
    await tester.tap(find.byType(PopupMenuButton<String>).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();

    expect(find.byType(TextField), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Renamed');
    await tester.pump();
    expect(find.text('Renamed'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(harness.notifier.state.byId('cfg-rename')!.name, 'Renamed');
    expect(find.text('Renamed'), findsOneWidget);
  });

  testWidgets('zone sheet adds only missing zones and the X removes them', (
    tester,
  ) async {
    final harness = _Harness();
    await _openEditor(tester, harness);

    await tester.tap(find.byKey(const Key('player_editor_pill_add')));
    await tester.pumpAndSettle();
    expect(find.text('All zones are already on the scene'), findsOneWidget);
    expect(
      find.byKey(const Key('player_editor_zone_tile_artwork')),
      findsNothing,
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await _enterResizeMode(tester, PlayerZone.artwork);
    await tester.tap(find.byKey(const Key('player_editor_zone_delete')));
    await tester.pumpAndSettle();

    expect(_zone(PlayerZone.artwork), findsNothing);
    expect(find.byKey(const Key('player_editor_done')), findsOneWidget);

    await tester.tap(find.byKey(const Key('player_editor_pill_add')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('player_editor_zone_tile_artwork')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('player_editor_zone_tile_slider')),
      findsNothing,
    );
    await tester.tap(find.byKey(const Key('player_editor_zone_tile_artwork')));
    await tester.pumpAndSettle();

    expect(_zone(PlayerZone.artwork), findsOneWidget);
    expect(
      find.byKey(const Key('player_editor_selection_frame')),
      findsOneWidget,
    );
  });

  testWidgets('failed write keeps the draft and reports the error', (
    tester,
  ) async {
    final harness = _Harness();
    await _openEditor(tester, harness);

    await _swipePreset(tester, PlayerZone.artwork);
    harness.notifier.failNext = true;
    await tester.tap(find.byKey(const Key('player_editor_done')));
    await tester.pumpAndSettle();

    expect(harness.notifier.writes, 0);
    expect(find.text('Could not save the layout'), findsOneWidget);
    expect(find.byKey(const Key('player_editor_done')), findsOneWidget);
  });

  testWidgets('discard all clears the undo history', (tester) async {
    final harness = _Harness();
    await _openEditor(tester, harness);

    await _swipePreset(tester, PlayerZone.artwork);
    await _swipePreset(tester, PlayerZone.data);
    expect(find.byKey(const Key('player_editor_done')), findsOneWidget);

    await tester.longPress(find.byKey(const Key('player_editor_pill_undo')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('player_editor_back')), findsOneWidget);

    // После «отменить всё» undo не должен возвращать промежуточные шаги.
    await tester.tap(find.byKey(const Key('player_editor_pill_undo')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('player_editor_back')), findsOneWidget);
  });

  testWidgets('hidden elements stay hidden after done', (tester) async {
    final base = MobilePlayerLayoutTemplates.current();
    final hidden = base.withElement(
      MobilePlayerElementId.artwork,
      base[MobilePlayerElementId.artwork].copyWith(visible: false),
    );
    final harness = _Harness(initial: hidden);
    await _openEditor(tester, harness);

    await _swipePreset(tester, PlayerZone.data);
    await tester.tap(find.byKey(const Key('player_editor_done')));
    await tester.pumpAndSettle();

    expect(harness.notifier.writes, 1);
    expect(
      harness.notifier.savedNormal![MobilePlayerElementId.artwork].visible,
      isFalse,
    );
  });

  for (final (size, padding) in const [
    (Size(320, 568), FakeViewPadding(top: 32, bottom: 48)),
    (Size(690, 320), FakeViewPadding(top: 24, left: 36, right: 48)),
    (Size(640, 320), FakeViewPadding(top: 24, bottom: 24)),
  ]) {
    testWidgets(
      'editor zones and hint at $size with 200% text',
      (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await _openEditor(tester, _Harness(), size: size, padding: padding);
        final context = tester.element(find.byType(PlayerEditorPill));
        final hint = tester.getRect(
          find.text(AppLocalizations.of(context)!.playerEditorGestureHint),
        );
        final pill = tester.getRect(find.byType(PlayerEditorPill));
        final bottomZone = _zone(PlayerZone.bottom);
        await tester.ensureVisible(bottomZone);
        await tester.pumpAndSettle();
        expect(
          tester.getRect(bottomZone).bottom,
          lessThanOrEqualTo(size.height - padding.bottom),
        );
        expect(hint.overlaps(pill), isFalse);
        expect(hint.bottom, lessThanOrEqualTo(size.height - padding.bottom));
        await _enterResizeMode(tester, PlayerZone.bottom);
        expect(
          find.byKey(const Key('player_editor_zone_delete')).hitTestable(),
          findsOneWidget,
        );
        final start = tester.getCenter(bottomZone);
        final destination = tester.getCenter(_zone(PlayerZone.data));
        final drag = await tester.startGesture(start);
        await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
        await drag.moveTo(destination - const Offset(0, 8));
        await tester.pump();
        await drag.up();
        await tester.pumpAndSettle();
        expect(
          _zoneTop(tester, PlayerZone.bottom),
          lessThan(_zoneTop(tester, PlayerZone.data)),
        );
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );
    testWidgets(
      'editor system bars at $size with 200% text',
      (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await _openEditor(tester, _Harness(), size: size, padding: padding);
        final safe = Rect.fromLTRB(
          padding.left,
          padding.top,
          size.width - padding.right,
          size.height - padding.bottom,
        );
        final pill = tester.getRect(
          find.byKey(const Key('player_editor_back')),
        );

        await tester.tap(find.byKey(const Key('player_editor_pill_add')));
        await tester.pumpAndSettle();
        final hint = find.text('All zones are already on the scene');
        await tester.ensureVisible(hint);
        await tester.pumpAndSettle();
        expect(tester.getRect(hint).bottom, lessThanOrEqualTo(safe.bottom));
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('player_editor_pill_themes')));
        await tester.pumpAndSettle();
        final theme = find.text('Default');
        await tester.ensureVisible(theme);
        await tester.pumpAndSettle();
        await tester.tap(theme);
        await tester.pumpAndSettle();
        final apply = find.text('Apply');
        await tester.ensureVisible(apply);
        await tester.pumpAndSettle();
        expect(apply.hitTestable(), findsOneWidget);
        expect(tester.getRect(apply).bottom, lessThanOrEqualTo(safe.bottom));
        expect(pill.bottom, lessThanOrEqualTo(safe.bottom));
        expect(pill.left, greaterThanOrEqualTo(safe.left));
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );
  }

  testWidgets('320/430 dp and 200 % text keep zones inside the scene', (
    tester,
  ) async {
    for (final scenario in const [
      (Size(320, 568), 1.0),
      (Size(320, 568), 2.0),
      (Size(360, 780), 2.0),
      (Size(430, 932), 1.0),
    ]) {
      final harness = _Harness();
      tester.platformDispatcher.textScaleFactorTestValue = scenario.$2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _openEditor(tester, harness, size: scenario.$1);

      final rects = [
        for (final zone in PlayerZoneState.normalOrder)
          tester.getRect(_zone(zone)),
      ]..sort((a, b) => a.top.compareTo(b.top));
      final topLimit = PlayerZoneComposer.sceneTopInset - 0.5;
      final bottomLimit =
          scenario.$1.height - PlayerZoneComposer.sceneBottomInset + 0.5;
      for (var i = 0; i < rects.length; i++) {
        expect(rects[i].top, greaterThanOrEqualTo(topLimit));
        expect(rects[i].bottom, lessThanOrEqualTo(bottomLimit));
        if (i > 0) {
          expect(rects[i].top, greaterThanOrEqualTo(rects[i - 1].bottom - 0.5));
        }
      }
    }
  });

  testWidgets('grip and indicator stay clear of the delete badge at 320 dp', (
    tester,
  ) async {
    final harness = _Harness();
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _openEditor(tester, harness, size: const Size(320, 568));

    for (final zone in PlayerZoneState.normalOrder) {
      await _enterResizeMode(tester, zone);

      final frame = tester.getRect(
        find.byKey(const Key('player_editor_selection_frame')),
      );
      final grip = tester.getRect(
        find.byKey(const Key('player_editor_zone_corner')),
      );
      final indicator = tester.getRect(
        find.byKey(const Key('player_editor_preset_indicator')),
      );
      // Грип стоит впритык к правому нижнему углу рамки.
      expect(grip.right, closeTo(frame.right, 0.5), reason: zone.id);
      expect(grip.bottom, closeTo(frame.bottom, 0.5), reason: zone.id);
      // Плечи выступают на половину толщины наружу, но сцена их не обрезает:
      // до края экрана остаётся внешний отступ сцены.
      expect(grip.right + 4, lessThanOrEqualTo(320.5), reason: zone.id);
      expect(grip.bottom + 4, lessThanOrEqualTo(568.5), reason: zone.id);
      // Индикатор пресета стоит по центру и с грипом не пересекается.
      expect(indicator.overlaps(grip), isFalse, reason: zone.id);
      if (zone != PlayerZone.controls) {
        final badge = tester.getRect(
          find.byKey(const Key('player_editor_zone_delete_badge')),
        );
        expect(badge.overlaps(grip), isFalse, reason: zone.id);
      }
    }
  });

  testWidgets('focused overlay exposes all restored variants and saves them', (
    tester,
  ) async {
    final harness = _Harness();
    await _openEditor(tester, harness);

    // Artwork: framed variant (preset 0 is artworkCard; 1 swipe right -> frame).
    await _openFocusOverlay(tester, PlayerZone.artwork);
    await _swipeFocusElement(
      tester,
      MobilePlayerElementId.artwork,
      times: 1,
      left: false,
    );
    await tester.tapAt(const Offset(4, 20));
    await tester.pumpAndSettle();

    // Slider: amplitude (1 swipe right from split_bar), ring (2 left from bar),
    // elapsed pill (2 left from compact), remaining pill + remaining mode.
    await _openFocusOverlay(tester, PlayerZone.slider);
    await _swipeFocusElement(
      tester,
      MobilePlayerElementId.track,
      times: 1,
      left: false,
    );
    await _tapFocusOption(tester, 'player_editor_select_el_marker');
    await _swipeFocusElement(tester, MobilePlayerElementId.marker, times: 2);
    await _tapFocusOption(tester, 'player_editor_select_el_elapsed');
    await _swipeFocusElement(tester, MobilePlayerElementId.elapsed, times: 2);
    await _tapFocusOption(tester, 'player_editor_select_el_remaining');
    await _swipeFocusElement(
      tester,
      MobilePlayerElementId.remaining,
      times: 2,
    );
    await _tapFocusOption(tester, 'player_editor_opt_time_mode_remaining');
    await tester.tapAt(const Offset(4, 20));
    await tester.pumpAndSettle();

    // Controls: playPause tall capsule (2 left from capsule),
    // previous outline square (1 left from dark circle).
    await _openFocusOverlay(tester, PlayerZone.controls);
    await _swipeFocusElement(
      tester,
      MobilePlayerElementId.playPause,
      times: 2,
    );
    await _swipeFocusElement(
      tester,
      MobilePlayerElementId.previous,
      times: 1,
    );
    await tester.tapAt(const Offset(4, 20));
    await tester.pumpAndSettle();

    // Save via Done and verify everything persisted.
    await tester.tap(find.byKey(const Key('player_editor_done')));
    await tester.pumpAndSettle();

    final saved = harness.notifier.savedNormal!;
    expect(
      saved[MobilePlayerElementId.artwork].variant,
      PlayerElementVariants.artworkFrame,
    );
    expect(
      saved[MobilePlayerElementId.track].variant,
      PlayerElementVariants.trackAmplitude,
    );
    expect(
      saved[MobilePlayerElementId.marker].variant,
      PlayerElementVariants.markerRing,
    );
    expect(
      saved[MobilePlayerElementId.elapsed].variant,
      PlayerElementVariants.timePill,
    );
    expect(
      saved[MobilePlayerElementId.remaining].variant,
      PlayerElementVariants.timePill,
    );
    expect(
      saved[MobilePlayerElementId.remaining].timeMode,
      PlayerElementVariants.timeRemaining,
    );
    expect(
      saved[MobilePlayerElementId.playPause].variant,
      PlayerElementVariants.playTallCapsule,
    );
    expect(
      saved[MobilePlayerElementId.previous].variant,
      PlayerElementVariants.navOutlineSquare,
    );
  });

  testWidgets('corner grip resizes zone with 8 dp grid snap and double-tap resets', (
    tester,
  ) async {
    final harness = _Harness();
    await _openEditor(tester, harness);

    expect(find.byKey(const Key('player_editor_grid')), findsOneWidget);

    await _enterResizeMode(tester, PlayerZone.artwork);
    final before = tester.getRect(_zone(PlayerZone.artwork));
    final grip = find.byKey(const Key('player_editor_zone_corner'));
    final drag = await tester.startGesture(tester.getCenter(grip));
    await drag.moveBy(const Offset(-24, -48));
    await tester.pump();
    expect(
      find.byKey(const Key('player_editor_resize_readout')),
      findsOneWidget,
    );
    await drag.up();
    await tester.pumpAndSettle();

    final after = tester.getRect(_zone(PlayerZone.artwork));
    expect(after.width, lessThan(before.width - 16));
    expect(after.width % MobilePlayerBounds.gridStep, closeTo(0, 0.5));

    // Double-tap on grip resets size back to default.
    await tester.tap(grip);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(grip);
    await tester.pumpAndSettle();
    final reset = tester.getRect(_zone(PlayerZone.artwork));
    expect(reset.width, closeTo(before.width, 0.5));

    // Grid toggle turns off grid and shows guides while resizing.
    await tester.tap(find.byKey(const Key('player_editor_pill_grid')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('player_editor_grid')), findsNothing);
  });

  testWidgets('system back closes focused overlay before exiting editor', (
    tester,
  ) async {
    final harness = _Harness();
    await _openEditor(tester, harness);

    await _openFocusOverlay(tester, PlayerZone.data);
    expect(
      find.byKey(const Key('player_editor_focus_overlay')),
      findsOneWidget,
    );

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('player_editor_focus_overlay')),
      findsNothing,
    );
    expect(find.byKey(const Key('player_editor_back')), findsOneWidget);
  });

  testWidgets('re-adding a previously deleted saved zone makes it visible again', (
    tester,
  ) async {
    final harness = _Harness();
    await _openEditor(tester, harness);

    await _enterResizeMode(tester, PlayerZone.artwork);
    await tester.tap(find.byKey(const Key('player_editor_zone_delete')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('player_editor_done')));
    await tester.pumpAndSettle();
    expect(
      harness.notifier.savedNormal![MobilePlayerElementId.artwork].visible,
      isFalse,
    );

    // Re-add via + sheet and save again.
    await tester.tap(find.byKey(const Key('player_editor_pill_add')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('player_editor_zone_tile_artwork')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('player_editor_done')));
    await tester.pumpAndSettle();

    expect(
      harness.notifier.savedNormal![MobilePlayerElementId.artwork].visible,
      isTrue,
    );
  });

  testWidgets('deleting bottom removes ghost lyrics target and + sheet still switches scene', (
    tester,
  ) async {
    final harness = _Harness();
    await _openEditor(tester, harness);

    await _enterResizeMode(tester, PlayerZone.bottom);
    await tester.tap(find.byKey(const Key('player_editor_zone_delete')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('player_editor_lyrics_target')), findsNothing);

    await tester.tap(find.byKey(const Key('player_editor_pill_add')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('player_editor_scene_lyrics')));
    await tester.pumpAndSettle();

    expect(_zone(PlayerZone.lyricsPanel), findsOneWidget);
    expect(_zone(PlayerZone.artwork), findsNothing);
  });

  testWidgets('themes sheet saves draft as a new named layout', (tester) async {
    final harness = _Harness();
    await _openEditor(
      tester,
      harness,
      size: const Size(360, 720),
      padding: const FakeViewPadding(bottom: 48),
    );

    await _swipePreset(tester, PlayerZone.artwork);
    final preview = tester.widget<PlayerLayoutCanvas>(
      find.byType(PlayerLayoutCanvas),
    ).layout;
    await tester.tap(find.byKey(const Key('player_editor_pill_themes')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('player_editor_save_as_new')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Custom Mix');
    // The IME covers the navigation bar until the naming dialog closes.
    tester.view.padding = FakeViewPadding.zero;
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(
      harness.notifier.state.userConfigs.any((c) => c.name == 'Custom Mix'),
      isTrue,
    );
    expect(harness.notifier.savedNormal!.elements, preview.elements);
  });

  testWidgets('provider notice banner is shown in editor', (tester) async {
    final harness = _Harness();
    harness.notifier.setNotice(
      MobilePlayerLayoutNotice.damagedConfig,
      name: 'Broken',
    );
    await _openEditor(tester, harness);

    expect(find.byKey(const Key('player_layout_notice')), findsOneWidget);
    expect(find.textContaining('Broken'), findsOneWidget);
  });

  testWidgets(
    'lyrics field stays mounted across preset, resize, drag, and undo/redo',
    (tester) async {
      final harness = _Harness();
      await _openEditor(tester, harness);

      await tester.tap(find.byKey(const Key('player_editor_lyrics_target')));
      await tester.pumpAndSettle();
      final fieldFinder = find.byType(PlayerLyricsField);
      expect(fieldFinder, findsOneWidget);
      final initialState = tester.state(fieldFinder);

      // Toggle lyricsPanel compact preset in Focused Overlay via swipe.
      await _openFocusOverlay(tester, PlayerZone.lyricsPanel);
      await _swipeFocusElement(
        tester,
        MobilePlayerElementId.lyricsPanel,
        times: 1,
      );
      await tester.tapAt(const Offset(4, 20));
      await tester.pumpAndSettle();
      expect(identical(tester.state(fieldFinder), initialState), isTrue);

      // Resize lyricsPanel via corner grip.
      await _enterResizeMode(tester, PlayerZone.lyricsPanel);
      final grip = find.byKey(const Key('player_editor_zone_corner'));
      final resizeDrag = await tester.startGesture(tester.getCenter(grip));
      await resizeDrag.moveBy(const Offset(-24, -24));
      await tester.pump();
      expect(identical(tester.state(fieldFinder), initialState), isTrue);
      await resizeDrag.up();
      await tester.pumpAndSettle();
      expect(identical(tester.state(fieldFinder), initialState), isTrue);

      // Long-press drag lyricsPanel.
      final panelRect = tester.getRect(_zone(PlayerZone.lyricsPanel));
      final panelDrag = await tester.startGesture(panelRect.center);
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
      await panelDrag.moveBy(const Offset(0, 120));
      await tester.pump();
      expect(identical(tester.state(fieldFinder), initialState), isTrue);
      await panelDrag.up();
      await tester.pumpAndSettle();
      expect(identical(tester.state(fieldFinder), initialState), isTrue);

      // Long-press drag data zone.
      final dataRect = tester.getRect(_zone(PlayerZone.data));
      final dataDrag = await tester.startGesture(dataRect.center);
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
      await dataDrag.moveBy(const Offset(0, 100));
      await tester.pump();
      expect(identical(tester.state(fieldFinder), initialState), isTrue);
      await dataDrag.up();
      await tester.pumpAndSettle();
      expect(identical(tester.state(fieldFinder), initialState), isTrue);

      // Undo and redo.
      await tester.tap(find.byKey(const Key('player_editor_pill_undo')));
      await tester.pumpAndSettle();
      expect(identical(tester.state(fieldFinder), initialState), isTrue);
      await tester.tap(find.byKey(const Key('player_editor_pill_redo')));
      await tester.pumpAndSettle();
      expect(identical(tester.state(fieldFinder), initialState), isTrue);
    },
  );

  testWidgets('lyrics panel compact variant persists through done', (
    tester,
  ) async {
    final harness = _Harness();
    await _openEditor(tester, harness);

    await tester.tap(find.byKey(const Key('player_editor_lyrics_target')));
    await tester.pumpAndSettle();
    await _openFocusOverlay(tester, PlayerZone.lyricsPanel);
    await _swipeFocusElement(
      tester,
      MobilePlayerElementId.lyricsPanel,
      times: 1,
    );
    await tester.tapAt(const Offset(4, 20));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('player_editor_done')));
    await tester.pumpAndSettle();

    expect(
      harness.notifier.savedLyrics![MobilePlayerElementId.lyricsPanel].variant,
      PlayerElementVariants.lyricsPanelCompact,
    );
  });

  testWidgets(
    'free resize shows alignment guides only while dragging and skips grid snap',
    (tester) async {
      final harness = _Harness();
      await _openEditor(tester, harness);

      await tester.tap(find.byKey(const Key('player_editor_pill_grid')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('player_editor_grid')), findsNothing);
      expect(find.byKey(const Key('player_editor_guides')), findsNothing);

      await _enterResizeMode(tester, PlayerZone.controls);
      expect(find.byKey(const Key('player_editor_guides')), findsNothing);
      final before = tester.getRect(_zone(PlayerZone.controls));

      final grip = find.byKey(const Key('player_editor_zone_corner'));
      final drag = await tester.startGesture(tester.getCenter(grip));
      // Exceed kPanSlop (18 dp) while keeping a non-multiple-of-8 delta.
      await drag.moveBy(const Offset(-21, 5));
      await tester.pump();
      expect(find.byKey(const Key('player_editor_guides')), findsOneWidget);

      await drag.up();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('player_editor_guides')), findsNothing);

      final after = tester.getRect(_zone(PlayerZone.controls));
      expect(after.width, lessThan(before.width));
      // 1:1 finger-direction resize follows delta directly, not snapped to 8 dp.
      expect(after.width % MobilePlayerBounds.gridStep, isNot(closeTo(0, 0.5)));
    },
  );

  testWidgets('data zone variants, align, overflow, and fixed height persist', (
    tester,
  ) async {
    final harness = _Harness();
    await _openEditor(tester, harness);

    await _openFocusOverlay(tester, PlayerZone.data);
    // Title: large_center -> badge (1 swipe right).
    await _swipeFocusElement(
      tester,
      MobilePlayerElementId.title,
      times: 1,
      left: false,
    );
    await _tapFocusOption(tester, 'player_editor_opt_align_left');
    await _tapFocusOption(tester, 'player_editor_opt_overflow_ellipsis');
    await _tapFocusOption(tester, 'player_editor_opt_height_fixed');
    // Select artist individually to set its alignment.
    await tester.tap(find.byKey(const Key('player_editor_focus_el_artist')));
    await tester.pumpAndSettle();
    await _tapFocusOption(tester, 'player_editor_opt_align_left');
    await tester.tapAt(const Offset(4, 20));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('player_editor_done')));
    await tester.pumpAndSettle();

    final saved = harness.notifier.savedNormal!;
    final title = saved[MobilePlayerElementId.title];
    final artist = saved[MobilePlayerElementId.artist];
    expect(title.variant, PlayerElementVariants.titleBadge);
    expect(title.align, PlayerElementVariants.alignLeft);
    expect(title.overflow, PlayerElementVariants.overflowEllipsis);
    // Each element in Data is independent: locking title's height leaves artist auto.
    expect(title.autoHeight, isFalse);
    expect(artist.align, PlayerElementVariants.alignLeft);
    expect(artist.overflow, isNull);
    expect(artist.autoHeight, isTrue);
  });

  testWidgets('the title indicator leaves the artist visible', (tester) async {
    await _openEditor(tester, _Harness());
    await _openFocusOverlay(tester, PlayerZone.data);
    final dots = find.byKey(const Key('player_editor_focus_element_indicator'));
    final artist = find.byKey(const Key('player_editor_focus_el_artist'));
    expect(tester.getRect(dots).overlaps(tester.getRect(artist)), isFalse);
  });

  testWidgets('swapping time labels keeps both clear of the indicator', (
    tester,
  ) async {
    final harness = _Harness();
    await _openEditor(tester, harness);
    await _openFocusOverlay(tester, PlayerZone.slider);
    final dots = find.byKey(const Key('player_editor_focus_element_indicator'));
    final elapsed = find.byKey(const Key('player_editor_focus_el_elapsed'));
    final remaining = find.byKey(const Key('player_editor_focus_el_remaining'));
    final drag = await tester.startGesture(tester.getCenter(elapsed));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await drag.moveTo(tester.getCenter(remaining));
    await tester.pump();
    await drag.up();
    await tester.pumpAndSettle();
    expect(
      tester.getCenter(remaining).dx,
      lessThan(tester.getCenter(elapsed).dx),
    );
    for (final id in ['elapsed', 'remaining']) {
      await _tapFocusOption(tester, 'player_editor_select_el_$id');
      for (final label in [elapsed, remaining]) {
        final bounds = tester.getRect(label).deflate(0.1);
        expect(tester.getRect(dots).overlaps(bounds), isFalse);
      }
    }
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('player_editor_done')));
    await tester.pumpAndSettle();
    final saved = harness.notifier.savedNormal!;
    expect(
      saved[MobilePlayerElementId.remaining].x,
      lessThan(saved[MobilePlayerElementId.elapsed].x),
    );
  });

  for (final (zone, upper, lower) in [
    (PlayerZone.data, 'title', ['artist']),
    (PlayerZone.slider, 'track', ['elapsed', 'remaining']),
  ]) {
    testWidgets('growing $upper keeps lower text inside the preview', (
      tester,
    ) async {
      await _openEditor(tester, _Harness());
      await _openFocusOverlay(tester, zone);
      Rect rect(String id) =>
          tester.getRect(find.byKey(Key('player_editor_focus_el_$id')));
      final before = rect(upper);
      final grip = find.byKey(const Key('player_editor_focus_element_corner'));
      final drag = await tester.startGesture(tester.getCenter(grip));
      await drag.moveBy(const Offset(0, 58));
      await tester.pump();
      await drag.up();
      await tester.pumpAndSettle();
      final preview = tester.getRect(
        find.byKey(const Key('player_editor_focus_preview')),
      );
      expect(rect(upper).height, greaterThan(before.height + 24));
      for (final id in lower) {
        expect(rect(id).top, greaterThanOrEqualTo(rect(upper).bottom - 0.1));
        expect(rect(id).bottom, lessThanOrEqualTo(preview.bottom));
      }
    });
  }

  testWidgets('dragging title onto artist swaps their positions and saves', (
    tester,
  ) async {
    final harness = _Harness();
    await _openEditor(tester, harness);
    await _openFocusOverlay(tester, PlayerZone.data);
    final title = find.byKey(const Key('player_editor_focus_el_title'));
    final artist = find.byKey(const Key('player_editor_focus_el_artist'));
    final drag = await tester.startGesture(tester.getCenter(title));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await drag.moveTo(tester.getCenter(artist));
    await tester.pump();
    await drag.up();
    await tester.pumpAndSettle();
    expect(
      tester.getRect(artist).bottom,
      lessThanOrEqualTo(tester.getRect(title).top + 0.1),
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('player_editor_done')));
    await tester.pumpAndSettle();
    final saved = harness.notifier.savedNormal!;
    expect(
      saved[MobilePlayerElementId.artist].y,
      lessThan(saved[MobilePlayerElementId.title].y),
    );
  });

  testWidgets('removing the track hides its marker until the track returns', (
    tester,
  ) async {
    await _openEditor(tester, _Harness());
    await _openFocusOverlay(tester, PlayerZone.slider);
    final marker = find.byKey(const Key('player_editor_focus_el_marker'));
    expect(marker, findsOneWidget);
    await _tapFocusOption(tester, 'player_editor_focus_remove');
    expect(marker, findsNothing);
    expect(find.byKey(const Key('player_editor_select_el_marker')), findsNothing);
    expect(find.byKey(const Key('player_editor_add_el_marker')), findsNothing);
    await _tapFocusOption(tester, 'player_editor_add_el_track');
    expect(marker, findsOneWidget);
  });

  testWidgets('focused overlay renders without overflow at 320 dp with 200% text', (
    tester,
  ) async {
    final harness = _Harness();
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _openEditor(tester, harness, size: const Size(320, 568));

    for (final zone in [
      PlayerZone.controls,
      PlayerZone.bottom,
      PlayerZone.slider,
      PlayerZone.data,
    ]) {
      await _openFocusOverlay(tester, zone);
      expect(
        find.byKey(const Key('player_editor_focus_overlay')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull, reason: 'open ${zone.id}');
      if (zone == PlayerZone.slider) {
        final track = find.byKey(const Key('player_editor_select_el_track'));
        final marker = find.byKey(const Key('player_editor_select_el_marker'));
        expect(tester.getRect(track).bottom, lessThan(tester.getRect(marker).top));
      }

      final scrollable = find.descendant(
        of: find.byKey(const Key('player_editor_focus_overlay')),
        matching: find.byType(Scrollable),
      );
      if (scrollable.evaluate().isNotEmpty) {
        await tester.drag(scrollable.first, const Offset(0, -400));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'scroll ${zone.id}');
      }

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('player_editor_focus_overlay')),
        findsNothing,
      );
      expect(tester.takeException(), isNull, reason: 'close ${zone.id}');
    }
  });

  testWidgets(
    'focus overlay supports individual swipe, resize, relocate, remove and add buttons',
    (tester) async {
      final harness = _Harness();
      await _openEditor(tester, harness);

      await _openFocusOverlay(tester, PlayerZone.controls);

      // Bottom card shows all 6 unapplied extra buttons.
      for (final id in extraActionElementIds) {
        expect(
          find.byKey(Key('player_editor_add_el_${id.id}')),
          findsOneWidget,
          reason: '${id.id} should be available',
        );
      }

      // Select Previous and swipe horizontally: only Previous changes.
      await _swipeFocusElement(
        tester,
        MobilePlayerElementId.previous,
        times: 1,
      );

      // Select Play/Pause and shrink it using the element corner grip.
      await tester.tap(
        find.byKey(const Key('player_editor_focus_el_play_pause')),
      );
      await tester.pumpAndSettle();
      final playBefore = tester.getRect(
        find.byKey(const Key('player_editor_focus_el_play_pause')),
      );
      final corner = find.byKey(const Key('player_editor_focus_element_corner'));
      expect(corner.hitTestable(), findsOneWidget);
      final resizeDrag = await tester.startGesture(tester.getCenter(corner));
      await resizeDrag.moveBy(const Offset(-48, 0));
      await tester.pump();
      await resizeDrag.up();
      await tester.pumpAndSettle();
      final playAfter = tester.getRect(
        find.byKey(const Key('player_editor_focus_el_play_pause')),
      );
      expect(playAfter.width, lessThan(playBefore.width - 24));

      // Long-press relocate Next into the newly freed space left of Next.
      final nextFinder = find.byKey(const Key('player_editor_focus_el_next'));
      final nextBefore = tester.getRect(nextFinder);
      final moveDrag = await tester.startGesture(nextBefore.center);
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
      await moveDrag.moveBy(const Offset(-32, 0));
      await tester.pump();
      await moveDrag.up();
      await tester.pumpAndSettle();
      final nextAfter = tester.getRect(nextFinder);
      expect(
        nextAfter.left,
        lessThan(nextBefore.left - 8),
        reason: 'playBefore=$playBefore playAfter=$playAfter nextBefore=$nextBefore nextAfter=$nextAfter',
      );

      // Remove Previous -> it appears in "Add new buttons".
      await tester.tap(
        find.byKey(const Key('player_editor_focus_el_previous')),
      );
      await tester.pumpAndSettle();
      await _tapFocusOption(tester, 'player_editor_focus_remove');
      expect(
        find.byKey(const Key('player_editor_add_el_previous')),
        findsOneWidget,
      );

      // Add Shuffle -> disappears from Controls and Bottom menus.
      await _tapFocusOption(tester, 'player_editor_add_el_shuffle');
      expect(
        find.byKey(const Key('player_editor_add_el_shuffle')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('player_editor_focus_el_shuffle')),
        findsOneWidget,
      );

      // Close Controls, open Bottom -> Shuffle is gone, Previous is listed; add Download.
      await tester.tapAt(const Offset(4, 20));
      await tester.pumpAndSettle();
      await _openFocusOverlay(tester, PlayerZone.bottom);
      expect(
        find.byKey(const Key('player_editor_add_el_shuffle')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('player_editor_add_el_previous')),
        findsOneWidget,
      );
      await _tapFocusOption(tester, 'player_editor_add_el_download');
      await tester.tapAt(const Offset(4, 20));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('player_editor_done')));
      await tester.pumpAndSettle();
      final saved = harness.notifier.savedNormal!;
      expect(
        saved[MobilePlayerElementId.previous].visible,
        isFalse,
      );
      expect(
        saved[MobilePlayerElementId.playPause].variant,
        PlayerElementVariants.playCapsule,
      );
      expect(
        saved[MobilePlayerElementId.next].variant,
        PlayerElementVariants.navDarkCircle,
      );
      expect(saved[MobilePlayerElementId.shuffle].visible, isTrue);
      expect(saved[MobilePlayerElementId.download].visible, isTrue);
    },
  );

  testWidgets(
    'normal and lyrics scenes sync bidirectionally without clobbering edits',
    (tester) async {
      final harness = _Harness();
      await _openEditor(tester, harness);

      // Edit Normal: add Shuffle to Controls, badge title.
      await _openFocusOverlay(tester, PlayerZone.controls);
      await _tapFocusOption(tester, 'player_editor_add_el_shuffle');
      await tester.tapAt(const Offset(4, 20));
      await tester.pumpAndSettle();
      await _openFocusOverlay(tester, PlayerZone.data);
      await _swipeFocusElement(
        tester,
        MobilePlayerElementId.title,
        times: 1,
        left: false,
      );
      await tester.tapAt(const Offset(4, 20));
      await tester.pumpAndSettle();

      // Switch to Lyrics -> Shuffle is synced, lyrics panel is present.
      await tester.tap(find.byKey(const Key('player_editor_lyrics_target')));
      await tester.pumpAndSettle();
      await _openFocusOverlay(tester, PlayerZone.controls);
      expect(
        find.byKey(const Key('player_editor_focus_el_shuffle')),
        findsOneWidget,
      );
      // Edit shared zone inside Lyrics: add Download.
      await _tapFocusOption(tester, 'player_editor_add_el_download');
      await tester.tapAt(const Offset(4, 20));
      await tester.pumpAndSettle();

      // Edit Lyrics-only panel variant.
      await _openFocusOverlay(tester, PlayerZone.lyricsPanel);
      await _swipeFocusElement(
        tester,
        MobilePlayerElementId.lyricsPanel,
        times: 1,
      );
      await tester.tapAt(const Offset(4, 20));
      await tester.pumpAndSettle();

      // Switch back to Normal -> Download synced, titleBadge preserved.
      await tester.tap(find.byKey(const Key('player_editor_lyrics_target')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('player_editor_done')));
      await tester.pumpAndSettle();

      final savedNormal = harness.notifier.savedNormal!;
      final savedLyrics = harness.notifier.savedLyrics!;
      expect(savedNormal[MobilePlayerElementId.shuffle].visible, isTrue);
      expect(savedNormal[MobilePlayerElementId.download].visible, isTrue);
      expect(
        savedNormal[MobilePlayerElementId.title].variant,
        PlayerElementVariants.titleBadge,
      );
      expect(savedLyrics[MobilePlayerElementId.shuffle].visible, isTrue);
      expect(savedLyrics[MobilePlayerElementId.download].visible, isTrue);
      expect(
        savedLyrics[MobilePlayerElementId.lyricsPanel].variant,
        PlayerElementVariants.lyricsPanelCompact,
      );
    },
  );

  testWidgets('corner grip resizes 1:1 with anchored left edge and expands back', (
    tester,
  ) async {
    final harness = _Harness();
    await _openEditor(tester, harness);

    await _enterResizeMode(tester, PlayerZone.controls);
    final before = tester.getRect(_zone(PlayerZone.controls));
    final grip = find.byKey(const Key('player_editor_zone_corner'));

    // Shrink horizontally by ~64 dp: left stays anchored, width drops ~64 (not 128).
    final shrink = await tester.startGesture(tester.getCenter(grip));
    await shrink.moveBy(const Offset(-64, 0));
    await tester.pump();
    final mid = tester.getRect(_zone(PlayerZone.controls));
    expect(mid.left, closeTo(before.left, 1.0));
    expect(before.width - mid.width, closeTo(64, 16));
    await shrink.up();
    await tester.pumpAndSettle();

    // Expand back toward full width: width grows smoothly toward before.width.
    final expand = await tester.startGesture(tester.getCenter(grip));
    await expand.moveBy(const Offset(64, 0));
    await tester.pump();
    await expand.up();
    await tester.pumpAndSettle();
    final after = tester.getRect(_zone(PlayerZone.controls));
    expect(after.width, greaterThan(mid.width + 32));
    expect(after.width, closeTo(before.width, 16));
  });

  testWidgets(
    'small zone drag nudges persist without snap-back and reordering still works',
    (tester) async {
      final harness = _Harness();
      await _openEditor(tester, harness);

      // Shrink artwork to create vertical open space, then nudge data slightly up.
      await _enterResizeMode(tester, PlayerZone.artwork);
      final artGrip = find.byKey(const Key('player_editor_zone_corner'));
      final shrink = await tester.startGesture(tester.getCenter(artGrip));
      await shrink.moveBy(const Offset(-80, -80));
      await tester.pump();
      await shrink.up();
      await tester.pumpAndSettle();

      // Shrink controls so we can test horizontal nudge too.
      await _enterResizeMode(tester, PlayerZone.controls);
      final ctlGrip = find.byKey(const Key('player_editor_zone_corner'));
      final shrinkCtl = await tester.startGesture(tester.getCenter(ctlGrip));
      await shrinkCtl.moveBy(const Offset(-80, 0));
      await tester.pump();
      await shrinkCtl.up();
      await tester.pumpAndSettle();

      final ctlBefore = tester.getRect(_zone(PlayerZone.controls));
      // Small horizontal nudge (+40 dp) must NOT snap back.
      final nudgeH = await tester.startGesture(ctlBefore.center);
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
      await nudgeH.moveBy(const Offset(40, 0));
      await tester.pump();
      await nudgeH.up();
      await tester.pumpAndSettle();
      final ctlAfterH = tester.getRect(_zone(PlayerZone.controls));
      expect(ctlAfterH.left, greaterThan(ctlBefore.left + 20));

      // Small vertical nudge of bottom zone into the top open space? First make gap above artwork.
      final artBefore = tester.getRect(_zone(PlayerZone.artwork));
      final nudgeV = await tester.startGesture(artBefore.center);
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
      await nudgeV.moveBy(const Offset(0, -32));
      await tester.pump();
      await nudgeV.up();
      await tester.pumpAndSettle();
      final artAfterV = tester.getRect(_zone(PlayerZone.artwork));
      expect(artAfterV.top, lessThan(artBefore.top - 16));

      // Even after custom positions, dragging slider above controls still reorders!
      final sliderRect = tester.getRect(_zone(PlayerZone.slider));
      final controlsRect = tester.getRect(_zone(PlayerZone.controls));
      final reorder = await tester.startGesture(sliderRect.center);
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
      await reorder.moveTo(controlsRect.center - const Offset(0, 12));
      await tester.pump();
      await reorder.up();
      await tester.pumpAndSettle();
      expect(
        _zoneTop(tester, PlayerZone.slider),
        lessThan(_zoneTop(tester, PlayerZone.controls)),
      );
    },
  );

  testWidgets('empty layout and zone picker fit at 320 dp and 200% text', (
    tester,
  ) async {
    tester.platformDispatcher.localeTestValue = const Locale('ru');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _openEditor(tester, _Harness(), size: const Size(320, 568));
    await tester.tap(find.byKey(const Key('player_editor_pill_clear')));
    await tester.pumpAndSettle();
    final card = find.byKey(const Key('player_editor_empty_state'));
    final toolbar = find.byKey(const Key('player_editor_pill_drag'));
    expect(tester.getRect(card).overlaps(tester.getRect(toolbar)), isFalse);
    await tester.tap(find.byKey(const Key('player_editor_empty_add')));
    await tester.pumpAndSettle();
    final tile = find.byKey(const Key('player_editor_zone_tile_artwork'));
    expect(tester.getSize(tile).width, greaterThan(120));
    final controls = find.byKey(const Key('player_editor_zone_tile_controls'));
    await tester.ensureVisible(controls);
    await tester.pumpAndSettle();
    final label = find.descendant(of: controls, matching: find.byType(Text));
    final paragraph = tester.renderObject<RenderParagraph>(label);
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(
        baseOffset: 0,
        extentOffset: paragraph.text.toPlainText().length,
      ),
    );
    expect(boxes.map((box) => box.top).toSet(), hasLength(1));
    expect(paragraph.didExceedMaxLines, isFalse);
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(_zone(PlayerZone.artwork), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('rebuilding both scenes shows lyrics only with their panel', (
    tester,
  ) async {
    final harness = _Harness();
    await _openEditor(tester, harness);
    Future<void> tap(String key) async {
      final target = find.byKey(Key('player_editor_$key'));
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap('pill_clear');
    await tap('empty_add');
    await tap('scene_lyrics');
    expect(find.byType(PlayerLyricsField), findsOneWidget);
    await tap('pill_clear');
    expect(find.byKey(const Key('player_editor_empty_state')), findsOneWidget);
    expect(find.byType(PlayerLyricsField), findsNothing);
    expect(find.byKey(const Key('player_layout_hidden_lyrics')), findsNothing);
    await tap('pill_undo');
    expect(find.byType(PlayerLyricsField), findsOneWidget);
    await tap('pill_redo');
    expect(find.byType(PlayerLyricsField), findsNothing);

    await tap('empty_add');
    await tap('zone_tile_controls');
    await tap('pill_add');
    await tap('zone_tile_data');
    expect(find.byType(PlayerLyricsField), findsNothing);
    expect(_zone(PlayerZone.data), findsOneWidget);
    await tap('done');
    expect(harness.notifier.writes, 0);
    await tap('pill_add');
    await tap('zone_tile_lyrics_panel');
    expect(find.byType(PlayerLyricsField), findsOneWidget);
    await tap('pill_add');
    await tap('scene_player');
    expect(_zone(PlayerZone.controls), findsOneWidget);
    expect(find.byType(PlayerLyricsField), findsNothing);
    await tap('pill_add');
    await tap('zone_tile_artwork');
    await tap('done');
    expect(harness.notifier.writes, 1);
    final normal = harness.notifier.savedNormal!;
    final lyrics = harness.notifier.savedLyrics!;
    expect(normal[MobilePlayerElementId.artwork].visible, isTrue);
    expect(normal[MobilePlayerElementId.lyricsPanel].visible, isFalse);
    expect(lyrics[MobilePlayerElementId.lyricsPanel].visible, isTrue);
    for (final layout in [normal, lyrics]) {
      expect(layout[MobilePlayerElementId.playPause].visible, isTrue);
      expect(layout[MobilePlayerElementId.track].visible, isFalse);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('clear all button empties canvas, undo restores, and save validates', (
    tester,
  ) async {
    final harness = _Harness();
    await _openEditor(tester, harness);

    await tester.tap(find.byKey(const Key('player_editor_pill_clear')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('player_editor_empty_state')), findsOneWidget);
    expect(_zone(PlayerZone.controls), findsNothing);

    // Attempting to save empty layout shows validation error and does not write.
    await tester.tap(find.byKey(const Key('player_editor_done')));
    await tester.pumpAndSettle();
    expect(harness.notifier.writes, 0);

    // Undo restores all zones.
    await tester.tap(find.byKey(const Key('player_editor_pill_undo')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('player_editor_empty_state')), findsNothing);
    expect(_zone(PlayerZone.controls), findsOneWidget);

    // Clear again and rebuild Controls from the empty-state Add button.
    await tester.tap(find.byKey(const Key('player_editor_pill_clear')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('player_editor_empty_add')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('player_editor_zone_tile_controls')));
    await tester.pumpAndSettle();
    expect(_zone(PlayerZone.controls), findsOneWidget);
  });
}
