# Сервер ссылок на плейлисты

Команды ниже выполняются из корня репозитория.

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
Проверка релизного APK описана в [протоколе 4.2.0](../plans/evidence/dist01-4.2.0.txt).

Сервер — Cloudflare Worker + KV в [`share-server/`](.), нужен Node.js:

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
Worker. Спецификация — [`share-server/gateway.yaml`](gateway.yaml);
`PUBLIC_BASE_URL` и `SHARE_BASE_URL` указывают на шлюз. Прямой `workers.dev`
остаётся бэкендом и совместимым адресом для старых сборок, но в целевых сетях
РФ без VPN ненадёжен: на Beeline Wi‑Fi обрывает ответы около 24 КБ, а часть
запросов и крупные тела не проходит вовсе. С версии 4.3.0 клиент начинает
каждый запрос с боевого шлюза. При сетевом сбое или 5xx без `Retry-After`
и `X-Share-Error` он один раз обращается к Worker напрямую. Это касается
`POST /api/p`, `GET /api/p/{id}` и `GET /api/genius/search`. Ответы 4xx
(включая 429) не повторяются. Для других значений `SHARE_BASE_URL`
переключения нет. Публичная ссылка остаётся на домене шлюза.

При повторе POST клиент отправляет тот же gzip. Хранилище определяет ID
по содержимому, но прямой запрос проходит отдельную проверку квоты.
На доверенном маршруте через шлюз Worker не публикует ссылки на `workers.dev`:
явно заданный `workers.dev` даёт `503`, а прямые запросы старых или отдельных
установок сохраняют совместимость.

`POST /api/p` идёт через Cloud Function `player-share-upload`: она буферизует
gzip, делает до 8 попыток по 3 с к Worker и передаёт реальный IP клиента.
Остальные маршруты остаются на HTTP-интеграции шлюза. Это обходит потери
пакетов на участке Yandex Cloud → Cloudflare, из-за которых HTTP-интеграция
зависала на 30–49 с на телах 71–166 КБ. Исходник и описание —
[`share-server/upload-proxy/`](upload-proxy/); выкладка:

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
