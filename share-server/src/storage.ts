import { HttpError } from "./http";
import { gunzip, gzip } from "./gzip";
import { canonicalJson, idCandidates, sha256, toHex } from "./id";
import { sanitizePayload, type SharePayload } from "./validate";

interface SnapshotMeta {
  sha: string;
  /** Начало текущего срока жизни записи, epoch ms. */
  createdAtMs?: number;
  /** true — в снимке нет временных полей источника. */
  sanitized?: boolean;
}

export interface SavedSnapshot {
  id: string;
  createdAtMs: number;
  expiresAtMs: number;
  /** false — существующая запись переиспользована без изменений. */
  written: boolean;
}

export interface StoredSnapshot {
  data: ArrayBuffer;
  /** null — запись создана до введения срока жизни. */
  createdAtMs: number | null;
  /** false — запись создана старым клиентом и требует очистки при выдаче. */
  sanitized: boolean;
}

const key = (id: string) => `p:${id}`;

/** Снимок живёт 180 дней — дальше KV сам удаляет запись. */
export const SNAPSHOT_TTL_SECONDS = 60 * 60 * 24 * 180;
export const SNAPSHOT_TTL_MS = SNAPSHOT_TTL_SECONDS * 1000;

/**
 * Повторная публикация того же снимка не создаёт новую запись, но если до
 * конца срока жизни осталось меньше 30 дней, срок продлевается: иначе
 * повторная отправка старой ссылки вернула бы ссылку, умирающую через день.
 */
export const RENEW_BELOW_MS = 30 * 24 * 60 * 60 * 1000;

/** cache-control для снимка по фактическому остатку его срока жизни. */
export function snapshotMaxAgeSeconds(createdAtMs: number | null, now = Date.now()): number {
  // Старым записям TTL не назначался: неизвестный срок кэшируем осторожно.
  if (createdAtMs === null) return 60;
  const remaining = Math.floor((createdAtMs + SNAPSHOT_TTL_MS - now) / 1000);
  return Math.max(0, Math.min(SNAPSHOT_TTL_SECONDS, remaining));
}

/**
 * `Cache-Control` для снимка: кэш не должен переживать запись в KV.
 * Для страницы дополнительно ограничиваем срок одним часом.
 */
export function snapshotCacheControl(
  createdAtMs: number | null,
  opts: { immutable?: boolean; capSeconds?: number } = {},
  now = Date.now(),
): string {
  const remaining = snapshotMaxAgeSeconds(createdAtMs, now);
  if (remaining <= 0) return "no-store";
  const maxAge = Math.min(remaining, opts.capSeconds ?? remaining);
  return `public, max-age=${maxAge}${opts.immutable ? ", immutable" : ""}`;
}

function isQuotaError(e: unknown): boolean {
  const text = String(e).toLowerCase();
  return (
    text.includes("429") ||
    text.includes("quota") ||
    text.includes("limit") ||
    text.includes("rate")
  );
}

function storageError(e: unknown): HttpError {
  const quota = isQuotaError(e);
  console.error(`[share] KV write failed (${quota ? "quota" : "unavailable"})`, e);
  return new HttpError(
    503,
    quota
      ? "Share storage quota is exhausted, try again later"
      : "Share storage is temporarily unavailable",
    {
      "retry-after": quota ? "3600" : "60",
      "x-share-error": quota ? "storage-quota" : "storage-unavailable",
    },
  );
}

function storageReadError(e: unknown): HttpError {
  const quota = isQuotaError(e);
  console.error(`[share] KV read failed (${quota ? "quota" : "unavailable"})`, e);
  return new HttpError(
    503,
    quota
      ? "Share storage read quota is exhausted, try again later"
      : "Share storage is temporarily unavailable",
    {
      "retry-after": quota ? "3600" : "60",
      "x-share-error": quota ? "storage-read-quota" : "storage-read",
    },
  );
}

async function putSnapshot(
  kv: KVNamespace,
  id: string,
  canonical: Uint8Array,
  sha: string,
  createdAtMs: number,
): Promise<void> {
  try {
    await kv.put(key(id), await gzip(canonical), {
      metadata: { sha, createdAtMs, sanitized: true } satisfies SnapshotMeta,
      expirationTtl: SNAPSHOT_TTL_SECONDS,
    });
  } catch (e) {
    throw storageError(e);
  }
}

/**
 * После неудачной записи проверяет, не записал ли тот же снимок параллельный
 * запрос. Повторная запись одного ключа ограничена, поэтому гонка двух POST
 * должна вернуть уже созданный id, а не ошибку.
 */
async function reuseConcurrentSnapshot(
  kv: KVNamespace,
  id: string,
  sha: string,
  minCreatedAtMs = 0,
): Promise<SavedSnapshot | null> {
  try {
    const existing = await kv.getWithMetadata<SnapshotMeta>(key(id), "stream");
    if (existing.value === null) return null;
    await existing.value.cancel();
    if (existing.metadata?.sha !== sha) return null;
    const createdAtMs = existing.metadata.createdAtMs;
    if (typeof createdAtMs !== "number" || !Number.isFinite(createdAtMs)) return null;
    // Для продления принимаем только запись, которую действительно обновили
    // после нашего PUT: та же метка времени — это не подтверждение продления.
    if (createdAtMs < minCreatedAtMs) return null;
    return {
      id,
      createdAtMs,
      expiresAtMs: createdAtMs + SNAPSHOT_TTL_MS,
      written: false,
    };
  } catch {
    return null;
  }
}

/**
 * Сохраняет снимок и возвращает его id и срок жизни. Тот же плейлист → тот же
 * id без повторной записи (KV бесплатно даёт лишь 1000 записей в день).
 */
export async function saveSnapshot(kv: KVNamespace, payload: SharePayload): Promise<SavedSnapshot> {
  const canonical = new TextEncoder().encode(canonicalJson(payload));
  const hash = await sha256(canonical);
  const sha = toHex(hash);

  for (const id of idCandidates(hash)) {
    let existing;
    try {
      existing = await kv.getWithMetadata<SnapshotMeta>(key(id), "stream");
    } catch (e) {
      throw storageReadError(e);
    }
    if (existing.value === null) {
      const createdAtMs = Date.now();
      try {
        await putSnapshot(kv, id, canonical, sha, createdAtMs);
      } catch (e) {
        const concurrent = await reuseConcurrentSnapshot(kv, id, sha);
        if (concurrent !== null) return concurrent;
        throw e;
      }
      return { id, createdAtMs, expiresAtMs: createdAtMs + SNAPSHOT_TTL_MS, written: true };
    }
    // Тело не нужно — только метаданные.
    await existing.value.cancel();
    if (existing.metadata?.sha !== sha) continue;

    const createdAtMs = existing.metadata.createdAtMs;
    const previous =
      typeof createdAtMs === "number" && Number.isFinite(createdAtMs) ? createdAtMs : 0;
    if (previous > 0) {
      const expiresAtMs = previous + SNAPSHOT_TTL_MS;
      if (expiresAtMs - Date.now() > RENEW_BELOW_MS) {
        return { id, createdAtMs: previous, expiresAtMs, written: false };
      }
    }
    // Новая запись, запись без срока или почти истёкшая — продлеваем.
    const renewedAtMs = Date.now();
    try {
      await putSnapshot(kv, id, canonical, sha, renewedAtMs);
    } catch (e) {
      // Принимаем только подтверждённо более свежую запись: если метка
      // времени не изменилась, продления не было, и 201 со старым сроком
      // вводил бы клиента в заблуждение.
      const concurrent = await reuseConcurrentSnapshot(kv, id, sha, previous + 1);
      if (concurrent !== null) return concurrent;
      throw e;
    }
    return { id, createdAtMs: renewedAtMs, expiresAtMs: renewedAtMs + SNAPSHOT_TTL_MS, written: true };
  }
  throw new Error("All id candidates collided");
}

/** Сжатый снимок как есть — для GET /api/p/:id. */
export async function loadSnapshotGzip(kv: KVNamespace, id: string): Promise<StoredSnapshot | null> {
  let stored;
  try {
    stored = await kv.getWithMetadata<SnapshotMeta>(key(id), "arrayBuffer");
  } catch (e) {
    throw storageReadError(e);
  }
  if (stored.value === null) return null;
  const createdAtMs = stored.metadata?.createdAtMs;
  return {
    data: stored.value,
    createdAtMs:
      typeof createdAtMs === "number" && Number.isFinite(createdAtMs) ? createdAtMs : null,
    sanitized: stored.metadata?.sanitized === true,
  };
}

export interface LoadedSnapshot {
  payload: SharePayload;
  createdAtMs: number | null;
}

export async function loadSnapshot(kv: KVNamespace, id: string): Promise<LoadedSnapshot | null> {
  const stored = await loadSnapshotGzip(kv, id);
  if (stored === null) return null;
  const parsed = JSON.parse(new TextDecoder().decode(await gunzip(stored.data))) as SharePayload;
  return {
    payload: stored.sanitized ? parsed : sanitizePayload(parsed),
    createdAtMs: stored.createdAtMs,
  };
}
