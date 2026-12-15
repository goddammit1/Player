// lib/core/lyrics/lyrics_draft.dart
//
// Редактируемый драфт текста песни.
//
// В отличие от [Lyrics], время строки nullable: пока пользователь не
// заштамповал строку, у неё нет метки. Драфт хранится в settings как JSON,
// а в плеер попадает уже через [LyricsDraft.toLyrics]:
//   • все непустые строки размечены → synced-LRC;
//   • есть неразмеченные → обычный текст, но тайминги остаются в драфте.

import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'lyrics.dart';
import 'lyrics_sections.dart';

int _idCounter = 0;

String _newLineId() {
  _idCounter++;
  return 'l${DateTime.now().microsecondsSinceEpoch}_$_idCounter';
}

/// Одна строка драфта.
class LyricsDraftLine {
  const LyricsDraftLine({required this.id, required this.text, this.time});

  /// Стабильный id строки: используется для контроллеров и undo.
  final String id;

  final String text;

  /// null — строка ещё не синхронизирована.
  final Duration? time;

  LyricsDraftLine copyWith({
    String? text,
    Duration? time,
    bool clearTime = false,
  }) {
    return LyricsDraftLine(
      id: id,
      text: text ?? this.text,
      time: clearTime ? null : (time ?? this.time),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'text': text,
    't': time?.inMilliseconds,
  };

  /// Возвращает null для битых записей.
  static LyricsDraftLine? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final textValue = map['text'];
    final text = textValue is String ? textValue : '';

    var id = map['id'] as String?;
    if (id == null || id.isEmpty) id = _newLineId();

    final rawTime = map['t'];
    Duration? time;
    if (rawTime is num && rawTime.toInt() >= 0) {
      time = Duration(milliseconds: rawTime.toInt());
    }

    return LyricsDraftLine(id: id, text: text, time: time);
  }
}

/// Полный драфт: строки плюс время последнего сохранения.
class LyricsDraft {
  const LyricsDraft({required this.lines, this.updatedAt});

  factory LyricsDraft.empty() => const LyricsDraft(lines: <LyricsDraftLine>[]);

  factory LyricsDraft.fromLyrics(
    Lyrics lyrics, {
    String Function()? idGenerator,
  }) {
    final nextId = idGenerator ?? _newLineId;
    if (lyrics.instrumental || lyrics.isEmpty) return LyricsDraft.empty();
    return LyricsDraft(
      lines: <LyricsDraftLine>[
        for (final line in lyrics.lines)
          if (!isLyricsSectionTag(line.text))
            LyricsDraftLine(
              id: nextId(),
              text: line.text,
              time: lyrics.synced ? line.time : null,
            ),
      ],
    );
  }

  /// Создаёт драфт из вставленного текста.
  ///
  /// Если вставлен LRC — тайминги сохраняются. Иначе строки остаются
  /// неразмеченными, внутренние пустые строки сохраняются как разделители.
  factory LyricsDraft.fromText(String text, {String Function()? idGenerator}) {
    final nextId = idGenerator ?? _newLineId;
    final normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

    final parsed = Lyrics.parse(normalized);
    if (parsed != null && parsed.synced && !parsed.instrumental) {
      return LyricsDraft.fromLyrics(parsed, idGenerator: nextId);
    }

    final rows = stripLyricsSectionTags(normalized.split('\n'))
      ..removeWhere(Lyrics.isTimedSectionRow);
    while (rows.isNotEmpty && rows.last.trim().isEmpty) {
      rows.removeLast();
    }
    while (rows.isNotEmpty && rows.first.trim().isEmpty) {
      rows.removeAt(0);
    }
    return LyricsDraft(
      lines: <LyricsDraftLine>[
        for (final row in rows)
          LyricsDraftLine(id: nextId(), text: row.trimRight(), time: null),
      ],
    );
  }

  /// Сливает новый текст со старыми таймингами.
  ///
  /// Пользователь редактирует одно текстовое поле, поэтому нужно сопоставить
  /// старые строки с новыми. Для этого используется LCS по точному тексту:
  /// неизменённые строки сохраняют id и время, вставленные и изменённые
  /// строки получают новые id и остаются без времени. Удаление строки убирает
  /// её тайминг, не сдвигая остальные.
  ///
  /// Если вставлен LRC — тайминги берутся из него (импорт, не merge).
  factory LyricsDraft.mergeText(
    LyricsDraft old,
    String text, {
    String Function()? idGenerator,
  }) {
    final nextId = idGenerator ?? _newLineId;
    final normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

    final parsed = Lyrics.parse(normalized);
    if (parsed != null && parsed.synced && !parsed.instrumental) {
      return LyricsDraft.fromText(normalized, idGenerator: nextId);
    }

    final rows = stripLyricsSectionTags(normalized.split('\n'))
      ..removeWhere(Lyrics.isTimedSectionRow);
    while (rows.isNotEmpty && rows.last.trim().isEmpty) {
      rows.removeLast();
    }
    while (rows.isNotEmpty && rows.first.trim().isEmpty) {
      rows.removeAt(0);
    }

    // Теги структуры не должны сопоставляться LCS и сохранять тайминги.
    final oldLines = old.lines
        .where((line) => !isLyricsSectionTag(line.text))
        .toList();
    final n = oldLines.length;
    final m = rows.length;
    if (n == 0 || m == 0) {
      return LyricsDraft(
        lines: <LyricsDraftLine>[
          for (final row in rows)
            LyricsDraftLine(id: nextId(), text: row.trimRight()),
        ],
      );
    }

    // dp[i][j] — длина LCS(oldLines[0..i), rows[0..j)).
    final dp = List<List<int>>.generate(
      n + 1,
      (_) => List<int>.filled(m + 1, 0),
    );
    for (var i = 1; i <= n; i++) {
      for (var j = 1; j <= m; j++) {
        dp[i][j] = oldLines[i - 1].text == rows[j - 1].trimRight()
            ? dp[i - 1][j - 1] + 1
            : math.max(dp[i - 1][j], dp[i][j - 1]);
      }
    }

    // oldByNew[j] — индекс старой строки, сопоставленной с новой j (или -1).
    final oldByNew = List<int>.filled(m, -1);
    var i = n;
    var j = m;
    while (i > 0 && j > 0) {
      if (oldLines[i - 1].text == rows[j - 1].trimRight()) {
        oldByNew[j - 1] = i - 1;
        i--;
        j--;
      } else if (dp[i - 1][j] >= dp[i][j - 1]) {
        i--;
      } else {
        j--;
      }
    }

    return LyricsDraft(
      lines: <LyricsDraftLine>[
        for (var k = 0; k < m; k++)
          oldByNew[k] >= 0
              ? oldLines[oldByNew[k]].copyWith(text: rows[k].trimRight())
              : LyricsDraftLine(id: nextId(), text: rows[k].trimRight()),
      ],
    );
  }

  final List<LyricsDraftLine> lines;
  final DateTime? updatedAt;

  bool get hasAnyText => lines.any((line) => line.text.trim().isNotEmpty);

  int get timedCount => lines.where((line) => line.time != null).length;

  /// Все непустые строки имеют время. Пустые строки-интерлюдии могут быть
  /// неразмеченными — в synced-вывод они просто не попадут.
  bool get fullyTimed =>
      hasAnyText &&
      lines
          .where((line) => line.text.trim().isNotEmpty)
          .every((line) => line.time != null);

  /// Отпечаток содержимого для проверки несохранённых изменений.
  String get fingerprint => jsonEncode(<Object>[
    for (final line in lines)
      <Object?>[line.id, line.time?.inMilliseconds, line.text],
  ]);

  /// Преобразует драфт в текст для плеера.
  ///
  /// null, если в драфте нет ни одной непустой строки.
  Lyrics? toLyrics({String provider = 'Edited'}) {
    if (!hasAnyText) return null;

    if (fullyTimed) {
      final timed = lines.where((line) => line.time != null).toList();
      final indexed = timed.asMap().entries.toList();
      indexed.sort((a, b) {
        final byTime = a.value.time!.compareTo(b.value.time!);
        return byTime != 0 ? byTime : a.key.compareTo(b.key);
      });
      final ordered = indexed.map((entry) => entry.value).toList();
      if (ordered.isEmpty) return null;
      return Lyrics(
        lines: <LyricsLine>[
          for (final line in ordered)
            LyricsLine(time: line.time!, text: line.text),
        ],
        synced: true,
        source: LyricsSource.online,
        provider: provider,
      );
    }

    var start = 0;
    var end = lines.length;
    while (start < end && lines[start].text.trim().isEmpty) {
      start++;
    }
    while (end > start && lines[end - 1].text.trim().isEmpty) {
      end--;
    }
    if (start >= end) return null;

    return Lyrics(
      lines: <LyricsLine>[
        for (var i = start; i < end; i++)
          LyricsLine(time: Duration.zero, text: lines[i].text),
      ],
      synced: false,
      source: LyricsSource.online,
      provider: provider,
    );
  }

  LyricsDraft copyWith({List<LyricsDraftLine>? lines, DateTime? updatedAt}) {
    return LyricsDraft(
      lines: lines ?? this.lines,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'v': 1,
    if (updatedAt != null) 'updatedAtMs': updatedAt!.millisecondsSinceEpoch,
    'lines': <Object>[for (final line in lines) line.toJson()],
  };

  /// Возвращает null для битых записей или неизвестной версии.
  static LyricsDraft? tryParse(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final map = Map<String, dynamic>.from(decoded);
      final version = (map['v'] as num?)?.toInt() ?? 1;
      if (version != 1) return null;

      final rows = map['lines'];
      if (rows is! List) return null;

      final lines = <LyricsDraftLine>[];
      for (final row in rows) {
        final line = LyricsDraftLine.tryParse(row);
        if (line != null && !isLyricsSectionTag(line.text)) lines.add(line);
      }

      final rawUpdated = map['updatedAtMs'];
      DateTime? updatedAt;
      if (rawUpdated is num) {
        updatedAt = DateTime.fromMillisecondsSinceEpoch(rawUpdated.toInt());
      }

      return LyricsDraft(lines: lines, updatedAt: updatedAt);
    } catch (error) {
      debugPrint('[LyricsDraft] Bad record: $error');
      return null;
    }
  }
}
