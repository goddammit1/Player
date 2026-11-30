import { gunzip, gzip } from "./gzip";
import { canonicalJson, idCandidates, sha256, toHex } from "./id";
import type { SharePayload } from "./validate";

interface SnapshotMeta {
  sha: string;
  /** Начало текущего срока жизни записи, epoch ms. */
  createdAtMs?: number;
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
  if (createdAtMs === null) return 3600;
  const remaining = Math.floor((createdAtMs + SNAPSHOT_TTL_MS - now) / 1000);
  return Math.max(60, Math.min(SNAPSHOT_TTL_SECONDS, remaining));
}

async function putSnapshot(
  kv: KVNamespace,
  id: string,
  canonical: Uint8Array,
  sha: string,
  createdAtMs: number,
): Promise<void> {
  await kv.put(key(id), await gzip(canonical), {
    metadata: { sha, createdAtMs } satisfies SnapshotMeta,
    expirationTtl: SNAPSHOT_TTL_SECONDS,
  });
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
    const existing = await kv.getWithMetadata<SnapshotMeta>(key(id), "stream");
    if (existing.value === null) {
      const createdAtMs = Date.now();
      await putSnapshot(kv, id, canonical, sha, createdAtMs);
      return { id, createdAtMs, expiresAtMs: createdAtMs + SNAPSHOT_TTL_MS, written: true };
    }
    // Тело не нужно — только метаданные.
    await existing.value.cancel();
    if (existing.metadata?.sha !== sha) continue;

    const createdAtMs = existing.metadata.createdAtMs;
    if (typeof createdAtMs === "number" && Number.isFinite(createdAtMs)) {
      const expiresAtMs = createdAtMs + SNAPSHOT_TTL_MS;
      if (expiresAtMs - Date.now() > RENEW_BELOW_MS) {
        return { id, createdAtMs, expiresAtMs, written: false };
      }
    }
    // Новая запись, запись без срока или почти истёкшая — продлеваем.
    const renewedAtMs = Date.now();
    await putSnapshot(kv, id, canonical, sha, renewedAtMs);
    return { id, createdAtMs: renewedAtMs, expiresAtMs: renewedAtMs + SNAPSHOT_TTL_MS, written: true };
  }
  throw new Error("All id candidates collided");
}

/** Сжатый снимок как есть — для GET /api/p/:id. */
export async function loadSnapshotGzip(kv: KVNamespace, id: string): Promise<StoredSnapshot | null> {
  const stored = await kv.getWithMetadata<SnapshotMeta>(key(id), "arrayBuffer");
  if (stored.value === null) return null;
  const createdAtMs = stored.metadata?.createdAtMs;
  return {
    data: stored.value,
    createdAtMs:
      typeof createdAtMs === "number" && Number.isFinite(createdAtMs) ? createdAtMs : null,
  };
}

export async function loadSnapshot(kv: KVNamespace, id: string): Promise<SharePayload | null> {
  const stored = await loadSnapshotGzip(kv, id);
  if (stored === null) return null;
  return JSON.parse(new TextDecoder().decode(await gunzip(stored.data))) as SharePayload;
}
