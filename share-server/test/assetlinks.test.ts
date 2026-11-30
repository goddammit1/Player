import { describe, expect, it } from "vitest";

import {
  ASSET_LINKS,
  PLAYER_PACKAGE_NAME,
  PLAYER_RELEASE_CERT_SHA256,
} from "../src/assetlinks";
import { call } from "./helpers";

describe("GET /.well-known/assetlinks.json", () => {
  it("serves the Play Store-style JSON without a redirect", async () => {
    const res = await call("/.well-known/assetlinks.json");
    expect(res.status).toBe(200);
    expect(res.headers.get("content-type")).toBe("application/json");
    expect(res.headers.get("location")).toBeNull();
    expect(res.headers.get("x-content-type-options")).toBe("nosniff");

    const body = await res.json<
      Array<{
        relation: string[];
        target: {
          namespace: string;
          package_name: string;
          sha256_cert_fingerprints: string[];
        };
      }>
    >();
    expect(body).toHaveLength(1);
    expect(body[0].relation).toContain("delegate_permission/common.handle_all_urls");
    expect(body[0].target.namespace).toBe("android_app");
    expect(body[0].target.package_name).toBe(PLAYER_PACKAGE_NAME);
    expect(body[0].target.sha256_cert_fingerprints).toEqual([
      PLAYER_RELEASE_CERT_SHA256,
    ]);
    expect(body).toEqual(JSON.parse(JSON.stringify(ASSET_LINKS)));
  });

  it("answers HEAD with the same headers and no body", async () => {
    const res = await call("/.well-known/assetlinks.json", { method: "HEAD" });
    expect(res.status).toBe(200);
    expect(res.headers.get("content-type")).toBe("application/json");
    expect(await res.text()).toBe("");
  });

  it("rejects other methods with an Allow header", async () => {
    const res = await call("/.well-known/assetlinks.json", { method: "POST" });
    expect(res.status).toBe(405);
    expect(res.headers.get("allow")).toBe("GET, HEAD");
  });
});
