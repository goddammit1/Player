# Share server

- Separate Cloudflare Worker; not part of the Flutter build. Use the Node version pinned in
  `.github/workflows/release.yml`.
- Run from this directory: `npm test`, `npm run typecheck`.
- Contract points: `lib/core/share/`, App Links `/p/`, `env.json` `SHARE_BASE_URL`,
  `wrangler.jsonc` `PUBLIC_BASE_URL`, `android/app/src/main/AndroidManifest.xml` and
  `tools/release_id_guard.ps1`. Keep them in sync.
- Secrets (Genius tokens, keys) belong in Worker secrets, not in client code, committed files or
  logs.
