import { describe, expect, it } from "vitest";

import { PAGE_TRACK_LIMIT } from "../src/limits";
import { renderPlaylistPage, resolvePageLanguage } from "../src/page";
import { validatePayload } from "../src/validate";
import { PUBLIC_BASE, call, payload, track, upload } from "./helpers";

async function share(body: unknown): Promise<string> {
  const res = await upload(body);
  expect(res.status).toBe(201);
  return (await res.json<{ id: string }>()).id;
}

describe("GET /p/:id", () => {
  it("renders the playlist with OG tags and app link", async () => {
    const id = await share(payload());
    const res = await call(`/p/${id}`);
    expect(res.status).toBe(200);
    expect(res.headers.get("content-type")).toContain("text/html");
    expect(res.headers.get("content-security-policy")).toContain("default-src 'none'");

    const html = await res.text();
    expect(html).toContain('<meta property="og:title" content="Road trip">');
    expect(html).toContain('<meta property="og:description" content="2 tracks · Artist 1, Artist 2">');
    expect(html).toContain('<meta property="og:image" content="https://img.example/1.jpg">');
    // The request origin is http://share.test; og:url must be the public host.
    expect(html).toContain(`<meta property="og:url" content="${PUBLIC_BASE}/p/${id}">`);
    expect(html).toContain(`href="playerapp://p/${id}"`);
    expect(html).toContain("Song 2");
    expect(html).toContain("3:00");
  });

  it("escapes user-provided text", async () => {
    const id = await share(
      payload('<script>alert(1)</script>"', [
        track(1, { title: "<img src=x onerror=alert(1)>", artwork_url: 'https://x.example/a.jpg"><script>' }),
      ]),
    );
    const html = await (await call(`/p/${id}`)).text();
    expect(html).not.toContain("<script>alert");
    expect(html).not.toContain("<img src=x");
    expect(html).toContain("&lt;script&gt;alert(1)&lt;/script&gt;&quot;");
    expect(html).toContain('https://x.example/a.jpg&quot;&gt;&lt;script&gt;');
  });

  it("shows at most PAGE_TRACK_LIMIT tracks", async () => {
    const tracks = Array.from({ length: PAGE_TRACK_LIMIT + 5 }, (_, i) => track(i));
    const id = await share(payload("Big", tracks));
    const html = await (await call(`/p/${id}`)).text();
    expect(html.match(/<li>/g)).toHaveLength(PAGE_TRACK_LIMIT);
    expect(html).toContain("and 5 more tracks");
  });

  it("omits og:url when the public origin is not configured", () => {
    const html = renderPlaylistPage(validatePayload(payload()), {
      id: "AAAAAAAAAA",
      pageUrl: null,
      downloadUrl: "https://example.test/player",
    });
    expect(html).not.toContain('property="og:url"');
  });

  it("renders Russian page when Accept-Language asks for ru", async () => {
    const id = await share(payload());
    const res = await call(`/p/${id}`, {
      headers: { "accept-language": "ru-RU,ru;q=0.9" },
    });
    expect(res.status).toBe(200);
    expect(res.headers.get("vary")).toBe("Accept-Language");
    const html = await res.text();
    expect(html).toContain('<html lang="ru">');
    expect(html).toContain("Открыть в Player");
    expect(html).toContain("2 трека");
  });

  it("honours Accept-Language weights and order", async () => {
    expect(resolvePageLanguage("en-US,en;q=0.9,ru;q=0.2")).toBe("en");
    expect(resolvePageLanguage("ru;q=0,en;q=1")).toBe("en");
    expect(resolvePageLanguage("ru;q=0.4,en;q=0.8")).toBe("en");
    expect(resolvePageLanguage("en;q=0.4,ru;q=0.8")).toBe("ru");
    expect(resolvePageLanguage("en;q=0.8,ru;q=0.8")).toBe("en");
    expect(resolvePageLanguage("de-DE,fr;q=0.9")).toBe("en");
    expect(resolvePageLanguage("ru;q=0")).toBe("en");
    expect(resolvePageLanguage("ru;q=0,*;q=0.5")).toBe("en");
    expect(resolvePageLanguage("")).toBe("en");
  });

  it("declines Russian when it has a lower weight or q=0", async () => {
    const id = await share(payload());

    const weighted = await call(`/p/${id}`, {
      headers: { "accept-language": "en-US,en;q=0.9,ru;q=0.2" },
    });
    const weightedHtml = await weighted.text();
    expect(weightedHtml).toContain('<html lang="en">');
    expect(weightedHtml).toContain("Open in Player");
    expect(weightedHtml).not.toContain("Открыть в Player");

    const zero = await call(`/p/${id}`, {
      headers: { "accept-language": "ru;q=0,en;q=1" },
    });
    const zeroHtml = await zero.text();
    expect(zeroHtml).toContain('<html lang="en">');
    expect(zeroHtml).toContain("Open in Player");
    expect(zeroHtml).not.toContain("Открыть в Player");
  });

  it("uses Russian plural forms for 21/22/25 tracks", () => {
    const render = (count: number) =>
      renderPlaylistPage(
        validatePayload(payload("Plural", Array.from({ length: count }, (_, i) => track(i)))),
        {
          id: "AAAAAAAAAA",
          pageUrl: null,
          downloadUrl: "https://example.test/player",
          language: "ru",
        },
      );

    expect(render(21)).toContain("21 трек");
    expect(render(21)).not.toContain("21 треков");
    expect(render(22)).toContain("22 трека");
    expect(render(22)).not.toContain("22 треков");
    expect(render(25)).toContain("25 треков");
    expect(render(25)).not.toContain("25 трека");
  });

  it("uses the same plural rules for the hidden-track counter", () => {
    const render = (total: number) => {
      const tracks = Array.from({ length: total }, (_, i) => track(i));
      return renderPlaylistPage(validatePayload(payload("Hidden", tracks)), {
        id: "AAAAAAAAAA",
        pageUrl: null,
        downloadUrl: "https://example.test/player",
        language: "ru",
      });
    };

    expect(render(PAGE_TRACK_LIMIT + 5)).toContain("и ещё 5 треков");
    expect(render(PAGE_TRACK_LIMIT + 21)).toContain("и ещё 21 трек");
    expect(render(PAGE_TRACK_LIMIT + 22)).toContain("и ещё 22 трека");
  });

  it("returns a 404 page for unknown ids", async () => {
    const res = await call("/p/AAAAAAAAAA");
    expect(res.status).toBe(404);
    expect(res.headers.get("content-type")).toContain("text/html");
    expect(await res.text()).toContain("Playlist not found");
  });
});
