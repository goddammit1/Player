import { cloudflareTest } from "@cloudflare/vitest-plugin";
import { defineConfig } from "vitest/config";

export default defineConfig({
  plugins: [
    cloudflareTest({
      wrangler: { configPath: "./wrangler.jsonc" },
      miniflare: {
        // Edge-кэш нужен тестам /api/genius/search.
        cache: true,
        // Тестовый пул вместо секрета `wrangler secret put GENIUS_TOKENS`.
        bindings: {
          GENIUS_TOKENS: "test-token-a,test-token-b",
          PUBLIC_BASE_URL: "",
          GATEWAY_TOKEN: "test-gateway-token",
        },
      },
    }),
  ],
});
