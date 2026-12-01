"use strict";

const assert = require("node:assert/strict");
const { handler } = require("./index");

process.env.GATEWAY_TOKEN = "test-token";
process.env.WORKER_UPLOAD_URL = "https://worker.test/api/p";

const body = Buffer.from("proxy-test-body");
const event = {
  httpMethod: "POST",
  headers: { "content-type": "application/gzip" },
  requestContext: { identity: { sourceIp: "203.0.113.7" } },
  body: body.toString("base64"),
  isBase64Encoded: true,
};

function reply(status, headers = {}, text = "") {
  return new Response(text, { status, headers });
}

async function main() {
  let calls = 0;
  global.fetch = async () => {
    calls++;
    return reply(
      503,
      {
        "retry-after": "60",
        "x-share-error": "public-base-url",
        "cache-control": "no-store",
      },
      '{"error":"Sharing is not configured"}',
    );
  };
  let res = await handler(event);
  assert.equal(calls, 1, "a positive Retry-After must not be retried");
  assert.equal(res.statusCode, 503);
  assert.equal(res.headers["retry-after"], "60");
  assert.equal(res.headers["x-share-error"], "public-base-url");
  assert.equal(res.headers["cache-control"], "no-store");
  assert.equal(res.headers["x-share-upload-attempts"], "1");

  calls = 0;
  global.fetch = async () => {
    calls++;
    return reply(503, { "retry-after": "5" }, '{"error":"short retry"}');
  };
  res = await handler(event);
  assert.equal(calls, 1, "a positive Retry-After must be returned, not retried");
  assert.equal(res.statusCode, 503);
  assert.equal(res.headers["retry-after"], "5");
  assert.equal(res.headers["x-share-upload-attempts"], "1");

  calls = 0;
  const retryIds = [];
  global.fetch = async (_url, init) => {
    calls++;
    retryIds.push(init.headers["x-upload-id"]);
    if (calls === 1) return reply(502, {}, '{"error":"bad gateway"}');
    throw new Error("network");
  };
  res = await handler(event);
  assert.equal(calls, 8);
  assert.equal(res.statusCode, 502);
  assert.equal(res.headers["x-share-upload-attempts"], "8");
  assert.equal(new Set(retryIds).size, 1, "retries must reuse the upload id");
  assert.match(retryIds[0], /^[0-9a-f]{32}$/);

  calls = 0;
  global.fetch = async () => {
    calls++;
    return reply(429, { "retry-after": "60" }, '{"error":"rate limited"}');
  };
  res = await handler(event);
  assert.equal(calls, 1, "429 must be passed through without retry");
  assert.equal(res.statusCode, 429);
  assert.equal(res.headers["retry-after"], "60");

  const uploadIds = [];
  global.fetch = async (_url, init) => {
    calls++;
    uploadIds.push(init.headers["x-upload-id"]);
    return reply(201, { "content-type": "application/json" }, '{"id":"ok"}');
  };
  res = await handler(event);
  assert.equal(res.statusCode, 201);
  assert.match(uploadIds[0], /^[0-9a-f]{32}$/);

  res = await handler(event);
  assert.equal(res.statusCode, 201);
  assert.equal(uploadIds.length, 2);
  assert.notEqual(uploadIds[0], uploadIds[1], "separate publications need separate ids");

  console.log("upload proxy tests passed");
}

main().catch((error) => {
  console.error(error);
  process.exit(1);
});
