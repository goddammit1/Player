import { clientIp } from "./client-ip";
import { HttpError, errorJson, json } from "./http";
import { enforceRateLimits } from "./rate-limit";

/**
 * Пул токенов Genius на изолят Worker.
 *
 * KV/Durable Objects не нужны: состояние — это только наблюдения
 * `x-ratelimit-*` конкретного изолята. При исчерпании пула отдаём 429
 * с ближайшим известным временем сброса.
 */
export interface GeniusEnv {
  /** Список Client Access Token через запятую/перевод строки. */
  GENIUS_TOKENS?: string;
  GENIUS_LIMITER: RateLimit;
  /** Общий бюджет поиска, не зависящий от числа клиентских IP. */
  GENIUS_GLOBAL_LIMITER: RateLimit;
  /** Секрет Yandex API Gateway для доверия к X-Real-Remote-Address. */
  GATEWAY_TOKEN?: string;
}

const SEARCH_URL = "https://api.genius.com/search";
const CACHE_TTL_SECONDS = 604_800; // 7 дней
const CACHE_HOST = "https://genius-cache.internal";
const MAX_QUERY_LENGTH = 200;
const MAX_PER_PAGE = 10;
const DEFAULT_PER_PAGE = 10;
/**
 * Worker -> Genius. Клиент обложек ждёт Worker до 8 секунд, поэтому общий
 * бюджет попыток — 7 секунд: цепочка 429 → 200 из двух медленных ответов
 * (например, 3,2 + 3,2 с) успевает завершиться, а клиент получает ответ
 * раньше собственного таймаута. Один запрос к Genius ограничен 4 секундами.
 */
const UPSTREAM_TIMEOUT_MS = 4_000;
const TOTAL_UPSTREAM_BUDGET_MS = 7_000;
/** Неверный токен не стоит проверять чаще раза в час. */
const AUTH_COOLDOWN_MS = 60 * 60_000;
/** Если Genius не прислал reset, пробуем ключ снова через 15 минут. */
const DEFAULT_DEPLETED_MS = 15 * 60_000;
/**
 * Ниже этого остатка ключ не выбираем для новых запросов, пока есть ключ
 * с запасом. Если запасных нет — используем и его (не выбрасываем квоту).
 */
const LOW_WATER_MARK = 10;
/** Два ответа в одном окне квоты могут разойтись на секунды. */
const RESET_WINDOW_TOLERANCE_MS = 5_000;

interface TokenState {
  token: string;
  /** null — значение ещё не наблюдалось. */
  remaining: number | null;
  /** Момент, когда квота сбросится (по `x-ratelimit-reset`). */
  resetAtMs: number | null;
  /** До этого момента токен не выбираем (429/401/403). */
  cooldownUntilMs: number;
  /** Почему токен в паузе: неверная авторизация или исчерпана квота. */
  cooldownReason: "auth" | "quota" | null;
  lastUsedAt: number;
}

/** Состояние пула для тестов. */
export interface GeniusPoolState {
  token: string;
  remaining: number | null;
  resetAtMs: number | null;
  cooldownUntilMs: number;
  cooldownReason?: "auth" | "quota" | null;
}

let poolSource: string | null = null;
let poolSourceOverride: string | null = null;
let pool: TokenState[] = [];
let rotation = 0;

function newState(token: string): TokenState {
  return {
    token,
    remaining: null,
    resetAtMs: null,
    cooldownUntilMs: 0,
    cooldownReason: null,
    lastUsedAt: 0,
  };
}

/** Сбрасывает состояние пула между тестами. */
export function resetGeniusPoolForTesting(): void {
  poolSource = null;
  poolSourceOverride = null;
  pool = [];
  rotation = 0;
}

/** Подменяет пул на время теста. */
export function setGeniusPoolForTesting(states: GeniusPoolState[]): void {
  poolSourceOverride = states.map((state) => state.token).join(",");
  poolSource = poolSourceOverride;
  pool = states.map((state) => ({
    token: state.token,
    remaining: state.remaining,
    resetAtMs: state.resetAtMs,
    cooldownUntilMs: state.cooldownUntilMs,
    cooldownReason: state.cooldownReason ?? null,
    lastUsedAt: 0,
  }));
  rotation = 0;
}

/** Сдвигает все сроки в прошлое — проверка восстановления без ожидания. */
export function advanceGeniusPoolForTesting(ms: number): void {
  for (const state of pool) {
    state.cooldownUntilMs = Math.max(0, state.cooldownUntilMs - ms);
    if (state.resetAtMs !== null) state.resetAtMs -= ms;
  }
}

/** Текущее состояние пула для проверок политики. */
export function geniusPoolStateForTesting(): GeniusPoolState[] {
  return pool.map((state) => ({
    token: state.token,
    remaining: state.remaining,
    resetAtMs: state.resetAtMs,
    cooldownUntilMs: state.cooldownUntilMs,
    cooldownReason: state.cooldownReason,
  }));
}

function syncPool(source: string | undefined): TokenState[] {
  const raw = (poolSourceOverride ?? source)?.trim() ?? "";
  if (raw === poolSource) return pool;

  poolSource = raw;
  const tokens: string[] = [];
  const seen = new Set<string>();
  for (const piece of raw.split(/[\s,]+/)) {
    const token = piece.trim();
    if (token.length === 0 || seen.has(token)) continue;
    seen.add(token);
    tokens.push(token);
  }
  pool = tokens.map(newState);
  // Случайный старт размазывает одновременные запросы изолята по пулу.
  rotation = pool.length > 0 ? Math.floor(Math.random() * pool.length) : 0;
  return pool;
}

function isUsable(state: TokenState, now: number): boolean {
  if (state.cooldownUntilMs > now) return false;

  if (state.remaining !== null && state.remaining <= 0) {
    if (state.resetAtMs !== null && state.resetAtMs <= now) {
      state.remaining = null;
      state.resetAtMs = null;
      state.cooldownReason = null;
      return true;
    }
    return false;
  }
  return true;
}

function availableAtMs(state: TokenState, now: number): number {
  let at = state.cooldownUntilMs;
  if (state.remaining !== null && state.remaining <= 0) {
    at = Math.max(at, state.resetAtMs ?? now + DEFAULT_DEPLETED_MS);
  }
  return at;
}

function pickToken(now: number, exclude?: Set<string>): TokenState | null {
  // Сначала ищем ключ с запасом, затем — любой доступный.
  for (const requireHeadroom of [true, false]) {
    for (let offset = 0; offset < pool.length; offset++) {
      const index = (rotation + offset) % pool.length;
      const state = pool[index];
      if (exclude?.has(state.token)) continue;
      if (!isUsable(state, now)) continue;
      if (
        requireHeadroom &&
        state.remaining !== null &&
        state.remaining <= LOW_WATER_MARK
      ) {
        continue;
      }
      rotation = (index + 1) % pool.length;
      state.lastUsedAt = now;
      return state;
    }
  }
  return null;
}

function retryAfterSeconds(now: number): number {
  let soonest = Number.POSITIVE_INFINITY;
  for (const state of pool) {
    const at = availableAtMs(state, now);
    // Ключ, доступный прямо сейчас, важнее чужой паузы: следующий запрос
    // начнёт с него, и клиенту незачем ждать.
    if (at <= now) return 0;
    soonest = Math.min(soonest, at);
  }
  if (!Number.isFinite(soonest)) return 1;
  return Math.max(1, Math.ceil((soonest - now) / 1000));
}

/**
 * Есть ли в пуле ключ, который вернётся после исчерпания квоты. Такой ключ
 * делает отказ временным (429), даже если другой ключ уже неавторизован.
 */
function hasQuotaRecovery(): boolean {
  return pool.some(
    (state) =>
      state.cooldownReason === "quota" ||
      (state.remaining !== null && state.remaining <= 0),
  );
}

function headerInt(headers: Headers, name: string): number | null {
  const raw = headers.get(name);
  if (raw === null) return null;
  const value = Number.parseInt(raw, 10);
  return Number.isFinite(value) ? value : null;
}

function parseRetryAfter(raw: string | null, now: number): number | null {
  if (raw === null) return null;
  const seconds = Number.parseInt(raw, 10);
  if (Number.isFinite(seconds)) return Math.max(0, seconds);
  const date = Date.parse(raw);
  if (Number.isNaN(date)) return null;
  return Math.max(0, Math.ceil((date - now) / 1000));
}

function updateQuota(
  state: TokenState,
  remaining: number | null,
  nextResetAtMs: number | null,
): void {
  if (nextResetAtMs !== null) {
    if (state.resetAtMs === null) {
      state.resetAtMs = nextResetAtMs;
    } else if (nextResetAtMs > state.resetAtMs + RESET_WINDOW_TOLERANCE_MS) {
      // Более новое окно квоты: принимаем его целиком.
      state.resetAtMs = nextResetAtMs;
      if (remaining !== null) state.remaining = remaining;
      return;
    } else if (nextResetAtMs < state.resetAtMs - RESET_WINDOW_TOLERANCE_MS) {
      // Запоздавший ответ из старого окна: его квоту игнорируем.
      return;
    } else {
      // То же окно: ответы могли прийти не по порядку, оставляем минимум.
      state.resetAtMs = Math.min(state.resetAtMs, nextResetAtMs);
    }
  }

  if (remaining === null) return;
  if (state.remaining === null) {
    state.remaining = remaining;
  } else {
    state.remaining = Math.min(state.remaining, remaining);
  }
}

function observe(state: TokenState, response: Response, now: number): void {
  const remaining = headerInt(response.headers, "x-ratelimit-remaining");
  const resetSeconds = headerInt(response.headers, "x-ratelimit-reset");
  const nextResetAtMs =
    resetSeconds !== null ? now + resetSeconds * 1000 : null;

  // 401/403 — неверный токен, а не исчерпанная квота. Старые заголовки
  // квоты не должны держать его выключенным на 24 часа.
  if (response.status === 401 || response.status === 403) {
    state.remaining = null;
    state.resetAtMs = null;
    state.cooldownReason = "auth";
    state.cooldownUntilMs = Math.max(
      state.cooldownUntilMs,
      now + AUTH_COOLDOWN_MS,
    );
    return;
  }

  updateQuota(state, remaining, nextResetAtMs);

  if (response.status === 429) {
    const retry = parseRetryAfter(response.headers.get("retry-after"), now);
    // Reset из этого ответа важнее старого окна; если его нет, доверяем
    // только Retry-After и не держим ключ до чужого срока сброса.
    if (nextResetAtMs !== null) {
      if (
        state.resetAtMs === null ||
        nextResetAtMs >= state.resetAtMs - RESET_WINDOW_TOLERANCE_MS
      ) {
        state.resetAtMs = nextResetAtMs;
      }
      state.remaining = 0;
    } else {
      state.resetAtMs = null;
      state.remaining = null;
    }
    state.cooldownReason = "quota";
    state.cooldownUntilMs = Math.max(
      state.cooldownUntilMs,
      now + (retry ?? 60) * 1000,
    );
  }

  // Ключ с нулевым остатком без reset не должен «застрять» навсегда.
  if (
    state.remaining !== null &&
    state.remaining <= 0 &&
    state.resetAtMs === null
  ) {
    state.resetAtMs = now + DEFAULT_DEPLETED_MS;
  }

  if (
    response.status === 200 &&
    (state.remaining === null || state.remaining > 0)
  ) {
    state.cooldownReason = null;
  } else if (state.remaining !== null && state.remaining <= 0) {
    state.cooldownReason = "quota";
  }
}

function cacheKeyFor(query: string, perPage: number): Request {
  return new Request(
    `${CACHE_HOST}/search?q=${encodeURIComponent(query)}&per_page=${perPage}`,
    { method: "GET" },
  );
}

function withCacheStatus(response: Response, status: string): Response {
  const headers = new Headers(response.headers);
  headers.set("x-genius-cache", status);
  return new Response(response.body, { status: response.status, headers });
}

function parsePerPage(raw: string | null): number {
  if (raw === null || raw === "") return DEFAULT_PER_PAGE;
  if (!/^\d+$/.test(raw)) throw new HttpError(400, "per_page must be an integer");
  const value = Number.parseInt(raw, 10);
  if (value < 1 || value > MAX_PER_PAGE) {
    throw new HttpError(400, `per_page must be between 1 and ${MAX_PER_PAGE}`);
  }
  return value;
}

/** Проверяет форму ответа Genius до записи в кэш. */
function isGeniusResponse(value: unknown): boolean {
  if (typeof value !== "object" || value === null) return false;
  const response = (value as { response?: unknown }).response;
  if (typeof response !== "object" || response === null) return false;
  return Array.isArray((response as { hits?: unknown }).hits);
}

type BodyReadResult =
  | { ok: true; body: string }
  | { ok: false; timeout: boolean };

function isAbortLike(error: unknown): boolean {
  if (typeof error !== "object" || error === null) return false;
  const name = (error as { name?: unknown }).name;
  // DOMException из workerd не обязан быть экземпляром Error этого realm.
  return name === "TimeoutError" || name === "AbortError";
}

/**
 * Чтение тела после заголовков тоже может упереться в таймаут fetch.
 * Без перехвата такое исключение превращалось в `500 Internal error`.
 */
async function readUpstreamBody(response: Response): Promise<BodyReadResult> {
  try {
    return { ok: true, body: await response.text() };
  } catch (error) {
    return { ok: false, timeout: isAbortLike(error) };
  }
}

/**
 * GET /api/genius/search?q=...&per_page=10
 *
 * Ответ — исходный JSON Genius (`{response:{hits:[...]}}`), чтобы вся
 * логика матчинга осталась в Dart-клиенте.
 */
export async function handleGeniusSearch(
  request: Request,
  env: GeniusEnv,
  url: URL,
): Promise<Response> {
  if (request.method !== "GET") {
    return new Response(JSON.stringify({ error: "Method not allowed" }), {
      status: 405,
      headers: { allow: "GET", "content-type": "application/json; charset=utf-8" },
    });
  }

  await enforceRateLimits(
    env.GENIUS_LIMITER,
    env.GENIUS_GLOBAL_LIMITER,
    `genius:${clientIp(request, env)}`,
    "genius",
    "Too many Genius requests, try again in a minute",
  );

  const query = (url.searchParams.get("q") ?? "")
    .trim()
    .replace(/\s+/g, " ")
    // Genius ищет без учёта регистра; нижний регистр повышает попадания
    // в edge-кэш для запросов, отличающихся только регистром.
    .toLowerCase();
  if (query.length === 0) throw new HttpError(400, "q is required");
  if (query.length > MAX_QUERY_LENGTH) {
    throw new HttpError(400, `q must be at most ${MAX_QUERY_LENGTH} characters`);
  }
  const perPage = parsePerPage(url.searchParams.get("per_page"));

  if (syncPool(env.GENIUS_TOKENS).length === 0) {
    throw new HttpError(503, "Genius is not configured");
  }

  const cache = caches.default;
  const cacheKey = cacheKeyFor(query, perPage);
  try {
    const cached = await cache.match(cacheKey);
    if (cached) return withCacheStatus(cached, "HIT");
  } catch {
    // Кэш недоступен (локальный запуск/тесты) — работаем без него.
  }

  const target = new URL(SEARCH_URL);
  target.searchParams.set("q", query);
  target.searchParams.set("per_page", String(perPage));

  const budgetStart = Date.now();
  const tried = new Set<string>();
  let lastStatus = 0;
  let sawRateLimit = false;
  let sawAuthFailure = false;
  let noToken = false;
  let timedOut = false;

  // Неудачный или исчерпанный токен не должен съедать весь запрос:
  // пробуем следующий из пула в рамках того же вызова. Общий бюджет
  // ограничен, чтобы клиент получил ответ раньше своего таймаута.
  for (let attempt = 0; attempt < pool.length; attempt++) {
    const remainingBudget =
      TOTAL_UPSTREAM_BUDGET_MS - (Date.now() - budgetStart);
    if (remainingBudget <= 0) {
      timedOut = true;
      break;
    }

    const state = pickToken(Date.now(), tried);
    if (state === null) {
      noToken = true;
      break;
    }
    tried.add(state.token);

    let upstream: Response;
    try {
      upstream = await fetch(target.toString(), {
        headers: {
          authorization: `Bearer ${state.token}`,
          accept: "application/json",
        },
        signal: AbortSignal.timeout(
          Math.min(UPSTREAM_TIMEOUT_MS, remainingBudget),
        ),
      });
    } catch {
      return errorJson(504, "Genius request timed out");
    }

    const now = Date.now();
    observe(state, upstream, now);
    lastStatus = upstream.status;

    if (upstream.status === 401 || upstream.status === 403) {
      sawAuthFailure = true;
      continue;
    }
    if (upstream.status === 429) {
      sawRateLimit = true;
      continue;
    }
    if (!upstream.ok) return errorJson(502, "Genius upstream error");

    const read = await readUpstreamBody(upstream);
    if (!read.ok) {
      return read.timeout
        ? errorJson(504, "Genius request timed out")
        : errorJson(502, "Genius response could not be read");
    }
    const body = read.body;
    let parsed: unknown;
    try {
      parsed = JSON.parse(body);
    } catch {
      return errorJson(502, "Genius returned invalid JSON");
    }
    if (!isGeniusResponse(parsed)) {
      return errorJson(502, "Genius returned an unexpected response");
    }

    const cacheHeaders = {
      "content-type": "application/json; charset=utf-8",
      "cache-control": `public, s-maxage=${CACHE_TTL_SECONDS}`,
    };
    try {
      await cache.put(
        cacheKey,
        new Response(body, { status: 200, headers: cacheHeaders }),
      );
    } catch {
      // Ответ уже получен — ошибка кэша не должна ломать поиск.
    }

    // Диагностика расхода пула: те же значения, что Genius вернул
    // использованному токену. В кэш они не попадают — HIT их не отдаёт.
    const remaining = upstream.headers.get("x-ratelimit-remaining");
    const reset = upstream.headers.get("x-ratelimit-reset");
    const response = new Response(body, {
      status: 200,
      headers: {
        ...cacheHeaders,
        ...(remaining !== null ? { "x-genius-remaining": remaining } : {}),
        ...(reset !== null ? { "x-genius-reset": reset } : {}),
      },
    });
    return withCacheStatus(response, "MISS");
  }

  const now = Date.now();
  const quotaRecovery = hasQuotaRecovery();
  // 401/403 одного ключа не должен перекрывать временный отказ другого:
  // клиенту важнее момент, когда рабочий ключ снова вернётся в пул.
  if (sawRateLimit || ((sawAuthFailure || noToken) && quotaRecovery)) {
    return json(
      { error: "Genius quota exhausted" },
      429,
      { "retry-after": String(retryAfterSeconds(now)) },
    );
  }
  if (timedOut) {
    return errorJson(504, "Genius request timed out");
  }
  if (sawAuthFailure) {
    return errorJson(502, "Genius authorization failed");
  }
  if (noToken) {
    const reasons = new Set(
      pool
        .map((state) => state.cooldownReason)
        .filter(
          (reason): reason is "auth" | "quota" => reason !== null,
        ),
    );
    if (reasons.size > 0 && [...reasons].every((reason) => reason === "auth")) {
      return errorJson(502, "Genius authorization failed");
    }
    return json(
      { error: "Genius quota exhausted" },
      429,
      { "retry-after": String(retryAfterSeconds(now)) },
    );
  }

  return errorJson(502, `Genius upstream error (${lastStatus})`);
}
