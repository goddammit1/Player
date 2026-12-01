# Upload proxy (Yandex Cloud Function)

`POST /api/p` goes through this function instead of the gateway's HTTP
integration. The function buffers the gzip body, sends it to the Worker over a
fresh HTTP/1.1 connection, and retries transient failures.

## Why

The Yandex Cloud -> Cloudflare path loses packets (TCP MTR: 6.3–12.5% at
Cloudflare hops). The gateway's HTTP integration has no retry; its pooled
upstream connections stalled for 30–49 s on 71–166 KB POSTs. Direct Worker
uploads are unreachable in the target network without VPN; where reachable
(host with VPN, other networks) they were fast. The gateway is the only public
entry, and the issue is the network path, not the Worker or gateway buffering.

## Flow

```
client -> Yandex API Gateway POST /api/p -> Cloud Function -> Worker /api/p
```

The function:

- takes the real client address from `requestContext.identity.sourceIp`;
- sends `X-Real-Remote-Address`, `X-Gateway-Token`, a random 32-hex
  `X-Upload-Id` (one per invocation) and `X-Upload-Attempt` to the Worker;
- retries up to 8 times, 3 s per attempt (24 s worst case), on network
  errors/timeouts and `502`/`503`/`504` without a positive `Retry-After`;
- passes `400`/`413`/`415`/`429` and any `5xx` with a positive
  `Retry-After` through immediately, preserving `x-share-error` and
  `cache-control` (including `no-store` on configuration errors);
- returns `503` with `Retry-After` only if every attempt fails;
- uses Node's HTTP/1.1 fetch; the Undici pool may reuse connections between
  attempts.

The function timeout is 28 s and the gateway execution timeout is 30 s; the
client's receive timeout is 60 s. `X-Upload-Attempt` is diagnostic; the Worker
uses a Durable Object (`UploadAdmission`, one per client IP + publication id)
to charge the client's 20 publications/min once per publication and counts
every attempt against the global 200/min Worker budget.

## Idempotency

The Worker is content-addressed: the snapshot id is the SHA-256 of the
canonical sanitized JSON. The function retries the exact same gzip buffer, so a
retry after a lost response returns the existing id and does not write a second
snapshot (`saveSnapshot` returns `written: false`; covered by
`test/storage.test.ts`). No separate `Idempotency-Key` KV mapping is needed for
this path, and avoiding it keeps one KV write per unique publication.

Each function invocation creates one random 32-hex `X-Upload-Id` and reuses it
for all retries. The Worker routes every attempt to one Durable Object keyed by
`client IP + id`: it checks the client limiter once, stores the allow/deny
decision for two minutes, and returns it to parallel and later attempts. A lost
`429` is therefore replayed instead of turning into a free retry. Two separate
publications, even with identical gzip bytes, get different ids and charge
twice. A direct client cannot spoof the id because the Worker trusts it only
when `X-Gateway-Token` matches `GATEWAY_TOKEN`.

## Monitoring

Each attempt logs JSON `{event:"upload_proxy", attempt, status|error, ms, bytes}`.
`bytes` is the compressed snapshot size; no title, body, IP or token is logged.
After a week of real traffic, compare the `bytes` distribution: if p95 stays
below ~64 KB, the current proxy is sufficient; if 71–166 KB uploads are common,
move the backend to a VPS/Yandex host outside the lossy Cloudflare path instead
of adding chunking.

## Deploy

Prerequisites: `yc` on PATH, an existing `player-share-gw` with
`gateway_token` set, and `GATEWAY_TOKEN` already configured in the Worker.

```powershell
$env:Path = "C:\Users\goddammit\yandex-cloud\bin;$env:Path"
cd share-server
.\scripts\deploy-upload-proxy.ps1
```

The script creates/reuses `player-share-upload-sa` and `player-share-upload`,
deploys a new version with the gateway token and Worker URL, grants
`functions.functionInvoker`, and updates the gateway spec with the function and
service-account ids. It never prints the token.

## Local check

```bash
node --check upload-proxy/index.js
npm run test:upload-proxy
```

`test.js` covers `Retry-After: 60` and `Retry-After: 5` (one call, no
retry), `Cache-Control: no-store` forwarding from a configuration `503`,
a 502 plus seven network errors (8 attempts,
`x-share-upload-attempts: 8`), 429 passthrough, the random `X-Upload-Id`
reused across retries, and different ids for separate handler calls. The
function has no dependencies; `index.js` and `package.json` are zipped as the
version source.
