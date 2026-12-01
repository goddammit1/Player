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
          // Публичный origin отличается от request origin (http://share.test):
          // опубликованные ссылки и og:url обязаны использовать его.
          PUBLIC_BASE_URL: "https://share.test",
          GATEWAY_TOKEN: "test-gateway-token",
        },
      },
    }),
  ],
});
