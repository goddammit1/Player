import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:player/core/lyrics/lyrics.dart';
import 'package:player/core/lyrics/lyrics_draft.dart';
import 'package:player/core/lyrics/lyrics_providers.dart';
import 'package:player/core/lyrics/lyrics_query.dart';
import 'package:player/core/lyrics/lyrics_service.dart';
import 'package:player/core/lyrics/lyrics_timing.dart';
import 'package:player/core/player_service_interface.dart';
import 'package:player/core/providers.dart';
import 'package:player/ui/pages/player/player_lyrics_panel.dart';

import '../setup/test_harness.dart';
import '../support/fake_lyrics_overrides.dart';

const _item = MediaItem(
  id: 't1',
  title: 'Song',
  artist: 'Artist',
  duration: Duration(seconds: 200),
);

class _FakePlayer implements PlayerServiceInterface {
  final _positions = StreamController<Duration>.broadcast();
  final _playing = StreamController<bool>.broadcast();
  final _media = StreamController<MediaItem?>.broadcast();

  final List<Duration> seeks = <Duration>[];

  @override
  Stream<Duration> get positionStream => _positions.stream;

  @override
  Stream<bool> get playingStream => _playing.stream;

  @override
  Stream<MediaItem?> get mediaItem => _media.stream;

  @override
  MediaItem? get mediaItemValue => null;

  @override
  Future<void> seek(Duration position) async {
    seeks.add(position);
  }

  @override
  Future<void> play() async {}

  @override
  Future<void> pause() async {}

  Future<void> dispose() async {
    await _positions.close();
    await _playing.close();
    await _media.close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _CountingRepository implements LyricsRepository {
  _CountingRepository(this.result);

  final LyricsFetchResult result;
  int calls = 0;

  @override
  Future<LyricsFetchResult> fetch(LyricsQuery query) async {
    calls++;
    return result;
  }
}

/// Подмена сервиса для редактора: мгновенный notFound без сети.
class _FakeLyricsService extends LyricsService {
  @override
  Future<LyricsFetchResult> fetch(LyricsQuery query) async =>
      const LyricsFetchResult.notFound();
}

class _PendingRepository implements LyricsRepository {
  final Completer<LyricsFetchResult> _completer = Completer();

  @override
  Future<LyricsFetchResult> fetch(LyricsQuery query) => _completer.future;

  void complete(LyricsFetchResult result) => _completer.complete(result);
}

Widget _host(
  Widget child, {
  required FakeLyricsOverrides overrides,
  List<Override> extra = const <Override>[],
}) {
  return ProviderScope(
    overrides: <Override>[
      lyricsOverridesProvider.overrideWithValue(overrides),
      // Редактор, открытый из состояния «не найдено», не должен уходить
      // в сеть: отдаём мгновенный notFound.
      lyricsServiceProvider.overrideWithValue(_FakeLyricsService()),
      // Настройки внешнего вида не должны лезть в БД в widget-тесте.
      lyricsTextSizeProvider.overrideWith(
        (ref) => LyricsTextSizeNotifier(initialState: LyricsTextSize.medium),
      ),
      lyricsTextWeightProvider.overrideWith(
        (ref) =>
            LyricsTextWeightNotifier(initialState: LyricsTextWeight.normal),
      ),
      lyricsGradientEnabledProvider.overrideWith(
        (ref) => LyricsGradientEnabledNotifier(initialState: true),
      ),
      lyricsBlurEnabledProvider.overrideWith(
        (ref) => LyricsBlurEnabledNotifier(initialState: true),
      ),
      vibrationEnabledProvider.overrideWith(
        (ref) => VibrationNotifier.seeded(true),
      ),
      lyricsSyncReactionProvider.overrideWith(
        (ref) => LyricsSyncReactionNotifier(initialState: 250),
      ),
      lyricsTimingProvider.overrideWith(
        (ref) => LyricsTimingNotifier.seeded(
          const LyricsTimingState(output: AudioOutputKind.wired),
        ),
      ),
      ...extra,
    ],
    child: MaterialApp(
      home: Scaffold(
        body: Center(child: SizedBox(width: 400, height: 600, child: child)),
      ),
    ),
  );
}

Lyrics _plain(String text) {
  return Lyrics(
    lines: <LyricsLine>[LyricsLine(time: Duration.zero, text: text)],
    synced: false,
  );
}

LyricsDraft _timed(String text) {
  return LyricsDraft(
    lines: <LyricsDraftLine>[
      LyricsDraftLine(id: 'l1', text: text, time: const Duration(seconds: 2)),
    ],
  );
}

LyricsDraft _untimed(List<String> lines) {
  return LyricsDraft(
    lines: <LyricsDraftLine>[
      for (var i = 0; i < lines.length; i++)
        LyricsDraftLine(id: 'l$i', text: lines[i]),
    ],
  );
}

Future<void> _pumpAsync(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

/// Ограниченные pumping'и вместо pumpAndSettle: в панели живут пружинные
/// анимации строк, из-за которых pumpAndSettle может не завершиться.
Future<void> _pumpBounded(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  TestHarness.ensureInitialized();
  setUp(() async => await TestHarness.setUpDb());
  tearDown(() async => await TestHarness.tearDownDb());

  testWidgets('override показывается без обращения к сервису', (tester) async {
    final player = _FakePlayer();
    addTearDown(player.dispose);
    final overrides = FakeLyricsOverrides();
    addTearDown(overrides.dispose);
    overrides.seed(_item.id, _timed('Edited line'));
    final service = _CountingRepository(
      LyricsFetchResult.ok(_plain('Original')),
    );
    final semantics = tester.ensureSemantics();

    await tester.pumpWidget(
      _host(
        PlayerLyricsField(
          colors: AppColors.fixed,
          item: _item,
          player: player,
          service: service,
        ),
        overrides: overrides,
      ),
    );
    await _pumpAsync(tester);

    expect(find.bySemanticsLabel('Edited line'), findsOneWidget);
    expect(find.bySemanticsLabel('Original'), findsNothing);
    expect(service.calls, 0);
    semantics.dispose();
  });

  testWidgets('кнопка скрыта при загрузке и предлагает редактор при notFound', (
    tester,
  ) async {
    final player = _FakePlayer();
    addTearDown(player.dispose);
    final overrides = FakeLyricsOverrides();
    addTearDown(overrides.dispose);
    final service = _PendingRepository();

    await tester.pumpWidget(
      _host(
        PlayerLyricsField(
          colors: AppColors.fixed,
          item: _item,
          player: player,
          service: service,
        ),
        overrides: overrides,
      ),
    );
    await tester.pump();

    expect(find.byKey(const Key('lyrics_action_button')), findsNothing);

    service.complete(const LyricsFetchResult.notFound());
    await _pumpAsync(tester);

    expect(find.text('Not found'), findsOneWidget);
    expect(find.byKey(const Key('lyrics_action_button')), findsOneWidget);
    expect(find.text('Add lyrics'), findsOneWidget);

    await tester.tap(find.byKey(const Key('lyrics_action_button')));
    await _pumpBounded(tester);
    expect(find.byKey(const Key('lyrics_save_button')), findsOneWidget);
  });

  testWidgets('synced-текст: кнопка скрыта до прокрутки', (tester) async {
    final player = _FakePlayer();
    addTearDown(player.dispose);
    final overrides = FakeLyricsOverrides();
    addTearDown(overrides.dispose);
    overrides.seed(
      _item.id,
      LyricsDraft(
        lines: <LyricsDraftLine>[
          LyricsDraftLine(
            id: 'l1',
            text: 'Edited line 1',
            time: const Duration(seconds: 2),
          ),
          LyricsDraftLine(
            id: 'l2',
            text: 'Edited line 2',
            time: const Duration(seconds: 8),
          ),
        ],
      ),
    );

    await tester.pumpWidget(
      _host(
        PlayerLyricsField(
          colors: AppColors.fixed,
          item: _item,
          player: player,
          service: _CountingRepository(const LyricsFetchResult.notFound()),
          seekIgnoreWindow: Duration.zero,
        ),
        overrides: overrides,
      ),
    );
    await _pumpAsync(tester);

    final gate = find.byKey(const Key('lyrics_action_gate'));
    expect(tester.widget<IgnorePointer>(gate).ignoring, isTrue);

    await tester.drag(find.byType(ListView), const Offset(0, -80));
    await tester.pump(const Duration(milliseconds: 250));

    expect(tester.widget<IgnorePointer>(gate).ignoring, isFalse);
  });

  testWidgets('тап по строке в блюре ставит время и сохраняет', (tester) async {
    final player = _FakePlayer();
    addTearDown(player.dispose);
    final overrides = FakeLyricsOverrides();
    addTearDown(overrides.dispose);
    overrides.seed(_item.id, _untimed(<String>['First', 'Second']));
    final semantics = tester.ensureSemantics();

    await tester.pumpWidget(
      _host(
        PlayerLyricsField(
          colors: AppColors.fixed,
          item: _item,
          player: player,
          service: _CountingRepository(const LyricsFetchResult.notFound()),
          seekIgnoreWindow: Duration.zero,
        ),
        overrides: overrides,
      ),
    );
    await _pumpAsync(tester);

    await tester.tap(find.byKey(const Key('lyrics_action_button')));
    await _pumpBounded(tester);

    expect(find.text('Done'), findsOneWidget);
    expect(find.text('0 / 2'), findsOneWidget);

    // В тесте окно игнорирования позиции обнулено.
    player._positions.add(const Duration(seconds: 10));
    await tester.pump();

    final target = find.bySemanticsLabel('First, tap when this line starts');
    expect(target, findsOneWidget);
    await tester.tap(target);
    await _pumpBounded(tester);

    final draft = (await overrides.load(_item.id))!;
    expect(draft.lines.first.time, const Duration(milliseconds: 9750));
    expect(draft.lines.last.time, isNull);
    expect(find.text('1 / 2'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('Undo откатывает строку и отматывает время', (tester) async {
    final player = _FakePlayer();
    addTearDown(player.dispose);
    final overrides = FakeLyricsOverrides();
    addTearDown(overrides.dispose);
    overrides.seed(
      _item.id,
      LyricsDraft(
        lines: <LyricsDraftLine>[
          LyricsDraftLine(
            id: 'l0',
            text: 'First',
            time: const Duration(seconds: 5),
          ),
          const LyricsDraftLine(id: 'l1', text: 'Second'),
        ],
      ),
    );
    final semantics = tester.ensureSemantics();

    await tester.pumpWidget(
      _host(
        PlayerLyricsField(
          colors: AppColors.fixed,
          item: _item,
          player: player,
          service: _CountingRepository(const LyricsFetchResult.notFound()),
          seekIgnoreWindow: Duration.zero,
        ),
        overrides: overrides,
      ),
    );
    await _pumpAsync(tester);

    await tester.tap(find.byKey(const Key('lyrics_action_button')));
    await _pumpBounded(tester);
    player._positions.add(const Duration(seconds: 10));
    await tester.pump();
    await tester.tap(
      find.bySemanticsLabel('Second, tap when this line starts'),
    );
    await _pumpBounded(tester);

    await tester.tap(find.byKey(const Key('lyrics_sync_undo_button')));
    await _pumpBounded(tester);

    final draft = (await overrides.load(_item.id))!;
    expect(draft.lines.last.time, isNull);
    expect(player.seeks.last, const Duration(seconds: 5));
    expect(find.text('1 / 2'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('интерлюдия в sync видна как цель с тремя точками', (
    tester,
  ) async {
    final player = _FakePlayer();
    addTearDown(player.dispose);
    final overrides = FakeLyricsOverrides();
    addTearDown(overrides.dispose);
    overrides.seed(
      _item.id,
      LyricsDraft(
        lines: <LyricsDraftLine>[
          LyricsDraftLine(
            id: 'l0',
            text: 'First',
            time: const Duration(seconds: 5),
          ),
          const LyricsDraftLine(id: 'l1', text: ''),
          const LyricsDraftLine(id: 'l2', text: 'Third'),
        ],
      ),
    );
    final semantics = tester.ensureSemantics();

    await tester.pumpWidget(
      _host(
        PlayerLyricsField(
          colors: AppColors.fixed,
          item: _item,
          player: player,
          service: _CountingRepository(const LyricsFetchResult.notFound()),
          seekIgnoreWindow: Duration.zero,
        ),
        overrides: overrides,
      ),
    );
    await _pumpAsync(tester);

    await tester.tap(find.byKey(const Key('lyrics_action_button')));
    await _pumpBounded(tester);

    expect(
      find.bySemanticsLabel('Instrumental break, tap when this line starts'),
      findsOneWidget,
    );
    semantics.dispose();
  });
}
