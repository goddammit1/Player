import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:player/core/lyrics/lyrics_draft.dart';
import 'package:player/core/lyrics/lyrics_providers.dart';
import 'package:player/core/lyrics/lyrics_timing.dart';
import 'package:player/core/player_service_interface.dart';
import 'package:player/core/providers.dart';
import 'package:player/models/track.dart';
import 'package:player/ui/widgets/track_settings_sheet.dart';

import '../support/fake_lyrics_overrides.dart';

const _track = Track(
  id: 't1',
  sourceId: 'unknown',
  title: 'Song',
  artist: 'Artist',
  duration: Duration(seconds: 200),
);

class _StubPlayer implements PlayerServiceInterface {
  @override
  Stream<Duration> get positionStream => const Stream<Duration>.empty();

  @override
  Stream<bool> get playingStream => const Stream<bool>.empty();

  @override
  Stream<MediaItem?> get mediaItem => const Stream<MediaItem?>.empty();

  @override
  MediaItem? get mediaItemValue => null;

  @override
  Stream<SleepTimerMode> get sleepTimerModeStream =>
      const Stream<SleepTimerMode>.empty();

  @override
  Stream<DateTime?> get sleepTimerEndTimeStream =>
      const Stream<DateTime?>.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

Widget _host(
  FakeLyricsOverrides overrides, {
  VoidCallback? onSyncLyrics,
  VoidCallback? onShowLyrics,
  VoidCallback? onShowQueue,
}) {
  return ProviderScope(
    overrides: <Override>[
      lyricsOverridesProvider.overrideWithValue(overrides),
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
    ],
    child: MaterialApp(
      home: Scaffold(
        body: TrackActionsGroup(
          track: _track,
          colors: AppColors.fixed,
          player: _StubPlayer(),
          insideSheet: false,
          onSyncLyrics: onSyncLyrics,
          onShowLyrics: onShowLyrics,
          onShowQueue: onShowQueue,
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('Edit lyrics tile открывает текстовый редактор', (tester) async {
    final overrides = FakeLyricsOverrides();
    addTearDown(overrides.dispose);
    overrides.seed(
      _track.globalId,
      LyricsDraft(
        lines: const <LyricsDraftLine>[
          LyricsDraftLine(id: 'l1', text: 'Edited line'),
        ],
      ),
    );

    await tester.pumpWidget(_host(overrides));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Edit lyrics'), findsOneWidget);
    expect(find.text('Edited'), findsOneWidget);

    await tester.tap(find.text('Edit lyrics'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Edit lyrics'), findsNWidgets(2));
    expect(find.byKey(const Key('lyrics_text_field')), findsOneWidget);
    // Без владельца sync-режима кнопки «Save & sync» нет.
    expect(find.text('Save & sync'), findsNothing);
  });

  testWidgets('Save & sync вызывает callback владельца', (tester) async {
    final overrides = FakeLyricsOverrides();
    addTearDown(overrides.dispose);
    overrides.seed(
      _track.globalId,
      LyricsDraft(
        lines: const <LyricsDraftLine>[
          LyricsDraftLine(id: 'l1', text: 'Edited line'),
        ],
      ),
    );
    var called = 0;

    await tester.pumpWidget(_host(overrides, onSyncLyrics: () => called++));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    await tester.tap(find.text('Edit lyrics'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Save & sync'), findsOneWidget);
    await tester.tap(find.text('Save & sync'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(called, 1);
    expect(overrides.saved, contains(_track.globalId));
  });

  testWidgets('скрытые команды Текст и Очередь доступны из меню', (
    tester,
  ) async {
    final overrides = FakeLyricsOverrides();
    addTearDown(overrides.dispose);
    var lyrics = 0;
    var queue = 0;

    await tester.pumpWidget(
      _host(
        overrides,
        onShowLyrics: () => lyrics++,
        onShowQueue: () => queue++,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Lyrics'), findsOneWidget);
    expect(find.text('Queue'), findsOneWidget);
    expect(find.text('Show'), findsNWidgets(2));

    await tester.tap(find.text('Lyrics'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(lyrics, 1);

    await tester.tap(find.text('Queue'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(queue, 1);
  });
}
