# 1. Обзор архитектуры

## Слои

```
UI входа
  TrackActionsGroup (track_settings_sheet.dart) → Edit lyrics → showLyricsEditorSheet
  PlayerBottomActions → onSyncLyrics → PlayerPage._requestLyricsSync → syncRequest в панель
  PlayerLyricsField → кнопка Sync/Done/Add lyrics/Resync

Редактор текста
  lib/ui/widgets/lyrics_editor_sheet.dart — полноразмерная шторка, одно текстовое поле

Синхронизация
  lib/ui/pages/player/player_lyrics_panel.dart — режим внутри панели, штампы по тапу

Модель/хранение
  lib/core/lyrics/lyrics_draft.dart               — LyricsDraft + mergeText (LCS)
  lib/core/lyrics/lyrics_override_repository.dart — settings, ключ lyrics_override_v1_<globalId>
  lib/core/lyrics/lyrics.dart                      — Lyrics/LyricsLine, парсер, indexAt
  lib/core/lyrics/lyrics_sections.dart            — удаление строк-тегов [Chorus]/[Припев]
  lib/core/lyrics/genius_lyrics.dart              — Genius: поиск + HTML страницы (только plain)
  lib/core/lyrics/playback_clock.dart             — rawPosition / position
  lib/core/lyrics/lyrics_timing.dart              — outputDelay
  lib/core/lyrics/lyrics_providers.dart           — провайдеры
```

## Ключевые модели

### `Lyrics` / `LyricsLine`
`time` **non-nullable**. Для plain-текста все строки имеют `Duration.zero`.
`Lyrics.parse` умеет LRC, сортирует по времени; `indexAt(position)` требует
отсортированных таймингов.

**Инвариант:** целые строки вида `[...]` (`[Chorus]`, `[Verse 1]`, `[Припев]`)
удаляются до попадания в модель — в Genius-экстракторе, в `Lyrics.parse` и во
всех фабриках `LyricsDraft`. В `Lyrics`/`LyricsDraft` их нет, поэтому sync
не штампует секции и не сдвигает индексы. Строки вида `text [Chorus]` не
трогаются.

### `LyricsDraft`
Отдельная модель для редактирования: `LyricsDraftLine(id, text, time?)`, где `time`
nullable. Правила:

- `fullyTimed` — **все непустые** строки имеют время; пустые строки-интерлюдии
  могут быть не размечены.
- `toLyrics()`:
  - если `fullyTimed` → synced, строки сортируются по времени (стабильно), пустые
    строки без времени опускаются;
  - иначе → plain, края обрезаются, внутренние пустые остаются.
- `fingerprint` — jsonEncode `[id, timeMs, text]`; используется, чтобы отличить
  собственный save от внешней правки.
- `mergeText(old, text)` — LCS по точному тексту строк: неизменённые строки
  сохраняют id и время, новые/изменённые получают новые id и `time = null`.
  Если вставлен LRC — берём тайминги из него (`fromText`).

### `PlaybackClock`
- `rawPosition` — сырая позиция (+ экстраполяция до 2000 мс), **без `offset`**.
- `position` — `rawPosition - offset`, кламп к нулю; используется для active-строк.
- `setPosition` клампит к нулю и перезапускает Stopwatch; на паузе экстраполяция
  не замораживается в `_base`.

### `LyricsTimingState`
`offset = manualOffset + outputDelay`; `outputDelay` = 200 ms только для wireless.
`manualOffset` сейчас нигде не выставляется.

## Поток данных

1. `PlayerLyricsField._loadLyrics()`:
   - сначала `lyricsOverridesProvider.load(globalId)`; если override есть —
     `_lyrics = override.toLyrics()`, `_draft = override`, **сети нет**;
   - иначе проверяется `LyricsQuery.valid` и `LyricsRepository.fetch`;
   - `_queryKey` + `_loadedGlobalId` защищают от подмены трека с одинаковым
     поисковым ключом.
2. `LyricsService` кэширует по `LyricsQuery.key`, поэтому сравнение `globalId`
   в панели обязательно. Порядок источников: LRCLIB → lrcmux → Genius. Genius
   вызывается только если остальные не дали текста и возвращает **plain**
   (`synced: false`); при найденном synced/plain тексте Genius не дёргается.
3. Подписка на `lyricsOverridesProvider.changes` перезагружает панель. В sync-режиме
   собственные save определяются по совпадению `fingerprint` и игнорируются.

## Что где редактируется

- **Текст** — только шторка `showLyricsEditorSheet`.
- **Тайминги** — только `PlayerLyricsField` (sync-режим).
- `Unsync lyrics` в редакторе очищает тайминги, сохраняя текст.
- `Reset lyrics` удаляет override целиком (возвращается загрузка из сети).
