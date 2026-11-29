# 5. Тесты и известные грабли

## Тесты

- `test/core/lyrics/lyrics_draft_test.dart` — fromLyrics/fromText, toLyrics,
  JSON, fingerprint, **mergeText (LCS)**: вставка/удаление/правка, LRC.
- `test/core/lyrics/lyrics_override_repository_test.dart` — settings, changes,
  reload, битые JSON, отказ от пустого драфта. Использует `TestHarness`.
- `test/core/lyrics/playback_clock_test.dart` — rawPosition/position/пауза.
- `test/core/lyrics/lyrics_timing_test.dart`, `lyrics_query_test.dart`.
- `test/core/lyrics/lyrics_parser_test.dart` — LRC/plain, а также удаление
  строк-тегов `[Chorus]`/`[Verse 1]`/`[Припев]`, включая timed-строки.
- `test/core/lyrics/genius_lyrics_test.dart` — поиск Genius, strict-матчинг
  артиста/названия/версии, парсинг HTML (шапка, несколько контейнеров, `<br>`),
  ошибки 401/403/429/5xx.
- `test/core/lyrics/lyrics_service_test.dart` — fallback на Genius только когда
  нет текста, понижение synced до plain, error/notFound, кэш.
- `test/ui/lyrics_editor_sheet_test.dart` — шторка: редактирование, Save,
  Save & sync, mergeText таймингов, Unsync, Reset, disabled Save.
- `test/ui/lyrics_override_panel_test.dart` — override без сети, кнопка,
  synced-кнопка проявляется после скролла, тап по цели ставит 9750 ms
  (10 s − 250 ms), Undo + отмотка времени, интерлюдия как цель.
- `test/ui/player_controls_sync_test.dart` — prev/next ↔ ±5 s.
- `test/ui/track_settings_lyrics_tile_test.dart` — плитка и callback Save & sync.
- `test/ui/player_lyrics_test.dart` — старые тесты панели (не трогать без нужды).

Фейки: `test/support/fake_lyrics_overrides.dart` (`FakeLyricsOverrides`,
`NoopLyricsOverrides`). В `player_lyrics_test.dart` обязателен no-op override.

## Грабли (проверены на практике)

1. **`ref.listen` только в `build`**, не в `initState` — иначе assertion
   `consumer.dart:600` и красный экран плеера.
2. **Не использовать `ref` в `dispose`** — держи `StateController` заранее.
3. **`Future.delayed` внутри `testWidgets` живёт в фейковом времени** и никогда
   завершится без pump; либо `tester.pump(duration)`, либо `tester.runAsync`
   (последнее флакает при параллельных изолях).
4. **Собственный save эмитит `changes`** — сравнивай `fingerprint`, иначе
   панель выйдет из sync после каждого тапа.
5. **`LyricsDraft.toLyrics()` обрезает пустые края** — в sync-режиме используй
   `_syncView` из полного драфта.
6. **Не пересоздавай `_syncView` на каждом тапе** — это вызывает пересчёт
   раскладки и scroll-jump.
7. **`pumpAndSettle` может не завершиться** из‑за пружин/анимаций; в тестах
   панели использовать ограниченные pump-ы.
8. **При удалении UI после загрузки не забудь `setState`** — кнопки останутся
   выключенными (была реальная ошибка с Save).
9. **`PageRouteBuilder` с `opaque: false`** нужен только если под маршрутом
   должна быть видна панель; в текущем дизайне редактор — шторка, маршрут не используется.
10. **HapticHelper в тестах** — переопределять `vibrationEnabledProvider`.
11. **blurring точек интерлюдии** — только общий blur по расстоянию, не
    последовательный per-dot lit/blur.
12. **Genius: первый `div[data-lyrics-container="true"]` — не весь текст.**
    На живой странице их три: первый содержит шапку (контрибьюторы, переводы,
    bio) и начало, второй пустой, продолжение — в третьем. Нужно удалить
    `[data-exclude-from-selection]` и склеить все непустые контейнеры.
    `element.text` теряет `<br>` — обходить DOM вручную.
13. **Не подменять `User-Agent` на браузерный при запросе страницы Genius.**
    Cloudflare сравнивает UA с TLS-fingerprint'ом Dart и отдаёт 403. С штатным
    UA Dart'а страница отдаётся с 200 (проверено живым запросом).
14. **Genius search иногда возвращает JSON строкой** (content-type не
    `application/json`), и Dio не декодирует её. В `_search` есть ручной
    `jsonDecode` — не удалять. В моках HTML надо отдавать с
    `content-type: text/html`, иначе `http_mock_adapter` JSON-кодирует строку
    и в атрибутах появляются экранированные кавычки.
15. **Матчинг названий/артистов:** в Genius может быть «Проблемный ребёнок
    (A Problem Child)» и артист «TEEN (RUS)», а в метаданных — «Проблемный
    ребенок» и «TEEN». Нормализуем `ё→е`, сравниваем ещё по словам и снимаем
    скобки у артиста **до** нормализации (иначе «TEEN (RUS)» → «teen rus»).
    Строгого `==` недостаточно. Это не связано с обложками: у обложек свой
    матчинг в `ArtworkProvider`.
16. Soulseek/playlist тесты в полном прогоне падают задолго до фичи — не
    принимать их за регрессию lyrics.
