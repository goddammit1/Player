#!/usr/bin/env node
// Одноразовая миграция снимков, созданных до появления 180-дневного срока
// жизни: назначает TTL и metadata.createdAtMs. Повторный запуск безопасен —
// записи с корректным createdAtMs пропускаются.
//
// Нужны переменные окружения:
//   CLOUDFLARE_API_TOKEN  — токен с правом Workers KV Storage Write
//   CLOUDFLARE_ACCOUNT_ID — id аккаунта
//   KV_NAMESPACE_ID       — необязательно; иначе берётся из wrangler.jsonc
//
// Запуск:
//   node scripts/backfill-ttl.mjs --dry-run
//   node scripts/backfill-ttl.mjs
//
// TTL отсчитывается от момента миграции: старым записям он раньше не
// назначался, поэтому все они получают полные 180 дней.

import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

const API = "https://api.cloudflare.com/client/v4";
const TTL_SECONDS = 60 * 60 * 24 * 180;
const dryRun = process.argv.includes("--dry-run");

const token = process.env.CLOUDFLARE_API_TOKEN;
const accountId = process.env.CLOUDFLARE_ACCOUNT_ID;
if (!token || !accountId) {
  console.error("Set CLOUDFLARE_API_TOKEN and CLOUDFLARE_ACCOUNT_ID.");
  process.exit(1);
}

const here = dirname(fileURLToPath(import.meta.url));
const namespaceId = process.env.KV_NAMESPACE_ID ?? readNamespaceId(join(here, "..", "wrangler.jsonc"));
if (!namespaceId) {
  console.error("Set KV_NAMESPACE_ID or add the PLAYLISTS binding to wrangler.jsonc.");
  process.exit(1);
}

function readNamespaceId(path) {
  const config = readFileSync(path, "utf8");
  return /"binding"\s*:\s*"PLAYLISTS"[^}]*?"id"\s*:\s*"([^"]+)"/s.exec(config)?.[1];
}

async function api(path, init = {}) {
  const res = await fetch(`${API}${path}`, {
    ...init,
    headers: { Authorization: `Bearer ${token}`, ...(init.headers ?? {}) },
  });
  if (!res.ok) throw new Error(`${init.method ?? "GET"} ${path} → ${res.status}: ${await res.text()}`);
  return res.json();
}

async function listKeys() {
  const keys = [];
  let cursor;
  do {
    const query = new URLSearchParams({ limit: "1000" });
    if (cursor) query.set("cursor", cursor);
    const page = await api(
      `/accounts/${accountId}/storage/kv/namespaces/${namespaceId}/keys?${query}`,
    );
    keys.push(...page.result);
    cursor = page.result_info?.cursor;
  } while (cursor);
  return keys;
}

async function readValue(key) {
  const res = await fetch(
    `${API}/accounts/${accountId}/storage/kv/namespaces/${namespaceId}/values/${encodeURIComponent(key)}`,
    { headers: { Authorization: `Bearer ${token}` } },
  );
  if (res.status === 404) return null;
  if (!res.ok) throw new Error(`GET value ${key} → ${res.status}: ${await res.text()}`);
  return new Uint8Array(await res.arrayBuffer());
}

async function writeValue(key, bytes, metadata) {
  const form = new FormData();
  form.append("value", new Blob([bytes], { type: "application/octet-stream" }), "value");
  form.append("metadata", JSON.stringify(metadata));
  const res = await fetch(
    `${API}/accounts/${accountId}/storage/kv/namespaces/${namespaceId}/values/${encodeURIComponent(key)}?expiration_ttl=${TTL_SECONDS}`,
    { method: "PUT", headers: { Authorization: `Bearer ${token}` }, body: form },
  );
  if (!res.ok) throw new Error(`PUT ${key} → ${res.status}: ${await res.text()}`);
}

const keys = (await listKeys()).filter((k) => k.name.startsWith("p:"));
const createdAtMs = Date.now();
let migrated = 0;
let skipped = 0;
let failed = 0;

for (const { name, metadata } of keys) {
  const sha = metadata?.sha;
  if (typeof metadata?.createdAtMs === "number" && Number.isFinite(metadata.createdAtMs)) {
    skipped++;
    continue;
  }
  if (typeof sha !== "string" || sha.length === 0) {
    console.warn(`skip ${name}: metadata.sha is missing`);
    skipped++;
    continue;
  }
  const bytes = await readValue(name);
  if (bytes === null) {
    console.warn(`skip ${name}: value is gone`);
    skipped++;
    continue;
  }
  if (dryRun) {
    console.log(`would renew ${name} (${bytes.length} bytes)`);
    migrated++;
    continue;
  }
  try {
    await writeValue(name, bytes, { sha, createdAtMs });
    console.log(`renewed ${name} (${bytes.length} bytes)`);
    migrated++;
  } catch (e) {
    console.error(`failed ${name}: ${e.message}`);
    failed++;
  }
}

console.log(
  `${dryRun ? "Dry run: " : ""}${migrated} renewed, ${skipped} skipped, ${failed} failed` +
    ` (TTL ${TTL_SECONDS}s from ${new Date(createdAtMs).toISOString()})`,
);
if (failed > 0) process.exit(1);
