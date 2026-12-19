# Player

Музыкальный плеер на Flutter: поиск и стриминг треков с нескольких площадок,
плейлисты, история и офлайн-кэш. Интерфейс доступен на русском и английском языках.

Текущая версия: **4.3.0** (сборка 4041) · история изменений в [CHANGELOG.md](CHANGELOG.md).

[Установка](#установка) · [Сборка](#быстрый-старт) · [Сервер плейлистов](share-server/README.md) · [Открытые задачи](plans/open_tasks.md)

## Возможности

- Поиск по всем источникам сразу или по одному. Результаты приходят по мере
  готовности, медленный Soulseek выводится отдельной секцией.
- Плейлисты с ручной сортировкой, история прослушивания, история поиска.
- Импорт и экспорт плейлистов в JSON.
- Офлайн-кэш аудио с лимитом по размеру и кэширование плейлиста целиком.
- Обложки: от источника, через Genius API или iTunes, плюс свои обложки.
- Динамическая цветовая схема по обложке, светлая и тёмная темы.
- Редактор мобильного плеера с перестановкой зон и выбором их оформления.
- Фоновое воспроизведение и управление с экрана блокировки на мобильных.
- Тексты песен в плеере: онлайн-поиск через LRCLIB, lrcmux и Genius (только
  несинхронизированные тексты), синхронная подсветка строк, интерлюдии, кэш
  и отображение без сети. Строки-теги структуры (`[Chorus]`, `[Припев]`)
  удаляются при загрузке.
- Редактор текстов и ручная синхронизация строк с воспроизведением.
- Публичные ссылки на плейлисты и их импорт через Android App Links.
- Распознавание музыки с микрофона на Android.
- Очередь, таймер сна, детали трека (битрейт, источник, качество).
- Проверка обновлений через GitHub Releases (статический `version.json` с
  CDN, REST API — запасной путь), включая бета-релизы.

## Платформы

| Платформа | Статус | Особенности |
|-----------|--------|-------------|
| Android   | основная | `audio_service`, уведомления, Soulseek |
| Windows   | рабочая  | десктопный UI, Soulseek, `just_audio_windows` |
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
| Soulseek | при наличии нативного моста | P2P через нативную обёртку над Soulseek.NET, Android и Windows |
| YouTube | нет | отключён: `youtube_explode_dart` не проходит проверку PoToken |

YouTube остаётся зарегистрированным, чтобы старые треки в плейлистах не
ломали загрузку. Для поиска Soulseek нужна учётная запись. В настройках Soulseek
можно войти со своей парой логин/пароль или создать аккаунт кнопкой Generate account.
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
  // createPlaybackSource, prefetch, resolveBitrate, resolveArtwork, dispose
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

Начиная с 4.2.0 Android-пакет называется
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
`%APPDATA%\com.player\player` остаётся на месте. В версии 4.2.0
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

## Быстрый старт

Нужны Flutter 3.41.6 (версия в CI, Dart ≥ 3.11) и Android SDK. Для Windows-сборки ещё
Visual Studio 2022 с компонентами C++ и Windows SDK, а для моста Soulseek — .NET 9 SDK.

1. Скопировать `env.json.example` в `env.json` (файл в `.gitignore`) и указать
   адрес `share-server`:

   ```json
   { "SHARE_BASE_URL": "https://d5ddedalnmnbd6i38e3c.sk0vql13.apigw.yandexcloud.net" }
   ```

   Через Yandex API Gateway идут публикация и импорт плейлистов, а также
   поиск в Genius для обложек и текстов. При обрыве связи, таймауте или
   HTTP 5xx клиент один раз повторяет запрос напрямую к Cloudflare Worker.
   Ответы 4xx, `Retry-After` и явные ошибки настройки Worker отключают повтор.
   Ссылки на плейлисты сохраняют домен шлюза. Для своего сервера автоматической
   отправки данных в инфраструктуру Player нет.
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
soulseek-wrapper\build_aar.ps1                     # Release для ARM64, ARMv7 и x86_64
soulseek-wrapper\build_aar.ps1 -Abis arm64-v8a,x64 # с эмулятором x86_64
```

Kotlin-слой (плагин, foreground service, загрузки, кэш) находится в
`android/app/src/main/kotlin/com/player/player/Soulseek*.kt`, Dart-API в `lib/sources/soulseek_*.dart`.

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

## Релизы и CI

- **Android / Windows** — собираются в [GitHub Actions](.github/workflows/release.yml) по тегу `v*`. APK, Windows ZIP, `SHA256SUMS.txt` и `version.json` публикуются в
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
soulseek-wrapper/      .NET-обёртки Soulseek для Android и Windows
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

Исходный код каждой сборки доступен по тегу её версии.
