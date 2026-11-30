import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

import {
  advanceGeniusPoolForTesting,
  geniusPoolStateForTesting,
  handleGeniusSearch,
  resetGeniusPoolForTesting,
  setGeniusPoolForTesting,
  type GeniusEnv,
} from "../src/genius";
import { call, freshIp } from "./helpers";

interface GeniusHit {
  result?: Record<string, unknown>;
}

const BODY: { response: { hits: GeniusHit[] } } = {
  response: {
    hits: [
      {
        result: {
          id: 1,
          title: "Song",
          primary_artist: { name: "Artist" },
          song_art_image_url: "https://images.genius.com/a.png",
        },
      },
    ],
  },
};

let unique = 0;
function uniqueQuery(prefix: string): string {
  unique++;
  return `${prefix} ${unique}`;
}

function search(query: string, ip = freshIp()): Promise<Response> {
  return call(`/api/genius/search?q=${encodeURIComponent(query)}`, {
    headers: { "cf-connecting-ip": ip },
  });
}

function okHeaders(overrides: Record<string, string> = {}): HeadersInit {
  return {
    "content-type": "application/json",
    "x-ratelimit-limit": "10000",
    "x-ratelimit-remaining": "9999",
    "x-ratelimit-reset": "86400",
    ...overrides,
  };
}

interface UpstreamCall {
  url: string;
  authorization: string | null;
}

/** Подменяет исходящий fetch Worker'а (входящий идёт через exports.default). */
function stubUpstream(
  handler: (call: UpstreamCall) => Response | Promise<Response>,
): UpstreamCall[] {
  const calls: UpstreamCall[] = [];
  vi.stubGlobal("fetch", async (input: RequestInfo | URL, init?: RequestInit) => {
    const headers = new Headers(init?.headers);
    const entry: UpstreamCall = {
      url: String(input),
      authorization: headers.get("authorization"),
    };
    calls.push(entry);
    return handler(entry);
  });
  return calls;
}

/**
 * Deterministic in-memory stand-in for the Miniflare Rate Limiting binding.
 * It records the key so the test can prove which client address was charged,
 * without depending on the system-clock minute window.
 */
function keyedLimiter(allowedCalls: number): RateLimit & { readonly counts: Map<string, number> } {
  const counts = new Map<string, number>();
  return {
    counts,
    limit: async ({ key }: { key: string }) => {
      const next = (counts.get(key) ?? 0) + 1;
      counts.set(key, next);
      return { success: next <= allowedCalls };
    },
  } as unknown as RateLimit & { readonly counts: Map<string, number> };
}

beforeEach(() => {
  resetGeniusPoolForTesting();
});

afterEach(() => {
  vi.unstubAllGlobals();
});

describe("GET /api/genius/search", () => {
  it("validates q, per_page and method", async () => {
    expect((await call("/api/genius/search")).status).toBe(400);
    expect((await search("   ")).status).toBe(400);

    const long = "a".repeat(201);
    expect((await search(long)).status).toBe(400);

    expect((await call("/api/genius/search?q=x&per_page=0")).status).toBe(400);
    expect((await call("/api/genius/search?q=x&per_page=11")).status).toBe(400);
    expect((await call("/api/genius/search?q=x&per_page=two")).status).toBe(400);

    const post = await call("/api/genius/search?q=x", { method: "POST" });
    expect(post.status).toBe(405);
    expect(post.headers.get("allow")).toBe("GET");
  });

  it("proxies Genius JSON, passes the pool token and caches the response", async () => {
    const calls = stubUpstream(
      () => new Response(JSON.stringify(BODY), { status: 200, headers: okHeaders() }),
    );
    const query = uniqueQuery("cache");

    const first = await search(query);
    expect(first.status).toBe(200);
    expect(first.headers.get("cache-control")).toContain("s-maxage=604800");
    expect(first.headers.get("x-genius-cache")).toBe("MISS");
    expect(await first.json()).toEqual(BODY);

    expect(calls).toHaveLength(1);
    expect(calls[0].url).toContain("api.genius.com/search");
    expect(calls[0].url).toContain("per_page=10");
    expect(["Bearer test-token-a", "Bearer test-token-b"]).toContain(
      calls[0].authorization,
    );

    const second = await search(query);
    expect(second.status).toBe(200);
    expect(second.headers.get("x-genius-cache")).toBe("HIT");
    expect(await second.json()).toEqual(BODY);
    expect(calls).toHaveLength(1);
  });

  it("normalizes whitespace and case in the cache key", async () => {
    const calls = stubUpstream(
      () => new Response(JSON.stringify(BODY), { status: 200, headers: okHeaders() }),
    );
    const query = uniqueQuery("spaces");

    expect((await search(`  ${query.toUpperCase()}  `)).status).toBe(200);
    expect((await search(query.toLowerCase())).status).toBe(200);
    expect(calls).toHaveLength(1);
  });

  it("caches an empty hits array and does not treat it as an error", async () => {
    const calls = stubUpstream(
      () =>
        new Response(JSON.stringify({ response: { hits: [] } }), {
          status: 200,
          headers: okHeaders(),
        }),
    );
    const query = uniqueQuery("empty");

    const first = await search(query);
    expect(first.status).toBe(200);
    expect(first.headers.get("x-genius-cache")).toBe("MISS");
    expect((await first.json<{ response: { hits: unknown[] } }>()).response.hits).toEqual([]);

    const second = await search(query);
    expect(second.status).toBe(200);
    expect(second.headers.get("x-genius-cache")).toBe("HIT");
    expect(calls).toHaveLength(1);
  });

  it("rotates to another token when one reports exhausted quota", async () => {
    const calls = stubUpstream(
      () =>
        new Response(JSON.stringify(BODY), {
          status: 200,
          headers: okHeaders({
            "x-ratelimit-remaining": "0",
            "x-ratelimit-reset": "120",
          }),
        }),
    );

    expect((await search(uniqueQuery("rotate"))).status).toBe(200);
    expect((await search(uniqueQuery("rotate"))).status).toBe(200);
    expect(calls).toHaveLength(2);
    expect(calls[0].authorization).not.toBe(calls[1].authorization);
  });

  it("retries a 429 with the next token within the same request", async () => {
    let upstreamCalls = 0;
    const calls = stubUpstream(() => {
      upstreamCalls++;
      if (upstreamCalls === 1) {
        return new Response(JSON.stringify({ error: "rate limited" }), {
          status: 429,
          headers: { "retry-after": "60" },
        });
      }
      return new Response(JSON.stringify(BODY), {
        status: 200,
        headers: okHeaders(),
      });
    });

    const res = await search(uniqueQuery("retry"));

    expect(res.status).toBe(200);
    expect(calls).toHaveLength(2);
    expect(calls[0].authorization).not.toBe(calls[1].authorization);
  });

  it("completes a slow 429 → 200 rotation within the client budget", async () => {
    let upstreamCalls = 0;
    const calls = stubUpstream(async () => {
      upstreamCalls++;
      if (upstreamCalls === 1) {
        await new Promise((resolve) => setTimeout(resolve, 3200));
        return new Response(JSON.stringify({ error: "rate limited" }), {
          status: 429,
          headers: { "retry-after": "60" },
        });
      }
      await new Promise((resolve) => setTimeout(resolve, 3200));
      return new Response(JSON.stringify(BODY), {
        status: 200,
        headers: okHeaders(),
      });
    });

    const started = Date.now();
    const res = await search(uniqueQuery("slow-rotation"));
    const elapsed = Date.now() - started;

    expect(res.status).toBe(200);
    expect(calls).toHaveLength(2);
    expect(calls[0].authorization).not.toBe(calls[1].authorization);
    expect(elapsed).toBeGreaterThanOrEqual(6000);
    expect(elapsed).toBeLessThan(7500);
  }, 15_000);

  it("does not retry the same token after Retry-After: 0", async () => {
    setGeniusPoolForTesting([
      {
        token: "limited",
        remaining: null,
        resetAtMs: null,
        cooldownUntilMs: 0,
      },
      {
        token: "blocked",
        remaining: 100,
        resetAtMs: null,
        cooldownUntilMs: Date.now() + 3_600_000,
        cooldownReason: "quota",
      },
    ]);
    const calls = stubUpstream(
      () =>
        new Response(JSON.stringify({ error: "rate limited" }), {
          status: 429,
          headers: { "retry-after": "0" },
        }),
    );

    const res = await search(uniqueQuery("retry-zero"));

    expect(res.status).toBe(429);
    expect(calls).toHaveLength(1);
    expect(calls[0].authorization).toBe("Bearer limited");
  });

  it("distinguishes authorization failure from quota exhaustion", async () => {
    setGeniusPoolForTesting([
      { token: "bad", remaining: 100, resetAtMs: null, cooldownUntilMs: 0 },
    ]);
    const calls = stubUpstream(
      () => new Response(JSON.stringify({ error: "bad token" }), { status: 401 }),
    );

    const first = await search(uniqueQuery("auth-state"));
    expect(first.status).toBe(502);
    const state = geniusPoolStateForTesting()[0];
    expect(state.cooldownReason).toBe("auth");

    const second = await search(uniqueQuery("auth-state"));
    expect(second.status).toBe(502);
    expect(calls).toHaveLength(1);
  });

  it("reports Retry-After: 0 when another token is already available", async () => {
    setGeniusPoolForTesting([
      {
        token: "limited",
        remaining: null,
        resetAtMs: null,
        cooldownUntilMs: 0,
      },
      {
        token: "blocked",
        remaining: 100,
        resetAtMs: null,
        cooldownUntilMs: Date.now() + 120_000,
        cooldownReason: "quota",
      },
    ]);
    let upstreamCalls = 0;
    const calls = stubUpstream(() => {
      upstreamCalls++;
      if (upstreamCalls === 1) {
        return new Response(JSON.stringify({ error: "rate limited" }), {
          status: 429,
          headers: { "retry-after": "0" },
        });
      }
      return new Response(JSON.stringify(BODY), {
        status: 200,
        headers: okHeaders(),
      });
    });

    const first = await search(uniqueQuery("retry-now"));
    expect(first.status).toBe(429);
    // Второй ключ в паузе на 120 секунд, но первый доступен уже сейчас.
    expect(first.headers.get("retry-after")).toBe("0");
    expect(calls).toHaveLength(1);

    const second = await search(uniqueQuery("retry-now"));
    expect(second.status).toBe(200);
    expect(calls).toHaveLength(2);
    expect(calls[1].authorization).toBe("Bearer limited");
  });

  it("keeps reporting quota recovery when another token is unauthorized", async () => {
    const now = Date.now();
    setGeniusPoolForTesting([
      {
        token: "depleted",
        remaining: 0,
        resetAtMs: now + 120_000,
        cooldownUntilMs: 0,
        cooldownReason: "quota",
      },
      { token: "bad", remaining: 100, resetAtMs: null, cooldownUntilMs: 0 },
    ]);
    const calls = stubUpstream((call) =>
      call.authorization === "Bearer bad"
        ? new Response(JSON.stringify({ error: "bad token" }), { status: 401 })
        : new Response(JSON.stringify(BODY), {
            status: 200,
            headers: okHeaders(),
          }),
    );

    const first = await search(uniqueQuery("mixed-pool"));
    expect(first.status).toBe(429);
    expect(Number(first.headers.get("retry-after"))).toBeGreaterThanOrEqual(119);
    expect(Number(first.headers.get("retry-after"))).toBeLessThanOrEqual(121);

    // То же состояние пула не должно внезапно превращаться в 502.
    const second = await search(uniqueQuery("mixed-pool"));
    expect(second.status).toBe(429);
    expect(Number(second.headers.get("retry-after"))).toBeGreaterThanOrEqual(119);
    expect(calls).toHaveLength(1);
    expect(calls[0].authorization).toBe("Bearer bad");
  });

  it("returns 504 when the upstream body times out after headers", async () => {
    stubUpstream(() => {
      const stream = new ReadableStream<Uint8Array>({
        start(controller) {
          controller.enqueue(new TextEncoder().encode('{"response":'));
          const error = new Error("The operation was aborted due to timeout");
          error.name = "TimeoutError";
          controller.error(error);
        },
      });
      return new Response(stream, { status: 200, headers: okHeaders() });
    });

    const res = await search(uniqueQuery("body-timeout"));
    expect(res.status).toBe(504);
    expect((await res.json<{ error: string }>()).error).toContain("timed out");
  });

  it("returns 429 with Retry-After when every token is rate-limited", async () => {
    const calls = stubUpstream(
      () =>
        new Response(JSON.stringify({ error: "rate limited" }), {
          status: 429,
          headers: { "retry-after": "30" },
        }),
    );

    const res = await search(uniqueQuery("all429"));

    expect(res.status).toBe(429);
    expect(calls).toHaveLength(2);
    expect(Number(res.headers.get("retry-after"))).toBeGreaterThanOrEqual(29);
    expect(Number(res.headers.get("retry-after"))).toBeLessThanOrEqual(31);
  });

  it("returns 429 with Retry-After when the whole pool is exhausted", async () => {
    stubUpstream(
      () =>
        new Response(JSON.stringify(BODY), {
          status: 200,
          headers: okHeaders({
            "x-ratelimit-remaining": "0",
            "x-ratelimit-reset": "120",
          }),
        }),
    );

    expect((await search(uniqueQuery("exhaust"))).status).toBe(200);
    expect((await search(uniqueQuery("exhaust"))).status).toBe(200);

    const res = await search(uniqueQuery("exhaust"));
    expect(res.status).toBe(429);
    expect(Number(res.headers.get("retry-after"))).toBeGreaterThan(0);
    expect((await res.json<{ error: string }>()).error).toContain("quota");
  });

  it("uses the later of Retry-After and x-ratelimit-reset for the retry time", async () => {
    const now = Date.now();
    setGeniusPoolForTesting([
      {
        token: "solo",
        remaining: 0,
        resetAtMs: now + 120_000,
        cooldownUntilMs: now + 15_000,
      },
    ]);
    const calls = stubUpstream(
      () => new Response(JSON.stringify(BODY), { status: 200, headers: okHeaders() }),
    );

    const res = await search(uniqueQuery("retry-math"));

    expect(res.status).toBe(429);
    expect(calls).toHaveLength(0);
    expect(Number(res.headers.get("retry-after"))).toBeGreaterThanOrEqual(119);
    expect(Number(res.headers.get("retry-after"))).toBeLessThanOrEqual(121);
  });

  it("uses Retry-After when a 429 has no reset header", async () => {
    setGeniusPoolForTesting([
      {
        token: "solo",
        remaining: 100,
        // Старое окно квоты: не должно удержать ключ на сутки после 429.
        resetAtMs: Date.now() + 86_400_000,
        cooldownUntilMs: 0,
      },
    ]);
    let upstreamCalls = 0;
    const calls = stubUpstream(() => {
      upstreamCalls++;
      if (upstreamCalls === 1) {
        return new Response(JSON.stringify({ error: "rate limited" }), {
          status: 429,
          headers: { "retry-after": "30" },
        });
      }
      return new Response(JSON.stringify(BODY), {
        status: 200,
        headers: okHeaders(),
      });
    });

    const first = await search(uniqueQuery("retry-no-reset"));
    expect(first.status).toBe(429);
    expect(Number(first.headers.get("retry-after"))).toBeGreaterThanOrEqual(29);
    expect(Number(first.headers.get("retry-after"))).toBeLessThanOrEqual(31);
    expect(calls).toHaveLength(1);

    advanceGeniusPoolForTesting(31_000);

    const second = await search(uniqueQuery("retry-no-reset"));
    expect(second.status).toBe(200);
    expect(calls).toHaveLength(2);
  });

  it("does not keep a depleted key excluded forever", async () => {
    setGeniusPoolForTesting([
      {
        token: "solo",
        remaining: 0,
        resetAtMs: Date.now() + 900_000,
        cooldownUntilMs: 0,
      },
    ]);
    const calls = stubUpstream(
      () => new Response(JSON.stringify(BODY), { status: 200, headers: okHeaders() }),
    );

    const first = await search(uniqueQuery("stuck"));
    expect(first.status).toBe(429);
    expect(calls).toHaveLength(0);
    expect(Number(first.headers.get("retry-after"))).toBeGreaterThan(800);

    advanceGeniusPoolForTesting(900_500);

    const second = await search(uniqueQuery("stuck"));
    expect(second.status).toBe(200);
    expect(calls).toHaveLength(1);
  });

  it("prefers a token with headroom over a low-quota token", async () => {
    setGeniusPoolForTesting([
      { token: "low", remaining: 5, resetAtMs: null, cooldownUntilMs: 0 },
      { token: "high", remaining: 100, resetAtMs: null, cooldownUntilMs: 0 },
    ]);
    const calls = stubUpstream(
      () => new Response(JSON.stringify(BODY), { status: 200, headers: okHeaders() }),
    );

    expect((await search(uniqueQuery("low-water"))).status).toBe(200);
    expect(calls[0].authorization).toBe("Bearer high");
  });

  it("keeps the lower remaining when responses arrive out of order", async () => {
    setGeniusPoolForTesting([
      { token: "solo", remaining: null, resetAtMs: null, cooldownUntilMs: 0 },
    ]);
    let upstreamCalls = 0;
    const calls = stubUpstream(async () => {
      upstreamCalls++;
      if (upstreamCalls === 1) {
        await new Promise((resolve) => setTimeout(resolve, 100));
        return new Response(JSON.stringify(BODY), {
          status: 200,
          headers: okHeaders({
            "x-ratelimit-remaining": "0",
            "x-ratelimit-reset": "120",
          }),
        });
      }
      // Запоздавший ответ с remaining=1 из того же окна квоты.
      await new Promise((resolve) => setTimeout(resolve, 150));
      return new Response(JSON.stringify(BODY), {
        status: 200,
        headers: okHeaders({
          "x-ratelimit-remaining": "1",
          "x-ratelimit-reset": "119",
        }),
      });
    });

    const first = search(uniqueQuery("out-of-order"));
    await vi.waitFor(() => expect(calls).toHaveLength(1));
    const second = search(uniqueQuery("out-of-order"));

    expect((await first).status).toBe(200);
    expect((await second).status).toBe(200);

    const third = await search(uniqueQuery("out-of-order"));
    expect(third.status).toBe(429);
    expect(calls).toHaveLength(2);
  });

  it("cools down a token with 401 for an hour and keeps using the healthy one", async () => {
    const before = Date.now();
    setGeniusPoolForTesting([
      { token: "bad", remaining: 100, resetAtMs: null, cooldownUntilMs: 0 },
      { token: "good", remaining: 100, resetAtMs: null, cooldownUntilMs: 0 },
    ]);
    const calls = stubUpstream((call) =>
      call.authorization === "Bearer bad"
        ? new Response(JSON.stringify({ error: "bad token" }), { status: 401 })
        : new Response(JSON.stringify(BODY), {
            status: 200,
            headers: okHeaders(),
          }),
    );

    const first = await search(uniqueQuery("auth"));
    expect(first.status).toBe(200);
    expect(calls.map((call) => call.authorization)).toEqual([
      "Bearer bad",
      "Bearer good",
    ]);

    const bad = geniusPoolStateForTesting().find((state) => state.token === "bad");
    expect(bad).toBeDefined();
    expect(bad!.cooldownUntilMs - before).toBeGreaterThan(59 * 60_000);

    const second = await search(uniqueQuery("auth"));
    expect(second.status).toBe(200);
    expect(calls).toHaveLength(3);
    expect(calls[2].authorization).toBe("Bearer good");
  });

  it("does not cache an invalid upstream body", async () => {
    const calls = stubUpstream(
      () =>
        new Response("<html>not genius</html>", {
          status: 200,
          headers: { "content-type": "text/html" },
        }),
    );
    const query = uniqueQuery("html");

    expect((await search(query)).status).toBe(502);
    expect((await search(query)).status).toBe(502);
    expect(calls).toHaveLength(2);
  });

  it("does not cache upstream 5xx and reports 502", async () => {
    const calls = stubUpstream(
      () => new Response(JSON.stringify({ error: "boom" }), { status: 500 }),
    );
    const query = uniqueQuery("fail");

    expect((await search(query)).status).toBe(502);
    expect((await search(query)).status).toBe(502);
    expect(calls).toHaveLength(2);
  });

  it("skips bad tokens and fails only after trying the pool", async () => {
    const calls = stubUpstream(
      () => new Response(JSON.stringify({ error: "bad token" }), { status: 401 }),
    );

    const res = await search(uniqueQuery("badtoken"));
    expect(res.status).toBe(502);
    expect(new Set(calls.map((call) => call.authorization)).size).toBe(2);
  });

  it("routes the Genius client limiter by the gateway client address", async () => {
    const client = keyedLimiter(1);
    const global = keyedLimiter(1000);
    const env = {
      GENIUS_TOKENS: "test-token-a",
      GENIUS_LIMITER: client,
      GENIUS_GLOBAL_LIMITER: global,
      GATEWAY_TOKEN: "test-gateway-token",
    } as GeniusEnv;
    stubUpstream(
      () => new Response(JSON.stringify(BODY), { status: 200, headers: okHeaders() }),
    );

    const requestFor = (realIp: string, withGatewayToken = true) => {
      const url = `https://share.test/api/genius/search?q=${encodeURIComponent(uniqueQuery("ip-route"))}`;
      const headers: Record<string, string> = {
        "cf-connecting-ip": "192.0.2.12",
        "x-real-remote-address": realIp,
      };
      if (withGatewayToken) headers["x-gateway-token"] = "test-gateway-token";
      return new Request(url, { headers });
    };

    // The trusted gateway address gets one request; a retry from the same
    // client is rejected, while another client behind the same gateway passes.
    const first = requestFor("203.0.113.9");
    expect((await handleGeniusSearch(first, env, new URL(first.url))).status).toBe(200);
    expect(client.counts.has("genius:203.0.113.9")).toBe(true);

    const retry = requestFor("203.0.113.9");
    await expect(
      handleGeniusSearch(retry, env, new URL(retry.url)),
    ).rejects.toMatchObject({ status: 429 });

    const other = requestFor("203.0.113.10");
    expect((await handleGeniusSearch(other, env, new URL(other.url))).status).toBe(200);
    expect(client.counts.has("genius:203.0.113.10")).toBe(true);

    // Without the gateway secret the header is ignored and the binding key
    // falls back to CF-Connecting-IP.
    const forged = requestFor("203.0.113.11", false);
    expect((await handleGeniusSearch(forged, env, new URL(forged.url))).status).toBe(200);
    expect(client.counts.has("genius:192.0.2.12")).toBe(true);
    expect(client.counts.has("genius:203.0.113.11")).toBe(false);
  });
});
