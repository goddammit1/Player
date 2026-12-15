// lib/core/lyrics/lyrics.dart
//
// Модель текста песни и разбор LRC-подобных форматов.
//
// Поддерживается:
//  • временные метки [mm:ss], [mm:ss.xx], [mm:ss.xxx] и несколько меток
//    на одной строке;
//  • глобальный сдвиг [offset:±ms];
//  • word-теги <mm:ss.xx> (удаляются из видимого текста);
//  • строки-теги структуры [Chorus]/[Припев] (удаляются);
//  • обычный текст как fallback, если меток нет;
//  • пустые строки между непустыми как интерлюдии;
//  • бинарный поиск активной строки по позиции воспроизведения.

import 'lyrics_sections.dart';

/// Откуда пришёл текст: из файла/метаданных или из сети.
enum LyricsSource { file, online }

/// Одна строка текста.
class LyricsLine {
  const LyricsLine({required this.time, required this.text});

  /// Время начала строки. Для обычного текста не используется.
  final Duration time;

  /// Содержимое строки. Пустая строка в синхронном тексте — интерлюдия.
  final String text;

  @override
  String toString() => 'LyricsLine(${time.inMilliseconds}ms, "$text")';
}

/// Разобранный текст песни.
class Lyrics {
  const Lyrics({
    required this.lines,
    required this.synced,
    this.instrumental = false,
    this.source = LyricsSource.online,
    this.provider = '',
  });

  /// Трек без вокала: строк нет, UI показывает отдельное состояние.
  factory Lyrics.instrumental({
    LyricsSource source = LyricsSource.online,
    String provider = '',
  }) {
    return Lyrics(
      lines: const <LyricsLine>[],
      synced: false,
      instrumental: true,
      source: source,
      provider: provider,
    );
  }

  final List<LyricsLine> lines;
  final bool synced;
  final bool instrumental;
  final LyricsSource source;

  /// Человекочитаемое имя источника, например «LRCLIB».
  final String provider;

  bool get isEmpty => lines.isEmpty;

  /// Сериализация в LRC для дискового кэша: сотые доли секунды.
  String toText() {
    final buffer = StringBuffer();
    for (final line in lines) {
      if (synced) buffer.write(_formatStamp(line.time));
      buffer
        ..write(line.text)
        ..write('\n');
    }
    return buffer.toString();
  }

  /// Индекс активной строки для [position] или -1, если позиция раньше
  /// первой строки либо текст не синхронизирован.
  ///
  /// При равных метках возвращается последняя подходящая строка.
  int indexAt(Duration position) {
    if (!synced || lines.isEmpty) return -1;
    final target = position.inMilliseconds;
    var left = 0;
    var right = lines.length - 1;
    var result = -1;
    while (left <= right) {
      final middle = (left + right) >> 1;
      if (lines[middle].time.inMilliseconds <= target) {
        result = middle;
        left = middle + 1;
      } else {
        right = middle - 1;
      }
    }
    return result;
  }

  static final RegExp _stamp = RegExp(
    r'\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]',
  );
  static final RegExp _wordStamp = RegExp(r'<\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?>');
  static final RegExp _offsetTag = RegExp(
    r'^\[offset:\s*([+-]?\d+)\s*\]',
    caseSensitive: false,
  );
  static final RegExp _metadata = RegExp(r'^\[[a-zA-Z#]+:[^\[\]]*\]$');

  static String _payload(String row, int start) =>
      row.substring(start).replaceAll(_wordStamp, '').trim();

  /// Used when a draft falls back to plain text after all timed tags were removed.
  static bool isTimedSectionRow(String line) {
    final row = line.trimLeft();
    final marks = _stamp.allMatches(row);
    return marks.isNotEmpty &&
        marks.first.start == 0 &&
        isLyricsSectionTag(_payload(row, marks.last.end));
  }

  /// Разбирает LRC/plain-текст. `null`, если текста нет или он пустой.
  static Lyrics? parse(
    String? text, {
    LyricsSource source = LyricsSource.online,
    String provider = '',
  }) {
    if (text == null || text.trim().isEmpty) return null;

    final rows = text
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .split('\n')
        .map((row) => row.trim())
        .toList();

    final shift = _readOffset(rows);
    final timed = <LyricsLine>[];
    var timedRows = 0;

    for (final row in rows) {
      if (_offsetTag.hasMatch(row)) continue;
      if (isLyricsSectionTag(row)) continue;

      final marks = _stamp.allMatches(row).toList();
      if (marks.isEmpty || marks.first.start != 0) continue;
      timedRows++;

      final payload = _payload(row, marks.last.end);
      if (isLyricsSectionTag(payload)) continue;
      for (final mark in marks) {
        final moment = _readTime(mark) - shift;
        timed.add(
          LyricsLine(
            time: moment.isNegative ? Duration.zero : moment,
            text: payload,
          ),
        );
      }
    }

    if (timed.isNotEmpty) {
      final ordered = _sortByTime(timed);
      final cleaned = _dropEdgeBlanks(ordered);
      if (cleaned.isEmpty) return null;
      return Lyrics(
        lines: cleaned,
        synced: true,
        source: source,
        provider: provider,
      );
    }

    // Временные метки были, но все строки оказались тегами структуры:
    // не отдаём сырые `[00:10.00][Chorus]` как обычный текст.
    if (timedRows > 0) return null;

    final plainRows = <LyricsLine>[];
    for (final row in rows) {
      if (_metadata.hasMatch(row)) continue;
      if (isLyricsSectionTag(row)) continue;
      plainRows.add(LyricsLine(time: Duration.zero, text: row));
    }
    final plain = _dropEdgeBlanks(plainRows);
    if (plain.isEmpty) return null;
    return Lyrics(
      lines: plain,
      synced: false,
      source: source,
      provider: provider,
    );
  }

  static Duration _readOffset(List<String> rows) {
    for (final row in rows) {
      final match = _offsetTag.firstMatch(row);
      if (match == null) continue;
      final milliseconds = int.tryParse(match.group(1)!);
      if (milliseconds != null) {
        return Duration(milliseconds: milliseconds);
      }
    }
    return Duration.zero;
  }

  static Duration _readTime(Match mark) {
    final minutes = int.parse(mark.group(1)!);
    final seconds = int.parse(mark.group(2)!);
    final fraction = mark.group(3);
    var milliseconds = minutes * 60000 + seconds * 1000;
    if (fraction != null) {
      final value = int.parse(fraction);
      milliseconds += switch (fraction.length) {
        1 => value * 100,
        2 => value * 10,
        _ => value,
      };
    }
    return Duration(milliseconds: milliseconds);
  }

  /// Стабильная сортировка: при равном времени сохраняется порядок строк.
  static List<LyricsLine> _sortByTime(List<LyricsLine> input) {
    final indexed = input.asMap().entries.toList();
    indexed.sort((a, b) {
      final byTime = a.value.time.inMilliseconds.compareTo(
        b.value.time.inMilliseconds,
      );
      return byTime != 0 ? byTime : a.key.compareTo(b.key);
    });
    return indexed.map((entry) => entry.value).toList();
  }

  /// Убирает пустые строки в начале/конце и подряд идущие пустые строки.
  static List<LyricsLine> _dropEdgeBlanks(List<LyricsLine> input) {
    final result = <LyricsLine>[];
    for (final line in input) {
      if (line.text.isEmpty && (result.isEmpty || result.last.text.isEmpty)) {
        continue;
      }
      result.add(line);
    }
    while (result.isNotEmpty && result.last.text.isEmpty) {
      result.removeLast();
    }
    return result;
  }

  static String _formatStamp(Duration time) {
    final total = time.inMilliseconds < 0 ? 0 : time.inMilliseconds;
    final minutes = total ~/ 60000;
    final seconds = (total ~/ 1000) % 60;
    final hundredths = (total % 1000) ~/ 10;
    return '[${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}.'
        '${hundredths.toString().padLeft(2, '0')}]';
  }
}
