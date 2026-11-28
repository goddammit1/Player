# План подготовки приложения к публичному распространению

> **Базовая версия:** `4.1.0+38` (`main`)
> **Платформы:** Android (основная), Windows (десктоп), iOS (сборка без подписи через Codemagic)
> **Цель:** перевести плеер из режима «для личного использования» в продукт, готовый к публичной раздаче сотням и тысячам пользователей без падения инфраструктуры, юридических конфликтов и тупиков в UX.

---

## 0. Каналы распространения и ограничения площадок

Из-за архитектуры источников (HTML-парсинг Muzmo, неофициальный `api-v2` SoundCloud, P2P-сеть Soulseek, неофициальный API Shazam, разрешение `REQUEST_INSTALL_PACKAGES` для самообновления) публикация в **Google Play** и **Apple App Store** невозможна по правилам контента и API.

Целевые каналы дистрибуции:
1. **GitHub Releases** — основной хостинг бинарников (Android APK, Windows Installer / `.zip`) и манифеста обновлений.
2. **Obtainium** — стандарт де-факто для автообновления open-source Android-приложений напрямую с GitHub Releases.
3. **Собственный лендинг / Telegram-канал** — витрина со скриншотами, прямыми ссылками и короткой инструкцией по установке.
4. **IzzyOnDroid (репозиторий F-Droid)** — принимает приложения с GitHub Releases (в основной F-Droid попасть сложнее из-за сборщика `.NET` AAR для `soulseek-wrapper`).

---

## 1. Сводная матрица задач по приоритетам

| ID | Приоритет | Блок | Задача | Ключевые файлы |
|---|:---:|---|---|---|
| **LEG-01** | **P0** | Лицензии | Открыть проект под GPL-3.0 (требование Soulseek.NET и Vibra) | `LICENSE`, `README.md`, `soulseek-wrapper/THIRD_PARTY_NOTICES.md` |
| **LEG-02** | **P0** | Лицензии | Экран лицензий и правовой дисклеймер в приложении | `lib/ui/pages/about_page.dart` |
| **ID-01** | **P0** | Брендинг | Уникальное имя, `applicationId`, схема deep-link и пути данных (до первого релиза) | `android/app/build.gradle.kts`, `AndroidManifest.xml`, `windows/runner/Runner.rc`, `lib/main.dart` |
| **INF-01** | **P0** | Инфраструктура | Вынести токены Genius из клиента на Cloudflare Worker (`share-server`): пул ключей (`N × 10 000 req/24h`) с ротацией по `x-ratelimit-*` + edge-кэш без добавления новых источников обложек | `share-server/src/index.ts`, `lib/sources/artwork_provider.dart`, `env.json.example` |
| **INF-02** | **P0** | Инфраструктура | Защитить `share-server` от исчерпания дневных квот Cloudflare KV и блокировок `*.workers.dev` | `share-server/src/limits.ts`, `share-server/src/storage.ts`, `share-server/wrangler.jsonc` |
| **INF-03** | **P1** | Инфраструктура | Перевести проверку обновлений с GitHub REST API (лимит 60 req/ч с IP) на статический `version.json` | `lib/core/update_service.dart` |
| **SRC-01** | **P0** | Источники | Автосоздание/подсказка аккаунта Soulseek в 1 тап («из коробки» для новичков) | `lib/ui/pages/soulseek_settings_page.dart`, `lib/core/soulseek_credentials.dart` |
| **SRC-02** | **P1** | Источники | Удалённый конфиг + ручная настройка зеркала Muzmo (на случай смены домена `rmr.muzmo.cc`) | `lib/sources/muzmo_source.dart`, `lib/ui/pages/settings_page.dart` |
| **SRC-03** | **P1** | Источники | Настройка HTTP/SOCKS5-прокси и индикация недоступности источника в регионе (SoundCloud) | `lib/sources/soundcloud_source.dart`, `lib/search/search.dart`, `lib/ui/pages/search_page.dart` |
| **DIAG-01**| **P0** | Диагностика | Кольцевой буфер логов сессии и кнопка «Share debug logs» для пользовательских баг-репортов | `lib/core/session_log_buffer.dart` *(новое)*, `lib/ui/pages/about_page.dart`, `lib/ui/widgets/app_dialogs.dart` |
| **DIAG-02**| **P2** | Диагностика | Опциональный сбор крэшей (Sentry / GlitchTip) с переключателем в настройках | `lib/main.dart`, `lib/ui/pages/settings_page.dart` |
| **UX-01** | **P1** | UX / Локализация | Локализация интерфейса (`ru` + `en`) через `flutter_localizations` | `pubspec.yaml`, `lib/l10n/`, `lib/ui/**` |
| **UX-02** | **P1** | UX / Онбординг | Короткий онбординг при первом запуске (источники, Soulseek lossless, плитка Shazam, бэкапы) | `lib/ui/pages/home_page.dart`, `lib/ui/widgets/` |
| **UX-03** | **P2** | Десктоп | Windows: один экземпляр приложения, сворачивание в трей, глобальные/локальные хоткеи | `windows/runner/`, `lib/ui/desktop/desktop_shell.dart` |
| **UX-04** | **P2** | Источники | Поддержка локальных аудиофайлов с устройства (MP3/FLAC/M4A) | `lib/sources/local_files_source.dart` *(новое)* |
| **DIST-01**| **P1** | Доставка | HTTPS Android App Links (`assetlinks.json` на своём домене) вместо только `playerapp://` | `android/app/src/main/AndroidManifest.xml`, `share-server/src/index.ts` |
| **DIST-02**| **P1** | Доставка | CI/CD (GitHub Actions): автосборка `--split-per-abi` APK, Windows-инсталлятора и SHA-256 | `.github/workflows/release.yml` *(новое)*, `tools/build_release.ps1`, `tools/build_windows.ps1` |
| **DIST-03**| **P1** | Доставка | Поддержка Obtainium и понятный гайд по обходу Google Play Protect / Windows SmartScreen | `README.md`, страница релиза |

---

## 2. Блок 1 — Лицензии, юридическая чистота и идентификация (P0)

### LEG-01. Соответствие GPL-3.0
**Проблема:**
- В `soulseek-wrapper/` используется `Soulseek.NET` под лицензией **GPLv3** (`soulseek-wrapper/LICENSE`, `soulseek-wrapper/THIRD_PARTY_NOTICES.md`).
- Нативный модуль распознавания музыки (`android/app/src/main/cpp/player_vibra.cpp`) линкует библиотеку **Vibra** под **GPL-3.0** (`CHANGELOG.md:91`).
- При этом в `README.md:246` указано: *«Проект для личного использования, лицензия на код не выдаётся»*. При публичном распространении скомпилированных APK и `.exe` это прямое нарушение GPLv3.

**Что сделать:**
1. Добавить корневой файл `LICENSE` с текстом GNU GPL v3.0.
2. Обновить раздел «Лицензия» в `README.md`: указать GPL-3.0 и перечислить сторонние GPL-компоненты (`Soulseek.NET`, `Vibra`).

### LEG-02. Экран лицензий и дисклеймер в `AboutPage`
**Проблема:**
В `lib/ui/pages/about_page.dart` сейчас только версия и кнопка «Check for updates».

**Что сделать:**
1. Зарегистрировать лицензии `Soulseek.NET` и `Vibra` через `LicenseRegistry.addLicense(...)` при старте (`lib/main.dart`).
2. В `AboutPage` добавить плитки:
   - **Open-source licenses** — открывает стилизованную страницу лицензий (или `showLicensePage`).
   - **Source code / GitHub** — ссылка на репозиторий.
   - **Disclaimer** — краткое уведомление о том, что приложение не хранит и не транслирует защищённый контент со своих серверов, а предоставляет интерфейс к открытым источникам и P2P-сети.

### ID-01. Уникальное имя и идентификаторы пакета
**Проблема:**
- `applicationId = "com.player.player"` (`android/app/build.gradle.kts:44`), имя приложения `Player` (`AndroidManifest.xml:21`), схема `playerapp://` (`AndroidManifest.xml:55`), каталог данных на Windows `%APPDATA%\com.player\player`.
- После первой публичной раздачи поменять `applicationId` на Android невозможно без того, чтобы обновление ставилось вторым приложением рядом со старым.

**Что сделать до первого публичного релиза:**
1. Выбрать финальное название приложения и домен пакета (например, `app.<brand>.player`).
2. Обновить `applicationId`, `namespace`, `android:label`, `Runner.rc` на Windows, заголовок окна и схему deep link.

---

## 3. Блок 2 — Секреты, API-лимиты и серверная инфраструктура (P0/P1)

### INF-01. Пул ключей Genius API и ротация на Cloudflare Worker (`share-server`)

#### Результаты исследования лимитов Genius API (проверено живыми замерами)
Официальная документация `docs.genius.com` лимиты не описывает, но `api.genius.com` (`Server: cloudflare`, `Via: 2.0 heroku-router`) отдаёт точные заголовки на каждый авторизованный запрос:

```http
x-ratelimit-limit: 10000
x-ratelimit-remaining: 9999
x-ratelimit-reset: 86400
Cache-Control: public, s-maxage=300
```

Установленные факты (проверены на двух разных токенах с одного IP):
1. **Квота — ровно 10 000 запросов за 24 часа на один токен.**
2. **Окно 24 часа (`86400` с) стартует с первого запроса конкретного токена** и отсчитывает секунды до полного сброса (`x-ratelimit-reset`).
3. **Лимит привязан к токену, а не к IP:** два токена при запросах с одного и того же IP имеют полностью независимые счётчики `x-ratelimit-remaining` и независимые таймеры `x-ratelimit-reset`. Это значит, что запросы к Genius с IP-адресов Cloudflare Worker с пулом из `N` токенов дают честные **`N × 10 000` запросов в сутки**.
4. **Что списывает квоту:** любой авторизованный запрос к валидному маршруту (`/search`, `/songs/:id`, даже `404` на несуществующий ID песни) уменьшает `remaining` на `1`. Неавторизованные запросы (`401`) и невалидные пути (`403` от WAF) квоту не списывают.
5. **Расход в плеере:** из-за перебора вариантов запроса в `_fetchGenius` (`buildGeniusQueryVariants` + кириллический fallback) поиск одной обложки тратит от **1 до 5 запросов** (в среднем 10 000 запросов ≈ 3 000–7 000 уникальных обложек).

#### Архитектура решения (Cloudflare Worker + клиент)
Новые источники обложек **не добавляются** (остаётся связка `Genius → iTunes`), а токены полностью убираются из клиентского APK/exe на `share-server` (на собственном домене):

1. **Эндпоинт `GET /api/genius/search?q=...&per_page=10` в `share-server`:**
   - Принимает `q` и `per_page`, валидирует длину `q` (≤ 200 символов) и при необходимости ограничивает частоту запросов по IP через Cloudflare Rate Limiting binding.
   - Вся логика матчинга треков (`ArtworkTitleUtils`, `versionHints`, `titleParts`, `_processGeniusHits`) остаётся без изменений в Dart-клиенте (`lib/sources/artwork_provider.dart`).

2. **Бесплатный Edge-кэш (`caches.default`) перед пулом токенов (0 записей в KV):**
   - Перед обращением к `api.genius.com` Worker проверяет стандартный Cloudflare Cache API (`caches.default`) по нормализованному ключу `q.trim().toLowerCase()`.
   - Успешный ответ (`200 OK`) кэшируется на edge с `Cache-Control: public, s-maxage=604800` (7 дней).
   - Cache API не расходует дневной лимит записей KV (1 000 writes/day) и отсекает все повторные запросы по популярным трекам между разными пользователями, умножая реальную ёмкость пула в несколько раз.

3. **Ротация пула токенов в Worker без KV и Durable Objects:**
   - Секрет `GENIUS_TOKENS` в Worker хранит список токенов через запятую/перевод строки (`wrangler secret put GENIUS_TOKENS`).
   - Поскольку сам `api.genius.com` в каждом ответе возвращает глобальные `x-ratelimit-remaining` и `x-ratelimit-reset` для использованного токена, синхронизировать счётчики между воркерами через KV не нужно:
     - каждый изолят Worker хранит в памяти массив состояний `{ token, remaining, resetAtMs, cooldownUntilMs }` и выбирает стартовый индекс случайно (`Math.floor(Math.random() * N)`), чтобы равномерно размазать нагрузку по всем токенам;
     - после каждого ответа от Genius изолят обновляет `remaining` и `resetAtMs` этого токена из заголовков `x-ratelimit-*`;
     - если у токена `remaining <= 10`, либо пришёл статус `429` / `401` / `403`, токен помечается в `cooldownUntilMs` (до `now + reset * 1000` при исчерпании лимита или на 1 час при `401`/`403`), а запрос **прозрачно повторяется со следующим токеном из пула** в рамках того же вызова.

4. **Изменения в клиенте (`lib/sources/artwork_provider.dart`):**
   - Если задан `SHARE_BASE_URL`, `_fetchGenius` ходит на `$shareBaseUrl/api/genius/search` (токен в клиенте не нужен).
   - Для локальной разработки и обратной совместимости: если задан локальный `--dart-define=GENIUS_TOKEN=...`, клиент может ходить напрямую в `https://api.genius.com/search`.
   - При статусе `429` (если пул на сервере всё же исчерпан) `_fetchGenius` сразу прекращает перебор остальных вариантов `variants` для текущего трека (как сейчас делает для `401`/`403` на строке 827), чтобы не тратить впустую попытки и сразу отдать управление фолбэку iTunes.

### INF-02. Защита `share-server` от исчерпания квот и блокировок
**Проблема:**
- На бесплатном плане Cloudflare Workers KV лимит записи — **1 000 `put`-операций в сутки** и **1 ГБ хранилища**.
- В `share-server/src/limits.ts:5-10` разрешены снимки до `2 МБ` сжатого JSON (`MAX_COMPRESSED_BYTES`) и до `20 000` треков (`MAX_TRACKS`), а в `share-server/src/storage.ts` записи кладутся в KV **без `expirationTtl`** (навсегда).
- Домен `*.workers.dev` (`README.md:170`) в РФ часто блокируется на ТСПУ — ссылки на плейлисты не открываются без VPN.

**Что сделать:**
1. Привязать к `share-server` собственный домен в Cloudflare и прописать его в `PUBLIC_BASE_URL` и `env.json` (`SHARE_BASE_URL`).
2. Ужесточить лимиты в `share-server/src/limits.ts` и `lib/core/share/playlist_share_codec.dart`:
   - `MAX_COMPRESSED_BYTES`: `256 * 1024` (256 КБ хватает на ~6 000 треков в gzip).
   - `MAX_DECOMPRESSED_BYTES`: `4 * 1024 * 1024`.
   - `MAX_TRACKS`: `3 000`.
3. В `share-server/src/storage.ts` при `env.PLAYLISTS.put(...)` передавать `expirationTtl: 60 * 60 * 24 * 180` (180 дней) либо продлевать TTL при чтении популярных ссылок.

### INF-03. Проверка обновлений без лимита GitHub REST API
**Проблема:**
- `UpdateService` (`lib/core/update_service.dart:67`) ходит напрямую в `https://api.github.com/repos/goddammit1/Player/releases`.
- Неавторизованный лимит GitHub API — 60 запросов в час с одного IP. За мобильным CGNAT или популярным VPN-сервером пользователи будут получать `403 Rate limit exceeded`.

**Что сделать:**
1. В CI при публикации релиза собирать статический `version.json` (или отдавать его через `share-server` с кэшем в 10 минут / через `github.com/.../releases/latest/download/version.json`, который раздаётся с CDN без лимита 60 req/ч).
2. Оставить прямой вызов GitHub API как запасной путь.

---

## 4. Блок 3 — Живучесть и доступность источников музыки (P0/P1)

### SRC-01. Вход в Soulseek «в 1 тап» для новых пользователей
**Проблема:**
- В `lib/ui/pages/soulseek_settings_page.dart` пользователь видит поля `Username` и `Password` и статус `Disconnected`.
- Обычный пользователь не знает, что на сервере Soulseek **нет отдельной регистрации**: любой свободный логин и пароль автоматически регистрируются при первом подключении. Из-за этого большинство пользователей даже не попробуют включить главный источник lossless-музыки.

**Что сделать:**
1. В секции `Account` (`lib/ui/pages/soulseek_settings_page.dart`), пока логин/пароль пусты, добавить понятную подпись:
   *«В Soulseek не нужно регистрироваться на сайте — придумайте любой свободный логин и пароль или сгенерируйте их автоматически»*.
2. Добавить кнопку **«Quick setup / Generate account»**: генерирует случайные `user_<8 hex>` и пароль из 16 символов, сохраняет через `SoulseekCredentials` и сразу вызывает подключение.

### SRC-02. Динамическое зеркало для Muzmo
**Проблема:**
- В `lib/sources/muzmo_source.dart` базовый адрес зеркала (`https://rmr.muzmo.cc`) зашитый в код.
- При блокировке или переезде зеркала источник перестанет работать у всех пользователей старых версий.

**Что сделать:**
1. Хранить `muzmo_base_url` в таблице `settings` с дефолтом `https://rmr.muzmo.cc`.
2. Добавить в настройки поле переопределения зеркала (с кнопкой сброса на дефолт).
3. Опционально: раз в сутки подтягивать актуальный адрес зеркала из удалённого `config.json` (вместе с проверкой обновлений).

### SRC-03. Прокси и понятный статус недоступности для SoundCloud
**Проблема:**
- В РФ и ряде сетей `api-v2.soundcloud.com` недоступен без VPN.
- В режиме поиска «Все» (`lib/search/search.dart:404`) таймаут или ошибка сети намеренно гасится (`catch (_) { list = const []; }`), чтобы не ломать общую выдачу. Но пользователь не понимает, почему SoundCloud ничего не возвращает.

**Что сделать:**
1. Добавить в настройки сети опциональный `HTTP / SOCKS5 proxy` для `Dio`-клиентов источников (`MuzmoSource`, `SoundCloudSource`, `ArtworkProvider`).
2. Если в поиске источник отвалился по таймауту/сети, показывать на его чипе фильтра ненавязчивую точку/иконку предупреждения (по аналогии с пунктирной обводкой неподключённого Soulseek в `lib/ui/pages/search/search_bar_widgets.dart`).

---

## 5. Блок 4 — Диагностика и обратная связь (P0/P2)

### DIAG-01. Встроенный экспорт логов сессии («Share debug logs»)
**Проблема:**
- У внешних пользователей нет `adb logcat`. Когда на конкретной прошивке (MIUI/HyperOS, OneUI) убивается foreground-сервис или не качается трек с пира, получить диагностику сейчас невозможно.
- При этом в проекте уже есть готовый UI-компонент для шаринга отчётов: `showAppReportDialog` / `_AppReportDialog` в `lib/ui/widgets/app_dialogs.dart:322-415`.

**Что сделать:**
1. Создать `lib/core/session_log_buffer.dart`:
   - Переопределить глобальный `debugPrint` в `lib/main.dart` так, чтобы каждое сообщение (с таймстампом) попадало в кольцевой буфер в памяти (например, последние 1 000 строк) и продолжало печататься в консоль.
   - Маскировать чувствительные данные (пароли, токены, полные пути пользователя на ПК).
   - Подмешивать в отчёт шапку: версия приложения, платформа, ОС, состояние источников, статус `SoulseekConnectionState`, лимиты кэша.
2. В `AboutPage` (`lib/ui/pages/about_page.dart`) добавить плитку **«Diagnostic logs»**, открывающую `showAppReportDialog` с кнопками `Copy` и `Share`.

### DIAG-02. Опциональный крэш-репортинг (P2)
**Что сделать:**
- Подключить `sentry_flutter` (или self-hosted GlitchTip) в `runZonedGuarded` и `FlutterError.onError` (`lib/main.dart:42,110`).
- Сделать тумблер в настройках (`Send anonymous crash reports`, по умолчанию выключен или спрашивается при первом запуске).

---

## 6. Блок 5 — UX, локализация, онбординг и десктоп (P1/P2)

### UX-01. Локализация интерфейса (`ru` + `en`)
**Проблема:**
Весь UI написан на английском (`Playlists`, `History`, `Settings`, `Queued at peer`), тогда как документация, чейнджлог и источник Muzmo ориентированы на русскоязычную аудиторию.

**Что сделать:**
1. Подключить `flutter_localizations` и `intl` (`arb`-файлы `app_en.arb`, `app_ru.arb`).
2. Добавить выбор языка в `AppearancePage` (`System` / `Русский` / `English`).

### UX-02. Онбординг при первом запуске
**Проблема:**
При чистой установке пользователь попадает на пустую сетку плейлистов и не знает про главные возможности плеера.

**Что сделать:**
Показать компактный welcome-блок или шторку из 3 шагов (один раз, флаг `onboarding_seen_v1` в `settings`):
1. **Поиск по всем площадкам** + включение **Soulseek (FLAC / Lossless)** в один тап (кнопка из `SRC-01`).
2. **Распознавание музыки (Android)** — подсказка, как вытянуть плитку «Recognize song» в шторку быстрых настроек.
3. **Офлайн-кэш и авто-восстановление из бэкапа**.

### UX-03. Доводка десктопной версии (Windows) (P2)
1. **Single-instance (один процесс):** при попытке запустить второй `player.exe` (или при открытии deep-link) фокусировать уже открытое окно и передавать ему аргументы.
2. **Горячие клавиши в `DesktopShell`:** `Space` (Play/Pause), `Ctrl+F` (фокус в поиск), `Ctrl+←/→` (перемотка/трек), `Ctrl+↑/↓` (громкость).
3. **Системный трей (опционально):** настройка «Сворачивать в трей при закрытии окна», чтобы музыка продолжала играть в фоне.

### UX-04. Воспроизведение локальных файлов с устройства (P2)
- В `AndroidManifest.xml:16-17` уже объявлены `READ_EXTERNAL_STORAGE` и `READ_MEDIA_AUDIO`.
- Добавить возможность импортировать папку или файлы с устройства в плейлист (через отдельный `LocalFilesSource` с `sourceId = 'local'`).

---

## 7. Блок 6 — Сборка, доставка и обход защит ОС (P1)

### DIST-01. HTTPS Deep Links (Android App Links)
**Проблема:**
- Сейчас в `AndroidManifest.xml:51-56` зарегистрирована только кастомная схема `playerapp://p/<id>`. В Telegram, WhatsApp и большинстве мессенджеров ссылки `playerapp://...` не являются кликабельными.
- В комментарии `AndroidManifest.xml:50` уже отмечено: *«https-фильтр с autoVerify добавится вместе с доменом»*.

**Что сделать (после привязки домена в `INF-02`):**
1. На `share-server` добавить маршрут `GET /.well-known/assetlinks.json`, отдающий SHA-256 отпечаток релизного ключа подписи (`android/app/player-release.jks`).
2. В `AndroidManifest.xml` добавить `intent-filter` с `android:autoVerify="true"`, `android:scheme="https"`, `android:host="<домен>"` и `android:pathPrefix="/p/"`.

### DIST-02. Автоматизация релизов в GitHub Actions и инсталлятор Windows
**Проблема:**
- Релизы Android и Windows сейчас собираются вручную локальными скриптами `tools/build_release.ps1` и `tools/build_windows.ps1`.
- APK собирается одним универсальным файлом со всеми ABI; на Windows раздаётся `.zip` без ярлыков в меню «Пуск» и деинсталлятора.

**Что сделать:**
1. Настроить `.github/workflows/release.yml` по пушу тега `v*`:
   - Прогон `flutter analyze` и `flutter test`.
   - Сборка Android APK: универсальный `app-release.apk` (для совместимости с текущим `UpdateService`) + компактный `app-arm64-v8a-release.apk` (`--split-per-abi`).
   - Сборка Windows: `player-windows-x64.zip` (для встроенного апдейтера `WindowsUpdateInstaller`) + опциональный установщик Inno Setup (`Player-Setup-x64.exe`).
   - Публикация `SHA256SUMS.txt` и `version.json` в GitHub Release.

### DIST-03. Obtainium и инструкция по Play Protect / SmartScreen
**Проблема:**
- Самоподписанный APK с разрешениями `REQUEST_INSTALL_PACKAGES` и `RECORD_AUDIO` вызывает у Google Play Protect предупреждение «Неизвестное приложение / Высокий риск».
- Неподписанный `player.exe` на Windows вызывает окно SmartScreen («Система Windows защитила ваш компьютер»).

**Что сделать:**
1. Добавить в `README.md` и на страницу релиза раздел **«Установка»**:
   - Кнопка / JSON-конфиг для **Obtainium** (автоматическое отслеживание релизов с GitHub).
   - 2-шаговая памятка со скриншотом для Google Play Protect (*«Подробнее → Всё равно установить»*) и Windows SmartScreen (*«Подробнее → Выполнить в любом случае»*).
   - Публикация SHA-256 отпечатка сертификата подписи APK, чтобы пользователи могли убедиться в подлинности сборки.

---

## 8. Рекомендуемый порядок реализации (Roadmap)

### Этап 1 — Обязательный минимум перед первой публичной ссылкой (P0)
1. **LEG-01 + LEG-02:** Файл `LICENSE` (GPL-3.0), экран лицензий и дисклеймер в `AboutPage`.
2. **DIAG-01:** Кольцевой буфер логов и кнопка «Diagnostic logs» в `AboutPage` (чтобы первые же тестеры могли прислать лог любой ошибки).
3. **SRC-01:** Кнопка автосоздания аккаунта Soulseek в 1 тап и подсказка в `SoulseekSettingsPage`.
4. **INF-01 + INF-02:** Вынос пула токенов Genius с ротацией и edge-кэшем на Cloudflare Worker (`share-server`), ужатие лимитов KV, добавление TTL на ссылки плейлистов и привязка собственного домена.
5. **ID-01:** Финализация названия приложения и `applicationId` (если планируется переименование из `Player` / `com.player.player`).

### Этап 2 — Удобство и стабильность для широкой аудитории (P1)
6. **DIST-01:** Включение HTTPS App Links (`/.well-known/assetlinks.json`) на домене `share-server`.
7. **SRC-02 + SRC-03:** Настройка зеркала Muzmo и прокси/индикатора доступности для SoundCloud.
8. **UX-01 + UX-02:** Локализация интерфейса (`ru`/`en`) и стартовый онбординг.
9. **INF-03 + DIST-02 + DIST-03:** Статический манифест обновлений, автосборка релизов в GitHub Actions, конфиг Obtainium.

### Этап 3 — Полировка и расширение возможностей (P2)
10. **UX-03:** Хоткеи, single-instance и системный трей на Windows.
11. **UX-04:** Источник для локальных аудиофайлов на устройстве.
12. **DIAG-02:** Опциональная телеметрия крэшей (Sentry / GlitchTip).
