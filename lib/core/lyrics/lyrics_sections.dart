// lib/core/lyrics/lyrics_sections.dart
//
// Строки-теги структуры трека: [Chorus], [Verse 1], [Bridge], [Припев], ...
//
// Genius отдаёт их в тексте песни отдельными строками. Эти строки не являются
// словами песни: они не должны попадать ни в отображение, ни в драфт ручной
// синхронизации, иначе становятся целью для штампа и портят индексы/прогресс.
//
// Удаляем ТОЛЬКО целую строку вида `[...]`. Строки вроде `Some text [Chorus]`
// остаются нетронутыми. Следствие требования «строки формата [...]»: вместе
// с секциями удаляются и ад-либы вида `[laughs]` — если это понадобится
// поменять, заменить регулярку на allowlist известных названий секций.

/// True, если [line] — целая строка-тег вида `[Chorus]`.
///
/// Временные метки `[00:12.50]` и `[offset:+500]` тоже выглядят как `[...]`,
/// но это не секции: их трогать нельзя.
bool isLyricsSectionTag(String line) {
  final trimmed = line.trim();
  if (!_sectionTag.hasMatch(trimmed)) return false;
  if (_timestampLike.hasMatch(trimmed)) return false;
  if (trimmed.toLowerCase().startsWith('[offset:')) return false;
  return true;
}

final RegExp _sectionTag = RegExp(r'^\[[^\[\]]+\]$');
final RegExp _timestampLike = RegExp(
  r'^\[\s*\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?\s*\]$',
);

/// Убирает целые строки-теги из [lines], сохраняя порядок остальных.
List<String> stripLyricsSectionTags(Iterable<String> lines) =>
    lines.where((line) => !isLyricsSectionTag(line)).toList();
