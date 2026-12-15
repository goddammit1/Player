// Тесты модели и разбора LRC.

import 'package:flutter_test/flutter_test.dart';
import 'package:player/core/lyrics/lyrics.dart';

void main() {
  group('Lyrics.parse', () {
    test('plain lyrics keep inline and unbalanced brackets', () {
      final lyrics = Lyrics.parse(
        '[Intro] [Spoken]\n'
        '[Verse [Singer]]\n'
        '[A] sing [B]\n'
        '[Verse: Singer [alias]\n'
        '[Extra]]',
      )!;

      expect(lyrics.synced, isFalse);
      expect(lyrics.lines.map((line) => line.text), [
        '[A] sing [B]',
        '[Verse: Singer [alias]',
        '[Extra]]',
      ]);
    });

    test('LRC drops sections but keeps repeated stamps and offset', () {
      final lyrics = Lyrics.parse(
        '[offset:+500]\n'
        '[00:01.00][00:03.00]First\n'
        '[00:02.00][Intro][Spoken]\n'
        '[00:04.00][Verse: Singer [alias]]\n'
        '[00:05.00]Last [echo]',
      )!;

      expect(lyrics.synced, isTrue);
      expect(lyrics.lines.map((line) => line.text), [
        'First',
        'First',
        'Last [echo]',
      ]);
      expect(lyrics.lines.map((line) => line.time.inMilliseconds), [
        500,
        2500,
        4500,
      ]);
    });

    test('null/пустой текст — null', () {
      expect(Lyrics.parse(null), isNull);
      expect(Lyrics.parse(''), isNull);
      expect(Lyrics.parse('   \n\n'), isNull);
    });

    test('сортирует синхронизированные строки по времени', () {
      final lyrics = Lyrics.parse(
        '[00:12.50]Second\n'
        '[00:01.00]First',
      );

      expect(lyrics, isNotNull);
      expect(lyrics!.synced, isTrue);
      expect(lyrics.lines.map((line) => line.text), ['First', 'Second']);
      expect(lyrics.lines[0].time, const Duration(seconds: 1));
      expect(lyrics.lines[1].time, const Duration(milliseconds: 12500));
    });

    test('несколько timestamp на строке дают несколько копий', () {
      final lyrics = Lyrics.parse('[00:01.00][00:05.00]Chorus')!;

      expect(lyrics.lines.length, 2);
      expect(lyrics.lines[0].time, const Duration(seconds: 1));
      expect(lyrics.lines[1].time, const Duration(seconds: 5));
      expect(lyrics.lines.map((line) => line.text), ['Chorus', 'Chorus']);
    });

    test('применяет offset и вырезает word-теги', () {
      final lyrics = Lyrics.parse(
        '[offset:+500]\n'
        '[00:01.00]<00:01.00>Hello <00:01.50>world',
      )!;

      expect(lyrics.lines.single.time, const Duration(milliseconds: 500));
      expect(lyrics.lines.single.text, 'Hello world');
    });

    test('offset после строк действует на весь текст', () {
      final lyrics = Lyrics.parse(
        '[00:02.00]Late offset\n'
        '[offset:-250]',
      )!;

      expect(lyrics.lines.single.time, const Duration(milliseconds: 2250));
    });

    test('отрицательное время после offset прижимается к нулю', () {
      final lyrics = Lyrics.parse(
        '[offset:2000]\n'
        '[00:01.00]Clamped',
      )!;

      expect(lyrics.lines.single.time, Duration.zero);
    });

    test(
      'plain-текст: метатеги вырезаются, подряд идущие пустые схлопываются',
      () {
        final lyrics = Lyrics.parse(
          '[ar:Artist]\n'
          '[ti:Title]\n'
          '\n'
          'Line one\n'
          '\n'
          '\n'
          'Line two\n'
          '\n',
        )!;

        expect(lyrics.synced, isFalse);
        expect(lyrics.lines.map((line) => line.text), [
          'Line one',
          '',
          'Line two',
        ]);
      },
    );

    test('строки-теги [Chorus]/[Припев] вырезаются из plain-текста', () {
      final lyrics = Lyrics.parse(
        '[Verse 1]\n'
        'First line\n'
        '\n'
        '[Chorus]\n'
        'Second line\n'
        '[Припев]\n'
        'Third line\n',
      )!;

      expect(lyrics.synced, isFalse);
      expect(lyrics.lines.map((line) => line.text), [
        'First line',
        '',
        'Second line',
        'Third line',
      ]);
    });

    test('тег в timed-строке не становится строкой с таймингом', () {
      final lyrics = Lyrics.parse(
        '[00:01.00][Chorus]\n'
        '[00:02.00]First\n'
        '[00:03.00][Припев]\n'
        '[00:04.00]Second',
      )!;

      expect(lyrics.synced, isTrue);
      expect(lyrics.lines.map((line) => line.text), ['First', 'Second']);
      expect(lyrics.lines.map((l) => l.time.inMilliseconds), [2000, 4000]);
      expect(lyrics.indexAt(const Duration(milliseconds: 3500)), 0);
    });

    test('LRC, где все таймированные строки — теги, не становится plain', () {
      expect(Lyrics.parse('[00:01.00][Chorus]\n[00:02.00][Verse 1]'), isNull);
    });

    test('пустые synced-строки остаются только как интерлюдии', () {
      final lyrics = Lyrics.parse(
        '[00:00.50]\n'
        '[00:01.00]A\n'
        '[00:02.00]\n'
        '[00:03.00]B\n'
        '[00:04.00]\n'
        '[00:05.00]\n',
      )!;

      expect(lyrics.synced, isTrue);
      expect(lyrics.lines.map((line) => line.text), ['A', '', 'B']);
    });

    test('plain-фолбек сохраняет пустые строки между абзацами', () {
      final lyrics = Lyrics.parse('A\n\nB\n')!;

      expect(lyrics.synced, isFalse);
      expect(lyrics.lines.map((line) => line.text), ['A', '', 'B']);
    });
  });

  group('Lyrics.indexAt', () {
    final lyrics = Lyrics(
      lines: const [
        LyricsLine(time: Duration.zero, text: 'zero'),
        LyricsLine(time: Duration(seconds: 10), text: 'ten'),
        LyricsLine(time: Duration(seconds: 20), text: 'twenty'),
      ],
      synced: true,
    );

    test('до первой строки — -1', () {
      expect(lyrics.indexAt(const Duration(milliseconds: -1)), -1);
    });

    test('границы и середина интервала', () {
      expect(lyrics.indexAt(Duration.zero), 0);
      expect(lyrics.indexAt(const Duration(milliseconds: 9999)), 0);
      expect(lyrics.indexAt(const Duration(seconds: 10)), 1);
      expect(lyrics.indexAt(const Duration(seconds: 19, milliseconds: 999)), 1);
      expect(lyrics.indexAt(const Duration(seconds: 20)), 2);
      expect(lyrics.indexAt(const Duration(hours: 1)), 2);
    });

    test('plain-текст не синхронизируется', () {
      final plain = Lyrics(
        lines: const [LyricsLine(time: Duration.zero, text: 'A')],
        synced: false,
      );
      expect(plain.indexAt(Duration.zero), -1);
    });
  });

  group('Lyrics.toText', () {
    test('round-trip synced-текста', () {
      final original = Lyrics.parse(
        '[00:01.25]First\n'
        '[01:02.50]Second',
      )!;
      final restored = Lyrics.parse(original.toText())!;

      expect(restored.synced, isTrue);
      expect(restored.lines.map((line) => line.text), ['First', 'Second']);
      expect(restored.lines[0].time, const Duration(milliseconds: 1250));
      expect(restored.lines[1].time, const Duration(milliseconds: 62500));
    });

    test('plain-текст сериализуется без timestamp', () {
      final plain = Lyrics.parse('A\nB')!;
      final restored = Lyrics.parse(plain.toText())!;

      expect(restored.synced, isFalse);
      expect(restored.lines.map((line) => line.text), ['A', 'B']);
    });
  });
}
