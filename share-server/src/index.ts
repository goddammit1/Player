import { UploadAdmission } from "./admission";
import { ASSET_LINKS } from "./assetlinks";
import { publicBaseUrl } from "./base-url";
import { clientIp, isTrustedGateway } from "./client-ip";
import { GeniusEnv, handleGeniusSearch } from "./genius";
import { gunzip, gunzipLimited, gzip, readBodyLimited } from "./gzip";
import { HttpError, errorJson, json } from "./http";
import { ID_PATTERN, canonicalJson } from "./id";
import { MAX_COMPRESSED_BYTES, MAX_DECOMPRESSED_BYTES } from "./limits";
import { htmlResponse, renderNotFoundPage, renderPlaylistPage } from "./page";
import { enforceGlobalLimit, enforceRateLimits, tooMany } from "./rate-limit";
import { loadSnapshot, loadSnapshotGzip, saveSnapshot, snapshotCacheControl } from "./storage";
import { sanitizePayload, validatePayload, type SharePayload } from "./validate";

export { UploadAdmission };

export interface Env extends GeniusEnv {
  PLAYLISTS: KVNamespace;
  UPLOAD_LIMITER: RateLimit;
  /** Общий бюджет публикаций, не зависящий от числа клиентских IP. */
  UPLOAD_GLOBAL_LIMITER: RateLimit;
  /** Одно решение о допуске на IP + id публикации, общее для всех попыток. */
  UPLOAD_ADMISSION: DurableObjectNamespace<UploadAdmission>;
  /** Публичный адрес сервиса без `/` в конце; пусто — origin запроса. */
  PUBLIC_BASE_URL: string;
  DOWNLOAD_URL: string;
}

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    try {
      return await route(request, env);
    } catch (e) {
      if (e instanceof HttpError) return errorJson(e.status, e.message, e.headers);
      console.error(e);
      return errorJson(500, "Internal error");
    }
  },
} satisfies ExportedHandler<Env>;

async function route(request: Request, env: Env): Promise<Response> {
  const url = new URL(request.url);
  const path = url.pathname;

  if (path === "/.well-known/assetlinks.json") {
    if (request.method !== "GET" && request.method !== "HEAD") return methodNotAllowed("GET, HEAD");
    return assetLinksResponse(request.method === "HEAD");
  }

  if (path === "/health") return new Response("ok");

  if (path === "/api/genius/search") {
    return handleGeniusSearch(request, env, url);
  }

  if (path === "/api/p") {
    if (request.method !== "POST") return methodNotAllowed("POST");
    return createSnapshot(request, env, url);
  }

  const api = path.match(/^\/api\/p\/([^/]+)$/);
  if (api) {
    if (request.method !== "GET") return methodNotAllowed("GET");
    return getSnapshot(api[1], request, env);
  }

  const page = path.match(/^\/p\/([^/]+)$/);
  if (page) {
    if (request.method !== "GET" && request.method !== "HEAD") return methodNotAllowed("GET");
    return getPage(page[1], env, url);
  }

  return errorJson(404, "Not found");
}

async function createSnapshot(request: Request, env: Env, url: URL): Promise<Response> {
  const message = "Too many uploads, try again in a minute";
  const trusted = isTrustedGateway(request, env);
  const ip = clientIp(request, env);
  const publicationId = trusted ? uploadId(request) : null;
  if (publicationId !== null) {
    // The upload proxy creates one id per publication and reuses it for every
    // retry. The Durable Object makes one client-quota decision for that id
    // and replays it to every attempt, including a retry whose predecessor's
    // 429 was lost. A separate publication gets a new id and is decided anew.
    let admitted: boolean;
    try {
      admitted = await uploadAdmitted(env, ip, publicationId);
    } catch (e) {
      console.error("[share] upload admission failed", e);
      throw new HttpError(503, "Upload admission is temporarily unavailable", {
        "x-share-error": "admission-unavailable",
      });
    }
    if (!admitted) throw tooMany(message);
    // Every attempt, including a retry of an admitted publication, spends the
    // shared Worker budget.
    await enforceGlobalLimit(env.UPLOAD_GLOBAL_LIMITER, "uploads", message);
  } else {
    await enforceRateLimits(
      env.UPLOAD_LIMITER,
      env.UPLOAD_GLOBAL_LIMITER,
      ip,
      "uploads",
      message,
    );
  }

  const declared = Number(request.headers.get("content-length") ?? "0");
  if (declared > MAX_COMPRESSED_BYTES) throw new HttpError(413, "Playlist is too large");

  const body = await readBodyLimited(request, MAX_COMPRESSED_BYTES);

  const raw = await gunzipLimited(body, MAX_DECOMPRESSED_BYTES);
  let parsed: unknown;
  try {
    parsed = JSON.parse(new TextDecoder("utf-8", { fatal: true, ignoreBOM: false }).decode(raw));
  } catch {
    throw new HttpError(400, "Body is not valid JSON");
  }

  const saved = await saveSnapshot(env.PLAYLISTS, validatePayload(parsed));
  return json(
    {
      id: saved.id,
      url: `${baseUrl(env, url)}/p/${saved.id}`,
      expires_at: new Date(saved.expiresAtMs).toISOString(),
    },
    201,
  );
}

/** Per-publication id from the trusted upload proxy; direct clients cannot opt in. */
function uploadId(request: Request): string | null {
  const raw = request.headers.get("x-upload-id");
  return raw !== null && /^[0-9a-f]{32}$/.test(raw) ? raw : null;
}

/** One Durable Object per client IP + publication id owns that publication's decision. */
async function uploadAdmitted(env: Env, ip: string, publicationId: string): Promise<boolean> {
  const id = env.UPLOAD_ADMISSION.idFromName(`${ip}:${publicationId}`);
  return env.UPLOAD_ADMISSION.get(id).decide(ip);
}

/** Меняется при очистке старых снимков: прежние edge-записи перестают находиться. */
const SNAPSHOT_CACHE_VERSION = "2";
const SNAPSHOT_CACHE_NAME = "player-snapshots-v2";

async function snapshotCache(): Promise<Cache> {
  try {
    // Отдельное пространство кэша: старый Worker писал в caches.default,
    // поэтому очищенные снимки не могут пересечься с прежними записями.
    return await caches.open(SNAPSHOT_CACHE_NAME);
  } catch (e) {
    console.error("[share] named cache unavailable, falling back to default", e);
    return caches.default;
  }
}

function snapshotCacheKey(request: Request): Request {
  const url = new URL(request.url);
  url.searchParams.set("__snapshot", SNAPSHOT_CACHE_VERSION);
  return new Request(url.toString(), { method: "GET" });
}

async function getSnapshot(id: string, request: Request, env: Env): Promise<Response> {
  if (!ID_PATTERN.test(id)) {
    return errorJson(404, "Playlist not found", { "cache-control": "no-store" });
  }

  const cache = await snapshotCache();
  const cacheKey = snapshotCacheKey(request);
  const cached = await cache.match(cacheKey);
  if (cached) return withCacheStatus(cached, "HIT");

  const stored = await loadSnapshotGzip(env.PLAYLISTS, id);
  if (stored === null) {
    return errorJson(404, "Playlist not found", { "cache-control": "no-store" });
  }
  let body: ArrayBuffer | Uint8Array = stored.data;
  if (!stored.sanitized) {
    // Старый gzip мог сохранить временный токен источника. Новые записи
    // помечены sanitized, поэтому распаковка здесь нужна только для старых.
    const parsed = JSON.parse(
      new TextDecoder().decode(await gunzip(stored.data)),
    ) as SharePayload;
    body = await gzip(new TextEncoder().encode(canonicalJson(sanitizePayload(parsed))));
  }
  // Снимки неизменяемы, но ссылка живёт 180 дней: HTTP-кэш не должен
  // переживать запись в KV, иначе удалённый снимок ещё год отдаётся из кэша.
  const cacheControl = snapshotCacheControl(stored.createdAtMs, { immutable: true });
  const response = new Response(body, {
    headers: {
      "content-type": "application/gzip",
      "cache-control": cacheControl,
      "x-share-cache": "MISS",
    },
  });
  if (cacheControl !== "no-store") {
    try {
      // Повторные импорты одной ссылки не читают KV в том же дата-центре.
      await cache.put(cacheKey, response.clone());
    } catch (e) {
      console.error("[share] edge cache put failed", e);
    }
  }
  return response;
}

function withCacheStatus(response: Response, status: string): Response {
  const headers = new Headers(response.headers);
  headers.set("x-share-cache", status);
  return new Response(response.body, { status: response.status, headers });
}

async function getPage(id: string, env: Env, url: URL): Promise<Response> {
  const stored = ID_PATTERN.test(id) ? await loadSnapshot(env.PLAYLISTS, id) : null;
  if (stored === null) {
    return htmlResponse(renderNotFoundPage(env.DOWNLOAD_URL), 404, { cacheControl: "no-store" });
  }
  const pageUrl = `${baseUrl(env, url)}/p/${id}`;
  return htmlResponse(
    renderPlaylistPage(stored.payload, { id, pageUrl, downloadUrl: env.DOWNLOAD_URL }),
    200,
    {
      cacheControl: snapshotCacheControl(stored.createdAtMs, {
        capSeconds: 3600,
      }),
    },
  );
}

function baseUrl(env: Env, url: URL): string {
  return publicBaseUrl(env.PUBLIC_BASE_URL, url.origin);
}

function methodNotAllowed(allow: string): Response {
  return new Response(JSON.stringify({ error: "Method not allowed" }), {
    status: 405,
    headers: { allow, "content-type": "application/json; charset=utf-8" },
  });
}

/**
 * Digital Asset Links. Тело фиксированное, поэтому отвечаем без KV и кэша
 * приложения; edge-кэш может держать копию, но она обязана обновляться после
 * смены сертификата. Редиректов быть не должно — Android их отклоняет.
 */
function assetLinksResponse(head: boolean): Response {
  return new Response(head ? null : JSON.stringify(ASSET_LINKS), {
    headers: {
      "content-type": "application/json",
      "cache-control": "public, max-age=3600",
      "x-content-type-options": "nosniff",
    },
  });
}
