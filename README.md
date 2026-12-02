# Player

Музыкальный плеер на Flutter: поиск и стриминг треков с нескольких площадок,
плейлисты, история и офлайн-кэш. Проект для личного использования.

Текущая версия: **3.1.0** · история изменений в [CHANGELOG.md](CHANGELOG.md).

## Возможности

- Поиск по всем источникам сразу или по одному. Результаты приходят по мере
  готовности, медленный Soulseek выводится отдельной секцией.
- Плейлисты с ручной сортировкой, история прослушивания, история поиска.
- Импорт и экспорт плейлистов в JSON.
- Офлайн-кэш аудио с лимитом по размеру и кэширование плейлиста целиком.
- Обложки: от источника, через Genius API или iTunes, плюс свои обложки.
- Динамическая цветовая схема по обложке, светлая и тёмная темы.
- Фоновое воспроизведение и управление с экрана блокировки на мобильных.
- Тексты песен в плеере: онлайн-поиск через LRCLIB, lrcmux и Genius (только
  несинхронизированные тексты), синхронная подсветка строк, интерлюдии, кэш
  и отображение без сети. Строки-теги структуры (`[Chorus]`, `[Припев]`)
  удаляются при загрузке.
- Очередь, таймер сна, детали трека (битрейт, источник, качество).
- Проверка обновлений через GitHub Releases (статический `version.json` с
  CDN, REST API — запасной путь), включая бета-релизы.

## Платформы

| Платформа | Статус | Особенности |
|-----------|--------|-------------|
| Android   | основная | `audio_service`, уведомления, Soulseek |
| Windows   | рабочая  | десктопный UI, `just_audio_windows` |
| iOS       | сборка без подписи | собирается в Codemagic, Soulseek недоступен |

Логика (источники, репозитории, плеер) общая. Различаются UI и реализация
плеера: на мобильных `PlayerService` (audio_service + just_audio), на
десктопе `DesktopPlayerService` (только just_audio). Выбор делает
`PlayerServiceFactory`.

## Источники

| Источник | Поиск | Как работает |
|----------|:-----:|--------------|
| Muzmo (`rmr.muzmo.cc`) | да | HTML-парсинг выдачи, прямой MP3 320 kbps |
| SoundCloud | да | публичный API `api-v2`, `client_id` берётся из JS-бандлов сайта |
| Soulseek | по флагу | P2P через нативную обёртку над Soulseek.NET, только Android |
| YouTube | нет | отключён: `youtube_explode_dart` не проходит проверку PoToken |

YouTube остаётся зарегистрированным, чтобы старые треки в плейлистах не
ломали загрузку. Soulseek включается в настройках и требует учётную запись
Soulseek; свободный аккаунт можно сгенерировать прямо на экране Soulseek.
Зеркало Muzmo переопределяется в Settings → Sources (ключ
`muzmo_base_url` в таблице `settings`), по умолчанию — `https://rmr.muzmo.cc`.
Если источник недоступен в сети, Settings → Network позволяет включить HTTP
или SOCKS5-прокси для Muzmo, SoundCloud и поиска обложек. Прокси применяется
сразу и после перезапуска, пароль хранится в системном keystore и не входит в
экспорт бэкапа. Отказ источника по таймауту или сети отмечается точкой на его
чипе фильтра в поиске.

Стрим-URL временные, поэтому в БД хранятся только метаданные трека, а
ссылка получается при воспроизведении.

### Добавление источника

Источник реализует `TrackSource` ([track_source.dart](lib/sources/track_source.dart))
и регистрируется в `SourceRegistry.registerDefaults()`
([source_registry.dart](lib/sources/source_registry.dart)):

```dart
abstract class TrackSource {
  String get id;
  String get displayName;
  Future<List<Track>> search(String query, {int limit = 20});
  Future<String> resolveStreamUrl(Track track);
  // createAudioSource, prefetch, resolveBitrate, resolveArtwork, dispose
  // имеют реализации по умолчанию
}
```

Для потоковой выдачи источник дополнительно реализует `ProgressiveSearchSource`.

## Обложки

Muzmo и Soulseek обложек не отдают, их ищет `ArtworkProvider`:

1. **Genius API** — основной поиск через `share-server` (токены Genius живут
   на Worker, в клиент не попадают).
2. **iTunes Search API** — запасной вариант без токена.

Тексты песен Genius тоже ищутся через Worker. Прямой доступ с клиентским
`GENIUS_TOKEN` оставлен только для разработки, когда `SHARE_BASE_URL` пуст.

Метки версий в скобках (`(Remix)`, `[Slowed + Reverb]`) уходят в запрос, чтобы
найти обложку именно этой версии. Результаты кэшируются в памяти и SQLite с
TTL 7 дней. Обложки ищутся лениво, когда плитка появляется на экране. Найденная
обложка применяется к треку сразу в плейлистах и в истории.

## Быстрый старт

Нужны Flutter (stable, Dart ≥ 3.11) и Android SDK. Для Windows-сборки ещё
Visual Studio Build Tools 2022 с Windows 10/11 SDK.

1. Скопировать `env.json.example` в `env.json` (файл в `.gitignore`) и указать
   адрес `share-server`:

   ```json
   { "SHARE_BASE_URL": "https://d5ddedalnmnbd6i38e3c.sk0vql13.apigw.yandexcloud.net" }
   ```

   Это боевой вход через Yandex API Gateway: он работает из РФ без VPN и
   отдаёт крупные снимки, которые прямой `workers.dev` обрывает. Через этот
   адрес работают ссылки на плейлисты, обложки и тексты Genius.
   Токены Genius хранятся в секрете Worker (`GENIUS_TOKENS`), в APK/exe они не
   вшиваются.

   Для разработки без Worker можно добавить `GENIUS_TOKEN` (Client Access
   Token со страницы <https://genius.com/api-clients>) — тогда клиент ходит в
   `api.genius.com` напрямую. В релизных скриптах это поле вырезается
   автоматически.

2. Установить зависимости:

   ```bash
   flutter pub get
   ```

3. Запустить или собрать через скрипты из `tools/`. Они сами передают
   `--dart-define-from-file=env.json`:

   | Команда | Что делает |
   |---------|------------|
   | `tools\run.ps1` | `flutter run`, аргументы пробрасываются (`-d windows` и т.п.) |
   | `tools\build_release.ps1 [--split-per-abi]` | release APK; нужен HTTPS `SHARE_BASE_URL`; `GENIUS_TOKEN` вырезается, `--dart-define*` запрещены; package id и подпись проверяются в каждом готовом APK; старые выходные APK удаляются перед сборкой |
   | `tools\build_store_apk.ps1 -SoulseekAar <path>` | unsigned APK для магазина в `build\store\player-store-unsigned.apk` без установщика и FileProvider; `SHARE_BASE_URL` из `env.json`, внешний AAR вместо закоммиченного, проверка assembly store/package/Mono; подпись не ставится и `app-release.apk` не остаётся |
   | `tools\install_release.ps1 [-AllowUninstall] [-Apk <path>]` | установка APK или выбранного ABI; package id и подпись проверяются до ADB, при конфликте удаление только по явному флагу |
   | `tools\test_release_guards.ps1` | положительные и отрицательные проверки package id, включая комментарии, регистр и debug APK |
   | `tools\build_windows.ps1 [-Zip]` | release-сборка `player.exe`, опционально zip; те же проверки, что у APK |
   | `tools\build_version_manifest.ps1 -Version <x.y.z>` | `build\version.json` для релиза (INF-03) |
   | `tools\backup_keystore.ps1` | резервная копия ключа подписи |

   Аудит лицензий зависимостей: `dart run tools/check_licenses.dart`.

   В VS Code конфигурации из `.vscode/launch.json` уже передают `env.json`.
   При ручном запуске флаг указывается явно:

   ```bash
   flutter run --dart-define-from-file=env.json
   ```

### Тесты

```bash
flutter test
```

## Soulseek-обёртка

Нативная часть Soulseek лежит в [`soulseek-wrapper/`](soulseek-wrapper): C#-проект
поверх Soulseek.NET, который собирается в `android/app/libs/soulseek-wrapper.aar`.
Готовый AAR лежит в репозитории, пересобирать его нужно только после изменений
в обёртке. Требуются .NET 9 SDK и workload `android`:

```powershell
soulseek-wrapper\build_aar.ps1                     # Release, arm64-v8a
soulseek-wrapper\build_aar.ps1 -Abis arm64-v8a,x64 # с эмулятором x86_64
```

Kotlin-слой (плагин, foreground service, загрузки, кэш) находится в
`android/app/src/main/kotlin/com/player/player/Soulseek*.kt`, Dart-API в `lib/sources/soulseek_*.dart`.

## Ссылки на плейлисты (share-server)

«Share link» в меню плейлиста загружает его снимок на собственный сервер и
возвращает короткую ссылку `<SHARE_BASE_URL>/p/<id>`. Ссылку открывают через
«Import from link» (меню «+» / карточка «new playlist»). В браузере `/p/<id>`
показывает страницу с треками и OG-превью для мессенджеров.

На Android 12+ та же https-ссылка открывает приложение напрямую: домен
публичного шлюза привязан к `io.github.goddammit1.player` и релизному
сертификату через `/.well-known/assetlinks.json` (Android App Links,
`android:autoVerify`). Схема `playerapp://p/<id>` остаётся запасной для старых
Android, браузеров и сборок, у которых домен ещё не проверен.

**Границы App Links.** Проверка домена работает только у release APK,
подписанного сертификатом `42:C1:…:EE:08`; debug-сборка использует другой
package id и ссылки не перехватывает. Нужен Android 12+; на Android 11
открывается страница с кнопкой «Open in Player». Если система спросит
«Открывать поддерживаемые ссылки», разрешите это для Player (настройка —
`Settings → Apps → Player → Open by default`). Встроенный браузер Telegram или
WhatsApp может оставить ссылку внутри себя; на странице остаётся
`playerapp://`. При двух установленных версиях Android покажет выбор
обработчика для `playerapp://`, а https-ссылки закреплены за новым пакетом.
Опубликованный `v4.1.0` предшествует App Links — их появление проверяется на
следующем публичном релизе.

Сервер — Cloudflare Worker + KV в [`share-server/`](share-server), нужен Node.js:

```bash
cd share-server
npm install
npm test
npx wrangler secret put GENIUS_TOKENS   # Client Access Tokens через запятую/перевод строки
npx wrangler secret put GATEWAY_TOKEN   # общий секрет с Yandex API Gateway
npm run dev    # http://0.0.0.0:8787, KV и кэш эмулируются локально
npx wrangler deploy   # выкладка в Cloudflare (нужен `npx wrangler login --device`)
```

> Сборки до INF-01 (включая `v4.1.0`) содержали клиентский `GENIUS_TOKEN`.
> Такой токен считается раскрытым: отзовите его в
> <https://genius.com/api-clients> и создайте новые для секрета
> `GENIUS_TOKENS`. Релизные скрипты больше не вшивают токен в APK/exe.

Genius проксируется через `GET /api/genius/search?q=...&per_page=10`:

- `q` — до 200 символов, пробелы нормализуются;
- ответ кэшируется на edge на 7 дней (`caches.default`), поэтому повторные
  запросы одного и того же поиска не расходуют квоту Genius;
- токены перебираются из пула `GENIUS_TOKENS` с учётом `x-ratelimit-*`;
  при исчерпании пула сервер отвечает `429` с `Retry-After`;
- `GENIUS_LIMITER` — 120 запросов в минуту на IP клиента. За Yandex API
  Gateway Worker берёт адрес из `X-Real-Remote-Address`, но только при
  совпадении `X-Gateway-Token` с секретом `GATEWAY_TOKEN`;
- `GENIUS_GLOBAL_LIMITER` — общий бюджет 1200 запросов в минуту на Worker,
  чтобы распределённый флуд не выжигал пул. Счётчики приблизительные и
  локальные для дата-центра Cloudflare.
- `UPLOAD_LIMITER` — 20 публикаций в минуту на IP клиента. Доверенный
  upload-прокси присылает `X-Upload-Id` (random 32-hex один раз на публикацию);
  Durable Object `UploadAdmission` хранит решение о допуске для `IP + id` две
  минуты и повторяет его всем попыткам, поэтому клиентская квота списывается
  один раз для параллельных повторов и по разу на каждую отдельную публикацию,
  даже с одинаковым gzip; потерянный `429` не превращается в повторный допуск.
  Повторы считаются только в общем бюджете `UPLOAD_GLOBAL_LIMITER` — 200
  запросов в минуту.

Квота Genius — 10 000/сутки на **API client**, а не на отдельный access token.
`GENIUS_TOKENS` может содержать токены разных клиентов; каждый добавляет
10 000/сутки. Боевой токен — от клиента `Player`; старый клиент `app`
изолирован, его раскрытый токен может выжечь только свою квоту. В интерфейсе
Genius нет удаления клиента или отзыва отдельных access tokens, поэтому
старый клиент удаляется через support; на стабильность обложек это уже не
влияет.

App Links: `/.well-known/assetlinks.json` отдают и Worker, и Yandex API
Gateway. Файл перечисляет `io.github.goddammit1.player` и SHA-256 релизного
сертификата; debug-сборка использует другой package id и сертификат, поэтому
ссылки проверяются только у release APK. При смене домена или сертификата
обновите `share-server/assetlinks.json` (его импортирует Worker), `android:host`
в `AndroidManifest.xml` и `PUBLIC_BASE_URL` — `tools/build_release.ps1`
откажется собирать релиз при расхождении.

`SHARE_BASE_URL` в `env.json`:

| Где запущено приложение | Адрес |
|---|---|
| Windows на той же машине | `http://localhost:8787` |
| Android-эмулятор | `http://10.0.2.2:8787` |
| Телефон в той же сети | `http://<LAN-IP компьютера>:8787` |
| Боевой вход (Yandex API Gateway) | `https://d5ddedalnmnbd6i38e3c.sk0vql13.apigw.yandexcloud.net` |
| Бэкенд напрямую (Cloudflare) | `https://player-share-server.player-share-server.workers.dev` |

Формат снимка — `player_playlist_share` v1 (`lib/core/share/playlist_share_codec.dart`
и `share-server/src/validate.ts`, держать в синхроне). Снимки неизменяемы:
тот же плейлист даёт ту же ссылку.

Лимиты `POST /api/p` — 256 КиБ gzip, 4 МиБ JSON после распаковки и 3 000
треков; клиент проверяет их до сетевого вызова. Снимок и ссылка живут 180
дней. Повторная публикация того же плейлиста возвращает прежний `id` и
`expires_at`, но если до конца срока осталось меньше 30 дней, сервер продлевает
запись. `GET /api/p/<id>` кэшируется только на остаток срока жизни.
Записи, созданные до появления TTL, мигрируются один раз:

```bash
cd share-server
CLOUDFLARE_API_TOKEN=... CLOUDFLARE_ACCOUNT_ID=... npm run backfill-ttl
CLOUDFLARE_API_TOKEN=... CLOUDFLARE_ACCOUNT_ID=... npm run sanitize-snapshots
```

`sanitize-snapshots` убирает из ранее сохранённых снимков временные поля
источника (SoundCloud `trackAuthorization`), сохраняя ID и срок жизни.
Снимки с остатком менее 60 с скрипт пропускает — их очищает сам Worker при
выдаче. После очистки повторная публикация того же содержимого может создать
новый ID; старые ссылки продолжают работать.

Боевой публичный вход для РФ — Yandex API Gateway
`https://d5ddedalnmnbd6i38e3c.sk0vql13.apigw.yandexcloud.net` перед текущим
Worker. Спецификация — [`share-server/gateway.yaml`](share-server/gateway.yaml);
`PUBLIC_BASE_URL` и `SHARE_BASE_URL` указывают на шлюз. Прямой `workers.dev`
остаётся бэкендом и совместимым адресом для старых сборок, но в целевых сетях
РФ без VPN ненадёжен: на Beeline Wi‑Fi обрывает ответы около 24 КБ, а часть
запросов и крупные тела не проходит вовсе. Боевой вход — только шлюз. На
доверенном маршруте через шлюз Worker не публикует ссылки на `workers.dev`:
явно заданный `workers.dev` даёт `503`, а прямые запросы старых или отдельных
установок сохраняют совместимость.

`POST /api/p` идёт через Cloud Function `player-share-upload`: она буферизует
gzip, делает до 8 попыток по 3 с к Worker и передаёт реальный IP клиента.
Остальные маршруты остаются на HTTP-интеграции шлюза. Это обходит потери
пакетов на участке Yandex Cloud → Cloudflare, из-за которых HTTP-интеграция
зависала на 30–49 с на телах 71–166 КБ. Исходник и описание —
[`share-server/upload-proxy/`](share-server/upload-proxy/); выкладка:

```powershell
$env:Path = "C:\Users\goddammit\yandex-cloud\bin;$env:Path"
cd share-server
.\scripts\deploy-upload-proxy.ps1
```

Скрипт создаёт функцию и service account, копирует `gateway_token` из
переменной шлюза в окружение функции и обновляет спецификацию с
`upload_function_id` и `upload_service_account_id`. Ручной
`yc serverless api-gateway update` без этих переменных оставит `/api/p` с
`unset` и сломает публикацию.

Шлюз передаёт реальный IP клиента в `X-Real-Remote-Address`. Чтобы клиенты за
одним выходом шлюза не делили лимиты, Worker доверяет этому заголовку только
при совпадении `X-Gateway-Token` с секретом `GATEWAY_TOKEN`:

```bash
cd share-server
npx wrangler secret put GATEWAY_TOKEN   # тот же секрет, что gateway_token
```

`gateway_token` хранится в переменной спецификации, а не в git. Если секрет
не задан с одной из сторон, Worker считает IP по `CF-Connecting-IP`, и
клиенты за шлюзом делят лимиты — это безопасный, но несправедливый режим.

## Подпись Android

Release APK подписывается постоянным ключом из `android/key.properties`.
Этот файл и keystore исключены из git.

```
android/app/player-release.jks
android/key.properties
```

```properties
storePassword=<пароль>
keyPassword=<пароль>
keyAlias=player
storeFile=app/player-release.jks
```

Создание ключа (один раз):

```bash
keytool -genkeypair -v -keystore android/app/player-release.jks -keyalg RSA -keysize 2048 -validity 10000 -alias player
```

Потеря ключа означает, что обновить уже установленное приложение не получится:
APK с другой подписью Android поверх не ставит. После создания ключа сделайте
копию через `tools\backup_keystore.ps1` (сохраняет в
`Documents\Player-Keystore-Backup\<дата>`).

## Установка

### Android

APK распространяется только через
[GitHub Releases](https://github.com/goddammit1/Player/releases).

1. **Obtainium (автообновления).** Установите
   [Obtainium](https://github.com/ImranR98/Obtainium), нажмите **Add App**
   и вставьте `https://github.com/goddammit1/Player`. Obtainium сам выберет
   `app-release.apk` из последнего релиза и будет ставить обновления.
2. **Вручную.** Скачайте `app-release.apk` со страницы релиза и откройте.
   Play Protect покажет «Неизвестное приложение» / «Высокий риск»:
   **Подробнее → Всё равно установить**. Если кнопки нет — разрешите
   установку из этого источника в настройках Android.

APK подписан постоянным сертификатом (CN=Player). Отпечаток SHA-256:

```
42:C1:33:E7:8E:8E:AF:F3:93:11:8B:63:9F:AA:9A:D9:90:0C:FD:E1:0C:72:AE:31:2D:14:09:C6:44:78:EE:08
```

Проверить подпись: `apksigner verify --print-certs app-release.apk`.

#### Переход с 4.1.0

Со следующего релиза Android-пакет называется
`io.github.goddammit1.player`. Прежний `com.player.player` занят приложением
Pllayer в Google Play: Android не разрешает две разные подписи под одним
`applicationId`, поэтому наша сборка не может обновиться поверх чужого
пакета. Новая версия ставится как отдельное приложение и не получает данные
старого автоматически.

**Сначала экспорт, потом установка.** Встроенный апдейтер 4.1.0 предложит
новый APK как обычное обновление. Если установить его до экспорта, на
устройстве окажутся два приложения с разными данными.

1. В старом приложении откройте **Settings → Backup → Export everything** и
   сохраните полный бэкап (`player_full_backup_*.json`) в файлы или облако.
2. Установите новый APK. Старую версию не удаляйте, пока не проверите
   импорт.
3. В новом приложении откройте **Settings → Backup → Import everything** и
   выберите сохранённый файл. Импорт замещает записи в текущей базе;
   плейлисты, история, изменённые метаданные и настройки восстанавливаются
   из бэкапа.

**Что бэкап не переносит.** JSON хранит пути к кастомным обложкам плейлистов
и треков, но не сами файлы из приватного каталога старого пакета. Офлайн-
аудио и пароль Soulseek в бэкап не входят. После импорта обложки нужно
добавить заново, офлайн-треки скачать повторно, а в Soulseek войти снова.
Проверьте перенос, только потом удаляйте старую установку.

Схема `playerapp://` и каталоги данных Windows не меняются:
`%APPDATA%\com.player\player` остаётся на месте. В следующей сборке
https-ссылки на домен шлюза открывают Player напрямую (Android App Links).
Пока установлены обе Android-версии, `playerapp://` может открыть старую по
умолчанию или показать выбор приложения; обе версии называются «Player»,
поэтому после импорта удалите старую, а также debug-сборку, если она осталась.
После этого https-ссылки однозначно открывают новую версию.

### Windows

1. Скачайте `player-windows-x64.zip` из последнего релиза и распакуйте в
   отдельную папку (не запускайте из архива — рядом должны лежать `data/`
   и `soulseek/`).
2. Запустите `player.exe`. SmartScreen: **Подробнее → Выполнить в любом
   случае**.
3. Обновления ставит встроенный апдейтер, скачивая новый zip.

`.exe` не подписан сертификатом Windows, поэтому SmartScreen и некоторые
антивирусы могут показать предупреждение. Если к релизу приложен
`SHA256SUMS.txt`, сверьте хеш файла перед запуском.

### iOS

Сборка из Codemagic не подписана. `Runner.app` можно установить через
AltStore/Sideloadly или собрать самостоятельно из исходников; Soulseek на
iOS недоступен.

## Релизы и CI

- **Android / Windows** — собираются локально, APK публикуется в
  [GitHub Releases](https://github.com/goddammit1/Player/releases).
  Приложение проверяет обновления по статическому
  `releases/latest/download/version.json` (CDN, без лимита REST API);
  при его недоступности — через GitHub API. Теги с суффиксом `-beta`
  считаются бета-версиями.
- **iOS** — [codemagic.yaml](codemagic.yaml), запускается пушем тега `ios-*`,
  собирает `Runner.app` без подписи. `SHARE_BASE_URL` задаётся в Codemagic:
  App settings → Environment variables → группа `player_credentials`.

## Структура

```
lib/
├── main.dart          инициализация и выбор корня (HomePage / DesktopShell)
├── core/              плеер, провайдеры Riverpod, кэш, обновления
│   ├── database/      SQLite: схема и DAO
│   ├── repositories/  плейлисты и история
│   ├── providers/     тема и цветовая схема
│   ├── platform/      десктопный плеер, фабрика, хаптика
│   ├── backup/        импорт и экспорт плейлистов
│   └── share/         короткие ссылки на плейлисты (клиент share-server)
├── models/            Track, Playlist
├── search/            контроллер поиска по источникам
├── sources/           источники, реестр, ArtworkProvider, Soulseek-канал
└── ui/
    ├── pages/         мобильные экраны
    ├── widgets/       общие виджеты и шторки
    └── desktop/       десктопная оболочка, панель плеера, очередь
test/                  тесты (зеркалят структуру lib/)
tools/                 скрипты запуска, сборки и установки
soulseek-wrapper/      .NET-обёртка Soulseek для Android
share-server/          Cloudflare Worker для ссылок на плейлисты
plans/                 планы и заметки по отдельным задачам
```

## Лицензия

Проект распространяется под **GNU General Public License v3.0**
([`LICENSE`](LICENSE)). Исходный код открыт; при распространении собранных
APK/`.exe` действуют условия GPL-3.0, включая предоставление исходников.

Сторонние GPL-компоненты:

| Компонент | Лицензия | Где используется |
|-----------|----------|------------------|
| **Soulseek.NET** (в т. ч. модификации SeekerAndroid) | GPL-3.0-only (+ Additional Terms §7) | `soulseek-wrapper/`, Android/Windows Soulseek |
| **Vibra** | GPL-3.0 | `android/app/src/main/cpp/vibra/`, распознавание музыки |

Подробности — в [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md) и
[`soulseek-wrapper/THIRD_PARTY_NOTICES.md`](soulseek-wrapper/THIRD_PARTY_NOTICES.md).
Android-сборка содержит модифицированный Soulseek.NET: действуют
Additional Terms §7, уведомление — в
[`soulseek-wrapper/NOTICE`](soulseek-wrapper/NOTICE), полный текст — в
[`soulseek-wrapper/LICENSE`](soulseek-wrapper/LICENSE); он же показан в
приложении (Soulseek → предупреждение и Settings → About → **Licenses** →
Soulseek.NET).
Проверка совместимости зависимостей с GPL-3.0:

```bash
dart run tools/check_licenses.dart
```

Исходники в приложении открываются по тегу текущей сборки
(`https://github.com/goddammit1/Player/tree/vX.Y.Z`). GPL-3.0 несовместима с
условиями Apple App Store, поэтому iOS-сборки распространяются неподписанными
вне магазина; для Android, GitHub Releases, Obtainium и F-Droid ограничений нет.
