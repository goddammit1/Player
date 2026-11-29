# 3. Редактор текста и точки входа

## Шторка редактора

`lib/ui/widgets/lyrics_editor_sheet.dart`:

```dart
enum LyricsEditorResult { cancelled, saved, savedAndSync, unsynced, reset }

Future<LyricsEditorResult> showLyricsEditorSheet(
  BuildContext context, {
  required Track track,
  required String globalId,
  bool canSync = false,
  Lyrics? initialLyrics,
});
```

Открывается через `showDesktopModalSheet` (`maxWidth: 640`, `enableDrag: false`,
`isScrollControlled: true`, высота `min(maxHeight*0.94, 760)`).

Содержимое: drag handle, заголовок `Edit lyrics` и «artist — title», меню `⋯`
(`Reset lyrics`), одно `TextField` (ключ `lyrics_text_field`, Enter = новая
строка), футер «One line per lyric line · N timed», кнопки
`Save` (`lyrics_save_button`), `Unsync lyrics` (`lyrics_unsync_button`) и
`Save & sync` (`lyrics_save_sync_button`, только при `canSync`).

- Загрузка: override → `initialLyrics` → сеть по `LyricsQuery` → пустой драфт.
- `Save` использует `LyricsDraft.mergeText`: неизменённые строки сохраняют
  тайминги, изменённые становятся без времени.
- `Unsync` очищает все тайминги, сохраняя текст; `Reset` удаляет override.
- `PopScope` спрашивает `Discard changes?`, если текст отличается от исходного.

## Точки входа

1. **`Edit lyrics` в `TrackActionsGroup`** (`track_settings_sheet.dart`).
   Плитка после `Edit info`, подпись `Edited` / `Text`. Передаёт `canSync` только
   если есть `onSyncLyrics` (то есть вызвано из плеера).
2. **`Add lyrics` в lyrics-панели** — при `notFound`/`error` открывает ту же
   шторку с `canSync: true`.
3. **`Save & sync`** — из шторки. Результат `savedAndSync` закрывает шторку
   настроек и дёргает callback.

## Plumbing `Save & sync`

```
TrackActionsGroup.onSyncLyrics
  ← _TrackSettingsSheet.onSyncLyrics
  ← showTrackSettingsSheet(onSyncLyrics:)
  ← PlayerBottomActions.onSyncLyrics
  ← PlayerPage._requestLyricsSync()
       setState(_lyricsMode = true; _lyricsSyncRequest++)
       _lyricsAnim.forward()
  → PlayerLyricsField(syncRequest: _lyricsSyncRequest)
       didUpdateWidget: если request вырос → _pendingSync = true
       _loadLyrics() → _consumePendingSync() → _enterSyncMode()
```

`TrackActionsGroup` используется и вне плеера (desktop now-playing, очередь,
поиск) — там `onSyncLyrics == null`, кнопки `Save & sync` нет, шторка не закрывается.
