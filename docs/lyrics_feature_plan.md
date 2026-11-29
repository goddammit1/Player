# Тексты песен в плеере — контекст модуля

> Этот документ — карта модуля для разработчика (в том числе для агента в новой
> сессии). Он описывает, как всё устроено и **почему**, чтобы можно было безопасно
> менять код, не перечитывая 1500 строк виджета. Историю «что и когда поменяли»
> здесь искать не нужно — только актуальное состояние и invariant'ы.

## 1. Что модуль делает и чего не делает

**Делает:** по метаданным текущего `MediaItem` находит текст песни онлайн,
парсит LRC (синхронный) или plain-текст, кэширует результат в памяти и на диске,
показывает в отдельном lyrics-режиме плеера с подсветкой активной строки,
авто-скроллом и переходом по тапу; компенсирует задержку беспроводного вывода
одним и тем же сдвигом для текста и для фонового градиента.

**Не делает:** не хранит состояние загрузки в Riverpod (оно живёт в виджете),
не сохраняет ручную правку таймингов (есть только точка входа), не определяет
active-аудиомаршрут на десктопе, не добавляет новых пакетов.

**Границы:** геометрия сцены, малый ряд и морфинг обложки задаются снаружи
(`player_page.dart`, `player_morph.dart`); lyrics-модуль только занимает место
большой обложки и поставляет ключи слотов для полётов.

## 2. Карта файлов

### Ядро (`lib/core/lyrics/`)

| Файл | Что внутри | Ключевые символы |
|---|---|---|
| `lyrics.dart` | Модель и парсер LRC/plain | `Lyrics`, `LyricsLine`, `LyricsSource`, `Lyrics.parse`, `indexAt`, `toText` |
| `lyrics_query.dart` | Нормализация метаданных, ключ кэша | `LyricsQuery`, `.key`, `.valid` |
| `lyrics_service.dart` | HTTP, выбор результата, кэш, дедупликация | `LyricsFetchStatus`, `LyricsFetchResult`, `LyricsRepository`, `LyricsService`, `_resolve`, `cacheStats`, `clearCache` |
| `lyrics_timing.dart` | Тип вывода и единый сдвиг таймингов | `AudioOutputKind`, `LyricsTimingState`, `classifyAudioOutputs`, `LyricsTimingNotifier`, `.offset`, `.manualOffset` |
| `lyrics_providers.dart` | Два синглтона на `ProviderScope` | `lyricsServiceProvider`, `lyricsTimingProvider` |

### UI

| Файл | Роль |
|---|---|
| `lib/ui/pages/player/player_lyrics_panel.dart` | `PlayerLyricsField` (поле текста, состояния, анимации, скролл, seek), `PlayerLyricsTrackRow` (малый ряд), `_PlaybackClock`, `_LyricsLineView`, `_LyricsLinePainter` |
| `lib/ui/pages/appearance_page.dart` | `_LyricsSection` — 4 настройки (градиент, блюр, размер, вес шрифта) |
| `lib/ui/widgets/track_details_sheet.dart` | Строка `Output` (`Wireless/Wired` + сдвиг), фон всей шторки = `colors.background` |
| `lib/ui/pages/cache_page.dart` | Раздел «Lyrics Cache»: размер/очистка через сервис |

### Интеграция за пределами модуля

| Файл | Что связывает |
|---|---|
| `lib/ui/pages/player_page.dart` | Монтирует `PlayerLyricsField` при `f > 0`; `PlayerLyricsTrackRow` всегда; создаёт `PlayerBackground` с `timingOffset`; читает `lyricsServiceProvider` |
| `lib/ui/pages/player/player_background.dart` | Прокидывает `timingOffset` в градиент |
| `lib/ui/pages/player/player_loudness_gradient.dart` | Подписки на позицию/огибающую, тикер, `_livePosition`, вызов `_dynamics.envelopePosition()` |
| `lib/core/audio/loudness_glow_dynamics.dart` | `timingOffset`, `envelopePosition()`, body/punch динамика свечения |
| `lib/core/providers/appearance_provider.dart` | 4 `StateNotifier` + ключи БД для настроек lyrics |
| `lib/ui/pages/backup_page.dart` | После `FullBackup.importFromFile` вызывает `reload()` у всех 4 провайдеров |
| `lib/ui/pages/player/player_morph.dart` | Использует `kLyricsSmallArtSize/Radius` как точку посадки полёта |

### Тесты

- `test/core/lyrics/lyrics_parser_test.dart`, `lyrics_query_test.dart`, `lyrics_service_test.dart`, `lyrics_timing_test.dart` — 41 тест.
- `test/ui/player_lyrics_test.dart` — 19 виджет-тестов.
- `test/ui/track_details_sheet_test.dart` — 3 теста.
- `test/core/audio/loudness_glow_dynamics_test.dart` — 13 тестов динамики (4 из них — на сдвиг).

## 3. Потоки данных

### 3.1 Загрузка текста

```
MediaItem (artist/title/album/duration)
  → LyricsQuery(...)                    // нормализация, ключ = artist\u0001title\u0001секунды
  → PlayerLyricsField._loadLyrics()     // состояние в StatefulWidget + _generation
  → LyricsRepository.fetch(query)       // LyricsService: память → диск → сеть
  → LyricsFetchResult(status, lyrics)
  → setState(_status, _lyrics, _active)
```

Поиск: LRCLIB `get` → LRCLIB `search` (оценка: метки +40, штраф за разницу
длительности) → lrcmux `get` (`level=line`, приём при разнице ≤ 5 с) → перенос
пунктуации plain-текста LRCLIB на synced-строки lrcmux (порог совпадения 90%,
окно выравнивания 4 слова).

Кэш: LRU 24 записи в памяти; `<cache>/lyrics/<md5(key)>.json` (версия 3,
минимальная поддерживаемая 2; старые не-LRCLIB-записи инвалидируются).
`transportFailed` влияет **только** на выбор `error` vs `notFound`, когда нет
результата; найденный текст пишется на диск в любом случае. Записи сериализуются
через `_writeChain` (в тестах — `cacheWriteDone`). Ошибки и `notFound` не кэшируются.

### 3.2 Синхронизация строк

```
PlayerServiceInterface.positionStream
  → _onPosition → _PlaybackClock.setPosition() (сырая позиция, экстраполяция ≤ 2000 мс)
  → notifyListeners()                 // перерисовка активной строки
  → _updateActive(): Lyrics.indexAt(_clock.position)
  → setState(_active) → роли past/active/future → пружины opacity/scale
  → _scrollToActive() → Scrollable.ensureVisible(GlobalKey строки, alignment 0.5)
```

`_PlaybackClock.position` — единственная «текущая позиция» для lyrics: и поиск
активной строки, и `_lineProgress()` градиентной заливки берут её отсюда.

### 3.3 Сдвиг таймингов (wireless) и градиент

```
AudioSession.instance (Future) → devicesStream → LyricsTimingNotifier._onDevices
  → classifyAudioOutputs() → LyricsTimingState.output
  → .offset = manualOffset + (wireless ? 200 мс : 0)

  ├─ PlayerLyricsField.build: _clock.offset = offset
  │    position = raw − offset;  _seekTo: player.seek(time), clock = time + offset
  │
  └─ PlayerPage → PlayerBackground → PlayerLoudnessGradient
       → LoudnessGlowDynamics.envelopePosition(pos) = pos − offset
       → envelope.sampleAt(pos) / onsetBetween(last, pos)
```

Один и тот же `lyricsTimingProvider.select((s) => s.offset)` потребляется в обеих
ветках — это сделано намеренно, чтобы текст и фон не расходились при смене устройства.

## 4. Контракты и константы

| Что | Значение |
|---|---|
| API | `https://lrclib.net/api/get`, `/api/search`, `https://api.lrcmux.dev/get` |
| Кэш | `<cacheDir>/lyrics/`, JSON `{v, provider, instrumental, text}`, `md5(key).json` |
| Лимиты сервиса | `_memoryLimit=24`, `_version=3`, `_alignWindow=4`, `_minAligned=0.9`, допуск длительности lrcmux 5 с |
| Статусы | `LyricsFetchStatus.{loading, ok, notFound, error}` |
| Сдвиг | `LyricsTimingState.wirelessDelay = 200 мс` |
| Wireless-типы | `bluetoothA2dp`, `bluetoothSco`, `bluetoothLe`, `airPlay`, `carAudio` |
| Защита seek | `_ignorePositionUntil = 250 мс` |
| Авто-скролл | возобновление follow через 750 мс; анимация 520–900 мс, `easeInOutCubic` |
| Блюр | 1.25 / 2.5 / 3.75 / 5 по удалённости, максимум 4 строки |
| Размер/вес | 24/26/28 px; w500/w600/w700 (по умолчанию 24 и w600) |
| Ключи БД | `lyrics_text_size`, `lyrics_text_weight`, `lyrics_gradient_enabled`, `lyrics_blur_enabled` |
| Малый ряд | `kLyricsSmallArtSize=64`, `kLyricsSmallArtRadius=12` |

## 5. Решения и подводные камни — читать перед изменением

1. **Состояние загрузки живёт в `PlayerLyricsField`, а не в провайдере.**
   `State` держит `_status`, `_lyrics`, `_queryKey`, `_generation`. `_generation`
   защищает от позднего ответа предыдущего трека — **не удалять**. Сервис тоже
   дедуплицирует запросы (`_inFlight`), но это другой уровень защиты.

2. **`PlayerLyricsField` монтируется условно** (`if (f > 0)` в `player_page.dart`).
   При каждом выходе из lyrics-режима виджет уничтожается: теряются скролл,
   follow-состояние и пружины. Это осознанный trade-off против цены всегда
   смонтированного `ListView` с замером текста. Слот обложки рядом, наоборот,
   держат в дереве всегда (комментарий в `player_page.dart` про подписку на
   `playbackState`) — не путать эти два решения.

3. **`_PlaybackClock` — не просто позиция из стрима.** Он экстраполирует до 2 с
   между событиями. `setPlaying(false)` намеренно **не** записывает
   экстраполированное значение в `_base` (иначе был бы отскок назад при первом
   же событии). После тапа по строке `_ignorePositionUntil` на 250 мс глушит
   устаревшие события позиции, пока `seek` выполняется. В widget-тестах
   `DateTime.now()` не подменяется `fakeAsync`, поэтому это окно не «протекает»
   за счёт `pumpAndSettle`.

4. **Знак сдвига.** Для строк: `position = raw − offset` (строки появляются позже),
   а в `_seekTo` — наоборот, `clock = time + offset`, чтобы тап сразу активировал
   нужную строку. Для градиента: `envelopePosition = pos − offset`. Перепутанный
   знак даёт противоположный эффект: визуал опережает звук.

5. **Активная строка намеренно не умножается на пружинную прозрачность.**
   `_paintActive()` берёт цвета прямо из палитры. Если умножить на `alpha`, в
   момент активации получится «tertiary → secondary», чего код избегает.
   Асимметрия (атака мгновенная, затухание плавное) — следствие этого решения.
   Перед установкой шейдера `Paint.color` сбрасывается в white: в Skia цвет
   Paint модулирует шейдер и градиент тускнеет.

6. **`TextPainter` пересоздаётся при каждом repaint** (`refreshFillPainter()`),
   потому что `foreground: Paint` сериализуется в paragraph во время layout.
   Это стоимость (~1 layout абзаца на кадр активной строки), а не случайность.

7. **Авто-скролл центрирует по реальному `GlobalKey` через два post-frame
   колбэка**, а не по оценке `maxScrollExtent` в `ListView.builder`. Замена на
   расчёт смещения ломает центрирование при смене размера текста.

8. **Пустая synced-строка = интерлюдия** (три «дышащие» точки). Парсер схлопывает
   подряд идущие и крайние пустые строки (`_dropEdgeBlanks`), но сохраняет одну
   пустую между непустыми. Для доступности у неё `label: 'Instrumental break'`.

9. **Сериализация в кэш теряет до 9 мс** (`toText()` пишет сотые доли). Для кэша
   это приемлемо, но round-trip тесты не должны ожидать точного совпадения мс.

10. **Определение вывода — приближение и с задержкой.** На Android плагин
    `audio_session` слушает только `AudioDeviceCallback.onAudioDevicesAdded/Removed`,
    но **не смену активного маршрута**. Если A2DP-наушники уже подключены к моменту
    старта приложения, стартовый `getDevices()` может их не вернуть, и событие не
    придёт до повторного подключения — сдвиг остаётся 0, фон опережает звук.
    Лечение: `LyricsTimingNotifier.refresh()` делает явный `getDevices()`;
    `PlayerPage` вызывает его через `onAudioOutputProbe` на старте воспроизведения,
    когда маршрут уже активирован. Дополнительно при смене сдвига градиент на
    один цикл берёт сырую позицию вместо экстраполированной (`_pendingReanchor`),
    пока не придёт свежее событие позиции — иначе база `_positionAt` остаётся
    от момента без сдвига. Тап по строке «чинил» эффект именно потому, что seek
    порождал новое событие позиции и переякоривал базу.
    На десктопе тип маршрута недоступен → `wired` (ничего не делаем).
    `AudioSession.instance` — `Future`, `AudioDeviceType` помечен `@experimental`
    (правило подавлено в `analysis_options.yaml`). Подписка жива, пока жив
    `ProviderScope`.

11. **Настройки lyrics — 4 `StateNotifier` с БД.** У всех есть `seeded`-конструктор
    для тестов и `reload()`. После импорта полного бэкапа `backup_page.dart`
    обязан вызвать `reload()` у всех четырёх — иначе UI показывает старые значения
    до перезапуска.

12. **Параллельные `flutter test` конфликтуют** за `build/native_assets/windows/
    sqlite3.dll` (актуально для этой машины). Гонять наборы тестов последовательно.

## 6. Как делать типовые изменения

- **Изменить задержку:** одно место — `LyricsTimingState.wirelessDelay`.
  Автоматически подхватят строки, seek, подпись в шторке и ambient-градиент.
- **Добавить ручную правку таймингов:** это уже спроектировано — вызвать
  `ref.read(lyricsTimingProvider.notifier).setManualOffset(d)` (например, из
  шторки деталей или отдельной настройки). `manualOffset` складывается с задержкой
  вывода и течёт по обеим веткам из §3.3. Нужно решить только хранение (сейчас
  не сохраняется) и привязку к треку.
- **Добавить источник текста:** метод в `LyricsService._resolve`, вернуть
  `LyricsHit`, не забыть про `provider` (он попадает в кэш). Если меняется формат
  кэша — поднять `_version` и проверить правила инвалидации в `_readDisk`.
- **Добавить настройку:** скопировать паттерн из `appearance_provider.dart`
  (ключ БД + `StateNotifier` + `seeded` + `reload()`), подключить в
  `_LyricsSection` и в `backup_page.dart`.
- **Править парсер:** `Lyrics.parse`, регулярки `_stamp/_wordStamp/_offsetTag/
  _metadata`, сохранить инварианты сортировки, `_dropEdgeBlanks` и round-trip
  `toText()`.
- **Править внешний вид строк:** `_LyricsLineView` / `_LyricsLinePainter` в
  `player_lyrics_panel.dart`; сохранить цвета строго из палитры (см. п. 5).
- **Править свечение фона:** `LoudnessGlowDynamics` (форма отклика и сдвиг) и
  `player_loudness_gradient.dart` (выборка огибающей, окна onset, тикер).

## 7. Тестирование

```bash
flutter test test/core/lyrics
flutter test test/ui/player_lyrics_test.dart
flutter test test/ui/track_details_sheet_test.dart
flutter test test/core/audio/loudness_glow_dynamics_test.dart
flutter analyze --no-pub
```

Приёмы и подмены:

- `test/ui/player_lyrics_test.dart`: `_FakePlayer` (position/playing/seek),
  `_FixedLyricsRepository`, `_SequenceLyricsRepository`, `_PendingLyricsRepository`
  (позволяет завершить запрос вручную и проверить гонку смены трека).
- Для детерминированного типа вывода использовать
  `lyricsTimingProvider.overrideWith((ref) => LyricsTimingNotifier.seeded(state))`.
- Для тестов диска: временная `Directory` + `cacheDirectory: () async => dir` и
  `await service.cacheWriteDone`. HTTP мокится через `http_mock_adapter`.
- Активную строку удобно проверять через Semantics:
  `find.bySemanticsLabel(...)` + `flagsCollection.isSelected`.
- Часть тестов читает приватные поля paintera через `(painter as dynamic)` — это
  хрупко (при переименовании поля упадёт в рантайме), но исторически так.
- `ProviderScope.containerOf()` ищет провайдер среди **предков**, поэтому нужно
  передавать контекст потомка (например, `find.byType(MaterialApp)`), а не сам
  `ProviderScope`.
- `flutter analyze` сейчас даёт 3 старых `info` о deprecated `onReorder` в других
  файлах — это не регрессия модуля.

## 8. Состояние и отложенное

**Реализовано:** поиск и кэш, парсер с offset/word-тегами, synced/plain режимы,
анимации и авто-скролл, 4 настройки внешнего вида, строка `Output`, сдвиг +200 мс
для wireless в тексте и в градиенте, тесты.

**Сознательно отложено / не сделано:**
- UI ручной правки таймингов (есть только `setManualOffset` и поле в модели).
- Вынос fetch-состояния из виджета в Riverpod-нотифаер.
- Постоянный монтаж `PlayerLyricsField` при `f == 0`.
- Симметричная alpha-анимация активации строки (противоречит «цветам строго из
  палитры»).

**Зависимости:** новых пакетов не добавлялось. Используются `dio`, Riverpod,
`crypto`, `path`, а также уже бывший в проекте `audio_session` (до этого в Dart-коде
не использовался).
