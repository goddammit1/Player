import { describe, expect, it } from "vitest";

import { publicBaseUrl } from "../src/base-url";

describe("publicBaseUrl", () => {
  it("returns a canonical root HTTPS origin", () => {
    expect(publicBaseUrl("https://share.example")).toBe("https://share.example");
    expect(publicBaseUrl("https://share.example/")).toBe("https://share.example");
    expect(publicBaseUrl("https://share.example:443")).toBe("https://share.example");
  });

  it("does not fall back to the request origin", () => {
    // A deployed Worker reached through workers.dev must never publish that
    // origin: the APK does not claim it and large responses break there.
    expect(publicBaseUrl("")).toBeNull();
    expect(publicBaseUrl(undefined)).toBeNull();
    expect(publicBaseUrl("   ")).toBeNull();
  });

  it("rejects spellings that System.Uri would silently normalize", () => {
    expect(publicBaseUrl("https:\\\\share.example")).toBeNull();
    expect(publicBaseUrl("https:\\share.example")).toBeNull();
    expect(publicBaseUrl("https://@share.example")).toBeNull();
    expect(publicBaseUrl("https://user@share.example")).toBeNull();
    expect(publicBaseUrl("https://share.example/a/..")).toBeNull();
  });

  it("rejects paths, queries, fragments, ports and whitespace", () => {
    expect(publicBaseUrl("https://share.example/api")).toBeNull();
    expect(publicBaseUrl("https://share.example?x=1")).toBeNull();
    expect(publicBaseUrl("https://share.example#x")).toBeNull();
    expect(publicBaseUrl("https://share.example:8443")).toBeNull();
    expect(publicBaseUrl(" https://share.example")).toBeNull();
    expect(publicBaseUrl("https://share.example ")).toBeNull();
    expect(publicBaseUrl("http://share.example")).toBeNull();
  });
});
