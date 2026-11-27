# omniroute-deploy — patched OmniRoute (v3.8.51) on this host

Public URL: **https://34-131-117.234.nip.io/omni** (replaces 9Router)
Upstream source: `github.com/diegosouzapw/OmniRoute` @ `152d951`, + 23 patches from this repo.

## Layout
| Path | What |
|---|---|
| `/opt/omniroute-deploy/` | git clone of the deploy repo (compose, patches, scripts) |
| `/opt/omniroute-deploy/.env` | **secrets** — mode 600, never commit |
| `/opt/omniroute-deploy/data/` | SQLite + server.env, **uid 1000** |
| `/opt/omniroute-deploy/cli-tools/` | Qoder CLI provider (`npm ci`) |
| `/opt/omniroute-deploy/src/` | patched upstream tree (build workspace) |

## Services
`omniroute` (app, loopback :20128/:20132) · `omniroute-rerank` (bridge :8790) ·
`omniroute-qdrant` (loopback :6333) · `omniroute-redis` (compose-internal).
nginx is the **only** public entrance. Image: `omniroute:3.8.51-web-omni-src22`.

## Operations
```bash
cd /opt/omniroute-deploy
docker compose ps | logs -f | restart omniroute
docker compose pull && docker compose up -d      # image update
./scripts/build.sh                               # rebuild after patch changes (~40 min)
BASE=https://34-131-117-234.nip.io ./tools/verify-deploy.sh   # post-deploy smoke test
```

## TLS
Let's Encrypt cert for `34-131-117-234.nip.io`, lineage
`/etc/letsencrypt/live/34-131-117-234.nip.io-0001/`, expires **2027-01-13**.
`certbot.timer` is enabled; renewal uses the **webroot** at `/var/www/html`
(served by the plain-HTTP vhost in `/etc/nginx/sites-available/omniroute.conf`).
A deploy hook (`/etc/letsencrypt/renewal-hooks/deploy/reload-nginx.sh`) reloads
nginx after renewal — **do not delete it**, or nginx will keep serving the old cert.

The served chain is **leaf + YE2 + Root YE + Root X2 (4 certs)** and this is
correct — do **not** trim it. Let's Encrypt's newer `YE2` intermediate is
cross-signed via `Root YE -> Root X2 -> Root X1`; browsers that lack the new
`Root YE` in their trust store need that path. Verified:
`openssl verify` passes with all 4, and fails with only leaf+intermediate.

Security headers (HSTS, X-Frame-Options, X-Content-Type-Options, Referrer-Policy)
are set **in nginx**, with `proxy_hide_header` suppressing the app's own copies —
otherwise `add_header` appends and you get duplicate/conflicting headers
(e.g. `X-Frame-Options: DENY` and `SAMEORIGIN` at once).

## Gotchas on this host
- **`data/` must stay uid 1000** — the image runs as `USER=node`. Wrong ownership
  fails silently: `Could not persist secrets … EACCES` and
  `better-sqlite3 (failed), node:sqlite (unavailable)`.
- **`/swapfile` (16 GB) is required.** The host has 15 GB RAM and the source build
  OOMs ("cannot allocate memory") without it. Persisted in `/etc/fstab`.
- Base path is **compiled into the image** as `/omni`. Changing it means re-running
  `./scripts/build.sh` with `OMNIROUTE_BASE_PATH=...`.
- The reranker is reached at `172.24.0.1:8790` (pinned compose subnet `172.24.0.0/16`).

## Known-benign verify-deploy.sh failures
`tools/verify-deploy.sh` reports FAILs on a fresh install that are expected:
- **#5 Qdrant empty** — no memories created yet (`memories` table has 0 rows).
- **#6 "2 migration error lines"** — false positive: grep `migration.*(fail|error)`
  matches the filename `158_call_logs_error_type`; both lines say `Applied:`.
  Real state: 173 applied = 173 shipped.
- **#10 "no active API key"** — no API key has been created yet.

## Serving scheme: HTTP is primary, HTTPS optional
Per operator request, **port 80 serves OmniRoute directly — no forced redirect
to HTTPS**. Port 443 remains available if you prefer it:
- `http://34-131-117-234.nip.io/omni`
- `https://34-131-117-234.nip.io/omni` (still works, cert auto-renews)

To go back to HTTPS-only, restore `location / { return 301 https://$host$request_uri; }`
in the `:80` server block of `/etc/nginx/sites-available/omniroute.conf`.

`.env` settings that MUST stay in sync with this choice:
- `AUTH_COOKIE_SECURE=false` — if this is `true`, browsers refuse to store the
  session cookie on an `http://` origin and **login silently fails**.
- `LIVE_WS_ALLOWED_ORIGINS` must include the `http://` origin, else the live
  WebSocket is rejected with `FORBIDDEN_ORIGIN`.
- `NEXT_PUBLIC_LIVE_WS_PUBLIC_URL` is intentionally **empty** — the client then
  derives `ws://` vs `wss://` from `window.location`, so one setting serves both
  schemes. Do not hardcode it.

nginx sends `Strict-Transport-Security` **only on the HTTPS vhost**; the `:80`
vhost suppresses the app's own HSTS header (`proxy_hide_header`) so a browser
can't cache it and silently force HTTPS.

> ⚠️ Over plain HTTP the dashboard password and every provider API key are sent
> **unencrypted** and can be read or modified by anything on the network path
> (shared Wi‑Fi, ISP, on-path proxy). It is fine for a private/tunneled link;
> on the public internet prefer `https://`.
Upstream's login handler does `window.location.href = "/dashboard"` (and
`/dashboard/onboarding`) instead of using the router, so it bypasses Next's
`basePath` and lands on a bare `/dashboard` -> **nginx 404**. Visible in
`/app/.build/next/static/chunks/*.js`.

Fixed in nginx (`/etc/nginx/sites-available/omniroute.conf`) with 301 redirects
from `/dashboard*` to `/omni/dashboard*`, which survives image rebuilds.
Do not remove that block — if upstream ever fixes it, the redirects are harmless.

## "Not secure" in the browser — what it was
Verified with headless Chromium: `window.isSecureContext === true`, zero
mixed-content violations, zero `http://` subresources, cert validates. The
"Not secure" label came from the `window.location.href="/dashboard"` 404 landing
page, not from TLS. After the redirect fix, no page renders a 404 any more.

If it still shows, check that the browser is not on the bare IP
(`https://34.131.117.234/...`) — the cert is issued only for the hostname
`34-131-117-234.nip.io`, so the IP will always show a name-mismatch warning.