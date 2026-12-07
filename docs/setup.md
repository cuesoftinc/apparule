# Local Setup

## Prerequisites

- [Docker](https://www.docker.com/) & Docker Compose (recommended path)
- For native development: Go 1.26 (`api/common`), Node.js 24 (`web`,
  `api/uploads`), Python 3.12 (`api/segmentation`, `api/commerce`), Flutter
  (`mobile/flutter`)

## Configuration

Never commit secrets — provide configuration via `.env` / environment
variables. Compose reads the root `.env` (copy `.env.example`); its defaults
point every service at the local Postgres, Kafka, Redis and SeaweedFS,
so only a few values matter locally:

| Variable | Used by | Description |
|----------|---------|-------------|
| `CLASSIFIER` / `TEST_MODE` | moderation | The upload gate's model seam (`classifier.siglip:create` is the real model; `fake` only with `TEST_MODE=true`). With no classifier the service refuses to start. The real model also reads `MODEL_CACHE_DIR`, `MODEL_OFFLINE` and `MODEL_THREADS` (`make up-moderation-model`). `MODERATION_URL`, `MODERATION_TIMEOUT_MS`, `MODERATION_VIDEO_TIMEOUT_MS` and `REVIEW_RETENTION_HOURS` are uploads' side (docs/flows/upload-gate.md). |
| `UPLOAD_TICKET_PRIVATE_KEY` / `UPLOAD_TICKET_PUBLIC_KEYS` | common / uploads | The upload-ticket key pair (a local-only pair ships in `.env.example`; `make ticketkey` makes real ones). |
| `GOOGLE_CLIENT_ID` / `GOOGLE_CLIENT_SECRET` | common | A Google OAuth web client. Register `GOOGLE_REDIRECT_URI` (default `http://localhost:3000/api/v1/auth/sso/google/callback`) as an authorized redirect URI. |
| `APPLE_CLIENT_ID` / `APPLE_TEAM_ID` / `APPLE_KEY_ID` / `APPLE_PRIVATE_KEY` / `APPLE_REDIRECT_URI` | common | Sign in with Apple, all five or none: a Services ID, the team id, a Sign in with Apple key id and its PEM, and the registered return URL (default `http://localhost:3000/api/v1/auth/sso/apple/callback`). `APPLE_BUNDLE_IDS` adds native app ids as accepted audiences. `APPLE_AUTH_BASE_URL` points at the local test Apple (`make apple-issuer`). |
| `BREVO_API_KEY` / `BREVO_FROM_EMAIL` / `BREVO_FROM_NAME` | common | Sends the emailed sign-in code. Without a key the request answers `503 email_unavailable`; a local run sets `MAIL_LOG_ONLY=true` to log the code instead (ignored on Cloud Run; the compose stack reads it from `.env`, where the root `.env.example` sets it for local runs). Request limits: `EMAIL_CODE_RESEND_SECONDS`, `EMAIL_CODE_REQUESTER_HOURLY_LIMIT`, `EMAIL_CODE_REQUESTER_DAILY_LIMIT` (one source asking for one address a day, so one source cannot fill the address's daily limit alone), `EMAIL_CODE_EMAIL_HOURLY_LIMIT`, `EMAIL_CODE_EMAIL_DAILY_LIMIT`, `EMAIL_CODE_SOURCE_HOURLY_LIMIT`, `EMAIL_CODE_GLOBAL_HOURLY_LIMIT`. Wrong guesses: `EMAIL_CODE_MAX_ATTEMPTS` (a code is spent after that many) and `EMAIL_CODE_DAILY_FAILURE_LIMIT` (a client binding whose codes took that many wrong guesses in a day tries only codes with none yet; another client's guesses never count against it). Verify calls per hour: `EMAIL_VERIFY_SOURCE_HOURLY_LIMIT` (wrong codes one source may send; right codes cost it nothing) and `EMAIL_VERIFY_GLOBAL_HOURLY_LIMIT` (every call, a high circuit breaker). |
| `TURNSTILE_MODE` / `PLAY_INTEGRITY_MODE` / `APP_ATTEST_MODE` | common | Proof that the emailed-code request comes from a person (Cloudflare Turnstile on web) or the genuine app (Google Play Integrity on Android, Apple App Attest on iPhone): `off`, `monitor` (checks and logs, never refuses) or `enforce`. The compose stack and `.env.example` leave all three `off`, so local sign-in needs no keys; an unset mode is `off` off Cloud Run and stops the server from starting on it, as does any platform in `enforce` on Cloud Run without `REDIS_HOST`. All three move to `enforce` together at launch. `monitor` and `enforce` need `TURNSTILE_SECRET_KEY` (and `NEXT_PUBLIC_TURNSTILE_SITE_KEY` at web build time), `PLAY_INTEGRITY_SERVICE_ACCOUNT`, `APP_ATTEST_APP_ID`; `TURNSTILE_HOSTNAMES` (hosts the widget may run on; default the host of `WEB_URL`), `PLAY_INTEGRITY_PACKAGE_NAME` (default `io.cuesoft.apparule`), `APP_ATTEST_ENVIRONMENT` (`production` by default, `development` for a debug build) and `HUMAN_PROOF_SOURCE_HOURLY_LIMIT` (checks and challenges one source may spend an hour, 120) are optional; `TURNSTILE_VERIFY_URL` points tests at a local stand-in and is refused on Cloud Run. See the deploy runbook, section 3.4. |
| `TRUSTED_PROXY_HOPS` | common | How many proxies sit in front of the service, so a direct caller's address can be read from `X-Forwarded-For`. `0` locally (compose sets it). On Cloud Run it must be at least 1 and equal to the real hop count (`1`: Cloud Run's own front end, no load balancer): the server refuses to start without it, since every caller would otherwise share one source and the per-source limits (SSO starts, 20 code requests an hour, verify calls) would be one limit for everyone. Elsewhere the server logs a warning when it is unset, and the Helm chart refuses to render without `services.common.env.TRUSTED_PROXY_HOPS`. The IaC that deploys the service sets it. The web app has the same variable for itself (proxies in front of the web server; the value on Firebase App Hosting is not documented, so it is read from a real request after a deploy, see the deploy runbook, and the web proxy logs an error when the address it reads looks like a Google or internal one). It is unset (so `0`, no address forwarded) outside Cloud Run, and on Cloud Run the web app refuses to start without it (and without a valid `CLIENT_ADDRESS_SECRET`). |
| `CLIENT_ADDRESS_SECRET` | common, web | One random secret (`openssl rand -base64 48`) shared by common and the web app. The web app's `/api/v1` proxy reaches common through its own egress, so it sends the caller's address in `X-Apparule-Client`, signed with this secret, and common believes the address only when the signature is valid; a direct caller cannot write one. Required on Cloud Run for common (32 characters or more; the server refuses to start without it) and set on the web app next to its `TRUSTED_PROXY_HOPS`: on Cloud Run the web app refuses to start with fewer than 32 characters, and at start asks common (`GET /api/v1/auth/client-address`) whether it accepts the secret and refuses to start when common says no (a common that does not answer only draws a warning, and a secret that differs shows later as a `client address not verified` warning in common's logs); optional elsewhere (compose and the Helm chart need neither). |
| `JWT_SECRET` / `SESSION_SECRET` | common | Random secrets that sign the session JWT and seal the session cookie (`openssl rand -base64 48`). On Cloud Run each must be 32 characters or more and they must differ, or the server refuses to start. |
| `WEB_URL` | common | The web origin: sign-in redirect target and the cookie origin check. |
| `APP_RETURN_URLS` | common | Exact mobile sign-in return URLs (default `apparule://app`). |
| `GOOGLE_CLOUD_PROJECT` | commerce | The FCM push project. |
| `PAYSTACK_SECRET_KEY` / `PAYSTACK_PUBLIC_KEY` | common, commerce | Paystack test keys. Empty: checkout is off and commerce runs notify-only. |
| `BREVO_*` | commerce | Optional email delivery. |
| `CORS_ORIGINS` | common, uploads | Browser origins allowed. |
| `NEXT_PUBLIC_EDITION` | web (build) | `open-source` appends the open-source sections (developers, self-host, FAQ, community, final call to action) after the landing and adds their nav and footer links; unset or any other value is the commercial edition (apparule.com). Compose builds `open-source` by default. |

Each service's `.env.example` lists its full set (names follow
system-design.md §10.3).

## Quick start (Docker)

```bash
cp .env.example .env
make up        # build + start the whole stack
make logs      # follow logs
make down      # stop and remove
```

- Web: http://localhost:3000, sign in with Google (redirect flow)
- API (common): http://localhost:8080 — `/health`, `/ready`
- Uploads: http://localhost:8082 · Segmentation: :8081 · Commerce: :8083 · Moderation: :8084
- S3 (SeaweedFS): :8333 ·
  Kafka: localhost:9094 · Postgres: :5432

The web reaches the API through its `/api/v1` proxy, so the browser only
ever talks to :3000. `NEXT_PUBLIC_*` values are inlined into the web image at
build time, so `make up` rebuilds the web image when they change. One
landing serves both editions: the open-source deployment (apparule.cuesoft.io)
builds with `NEXT_PUBLIC_EDITION=open-source`, apparule.com leaves it unset.

`make seed-local` fills the running stack with an international synthetic
seed: 15 designers and 25 shoppers across Africa, the UK and Europe, North
America and the Middle East and Asia, posts priced in each designer's own
currency, follows, likes, multilingual comments, saved looks, measurements and
orders in every state. The photographs are about 66 MB, so they are not in
git: run `make seed-images` once to copy them into `dev/seed/images` from
`SEED_IMAGES_SRC` (default `~/work/apparule-seed-intl/images`). The seed is
for the `owner-walk@apparule.test` user and for any other account already
signed in (the sign-in code is in `docker compose logs common | grep 'mail
stub'`). It refuses any target but the local stack, removes the earlier seed
accounts, and is safe to rerun. A post whose photograph is missing is skipped
and listed in the output. Phones load images from presigned URLs, so set
`STORAGE_ENDPOINT=<this machine's LAN address>:8333` in `.env` first (the
target warns when it is not).

For the web alone on fixtures (no backend), build with
`NEXT_PUBLIC_TEST_MODE=true`: the app runs on its in-app mock server.

## Running natively (without Docker)

Run the infrastructure from compose (`make deps-up`), then start each
service from the repo root. A service's `.env` is copied from its
`.env.example` when it is missing.

```bash
make run-common         # :8080
make jobs JOB=captures  # one sweep
make run-uploads        # :8082
make run-segmentation   # :8081
make run-commerce       # :8083
make run-moderation     # :8084 (the upload gate; the deterministic fake under TEST_MODE)
make run-web            # :3000
make run-mobile
```

## Tests

```bash
make verify              # every service
make verify-common       # includes the RLS integration suite (embedded Postgres)
make verify-uploads
make verify-segmentation
make verify-commerce
make verify-moderation
make verify-web
```

## Docs site

The docs in this folder are published with GitBook's Git Sync. Two files at
the repository root configure it: `gitbook-docs.yaml` names the site and
maps its space to the repository, and `.gitbook.yaml` points that space at
`docs/`, with `overview.md` as the first page and `SUMMARY.md` as the
navigation.
