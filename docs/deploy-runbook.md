# Deploy Runbook, GCP + Managed Data Services

> For the person deploying Apparule to a GCP project with managed
> Postgres, Valkey and Kafka services. It turns [deployment.md](deployment.md) and the
> [system design](system-design.md) §10 into steps. Everything in the repo
> is ready; the steps below are the parts only an account owner can do.
> Work through them in order: each part lists what to create and the exact
> names and values the code expects.

## 0. Read first: merging this branch changes the live website

The website rides **Firebase App Hosting rollouts from `main`**. After this
branch merges, App Hosting rebuilds `web/`, and how it behaves depends on
one build variable:

- **`NEXT_PUBLIC_TEST_MODE=true`**: the site runs on its built-in mock API,
  exactly as today. **Keep this set until the backend is deployed (§9).**
- **Unset**: the site signs in with Google through the API and calls the
  real API. If the API or the Google client config isn't there yet, sign-in
  and every dashboard screen fail.

So: merge, check the site still works in TEST_MODE, and only remove the
flag in §9. The Flutter app stays on its fake repositories until its
remote set ships.

One landing serves both deployments. **`NEXT_PUBLIC_EDITION=open-source`**
(build variable) appends the open-source sections after the landing on
apparule.cuesoft.io; apparule.com leaves it unset and shows the landing alone.
A build variable is read at build time, so changing it needs a new rollout.
The edition also picks the host every canonical, sitemap entry, link card, JSON-LD
node and `/llms.txt` link names. apparule.com is crawlable and in the sitemap
(owner, 17 Dec 2026: search and sharing no longer wait for the App Store link,
which supersedes spec C85 decision 3); `robots.txt` refuses every other host
(staging, previews, localhost), and those hosts also send `X-Robots-Tag: noindex`.

## 1. What runs where

| Unit                                                      | Runs on                                                   | Image / source                      | Notes                                                                                                                                                     |
| --------------------------------------------------------- | --------------------------------------------------------- | ----------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `web`                                                     | Firebase App Hosting                                      | `web/` from `main`                  | Proxies `/api/v1/*` to `apparule-api-common` (no load balancer, no browser CORS); uploads is reached at its `run.app` URL                                 |
| `apparule-api-common`                                     | Cloud Run service                                         | `cuesoft/apparule-api-common`       | Go. The only Postgres client; receives Paystack webhooks. Serves the `/internal/jobs/<name>` sweeps. Kafka consumers + outbox run while an instance is up |
| `apparule-api-uploads`                                    | Cloud Run service                                         | `cuesoft/apparule-api-uploads`      | Node upload gateway (`POST /api/v1/uploads`)                                                                                                              |
| `apparule-api-segmentation`                               | Cloud Run service                                         | `cuesoft/apparule-api-segmentation` | Python, MediaPipe. Kafka only; reached only by settle calls                                                                                               |
| `apparule-api-commerce`                                   | Cloud Run service                                         | `cuesoft/apparule-api-commerce`     | Python. Paystack, FCM, Brevo. Kafka only                                                                                                                  |
| `apparule-api-moderation`                                 | Cloud Run service                                         | `cuesoft/apparule-api-moderation`   | Python. The upload gate (docs/flows/upload-gate.md). No Kafka, no database; called only by uploads. Refuses to start without a classifier                 |
| `apparule-api-realtime` | Cloud Run service (flag `realtime`) | `cuesoft/apparule-api-realtime` | Node WebSocket gateway on 8086 (`/v1/socket`, `/health`, `/ready`). No database; reads Redis pub/sub. See §6.2 |
| `apparule-{captures,orders,payments,reconcile,retention}` | Cloud Scheduler jobs                                      | n/a                                 | `POST /internal/jobs/<name>` on `apparule-api-common` with an OIDC token; created paused until the handlers are deployed                                  |
| Postgres, Valkey                                          | a managed Postgres instance and a managed Valkey instance | n/a                                 | database `apparule`; keys `apparule:*`                                                                                                                    |
| Kafka                                                     | a shared managed Kafka service                            | n/a                                 | shared with the sibling products (X-11); SASL user `apparule` with topic ACLs                                                                             |
| Object storage                                            | your storage bucket                                       | n/a                                 | prefix `apparule/stg/`; media by signed URL only                                                                                                          |

Images are built and deployed to staging by `.github/workflows/release.yml` on every merge
to `main` that touches `api/**`, and the same digests reach production through
`.github/workflows/release-production.yml` on a published release (§8). **Your infrastructure code creates the
resources; the workflows only swap their image digests.**

### 1.1 Everything scales to zero

No service runs while nobody uses the app (S-9 as amended). Kafka needs a
running consumer, and Cloud Run starts one only for an HTTP request, so each
service that publishes settles the one that consumes with
`POST /internal/settle`, which that service answers only after it has handled
what is waiting for it:

```
app/browser → common (creates the capture session) → uploads (photos)
uploads ──capture.uploaded──▶ Kafka, then settles common
common ──capture.ready on cuelabs.requests──▶ Kafka, then settles segmentation
segmentation ──capture.measured on cuelabs.results──▶ Kafka, drained by common's settle
(commerce works the same way for orders, webhooks, payouts and notifications)
```

CPU is allocated only while a request is in flight (no always-on instance,
worker pool or Cloud Run job), so nothing runs after a response: `common`
publishes its outbox before it answers, and each consumer drains inside a
settle (deployment.md §4). `common`'s settle also drains its own consumers
after settling downstream, so a result is applied in the same call. Cloud Run
retires an idle instance after about 15 minutes. The `captures` sweep is the
safety net: every minute (staging: every 15 minutes) it re-sends an overdue
capture once, then runs a settle (drain, publish, settle segmentation and
commerce). The first capture after a quiet period takes longer (cold start,
MediaPipe load, consumer-group join); later ones take a few seconds.

## 2. Google sign-in and push

Sign-in is Google, Apple, an emailed code or a phone code. `common` runs every flow itself (flows/auth.md
§2), so no Firebase web config is involved.

1. **Google Cloud → APIs & Services → Credentials → OAuth client ID (Web
   application).** Add the authorized redirect URI
   `https://apparule.cuesoft.io/api/v1/auth/sso/google/callback` (the web
   origin, because the browser reaches the API through the web proxy). Note
   the client ID and secret for §6.
2. **OAuth consent screen**: scopes `openid`, `email`, `profile`.
3. **Cloud Messaging**: enable the Firebase Cloud Messaging API (V1);
   `commerce` sends with its service account (§5), so no server key.
4. For the Flutter app: sign-in uses the same API flow, so no Firebase
   config is needed for it; set the flavor's `API_URL` to the same host
   as the redirect URI in step 1 (the sign-in state cookie must reach the
   callback). Push needs the flavor's Firebase project values, not
   `flutterfire configure` output (§9.3 steps 1 to 3).

`common` needs no service-account JSON for sign-in.

### 2.1 Sign in with Apple (web and the iPhone and iPad sheet)

`common` runs both Apple flows itself (flows/auth.md, Sign in with Apple): the
web page flow with a Services ID, and the store app's system sheet with the
app's bundle id.
One Sign in with Apple key signs the client secret for both, which Apple
accepts only when the Services ID and the key are grouped under the app's App
ID. These steps are done by a person in the Apple Developer account of team
`NRV8VYHXC8` (Certificates, Identifiers & Profiles); no API does them.

1. **Identifiers → App IDs → `io.cuesoft.apparule`.** Turn on the Sign in
   with Apple capability and choose **Enable as a primary App ID**. Save; Apple
   then invalidates the App Store distribution profile, so the next archive
   (automatic signing) makes a new one carrying
   `com.apple.developer.applesignin`. The archive step fails while the
   entitlement is missing (mobile-release.md §1).
2. **Identifiers → Services IDs → the Services ID in `APPLE_CLIENT_ID`.** In
   its Sign in with Apple configuration choose `io.cuesoft.apparule` as the
   **Primary App ID** (this groups the two), register each web origin that
   serves sign-in as a domain, and add its return URL, the web origin plus
   `/api/v1/auth/sso/apple/callback` (for example
   `https://apparule.cuesoft.io/api/v1/auth/sso/apple/callback`), equal to
   `APPLE_REDIRECT_URI`.
3. **Keys → the key in `APPLE_KEY_ID`.** It has Sign in with Apple enabled
   and, under Configure, `io.cuesoft.apparule` as its **Primary App ID**. A key
   configured for another primary App ID signs a secret Apple refuses for the
   bundle id, so every native code exchange answers `401 sso_failed` (logged
   as `apple native: exchange code`); the app then falls back to the web flow,
   so sign-in keeps working, but through the browser. A key's primary App ID
   cannot be changed: make a new key under the right App ID and replace
   `APPLE_KEY_ID` and `APPLE_PRIVATE_KEY`.
4. **Settings on `common`** (§6, in your secrets manager):
   `APPLE_CLIENT_ID`, `APPLE_TEAM_ID` (`NRV8VYHXC8`), `APPLE_KEY_ID`,
   `APPLE_PRIVATE_KEY`, `APPLE_REDIRECT_URI`, and
   `APPLE_BUNDLE_IDS=io.cuesoft.apparule`, which turns the native flow on.
   Without it the native start answers `503 apple_native_unavailable` and the
   app uses the web flow.
5. **Check on a device**: a signed store build (TestFlight) on an iPhone and
   an iPad against the deployment shows the system sheet, signs in, and leaves
   no `apple native:` error in `common`'s logs.

The app and the API ship in either order: an API without the native routes
answers `401 unauthenticated`, and the app runs the web flow (flows/auth.md,
Sign in with Apple).

## 3. Managed data services

### 3.1 Postgres

The app connects as a database user that is not a superuser and has no
`BYPASSRLS`, so row-level security (S-11) applies. Create the `apparule`
database on the managed Postgres instance as the admin user, then hand it to the
app user once:

```sql
ALTER DATABASE apparule OWNER TO <app_user>;
```

The connection string the app gets (`DATABASE_URL`):
`postgres://<app_user>:<password>@<host>:<port>/apparule?sslmode=require`.
Tables are created by the app itself on start (migrations under an advisory
lock); there is nothing to run by hand.

### 3.2 Kafka (the shared bus)

Apparule uses the shared service and its three lanes
(`cuelabs.uploads`, `cuelabs.requests`, `cuelabs.results`, 2 partitions
each); the rules are in the shared messaging
contract. If a sibling product's deploy already created
them, there is nothing to add but the user. Apparule never creates topics.

Create **one SASL user, `apparule`**, with topic ACLs for read and write on
the three `cuelabs.*` topics and on consumer groups starting with `apparule-`
(`apparule-common`, `apparule-segmentation`, `apparule-commerce`). All four
services use it. If the free plan refuses SASL, use client certificates.

**Keep-alive belongs to a sibling product**: its reaper keeps the service awake and
powers it back on. Apparule runs no heartbeat or watchdog. While the bus is
away, uploads answer `503` with `Retry-After`, the outbox holds Apparule's
messages, and overdue captures are re-sent from Postgres once it returns.

Connection settings for every service: `KAFKA_BROKERS` (`host:port`),
`KAFKA_USERNAME`, `KAFKA_PASSWORD`, and `KAFKA_SSL_CA` = the **text** of
the provider's CA certificate (`-----BEGIN CERTIFICATE-----…`). The clients use
SASL/SCRAM-SHA-256 over TLS.

`REFUND_TERMS_FROM` (`common`, optional): the moment from which a paid order can
be refunded in part and Paystack's processing fee is kept, `2027-01-24T23:00:00Z`
when unset (decisions.md, Customer bears Paystack fees).

### 3.3 Redis

The shared managed Valkey your Valkey instance, user `apparule`, whose ACL allows
the keys `apparule:*` only: `REDIS_HOST`, `REDIS_PORT`, `REDIS_USERNAME`,
`REDIS_PASSWORD`, `REDIS_TLS=true`, `REDIS_KEY_PREFIX=apparule` (the
default). Only `common` uses it, for rate
limits and the upload quota; if it is unreachable the limits fail open.

Without `REDIS_HOST` (compose, a local run) the per-source emailed-code verify
limit (`EMAIL_VERIFY_SOURCE_HOURLY_LIMIT`, 60 an hour) is counted in each
instance's own memory, so it is per instance: N instances admit up to N times
the limit from one source. Cloud Run needs Redis for it to be one limit.

### 3.4 Human proof for the emailed code

The code request carries a proof that the caller is a person or our own app
([flows/auth.md](flows/auth.md#proof-of-a-person-emailed-code-request)). Each
platform has a mode and its own release gate; the stack sets all three modes
(an unset mode stops common from starting on Cloud Run).

| Platform | Account side                                                                                                                                           | Where it lives                                                                                                                                                                                                                                                                                                      | Mode set in the stack |
| -------- | ------------------------------------------------------------------------------------------------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------- |
| Web      | a Cloudflare Turnstile widget for `apparule.cuesoft.io`                                                                                                | created by the cloudflare stack; its secret key and site key are written to the Doppler `apparule` stg config by the doppler stack as `TURNSTILE_SECRET_KEY` and `NEXT_PUBLIC_TURNSTILE_SITE_KEY`; the web build inlines the site key at build time (a Docker build argument, or the App Hosting build environment) | `TURNSTILE_MODE`      |
| Android  | the app `io.cuesoft.apparule` linked to the Google Cloud project `cuesoft-website` (the Play-linked project Cueprise already uses) in the Play Console | common impersonates `play-integrity-verifier@cuesoft-website.iam.gserviceaccount.com` as `apparule-common@sandbox-e306a.iam.gserviceaccount.com`; the app is built with `APPARULE_PLAY_INTEGRITY_CLOUD_PROJECT_NUMBER=761227574628` in `env/prod.json`                                                              | `PLAY_INTEGRITY_MODE` |
| iPhone   | the App Attest capability on the App ID `io.cuesoft.apparule`                                                                                          | `APP_ATTEST_APP_ID` (`<team id>.io.cuesoft.apparule`) declared in the doppler stack's `apparule` stg config; the prod target signs with `ios/Runner/Runner.entitlements`                                                                                                                                            | `APP_ATTEST_MODE`     |

Release order (each step is a deploy of the stack or a client release; none needs a code change to roll back, set the mode to `monitor` or `off` in the stack):

1. Apply the cloudflare stack, then the doppler stack, then deploy common with all three modes at `monitor`. The doppler stack writes `APP_ATTEST_APP_ID` (`<team id>.io.cuesoft.apparule`, declared in the doppler stack's apparule stg config) and the Turnstile keys. Monitor checks and logs and refuses nothing, so clients that send no proof still sign in.
2. Ship the clients, only once the API from step 1 is live: the web build with the site key (the Turnstile site key reaches web only after this API rollout; start no web build or release between the doppler apply and the API going live), the Android build with `APPARULE_PLAY_INTEGRITY_CLOUD_PROJECT_NUMBER` in `env/prod.json`, and the iOS build with App Attest.
3. Read `event:human_proof.checked` in Datadog by `platform`, `outcome` and `reason`: a platform's real traffic should be passing before it enforces; every `failed` and `unverified` has a reason (`token_missing` is a client that sends no proof, an old build).
4. Move all three platforms to `enforce` together, only after the client version that sends each proof is the one in users' hands (the email code flow has never shipped, so there is no older client; a build that sends no proof is refused `403 human_proof_required`, with Google and Apple sign-in still available to it). The platform is the caller's own claim, so enforcing one platform alone protects nothing; common warns at start while the modes differ. Until launch every mode stays at `monitor`. A platform in `enforce` on Cloud Run needs `REDIS_HOST`; common refuses to start without it.

Facts to know before enforcing:

- Google's Play Integrity decode quota belongs to the project, which is `cuesoft-website`, shared with Cueprise's apps; `HUMAN_PROOF_SOURCE_HOURLY_LIMIT` caps what one source can spend of it.
- Turnstile tokens, Play tokens and App Attest challenges are single use and remembered in Redis (in process without it, capped at 10,000 entries, and common refuses to start on Cloud Run with any platform in `enforce` and no `REDIS_HOST`); if Redis is configured but unreachable, a check cannot be recorded and answers `503 human_proof_unavailable` instead of passing (this guard fails closed, unlike the rate limits above).
- Google or Cloudflare being unreachable is `503 human_proof_unavailable` under `enforce` and a logged pass under `monitor`.
- Apple's attestation root is embedded in the image (valid until 15 Mar 2045).
- A person on a rooted phone, or with no Play services, is refused under `enforce` on Android and can use Google or Apple sign-in instead.
- Steps no API can do (a person must do them in the account): linking the app to the Cloud project in the Play Console, enabling App Attest on the App ID in the Apple Developer account, and giving the Cloudflare deploy token the Account Turnstile Edit permission.

## 4. Cloud Storage

1. Use the shared bucket your storage bucket with
   **uniform bucket-level access**. Apparule uses only the prefix `apparule/stg/`.
2. Lifecycle rules: **delete objects older than 1 day with prefix
   `apparule/stg/tmp/`**, and the same for **`apparule/stg/compute/`**.
3. No object is public: every file is served by a signed URL.

## 5. Service accounts and IAM

| Service account         | Used by              | Roles                                                                                                                                                                                           |
| ----------------------- | -------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `apparule-common`       | common               | `roles/storage.objectAdmin` on the bucket, condition (A); `roles/iam.serviceAccountTokenCreator` **on itself** (signed URLs); `roles/run.invoker` on segmentation and commerce (to settle them) |
| `apparule-uploads`      | uploads              | `roles/storage.objectCreator`, condition (B); `roles/run.invoker` on moderation (the gate)                                                                                                      |
| `apparule-segmentation` | segmentation         | `roles/storage.objectViewer`, condition (C); `roles/storage.objectCreator`, condition (D)                                                                                                       |
| `apparule-moderation`   | moderation           | none (reads and writes nothing in storage)                                                                                                                                                      |
| `apparule-commerce`     | commerce             | `roles/storage.objectAdmin`, condition (D); `roles/firebasecloudmessaging.admin` on the project                                                                                                 |
| `scheduler-invoker`     | Cloud Scheduler      | OIDC token on `POST /internal/jobs/<name>`; audience is the common service URL                                                                                                                  |
| `apparule-deploy`       | GitHub Actions (WIF) | `roles/run.developer` on the project; `roles/iam.serviceAccountUser` on the runtime accounts                                                                                                    |

IAM conditions (`B` = the bucket name):

- **(A)** `resource.name == "projects/_/buckets/B" || resource.name.startsWith("projects/_/buckets/B/objects/apparule/stg/")`
  (the first half allows listing, which the retention sweep needs)
- **(B)** `resource.name.startsWith("projects/_/buckets/B/objects/apparule/stg/tmp/")`
- **(C)** `resource.name.startsWith("projects/_/buckets/B/objects/apparule/stg/tmp/") || resource.name.startsWith("projects/_/buckets/B/objects/apparule/stg/compute/")`
- **(D)** `resource.name.startsWith("projects/_/buckets/B/objects/apparule/stg/compute/")`

Enable the APIs: Cloud Run, Cloud Scheduler, IAM Credentials, Firebase
Cloud Messaging, and Firebase App Hosting.

## 6. Configuration (your secrets manager → Cloud Run / App Hosting)

Names follow [system-design.md §10.3](system-design.md). Secrets are marked
🔒. Cloud Run sets `PORT` itself.

**Upload-ticket keys.** Generate once and keep the pair together:

```sh
make ticketkey KEY_ID=2026-10
# UPLOAD_TICKET_PRIVATE_KEY=2026-10:…   → common only
# UPLOAD_TICKET_PUBLIC_KEYS=2026-10:…   → uploads only
```

| Variable                                                                                                                                                                                                              | common                 | uploads | segmentation | commerce      |
| --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------- | ------- | ------------ | ------------- |
| `DATABASE_URL` 🔒                                                                                                                                                                                                     | ✓                      |         |              |               |
| `GOOGLE_CLOUD_PROJECT`                                                                                                                                                                                                |                        |         |              | ✓ (push)      |
| `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET` 🔒                                                                                                                                                                         | ✓                      |         |              |               |
| `GOOGLE_REDIRECT_URI` (the web origin plus `/api/v1/auth/sso/google/callback`)                                                                                                                                        | ✓                      |         |              |               |
| `APPLE_CLIENT_ID` (the Services ID), `APPLE_TEAM_ID`, `APPLE_KEY_ID`, `APPLE_PRIVATE_KEY` 🔒, `APPLE_REDIRECT_URI` (the web origin plus `/api/v1/auth/sso/apple/callback`): all five or none, §2.1                    | ✓                      |         |              |               |
| `APPLE_BUNDLE_IDS` (`io.cuesoft.apparule`; empty turns the iPhone and iPad sheet off, §2.1)                                                                                                                           | ✓                      |         |              |               |
| `WEB_URL` (the website origin)                                                                                                                                                                                        | ✓                      |         |              |               |
| `WEB_ORIGINS` (other first-party website origins, exact and comma-separated, no wildcard; never `CORS_ORIGINS`; empty when none) | ✓                      |         |              |               |
| `JWT_SECRET` 🔒, `SESSION_SECRET` 🔒 (each 32+ characters and different from each other; common refuses to start on Cloud Run otherwise)                                                                              | ✓                      |         |              |               |
| `JWT_ACCESS_TTL`, `SESSION_COOKIE_NAME`, `OAUTH_STATE_COOKIE` (optional)                                                                                                                                              | ✓                      |         |              |               |
| `UPLOAD_TICKET_PRIVATE_KEY` 🔒                                                                                                                                                                                        | ✓                      |         |              |               |
| `UPLOAD_TICKET_PUBLIC_KEYS`                                                                                                                                                                                           |                        | ✓       |              |               |
| `UPLOADS_URL` (the uploads `run.app` URL plus `/api/v1/uploads`)                                                                                                                                                      | ✓                      |         |              |               |
| `SCHEDULER_AUDIENCE` (the common `run.app` URL)                                                                                                                                                                       | ✓                      |         |              |               |
| `SCHEDULER_INVOKER_EMAIL` (`scheduler-invoker@<project-id>.iam.gserviceaccount.com`)                                                                                                                                  | ✓                      |         |              |               |
| `SETTLE_INVOKERS` (`apparule-uploads@<project-id>.iam.gserviceaccount.com,apparule-segmentation@<project-id>.iam.gserviceaccount.com`)                                                                                | ✓                      |         |              |               |
| `INTERNAL_AUDIENCE` (the service's own `run.app` URL)                                                                                                                                                                 |                        |         | ✓            | ✓             |
| Moderation (its own table): `INTERNAL_AUDIENCE`, `INTERNAL_INVOKERS` (`apparule-uploads@<project-id>.iam.gserviceaccount.com`), `CLASSIFIER=classifier.siglip:create`, `TEST_MODE=false`, `MODEL_THREADS=2`           |                        |         |              |               |
| `MODERATION_URL` (the moderation `run.app` URL; empty means moderation is not deployed, see Capabilities below)                                                                                                       | ✓                      | ✓       |              |               |
| `MODERATION_TIMEOUT_MS`, `MODERATION_VIDEO_TIMEOUT_MS`, `MODERATION_START_WAIT_MS`, `REVIEW_RETENTION_HOURS`                                                                                                                                    |                        | ✓       |              |               |
| `VIDEO_UPLOADS_ENABLED` (`false` turns clips off; unset is on; the same value on both)                                                                                                                                | ✓                      | ✓       |              |               |
| `TRANSCODER` (`ffmpeg` or `gcp`; empty means api/media is not deployed), `LIVE_PROVIDER` (`mediamtx` or `gcp`; empty means no live provider)                                                                          | ✓                      |         |              |               |
| `WAKE_TRYON_URL` (the api/tryon service URL, which sleeps between requests and is woken by `POST /internal/settle` after common publishes a try on request, and once a day by the retention sweep with `POST /internal/credits`, which reads the FASHN balance and logs `render provider credits low` under 50 credits or `render provider balance empty` at 0) | ✓ | | | |
| `REALTIME_URL` (the api/realtime wss URL; empty means no sockets)                                                                                                                                                     | ✓                      |         |              |               |
| `TRYON_URL` (the api/tryon service URL, which answers `POST /v1/fit` by starting the body job; empty means 3D Try On fitting is off)                                                                                                                                            | ✓                      |         |              |               |
| `TRYON_RENDER` (`on` turns the photo-realistic Try On and the Measure portrait on; the api/tryon worker needs `TRYON_RENDER_PROVIDER` `fashn` and `FASHN_API_KEY`, per-day, per-post and per-portrait limits in `TRYON_RENDERS_PER_DAY`, `TRYON_RENDERS_PER_POST_HOUR`, `TRYON_RENDERS_PER_PORTRAIT_HOUR`) | ✓ | | | |
| `ANTHROPIC_API_KEY` (the model that tags posts for Discover, R120; empty means the server adds no tags and suggests none, and the Discover chips still filter whatever tags posts hold) and `TAGGER_MODEL` (default `claude-opus-5-5`) | ✓ | | | |
| `PROMOTION_PURCHASE_STORES` (comma list of `app_store`, `play`: the store builds that may buy promotion; empty means only the web sells it; an `app_store` build pays with Apple In-App Purchase, so list it only with `APPLE_IAP_ENABLED`)                                                                           | ✓                      |         |              |               |
| `APPLE_IAP_ENABLED` (`true` turns Apple In-App Purchase on for promotion bought in the iOS build: the pay step then answers an `apple_iap` checkout, and `app_store` must also be in `PROMOTION_PURCHASE_STORES`; unset or `false` leaves it off and the iOS pay step answers `502 provider_unavailable`) | ✓                      |         |              |               |
| `APPLE_IAP_BUNDLE_ID` (the app whose transactions and notifications count; default `io.cuesoft.apparule`) | ✓                      |         |              |               |
| `APPLE_IAP_ALLOW_SANDBOX` (`true` lets Sandbox and Xcode transactions through, for staging and TestFlight; production leaves it unset and takes Production only) | ✓                      |         |              |               |
| `APPLE_IAP_ISSUER_ID`, `APPLE_IAP_KEY_ID`, `APPLE_IAP_PRIVATE_KEY` 🔒 (the In-App Purchase key from App Store Connect, Users and Access, Integrations: before a purchase is credited the API reads it back from Apple's App Store Server API, so one refunded after the app signed its copy earns nothing; without them every iOS purchase answers `502 provider_unavailable`) | ✓                      |         |              |               |
| `INTERNAL_INVOKERS` (`apparule-common@<project-id>.iam.gserviceaccount.com`)                                                                                                                                          |                        |         | ✓            | ✓             |
| `KAFKA_BROKERS`, `KAFKA_SSL_CA`                                                                                                                                                                                       | ✓                      | ✓       | ✓            | ✓             |
| `KAFKA_USERNAME`, `KAFKA_PASSWORD` 🔒                                                                                                                                                                                 | ✓ `apparule`           | ✓       | ✓            | ✓             |
| `REDIS_HOST/PORT/USERNAME`, `REDIS_PASSWORD` 🔒, `REDIS_TLS=true`, `REDIS_DB`, `REDIS_KEY_PREFIX`                                                                                                                     | ✓                      |         |              |               |
| `STORAGE_DRIVER=gcs`, `STORAGE_BUCKET`, `STORAGE_PREFIX=apparule/stg`                                                                                                                                                 | ✓                      | ✓       | ✓            | ✓             |
| `PAYSTACK_SECRET_KEY` 🔒                                                                                                                                                                                              | ✓ (webhook signatures) |         |              | ✓ (API calls) |
| `PAYSTACK_PUBLIC_KEY`                                                                                                                                                                                                 | ✓ (checkout)           |         |              |               |
| `BREVO_API_KEY` 🔒, `BREVO_FROM_EMAIL`, `BREVO_FROM_NAME`                                                                                                                                                             | ✓ (sign-in codes)      |         |              | ✓             |
| `TRUSTED_PROXY_HOPS` (common: `1`, Cloud Run's own front end; web app: read first, below), `CLIENT_ADDRESS_SECRET` 🔒 (32+ characters)                                                                                | ✓                      |         |              |               |
| `TURNSTILE_MODE`, `PLAY_INTEGRITY_MODE`, `APP_ATTEST_MODE` (`off`, `monitor` or `enforce`; none may be unset on Cloud Run; all three `monitor` until launch, then `enforce` together, which needs `REDIS_HOST`; §3.4) | ✓                      |         |              |               |
| `TURNSTILE_SECRET_KEY` 🔒, `TURNSTILE_HOSTNAMES`                                                                                                                                                                      | ✓                      |         |              |               |
| `PLAY_INTEGRITY_SERVICE_ACCOUNT`, `PLAY_INTEGRITY_PACKAGE_NAME`                                                                                                                                                       | ✓                      |         |              |               |
| `APP_ATTEST_APP_ID` (`<team id>.<bundle id>`), `APP_ATTEST_ENVIRONMENT` (`production`)                                                                                                                                | ✓                      |         |              |               |
| `HUMAN_PROOF_SOURCE_HOURLY_LIMIT` (optional, 120)                                                                                                                                                                     | ✓                      |         |              |               |
| `NEXT_PUBLIC_TURNSTILE_SITE_KEY` (a web build setting, public, inlined at build time)                                                                                                                                 | web app                |         |              |               |
| `CORS_ORIGINS` (the website origin)                                                                                                                                                                                   | ✓                      | ✓       |              |               |
| `WAKE_COMMON_URL` (the common URL; segmentation settles common after each capture result)                                                                                                                             |                        | ✓       | ✓            |               |
| `WAKE_SEGMENTATION_URL`, `WAKE_COMMERCE_URL`, `WAKE_MEDIA_URL`                                                                                                                                                                          | ✓                      |         |              |               |
| `MEASURE_METHOD` (`mediapipe_2d_v3` by default; `mediapipe_2d_v2`, the first formulas, is the way back; or `anny_fit_v1`, which needs the image built with `WITH_ANNY=true`)                                                                                                  |                        |         | ✓            |               |
| `LOOSE_CLOTHES_CHECK` (`true` by default; `false` turns off the refusal of loose hems and trouser legs, capture-qc.md §2)                                                                                             |                        |         | ✓            |               |
| `MODEL_THREADS` (torch threads for the Anny fit: the service's vCPUs; unset leaves torch one per core it sees)                                                                                                        |                        |         | ✓            |               |

#### Capabilities: which switch turns which part on

`GET /api/v1/capabilities` (public, `Cache-Control: public, max-age=60`) answers `{uploads_images, uploads_video, reels, live, ads_media, realtime, buy_promotion, try_on_render, body_views, try_on_3d, press_buyers}` as booleans (`press_buyers` is always on: its routes ship in common), derived from the settings below when common starts and never from a client, except that a store build's `X-Apparule-Store` header can turn `buy_promotion` off. A part that is off answers `503 capability_unavailable` with `details.capability` naming it, so a client hides its entry point (the capture entry included: the app's capture route and the web's Upload Two Photos option are gated on `uploads_images`, and tape entry stays) and a stale one fails with a typed error instead of a hang or a 500. A deployment that leaves api/moderation, api/media and a live provider out (the staging ship's step 1) sets none of them and everything else works: sign-in, manual measurements, the vault, orders, the feed, messaging, events and fashion weeks. Captures need the gate, since their two photos pass its safety check.

| Capability       | On when                                                                                                                          | Set on                              | Off means                                                                                                                                                                                                                                                                                                                                                                                                                         |
| ---------------- | -------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `uploads_images` | `MODERATION_URL` is set                                                                                                          | common and uploads                  | `POST /media/tickets` (every kind), `POST /requests/{id}/attachments/tickets`, `POST /me/sessions`, the capture retake ticket and `POST /uploads` for post media, attachments, stories, event and live covers and measurement photos answer `503 capability_unavailable`, so nothing can be uploaded: the gate never fails open (ruling C25)                                                                                      |
| `uploads_video`  | `uploads_images` and `VIDEO_UPLOADS_ENABLED` is not `false`                                                                      | common and uploads                  | a clip on a story or ad ticket answers `503 capability_unavailable` (`uploads_video`); photos are unaffected                                                                                                                                                                                                                                                                                                                      |
| `reels`          | `uploads_video` and `TRANSCODER` is set                                                                                          | common (uploads for the video half) | a Reel ticket, `POST /posts` with kind reel and `POST /live/{id}/replay` answer `503 capability_unavailable` (`reels`)                                                                                                                                                                                                                                                                                                            |
| `live`           | `LIVE_PROVIDER` is set                                                                                                           | common                              | `POST /live`, `/live/{id}/ingest` and `/live/{id}/start` answer `503 capability_unavailable` (`live`); reads and events are unaffected                                                                                                                                                                                                                                                                                            |
| `ads_media`      | `MODERATION_URL` is set                                                                                                          | common and uploads                  | an ad creative ticket or upload answers `503 capability_unavailable` (`ads_media`); an ad submit already answered `503 moderation_unavailable` without the policy                                                                                                                                                                                                                                                                 |
| `realtime`       | `REALTIME_URL` is set                                                                                                            | common                              | `POST /realtime/ticket` answers `503 realtime_unavailable` (unchanged); apps poll                                                                                                                                                                                                                                                                                                                                                 |
| `try_on_render`  | `TRYON_RENDER` is `on`                                                                                                           | common                              | `POST /posts/{id}/try-on/render` and `POST /me/measure/portrait` answer `503 capability_unavailable` (`try_on_render`); the apps keep the 3D views |
| `try_on_3d`      | `TRYON_URL` is set                                                                                                               | common                              | `POST /posts/{id}/try-on/fit` answers `503 capability_unavailable` (`try_on_3d`); posts are still converted to 3D, so a look's `garment_3d` and `try_on_ready` read as usual |
| `buy_promotion`  | `ads_media`, and for a store build (`X-Apparule-Store: app_store` or `play`) that store is listed in `PROMOTION_PURCHASE_STORES` (an `app_store` build then pays with Apple In-App Purchase) | common                              | the app hides Boost Post, Boost Reel, New Campaign, Edit Ad, Pay, Add Budget, Pause, Resume, End and Receipts, shows the Ads row only to a designer with a campaign and then status and results only, and reads notifications without "Pay to start it"; the web is a browser and keeps buying. Empty (the default) sells promotion only on the web: both stores require their own billing for a digital feature bought in an app |

Compose sets `TRANSCODER=ffmpeg`, `LIVE_PROVIDER=mediamtx` and `VIDEO_UPLOADS_ENABLED=true` for its own stack, and the chart leaves `TRANSCODER` and `LIVE_PROVIDER` unset (it deploys neither) with clips on only under `values-video-sandbox.yaml`. Turning a part on later is a settings change on the services in the table, then a restart; common and uploads must carry the same `MODERATION_URL` and `VIDEO_UPLOADS_ENABLED`.

`TRUSTED_PROXY_HOPS` and `CLIENT_ADDRESS_SECRET` are release gates for common
and for the web app, and their IaC change must land before either release. On
Cloud Run each service refuses to start without them (the web app also refuses
when common does not accept its secret), and nothing in this repo sets them. The
cuesoft-iac stack that deploys `apparule-api-common` must carry, in every
environment, `TRUSTED_PROXY_HOPS: "1"` (Cloud Run's front end is the one proxy;
there is no load balancer, §1) and `CLIENT_ADDRESS_SECRET` (a Secret Manager
secret of 32 or more random characters, `openssl rand -base64 48`). The same
secret goes to the web app's App Hosting backend, next to its own
`TRUSTED_PROXY_HOPS`, `4` on staging behind Cloudflare (see "Reading the web
app's hop count" below). Both land before the
releases merge. If a release rolls first, the new revision fails to
start and the deploy fails (the running revision keeps serving), so the release
cannot ship email sign-in until the apply lands. The web app asks common at
start (`GET /api/v1/auth/client-address`) whether it accepts the signature, so a
secret that differs between the two stops the web rollout; a common that does not
answer (an older release) only draws a warning.

The web app reads its `TRUSTED_PROXY_HOPS` only on the rare request stamped by
Cloudflare that arrives without `CF-Connecting-IP`; a wrong value leaves that
request unattributed, with a warning, and changes nothing for any other web
caller. Read the value as described below before setting it, and check it after
each change.

The two services read a caller differently. A direct caller (an app) is read
from `X-Forwarded-For`: too low a hop count makes every caller share one limit,
too high lets a caller write the address it is counted under. The web app
reaches common through its own egress, so common alone would see every web
person as the web server; the web proxy sends the person's address in a header
signed with `CLIENT_ADDRESS_SECRET`, and common believes it only when the
signature is valid, so a direct caller cannot spoof it (flows/auth.md). A
secret or hop count missing from the web app stops its start; a hop count that
is wrong but at least 1 is not detected at start. Through Cloudflare the web
proxy takes the person's address from `CF-Connecting-IP` and does not read the
hop count, and a request without the edge's stamp is counted by
`x-fah-client-ip`. Only a stamped request without `CF-Connecting-IP` reads it,
and the entry it names is believed only when the entry after it is the last one
equal to `x-fah-client-ip`: a wrong count, too low or too high, leaves that
request unattributed (common counts it by the web server's own address, which
every unattributed web caller shares) and logs the warning below; it never lets
a caller pick the address it is counted under. The guess caps (5 a code, 20 a
day a binding) are in the database and do not depend on the source either way.
The web proxy vouches for no address it cannot prove and logs a warning (at most
one a minute for each reason, "web caller not attributed: …; N such requests
since the last line") for a request from a Cloudflare edge that carries no valid
`X-Origin-Proof`, and for a stamped request without `CF-Connecting-IP` whose hop
count does not reach the entry the edge appended; search the web app's logs for
it after every deploy and add up the counts. It also logs a warning (at most one
a minute for each kind and source, "web caller vouched for as a shared hop: …
(<address> is an internal address | a Google front end | the platform's own
hop, X-Forwarded-For entry N from the right, read from <source>); N such
requests since the last line") when the address it is about to vouch for, on any
path, is internal, in Google's front-end ranges (130.211.0.0/22,
35.191.0.0/16), or one of the two `X-Forwarded-For` entries App Hosting itself
appends (its load balancer, a 35.219.200.x address on staging, and Cloud Run's
own peer). It still sends that address, since the count is shared either way;
the line is the alarm that `x-fah-client-ip` or the hop count names a shared hop
and not the person. Expect none.

Reading the web app's hop count (a release gate for the web app, owner question
R11). Staging reading, 7 Dec 2026, from the "looks wrong" log line the earlier web code wrote
and the Cloud Run request log: the entries from the right of `X-Forwarded-For`
are Cloud Run's own peer (a Google address, the request log's `remoteIp`), App
Hosting's load balancer (a 35.219.200.x address, the same entry on every
request), the address the load balancer saw (`x-fah-client-ip`), and what that
peer appended. Behind Cloudflare, which proxies `apparule.cuesoft.io`, the third
entry is Cloudflare's edge and the visitor is fourth, so the count is `4`; through
the backend's `hosted.app` address, which skips Cloudflare, the visitor is third.
The count is read only on a request carrying `X-Origin-Proof` (the edge's stamp,
`ORIGIN_PROOF_SECRET` on the web app, referenced from `cuesoft-website`'s `stg`
value by the IaC's shared names), and Cloudflare's `CF-Connecting-IP` is preferred
there; every other request is counted by `x-fah-client-ip`, so the `hosted.app`
address cannot be used to pick a source, except that a peer in Cloudflare's
published ranges is an edge and is not vouched for (the warning above). Rollout order: apply the cloudflare stack
(stamp), run `make doppler-names-apply CONFIG=apparule/stg` in cuesoft-iac, then
release the web app; a web app released before the secret exists starts with a
warning and vouches for no caller that arrives through Cloudflare. To rotate the
stamp, give the web app the new value as `ORIGIN_PROOF_SECRET` and the old one as
`ORIGIN_PROOF_SECRET_PREVIOUS`, roll it, change the edge's stamp, then remove the
previous value. The web app gets the new name only once cuesoft-iac passes it on:
staging's `dopplerInclude` list must name it, and production needs it beside
`ORIGIN_PROOF_SECRET` in `tier1Env` and `configs/secret-env.ts`, or it arrives as
plain env. While `apparule/stg` holds the name and `apparule/prd` does not, the
apparule stack's Doppler Sync run fails its settings check. For another
environment, the documents do not give the count: App Hosting serves through Google's load
balancer with Cloud CDN, and the external Application Load Balancer appends the
client's address and then its own forwarding rule's address, which would make
the client second from the right (value `2`), but nothing says what App Hosting
adds or removes. Steps, on a deployed backend that is not yet the live site's
traffic (a preview or the staging backend): (1) deploy the web app with
`TRUSTED_PROXY_HOPS` set to `2` and a temporary diagnostic that logs the
request's `X-Forwarded-For` and `x-fah-client-ip` (removed straight after);
(2) request `/api/v1/health` from a network whose public address is known, and
once more with a forged `X-Forwarded-For: 198.51.100.77` sent by the caller;
(3) read both log lines: the entry counted from the right that equals the known
address, in both requests, is the value, and the forged request must not change
the entry read; (4) if the web app's run.app URL answers a call that skips the
load balancer, repeat (2) against it: that call carries no `x-fah-client-ip`, so
the proxy must vouch for no address, forged or not. After the apply
with the read value, request a code for one address three times from one network,
then once from a second network (mobile data): the fourth must be accepted, not
`429`; and there must be no "web caller not attributed" or "web caller vouched for as a shared hop" line in the web app's logs. If it is
refused, the web shares one source: check `CLIENT_ADDRESS_SECRET` on both
services, the web's `ORIGIN_PROOF_SECRET` against the edge's stamp, and the two
warnings above. The same read confirms common's
`1` from its own `X-Forwarded-For`. Outside Cloud Run the server logs a warning when `TRUSTED_PROXY_HOPS` is
unset, compose sets it to 0, and the Helm chart
(`services.common.env.TRUSTED_PROXY_HOPS`, default 1) refuses to render without
it; the chart and compose need no secret.

The `WAKE_*` values are the services' own `https://…run.app` URLs, without a
path: common settles segmentation and commerce, uploads settles common.
`INTERNAL_AUDIENCE` is the same URL as the service itself, and the invoker
accounts are the callers' service accounts (§5). Create the services first,
then fill these in and redeploy.

Never set in cloud: `STORAGE_ENDPOINT` and the `STORAGE_*_KEY`s (those are
for self-host).

**Apple In-App Purchase (iOS promotion, R109):** in App Store Connect, App Information, App Store Server Notifications, set the production URL to `https://api.apparule.com/webhooks/apple` and the sandbox URL to `https://staging-api.apparule.com/webhooks/apple`, both Version 2. The endpoint checks Apple's own signature, so it needs no secret. The six consumable products are created and priced by `make iap-sync` (App Store Connect API key from Doppler project `apparule` config `ci`) and a build is signed in against them with `ios/Products.storekit`; they must be attached to the app version in review before any build that offers them is submitted. Turn the payment on in this order: set `APPLE_IAP_ENABLED=true` (and `APPLE_IAP_ALLOW_SANDBOX=true` on staging only), with the three In-App Purchase key settings, then add `app_store` to `PROMOTION_PURCHASE_STORES`, and read `GET /capabilities` with `X-Apparule-Store: app_store` for `buy_promotion: true`.

**Paystack:** in the dashboard, set the webhook URL to
`https://staging-api.apparule.com/webhooks/payments` (production: `https://api.apparule.com/webhooks/payments`), and use test keys until
the money flow has run end to end on the sandbox.

Currency and provider of a designer's order: the order is in the currency its designer is paid out in and is charged through
the provider that pays them. A designer paid through Paystack (Nigeria) is in NGN and charged through Paystack, whatever
the buyer's country, so a buyer abroad pays in naira by card and their bank converts (this needs Paystack's
"Accept international payments" preference on the live account: dashboard, Settings, Preferences). Every other designer is
in their payout country's currency and charged through Stripe, so the Connect transfer is in the charge's currency.
`PAYSTACK_CURRENCIES` therefore no longer decides where an order goes; it still routes ads and tickets, which pay nobody
out. An order is never moved to the other provider: if the designer's provider has no key the shopper sees
`provider_unavailable`. A Paystack payout of a non-NGN order and a Paystack outage are the only holds left
(`currency_mismatch` is a guard that normal flows no longer reach).

Paystack currencies on staging: the Paystack test account takes NGN only (a USD charge answers `unsupported_currency`).
For ads and tickets, `PAYSTACK_CURRENCIES` decides which currencies go to
Paystack (default `NGN,GHS,KES,ZAR,XOF,USD`); excluding `USD` sends dollars to Stripe, but Doppler Sync refuses a key
that stg holds and prd does not, so set it in both configs or leave it unset. When Paystack answers an ad or ticket checkout with the error code `unsupported_currency` (its account is not enabled for that
currency) the checkout moves to Stripe by itself and the log says so. When an order checkout cannot be created the
order is freed at once and the shopper sees `provider_unavailable`; a Paystack outage (not a refusal) keeps the inline
popup and the 30 minute hold.

Paystack test-mode payout values (Paystack's published test data, checked on staging 16 Dec 2026): a designer's payout
account in test mode is Zenith Bank (`057`) with account number `1000000001`. Paystack resolves it as "QA TEST" and
creates a transfer recipient for it, so the designer's display name must share a name with that ("Test" or "QA Test")
or commerce refuses it as `name_mismatch`. `0000000000` at `057` resolves ("Test") but Paystack then refuses to create a
recipient for it ("can't make the transfer to this recipient at the moment"); that is a test-data choice, not a missing
Transfers setting. The test cards are on Paystack's Test Payments page; `4084 0840 8408 4081` (CVV 408) needs no PIN.

**Website (App Hosting, `web/`):**

| Variable                | Available at | Value                                                                          |
| ----------------------- | ------------ | ------------------------------------------------------------------------------ |
| `NEXT_PUBLIC_TEST_MODE` | build        | `true` until §9, then remove                                                   |
| `NEXT_PUBLIC_EDITION`   | build        | `open-source` on apparule.cuesoft.io; leave unset on apparule.com              |
| `NEXT_PUBLIC_SITE_URL`  | build        | leave unset: the edition's own host; a self-hosted site sets its own           |
| `API_URL`               | runtime      | the API host: `https://staging-api.apparule.com` or `https://api.apparule.com` |
| `UPLOADS_URL`           | runtime      | the uploads URL                                                                |

`web/apphosting.yaml` caps `runConfig.maxInstances` at 20 and keeps `minInstances` at 0: without it App Hosting asks Cloud Run
for 100 instances, which Cloud Run refuses (it admits at most 20 vCPU per service in the region), and a rollout
whose refusal is not code 3 fails with no retry. Every `apphosting.<environment>.yaml` sets its own cap, and
`web/src/config/apphosting.test.ts` checks each one merged over the base.

The Datadog monitor `[staging/apparule-website] App Hosting rollout refused by Cloud Run` (cuesoft-iac
`stacks/datadog/monitors.yaml`, applied after the capped `web/apphosting.yaml` has rolled out) counts Cloud Run's
`UpdateService` errors for the website over the last 2 days, grouped by the rollout's revision. Each refused or
failed rollout is its own group, so it alerts and notifies once when its log arrives and recovers 2 days later:
three refusals in one day send three alerts. A second error for a revision already in alert sends nothing. It
sees logs only while the export job runs, so a refusal from Friday 20:00Z to about Saturday 08:00Z is missed,
and a failed build is not covered. Applied before the capped rollout, it alerts at once for each refusal of the
last 2 days.

### 6.2 api/realtime (WebSocket gateway)

Declared in the stack behind the `realtime` flag; staging deploys it only once the stack has created the service
(`deploy-if-exists.sh`), and production requires it (`REQUIRE_DECLARED`). Port 8086, request timeout 3600 s (the app reconnects with a new ticket before 55 minutes), `maxInstances` 2,
512 Mi, session affinity on. It scales on connections, so a connection cap per instance (`MAX_CONNECTIONS`, default 1000) answers 503 and the app polls.

| Variable | Where | Meaning |
| --- | --- | --- |
| `WS_TICKET_PUBLIC_KEYS` | realtime | the same `kid:<base64url key>` list as `UPLOAD_TICKET_PUBLIC_KEYS` (the `ws1` ticket is signed with the upload key) |
| `REDIS_HOST`, `REDIS_PORT`, `REDIS_PASSWORD`, `REDIS_TLS`, `REDIS_KEY_PREFIX` | realtime | the same Redis and prefix (`apparule`) as common; also holds each ticket's single-use mark for its life |
| `ALLOWED_ORIGINS` | realtime | the web origins that may open a socket (a request with no Origin, the app, passes on its ticket alone) |
| `COMMON_URL` | realtime | common's `run.app` URL; empty turns typing off |
| `REALTIME_URL` | common | the public `wss://<realtime run.app>/v1/socket`; empty means no sockets |
| `REALTIME_INVOKER` | common | `apparule-realtime@<project-id>.iam.gserviceaccount.com`, the only caller of `POST /internal/realtime/audience` and `/live-access` (never in `SETTLE_INVOKERS`) |

Checks: `GET /health` is liveness, `GET /ready` is 200 only while Redis answers. A socket is refused with 401 (ticket missing, forged, expired or already used),
403 (origin), 503 (Redis cannot mark the ticket used, the instance is full or stopping). Limits: frames of at most 1024 bytes, 4 frames a second, 5 sockets
per account (the oldest gets `goodbye: replaced`), 5 live rooms per socket. If Redis or realtime is down messages and live comments still save and the apps poll.
A socket joins a live room only after common's `live-access` check (the room's own gate, answered for the account: allowed and whether hearts are allowed), trusts a yes for 5 seconds, and asks again every `ROOM_RECHECK_SECONDS` (45) and whenever common publishes a `rooms.recheck` ping (a block); a room no longer allowed is dropped without closing the socket; without `COMMON_URL` no room opens and typing is off, so the apps poll. Local: `docker compose up realtime` runs in that mode.

## 7. Cloud Run resources (infrastructure-as-code stack)

Add these to the infrastructure-as-code stack (your GCP project, `us-central1`). The first image can be any tag from
Docker Hub, because every release replaces it by digest. The project also declares an Artifact Registry Docker
repository `cuesoft` that the deploy account may write to: each staging release builds into it and deploys from it, and each production release copies the tested digests into it from the staging project's repository (the production deploy account holds `roles/artifactregistry.reader` there).

| Name                        | Kind    | Account                 | Port | Instances | CPU / memory                                   | CPU allocation | Ingress / auth                                                                                                      |
| --------------------------- | ------- | ----------------------- | ---- | --------- | ---------------------------------------------- | -------------- | ------------------------------------------------------------------------------------------------------------------- |
| `apparule-api-common`       | service | `apparule-common`       | 8080 | **0**–2   | 1 / 512 MiB                                    | request-based  | all · no IAM check (the app checks session tokens; webhooks check signatures; the sweeps check the scheduler token) |
| `apparule-api-uploads`      | service | `apparule-uploads`      | 8082 | 0–5       | 1 / 1 GiB, concurrency 20, timeout 60 s        | request-based  | all · no IAM check (auth is the upload ticket)                                                                      |
| `apparule-api-segmentation` | service | `apparule-segmentation` | 8081 | **0**–2   | 2 / 2 GiB, concurrency 2, startup probe ≥ 60 s | request-based  | all · **authenticated only** (invoker: `apparule-common`)                                                           |
| `apparule-api-commerce`     | service | `apparule-commerce`     | 8083 | **0**–2   | 1 / 512 MiB                                    | request-based  | all · **authenticated only** (invoker: `apparule-common`)                                                           |
| `apparule-api-moderation`   | service | `apparule-moderation`   | 8084 | **1**–2   | 2 / 2 GiB, startup probe ≥ 60 s                | request-based  | all · **authenticated only** (invoker: `apparule-uploads`)                                                          |

Every service has the URL `https://<service>-<project-number>.us-central1.run.app`.
`apparule-api-common` also answers on `https://staging-api.apparule.com` (staging) and `https://api.apparule.com` (production), the hosts the Stripe webhooks and the mobile app call; they are Cloud Run domain mappings and Cloudflare records in `cuesoft-iac`, DNS only so `TRUSTED_PROXY_HOPS=1` still reads the caller. Internal audiences and `WAKE_*` stay on the `run.app` URLs.
Cloud Scheduler POSTs `/internal/jobs/<name>` on `apparule-api-common` for
`captures`, `orders`, `reconcile` and `retention` (`17 3 * * *`), with an OIDC
token from `scheduler-invoker` whose audience is the common URL; the jobs are
created paused and resumed once this release is deployed. Staging runs
`captures` at `*/15`, `orders` at `0 * * * *` and `reconcile` at `15 * * * *`,
each with a 60 s attempt deadline, and has no `payments` job; the design
assumes `captures` every minute, and a slower cadence only delays the retry of
a settle that got no answer (up to 15 minutes at `*/15`). There is no load
balancer: the web proxies `/api/v1/*` to common. The `captures` job runs the
sweep and then a settle of up to 40 s, so the pair fits the 60 s deadline.

Payment settlement does not depend on Paystack delivering `charge.success` to
Apparule. After checkout succeeds, the authenticated customer return flow asks
common to verify the exact reference with Paystack; a bounded `payments` job
also checks pending `apr_` checkout attempts every five minutes (25 per run by
default; set `PAYMENT_VERIFICATION_BATCH_SIZE` to a value from 3 to 500 to
adjust). Never-checked
recent attempts are prioritized; each batch also reserves capacity for older
unchecked references and retries previously checked references after a
30-minute backoff. Retained superseded checkout references are verified
while the order remains quoted, but commerce compares each event with the
order's active checkout reference and will not settle an older attempt against
a newer checkout. Both publish verified successful charges through commerce's
existing payment decision and common's transactional settlement path. Keep
the payments scheduler enabled alongside the signed webhook. The webhook
remains a useful fast path and the verification job provides recovery when it
is missed.

In gcloud terms: `--min-instances 0` everywhere, with CPU allocated only
during requests. The processing services'
ingress is **all** rather than internal because common settles
them over their `run.app` URLs; requiring authentication keeps them
private (the settle calls carry an ID token, which they also check themselves).

**Idle.** While nobody uses the app nothing runs. Each settle keeps an
instance for up to ~15 minutes. The managed Postgres, Valkey and Kafka services stay up; the `captures` job calls common for a short run on its schedule (every minute by design, every 15 minutes on staging).

## 8. GitHub (release workflow)

On `cuesoftinc/apparule`:

1. **Environment `Sandbox`** with these environment
   **variables**: `GCP_PROJECT_ID`, `GCP_REGION`, `GCP_WORKLOAD_IDENTITY_PROVIDER`
   (`projects/<number>/locations/global/workloadIdentityPools/<pool>/providers/<provider>`),
   `GCP_DEPLOY_SERVICE_ACCOUNT` (the `apparule-deploy` email).
2. **Repository secrets**: `DOCKER_USERNAME`, `DOCKER_PASSWORD` (push to
   `cuesoft/apparule-api-*`), synced from your secrets manager, which references
   `admin/ci`.
3. The WIF provider trusts this repository, and `apparule-deploy` grants it
   `roles/iam.workloadIdentityUser`.
   **No smoke secret.** The post-deploy smoke journey signs in as the store review account (REVIEW_SIGNIN_EMAIL and
   REVIEW_SIGNIN_CODE, Doppler `apparule` stg, which the common service runs with), read by the deploy account from the
   service's own settings and masked. Run it by hand with
   `doppler run -p apparule -c stg -- .github/scripts/smoke-journey.sh <common url>`. Each run takes one of the review
   address's 10 hourly code requests. The sandbox needs `make seed-sandbox` with the review address so the marked account exists.
4. **Environment `Production`** (made by the cuesoft-iac apparule stack, project `apparule-website`) with the same four
   variables plus `FIREBASE_APPHOSTING_BACKEND_ID` (`apparule-website`) and `FIREBASE_PROJECT_ID` (`apparule-website`);
   its deployment policies allow only `main` and tags `v[0-9]*.[0-9]*.[0-9]*`. The deployer
   `apparule-deploy@apparule-website.iam.gserviceaccount.com` holds `roles/run.developer`, `roles/iam.serviceAccountUser`
   on each of the five runtime accounts and `roles/artifactregistry.writer` on the repository `cuesoft`; the web rollout
   also needs `roles/firebaseapphosting.developer`, `roles/serviceusage.serviceUsageViewer` and
   `roles/developerconnect.readTokenAccessor` (the backend's repository link and read token) on the project. Until the
   stack grants those three roles and publishes the two variables, every production release stops at its first checks,
   before any service is touched. The Datadog secrets are the repository's, shared with staging.

### 8.1 Production release (`release-production.yml`)

A production release is a published GitHub release (not a draft or prerelease) of a tag `vX.Y.Z` on a commit of `main`;
nothing else starts it: no push, no pull request, no dispatch. Cut one:

1. Let the change reach staging first: its merge to `main` runs `release.yml`, which must succeed. That run records the
   digest each Cloud Run service runs, read back from the service, as the run artifact `staging-digests` (kept 90 days).
   Every green staging run records it, including one that built nothing new (a scripts-only or docs-adjacent change): the
   `deploy` job runs whenever the `images` job succeeded, redeploys the unchanged digests under the lock with the new commit
   and records them, and the final job `staging · digests recorded` fails the run if `deploy` did not succeed. A skipped
   `build` job must never skip `deploy` (a skipped ancestor skips a job with no status check), which left runs 49772901646
   and 49778745940 green with no artifact and blocked the v1.2.20 production deploy. `make check-production-release`
   fails the build if either guard is removed. Production still refuses to fall back to an older run.
2. Move the `[Unreleased]` entries of `CHANGELOG.md` under `## [X.Y.Z]` in a release commit on `main`.
3. `git tag vX.Y.Z <commit on main> && git push origin vX.Y.Z`, then `gh release create vX.Y.Z --title vX.Y.Z` with
   that version's changelog entries as the notes. Publishing the release starts the workflow.

What it does, in order; any failed step stops it, and every service it has not reached keeps its running revision.
Every script comes from `main`'s checkout, never the tag's (the release commit is read only as git objects), and no
registry or cloud sign-in comes before the gate:

1. **Gate and changes.** Refuses unless the run is the release event on `refs/tags/vX.Y.Z`, the tag is that commit and the commit is
   on `main` (`assert-production-release.sh`). The changes job then compares the tag with the newest earlier published
   release whose run of this workflow succeeded (`release-changes.sh`): when nothing under `api/`, `web/`,
   `docs/api/openapi.yaml`, `.github/scripts/` or this workflow changed, every later step is skipped and the job
   `production · deploy skipped, API and web unchanged` gives the reason in a notice and the run summary; the run still succeeds. A release whose run failed is never the
   base, so its changes ship with the next release. The job that holds the cloud credential also refuses unless `GCP_PROJECT_ID`
   and `FIREBASE_PROJECT_ID` are `apparule-website` and `FIREBASE_APPHOSTING_BACKEND_ID` is set
   (`assert-production-target.sh`).
2. **Tested images.** Takes the newest successful staging run of `release.yml` on the tag's commit or an ancestor of it,
   requires `api/` unchanged between that commit and the tag, and downloads that run's `staging-digests`: the digests
   its services ran, for that commit (`production-release-images.sh`), plus the image it built for any service staging does
   not run (the record's `unstaged=` line; none today, since staging runs media). Every service is required: a record without one refuses the
   release, and the deploy fails a service that exists with no digest or that the stack does not declare
   (`deploy-if-exists.sh`, `REQUIRE_DECLARED`), so nothing is skipped silently. Nothing is rebuilt. It refuses when `api/` changed
   after that run, and when that run recorded no digests (a run from before the record, or one whose artifact expired);
   it never falls back to an older run. The deploy job then copies exactly those digests from the staging project's Artifact Registry
   (`copy-to-artifact-registry.sh` with `COPY_VIA=cloud-build`: one Cloud Build in `us-central1` of the production project, run as the dedicated `apparule-image-copy` account, runs `gcrane cp` per digest, so no layer leaves Google; the script then reads each digest back before any deploy), which fails when the staging repository no longer serves one, so production never reads Docker Hub.
3. **Web check.** The deployer holds every project permission the web rollout and its read-back use (the rollouts, builds
   and traffic reads, `serviceusage.services.get`, and Developer Connect's `gitRepositoryLinks.get` and `fetchReadToken`
   for the backend's repository link), each tested through `projects.testIamPermissions`, the backend exists, and the
   deployer may act as the account the backend runs as (`iam.serviceAccounts.actAs`, tested on that account through
   `serviceAccounts.testIamPermissions`) (`app-hosting-release.sh preflight`), so a release that could not roll the web
   out stops before the first service.
4. **Copy.** Copies every digest into `us-central1-docker.pkg.dev/apparule-website/cuesoft` as
   `vX.Y.Z-<digest12>` and proves the registry serves them. The registry keeps every `v` tag, so each release stays
   restorable.
5. **Deploy.** `gcloud run services update --image <registry>@<digest>` with `DD_VERSION=vX.Y.Z`, retried only on CPU
   quota, in the staging order: common (it applies the database migrations on start, under an advisory lock),
   moderation, uploads, segmentation, commerce. Each service is read back before the next starts.
6. **Read-back.** Every service's newest revision is Ready, takes 100% of traffic, runs the copied digest with
   `DD_VERSION=vX.Y.Z` and keeps zero minimum instances (C50); then all five again together and common's `/ready`.
7. **Web.** `firebase apphosting:rollouts:create apparule-website --git-commit <release commit>` (firebase-tools pinned),
   then the read-back: the newest rollout of that commit SUCCEEDED, its build takes 100% of the backend's traffic, and
   the backend's address answers (`app-hosting-release.sh rollout` and `verify`). The stack keeps the backend's
   rollouts disabled, so `main` never rolls production; only this step does.
8. **Datadog.** Writes each Ready revision, the web's included, and `vX.Y.Z` into the `release_versions` table.

`make check-production-release` fails the build if the workflow gains any other trigger, an environment other than
`Production`, a staging name, a job whose `if:` is not exactly the release-tag guard (with the changes job's verdict on
every job after it), no `changes` job comparing those paths or no `skipped` job, a skipped job that checks out, signs in or
runs a script, a checkout of anything but
`main`, a git command that moves the checked-out tree, a sign-in (an action, or an inline `docker login` or
`gcloud auth`) or script before its job's gate, a gate, check, deploy, read-back or rollout step with its own `if:` or
`continue-on-error:`, a gate call that is not the bare script, a digest source but the staging record, or loses the web
check, rollout or read-back or their order; if `release.yml` stops recording and uploading `staging-digests` after its
revisions are Ready; if a store workflow (`mobile-android-store.yml`, `mobile-ios-store.yml`) gains a manual or any other
trigger, runs anything but its gated release commit, or reads a store secret outside its one job in the literal `Store`
environment; and if any other workflow declares an environment that is not the literal `Sandbox` (an expression
included). It does not resume the sweeps (§9.2).

## 9. First deploy and switching the website over

1. Create the infrastructure (§2–§7) and fill your secrets manager (§6).
2. Merge to `main`; the merge deploys the API services. Confirm the site
   still works (TEST_MODE, §0).
3. To redeploy without a code change, re-run the latest `release` run.
4. The workflow fails unless every service's newest revision is Ready and
   common answers `/ready`. Check `apparule-api-common`'s logs for
   `migration applied` (first deploy only) and `listening`.
5. In App Hosting, set `API_URL` and `UPLOADS_URL`, **then remove
   `NEXT_PUBLIC_TEST_MODE`** and roll out.
6. Smoke test on the site: sign in with Google, accept the terms, choose a
   measurement set, upload a front and a side photo, wait for results, save
   them. Follow the trail in the logs by `jsonPayload.step` and the session
   id: `capture.uploaded` → `settle` → `outbox` → `capture.ready` →
   `capture.measured`. Then, with a designer account, add a payout account
   (Paystack test bank), post, request it from another account, quote, pay
   with a Paystack test card, ship, confirm: `charge_settled` and
   `payout_released` appear in common's logs.
7. Leave the app alone for 20 minutes and check that every service shows
   0 instances. Then capture again: it should work, slower the first time.

### 9.1 Seeding the sandbox (ruling C76)

The sandbox (apparule.cuesoft.io) may hold the international seed (C47) so nobody starts empty, while real people
sign in beside it. Run it once, from a workstation on the office address (the sandbox database allows it), after §9
step 4 has applied every migration and the seed photographs are in `dev/seed/images` (`make seed-images`).

1. `gcloud auth application-default login` with an account that may write the bucket `sandbox-e306a.firebasestorage.app`
   (or `--impersonate-service-account=apparule-common@sandbox-e306a.iam.gserviceaccount.com`).
2. `make seed-sandbox` plans: it reads the sandbox database read-only and the photographs, prints what it would write
   and what blocks it (migrations behind, a real account on a seed username, a fashion week the seed did not make), and writes nothing.
3. `make seed-sandbox CONFIRM=sandbox` writes, then reads the seeded profile, post, comments and order back through the
   service shapes the apps read and fails if any differ from the spec.
4. `make seed-sandbox-remove` plans the removal; `CONFIRM=sandbox` deletes exactly the accounts marked `account.seed_set`
   (and the store review account below, only when it is marked and holds the `REVIEW_SIGNIN_EMAIL` the removal runs
   with) with their posts, orders, events, fashion weeks and media, and refuses (deleting nothing) when a real account has
   an order, a conversation, a comment or a report on them. The review account has orders with seed accounts, so remove
   with `REVIEW_SIGNIN_EMAIL` set, or the removal refuses. Both are safe to rerun.

Reels: with the clips in `SEED_REELS_DIR` (`make seed-reels`), the load posts only the owner-generated clips
(`origin: generated` in `api/common/internal/localseed/reel_sources.json`) with their ladders; the stock clips stay on the
local stack, and no video story is written. For You never lists the viewer's own Reels, so check the feeds as a second account.

The store review account ([flows/auth.md](flows/auth.md#store-review-sign-in)): with `REVIEW_SIGNIN_EMAIL` in Doppler
`apparule/stg`, the same load makes the one account App Review and Play review sign in with, `apparule.guest`
("Apparule Guest", a name and bio that do not say what it is for), marked `account.review_account`. Store review needs
full access, so it is an adult designer from the start, and both sides of the app have content. As a designer it has two
public looks of its own (the photographs of two worn-it posts, which the seed never posts), a request it declined (with a
two-message thread) and one a shopper cancelled after the quote; it has no payout details and is never paid out. As a
customer it follows six designers, has liked and saved looks, two reposts, a complete manual measurement session, a
photo capture saved three days ago (its two photographs kept for 30 days from the save, which each load starts again),
two delivered orders (one with a three-message thread) and two chats. The write reads all of it back through the service
shapes. Every order is finished, so the reviewer can also delete the account. The plan stops the load when an account
the seed did not make already holds the address, when the review account has another address, or when another account
holds the username. A reviewer who deletes the account has 30 days in which signing in again cancels it; after the
sweep, rerun the load to make a new one.

The guard refuses anything but `sandbox-e306a`: the Aiven `sandbox-db` host, database `apparule`, role `cuesoft`, TLS,
bucket `sandbox-e306a.firebasestorage.app`, prefix `apparule/stg`, and no variable that names `apparule-website` or
`apparule.com`. A write needs the typed confirmation `SEED_CONFIRM=write-sandbox-e306a` (the target sets it from `CONFIRM=sandbox`).

What the sandbox seed does not do: it never follows, orders or notifies for a real account; it writes no ad charge or ledger
line, no live stream and no Reel (those wait for the media and live services, step 2); and its accounts have no sign-in link and
an address on the reserved `.test` domain, so nobody can sign in as one, and no email, push or payment is ever sent for one
(the mail senders drop reserved addresses and the orders sweep skips orders of marked accounts). An avatar is the object key `apparule/stg/media/seed/avatars/<username>.jpg`, signed by the API on read like every other picture, so the bucket stays private; a rerun fills the avatars of accounts an earlier run left bare.

### 9.2 First production release (`apparule-website`)

1. Before the first tag: the cuesoft-iac apparule stack is applied, Doppler `apparule/prd` holds every name in each
   service's cutover list, and the database belongs to the `apparule` user (cuesoft-iac `docs/apparule.md`). A
   release cut earlier fails at the first deploy (common refuses to start without its settings) and the running
   revisions keep serving.
   cuesoft-iac's Doppler Sync run for the apparule stack runs `.github/scripts/check-prod-settings.sh` from this repo's main and
   fails when `prd` lacks a name `stg` holds and the code reads (names only), unless
   `.github/scripts/prod-settings-staging-only.txt` lists it with a reason; `make check-prod-settings` runs it locally.
2. Publish the release (§8.1). The run must end green; check `apparule-api-common`'s logs for `migration applied` and
   `listening`, then read the new version in Datadog.
3. The web rolls in the same run, after the five services: the release is green only once the backend
   `apparule-website` serves a rollout of the release commit. The stack keeps that backend's rollouts disabled; that
   switch stays as it is.
4. Resuming the sweeps (`paused: false`) is an IaC change in the stack, applied after step 2.

### 9.3 Mobile push and proving pushes and money emails (sandbox)

Prepared only: nothing below has been run, and nothing sends a real push or email until the owner runs it.

Owner steps before the app can receive a push (the code reads only public values):

1. **Firebase console, project that owns the apps**: register an iOS app and an Android app with bundle id and package `io.cuesoft.apparule` (one project per flavor). Copy each app's API key (iOS and Android have their own), the project id, sender id and the two app ids.
2. **Doppler `apparule-mobile` (configs `stg` and `prd`)**: set `FIREBASE_API_KEY` (the Android app's key), `FIREBASE_API_KEY_IOS` (the iOS app's key), `FIREBASE_PROJECT_ID`, `FIREBASE_MESSAGING_SENDER_ID`, `FIREBASE_APP_ID_IOS`, `FIREBASE_APP_ID_ANDROID` (cuesoft-iac writes the project; `make mobile-store-env` reads each key by name, docs/mobile-release.md). A build with any of them missing has push off.
3. **iOS**: Apple Developer, Keys, create an APNs authentication key (`.p8`), upload it with its key id and team id `NRV8VYHXC8` in the Firebase console, Project settings, Cloud Messaging. Push Notifications must also be on the App ID in the Apple Developer account; `Runner.entitlements` carries `aps-environment` and the archive step fails without it (the Background Modes entry `remote-notification` is already in `Info.plist`). Test on a real iPhone: the simulator has no APNs token.
4. **Android**: nothing else; `POST_NOTIFICATIONS` is declared and the app asks on first sign-in (Android 13 and later).
5. Commerce already holds `roles/firebasecloudmessaging.admin` (§5) and `GOOGLE_CLOUD_PROJECT` (§6); it must name the Firebase project of step 1.

Proof that commerce sends (ticket "Prove pushes and money emails on sandbox"; paste the evidence under each step when run):

1. Settings: `GOOGLE_CLOUD_PROJECT` and `BREVO_API_KEY`, `BREVO_FROM_EMAIL`, `BREVO_FROM_NAME` set on `apparule-api-commerce` in Doppler `apparule/stg`, then the service redeployed.
2. Read the start log in Cloud Logging, service `apparule-api-commerce`: the `starting` line must show `push=true` and `email=true` (it shows `false` while a setting is blank).
3. Push: sign in on a phone with a build carrying the Firebase values (a `stg` build installed from the integration commit) as a test account; confirm the token reached the account (`POST /me/devices` returned 204 in the API logs). Place one request, quote it from a second test account, and read the `notification delivered` log (`kind=quote`) plus the banner on the phone; tap it and confirm C8 opens. Send nothing to a seed account: the seed's addresses are reserved and skipped.
4. Money email: complete one test payout on the sandbox Stripe account, then read the `notification delivered` log (`kind=payout`) and the message in the Brevo log (Transactional, Logs) for the test inbox; Brevo shows delivered, not only accepted. The email goes only to an address the owner controls; reserved `.test` addresses are dropped on purpose (`email not sent: reserved address`).
5. Record in this section: date, commit, the `push=true email=true` log line, the phone banner time, the Brevo message id. Remove the test requests and the test device token (sign out drops it) the same turn.

Staging device builds (11 Dec 2026): the `stg` Doppler values name the store identity (`io.cuesoft.apparule`) in the staging Firebase project, so a prod-flavor build takes them as they are (`STORE_API_URL=https://apparule.cuesoft.io APPARULE_MOBILE_DOPPLER_CONFIG=stg make mobile-store-env`, then `flutter build ... --flavor prod --dart-define-from-file=env/prod.json`). The Android dev flavor installs as `io.cuesoft.apparule.dev` beside the Play app and needs the staging Firebase app `apparule-dev` (`FIREBASE_APP_ID_ANDROID` of that app in a `--dart-define-from-file` of its own). The iOS dev flavor signs under the personal team `SK94285H2A`, which cannot hold Push Notifications or an APNs key: iPhone push is proved with the prod flavor signed under `NRV8VYHXC8` (its development profile carries `aps-environment`). `device_token` is under row-level security: read it in a transaction that sets `app.bypass_rls` (an unset session sees 0 rows).

Run of 11 Dec 2026 on staging (sandbox-e306a), Samsung SM-S928B, integration `9f4186723`: permission prompt after sign-in, `POST /me/devices` 204, one `device_token` row (android, 142 characters); a message from a second account arrived as a push with the app in the background and with the phone locked, and its tap opened the chat. Production `device_token` held 0 rows (read with the bypass). Commerce `notification delivered` log lines carried `kind=message`. The shipped TestFlight 3400 and Play 3323 builds carry no push code, no `aps-environment` and no `POST_NOTIFICATIONS` (checked in the source branch and with `dumpsys package`).

### 9.4 The live journeys on the sandbox

§9 steps 6 and 7 are two journeys, run by a person (or an agent that holds a signed-in browser) on the live sandbox site
(apparule.cuesoft.io) with real accounts of the owner's, one customer and one designer. Nothing in this section has been
run yet; each row of the results table stays "not run" until its step is, and a step that fails is written as the failure
with the request id, never skipped. Test data is deleted at the end (Live systems: delete smoke-test records the same turn).

Journey A, the customer (step 6, first half), on the site:

1. Sign in with Google (a second run: the emailed code). Read `auth` lines for the account in Cloud Logging.
2. Accept the terms and consent to photo processing; choose a measurement template.
3. Capture with a retake: upload a front and a side photograph, one too small for its pose (`low_resolution`), read the
   guidance, retake only that pose, then continue to results. Follow the trail by session id (`jsonPayload.step`):
   `capture.uploaded`, `settle`, `outbox`, `capture.ready`, `capture.measured`.
4. Save the result; it is in the vault.

Journey B, the commission, with a designer account (a Paystack bank set up first) and a second customer account:

5. The designer posts a look priced low in a currency the Paystack account takes. The customer finds it in the feed.
6. The customer requests it with the saved measurements; the designer quotes.
7. The customer pays the quote with a real card for the smallest amount the quote allows. Read `charge_settled` in
   common's logs and the transaction in the Paystack dashboard (status success, one transaction).
8. The designer ships; the customer confirms delivery; read `payout_released` and the payout in Paystack.
9. Refund the payment afterwards, the way order-lifecycle.md §3 refunds (or from the Paystack dashboard; write down
   which), and read it back as a refund in Paystack and on the order. The payout of step 8 is a real transfer: use a
   designer account whose bank account is the owner's, so the money comes back.

The scale-to-zero check (§9 step 7): leave the site and the apps alone for 20 minutes, then read every service's
instance count in the Cloud Run console (0 of each, `apparule-api-moderation` excepted: its minimum is 1, §7), then
capture again and note that it worked, and the time it took.

Results (date, who ran it, the commit or revision, and the evidence: a log line, a Paystack reference, a screenshot
path):

| Step                                           | Result  | Evidence |
| ---------------------------------------------- | ------- | -------- |
| 1 Google sign-in, then the emailed code        | not run |          |
| 2 Consent and template                         | not run |          |
| 3 Capture, one retake, results                 | not run |          |
| 4 Save                                         | not run |          |
| 5 Post and feed                                | not run |          |
| 6 Request and quote                            | not run |          |
| 7 Live payment (small)                         | not run |          |
| 8 Ship, confirm, payout                        | not run |          |
| 9 Refund read back                             | not run |          |
| Scale to zero after 20 minutes, capture again  | not run |          |

Which acceptance boxes this run can prove. A box is ticked in its flow file only with the evidence above, and the rest
stay open (the line numbers the issue names have moved: these are the current ones):

| Box                                                                                                  | One live run proves it when                                                                                                                  |
| ---------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------- |
| `flows/request.md:114` exactly one request under retry, one charge under double-tap                  | step 6 is sent twice with one `Idempotency-Key` (one request) and step 7's pay button is pressed twice (one Paystack transaction)             |
| `flows/vault.md:160` a duplicate session is impossible under retry                                   | step 3's session create is sent twice with one `Idempotency-Key` and answers the same session                                                |
| `flows/vault.md:156` full two-pose capture to save, Flutter and the two-file web path                | step 3 and 4 on the site prove the web half only; the box stays open until the same is read on a phone                                       |
| `flows/vault.md:158` each QC code has its guidance; a pose-2 failure keeps pose 1                    | one code (`low_resolution`) and a pose-1 retake are read here; the box stays open until every code has been seen                              |
| `flows/vault.md:161` unsaved sessions purge at 24 h                                                  | a capture left unsaved in step 3 is gone the next day (read `GET /me/sessions`), a separate check                                            |
| `flows/request.md:113, 115, 116, 117` and `flows/vault.md:162, 163`                                  | not provable by this journey (app kill, an invalid webhook signature, purge after a terminal state, schedules over days, corrections, height) |

## 10. Day-2

| Task                                | How                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       |
| ----------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Roll back                           | Redeploy the previous image digest (it is in the earlier release run) with `gcloud run services update <name> --image <region>-docker.pkg.dev/<project>/cuesoft/apparule-api-<svc>@sha256:…`. The registry keeps the 10 newest versions per service (about the last 3 releases, since an image index, its linux/amd64 image and its attestation are 3 versions) and anything younger than 7 days; copy an older digest back from Docker Hub first with `.github/scripts/copy-to-artifact-registry.sh rollback <image>@sha256:…`. **Not once an Apple-only or email-code account exists**: migrations 0008 and 0009 drop `NOT NULL` on `account.google_sub` and `account.email`, and a common image from before them fails to scan those rows (`500` on `/me`). From then on restore a database backup (losing every sign-up and write since it) or ship a forward fix                                                                                                                                                                     |
| Roll back production                | Re-run every job of the earlier release's `release-production` run (Actions, that run, Re-run all jobs): it redeploys that release's digests, still held as `v<earlier>-<digest12>`, with its `DD_VERSION`, rolls the web back to that release's commit, and reads both back. GitHub re-runs a run for 30 days; after that, `gcloud run services update <name> --image us-central1-docker.pkg.dev/apparule-website/cuesoft/apparule-api-<svc>@sha256:…` with that release's digest. The same migration limit applies: once migrations 0008 and 0009 have run with Apple-only or email-code accounts, ship a forward fix instead                                                                                                                                                                                                                                                                                                                                                                                                           |
| Rotate the ticket key               | Generate a new pair with a new kid; **add** its public key to `UPLOAD_TICKET_PUBLIC_KEYS` (comma-separated) and deploy uploads; switch `UPLOAD_TICKET_PRIVATE_KEY` and deploy common; after 5 minutes, drop the old public key                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            |
| Check migrations before the sandbox | `make sandbox-migrate-preflight` (read-only) prints applied against pending and exits 3 when an applied migration's file differs from `DEPLOYED_REF` (default `origin/main`; pass the commit the sandbox last ran). Migrations are forward-only and the runner records the file name only, never a checksum. Before applying, confirm the Aiven Backups tab shows a recent daily backup. While the database holds no real accounts, roll back with `DROP SCHEMA public CASCADE; CREATE SCHEMA public;` and let the previous image re-run its migrations; once real accounts exist, restore from backup or ship a forward fix                                                                                                                                                                                                                                                                                                                                                                                                              |
| Tag the posts that have no audience tag (R120) | `make post-tags-backfill` counts them on staging and writes nothing (dry run); `CONFIRM=staging` queues each one once, and `ENV=production` counts on production, `ENV=production CONFIRM=production` queues there (`POST_TAGS_BACKFILL=write` for the job `post_tags_backfill`), up to 1000 a run, then runs `apparule-captures` so the common service settles at once: it reads each post's first pictures (a Reel's poster) with the model and merges the words after the poster's own; run it again until it reports 0 queued. With `POST_TAGS_BACKFILL=write` in the service's own Doppler config, every `captures` pass also queues up to 20, so a post published while the model was off, or written by the seed, is tagged without a hand run. A post the model could not read keeps its tags and is not queued again (its warning is `post not tagged` in the common logs); `REQUEUE=1` queues again every post queued over an hour ago that still has no audience tag |
| Convert the posts that have no 3D garment (R10) | `make garment3d-backfill` queues the job `garment3d_backfill` on staging (`ENV=production CONFIRM=production` for production): every published photo post with no `post_garment3d` row gets one `queued` row and one `tryon.garment_requested`, up to 1000 a run, then it runs the `captures` sweep so common publishes the requests and wakes the try on worker, and wakes the worker itself with `scripts/wake-tryon.sh` (common's service account by impersonation, so it needs Token Creator on it); each garment takes minutes in the drape job, and common stores the results on a later settle (the staging `captures` sweep is every 15 minutes). Run it again until it logs 0 queued. A post that already has a row (queued, ready or failed) is left alone, unless `REQUEUE=queued` (`GARMENT3D_BACKFILL_REQUEUE=queued`) also gives every row still queued or processing a new job and sends its request again, and `REQUEUE=failed` the failed rows too, and `REQUEUE=ready` every row, ready ones included (a redrape after a fix to the garment pipeline: each ready garment's Try On is off until its new job lands, and the shoppers' cached fits are redone because they key on the garment's model; run it once, since every rerun redrapes everything again, then count the statuses and use `REQUEUE=failed` for any re-read that failed): use the first two after the try on worker ran without `TRYON_DRAPE_JOB` (it skips garment requests) or without permission to start the drape job (every request fails); the old job's late result changes nothing. A request (a post's or a designer sketch's) still queued or processing after 24 hours, or after 3 hours while the worker has answered none in the last hour (an idle queue, so the request is lost), is failed by the `captures` sweep (`garment 3D requests unanswered past the limit were failed`); a request queued behind a busy bulk redraw is left alone, which clears the `garment3d.open_age_seconds` monitor; a post's garment comes back with a redraw or `REQUEUE=failed`. Staging runs two drapes at a time on the CPU (about 10 minutes each). A listing a person made (a post published, a length edited) is sent to Kafka first; the requests of this backfill and its redraws are marked `bulk` in the outbox (migration 0144) and the publisher releases only one at a time (until its garment is no longer queued or processing, or 3 hours), so a new listing always finds a free drape slot. The slot frees when the garment's result is stored: the worker settles common right after it sends the result, and a settle drains the result consumer and then publishes the outbox in the same pass, so the next bulk request goes out at once, not on the 15-minute sweep. A bulk redraw of N posts therefore takes about N x 10 minutes. Requests already sent to Kafka before this change stay first in, first out |
| Run migrations alone                | `make jobs JOB=migrate` by hand (common also runs them on start); the HTTP sweeps exclude it                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                              |
| Grant or revoke staff                | `cd api/common && go run ./cmd/jobs staff grant <email>` (or `revoke`) against the environment's database (`doppler run -c <config> --`); it sets `account.is_staff` for the account with that email, any case, and takes effect on its next request. The account must have signed in once; an unknown email and a review account are refused. Prints whether the flag changed |
| A capture stuck in "processing"     | The `captures` sweep re-sends it after 60 s and fails it with `pipeline_busy` after 180 s (it runs at `*/15` on staging, so allow up to 15 minutes); a result that lands after that still reaches the session, and the phone reads it when the person presses Continue. A cold `segmentation` measures what is waiting before it opens its port and logs `drained at start` (with `caught_up` and `ms`). Read the `settle` lines on `apparule-api-common`: `settle dispatched` (information) means the request was sent and the target is still working on it (a cold start); `settle failed` (warning) means it was not sent or was refused, so read its `error`; `settling again what no settle has confirmed` is a pass repeating one; `published rows still unhandled` (warning, with `target`, `rows`, `oldest_s`, `events`) means rows published over 10 minutes ago are still not confirmed by a settle, so read that target's logs (`kafka network still unreachable` at its startup means Direct VPC egress never reached Kafka) |
| Kafka powered off (idle)            | a sibling product's reaper powers it back on; uploads answer 503 meanwhile and overdue captures are re-sent from Postgres. Nothing is lost from Postgres                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  |
| The cache or the database stops answering | One cache call gives up within 5 s and one database call of a request within 10 s (4 s for a connection, 6 s for the statement), retries included. After 2 s without an answer common stops asking the cache except for one try every 2 s: pages read the database, sign-in proofs, tickets and ads refuse, the rate limits that let requests through without the cache still do. One ERROR line a minute per server names it: `cache_unavailable` with a `reason` (common and realtime) or `database_unavailable`; `cache_available` with `downSeconds` when it is back. `/ready` on common stays 200 and says `"cache":"down"`. Nothing needs a restart afterwards: read the cache server's own log first |
| A money outcome needs a human       | `payments.outcome` rows of kind `mismatch`, `charge_rejected`, `payout_failed` or `refund_failed` are logged at error level (`money needs attention`) and kept in `payment_outcome` with `resolved_at` empty (a `payout_failed` for `balance_insufficient`, card money not yet available at Stripe, is asked again every 6 hours for 14 days and reaches staff 72 hours after the delivery; closing it says it was settled by hand and ends the retries and closes the order's other failed-payout items, so use Resend unless it was. To pay one by hand: close the item FIRST, which is refused while an automatic request has no answer yet; check in Stripe or Paystack that no transfer for the order exists; only then pay); staff read them at `GET /api/v1/moderation/money` (the Money tab of the admin area), settle the money in Paystack or Stripe and close each with `POST /api/v1/moderation/money/{id}/resolve` and a note: a payout is closed BEFORE it is paid by hand, everything else after                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            |
| First deploy of the outbox lease    | The previous revision's publisher ignores `lease_until`, so while both revisions run it can send a batch the new one is sending: users may see one repeated message, never a lost one. Consumers dedupe by key and the notifier by `notification_id`. Keep `maxScale` 1 and let the old revision drain (traffic moves at once; its instance ends within minutes)                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          |
| A designer's payouts are not on | Read `GET /designer/payout-account` for `connect {state, due[]}`; `needs_info` lists what Stripe still asks, which the designer finishes from the studio payouts screen (Set up payouts, or Open Stripe dashboard once onboarding is done). The state follows `account.updated` webhooks on `<common URL>/webhooks/payments`; confirm the endpoint receives `account.updated` and that `STRIPE_CONNECT_RECIPIENT_AGREEMENT=true` is set in production. A country outside the list in `internal/payroute/payroute.go` has no payout route |
| A deleted designer's Stripe account | The retention sweep closes it before purging (deleted, rejected, or let go when it holds funds). A sweep that ends `accounts wait on their Stripe account closing` could not reach Stripe: read the `stripe account close before purge failed` error, fix it, and the next run retries. Nothing is closed by hand in the Stripe dashboard (the Stripe account is shared with Cueprise) |
| Resolve a dispute                   | A staff account calls `POST /api/v1/moderation/requests/{id}/resolve` with `delivered` or `refunded`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      |
| Settle a suspended client agreement | A report whose detail starts "Consent conflict:" names `Consent id: <uuid>`. A staff account calls `POST /api/v1/moderation/consents/<uuid>/uphold` (it counts again) or `/void` (withdrawn, its data erased). Dismissing the report in the queue does not settle it: the agreement stays suspended and the designer cannot ask again until one of the two is called. There is no screen for it yet |
| Store review sign-in                | See §10.1                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| Provision a cloud instance          | See §10.2                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |

### 10.1 Store review sign-in

- On: set `REVIEW_SIGNIN_EMAIL` and `REVIEW_SIGNIN_CODE` (six digits) in Doppler `apparule/stg` (later `prd`); the Doppler
  Sync run of cuesoft-iac rolls them onto `apparule-api-common`, which logs `auth.review_signin.enabled` at start; then run
  `make seed-sandbox CONFIRM=sandbox` (§9.1).
- Production has no seed, so its review account comes from `make review-account-production` (the plan) and
  `make review-account-production CONFIRM=production` (the write), run from a workstation with Doppler `apparule/prd`
  (it needs no Google credentials and writes no object). It makes the one account App Review signs in with and nothing
  else: `apparule.guest` ("Apparule Guest") at `REVIEW_SIGNIN_EMAIL`, marked `account.review_account`, an adult designer
  with no payout details. It writes no seed designer, post, look, order, follow, chat, measurement or photograph and no
  other account; the review content the sandbox load adds (§9.1) is left out, so the designer has no looks. The guard
  accepts only the production database (the `apparule-db-apparule-website` Aiven host, role and database `apparule`, TLS)
  from Doppler `apparule/prd`, refuses inside a service or CI, and a write needs `CONFIRM=production`. Without it the target
  plans: it reads the database read-only and prints `create`, `present` or the blockers. It refuses, writing nothing, when
  another account holds the address or the username `apparule.guest`, or the review account has another address; a rerun
  changes nothing. It prints neither the address nor the code. Afterwards it reads the account back through the principal
  loader the API uses; to prove the sign-in, request a code for the address and verify with the fixed code against
  `https://api.apparule.com` (a plain request passes while the human-proof modes of §3.4 are not `enforce`; under `enforce`
  use the store build), and read the `auth.review_signin.signed_in` line in Cloud Logging
  (`jsonPayload.Attributes.event`, project `apparule-website`). A `refused` line with `reason` `no_account` means this has not run.
- The settings stay set while an app is in review on either store. Play may check App access again at any time and Apple
  reviews every update, so delete both only when neither store will review the app again; change the code after each
  review round and give the new one to both stores.
- Common refuses to start while the address is held by an account that is not the review account; choose an unused
  address (the error names neither the address nor the code).
- Every guess at the review address that does not sign in writes one `auth.review_signin.failed` or
  `auth.review_signin.refused` line. The monitor (it lives in the infrastructure repository, `stacks/datadog/monitors.yaml`,
  type `log alert`, critical above 10) is:

  ```text
  logs("service:apparule-api-common @Attributes.event:(auth.review_signin.failed OR auth.review_signin.refused)").index("*").rollup("count").last("1h") > 10
  ```

  A reviewer types a wrong code a few times at most; more than 10 in an hour is someone guessing. Read the lines'
  `reason` and, on `auth.review_signin.request_refused`, the `source`; then change the code. Logs reach Datadog on the
  export schedule, so read the same lines in Cloud Logging (`jsonPayload.Attributes.event`) when Datadog has not caught up.

### 10.2 Provisioning a cloud instance request

A person asks for a hosted instance on the Apparule Cloud page (`/dashboard/cloud`, reached from Try Cloud after sign-in).
The request waits in a queue until staff provision the instance by hand (A-5, `docs/prd.md` §8.2); nothing is created
automatically.

- **Who reviews:** any staff account (`account.is_staff`), in the queue at `/dashboard/admin/instance-requests` (linked from
  Moderation). The API is `GET /api/v1/moderation/instance-requests` (`?status=` filters; open requests come first, oldest
  first) and `POST /api/v1/moderation/instance-requests/{id}/status`. A non-staff caller gets `403 forbidden`. Review the
  queue at least once a working day; the page shows how long each request has waited.
- **Statuses and moves:** `queued` moves to `provisioning`, `rejected` or `cancelled`; `provisioning` moves to `active`,
  `rejected` or `cancelled`; `active` moves to `deprovisioned`. The rest are final, and any other move answers
  `409 invalid_transition`.
- **Accept and provision:**
  1. Move the request to `provisioning` (the requester is told).
  2. Create the instance from the chart: `helm install <release> deploy/helm -n <namespace> -f <values file>`, with the
     secrets per service named at the top of `deploy/helm/values.yaml` and the instance's own hostnames in `CORS_ORIGINS`
     and `UPLOADS_URL`. Run `make check-helm` first when the chart changed. Postgres, Kafka, Redis and object storage are
     not part of the chart: point the release at the instance's own, with a non-superuser database role (superusers bypass
     row-level security).
  3. Open the instance's address, check `/ready` answers, and sign in once before telling the requester.
- **Record the address and status:** move the request to `active` with `instance_url` (a web address starting with `http://`
  or `https://`) and an optional note; the address is shown to the requester and stays on the request. Turning a request
  down needs a reason (`rejected` with `note`, at most 500 characters); `cancelled` is for a request withdrawn or
  duplicated; `deprovisioned` is for an instance taken down after it was active (remove the release with
  `helm uninstall <release> -n <namespace>` first, and its data stores last).
- **How the requester is told:** every status change writes a notification of kind `instance_request` (it shows in the
  activity list and opens `/dashboard/cloud`) and mirrors it by email, with the address when the instance is active and
  the reason when it was turned down. The requester also reads status, address and note on their Cloud page. If the email
  does not arrive, the in-app notification is the record; read the notifications outbox rather than re-sending by hand.

### 10.3 Measure cold and warm capture time on the sandbox

The SLO is capture time-to-result, the upload's `202` to `pending_save` or `failed_qc`, p95 at most 15 s (`system-design.md` §9.1).
`scripts/capture-timing.mjs` takes the figure from the client (no server clock is read, since Cloud Run log timestamps are
batched at flush), signs in with a staging token, deletes each session it makes, and runs against the sandbox only:

```bash
node scripts/capture-timing.mjs --api https://<sandbox common> --uploads https://<sandbox uploads> --token "$TOKEN" \
  --count 20 --label warm --front <photo> --side <photo>
```

Two clocks matter. The SLO clock starts at the upload's `202`, but uploads answers only after common has settled the event (up to
`ACCEPTED_SETTLE_WAIT_MS`, 12 s), so the user's wait is the whole capture, from the session start. Both are recorded.

| Date | Run | n | 202 to result p50 / p95 / max | Before the 202 | Whole capture | Failed | Revision |
| ---- | --- | - | ----------------------------- | -------------- | ------------- | ------ | -------- |
| 15 Dec | warm, real photos | 20 | 1.03 s / 1.11 s / 2.87 s | 16.8 to 17.5 s | 17.8 to 19.9 s | 0 | staging before the load-test changes |
| 15 Dec | cold, one sample (a rollout overlapped it) | 1 | 234.6 s | 111.7 s | 346 s | 0 | not a valid cold sample |

Cold start is not a model or code cost alone. A new instance on the static-egress Direct VPC network has no outbound route for
about 20 to 150 s, so Postgres and Kafka cannot connect, and the services that connect at start take 30 to 200 s to be ready:
common 30 to 91 s, uploads 11 to 100 s, segmentation 29 to 67 s, moderation 47 to 67 s (28 s of imports, 9.5 s of weights, 13.6 s of
prompt embeddings, 16.5 s warm-up inference). That puts a cold capture far over 15 s; with no warm instance (owner ruling R95)
the 15 s p95 holds for a warm capture only. Valid cold samples need the three services at zero instances with no rollout in the
window, which a shared staging rarely gives; the harness refuses a sample that overlapped a rollout.

### 10.4 Load test on the sandbox

`loadtest/capture-feed-pay.js` (k6) drives N signed-in customers through the feed, a capture and the pay leg. `make loadtest`
(`loadtest/run.sh`) makes the test accounts (`loadtest/accounts.mjs up`), samples Postgres connections every 10 s, runs k6,
reads the instance counts (`loadtest/instances.sh`) and deletes every test row on exit, then rescans six counts that must all be
zero. It runs from a machine you control, against the sandbox only (it refuses any other host), never from CI, and signs
accounts itself, so it makes no review sign-ins. `loadtest/utilization.sh` and `loadtest/latency.sh` read CPU, memory, concurrency
and server-side request latency from Cloud Monitoring.

The pay leg stops at the designer's quote and cancels the request: `/pay` needs a shipping rate, and staging's carrier is live. It
should be added once staging has `SHIPPING_CARRIER=fake` and a `sk_test_` Paystack key.

Results on staging, 15 and 16 Dec 2026, the same profiles before and after the sizing changes (common pool 1 to 2, uploads max 1
/ concurrency 1 to max 2 / concurrency 8 on 1000m with an `/ready` startup probe, commerce 500m / concurrency 1 to 1000m /
concurrency 4 / max 2). Client figures are k6; server figures are Cloud Monitoring per-minute percentiles.

| Profile | Before | After |
| ------- | ------ | ----- |
| Feed, 30 VUs, 2 min | 8.0 req/s, p95 5.22 s, 0 of 1020 failed; server p50 5.1 s, p95 5.4 s | 35.4 req/s, p95 1.84 s, 0 of 4380 failed; server p50 0.17 s, p95 1.4 s |
| Pay, 10 VUs, 2 min | 0.81 req/s, create p95 22.2 s, quote p95 18 s, mean create 17.0 s | 1.04 req/s, create p95 26.5 s, quote p95 26.1 s, mean create 8.4 s |
| Capture, 5 VUs, 3 min | 14 uploads accepted, 26 of 40 got 429; whole capture p95 37.7 s | warm run (earlier, #706): 7 accepted, 2 got 429, 10 hit the 60 s client timeout while a second uploads instance started; run after the sizing, cold: 10 accepted, whole capture p95 145 s |
| Mixed, 5 VUs, 3 min | 9 uploads accepted, 7 got 429; capture to result p95 3.1 s, whole p95 37 s | 18 accepted, 0 got 429, 0 failed; capture to result p95 17.7 s, whole p95 46.7 s |

Postgres connections never passed 5 (limit 16 usable). Common's CPU peaked at 23% and its memory at 47%: common is bound by round
trips to the database (every operation is many queries, each one a trip from us-central1 to Aiven in do-sfo), not by CPU,
memory or the pool. Feed gained from the pool, the feed cache and a second instance; pay did not, and needs fewer queries per call.
A new uploads instance that took traffic before Kafka had connected was the cause of the capture timeouts; the startup probe on
`/ready` and one shared Kafka connect in uploads (PR #821) address it.

Afterwards the runner has already deleted the test data and rescanned to zero; check `loadtest/results/` is not committed.

## 10a. Datadog traces on request-based CPU

common, commerce and media keep request-based CPU (owner ruling R95, no warm instance), so CPU is throttled once a response ends. Each flushes finished spans before the last byte of the response: common after the handler returns (`flushTracesBeforeResponse`), commerce and media at the final response message (`FlushBeforeResponseEnd`); probes are skipped. Remaining loss risk: the span of the request being answered closes after that point and ships with the next request's flush or the tracer's own tick, so the last request before an instance scales to zero can lose its root span unless SIGTERM reaches the process (`obs.Stop` and ddtrace's exit hook flush then). serverless-init has its own buffer with the same limit. Logs are not affected: they go to stdout and Cloud Logging.

## 11. Not built yet

The Flutter app's remote repositories (waiting on the API wave and the flavors' `API_URL`),
the two-view measurement benchmark that calibrates `mediapipe_2d_v2`
(capture-qc.md §3), SMPL (Phase 5), workspace customers for tailor shops
(their consent by link is built, flows/designer.md §7) and the monitoring service events (D2).
