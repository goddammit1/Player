// Widget-тесты lyrics-режима плеера:
//   - PlayerLyricsField: loading / not found / error / instrumental,
//     synced-строки, seek по тапу, plain-текст, гонка смены трека;
//   - PlayerLyricsTrackRow: малый ряд 64×64 + title/artist влево;
//   - lyrics-кнопка PlayerBottomActions: тап пробрасывает onLyricsToggle,
//     null-колбэк (широкая раскладка) — no-op.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';

import 'package:player/core/lyrics/lyrics.dart';
import 'package:player/core/lyrics/lyrics_providers.dart';
import 'package:player/core/lyrics/lyrics_query.dart';
import 'package:player/core/lyrics/lyrics_timing.dart';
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
import 'package:player/ui/pages/player/layout/player_layout_canvas.dart';
import 'package:player/ui/pages/player/player_bottom_actions.dart';
import 'package:player/ui/pages/player/player_lyrics_panel.dart';
import 'package:player/ui/pages/player_page.dart';
import 'package:player/ui/widgets/queue_sheet.dart';

import '../support/fake_lyrics_overrides.dart';

const _item = MediaItem(
  id: 't1',
  title: 'Song',
  artist: 'Artist',
  album: 'Album',
  duration: Duration(seconds: 200),
);

Widget _lyricsHost(
  Widget child, {
  List<Override> overrides = const <Override>[],
}) {
  return ProviderScope(
    overrides: <Override>[
      // Панель теперь читает правки из репозитория. Старые тесты проверяют
      // только загрузку из LyricsRepository — держим её пустой и без БД.
      lyricsOverridesProvider.overrideWithValue(const NoopLyricsOverrides()),
      vibrationEnabledProvider.overrideWith(
        (ref) => VibrationNotifier.seeded(true),
      ),
      ...overrides,
    ],
    child: MaterialApp(
      home: Scaffold(
        body: Center(child: SizedBox(width: 400, height: 600, child: child)),
      ),
    ),
  );
}

Widget _host(Widget child) {
  return MaterialApp(
    home: Scaffold(body: Center(child: child)),
  );
}

/// Заглушка плеера для поля текста: только позиция, playing и seek.
class _FakePlayer implements PlayerServiceInterface {
  final _positions = StreamController<Duration>.broadcast();
  final _playing = StreamController<bool>.broadcast();
  final seeks = <Duration>[];

  @override
  Stream<Duration> get positionStream => _positions.stream;

  @override
  Stream<bool> get playingStream => _playing.stream;

  @override
  Future<void> seek(Duration position) async {
    seeks.add(position);
  }

  void emitPosition(Duration position) => _positions.add(position);

  void emitPlaying(bool playing) => _playing.add(playing);

  Future<void> dispose() async {
    await _positions.close();
    await _playing.close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// Заглушка плеера для кнопок: build читает loopMode и soulseek-стрим.
class _StubPlayer implements PlayerServiceInterface {
  @override
  LoopMode get loopMode => LoopMode.off;

  @override
  Stream<LoopMode> get loopModeStream => const Stream<LoopMode>.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FixedLyricsRepository implements LyricsRepository {
  _FixedLyricsRepository(this.result);

  final LyricsFetchResult result;
  int calls = 0;

  @override
  Future<LyricsFetchResult> fetch(LyricsQuery query) async {
    calls++;
    return result;
  }
}

class _SequenceLyricsRepository implements LyricsRepository {
  _SequenceLyricsRepository(this.results);

  final List<LyricsFetchResult> results;
  int calls = 0;

  @override
  Future<LyricsFetchResult> fetch(LyricsQuery query) async {
    final index = calls < results.length ? calls : results.length - 1;
    calls++;
    return results[index];
  }
}

class _PendingLyricsRepository implements LyricsRepository {
  final Map<String, Completer<LyricsFetchResult>> _pending = {};
  final List<String> requestedTitles = [];

  @override
  Future<LyricsFetchResult> fetch(LyricsQuery query) {
    final title = query.title ?? '';
    requestedTitles.add(title);
    return (_pending[title] ??= Completer<LyricsFetchResult>()).future;
  }

  void complete(String title, LyricsFetchResult result) {
    _pending[title]!.complete(result);
  }
}

Lyrics _syncedLyrics({
  String first = 'First line',
  String second = 'Second line',
  String third = 'Third line',
}) {
  return Lyrics(
    lines: [
      LyricsLine(time: Duration.zero, text: first),
      LyricsLine(time: const Duration(seconds: 10), text: second),
      LyricsLine(time: const Duration(seconds: 20), text: third),
    ],
    synced: true,
    provider: 'test',
  );
}

Future<void> _pumpAsync(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
}

// ─────────────────────────────────────────────────────────────────────
//  Харнесс PlayerContent: пользовательская раскладка и морф обложки
// ─────────────────────────────────────────────────────────────────────

const _contentItem = MediaItem(
  id: 'content-track',
  title: 'Song',
  artist: 'Artist',
  duration: Duration(seconds: 200),
);

/// 1×1 PNG: обложке достаточно существующего файла — в fake-async зоне
/// картинка не декодируется, но `_artworkFor` уже возвращает провайдер.
final _coverBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAAXNSR0IArs4c6QAA'
  'AARnQU1BAACxjwv8YQUAAAAJcEhZcwAADsMAAA7DAcdvqGQAAAANSURBVBhXY/j///9/'
  'AAn7A/0FQ0XKAAAAAElFTkSuQmCC',
);

const _flightKey = Key('player_lyrics_art_flight');

/// Минимальный плеер для [PlayerContent]: item + playback/duration.
class _ContentPlayer implements PlayerServiceInterface {
  _ContentPlayer(this._item);

  final MediaItem _item;
  final _position = StreamController<Duration>.broadcast();
  final _duration = StreamController<Duration?>.broadcast();
  final _state = StreamController<PlaybackState>.broadcast();
  final _loop = StreamController<LoopMode>.broadcast();
  final _queue = StreamController<List<Track>>.broadcast();
  final _index = StreamController<int>.broadcast();

  // На mediaItem подписаны и PlayerContent, и шапка очереди: каждому
  // чтению — свой одноразовый поток с текущим треком.
  @override
  Stream<MediaItem?> get mediaItem => Stream<MediaItem?>.value(_item);

  @override
  Stream<PlaybackState> get playbackState => _state.stream;

  @override
  Stream<bool> get playingStream => _state.stream.map((state) => state.playing);

  @override
  Stream<Duration> get positionStream => _position.stream;

  @override
  Stream<Duration?> get durationStream => _duration.stream;

  @override
  Stream<LoopMode> get loopModeStream => _loop.stream;

  @override
  LoopMode get loopMode => LoopMode.off;

  // QueueSheet монтируется вместе с контентом: очередь пустая. Шторка
  // подписывается на очередь дважды (заголовок и список) — потоки broadcast.
  @override
  List<Track> get trackQueue => const [];

  @override
  Stream<List<Track>> get trackQueueStream => _queue.stream;

  @override
  int get currentIndex => 0;

  @override
  Stream<int> get currentIndexStream => _index.stream;

  @override
  Future<void> seek(Duration position) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;

  Future<void> dispose() async {
    await _position.close();
    await _duration.close();
    await _state.close();
    await _loop.close();
    await _queue.close();
    await _index.close();
  }
}

class _NotFoundLyricsService extends LyricsService {
  @override
  Future<LyricsFetchResult> fetch(LyricsQuery query) async =>
      const LyricsFetchResult.notFound();
}

class _MorphingOverlayStyle extends PlayerOverlayAnimationNotifier {
  _MorphingOverlayStyle() {
    state = PlayerOverlayAnimation.morphing;
  }
}

class _SeededLayouts extends MobilePlayerLayoutNotifier {
  _SeededLayouts(MobilePlayerLayoutConfig config)
    : super(initialState: config.layout) {
    state = MobilePlayerLayoutState(
      configs: [config],
      activeId: config.id,
      loaded: true,
      hasStoredLayout: true,
    );
  }
}

/// Сцена из зон: те же 24-dp зазоры, что у редактора.
MobilePlayerLayout _zoneLayout({required bool lyrics}) {
  return PlayerZoneComposer.compose(
    PlayerZoneState.defaults(lyrics: lyrics),
    const PlayerZoneMetrics(
      contentWidth: 312,
      availableHeight: 720,
      dataHeight: 0,
    ),
    lyrics: lyrics,
  ).layout;
}

/// Видимая часть обложки: `PlayerLayoutArtwork` рисует квадрат по центру
/// слота (та же геометрия, что у замера в `player_page.dart`).
Rect _artworkSquare(Rect frame) {
  final side = frame.width < frame.height ? frame.width : frame.height;
  return Rect.fromCenter(center: frame.center, width: side, height: side);
}

Widget _contentHost({
  required _ContentPlayer player,
  required MobilePlayerLayoutConfig config,
}) {
  return ProviderScope(
    overrides: <Override>[
      playerServiceProvider.overrideWithValue(player),
      lyricsServiceProvider.overrideWithValue(_NotFoundLyricsService()),
      lyricsOverridesProvider.overrideWithValue(const NoopLyricsOverrides()),
      mobilePlayerLayoutProvider.overrideWith((ref) => _SeededLayouts(config)),
      playerOverlayAnimationProvider.overrideWith(
        (ref) => _MorphingOverlayStyle(),
      ),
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
      home: const Scaffold(body: PlayerContent()),
    ),
  );
}

void main() {
  group('PlayerLyricsField: состояния', () {
    testWidgets('loading до ответа сервиса', (tester) async {
      final player = _FakePlayer();
      addTearDown(player.dispose);
      final repo = _PendingLyricsRepository();

      await tester.pumpWidget(
        _lyricsHost(
          PlayerLyricsField(
            colors: AppColors.fixed,
            item: _item,
            player: player,
            service: repo,
          ),
        ),
      );

      expect(find.text('Searching for lyrics…'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      repo.complete('Song', const LyricsFetchResult.notFound());
      await _pumpAsync(tester);
      expect(find.text('Not found'), findsOneWidget);
    });

    testWidgets('фолбек: плитка с нотой и «Not found»', (tester) async {
      final player = _FakePlayer();
      addTearDown(player.dispose);
      final repo = _FixedLyricsRepository(const LyricsFetchResult.notFound());

      await tester.pumpWidget(
        _lyricsHost(
          PlayerLyricsField(
            colors: AppColors.fixed,
            item: _item,
            player: player,
            service: repo,
          ),
        ),
      );
      await _pumpAsync(tester);

      expect(find.text('Not found'), findsOneWidget);
      expect(find.byIcon(Icons.music_note_rounded), findsOneWidget);
    });

    testWidgets('instrumental-состояние', (tester) async {
      final player = _FakePlayer();
      addTearDown(player.dispose);
      final repo = _FixedLyricsRepository(
        LyricsFetchResult.ok(Lyrics.instrumental(provider: 'LRCLIB')),
      );

      await tester.pumpWidget(
        _lyricsHost(
          PlayerLyricsField(
            colors: AppColors.fixed,
            item: _item,
            player: player,
            service: repo,
          ),
        ),
      );
      await _pumpAsync(tester);

      expect(find.text('Instrumental'), findsOneWidget);
      expect(find.text('This track has no lyrics.'), findsOneWidget);
    });

    testWidgets('ошибка: Retry повторяет запрос', (tester) async {
      final player = _FakePlayer();
      addTearDown(player.dispose);
      final repo = _SequenceLyricsRepository([
        const LyricsFetchResult.error(),
        LyricsFetchResult.ok(_syncedLyrics()),
      ]);
      final semantics = tester.ensureSemantics();

      await tester.pumpWidget(
        _lyricsHost(
          PlayerLyricsField(
            colors: AppColors.fixed,
            item: _item,
            player: player,
            service: repo,
          ),
        ),
      );
      await _pumpAsync(tester);

      expect(find.text("Couldn't load lyrics"), findsOneWidget);
      await tester.tap(find.text('Retry'));
      await _pumpAsync(tester);

      expect(repo.calls, 2);
      expect(find.bySemanticsLabel('First line'), findsOneWidget);
      semantics.dispose();
    });
  });

  group('PlayerLyricsField: synced-текст', () {
    testWidgets('compact lyrics use tighter rows and still seek on tap', (
      tester,
    ) async {
      final player = _FakePlayer();
      addTearDown(player.dispose);
      final repo = _FixedLyricsRepository(
        LyricsFetchResult.ok(_syncedLyrics()),
      );
      final semantics = tester.ensureSemantics();
      Future<void> pumpField({required bool compact}) async {
        await tester.pumpWidget(
          _lyricsHost(
            PlayerLyricsField(
              colors: AppColors.fixed,
              item: _item,
              player: player,
              service: repo,
              compact: compact,
            ),
          ),
        );
        await _pumpAsync(tester);
      }

      await pumpField(compact: false);
      final first = find.bySemanticsLabel('First line');
      final normalHeight = tester.getSize(first).height;
      await pumpField(compact: true);
      expect(tester.getSize(first).height, lessThan(normalHeight));
      await tester.tap(find.bySemanticsLabel('Second line'));
      await tester.pump();
      expect(player.seeks, [const Duration(seconds: 10)]);
      semantics.dispose();
    });

    testWidgets('активная строка помечена selected, тап — seek', (
      tester,
    ) async {
      final player = _FakePlayer();
      addTearDown(player.dispose);
      final repo = _FixedLyricsRepository(
        LyricsFetchResult.ok(_syncedLyrics()),
      );
      final semantics = tester.ensureSemantics();

      await tester.pumpWidget(
        _lyricsHost(
          PlayerLyricsField(
            colors: AppColors.fixed,
            item: _item,
            player: player,
            service: repo,
          ),
        ),
      );
      await _pumpAsync(tester);

      expect(find.bySemanticsLabel('First line'), findsOneWidget);
      expect(find.bySemanticsLabel('Second line'), findsOneWidget);
      expect(find.bySemanticsLabel('Third line'), findsOneWidget);
      expect(
        tester
            .getSemantics(find.bySemanticsLabel('First line'))
            .flagsCollection
            .isSelected
            .toBoolOrNull(),
        isTrue,
      );

      player.emitPosition(const Duration(seconds: 12));
      await tester.pumpAndSettle();

      expect(
        tester
            .getSemantics(find.bySemanticsLabel('Second line'))
            .flagsCollection
            .isSelected
            .toBoolOrNull(),
        isTrue,
      );
      expect(
        tester
            .getSemantics(find.bySemanticsLabel('First line'))
            .flagsCollection
            .isSelected
            .toBoolOrNull(),
        isFalse,
      );

      await tester.tap(find.bySemanticsLabel('Third line'));
      await tester.pump();

      expect(player.seeks, [const Duration(seconds: 20)]);
      semantics.dispose();
    });

    testWidgets('устаревшая позиция после seek не перетирает новую', (
      tester,
    ) async {
      final player = _FakePlayer();
      addTearDown(player.dispose);
      final repo = _FixedLyricsRepository(
        LyricsFetchResult.ok(_syncedLyrics()),
      );
      final semantics = tester.ensureSemantics();

      await tester.pumpWidget(
        _lyricsHost(
          PlayerLyricsField(
            colors: AppColors.fixed,
            item: _item,
            player: player,
            service: repo,
          ),
        ),
      );
      await _pumpAsync(tester);

      player.emitPosition(const Duration(seconds: 12));
      await tester.pumpAndSettle();
      expect(
        tester
            .getSemantics(find.bySemanticsLabel('Second line'))
            .flagsCollection
            .isSelected
            .toBoolOrNull(),
        isTrue,
      );

      await tester.tap(find.bySemanticsLabel('Third line'));
      await tester.pump();

      // seek асинхронный: до прихода новой позиции стрим может доставить
      // событие со старого места — оно должно быть проигнорировано.
      player.emitPosition(const Duration(seconds: 12));
      await tester.pump();

      expect(player.seeks, [const Duration(seconds: 20)]);
      expect(
        tester
            .getSemantics(find.bySemanticsLabel('Third line'))
            .flagsCollection
            .isSelected
            .toBoolOrNull(),
        isTrue,
      );
      semantics.dispose();
    });

    testWidgets('беспроводной вывод сдвигает тайминги на +200 мс', (
      tester,
    ) async {
      final player = _FakePlayer();
      addTearDown(player.dispose);
      final repo = _FixedLyricsRepository(
        LyricsFetchResult.ok(_syncedLyrics()),
      );
      final semantics = tester.ensureSemantics();

      await tester.pumpWidget(
        _lyricsHost(
          PlayerLyricsField(
            colors: AppColors.fixed,
            item: _item,
            player: player,
            service: repo,
          ),
          overrides: [
            lyricsTimingProvider.overrideWith(
              (ref) => LyricsTimingNotifier.seeded(
                const LyricsTimingState(output: AudioOutputKind.wireless),
              ),
            ),
          ],
        ),
      );
      await _pumpAsync(tester);

      // Реальная позиция 10.10 с → с учётом −200 мс активна ещё первая строка.
      player.emitPosition(const Duration(milliseconds: 10100));
      await tester.pumpAndSettle();
      expect(
        tester
            .getSemantics(find.bySemanticsLabel('First line'))
            .flagsCollection
            .isSelected
            .toBoolOrNull(),
        isTrue,
      );

      // 10.30 с → эффективная позиция 10.10 с, активна вторая строка.
      player.emitPosition(const Duration(milliseconds: 10300));
      await tester.pumpAndSettle();
      expect(
        tester
            .getSemantics(find.bySemanticsLabel('Second line'))
            .flagsCollection
            .isSelected
            .toBoolOrNull(),
        isTrue,
      );
      semantics.dispose();
    });

    testWidgets(
      'цвет строки берётся из палитры: активный primary, остальные secondary',
      (tester) async {
        final player = _FakePlayer();
        addTearDown(player.dispose);
        final repo = _FixedLyricsRepository(
          LyricsFetchResult.ok(_syncedLyrics()),
        );

        await tester.pumpWidget(
          _lyricsHost(
            PlayerLyricsField(
              colors: AppColors.fixed,
              item: _item,
              player: player,
              service: repo,
            ),
          ),
        );
        await _pumpAsync(tester);

        final painters = tester
            .widgetList<CustomPaint>(find.byType(CustomPaint))
            .map((widget) => widget.painter)
            .whereType<CustomPainter>()
            .toList();
        final active = painters.firstWhere(
          (painter) => (painter as dynamic).active == true,
        );
        final inactive = painters.firstWhere(
          (painter) => (painter as dynamic).active == false,
        );

        expect((active as dynamic).color, AppColors.fixed.textPrimary);
        expect(
          (inactive as dynamic).inactiveColor,
          AppColors.fixed.textSecondary,
        );
        expect((active as dynamic).gradientEnabled, isTrue);
      },
    );

    testWidgets('настройки: градиент и блюр можно выключить', (tester) async {
      final player = _FakePlayer();
      addTearDown(player.dispose);
      final repo = _FixedLyricsRepository(
        LyricsFetchResult.ok(_syncedLyrics()),
      );

      await tester.pumpWidget(
        _lyricsHost(
          PlayerLyricsField(
            colors: AppColors.fixed,
            item: _item,
            player: player,
            service: repo,
          ),
          overrides: [
            lyricsGradientEnabledProvider.overrideWith(
              (ref) => LyricsGradientEnabledNotifier(initialState: false),
            ),
            lyricsBlurEnabledProvider.overrideWith(
              (ref) => LyricsBlurEnabledNotifier(initialState: false),
            ),
          ],
        ),
      );
      await _pumpAsync(tester);

      final painters = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((widget) => widget.painter)
          .whereType<CustomPainter>()
          .toList();
      expect(
        painters.every(
          (p) =>
              (p as dynamic).gradientEnabled == false &&
              (p as dynamic).blurSigma == 0.0,
        ),
        isTrue,
      );
    });

    testWidgets('блюр включён: ближайшие строки получают полную силу', (
      tester,
    ) async {
      final player = _FakePlayer();
      addTearDown(player.dispose);
      final repo = _FixedLyricsRepository(
        LyricsFetchResult.ok(_syncedLyrics()),
      );

      await tester.pumpWidget(
        _lyricsHost(
          PlayerLyricsField(
            colors: AppColors.fixed,
            item: _item,
            player: player,
            service: repo,
          ),
        ),
      );
      await _pumpAsync(tester);

      final sigmas = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((widget) => widget.painter)
          .whereType<CustomPainter>()
          .map((p) => (p as dynamic).blurSigma as double)
          .toList();
      expect(sigmas, contains(1.25));
      expect(sigmas, contains(2.5));
    });

    testWidgets('настройки размера и веса текста применяются к строкам', (
      tester,
    ) async {
      final player = _FakePlayer();
      addTearDown(player.dispose);
      final repo = _FixedLyricsRepository(
        LyricsFetchResult.ok(_syncedLyrics()),
      );

      await tester.pumpWidget(
        _lyricsHost(
          PlayerLyricsField(
            colors: AppColors.fixed,
            item: _item,
            player: player,
            service: repo,
          ),
          overrides: [
            lyricsTextSizeProvider.overrideWith(
              (ref) =>
                  LyricsTextSizeNotifier(initialState: LyricsTextSize.medium),
            ),
            lyricsTextWeightProvider.overrideWith(
              (ref) => LyricsTextWeightNotifier(
                initialState: LyricsTextWeight.highlight,
              ),
            ),
          ],
        ),
      );
      await _pumpAsync(tester);

      final painter = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((widget) => widget.painter)
          .whereType<CustomPainter>()
          .firstWhere((p) => (p as dynamic).active == true);
      expect((painter as dynamic).fontSize, 26);
      final span = (painter as dynamic).getFillPainter().text as TextSpan;
      expect(span.style?.fontWeight, FontWeight.w700);
    });

    testWidgets('центровка активной строки после смены размера текста', (
      tester,
    ) async {
      final player = _FakePlayer();
      addTearDown(player.dispose);
      final lines = List<LyricsLine>.generate(
        30,
        (i) => LyricsLine(
          time: Duration(seconds: i * 10),
          text: 'Line $i',
        ),
      );
      final repo = _FixedLyricsRepository(
        LyricsFetchResult.ok(Lyrics(lines: lines, synced: true)),
      );
      final sizeNotifier = LyricsTextSizeNotifier(
        initialState: LyricsTextSize.small,
      );
      final semantics = tester.ensureSemantics();

      Future<void> expectCentered() async {
        final lineRect = tester.getRect(find.bySemanticsLabel('Line 15'));
        final viewportRect = tester.getRect(find.byType(ShaderMask));
        expect(
          (lineRect.center.dy - viewportRect.center.dy).abs(),
          lessThan(4),
        );
      }

      await tester.pumpWidget(
        _lyricsHost(
          PlayerLyricsField(
            colors: AppColors.fixed,
            item: _item,
            player: player,
            service: repo,
          ),
          overrides: [
            lyricsTextSizeProvider.overrideWith((ref) => sizeNotifier),
          ],
        ),
      );
      await _pumpAsync(tester);
      player.emitPosition(const Duration(seconds: 150));
      await tester.pumpAndSettle();
      await expectCentered();

      sizeNotifier.setForTest(LyricsTextSize.large);
      await tester.pumpAndSettle();
      await expectCentered();
      semantics.dispose();
    });

    testWidgets('позиция до первой строки — активных нет', (tester) async {
      final player = _FakePlayer();
      addTearDown(player.dispose);
      final lyrics = Lyrics(
        lines: const [LyricsLine(time: Duration(seconds: 10), text: 'Later')],
        synced: true,
      );
      final repo = _FixedLyricsRepository(LyricsFetchResult.ok(lyrics));
      final semantics = tester.ensureSemantics();

      await tester.pumpWidget(
        _lyricsHost(
          PlayerLyricsField(
            colors: AppColors.fixed,
            item: _item,
            player: player,
            service: repo,
          ),
        ),
      );
      await _pumpAsync(tester);

      expect(
        tester
            .getSemantics(find.bySemanticsLabel('Later'))
            .flagsCollection
            .isSelected
            .toBoolOrNull(),
        isFalse,
      );
      semantics.dispose();
    });
  });

  group('PlayerLyricsField: plain-текст', () {
    testWidgets('строки видны, тап не делает seek', (tester) async {
      final player = _FakePlayer();
      addTearDown(player.dispose);
      final lyrics = Lyrics(
        lines: const [
          LyricsLine(time: Duration.zero, text: 'Plain one'),
          LyricsLine(time: Duration.zero, text: 'Plain two'),
        ],
        synced: false,
      );
      final repo = _FixedLyricsRepository(LyricsFetchResult.ok(lyrics));
      final semantics = tester.ensureSemantics();

      await tester.pumpWidget(
        _lyricsHost(
          PlayerLyricsField(
            colors: AppColors.fixed,
            item: _item,
            player: player,
            service: repo,
          ),
        ),
      );
      await _pumpAsync(tester);

      expect(find.bySemanticsLabel('Plain one'), findsOneWidget);
      expect(find.bySemanticsLabel('Plain two'), findsOneWidget);
      expect(
        tester
            .getSemantics(find.bySemanticsLabel('Plain one'))
            .flagsCollection
            .isSelected
            .toBoolOrNull(),
        isFalse,
      );

      await tester.tap(find.bySemanticsLabel('Plain one'));
      await tester.pump();
      expect(player.seeks, isEmpty);
      semantics.dispose();
    });
  });

  group('PlayerLyricsField: смена трека', () {
    testWidgets('поздний ответ старого трека не перетирает новый', (
      tester,
    ) async {
      final player = _FakePlayer();
      addTearDown(player.dispose);
      final repo = _PendingLyricsRepository();
      final semantics = tester.ensureSemantics();

      const itemA = MediaItem(
        id: 'a',
        title: 'Song A',
        artist: 'Artist',
        duration: Duration(seconds: 200),
      );
      const itemB = MediaItem(
        id: 'b',
        title: 'Song B',
        artist: 'Artist',
        duration: Duration(seconds: 200),
      );

      await tester.pumpWidget(
        _lyricsHost(
          PlayerLyricsField(
            colors: AppColors.fixed,
            item: itemA,
            player: player,
            service: repo,
          ),
        ),
      );
      await tester.pump();
      expect(repo.requestedTitles, ['Song A']);

      await tester.pumpWidget(
        _lyricsHost(
          PlayerLyricsField(
            colors: AppColors.fixed,
            item: itemB,
            player: player,
            service: repo,
          ),
        ),
      );
      await tester.pump();
      expect(repo.requestedTitles, ['Song A', 'Song B']);

      repo.complete(
        'Song B',
        LyricsFetchResult.ok(
          _syncedLyrics(first: 'B line', second: 'B line 2', third: 'B line 3'),
        ),
      );
      await _pumpAsync(tester);
      expect(find.bySemanticsLabel('B line'), findsOneWidget);

      repo.complete(
        'Song A',
        LyricsFetchResult.ok(
          _syncedLyrics(first: 'A line', second: 'A line 2', third: 'A line 3'),
        ),
      );
      await _pumpAsync(tester);

      expect(find.bySemanticsLabel('B line'), findsOneWidget);
      expect(find.bySemanticsLabel('A line'), findsNothing);
      semantics.dispose();
    });
  });

  group('PlayerLyricsTrackRow', () {
    testWidgets('малый ряд: обложка 64×64 и title/artist', (tester) async {
      final smallArtKey = GlobalKey();
      await tester.pumpWidget(
        _host(
          PlayerLyricsTrackRow(
            smallArtKey: smallArtKey,
            colors: AppColors.fixed,
            title: 'Test title',
            artist: 'Test artist',
          ),
        ),
      );

      expect(find.text('Test title'), findsOneWidget);
      expect(find.text('Test artist'), findsOneWidget);
      final rect = tester.getRect(find.byKey(smallArtKey));
      expect(rect.width, kLyricsSmallArtSize);
      expect(rect.height, kLyricsSmallArtSize);
    });
  });

  group('lyrics-кнопка PlayerBottomActions', () {
    Future<void> pumpActions(
      WidgetTester tester, {
      required VoidCallback? onLyricsToggle,
      bool lyricsActive = false,
    }) async {
      final queueCtrl = QueueSheetController(vsync: tester);
      addTearDown(queueCtrl.dispose);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: PlayerBottomActions(
                player: _StubPlayer(),
                item: const MediaItem(id: 't1', title: 'Song'),
                queueCtrl: queueCtrl,
                colors: AppColors.fixed,
                lyricsActive: lyricsActive,
                onLyricsToggle: onLyricsToggle,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('тап пробрасывает onLyricsToggle', (tester) async {
      var toggles = 0;
      await pumpActions(tester, onLyricsToggle: () => toggles++);
      await tester.tap(find.byIcon(Icons.format_quote_rounded));
      await tester.pump();
      expect(toggles, 1);
    });

    testWidgets('null-колбэк (широкая раскладка) — тап ничего не делает', (
      tester,
    ) async {
      await pumpActions(tester, onLyricsToggle: null);
      // Кнопка отрисовалась и не свалилась; тап безопасен.
      await tester.tap(find.byIcon(Icons.format_quote_rounded));
      await tester.pump();
    });

    testWidgets('lyricsActive: кнопка активна (elevatedHi)', (tester) async {
      await pumpActions(tester, onLyricsToggle: () {}, lyricsActive: true);
      // Заливка кнопки — единственный Material с активным цветом.
      expect(
        find.byWidgetPredicate(
          (w) => w is Material && w.color == AppColors.fixed.elevatedHi,
        ),
        findsOneWidget,
      );
    });

    testWidgets(
      'компактный слот 120x120: текст и иконки синхронизации без overflow',
      (tester) async {
        final player = _FakePlayer();
        addTearDown(player.dispose);
        final repo = _FixedLyricsRepository(
          LyricsFetchResult.ok(_syncedLyrics()),
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              lyricsOverridesProvider.overrideWithValue(
                const NoopLyricsOverrides(),
              ),
              vibrationEnabledProvider.overrideWith(
                (ref) => VibrationNotifier.seeded(true),
              ),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: Center(
                  child: SizedBox(
                    width: 120,
                    height: 120,
                    child: PlayerLyricsField(
                      colors: AppColors.fixed,
                      item: _item,
                      player: player,
                      service: repo,
                      syncRequest: 1,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await _pumpAsync(tester);
        await tester.pump(const Duration(milliseconds: 300));

        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('lyrics_action_button')), findsOneWidget);
        expect(
          find.byKey(const Key('lyrics_sync_undo_button')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('lyrics_sync_progress')), findsNothing);
        expect(
          find.text('Done'),
          findsNothing,
          reason: 'в компактном слоте только иконка',
        );
      },
    );
  });

  group('PlayerContent: морф обложки в пользовательской раскладке', () {
    testWidgets('обложка летит в lyrics-сцену и реверсируется тем же путём', (
      tester,
    ) async {
      final dir = Directory.systemTemp.createTempSync('player_lyrics_morph');
      addTearDown(() => dir.deleteSync(recursive: true));
      final cover = File('${dir.path}${Platform.pathSeparator}cover.png')
        ..writeAsBytesSync(_coverBytes);
      final player = _ContentPlayer(
        _contentItem.copyWith(artUri: Uri.file(cover.path)),
      );
      addTearDown(player.dispose);
      // Обе сцены — из зон (24-dp зазоры): пути штатной ветки здесь нет.
      final config = MobilePlayerLayoutConfig(
        id: 'zones',
        name: '',
        layout: _zoneLayout(lyrics: false),
        lyricsLayout: _zoneLayout(lyrics: true),
      );

      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_contentHost(player: player, config: config));
      await tester.pump();
      await tester.pump();

      final artworkElement = find.byKey(
        const ValueKey('player_layout_element_artwork'),
      );
      Rect slot() => _artworkSquare(tester.getRect(artworkElement));

      final big = slot();
      expect(find.byKey(_flightKey), findsNothing);

      final lyricsButton = find.byKey(const Key('player_bottom_row_lyrics'));
      expect(lyricsButton, findsOneWidget);

      // Посадка полёта — обложка lyrics-сцены (малая карточка ряда).
      await tester.tap(lyricsButton);
      await tester.pumpAndSettle();
      final small = slot();
      expect(find.byKey(_flightKey), findsNothing, reason: 'на f = 1 полёта нет');
      expect(small.width, lessThan(big.width / 2));

      // Назад в плеер: сцена снова одна, обложка на своём слоте.
      await tester.tap(lyricsButton);
      await tester.pumpAndSettle();
      expect(find.byKey(_flightKey), findsNothing);
      expect(slot().center.dx, closeTo(big.center.dx, 0.5));
      expect(slot().center.dy, closeTo(big.center.dy, 0.5));

      // Доля пути вдоль отрезка «большая обложка → малая». Считается по
      // центрам (они совпадают у слота и у летящей копии независимо от
      // того, какой стороной квадрата измерен слот).
      double progress(Rect rect) {
        final from = big.center;
        final to = small.center;
        final dx = to.dx - from.dx;
        final dy = to.dy - from.dy;
        final lengthSquared = dx * dx + dy * dy;
        if (lengthSquared == 0) return 0;
        return ((rect.center.dx - from.dx) * dx +
                (rect.center.dy - from.dy) * dy) /
            lengthSquared;
      }

      // Вперёд: копия стартует от большой обложки и приближается к малой.
      await tester.tap(lyricsButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 75));
      final flight = find.byKey(_flightKey);
      expect(flight, findsOneWidget);
      final early = tester.getRect(flight);
      final earlyProgress = progress(early);
      expect(earlyProgress, greaterThan(0.01));
      expect(earlyProgress, lessThan(0.5));

      await tester.pump(const Duration(milliseconds: 150));
      final late = tester.getRect(flight);
      expect(progress(late), greaterThan(earlyProgress));
      expect(late.width, lessThan(early.width));
      // Статичные обложки обеих сцен на время полёта спрятаны: летит копия.
      expect(
        tester
            .widgetList<PlayerLayoutCanvas>(find.byType(PlayerLayoutCanvas))
            .every((canvas) => canvas.artworkHidden),
        isTrue,
      );

      // Доезд до lyrics-сцены.
      await tester.pump(const Duration(milliseconds: 75));
      expect(find.byKey(_flightKey), findsNothing);

      // Обратный полёт. На старте контроллер ещё на краю (f = 1) — слоя
      // нет, как и на приезде вперёд; первая точка пути появляется после
      // первого кадра анимации (75 мс).
      await tester.tap(lyricsButton);
      await tester.pump();
      expect(
        find.byKey(_flightKey),
        findsNothing,
        reason: 'f = 1 сразу после tap — полёта нет',
      );
      await tester.pump(const Duration(milliseconds: 75));
      // Зеркальная точка: реверс на 75 мс == прямое движение на 225 мс.
      final reverseStart = tester.getRect(find.byKey(_flightKey));
      expect(progress(reverseStart), closeTo(progress(late), 0.001));
      expect(reverseStart.width, closeTo(late.width, 0.5));
      await tester.pump(const Duration(milliseconds: 150));
      final reverseFlight = find.byKey(_flightKey);
      expect(reverseFlight, findsOneWidget);
      final reverse = tester.getRect(reverseFlight);
      expect(progress(reverse), closeTo(earlyProgress, 0.06));
      expect(reverse.width, closeTo(early.width, 2));
      expect(reverse.height, closeTo(early.height, 2));

      await tester.pump(const Duration(milliseconds: 75));
      expect(find.byKey(_flightKey), findsNothing);
      await tester.pumpAndSettle();
      expect(slot().center.dx, closeTo(big.center.dx, 0.5));
      expect(slot().center.dy, closeTo(big.center.dy, 0.5));
    });
  });
}
