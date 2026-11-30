import { describe, expect, it } from "vitest";

import { readBodyLimited } from "../src/gzip";
import { canonicalJson, idCandidates, sha256, toHex } from "../src/id";
import { MAX_COMPRESSED_BYTES } from "../src/limits";
import {
  loadSnapshotGzip,
  saveSnapshot,
  snapshotCacheControl,
  snapshotMaxAgeSeconds,
  SNAPSHOT_TTL_MS,
} from "../src/storage";
import { sanitizePayload, validatePayload, type SharePayload } from "../src/validate";

const payload: SharePayload = validatePayload({
  format: "player_playlist_share",
  version: 1,
  playlist: {
    name: "Road trip",
    tracks: [
      {
        id: "t1",
        source_id: "youtube",
        title: "Song 1",
        artist: "Artist 1",
        duration_ms: 180_000,
      },
    ],
  },
});

describe("snapshot lifetime headers", () => {
  const now = 1_000_000_000_000;

  it("uses the remaining lifetime, including the last minute", () => {
    expect(snapshotMaxAgeSeconds(now - SNAPSHOT_TTL_MS + 65_000, now)).toBe(65);
    expect(snapshotCacheControl(now - SNAPSHOT_TTL_MS + 65_000, { immutable: true }, now)).toBe(
      "public, max-age=65, immutable",
    );
  });

  it("stops caching at and after the calculated expiry", () => {
    expect(snapshotMaxAgeSeconds(now - SNAPSHOT_TTL_MS, now)).toBe(0);
    expect(snapshotMaxAgeSeconds(now - SNAPSHOT_TTL_MS - 60_000, now)).toBe(0);
    expect(snapshotCacheControl(now - SNAPSHOT_TTL_MS, {}, now)).toBe("no-store");
  });

  it("keeps an unknown lifetime short and page cache capped at an hour", () => {
    expect(snapshotMaxAgeSeconds(null, now)).toBe(60);
    expect(snapshotCacheControl(null, {}, now)).toBe("public, max-age=60");
    expect(snapshotCacheControl(now, { capSeconds: 3600 }, now)).toBe(
      "public, max-age=3600",
    );
  });
});

describe("readBodyLimited", () => {
  it("stops a stream above the limit before reading it all", async () => {
    let pulls = 0;
    const stream = new ReadableStream<Uint8Array>({
      pull(controller) {
        pulls++;
        if (pulls > 100) {
          controller.close();
          return;
        }
        controller.enqueue(new Uint8Array(64 * 1024));
      },
    });
    const request = { body: stream } as unknown as Request;
    await expect(readBodyLimited(request, MAX_COMPRESSED_BYTES)).rejects.toMatchObject({
      status: 413,
    });
    expect(pulls).toBeLessThan(100);
  });

  it("accepts a body exactly at the limit", async () => {
    const bytes = new Uint8Array(MAX_COMPRESSED_BYTES);
    const request = { body: new Blob([bytes]).stream() } as unknown as Request;
    const read = await readBodyLimited(request, MAX_COMPRESSED_BYTES);
    expect(read.length).toBe(MAX_COMPRESSED_BYTES);
  });
});

describe("saveSnapshot storage failures", () => {
  const canonical = new TextEncoder().encode(canonicalJson(payload));

  async function sha(): Promise<string> {
    return toHex(await sha256(canonical));
  }

  it("maps quota exhaustion to 503 with Retry-After", async () => {
    const kv = {
      getWithMetadata: async () => ({ value: null, metadata: null }),
      put: async () => {
        throw new Error("KV PUT failed: 429 Too Many Requests");
      },
    } as unknown as KVNamespace;

    await expect(saveSnapshot(kv, payload)).rejects.toMatchObject({
      status: 503,
      message: expect.stringContaining("quota"),
      headers: {
        "retry-after": "3600",
        "x-share-error": "storage-quota",
      },
    });
  });

  it("maps a read failure during upload to 503 storage-read", async () => {
    const kv = {
      getWithMetadata: async () => {
        throw new Error("KV GET failed: 429 read quota exceeded");
      },
    } as unknown as KVNamespace;

    await expect(saveSnapshot(kv, payload)).rejects.toMatchObject({
      status: 503,
      headers: {
        "retry-after": "3600",
        "x-share-error": "storage-read-quota",
      },
    });
  });

  it("maps a read failure during download to 503 storage-read", async () => {
    const kv = {
      getWithMetadata: async () => {
        throw new Error("KV GET failed: 429 read quota exceeded");
      },
    } as unknown as KVNamespace;

    await expect(loadSnapshotGzip(kv, "AAAAAAAAAA")).rejects.toMatchObject({
      status: 503,
      headers: {
        "retry-after": "3600",
        "x-share-error": "storage-read-quota",
      },
    });
  });

  it("does not report a renewal when the stored timestamp did not change", async () => {
    const digest = await sha();
    const createdAtMs = Date.now() - (SNAPSHOT_TTL_MS - 90_000);
    const kv = {
      getWithMetadata: async () => ({
        value: new Blob([]).stream(),
        metadata: { sha: digest, createdAtMs, sanitized: true },
      }),
      put: async () => {
        throw new Error("KV PUT failed: 429 quota exceeded");
      },
    } as unknown as KVNamespace;

    await expect(saveSnapshot(kv, payload)).rejects.toMatchObject({
      status: 503,
      headers: {
        "retry-after": "3600",
        "x-share-error": "storage-quota",
      },
    });
  });

  it("accepts a concurrent renewal only when its timestamp is newer", async () => {
    const digest = await sha();
    const oldCreatedAt = Date.now() - (SNAPSHOT_TTL_MS - 90_000);
    const newCreatedAt = oldCreatedAt + 5_000;
    let reads = 0;
    const kv = {
      getWithMetadata: async () => {
        reads++;
        return {
          value: new Blob([]).stream(),
          metadata: {
            sha: digest,
            createdAtMs: reads === 1 ? oldCreatedAt : newCreatedAt,
            sanitized: true,
          },
        };
      },
      put: async () => {
        throw new Error("KV PUT failed: 429 per-key write limit");
      },
    } as unknown as KVNamespace;

    const saved = await saveSnapshot(kv, payload);
    expect(saved.written).toBe(false);
    expect(saved.createdAtMs).toBe(newCreatedAt);
  });

  it("maps other write failures to a short Retry-After", async () => {
    const kv = {
      getWithMetadata: async () => ({ value: null, metadata: null }),
      put: async () => {
        throw new Error("network down");
      },
    } as unknown as KVNamespace;

    await expect(saveSnapshot(kv, payload)).rejects.toMatchObject({
      status: 503,
      headers: {
        "retry-after": "60",
        "x-share-error": "storage-unavailable",
      },
    });
  });

  it("reuses a snapshot written concurrently by the same request", async () => {
    const digest = await sha();
    const createdAtMs = 123_456_789;
    let reads = 0;
    const kv = {
      getWithMetadata: async () => {
        reads++;
        if (reads === 1) return { value: null, metadata: null };
        return {
          value: new Blob([]).stream(),
          metadata: { sha: digest, createdAtMs },
        };
      },
      put: async () => {
        throw new Error("KV PUT failed: 429 per-key write limit");
      },
    } as unknown as KVNamespace;

    const saved = await saveSnapshot(kv, payload);
    expect(saved.written).toBe(false);
    expect(saved.id).toBe(idCandidates(await sha256(canonical))[0]);
    expect(saved.createdAtMs).toBe(createdAtMs);
  });
});

describe("saveSnapshot idempotency", () => {
  function memoryKv() {
    const store = new Map<
      string,
      { data: ArrayBuffer; metadata: Record<string, unknown> }
    >();
    let puts = 0;
    const kv = {
      async getWithMetadata(key: string) {
        const entry = store.get(key);
        if (!entry) return { value: null, metadata: null };
        return {
          value: new Blob([entry.data]).stream(),
          metadata: entry.metadata,
        };
      },
      async put(
        key: string,
        value: ArrayBuffer,
        options?: { metadata?: Record<string, unknown> },
      ) {
        puts++;
        store.set(key, { data: value, metadata: options?.metadata ?? {} });
      },
    } as unknown as KVNamespace;
    return { kv, puts: () => puts };
  }

  it("does not write a second snapshot when the same payload is retried", async () => {
    const { kv, puts } = memoryKv();
    const first = await saveSnapshot(kv, payload);
    expect(first.written).toBe(true);
    expect(puts()).toBe(1);

    // Simulates a proxy retry after the first response was lost: the body is
    // identical, so the canonical sha maps to the same id and KV is not written.
    const retry = await saveSnapshot(kv, payload);
    expect(retry.id).toBe(first.id);
    expect(retry.createdAtMs).toBe(first.createdAtMs);
    expect(retry.written).toBe(false);
    expect(puts()).toBe(1);
  });
});

describe("sanitizePayload", () => {
  it("removes temporary authorization keys recursively", () => {
    const dirty: SharePayload = {
      ...payload,
      playlist: {
        ...payload.playlist,
        tracks: [
          {
            ...payload.playlist.tracks[0],
            extra: {
              transcodings: [
                { url: "https://api.example/t/1", trackAuthorization: "secret" },
              ],
              track_authorization: "secret-too",
              keep: 1,
            },
          },
        ],
      },
    };

    const clean = sanitizePayload(dirty);
    expect(clean.playlist.tracks[0].extra).toEqual({
      transcodings: [{ url: "https://api.example/t/1" }],
      keep: 1,
    });
    // Исходный объект не мутируется.
    expect(dirty.playlist.tracks[0].extra?.track_authorization).toBe("secret-too");
    expect(
      (dirty.playlist.tracks[0].extra?.transcodings as Array<Record<string, unknown>>)[0]
        .trackAuthorization,
    ).toBe("secret");
  });
});
