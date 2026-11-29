import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:player/core/lyrics/lyrics.dart';
import 'package:player/core/lyrics/lyrics_draft.dart';
import 'package:player/core/lyrics/lyrics_providers.dart';
import 'package:player/core/providers.dart';
import 'package:player/models/track.dart';
import 'package:player/ui/widgets/lyrics_editor_sheet.dart';

import '../support/fake_lyrics_overrides.dart';

const _globalId = 'youtube:t1';

const _track = Track(
  id: 't1',
  sourceId: 'youtube',
  title: 'Song',
  artist: 'Artist',
  duration: Duration(seconds: 200),
);

Lyrics _plain(List<String> lines) {
  return Lyrics(
    lines: <LyricsLine>[
      for (final text in lines) LyricsLine(time: Duration.zero, text: text),
    ],
    synced: false,
  );
}

Future<void> _openEditor(
  WidgetTester tester, {
  required FakeLyricsOverrides overrides,
  required Lyrics initialLyrics,
  required void Function(Future<LyricsEditorResult> result) onResult,
  bool canSync = false,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: <Override>[
        lyricsOverridesProvider.overrideWithValue(overrides),
        vibrationEnabledProvider.overrideWith(
          (ref) => VibrationNotifier.seeded(true),
        ),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              key: const Key('open_editor'),
              onPressed: () {
                onResult(
                  showLyricsEditorSheet(
                    context,
                    track: _track,
                    globalId: _globalId,
                    canSync: canSync,
                    initialLyrics: initialLyrics,
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.byKey(const Key('open_editor')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('текст редактируется и сохраняется', (tester) async {
    final overrides = FakeLyricsOverrides();
    addTearDown(overrides.dispose);
    late Future<LyricsEditorResult> result;

    await _openEditor(
      tester,
      overrides: overrides,
      initialLyrics: _plain(<String>['First', 'Second']),
      onResult: (value) => result = value,
    );

    expect(find.byKey(const Key('lyrics_text_field')), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('lyrics_text_field')),
      'First edited\nSecond\nThird',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('lyrics_save_button')));
    await tester.pumpAndSettle();

    expect(await result, LyricsEditorResult.saved);
    final draft = await overrides.load(_globalId);
    expect(draft, isNotNull);
    expect(draft!.lines.map((line) => line.text), <String>[
      'First edited',
      'Second',
      'Third',
    ]);
  });

  testWidgets('Save & sync возвращает savedAndSync', (tester) async {
    final overrides = FakeLyricsOverrides();
    addTearDown(overrides.dispose);
    late Future<LyricsEditorResult> result;

    await _openEditor(
      tester,
      overrides: overrides,
      initialLyrics: _plain(<String>['First']),
      onResult: (value) => result = value,
      canSync: true,
    );

    await tester.enterText(
      find.byKey(const Key('lyrics_text_field')),
      'New text',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('lyrics_save_sync_button')));
    await tester.pumpAndSettle();

    expect(await result, LyricsEditorResult.savedAndSync);
    expect((await overrides.load(_globalId))!.lines.single.text, 'New text');
  });

  testWidgets('Save недоступен без текста', (tester) async {
    final overrides = FakeLyricsOverrides();
    addTearDown(overrides.dispose);
    overrides.seed(_globalId, LyricsDraft.empty());

    await _openEditor(
      tester,
      overrides: overrides,
      initialLyrics: _plain(<String>['Ignored']),
      onResult: (_) {},
    );

    final save = tester.widget<TextButton>(
      find.ancestor(of: find.text('Save'), matching: find.byType(TextButton)),
    );
    expect(save.onPressed, isNull);
  });

  testWidgets('правка текста сохраняет тайминги неизменённых строк', (
    tester,
  ) async {
    final overrides = FakeLyricsOverrides();
    addTearDown(overrides.dispose);
    overrides.seed(
      _globalId,
      LyricsDraft(
        lines: <LyricsDraftLine>[
          LyricsDraftLine(
            id: 'l1',
            text: 'First',
            time: const Duration(seconds: 5),
          ),
          LyricsDraftLine(
            id: 'l2',
            text: 'Second',
            time: const Duration(seconds: 9),
          ),
        ],
      ),
    );
    late Future<LyricsEditorResult> result;

    await _openEditor(
      tester,
      overrides: overrides,
      initialLyrics: _plain(<String>['Ignored']),
      onResult: (value) => result = value,
    );

    await tester.enterText(
      find.byKey(const Key('lyrics_text_field')),
      'First\nSecond edited\nThird',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('lyrics_save_button')));
    await tester.pumpAndSettle();

    expect(await result, LyricsEditorResult.saved);
    final draft = (await overrides.load(_globalId))!;
    expect(draft.lines[0].time, const Duration(seconds: 5));
    expect(draft.lines[1].time, isNull);
    expect(draft.lines[2].time, isNull);
  });

  testWidgets('Unsync lyrics очищает тайминги, сохраняя текст', (tester) async {
    final overrides = FakeLyricsOverrides();
    addTearDown(overrides.dispose);
    overrides.seed(
      _globalId,
      LyricsDraft(
        lines: <LyricsDraftLine>[
          LyricsDraftLine(
            id: 'l1',
            text: 'First',
            time: const Duration(seconds: 5),
          ),
          LyricsDraftLine(
            id: 'l2',
            text: 'Second',
            time: const Duration(seconds: 9),
          ),
        ],
      ),
    );
    late Future<LyricsEditorResult> result;

    await _openEditor(
      tester,
      overrides: overrides,
      initialLyrics: _plain(<String>['Ignored']),
      onResult: (value) => result = value,
    );

    await tester.tap(find.byKey(const Key('lyrics_unsync_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Unsync'));
    await tester.pumpAndSettle();

    expect(await result, LyricsEditorResult.unsynced);
    final draft = (await overrides.load(_globalId))!;
    expect(draft.lines.map((l) => l.text), <String>['First', 'Second']);
    expect(draft.lines.every((line) => line.time == null), isTrue);
  });

  testWidgets('Reset lyrics удаляет override', (tester) async {
    final overrides = FakeLyricsOverrides();
    addTearDown(overrides.dispose);
    overrides.seed(
      _globalId,
      LyricsDraft(
        lines: const <LyricsDraftLine>[
          LyricsDraftLine(id: 'l1', text: 'Edited'),
        ],
      ),
    );
    late Future<LyricsEditorResult> result;

    await _openEditor(
      tester,
      overrides: overrides,
      initialLyrics: _plain(<String>['Ignored']),
      onResult: (value) => result = value,
    );

    await tester.tap(find.byIcon(Icons.more_vert_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reset lyrics'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();

    expect(await result, LyricsEditorResult.reset);
    expect(overrides.resets, contains(_globalId));
    expect(await overrides.load(_globalId), isNull);
  });
}
