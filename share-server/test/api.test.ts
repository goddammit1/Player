import { env } from "cloudflare:workers";
import { describe, expect, it } from "vitest";

import type { Env as WorkerEnv } from "../src/index";
import { MAX_DECOMPRESSED_BYTES } from "../src/limits";
import { SNAPSHOT_TTL_MS, SNAPSHOT_TTL_SECONDS } from "../src/storage";
import { BASE, PUBLIC_BASE, call, freshIp, gunzipText, gzipBytes, payload, track, upload, uploadWith } from "./helpers";

const kv = (env as unknown as WorkerEnv).PLAYLISTS;

describe("health", () => {
  it("responds ok", async () => {
    const res = await call("/health");
    expect(res.status).toBe(200);
    expect(await res.text()).toBe("ok");
  });
});

describe("POST /api/p + GET /api/p/:id", () => {
  it("round-trips a playlist", async () => {
    const res = await upload(payload());
    expect(res.status).toBe(201);
    const { id, url, expires_at } = await res.json<{
      id: string;
      url: string;
      expires_at: string;
    }>();
    expect(id).toMatch(/^[0-9A-Za-z]{10}$/);
    // The request origin (http://share.test) must never leak into the link.
    expect(url).toBe(`${PUBLIC_BASE}/p/${id}`);

    const remaining = Date.parse(expires_at) - Date.now();
    expect(remaining).toBeGreaterThan(SNAPSHOT_TTL_MS - 60_000);
    expect(remaining).toBeLessThanOrEqual(SNAPSHOT_TTL_MS);

    const got = await call(`/api/p/${id}`);
    expect(got.status).toBe(200);
    expect(got.headers.get("content-type")).toBe("application/gzip");
    const cacheControl = got.headers.get("cache-control") ?? "";
    expect(cacheControl).toContain("immutable");
    const maxAge = Number(/max-age=(\d+)/.exec(cacheControl)?.[1]);
    expect(maxAge).toBeGreaterThan(SNAPSHOT_TTL_SECONDS - 60);
    expect(maxAge).toBeLessThanOrEqual(SNAPSHOT_TTL_SECONDS);
    expect(JSON.parse(await gunzipText(await got.arrayBuffer()))).toEqual(payload());
  });

  it("returns the same id and expiry for the same playlist, regardless of key order", async () => {
    const a = await (await upload(payload())).json<{ id: string; expires_at: string }>();
    const reordered = {
      playlist: { tracks: [track(1), track(2)], name: "Road trip" },
      version: 1,
      format: "player_playlist_share",
    };
    const b = await (await upload(reordered)).json<{ id: string; expires_at: string }>();
    expect(b.id).toBe(a.id);
    expect(b.expires_at).toBe(a.expires_at);
  });

  it("renews the lifetime when the stored snapshot is close to expiry", async () => {
    const first = await (await upload(payload("renew"))).json<{ id: string; expires_at: string }>();
    const stored = await kv.getWithMetadata(`p:${first.id}`, "arrayBuffer");
    const meta = stored.metadata as { sha: string; createdAtMs: number };
    const almostDone = Date.now() - (SNAPSHOT_TTL_MS - 5 * 24 * 60 * 60 * 1000);
    await kv.put(`p:${first.id}`, stored.value!, {
      metadata: { sha: meta.sha, createdAtMs: almostDone },
      expirationTtl: 5 * 24 * 60 * 60,
    });

    const again = await (await upload(payload("renew"))).json<{ id: string; expires_at: string }>();
    expect(again.id).toBe(first.id);
    expect(Date.parse(again.expires_at)).toBeGreaterThan(Date.now() + SNAPSHOT_TTL_MS - 60_000);
    expect(again.expires_at).not.toBe(first.expires_at);
  });

  it("uses a short HTTP cache for a snapshot without lifetime metadata", async () => {
    const { id } = await (await upload(payload("legacy"))).json<{ id: string }>();
    const stored = await kv.getWithMetadata(`p:${id}`, "arrayBuffer");
    const meta = stored.metadata as { sha: string };
    // Запись до введения срока жизни: только sha, без TTL и createdAtMs.
    await kv.put(`p:${id}`, stored.value!, { metadata: { sha: meta.sha } });

    const got = await call(`/api/p/${id}`);
    expect(got.status).toBe(200);
    expect(got.headers.get("cache-control")).toBe("public, max-age=60, immutable");
  });

  it("bounds the HTTP cache to the remaining lifetime", async () => {
    const { id } = await (await upload(payload("cache-edge"))).json<{ id: string }>();
    const stored = await kv.getWithMetadata(`p:${id}`, "arrayBuffer");
    const meta = stored.metadata as { sha: string; createdAtMs: number };
    const almostDone = Date.now() - (SNAPSHOT_TTL_MS - 65_000);
    await kv.put(`p:${id}`, stored.value!, {
      metadata: { sha: meta.sha, createdAtMs: almostDone },
      expirationTtl: 65,
    });

    const api = await call(`/api/p/${id}`);
    const apiMaxAge = Number(/max-age=(\d+)/.exec(api.headers.get("cache-control") ?? "")?.[1]);
    expect(apiMaxAge).toBeGreaterThanOrEqual(63);
    expect(apiMaxAge).toBeLessThanOrEqual(65);
    expect(api.headers.get("cache-control")).toContain("immutable");
    const page = await call(`/p/${id}`);
    const pageMaxAge = Number(/max-age=(\d+)/.exec(page.headers.get("cache-control") ?? "")?.[1]);
    expect(pageMaxAge).toBeGreaterThanOrEqual(63);
    expect(pageMaxAge).toBeLessThanOrEqual(65);
  });

  it("does not cache a snapshot whose lifetime has already ended", async () => {
    const { id } = await (await upload(payload("cache-expired"))).json<{ id: string }>();
    const stored = await kv.getWithMetadata(`p:${id}`, "arrayBuffer");
    const meta = stored.metadata as { sha: string; createdAtMs: number };
    const expired = Date.now() - SNAPSHOT_TTL_MS - 60_000;
    await kv.put(`p:${id}`, stored.value!, {
      metadata: { sha: meta.sha, createdAtMs: expired },
      expirationTtl: 60,
    });

    const api = await call(`/api/p/${id}`);
    expect(api.status).toBe(200);
    expect(api.headers.get("cache-control")).toBe("no-store");
    const page = await call(`/p/${id}`);
    expect(page.status).toBe(200);
    expect(page.headers.get("cache-control")).toBe("no-store");
  });

  it("serves playlist API from the edge cache after the first request", async () => {
    const name = `cache-hit-${Date.now()}-${Math.random()}`;
    const { id } = await (await upload(payload(name))).json<{ id: string }>();

    const first = await call(`/api/p/${id}`);
    expect(first.status).toBe(200);
    expect(first.headers.get("x-share-cache")).toBe("MISS");
    await first.arrayBuffer();

    const second = await call(`/api/p/${id}`);
    expect(second.status).toBe(200);
    expect(second.headers.get("x-share-cache")).toBe("HIT");
    expect(second.headers.get("cache-control")).toContain("immutable");
  });

  it("does not cache 404 responses", async () => {
    const api = await call("/api/p/AAAAAAAAAA");
    expect(api.status).toBe(404);
    expect(api.headers.get("cache-control")).toBe("no-store");
    const page = await call("/p/AAAAAAAAAA");
    expect(page.status).toBe(404);
    expect(page.headers.get("cache-control")).toBe("no-store");
  });

  it("gives different playlists different ids", async () => {
    const a = await (await upload(payload("A"))).json<{ id: string }>();
    const b = await (await upload(payload("B"))).json<{ id: string }>();
    expect(a.id).not.toBe(b.id);
  });

  it("strips unknown fields, nulls and local artwork paths", async () => {
    const res = await upload(
      payload("x", [
        {
          ...track(1),
          artwork_url: "C:\\covers\\1.jpg",
          quality_label: null,
          secret: "nope",
          extra: { streamUrl: "https://m.example/1.mp3", n: 1, ok: true, none: null },
        },
      ]),
    );
    const { id } = await res.json<{ id: string }>();
    const stored = JSON.parse(await gunzipText(await (await call(`/api/p/${id}`)).arrayBuffer()));
    const t = stored.playlist.tracks[0];
    expect(t.secret).toBeUndefined();
    expect(t.artwork_url).toBeUndefined();
    expect("quality_label" in t).toBe(false);
    expect(t.extra).toEqual({ streamUrl: "https://m.example/1.mp3", n: 1, ok: true, none: null });
  });

  it("keeps nested extra (Soulseek alternates, SoundCloud transcodings)", async () => {
    const extra = {
      peerUsername: "alice",
      alternates: [{ peerUsername: "bob", remoteFilename: "a\\b.flac", sizeBytes: 123 }],
      transcodings: [{ url: "https://api.example/t/1", format: { protocol: "progressive" } }],
    };
    const { id } = await (await upload(payload("n", [track(1, { extra })]))).json<{ id: string }>();
    const stored = JSON.parse(await gunzipText(await (await call(`/api/p/${id}`)).arrayBuffer()));
    expect(stored.playlist.tracks[0].extra).toEqual(extra);
  });

  it("strips temporary track authorization from public extra", async () => {
    const extra = {
      transcodings: [{ url: "https://api.example/t/1", format: { protocol: "progressive" } }],
      trackAuthorization: "secret-token",
    };
    const { id } = await (await upload(payload("n", [track(1, { extra })]))).json<{ id: string }>();
    const stored = JSON.parse(await gunzipText(await (await call(`/api/p/${id}`)).arrayBuffer()));
    expect(stored.playlist.tracks[0].extra).toEqual({
      transcodings: extra.transcodings,
    });
    expect(stored.playlist.tracks[0].extra.trackAuthorization).toBeUndefined();
  });

  it("sanitizes a snapshot stored before the allowlist", async () => {
    const id = "OldAuthSna";
    const oldPayload = {
      format: "player_playlist_share",
      version: 1,
      playlist: {
        name: "Old snapshot",
        tracks: [
          {
            id: "t1",
            source_id: "soundcloud",
            title: "X",
            artist: "Y",
            extra: {
              transcodings: [{ url: "https://api.example/t/1" }],
              trackAuthorization: "secret-token",
            },
          },
        ],
      },
    };
    await kv.put(`p:${id}`, await gzipBytes(JSON.stringify(oldPayload)), {
      metadata: { sha: "old", createdAtMs: Date.now() - 1_000 },
    });

    const got = await call(`/api/p/${id}`);
    expect(got.status).toBe(200);
    const stored = JSON.parse(await gunzipText(await got.arrayBuffer()));
    expect(stored.playlist.tracks[0].extra).toEqual({
      transcodings: [{ url: "https://api.example/t/1" }],
    });
    expect(stored.playlist.tracks[0].extra.trackAuthorization).toBeUndefined();
  });

  it.each([
    ["wrong format", { ...payload(), format: "player_playlists_backup" }],
    ["unsupported version", { ...payload(), version: 2 }],
    ["empty name", payload("   ")],
    ["empty playlist", payload("x", [])],
    ["track without id", payload("x", [{ ...track(1), id: "" }])],
    ["too deeply nested extra", payload("x", [track(1, { extra: { a: [[[{ b: 1 }]]] } })])],
    ["oversized extra", payload("x", [track(1, { extra: { a: Array.from({ length: 30 }, () => Array(30).fill(1)) } })])],
    ["extra that is not an object", payload("x", [track(1, { extra: [1] })])],
    ["negative duration", payload("x", [track(1, { duration_ms: -5 })])],
  ])("rejects %s with 400", async (_, body) => {
    const res = await upload(body);
    expect(res.status).toBe(400);
    expect((await res.json<{ error: string }>()).error).toBeTruthy();
  });

  it("rejects invalid JSON with 400", async () => {
    expect((await upload("{not json")).status).toBe(400);
  });

  it("rejects a body that is not gzip with 415", async () => {
    const res = await call("/api/p", {
      method: "POST",
      headers: { "cf-connecting-ip": freshIp() },
      body: JSON.stringify(payload()),
    });
    expect(res.status).toBe(415);
  });

  it("stops a zip bomb with 413", async () => {
    // ~20 МБ пробелов сжимаются в десятки КБ.
    const bomb = await gzipBytes(" ".repeat(MAX_DECOMPRESSED_BYTES + 1));
    expect(bomb.length).toBeLessThan(200_000);
    const res = await call("/api/p", {
      method: "POST",
      headers: { "cf-connecting-ip": freshIp() },
      body: bomb,
    });
    expect(res.status).toBe(413);
  });

  it("rate-limits uploads per IP with 429", async () => {
    const ip = freshIp();
    const statuses: number[] = [];
    for (let i = 0; i < 21; i++) statuses.push((await upload(payload(`p${i}`), ip)).status);
    expect(statuses.slice(0, 20).every((s) => s === 201)).toBe(true);
    expect(statuses[20]).toBe(429);
    // Другой IP не затронут.
    expect((await upload(payload("other"))).status).toBe(201);
  });

  it("rate-limits uploads by the gateway client address, not the gateway IP", async () => {
    const gatewayHeaders = {
      "cf-connecting-ip": "192.0.2.10",
      "x-gateway-token": "test-gateway-token",
    };
    const first = { ...gatewayHeaders, "x-real-remote-address": "203.0.113.7" };
    const statuses: number[] = [];
    for (let i = 0; i < 21; i++) {
      statuses.push((await uploadWith(payload(`gw${i}`), first)).status);
    }
    expect(statuses.slice(0, 20).every((s) => s === 201)).toBe(true);
    expect(statuses[20]).toBe(429);

    // Тот же выход шлюза, но другой клиент: лимит не должен быть общим.
    const second = { ...gatewayHeaders, "x-real-remote-address": "203.0.113.8" };
    expect((await uploadWith(payload("gw-other"), second)).status).toBe(201);

    // Без секрета заголовок шлюза игнорируется: ключ — CF-Connecting-IP.
    const spoofed = {
      "cf-connecting-ip": "192.0.2.11",
      "x-gateway-token": "wrong",
      "x-real-remote-address": "203.0.113.7",
    };
    expect((await uploadWith(payload("spoofed"), spoofed)).status).toBe(201);
  });

  it("charges the client once per content, even when the first reaching attempt is a retry", async () => {
    const ip = freshIp();
    const gateway = {
      "cf-connecting-ip": "192.0.2.20",
      "x-gateway-token": "test-gateway-token",
      "x-real-remote-address": ip,
    };
    const uploadId = (n: number) => n.toString(16).padStart(32, "0");

    for (let i = 0; i < 20; i++) {
      expect(
        (await uploadWith(payload(`proxy-first-${i}`), { ...gateway, "x-upload-id": uploadId(i) }))
          .status,
      ).toBe(201);
    }
    // The next unique content from the same client is limited.
    expect(
      (await uploadWith(payload("proxy-first-limit"), { ...gateway, "x-upload-id": uploadId(20) }))
        .status,
    ).toBe(429);

    // A retry of an already charged content only spends the global budget.
    expect(
      (await uploadWith(payload("proxy-retry"), { ...gateway, "x-upload-id": uploadId(0) })).status,
    ).toBe(201);

    // A retry-looking request with a NEW content id has no marker: the client
    // limiter must run, so it stays limited.
    expect(
      (await uploadWith(payload("proxy-new-after-limit"), {
        ...gateway,
        "x-upload-id": uploadId(21),
        "x-upload-attempt": "2",
      })).status,
    ).toBe(429);

    // Without the gateway secret the content id is ignored and the client
    // stays limited.
    expect(
      (await uploadWith(payload("proxy-retry-spoofed"), {
        "cf-connecting-ip": ip,
        "x-upload-id": uploadId(0),
        "x-upload-attempt": "2",
      })).status,
    ).toBe(429);
  });

  it("charges two separate publications even when the gzip bytes are identical", async () => {
    const ip = freshIp();
    const gateway = {
      "cf-connecting-ip": "192.0.2.30",
      "x-gateway-token": "test-gateway-token",
      "x-real-remote-address": ip,
    };
    const uploadId = (n: number) => n.toString(16).padStart(32, "0");
    for (let i = 0; i < 18; i++) {
      expect(
        (await uploadWith(payload(`same-first-${i}`), { ...gateway, "x-upload-id": uploadId(i) }))
          .status,
      ).toBe(201);
    }
    const same = payload("same-bytes");
    expect(
      (await uploadWith(same, { ...gateway, "x-upload-id": uploadId(100) })).status,
    ).toBe(201);
    expect(
      (await uploadWith(same, { ...gateway, "x-upload-id": uploadId(101) })).status,
    ).toBe(201);
    // 20 publications consumed; the next unique content is limited.
    expect(
      (await uploadWith(payload("same-after"), { ...gateway, "x-upload-id": uploadId(102) }))
        .status,
    ).toBe(429);
  });

  it("charges a client once when two parallel retries share one publication id", async () => {
    const ip = freshIp();
    const gateway = {
      "cf-connecting-ip": "192.0.2.31",
      "x-gateway-token": "test-gateway-token",
      "x-real-remote-address": ip,
    };
    const uploadId = (n: number) => n.toString(16).padStart(32, "0");
    for (let i = 0; i < 19; i++) {
      expect(
        (await uploadWith(payload(`parallel-first-${i}`), { ...gateway, "x-upload-id": uploadId(i) }))
          .status,
      ).toBe(201);
    }
    const same = payload("parallel-bytes");
    const headers = { ...gateway, "x-upload-id": uploadId(100) };
    const [a, b] = await Promise.all([uploadWith(same, headers), uploadWith(same, headers)]);
    expect(a.status).toBe(201);
    expect(b.status).toBe(201);
    // The pair consumed one client slot (20 total); a new publication is limited.
    expect(
      (await uploadWith(payload("parallel-after"), { ...gateway, "x-upload-id": uploadId(101) }))
        .status,
    ).toBe(429);
  });

  it("replays a denied admission when the first 429 response is lost", async () => {
    const ip = freshIp();
    const gateway = {
      "cf-connecting-ip": "192.0.2.32",
      "x-gateway-token": "test-gateway-token",
      "x-real-remote-address": ip,
    };
    const uploadId = (n: number) => n.toString(16).padStart(32, "0");
    for (let i = 0; i < 20; i++) {
      expect(
        (await uploadWith(payload(`denied-first-${i}`), { ...gateway, "x-upload-id": uploadId(i) }))
          .status,
      ).toBe(201);
    }

    const headers = { ...gateway, "x-upload-id": uploadId(100) };
    expect((await uploadWith(payload("denied-bytes"), headers)).status).toBe(429);
    // The proxy lost the 429 and repeats the same publication id.
    expect(
      (await uploadWith(payload("denied-bytes"), { ...headers, "x-upload-attempt": "2" })).status,
    ).toBe(429);
    // A new publication id is still subject to its own quota decision.
    expect(
      (await uploadWith(payload("denied-new"), { ...gateway, "x-upload-id": uploadId(101) }))
        .status,
    ).toBe(429);
  });

  it("returns one denied decision to parallel attempts of one publication", async () => {
    const ip = freshIp();
    const gateway = {
      "cf-connecting-ip": "192.0.2.33",
      "x-gateway-token": "test-gateway-token",
      "x-real-remote-address": ip,
    };
    const uploadId = (n: number) => n.toString(16).padStart(32, "0");
    for (let i = 0; i < 20; i++) {
      expect(
        (await uploadWith(payload(`parallel-denied-${i}`), {
          ...gateway,
          "x-upload-id": uploadId(i),
        })).status,
      ).toBe(201);
    }
    const headers = { ...gateway, "x-upload-id": uploadId(100) };
    const same = payload("parallel-denied-bytes");
    const [a, b] = await Promise.all([uploadWith(same, headers), uploadWith(same, headers)]);
    expect(a.status).toBe(429);
    expect(b.status).toBe(429);
  });

  it("returns 404 for unknown and malformed ids", async () => {
    expect((await call("/api/p/AAAAAAAAAA")).status).toBe(404);
    expect((await call("/api/p/..%2F..%2Fx")).status).toBe(404);
  });

  it("returns 405 for wrong methods", async () => {
    expect((await call("/api/p")).status).toBe(405);
    expect((await call("/api/p/AAAAAAAAAA", { method: "DELETE" })).status).toBe(405);
  });
});
