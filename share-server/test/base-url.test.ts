import { describe, expect, it } from "vitest";

import { publicBaseUrl } from "../src/base-url";

const ORIGIN = "https://gateway.example";

describe("publicBaseUrl", () => {
  it("returns a canonical root HTTPS origin", () => {
    expect(publicBaseUrl("https://share.example", ORIGIN)).toBe("https://share.example");
    expect(publicBaseUrl("https://share.example/", ORIGIN)).toBe("https://share.example");
    expect(publicBaseUrl("https://share.example:443", ORIGIN)).toBe("https://share.example");
  });

  it("falls back to the request origin for an empty value", () => {
    expect(publicBaseUrl("", ORIGIN)).toBe(ORIGIN);
    expect(publicBaseUrl(undefined, ORIGIN)).toBe(ORIGIN);
  });

  it("rejects spellings that System.Uri would silently normalize", () => {
    expect(publicBaseUrl("https:\\\\share.example", ORIGIN)).toBe(ORIGIN);
    expect(publicBaseUrl("https:\\share.example", ORIGIN)).toBe(ORIGIN);
    expect(publicBaseUrl("https://@share.example", ORIGIN)).toBe(ORIGIN);
    expect(publicBaseUrl("https://user@share.example", ORIGIN)).toBe(ORIGIN);
    expect(publicBaseUrl("https://share.example/a/..", ORIGIN)).toBe(ORIGIN);
  });

  it("rejects paths, queries, fragments, ports and whitespace", () => {
    expect(publicBaseUrl("https://share.example/api", ORIGIN)).toBe(ORIGIN);
    expect(publicBaseUrl("https://share.example?x=1", ORIGIN)).toBe(ORIGIN);
    expect(publicBaseUrl("https://share.example#x", ORIGIN)).toBe(ORIGIN);
    expect(publicBaseUrl("https://share.example:8443", ORIGIN)).toBe(ORIGIN);
    expect(publicBaseUrl(" https://share.example", ORIGIN)).toBe(ORIGIN);
    expect(publicBaseUrl("https://share.example ", ORIGIN)).toBe(ORIGIN);
    expect(publicBaseUrl("http://share.example", ORIGIN)).toBe(ORIGIN);
  });
});
