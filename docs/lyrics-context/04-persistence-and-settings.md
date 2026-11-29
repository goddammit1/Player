# 4. Хранение, провайдеры, настройки, бэкап

## Провайдеры (`lib/core/lyrics/lyrics_providers.dart`)

| Провайдер | Назначение |
|---|---|
| `lyricsServiceProvider` | `LyricsService`, поиск LRCLIB/lrcmux + кэш |
| `lyricsTimingProvider` | `LyricsTimingState` (output/offset) |
| `lyricsOverridesProvider` | `LyricsOverrides` → `LyricsOverrideRepository.instance` |
| `lyricsSyncReactionProvider` | int мс, 0..500, шаг 50, по умолчанию 250 |
| `lyricsSyncModeProvider` | bool, активен ли sync в панели |

Константы: `kLyricsSyncReactionMinMs/MaxMs/StepMs/DefaultMs`.

## Хранилище правок

`LyricsOverrideRepository` (singleton, интерфейс `LyricsOverrides` для тестов):
- ключ `settings`: `lyrics_override_v1_<globalId>`;
- `ensureLoaded / reload / load / forGlobalId / hasOverride / save / reset /
  changes` (broadcast `Stream<String>` globalId);
- `save` отбрасывает пустой драфт (`ArgumentError`), ставит `updatedAt`;
- `reload` эмитит объединение старых и новых ключей (после импорта бэкапа);
- `resetForTesting / putForTesting` для тестов.

Новые миграции БД не нужны: таблица `settings` уже есть и уже попадает в полный
бэкап. `main.dart` вызывает `ensureLoaded()` при старте,
`FullBackup.importFromFile` — `reload()`.

Компенсация реакции хранится в `settings` как `lyrics_sync_reaction_ms`;
слайдер находится в `Appearance → Lyrics` (`appearance_page.dart`, `ListTile`
`Tap compensation`). `backup_page.dart` после импорта дёргает `reload()` у
`lyricsSyncReactionProvider`.

## Кэш

`cache_page.dart`: «Clear lyrics cache» удаляет только скачанный кэш; текст
пользователя остаётся (копия обновленасоответствующим образом).

## Задержки вывода

`LyricsTimingState.outputDelay` = 200 ms для wireless. Используется в штампе.
`offset = manualOffset + outputDelay` используется только для подсветки строк
в обычном режиме; `manualOffset` сейчас не выставляется.
