import { env } from "cloudflare:workers";
import { describe, expect, it } from "vitest";

import { handleRequest, type Env as WorkerEnv } from "../src/index";
import { freshIp, gzipBytes, payload, upload } from "./helpers";

/** The production Worker origin the upload proxy reaches (see upload-proxy). */
const WORKERS_DEV = "https://player-share-server.player-share-server.workers.dev";
/** Matches GATEWAY_TOKEN in vitest.config.ts. */
const GATEWAY_TOKEN = "test-gateway-token";

async function fetchWithEnv(request: Request, overrides: Partial<WorkerEnv>): Promise<Response> {
  const workerEnv = { ...(env as unknown as WorkerEnv), ...overrides };
  return handleRequest(request, workerEnv);
}

function gatewayHeaders(): Record<string, string> {
  return {
    "x-gateway-token": GATEWAY_TOKEN,
    "x-real-remote-address": freshIp(),
  };
}

async function uploadTo(origin: string, baseUrl: string, trusted = false): Promise<Response> {
  const headers: Record<string, string> = {
    "content-type": "application/gzip",
    "cf-connecting-ip": freshIp(),
  };
  if (trusted) Object.assign(headers, gatewayHeaders());
  return fetchWithEnv(
    new Request(`${origin}/api/p`, {
      method: "POST",
      headers,
      body: await gzipBytes(JSON.stringify(payload())),
    }),
    { PUBLIC_BASE_URL: baseUrl },
  );
}

function pageRequest(origin: string, id: string, trusted = false): Request {
  return new Request(`${origin}/p/${id}`, {
    headers: trusted ? gatewayHeaders() : {},
  });
}

describe("published links", () => {
  it("refuses to publish through workers.dev without PUBLIC_BASE_URL", async () => {
    const res = await uploadTo(WORKERS_DEV, "");
    expect(res.status).toBe(503);
    expect(res.headers.get("x-share-error")).toBe("public-base-url");
    expect(res.headers.get("cache-control")).toBe("no-store");
    const body = await res.text();
    expect(body).not.toContain("workers.dev");
    expect(body).not.toContain("/p/");
  });

  it("publishes the configured public origin, not the request origin", async () => {
    const res = await uploadTo(WORKERS_DEV, "https://share.test");
    expect(res.status).toBe(201);
    const { id, url } = await res.json<{ id: string; url: string }>();
    expect(url).toBe(`https://share.test/p/${id}`);
    expect(url).not.toContain("workers.dev");
  });

  it("rejects explicit workers.dev on the trusted production route", async () => {
    const res = await uploadTo(WORKERS_DEV, WORKERS_DEV, true);
    expect(res.status).toBe(503);
    expect(res.headers.get("x-share-error")).toBe("public-base-url");
    expect(res.headers.get("cache-control")).toBe("no-store");
    expect(await res.text()).not.toContain("workers.dev");
  });

  it("rejects workers.dev with a trailing dot on the trusted route", async () => {
    const res = await uploadTo(WORKERS_DEV, `${WORKERS_DEV}.`, true);
    expect(res.status).toBe(503);
    expect(res.headers.get("x-share-error")).toBe("public-base-url");
  });

  it("keeps workers.dev compatible for direct installation requests", async () => {
    const res = await uploadTo(WORKERS_DEV, WORKERS_DEV);
    expect(res.status).toBe(201);
    const { id, url } = await res.json<{ id: string; url: string }>();
    expect(url).toBe(`${WORKERS_DEV}/p/${id}`);
  });

  it("omits og:url on a page served without PUBLIC_BASE_URL", async () => {
    const created = await upload(payload("no-public-origin"));
    expect(created.status).toBe(201);
    const { id } = await created.json<{ id: string }>();

    const page = await fetchWithEnv(pageRequest(WORKERS_DEV, id), {
      PUBLIC_BASE_URL: "",
    });
    expect(page.status).toBe(200);
    const html = await page.text();
    expect(html).not.toContain('property="og:url"');
    expect(html).not.toContain("workers.dev");
  });

  it("omits workers.dev og:url on the trusted production route", async () => {
    const created = await upload(payload("gateway-workers-dev"));
    const { id } = await created.json<{ id: string }>();

    const page = await fetchWithEnv(pageRequest(WORKERS_DEV, id, true), {
      PUBLIC_BASE_URL: WORKERS_DEV,
    });
    expect(page.status).toBe(200);
    const html = await page.text();
    expect(html).not.toContain('property="og:url"');
    expect(html).not.toContain("workers.dev");
  });

  it("keeps workers.dev og:url for a direct installation", async () => {
    const created = await upload(payload("direct-workers-dev"));
    const { id } = await created.json<{ id: string }>();

    const page = await fetchWithEnv(pageRequest(WORKERS_DEV, id), {
      PUBLIC_BASE_URL: WORKERS_DEV,
    });
    expect(page.status).toBe(200);
    const html = await page.text();
    expect(html).toContain(`<meta property="og:url" content="${WORKERS_DEV}/p/${id}">`);
  });
});
