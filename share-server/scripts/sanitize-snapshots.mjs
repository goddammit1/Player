#!/usr/bin/env node
// Очищает ранее опубликованные снимки от временных полей источника
// (SoundCloud `trackAuthorization` / `track_authorization`).
//
// ID снимка не меняется: ссылки продолжают работать. Срок жизни сохраняется
// по фактическому `expiration` из KV. Metadata получает `sanitized: true`,
// поэтому боевой Worker не тратит CPU на повторную очистку при выдаче.
//
// Если до истечения осталось меньше окна записи KV, снимок не перезаписывается:
// продлевать чужой срок нельзя, а очистка на чтении уже активна. После очистки
// повторная публикация того же содержимого может создать новый ID — старые
// ссылки при этом остаются рабочими.
//
// Нужны переменные окружения:
//   CLOUDFLARE_API_TOKEN  — токен с правом Workers KV Storage Write
//   CLOUDFLARE_ACCOUNT_ID — id аккаунта
//   KV_NAMESPACE_ID       — необязательно; иначе берётся из wrangler.jsonc
//
// Запуск:
//   node scripts/sanitize-snapshots.mjs --dry-run
//   node scripts/sanitize-snapshots.mjs

import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";
import { createHash } from "node:crypto";
import { gunzipSync, gzipSync } from "node:zlib";

const API = "https://api.cloudflare.com/client/v4";
const PRIVATE_KEYS = new Set(["trackAuthorization", "track_authorization"]);
const WRITE_WINDOW_SECONDS = 60;
const dryRun = process.argv.includes("--dry-run");

const token = process.env.CLOUDFLARE_API_TOKEN;
const accountId = process.env.CLOUDFLARE_ACCOUNT_ID;
if (!token || !accountId) {
  console.error("Set CLOUDFLARE_API_TOKEN and CLOUDFLARE_ACCOUNT_ID.");
  process.exit(1);
}

const here = dirname(fileURLToPath(import.meta.url));
const namespaceId =
  process.env.KV_NAMESPACE_ID ?? readNamespaceId(join(here, "..", "wrangler.jsonc"));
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

async function writeValue(key, bytes, metadata, expiration) {
  const form = new FormData();
  form.append("value", new Blob([bytes], { type: "application/octet-stream" }), "value");
  form.append("metadata", JSON.stringify(metadata));
  // Только абсолютный срок: нельзя незаметно заменить оставшиеся секунды
  // новыми 180 днями. Слишком короткий срок обрабатывается до вызова.
  const query = new URLSearchParams({ expiration: String(expiration) });
  const res = await fetch(
    `${API}/accounts/${accountId}/storage/kv/namespaces/${namespaceId}/values/${encodeURIComponent(key)}?${query}`,
    { method: "PUT", headers: { Authorization: `Bearer ${token}` }, body: form },
  );
  if (!res.ok) throw new Error(`PUT ${key} → ${res.status}: ${await res.text()}`);
}

function sortKeys(value) {
  if (Array.isArray(value)) return value.map(sortKeys);
  if (value && typeof value === "object") {
    return Object.fromEntries(
      Object.keys(value)
        .sort()
        .map((key) => [key, sortKeys(value[key])]),
    );
  }
  return value;
}

function stripPrivate(value, stats) {
  if (Array.isArray(value)) return value.map((item) => stripPrivate(item, stats));
  if (value && typeof value === "object") {
    const out = {};
    for (const [key, item] of Object.entries(value)) {
      if (PRIVATE_KEYS.has(key)) {
        stats.removed++;
        continue;
      }
      out[key] = stripPrivate(item, stats);
    }
    return out;
  }
  return value;
}

function canonicalBytes(payload) {
  return Buffer.from(JSON.stringify(sortKeys(payload)), "utf8");
}

const keys = (await listKeys()).filter((entry) => entry.name.startsWith("p:"));
let cleaned = 0;
let skipped = 0;
let failed = 0;
const expected = new Map();

for (const entry of keys) {
  const { name, metadata } = entry;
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

  let payload;
  try {
    payload = JSON.parse(gunzipSync(Buffer.from(bytes)).toString("utf8"));
  } catch (e) {
    console.error(`failed ${name}: ${e.message}`);
    failed++;
    continue;
  }

  const stats = { removed: 0 };
  const sanitized = stripPrivate(payload, stats);
  const tracks = sanitized?.playlist?.tracks?.length ?? 0;
  if (stats.removed === 0 && metadata?.sanitized === true) {
    skipped++;
    continue;
  }

  const expiration = Number(entry.expiration);
  const now = Math.floor(Date.now() / 1000);
  const remaining = expiration - now;
  if (!Number.isFinite(expiration) || remaining <= WRITE_WINDOW_SECONDS) {
    console.warn(
      `skip ${name}: expires in ${Number.isFinite(expiration) ? remaining : "—"}s; ` +
        `read-time cleanup remains active`,
    );
    skipped++;
    continue;
  }

  if (dryRun) {
    console.log(
      `would clean ${name}: removed=${stats.removed}, tracks=${tracks}, ` +
        `sanitized=${metadata?.sanitized === true}, remaining=${remaining}s`,
    );
    cleaned++;
    continue;
  }

  const canonical = canonicalBytes(sanitized);
  const sha = createHash("sha256").update(canonical).digest("hex");
  const nextMetadata = {
    ...(metadata ?? {}),
    sha,
    sanitized: true,
  };
  try {
    await writeValue(name, gzipSync(canonical), nextMetadata, expiration);
    expected.set(name, { sha, expiration });
    console.log(`cleaned ${name}: removed=${stats.removed}, tracks=${tracks}`);
    cleaned++;
  } catch (e) {
    console.error(`failed ${name}: ${e.message}`);
    failed++;
  }
}

let verified = 0;
let unverified = 0;
if (!dryRun && expected.size > 0) {
  await new Promise((resolve) => setTimeout(resolve, 2_000));
  let after;
  try {
    after = await listKeys();
  } catch (e) {
    console.error(`verification failed: ${e.message}`);
    unverified = expected.size;
  }
  if (after) {
    const byName = new Map(after.map((entry) => [entry.name, entry]));
    for (const [name, want] of expected) {
      const entry = byName.get(name);
      let noPrivate = false;
      // KV отдаёт значение с задержкой после записи: первые чтения могут
      // вернуть прежний gzip. Проверяем до минуты.
      for (let attempt = 0; attempt < 12 && !noPrivate; attempt++) {
        if (attempt > 0) await new Promise((resolve) => setTimeout(resolve, 5_000));
        try {
          const bytes = await readValue(name);
          if (bytes !== null) {
            const stats = { removed: 0 };
            stripPrivate(JSON.parse(gunzipSync(Buffer.from(bytes)).toString("utf8")), stats);
            noPrivate = stats.removed === 0;
          }
        } catch {
          noPrivate = false;
        }
      }
      const expiration = Number(entry?.expiration);
      const expirationKept =
        !Number.isFinite(want.expiration) ||
        (Number.isFinite(expiration) && Math.abs(expiration - want.expiration) <= 5);
      if (entry?.metadata?.sanitized === true && entry?.metadata?.sha === want.sha && noPrivate && expirationKept) {
        verified++;
      } else {
        console.warn(
          `not verified ${name}: sanitized=${entry?.metadata?.sanitized}, ` +
            `sha=${entry?.metadata?.sha === want.sha}, noPrivate=${noPrivate}, ` +
            `expiration=${entry?.expiration ?? "—"} (was ${want.expiration || "—"})`,
        );
        unverified++;
      }
    }
  }
}

console.log(
  `${dryRun ? "Dry run: " : ""}${cleaned} cleaned, ${skipped} skipped, ${failed} failed` +
    (dryRun ? "" : `, ${verified} verified, ${unverified} unverified`),
);
if (failed > 0 || unverified > 0) process.exit(1);
