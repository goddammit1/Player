import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:player/core/lyrics/lyrics.dart';
import 'package:player/core/lyrics/lyrics_draft.dart';

void main() {
  group('LyricsDraft.fromLyrics', () {
    test('plain текст даёт неразмеченный драфт', () {
      final lyrics = Lyrics(
        lines: const <LyricsLine>[
          LyricsLine(time: Duration.zero, text: 'First'),
          LyricsLine(time: Duration.zero, text: 'Second'),
        ],
        synced: false,
      );

      final draft = LyricsDraft.fromLyrics(lyrics);

      expect(draft.lines, hasLength(2));
      expect(draft.lines.every((line) => line.time == null), isTrue);
      expect(draft.hasAnyText, isTrue);
      expect(draft.fullyTimed, isFalse);

      final output = draft.toLyrics();
      expect(output, isNotNull);
      expect(output!.synced, isFalse);
      expect(output.lines.map((line) => line.text), <String>[
        'First',
        'Second',
      ]);
    });

    test('synced текст переносит тайминги', () {
      final lyrics = Lyrics(
        lines: const <LyricsLine>[
          LyricsLine(time: Duration(milliseconds: 1500), text: 'First'),
          LyricsLine(time: Duration(milliseconds: 4200), text: 'Second'),
        ],
        synced: true,
      );

      final draft = LyricsDraft.fromLyrics(lyrics);

      expect(draft.lines.first.time, const Duration(milliseconds: 1500));
      expect(draft.fullyTimed, isTrue);
      expect(draft.toLyrics()!.synced, isTrue);
    });

    test('instrumental даёт пустой драфт', () {
      expect(LyricsDraft.fromLyrics(Lyrics.instrumental()).lines, isEmpty);
    });

    test('строки-теги отбрасываются вместе с таймингами', () {
      final lyrics = Lyrics(
        lines: const <LyricsLine>[
          LyricsLine(time: Duration.zero, text: '[Chorus]'),
          LyricsLine(time: Duration(seconds: 2), text: 'First'),
          LyricsLine(time: Duration(seconds: 3), text: '[Verse 1]'),
          LyricsLine(time: Duration(seconds: 4), text: 'Second'),
        ],
        synced: true,
      );

      final draft = LyricsDraft.fromLyrics(lyrics);

      expect(draft.lines.map((line) => line.text), ['First', 'Second']);
      expect(draft.lines.map((line) => line.time), [
        const Duration(seconds: 2),
        const Duration(seconds: 4),
      ]);
    });
  });

  group('LyricsDraft.fromText', () {
    test('timed sections alone leave no editor rows', () {
      const text = '[00:01.00][Intro][Spoken]\n[00:02.00][Verse [Singer]]';
      final original = LyricsDraft.fromText('[00:05.00]First');

      expect(LyricsDraft.fromText(text).lines, isEmpty);
      expect(LyricsDraft.mergeText(original, text).lines, isEmpty);
    });

    test('editor import and merge ignore section-only lines', () {
      const text = '[Intro][Spoken]\nFirst\n[Verse [Singer]]\nLast [echo]';
      final draft = LyricsDraft.fromText(text);
      final original = LyricsDraft.fromText(
        '[00:05.00]First\n[00:09.00]Last [echo]',
      );
      final merged = LyricsDraft.mergeText(original, text);

      for (final result in [draft, merged]) {
        expect(result.lines.map((line) => line.text), ['First', 'Last [echo]']);
      }
      expect(
        merged.lines.map((line) => line.id),
        original.lines.map((line) => line.id),
      );
      expect(merged.lines.map((line) => line.time?.inSeconds), [5, 9]);
    });

    test('LRC сохраняет тайминги', () {
      final draft = LyricsDraft.fromText('[00:01.00]First\n[00:02.50]Second\n');

      expect(draft.lines, hasLength(2));
      expect(draft.lines.first.time, const Duration(milliseconds: 1000));
      expect(draft.lines.last.time, const Duration(milliseconds: 2500));
    });

    test('обычный текст остаётся без таймингов и сохраняет пустые строки', () {
      final draft = LyricsDraft.fromText('First\n\nSecond\n\n');

      expect(draft.lines, hasLength(3));
      expect(draft.lines[1].text, isEmpty);
      expect(draft.lines.every((line) => line.time == null), isTrue);
    });

    test('строки-теги не попадают в драфт', () {
      final draft = LyricsDraft.fromText(
        '[Chorus]\nFirst\n[Verse 1]\n\nSecond\n[Припев]\n',
      );

      expect(draft.lines.map((line) => line.text), ['First', '', 'Second']);
    });
  });

  group('LyricsDraft.toLyrics', () {
    test('частично размеченный драфт показывается как обычный текст', () {
      final draft = LyricsDraft(
        lines: <LyricsDraftLine>[
          LyricsDraftLine(
            id: 'a',
            text: 'Timed',
            time: const Duration(seconds: 3),
          ),
          const LyricsDraftLine(id: 'b', text: 'Untimed'),
        ],
      );

      expect(draft.fullyTimed, isFalse);
      expect(draft.timedCount, 1);

      final output = draft.toLyrics();
      expect(output, isNotNull);
      expect(output!.synced, isFalse);
      expect(output.lines.map((line) => line.text), <String>[
        'Timed',
        'Untimed',
      ]);
    });

    test('все непустые строки размечены → synced с сортировкой по времени', () {
      final draft = LyricsDraft(
        lines: <LyricsDraftLine>[
          LyricsDraftLine(
            id: 'a',
            text: 'Late',
            time: const Duration(seconds: 4),
          ),
          LyricsDraftLine(
            id: 'b',
            text: 'Early',
            time: const Duration(seconds: 1),
          ),
          const LyricsDraftLine(id: 'c', text: ''),
        ],
      );

      expect(draft.fullyTimed, isTrue);
      final output = draft.toLyrics();
      expect(output, isNotNull);
      expect(output!.synced, isTrue);
      expect(output.lines.map((line) => line.text), <String>['Early', 'Late']);
      expect(output.lines.map((line) => line.time.inMilliseconds), <int>[
        1000,
        4000,
      ]);
    });

    test('пустой драфт не даёт текста', () {
      expect(LyricsDraft.empty().toLyrics(), isNull);
    });
  });

  group('LyricsDraft JSON', () {
    test('round-trip сохраняет строки и тайминги', () {
      final draft = LyricsDraft(
        lines: <LyricsDraftLine>[
          LyricsDraftLine(
            id: 'l1',
            text: 'First',
            time: const Duration(milliseconds: 12340),
          ),
          const LyricsDraftLine(id: 'l2', text: 'Second'),
        ],
        updatedAt: DateTime.fromMillisecondsSinceEpoch(1700000000000),
      );

      final fromJson = LyricsDraft.tryParse(jsonEncode(draft.toJson()));

      expect(fromJson, isNotNull);
      expect(fromJson!.lines, hasLength(2));
      expect(fromJson.lines.first.id, 'l1');
      expect(fromJson.lines.first.time, const Duration(milliseconds: 12340));
      expect(fromJson.lines.last.time, isNull);
      expect(fromJson.updatedAt, draft.updatedAt);
    });

    test('битые данные игнорируются', () {
      expect(LyricsDraft.tryParse('not json'), isNull);
      expect(LyricsDraft.tryParse('{"v":2,"lines":[]}'), isNull);
      expect(LyricsDraft.tryParse('{"v":1}'), isNull);
    });

    test('старые записи со строками-тегами чистятся при чтении', () {
      final raw = jsonEncode(<String, Object>{
        'v': 1,
        'lines': <Object>[
          <String, Object?>{'id': 'a', 'text': '[Chorus]', 't': 1000},
          <String, Object?>{'id': 'b', 'text': 'First', 't': 2000},
        ],
      });

      final draft = LyricsDraft.tryParse(raw)!;

      expect(draft.lines.map((line) => line.text), ['First']);
      expect(draft.lines.single.id, 'b');
      expect(draft.lines.single.time, const Duration(seconds: 2));
    });
  });

  test('fingerprint меняется при правке текста и тайминга', () {
    const line = LyricsDraftLine(id: 'l1', text: 'A');
    final draft = LyricsDraft(lines: <LyricsDraftLine>[line]);
    final original = draft.fingerprint;

    expect(
      draft
          .copyWith(lines: <LyricsDraftLine>[line.copyWith(text: 'B')])
          .fingerprint,
      isNot(original),
    );
    expect(
      draft
          .copyWith(
            lines: <LyricsDraftLine>[
              line.copyWith(time: const Duration(seconds: 1)),
            ],
          )
          .fingerprint,
      isNot(original),
    );
  });

  group('LyricsDraft.mergeText', () {
    LyricsDraft timed(List<String> texts, List<int> seconds) {
      return LyricsDraft(
        lines: <LyricsDraftLine>[
          for (var i = 0; i < texts.length; i++)
            LyricsDraftLine(
              id: 'l$i',
              text: texts[i],
              time: Duration(seconds: seconds[i]),
            ),
        ],
      );
    }

    test('неизменённые строки сохраняют id и время', () {
      final merged = LyricsDraft.mergeText(
        timed(<String>['First', 'Second'], <int>[5, 9]),
        'First\nSecond',
      );

      expect(merged.lines.map((l) => l.text), <String>['First', 'Second']);
      expect(merged.lines[0].id, 'l0');
      expect(merged.lines[0].time, const Duration(seconds: 5));
      expect(merged.lines[1].id, 'l1');
      expect(merged.lines[1].time, const Duration(seconds: 9));
    });

    test('изменённая строка теряет время, остальные сохраняют', () {
      final merged = LyricsDraft.mergeText(
        timed(<String>['First', 'Second'], <int>[5, 9]),
        'First\nSecond edited',
      );

      expect(merged.lines[0].time, const Duration(seconds: 5));
      expect(merged.lines[1].time, isNull);
      expect(merged.lines[1].id, isNot('l1'));
    });

    test('вставка в середину сохраняет тайминги соседних строк', () {
      final merged = LyricsDraft.mergeText(
        timed(<String>['First', 'Second'], <int>[5, 9]),
        'First\nNew\nSecond',
      );

      expect(merged.lines.map((l) => l.text), <String>[
        'First',
        'New',
        'Second',
      ]);
      expect(merged.lines[0].time, const Duration(seconds: 5));
      expect(merged.lines[1].time, isNull);
      expect(merged.lines[2].time, const Duration(seconds: 9));
      expect(merged.lines[2].id, 'l1');
    });

    test('удаление строки не сдвигает остальные тайминги', () {
      final merged = LyricsDraft.mergeText(
        timed(<String>['First', 'Second', 'Third'], <int>[5, 9, 13]),
        'First\nThird',
      );

      expect(merged.lines[0].id, 'l0');
      expect(merged.lines[0].time, const Duration(seconds: 5));
      expect(merged.lines[1].id, 'l2');
      expect(merged.lines[1].time, const Duration(seconds: 13));
    });

    test('вставленный LRC импортирует тайминги', () {
      final merged = LyricsDraft.mergeText(
        timed(<String>['Old'], <int>[1]),
        '[00:03.00]First\n[00:07.50]Second',
      );

      expect(merged.lines.first.time, const Duration(milliseconds: 3000));
      expect(merged.lines.last.time, const Duration(milliseconds: 7500));
    });

    test('теги убираются из старого и нового текста без потери таймингов', () {
      final old = timed(
        <String>['First', '[Chorus]', 'Second'],
        <int>[5, 6, 9],
      );

      final merged = LyricsDraft.mergeText(old, 'First\n[Припев]\nSecond');

      expect(merged.lines.map((line) => line.text), ['First', 'Second']);
      expect(merged.lines[0].id, 'l0');
      expect(merged.lines[0].time, const Duration(seconds: 5));
      expect(merged.lines[1].id, 'l2');
      expect(merged.lines[1].time, const Duration(seconds: 9));
    });
  });
}
