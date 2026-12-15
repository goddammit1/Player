// lib/core/lyrics/lyrics_sections.dart
//
// Строки-теги структуры трека: [Chorus], [Verse 1], [Bridge], [Припев], ...
//
// Genius отдаёт их в тексте песни отдельными строками. Эти строки не являются
// словами песни: они не должны попадать ни в отображение, ни в драфт ручной
// синхронизации, иначе становятся целью для штампа и портят индексы/прогресс.
//
// Удаляем только строки из одного или нескольких непустых тегов, например
// `[Intro][Verse]` или `[Verse: Singer [guest]] [Spoken]`. Ад-либы вроде
// `[laughs]` тоже считаются тегами. Если вне скобок есть слова или скобки
// не сбалансированы, сохраняем строку целиком.

/// True, если [line] состоит только из тегов секций и пробелов.
///
/// Временные метки `[00:12.50]` и `[offset:+500]` тоже выглядят как `[...]`,
/// но это не секции: их трогать нельзя.
bool isLyricsSectionTag(String line) {
  final text = line.trim();
  if (!text.startsWith('[') || !text.endsWith(']')) return false;

  var depth = 0;
  var start = 0;
  var hasContent = false;
  for (var i = 0; i < text.length; i++) {
    final char = text[i];
    if (char == '[') {
      if (depth == 0) start = i;
      hasContent = false;
      depth++;
    } else if (char == ']') {
      if (depth == 0 || !hasContent) return false;
      depth--;
      if (depth == 0) {
        final tag = text.substring(start, i + 1);
        if (_timestampLike.hasMatch(tag) ||
            tag.toLowerCase().startsWith('[offset:')) {
          return false;
        }
      }
    } else if (char.trim().isNotEmpty) {
      if (depth == 0) return false;
      hasContent = true;
    }
  }
  return depth == 0;
}

final RegExp _timestampLike = RegExp(
  r'^\[\s*\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?\s*\]$',
);

/// Убирает целые строки-теги из [lines], сохраняя порядок остальных.
List<String> stripLyricsSectionTags(Iterable<String> lines) =>
    lines.where((line) => !isLyricsSectionTag(line)).toList();
