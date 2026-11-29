# 2. Ручная синхронизация в lyrics-панели

Всё состояние живёт в `_PlayerLyricsFieldState` (`player_lyrics_panel.dart`).

## Вход

- Кнопка внизу справа: `Sync` (plain), `Resync` (уже synced), `Add lyrics`
  (текст не найден), `Done` (в режиме). Ключ `lyrics_action_button`.
- Для synced-текста кнопка прозрачна (`AnimatedOpacity` + `IgnorePointer`) и
  проявляется на 1.6 с при скролле (`_revealSyncButton`).
- Альтернативный вход — `Save & sync` из редактора: `syncRequest` в панели,
  `_pendingSync` → `_enterSyncMode()` после загрузки lyrics.
- Внутри `_enterSyncMode()`:
  - драфт берётся из `_draft` или строится из `_lyrics`;
  - `_syncView` — стабильный `Lyrics` view драфта (не пересоздаётся на каждом
    тапе, иначе дёргается раскладка);
  - `_syncCurrent` = индекс строки перед первой без времени; пустые строки
    тоже штампуются; если всё размечено — начинаем с первой;
  - выставляется `lyricsSyncModeProvider = true`;
  - плеер перематывается ко времени предыдущей строки (или 0).

## Штамп

`_syncStamp()` тапает только **цель** — строку `index == _syncCurrent + 1`:

```
stamp = _clock.rawPosition
      - Duration(milliseconds: lyricsSyncReactionProvider)
      - lyricsTimingProvider.outputDelay
 clamp 0, затем stamp <= previous.time → previous.time + 1 ms
 clamp к item.duration
```

- `manualOffset` **не** вычитается (иначе двойная компенсация).
- Новый `_draft` сразу сохраняется через `LyricsOverridesProvider.save`
  (`_saveDraft`, автосейв), haptic medium, `_scrollToLine(index, animate: true)`.
- `_lyrics = updated.toLyrics()` — пока не все строки размечены, плеер покажет
  обычный текст.

## Undo

`_syncUndo` — стек `(lineId, previous, rewindTo)`:
- `rewindTo` = время предыдущей строки на момент штампа (или 0);
- `_syncUndoStamp()` восстанавливает время, `_syncCurrent = index - 1`,
  **перематывает плеер** на `rewindTo`, сохраняет драфт, haptic weak.

## Визуал

- Текущая строка: `highlight` — полный цвет, scale 1.05, без блюра.
- Цель: `role = future`, `target = true`, Semantics
  `"<text or Instrumental break>, tap when this line starts"`.
- `_blurFor` в sync-режиме симметричный по расстоянию от текущей (и сверху,
  и снизу) и не зависит от настройки blur.
- Интерлюдия (пустая строка) рисует три точки через `_paintInterlude`:
  **один `Paint` с линейным градиентом**, как у обычной строки; полоса проезжает
  сверху вниз и закрашивает все точки одновременно. Нельзя возвращать
  последовательный `lit`-blur по точкам — это была ошибка.
- Внизу три pill одинаковой высоты (44) на одной линии:
  `Undo` слева (`lyrics_sync_undo_button`), прогресс `N / M` по центру
  (`lyrics_sync_progress`), `Done` справа (`lyrics_action_button`).
  Подсказок над прогрессом нет.

## Связь с плеером

- `lyricsSyncModeProvider` выставляется на входе и сбрасывается на выходе;
  `PlayerControls` в этом режиме показывает `replay_5` / `forward_5` вместо
  prev/next (`_seekBy`), seek идёт от `_position` подписки на `positionStream`.
- `dispose()` панели сбрасывает провайдер через заранее сохранённый
  `_syncModeController` — **нельзя** дотрагиваться до `ref` в `dispose`.
- `seekIgnoreWindow` (по умолчанию 250 мс) — окно игнорирования позиции после
  seek; в тестах обнуляется.
