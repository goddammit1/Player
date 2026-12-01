"use strict";

const crypto = require("node:crypto");

/**
 * Upload proxy for the Yandex API Gateway.
 *
 * The gateway's HTTP integration to Cloudflare has no retry and its pooled
 * upstream connections can stall for 30-49 s when packets are lost on the
 * Yandex Cloud -> Cloudflare path. This function buffers the gzip body,
 * forwards it to the Worker over Node's HTTP/1.1 fetch (the Undici pool may
 * reuse connections), and retries transient network/5xx failures unless the
 * response carries a positive Retry-After. The Worker still does all
 * validation, KV writes, and rate limiting.
 */

const DEFAULT_TARGET =
  "https://player-share-server.player-share-server.workers.dev/api/p";
/** Eight short attempts fit the gateway's 30 s budget with headroom. */
const ATTEMPTS = 8;
/**
 * A healthy upload responds in <1 s. Waiting 12 s on a lossy attempt only
 * delays the retry; 3 s detects a stalled attempt and starts a new attempt.
 */
const ATTEMPT_TIMEOUT_MS = 3_000;
/** Only transient upstream failures are retried. 4xx and 429 are passed through. */
const RETRYABLE_STATUSES = new Set([502, 503, 504]);

function getHeader(event, name) {
  const headers = event.headers || {};
  const wanted = name.toLowerCase();
  for (const [key, value] of Object.entries(headers)) {
    if (key.toLowerCase() !== wanted) continue;
    return Array.isArray(value) ? value.join(",") : String(value);
  }
  return undefined;
}

/**
 * The gateway puts the real client address into requestContext.identity.sourceIp.
 * Never trust a client-supplied X-Forwarded-For for the rate-limit key; only
 * use it as a fallback when the gateway did not provide the field.
 */
function sourceIp(event) {
  const identity = event.requestContext && event.requestContext.identity;
  if (identity && typeof identity.sourceIp === "string" && identity.sourceIp.trim()) {
    return identity.sourceIp.trim();
  }
  const forwarded = getHeader(event, "x-forwarded-for");
  if (forwarded) {
    const values = forwarded.split(",");
    const last = values[values.length - 1].trim();
    if (last) return last;
  }
  return "";
}

function retryAfterSeconds(value) {
  if (!value) return null;
  const seconds = Number(value);
  if (Number.isFinite(seconds)) return Math.max(0, seconds);
  const date = Date.parse(value);
  if (Number.isNaN(date)) return null;
  return Math.max(0, Math.ceil((date - Date.now()) / 1000));
}

function json(statusCode, body, headers = {}) {
  return {
    statusCode,
    headers: { "content-type": "application/json; charset=utf-8", ...headers },
    body: JSON.stringify(body),
    isBase64Encoded: false,
  };
}

exports.handler = async function (event) {
  // Diagnostic mode is opt-in via the function environment. It returns event
  // metadata only and never forwards the body or exposes the gateway token.
  if (process.env.DIAGNOSTIC === "1") {
    const safeHeaders = {};
    for (const [key, value] of Object.entries(event.headers || {})) {
      if (key.toLowerCase() === "x-gateway-token") continue;
      safeHeaders[key] = value;
    }
    return json(200, {
      method: event.httpMethod,
      sourceIp: sourceIp(event),
      isBase64Encoded: !!event.isBase64Encoded,
      bytes: Buffer.byteLength(
        event.body || "",
        event.isBase64Encoded ? "base64" : "utf8",
      ),
      headers: safeHeaders,
    });
  }

  if ((event.httpMethod || "").toUpperCase() !== "POST") {
    return json(405, { error: "Method not allowed" }, { allow: "POST" });
  }

  const token = (process.env.GATEWAY_TOKEN || "").trim();
  if (!token) {
    console.error("GATEWAY_TOKEN is not configured");
    return json(
      503,
      { error: "Upload proxy is not configured" },
      { "retry-after": "60" },
    );
  }

  const ip = sourceIp(event);
  if (!ip) {
    console.error("client IP is missing in the gateway event");
    return json(
      503,
      { error: "Upload proxy could not determine the client" },
      { "retry-after": "30" },
    );
  }

  const body = event.isBase64Encoded
    ? Buffer.from(event.body || "", "base64")
    : Buffer.from(event.body || "", "utf8");
  const contentType = getHeader(event, "content-type") || "application/gzip";
  const target = (process.env.WORKER_UPLOAD_URL || DEFAULT_TARGET).trim();
  // One id per publication; all retries reuse it. A separate publication
  // gets a new id even when its gzip bytes are identical.
  const uploadId = crypto.randomBytes(16).toString("hex");

  let lastResponse = null;
  let attemptsMade = 0;
  for (let attempt = 1; attempt <= ATTEMPTS; attempt++) {
    attemptsMade = attempt;
    const started = Date.now();
    try {
      const res = await fetch(target, {
        method: "POST",
        headers: {
          "content-type": contentType,
          "x-real-remote-address": ip,
          "x-gateway-token": token,
          "x-upload-id": uploadId,
          "x-upload-attempt": String(attempt),
          accept: "application/json",
        },
        body,
        signal: AbortSignal.timeout(ATTEMPT_TIMEOUT_MS),
      });
      const text = await res.text();
      const headers = { "x-share-upload-attempts": String(attempt) };
      const retryAfter = res.headers.get("retry-after");
      if (retryAfter) headers["retry-after"] = retryAfter;
      const shareError = res.headers.get("x-share-error");
      if (shareError) headers["x-share-error"] = shareError;
      const responseType = res.headers.get("content-type");
      if (responseType) headers["content-type"] = responseType;
      // A configuration 503 is marked no-store by the Worker. The proxy must
      // not let it become cacheable in a browser or an intermediate layer.
      const cacheControl = res.headers.get("cache-control");
      if (cacheControl) headers["cache-control"] = cacheControl;
      const result = {
        statusCode: res.status,
        headers,
        body: text,
        isBase64Encoded: false,
      };
      console.log(
        JSON.stringify({
          event: "upload_proxy",
          attempt,
          status: res.status,
          ms: Date.now() - started,
          bytes: body.length,
        }),
      );
      const wait = retryAfterSeconds(retryAfter);
      const honorRetry = wait !== null && wait > 0;
      if (RETRYABLE_STATUSES.has(res.status) && !honorRetry && attempt < ATTEMPTS) {
        lastResponse = result;
        continue;
      }
      return result;
    } catch (error) {
      console.log(
        JSON.stringify({
          event: "upload_proxy",
          attempt,
          error: String(error),
          ms: Date.now() - started,
          bytes: body.length,
        }),
      );
    }
  }

  if (lastResponse) {
    lastResponse.headers["x-share-upload-attempts"] = String(attemptsMade);
    return lastResponse;
  }
  return json(
    503,
    { error: "Upload is temporarily unavailable" },
    { "retry-after": "30", "x-share-upload-attempts": String(attemptsMade || ATTEMPTS) },
  );
};
