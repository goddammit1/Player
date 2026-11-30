import { describe, expect, it } from "vitest";

import { enforceRateLimits } from "../src/rate-limit";

/**
 * Deterministic replacement for the Miniflare Rate Limiting binding. The
 * binding itself is approximate at the 60-second boundary; these tests lock
 * down the wrapper's ordering and error contract.
 */
function fakeLimiter(allowedCalls: number): RateLimit & { readonly calls: number } {
  let calls = 0;
  return {
    get calls() {
      return calls;
    },
    limit: async (_options: { key: string }) => {
      calls++;
      return { success: calls <= allowedCalls };
    },
  } as unknown as RateLimit & { readonly calls: number };
}

describe("enforceRateLimits", () => {
  it("rejects the client before it spends the shared budget", async () => {
    const client = fakeLimiter(1);
    const global = fakeLimiter(100);

    await enforceRateLimits(client, global, "ip", "all", "slow down");
    await expect(
      enforceRateLimits(client, global, "ip", "all", "slow down"),
    ).rejects.toMatchObject({ status: 429, headers: { "retry-after": "60" } });

    expect(client.calls).toBe(2);
    expect(global.calls).toBe(1);
  });

  it("rejects when the shared budget is exhausted after a client pass", async () => {
    const client = fakeLimiter(100);
    const global = fakeLimiter(0);

    await expect(
      enforceRateLimits(client, global, "ip", "all", "slow down"),
    ).rejects.toMatchObject({ status: 429, headers: { "retry-after": "60" } });

    expect(client.calls).toBe(1);
    expect(global.calls).toBe(1);
  });

  it("accepts a request when both limits allow it", async () => {
    const client = fakeLimiter(1);
    const global = fakeLimiter(1);

    await expect(
      enforceRateLimits(client, global, "ip", "all", "slow down"),
    ).resolves.toBeUndefined();
  });
});
