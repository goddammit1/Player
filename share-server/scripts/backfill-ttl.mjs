#!/usr/bin/env node
// Одноразовая миграция снимков, созданных до появления 180-дневного срока
// жизни: назначает TTL и metadata.createdAtMs. Повторный запуск безопасен —
// записи, у которых есть и createdAtMs, и будущий expiration, пропускаются.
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
// TTL отсчитывается от момента записи каждой записи: старым записям он
// раньше не назначался, поэтому все они получают полные 180 дней. После
// записи скрипт перечитывает список и сверяет expiration с createdAtMs.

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

const nowSeconds = () => Math.floor(Date.now() / 1000);

/** У записи есть и метка времени, и будущий срок — миграция не нужна. */
function isComplete(entry) {
  const createdAtMs = entry.metadata?.createdAtMs;
  const expiration = Number(entry.expiration);
  return (
    typeof createdAtMs === "number" &&
    Number.isFinite(createdAtMs) &&
    Number.isFinite(expiration) &&
    expiration > nowSeconds()
  );
}

const keys = (await listKeys()).filter((k) => k.name.startsWith("p:"));
let migrated = 0;
let skipped = 0;
let failed = 0;
const migratedAt = new Map();

for (const entry of keys) {
  const { name, metadata } = entry;
  const sha = metadata?.sha;
  if (isComplete(entry)) {
    skipped++;
    continue;
  }
  if (typeof sha !== "string" || sha.length === 0) {
    console.warn(`skip ${name}: metadata.sha is missing`);
    skipped++;
    continue;
  }

  let bytes;
  try {
    bytes = await readValue(name);
  } catch (e) {
    console.error(`failed ${name}: read ${e.message}`);
    failed++;
    continue;
  }
  if (bytes === null) {
    console.warn(`skip ${name}: value is gone`);
    skipped++;
    continue;
  }
  if (dryRun) {
    console.log(
      `would renew ${name} (${bytes.length} bytes; ` +
        `createdAtMs=${metadata?.createdAtMs ?? "—"}, expiration=${entry.expiration ?? "—"})`,
    );
    migrated++;
    continue;
  }

  const createdAtMs = Date.now();
  try {
    await writeValue(name, bytes, { sha, createdAtMs });
    migratedAt.set(name, createdAtMs);
    console.log(`renewed ${name} (${bytes.length} bytes)`);
    migrated++;
  } catch (e) {
    console.error(`failed ${name}: ${e.message}`);
    failed++;
  }
}

let verified = 0;
let unverified = 0;
if (!dryRun && migratedAt.size > 0) {
  // KV list отдаёт expiration и metadata; даём API время на согласование.
  await new Promise((resolve) => setTimeout(resolve, 2_000));
  let after;
  try {
    after = await listKeys();
  } catch (e) {
    console.error(`verification failed: ${e.message}`);
    unverified = migratedAt.size;
  }
  if (after) {
    const byName = new Map(after.map((entry) => [entry.name, entry]));
    for (const [name, createdAtMs] of migratedAt) {
      const entry = byName.get(name);
      const expiration = Number(entry?.expiration);
      const expected = Math.floor(createdAtMs / 1000) + TTL_SECONDS;
      if (
        entry &&
        typeof entry.metadata?.createdAtMs === "number" &&
        Number.isFinite(expiration) &&
        Math.abs(expiration - expected) <= 5
      ) {
        verified++;
      } else {
        console.warn(
          `not verified ${name}: expiration=${entry?.expiration ?? "—"}, ` +
            `createdAtMs=${entry?.metadata?.createdAtMs ?? "—"}, expected≈${expected}`,
        );
        unverified++;
      }
    }
  }
}

console.log(
  `${dryRun ? "Dry run: " : ""}${migrated} renewed, ${skipped} skipped, ${failed} failed` +
    (dryRun ? "" : `, ${verified} verified, ${unverified} unverified`),
);
if (failed > 0 || unverified > 0) process.exit(1);
