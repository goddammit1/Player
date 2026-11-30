import { describe, expect, it } from "vitest";
import { clientIp, isTrustedGateway, normalizeIp } from "../src/client-ip";

const TOKEN = "test-gateway-token";

function request(headers: Record<string, string>): Request {
  return new Request("http://share.test/health", { headers });
}

describe("normalizeIp", () => {
  it("accepts IPv4 and rejects malformed values", () => {
    expect(normalizeIp("203.0.113.7")).toBe("203.0.113.7");
    expect(normalizeIp(" 203.0.113.7 ")).toBe("203.0.113.7");
    expect(normalizeIp("203.0.113.256")).toBeNull();
    expect(normalizeIp("203.0.113")).toBeNull();
    expect(normalizeIp("203.0.113.7:443")).toBeNull();
    expect(normalizeIp("example.com")).toBeNull();
    expect(normalizeIp("")).toBeNull();
  });

  it("accepts IPv6 and rejects ports/brackets", () => {
    expect(normalizeIp("2001:DB8::1")).toBe("2001:db8::1");
    expect(normalizeIp("::ffff:203.0.113.7")).toBe("::ffff:203.0.113.7");
    expect(normalizeIp("[2001:db8::1]:443")).toBeNull();
    expect(normalizeIp("2001:db8::1/64")).toBeNull();
    expect(normalizeIp("g::1")).toBeNull();
  });
});

describe("clientIp", () => {
  it("uses CF-Connecting-IP without a trusted gateway", () => {
    const req = request({
      "cf-connecting-ip": "203.0.113.7",
      "x-gateway-token": TOKEN,
      "x-real-remote-address": "198.51.100.9",
    });
    expect(clientIp(req, {})).toBe("203.0.113.7");
    expect(clientIp(req, { GATEWAY_TOKEN: "unset" })).toBe("203.0.113.7");
  });

  it("uses the gateway address when the token matches", () => {
    const req = request({
      "cf-connecting-ip": "192.0.2.10",
      "x-gateway-token": TOKEN,
      "x-real-remote-address": "203.0.113.7",
    });
    expect(clientIp(req, { GATEWAY_TOKEN: TOKEN })).toBe("203.0.113.7");
  });

  it("takes the last address from the gateway chain", () => {
    const req = request({
      "cf-connecting-ip": "192.0.2.10",
      "x-gateway-token": TOKEN,
      "x-real-remote-address": "1.2.3.4, 203.0.113.7",
    });
    expect(clientIp(req, { GATEWAY_TOKEN: TOKEN })).toBe("203.0.113.7");
  });

  it("falls back to CF-Connecting-IP for a wrong token", () => {
    const req = request({
      "cf-connecting-ip": "192.0.2.10",
      "x-gateway-token": "wrong",
      "x-real-remote-address": "203.0.113.7",
    });
    expect(clientIp(req, { GATEWAY_TOKEN: TOKEN })).toBe("192.0.2.10");
  });

  it("falls back when the trusted header is malformed", () => {
    for (const value of ["", "not-an-ip", "203.0.113.7, garbage", "203.0.113.256"]) {
      const req = request({
        "cf-connecting-ip": "192.0.2.10",
        "x-gateway-token": TOKEN,
        "x-real-remote-address": value,
      });
      expect(clientIp(req, { GATEWAY_TOKEN: TOKEN })).toBe("192.0.2.10");
    }
  });

  it("does not trust the gateway without its address", () => {
    const req = request({
      "cf-connecting-ip": "192.0.2.10",
      "x-gateway-token": TOKEN,
    });
    expect(clientIp(req, { GATEWAY_TOKEN: TOKEN })).toBe("192.0.2.10");
  });

  it("returns a local key when CF-Connecting-IP is absent", () => {
    expect(clientIp(request({}), { GATEWAY_TOKEN: TOKEN })).toBe("local");
  });
});

describe("isTrustedGateway", () => {
  it("requires both the secret and a valid gateway address", () => {
    const valid = request({
      "x-gateway-token": TOKEN,
      "x-real-remote-address": "203.0.113.7",
    });
    expect(isTrustedGateway(valid, { GATEWAY_TOKEN: TOKEN })).toBe(true);

    const wrongToken = request({
      "x-gateway-token": "wrong",
      "x-real-remote-address": "203.0.113.7",
    });
    expect(isTrustedGateway(wrongToken, { GATEWAY_TOKEN: TOKEN })).toBe(false);

    const missingAddress = request({ "x-gateway-token": TOKEN });
    expect(isTrustedGateway(missingAddress, { GATEWAY_TOKEN: TOKEN })).toBe(false);

    const disabled = request({
      "x-gateway-token": TOKEN,
      "x-real-remote-address": "203.0.113.7",
    });
    expect(isTrustedGateway(disabled, {})).toBe(false);
  });
});
