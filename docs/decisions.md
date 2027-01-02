# Apparule — Decision Sheet

> Every open decision gating the build, in one place. Ratify by checking a
> box (or telling the docs owner); each ratified decision flips its
> **[Proposed]** tags across the doc set to **[Decided]** and unblocks the
> listed phases. Status: ☐ open · ☑ ratified.

> **RATIFIED 2026-07-16** — all recommendations approved wholesale ("decisions
> look solid"). Where other docs still carry **[Proposed]** on these topics,
> this sheet governs; tags flip to **[Decided]** as docs are next touched.

## A-1 · Payment provider & escrow model — gates Phase 4 (Commerce)

**Question:** who moves the money, and how is "designers get paid" structured?

| Option | For | Against |
| --- | --- | --- |
| **(a) Paystack primary (NG rails) + Stripe later for international** ⭐ | Strong NG card/bank/transfer coverage; Stripe-owned (stability); subaccounts + Transfers API fit the payout flow; local currency settlement | True escrow isn't a Paystack product — we implement it as a **platform ledger**: charge to platform account at `paid`, payout via transfer at `delivered` |
| (b) Flutterwave | Broader multi-Africa coverage | Weaker fit if NG-first; same ledger requirement |
| (c) Stripe only | One provider globally | NG acquiring/settlement is the weak spot for the core market |

**Also ratify with it:** platform fee (recommend **10%** of quote, fee on
designer side, revisit at scale) · payout timing (**on delivery confirmation**,
no instant-payout v1) · refunds from platform ledger.

☑ Ratified: option (a) Paystack + platform ledger · fee 10%

## A-2 · Designer KYC — gates Phase 4

**Recommendation ⭐:** use the provider's KYC (Paystack subaccount/transfer
recipient verification: BVN/bank resolution) rather than building our own.
Gate: KYC must be complete **before** a designer's posts can accept requests.
Custom KYC only if the provider's proves insufficient.

☑ Ratified

## A-3 · SMPL licensing (R1) — gates Phase 5 for cloud

| Option | For | Against |
| --- | --- | --- |
| (a) Meshcapade/MPI commercial license now | Unblocks the real pipeline | Cost unknown; procurement before product proof |
| **(b) Launch phases 0–4 on the existing MediaPipe 2-D method; pursue a licensing quote in parallel; SMPL demo media clearly labeled "preview"** ⭐ | Nothing else waits on this; commerce works with 2-D + manual tape values; decision made with revenue data | Girth measurements arrive later |
| (c) Open-model alternatives | No license fee | Most credible body models trace back to MPI licensing anyway; research risk |

☑ Ratified: option (b) launch on 2-D, licensing quote in parallel

## A-4 · System of record — gates Phase 2 (Vault)

> **REVISED by X-5 (2026-07-16): Firestore**, not Postgres — see the
> cross-cutting section. **Restored by S-3 (2026-10-20): Postgres is the
> system of record again**, with `api/common` its only client. The original
> recommendation below is kept for the audit trail.

**Recommendation ⭐: Postgres** (managed, already in the declared stack) for all
domain entities; object storage for capture media; Firestore not used as a
datastore (auth-only artifacts until D1). Mongo not introduced here — the
relational integrity of workspace→customer→session→snapshot is the point.

☑ Ratified

## A-5 · Cloud instance model — gates Phase 1 (APP-002)

**Recommendation ⭐:** v1 = **request queue + manual provisioning** (helm chart
per instance, ops-driven), status surfaced in dashboard. Multi-tenant SaaS is
a later re-architecture decision made with real demand data.

☑ Ratified

## A-6 · Trust & safety baseline — ships WITH Phase 3 (Social)

**Recommendation ⭐:** report post/user, block user, designer-verification
badge, and a minimal admin moderation queue (hide post, suspend account) are
**launch-blocking for the social phase** — UGC without them doesn't go public.
Automated media moderation was deferred here and is now the upload gate (A-12).

☑ Ratified

## A-7 · Commerce timing defaults

**Recommendation ⭐:** quote expiry **7 days** · auto-confirm delivery
**T+14 days** (2 reminders) · dispute window closes at delivery confirmation ·
order threads close 30 days after terminal state. (order-lifecycle.md)

☑ Ratified as recommended

## A-8 · Brand accent

**Recommendation ⭐:** keep the adapted Instagram gradient (#E1306C→#F77737,
now in `apparule/tokens`) as the working accent; schedule a proper brand pass
before public launch. Alternative: commission the brand pass first.

☑ Ratified

## A-9 · Inches are the default display unit

**Recommendation ⭐:** inches as the default measurement DISPLAY unit, Nigerian tailors work in inches. Scope: display + input defaults on web AND
mobile (formatters, measurement cards, manual entry, the capture height
field); cm stays canonical in storage, API payloads (`value_cm`,
`user_height_cm`), and the QC pipeline; the MI-13 cm/in toggle persists the
user's choice.

☑ Ratified 2026-07-23

## A-10 · Tailor measurement vocabulary (women/men templates)

**Recommendation ⭐:** adopt the field list collected from a practicing
Nigerian tailor as the canonical MANUAL measurement vocabulary, split into
two per-customer templates, **women** (18 measures; `hip` added 2026-12-03,
C24) and **men** (14; 8 shared), selected by a new `CUSTOMER.measurement_template` field
(`women | men`, nullable): the manual sheet interposes a one-time chooser
when unset and persists the answer, editable in profile settings. The
canonical field lists + advisory ranges live in flows/vault.md §2.
Historical sessions keep their recorded names: sessions are immutable and
the vocabulary is open by design.

☑ Ratified 2026-07-25

**A-10b addendum — one vocabulary, every method** ⭐: the tailor's fields
are the product vocabulary for EVERY measuring method. A camera scan maps
the customer's FULL template (women 17 / men 14) — TEST_MODE seeds and
the mock pipeline speak only this vocabulary (mock-ahead of the backend
recalibration, the `notification_prefs` pattern), and capture is
template-gated exactly like manual entry. The real `api/measure` 2-D
service keeps its px internals (capture-qc.md) until the recalibration
recalibration fulfills this contract server-side.

☑ Ratified 2026-07-30

## A-11 · Measurements ride the share sheet (opt-in on posts)

**Recommendation ⭐:** measurements are shareable as readable text — the
WhatsApp-to-tailor flow. Two surfaces: (1) the **vault** gains a Share
action that copies/shares the latest values as text ("Shoulder: 16.7 in"
per line, A-10 template order, active display unit) plus the product
link; (2) the **post share** becomes a two-option sheet — "share link"
(the current behavior) and "share link + my measurements" for
make-me-this-style requests. Body data NEVER rides a share by default:
the post option is a deliberate per-share choice, unchecked every time.

☑ Ratified 2026-07-31

## A-12 · Upload gate: nothing is stored before it is checked

**Recommendation ⭐:** every post photo or video and every thread attachment
is judged before it is stored: fashion and safety for posts, products, shows
and videos, safety only for avatars and attachments; the two measurement
photos are skipped. A refusal is a plain reason, never a silent drop; an
**unsure** photo (never a clear refusal) can be sent to staff with **Ask for
Review**, once, within 7 days, and staff approve or dismiss it in the existing
moderation queue. The gate fails closed (a slow or absent gate is a 503, never
an allow). It is a separate Python service (`api/moderation`) with the model
behind one seam; the model is SigLIP2 with Falconsai and SigLIP2 safety
checks, calibrated on a held-out set ([flows/upload-gate.md §7](flows/upload-gate.md#7-the-model)).
[flows/upload-gate.md](flows/upload-gate.md)

☑ Ratified as ruling C25 (3 Dec 2026)

## A-13 · Nearby recommendations is an account setting; model training is a consent

**Recommendation ⭐:** Privacy has two switches. **Use My City for Nearby
Recommendations** (`nearby_recommendations`) is an account setting in
`privacy_prefs`: on until the person switches it off, read and written by
`GET /me` and `PATCH /me`. The opt-in to use photos to improve the model
(`model_training`) is a consent document: off and unticked until granted, each
grant and each withdrawal a new record (the latest wins, and the consent
history shows it), and only an account aged 18 and over can grant it (a 13 to
17 account, approved by its parent or not, gets `403 forbidden` with reason
`minor_not_eligible`). A withdrawal removes that person's copies from the
training set in the next daily retention run. Web Settings, Privacy carries the
same two switches as the phone. [api.md §2.1](api.md)

Decided 10 Dec 2026 (#354, #469); amended 12 Dec 2026 (#469)

## A-14 · A shop's customers are asked for consent by link

**Recommendation ⭐:** A shop customer (a client-book entry with no Apparule account) agrees, or declines, from a signed
link the designer sends by email or text; no account, no sign-in. The page shows who asks, what for and which
measures, and the answer records its time, the version of the text, the link's subject (the entry and the designer) and
who answered. The customer can withdraw from the same link at any time. It reuses the parent approval link (a
single-purpose signed token in the URL fragment, decide once, withdraw later) and the client copy link's sender and limits;
there is no parallel mechanism. A customer aged 13 to 17 is answered for by a parent or guardian, and a customer under
13 can only decline. A decline or a withdrawal deletes the sessions, photos and copy links the designer holds for that
customer. Once a customer has been asked, the latest answer gates measuring them and sending their copy (the ticket
checks it); an entry nobody asked, or whose link the designer cancelled, works as before and the designer confirms.
Cuesoft is the controller of the records, so Apparule asks the customer itself rather than taking the shop's word.
[flows/designer.md §7](flows/designer.md)

Decided 13 Dec 2026 (#404, #406); built 15 Dec 2026

## System design (S-1 … S-15)

> **RATIFIED 2026-10-20 (boss).** The decisions in
> [system-design.md §13](system-design.md#13-decisions-to-ratify), approved as
> recommended, with the 2026-10-13 shared-bus amendment (X-11) applied where it
> changes them (S-8, S-9, S-13 below). S-3 reverses the datastore half of X-5
> and restores A-4. These supersede the system-shape parts of architecture.md,
> data-model.md §3 and deployment.md, which were rewritten from the design the
> same day; system-design.md §16 records what building it settled.

| ID | Decision | Status |
| --- | --- | --- |
| S-1 | Units: `web` · `api/common` (Go, CRUD) · `api/uploads` (Node, thin gateway) · `api/segmentation` (Python, was `measure`) · `api/commerce` (Python) | ☑ |
| S-2 | Kafka between services; no synchronous internal calls | ☑ |
| S-3 | Postgres (managed) is the system of record, `api/common` its only client; real-time by FCM push + polling; offline by a local cache in the app. Keeps X-5's Redis, secrets manager and Cloud Storage; sign-in stays in the API (X-1) | ☑ reverses X-5's datastore |
| S-4 | Asynchronous capture: create the session on `common`, upload with a ticket, `202` + polled status; `failed_qc {code, pose}`; per-pose retake ticket; file checks stay synchronous at the gateway | ☑ |
| S-5 | Claim-check: bytes only in Cloud Storage `tmp/` (24 h lifecycle), pointers on Kafka, `common` moves on save | ☑ |
| S-6 | Money decisions in `api/commerce` (provider-event matching, fee and payout arithmetic, transfers, refunds, reconciliation); `common` persists | ☑ |
| S-7 | Notification delivery in `api/commerce` (FCM, Brevo); `common` writes the rows | ☑ |
| S-8 | ~~Config and ledger propagate by transactional outbox, compacted topics.~~ **Amended by X-11:** transactional outbox, no compacted topics; the template travels in `capture.ready` and the ledger slice in `ledger.reconcile_requested` | ☑ |
| S-9 | ~~Worker pools for `segmentation` and `commerce`; `common` min 1.~~ **Amended by X-11 (2026-10-20):** every Cloud Run service scales to zero with request-based CPU; publishers settle their consumers with `POST /internal/settle`, which answers once the consumer has handled what is waiting (shared-messaging.md "Scale to zero"); sweeps as Cloud Scheduler POSTs to `/internal/jobs/<name>` on common | ☑ |
| S-10 | Transactional counters (no reconciliation job); feed ranking stays SQL in `common` until it becomes a model | ☑ |
| S-11 | Tenancy in depth: Postgres row-level security; per-prefix Storage IAM; the product's Kafka user | ☑ |
| S-12 | Paystack webhooks land on `common` (verify, store raw, outbox); interpretation in `commerce` | ☑ |
| S-13 | ~~Topics `apparule.<domain>.<event>`.~~ **Amended by X-11:** event types `apparule.<domain>.<event>` on the shared lanes `cuelabs.uploads`, `cuelabs.requests`, `cuelabs.results`; JSON Schemas in `api/common/contract/` | ☑ |
| S-14 | Ports: common 8080, segmentation 8081, uploads 8082, commerce 8083 | ☑ |
| S-15 | Upload tickets: `common` authorizes every upload first and issues a single-use, 5-minute Ed25519 ticket; the gateway verifies with the public key and is stateless | ☑ |

**On the shared bus (X-11):** Apparule's Kafka user is `apparule`; consumer
groups `apparule-common`, `apparule-segmentation`, `apparule-commerce`. The
keep-alive owner is a sibling product; Apparule runs no heartbeat or watchdog, and its
gateway answers `503` with `Retry-After` while the bus is away.

## Cross-cutting (shared with sibling products)

- **X-1 Central account service / identity (RATIFIED)**: sign-in is
  **passwordless and runs inside `api/common`**: Google, Sign in with Apple,
  or a six-digit code emailed to the address. The API drives the Google and
  Apple OAuth code flows (PKCE, state, nonce), upserts the account by provider
  subject (`google_sub`, `apple_sub`), links a returning person by verified
  email (never by Apple's private-relay address; only a verified, non-relay
  Apple email is stored, and one address names at most one account), hands
  the browser a one-time code, and signs its own session JWT (HS256, `JWT_SECRET`, lifetime
  `JWT_ACCESS_TTL`) plus a sealed session cookie (`SESSION_SECRET`,
  `SESSION_COOKIE_NAME`). An emailed code proves the address the same way and
  returns the same session. No third-party identity platform sits between the
  provider and the API. A central account service is not built yet, so each app
  replicates the sign-in screens **in-app** (own UI per its design system); a
  central facade can front the same sign-in later without contract changes, and
  the in-app screens then become optional, not obsolete. **Product-wide: no
  username/password signup or login.** The API has no password endpoint and
  rejects a Google account without a verified email (an Apple ID that shares
  none is keyed on `apple_sub` alone); both deployments
  (`apparule.cuesoft.io` and `apparule.com`) ship the same build and the same
  sign-in options. Deleting the account in app starts a 30-day grace that any
  sign-in cancels; the final retention sweep revokes the Apple authorization
  before it deletes [Decided 2026-12-03, matches the "30 days to change your
  mind" copy]. Full contract: [flows/auth.md](flows/auth.md). Environment and
  secrets live in your secrets manager. ☑
- **X-2 Docs platform**: GitBook org with **one space per product**,
  Git-synced from each repo's `docs/`; API refs rendered by **Scalar** from
  OpenAPI, embedded in each docs space. ☑
- **X-3 Cloud deployment target (RATIFIED)**: all backend
  services run on **Google Cloud Run** (per-service containers — the same
  `cuesoft/<repo>-<service>` images); frontends deploy to **Firebase App
  Hosting**. Helm + terraform in `deploy/` remain the **self-host** path —
  cloud and self-host share images, not manifests. ☑
- **X-4 AI platform (RATIFIED 2026-07-16)**: AI features use
  **Vertex AI** (Gemini via `{region}-aiplatform.googleapis.com`, ADC from the
  calling service's own service account;
  reference model `gemini-2.5-flash-lite`, region `us-central1`). No
  consumer-API keys to third-party AI vendors in cloud deployments — data
  stays inside GCP, which strengthens every privacy disclosure. Self-host
  fallback: bring-your-own Gemini/Groq key via env (existing code path). ☑
- **X-5 Data plane (RATIFIED 2026-07-16, per-product DB decided by delegation)**:
  *The datastore half is superseded by S-3 (2026-10-20): managed Postgres is
  the system of record, read and written only by `api/common`; the apps
  never read the database directly. Redis, the secrets manager and Cloud Storage below
  stand.*
  Firestore was the original choice and is gone (S-3); media lives in Cloud Storage.
  **Shared Redis**: one **managed Redis** instance, tenancy by
  **`REDIS_DB` index** (discrete `REDIS_HOST/PORT/USERNAME/PASSWORD/TLS/DB`
  vars), indices per product and config assigned in your secrets manager,
  which is the env source of truth. **Object storage**: the **default Cloud Storage bucket** in
  `<project-id>` (per-product prefixes `apparule/<env>/…`) for capture
  media, exports, and artifacts. Self-host compose keeps its bundled
  stores. ☑
- **X-6 Environments & deploy gating (RATIFIED 2026-07-16, revised
  2026-10-27 and 2026-12-08)**: two environments, secrets in your secrets
  manager. **Staging** (`stg`, the sandbox): "Deploy on merge to main", a
  merge to `main` that touches `api/**` deploys the API services (one that touches `web/**`
  builds the web image); the
  `Sandbox` GitHub environment holds the deploy identity. **Production**
  (`prd`, project `apparule-website`, owner 2026-12-08: "I said you can
  proceed with the production setup"): only a published GitHub release of a
  tag `vX.Y.Z` on `main` deploys, through `release-production.yml` in the
  protected `Production` environment, promoting the digests staging already
  deployed, and `release-images.yml` tags those tested images `X.Y.Z` on Docker Hub (the
  Helm chart carries the same version); CI itself never deploys. ☑
- **X-7 Transactional email (RATIFIED 2026-07-16)**: **Brevo REST
  API** for all product email (alert emails, money-event receipts, purge
  confirmations…) — `BREVO_API_KEY`, `BREVO_FROM_EMAIL`,
  `BREVO_FROM_NAME` in your secrets manager. **No SMTP anywhere**, existing SMTP/gomail
  plumbing retires when next touched. Revises U-4's Resend pick where it
  applied. ☑
- **X-8 Protocol standard (RATIFIED 2026-07-16)**: ecosystem APIs are
  **HTTP/JSON**. gRPC exists ONLY where the monitoring service needs it: **OTLP/gRPC ingest**
  (OTel industry standard, OBS-001), internal s2s (observability↔common),
  and the existing monitor control plane until monitors-v2. Cloud Run runs
  gRPC fine with end-to-end HTTP/2 (h2c) — already how api/common works.
  **Browser gRPC-Web + Envoy is a sunset path**: no new surface uses it
  (U-5); at monitors-v2 (OBS-006) the dashboard goes fully HTTP and Envoy
  retires from the cloud topology. apparule and the sibling products never adopt gRPC. ☑
- **X-9 Telemetry standard (RATIFIED 2026-07-16; changed by R103, 2026-12-10)**:
  **Datadog APM**, `dd-trace` in every service (Go `dd-trace-go`, Python
  `ddtrace`, Node and Next the shared observability library), running under
  Datadog's `serverless-init` on Cloud Run; browsers and phones use Datadog
  RUM. Every deploy sets `DD_VERSION`; trace context propagates across every
  HTTP call. Logs stay slog or structlog JSON on stdout (Cloud Logging) and
  reach Datadog on the export schedule. This replaces the original rule
  (OpenTelemetry SDKs exporting OTLP to the monitoring service); the issues that
  asked for OpenTelemetry count as done. Operational telemetry is SEPARATE from
  product analytics events (the monitoring service `/v1/events` counters), never
  mixed. Detail: engineering.md Telemetry. ☑
- **X-10 Identity, profile & KYC tiers (RATIFIED 2026-07-16)**: layered on
  X-1 — passwordless sign-in stays the only credential; tiers add profile data and
  verification, never alternative logins. **Tier 0 — verified identity** (all
  products): a provider subject (`google_sub` or `apple_sub`) or a code-verified email, plus a verified email; grants all read/basic use.
  **Tier 1, self-attested profile & location** (captured in product
  profile/settings; sensitive PII, never logged): apparule = bio + profile
  location {city, state, country} powering proximity-ranked designer
  recommendations ("near me") and delivery-address pre-fill (delivery address
  itself stays frozen per order); sibling products add their own tier-1 fields (for example a
  tax-jurisdiction location or an org timezone). **Tier 2, provider-verified
  financial identity** (only where money moves or government filings
  generate; store provider refs + verification state, never raw government
  IDs): apparule designer payouts = Paystack bank resolution, BVN-backed
  (already ratified A-2, canonized as the ecosystem pattern); sibling
  products add their own filing identities where they file.
  **Rules**: tiers gate capabilities, never sign-in; KYC state machines +
  error codes live in flow docs (apparule kyc_incomplete/post_unavailable is
  the template); tier-2 fields are high-sensitivity in every data-model §4
  classification; verification is delegated to the money/filing provider, no in-house document review. ☑
- **X-11 Shared message bus (RATIFIED, boss 2026-10-13)**: apparule
  and its sibling products share **one Kafka service** under the CueLABS
  shared-messaging contract (read it before designing any Kafka use). Three topics ("lanes") serve every product:
  `cuelabs.uploads` (gateway → control plane), `cuelabs.requests` (control
  plane → processing), `cuelabs.results` (processing → control plane); two
  more are held in reserve and need a decision. Event types are
  `<product>.<domain>.<event>`; consumers read the type first and skip what
  isn't theirs. **Payloads go by pointer** (claim-check in the product's own
  storage prefix) because every product can read the lanes. No compacted
  topics: config travels in requests or as a snapshot object. Retention is
  the service's fixed setting, so nothing may depend on the bus keeping a
  message for more than a day; each control plane re-sends overdue work
  from its own store. One Kafka user per product (`apparule` here); consumer groups `<product>-<service>`. The service powers off
  after 24 h with no traffic and drops its messages: **keep-alive owner is
  a sibling product** (its `api/common` reaper sends a heartbeat every 6 h and powers
  the service back on through the provider's API); apparule and the other
  sibling run no heartbeat or watchdog. Bulk data never rides the bus (the monitoring service telemetry
  goes through the OpenTelemetry Collector instead). ☑
- **X-12 Hosted bus on Google Pub/Sub (owner, 2026-12-21, D4)**: amends X-11
  for hosted Apparule only. On GCP every service runs `BUS_DRIVER=pubsub`: per-product
  topics `apparule-uploads`, `apparule-requests`, `apparule-results` and
  `apparule-dead-letter` (Pub/Sub names hold no dots), one subscription per consumer
  with a filter on the `type` attribute in place of "read and skip", ordering by
  today's Kafka key where a consumer needs it (common's uploads and results, commerce,
  live-provider). Consumers are push endpoints (`/internal/pubsub…`, OIDC from
  `apparule-push`) running the same per-message routine as the Kafka consumer;
  try-on reads by streaming pull (its handlers outlast the push ack limit), woken by
  a doorbell push. No settle drains, wake calls or broker gates on that path; the
  outbox, sweeps and idempotent handlers stay, and `/internal/settle` only flushes.
  Self-host (compose, Helm) keeps Kafka (`BUS_DRIVER=kafka`, the default), and the
  same switch is the production way back. Envelope, claim check and schemas are
  unchanged. Commerce's money events (`payments.outcome`, `ads.campaign_state`) have
  their own topic, `apparule-payments`, that only commerce may publish to (they
  mark orders paid and turn paid ads on, so no other worker may send them; one
  topic keeps an ad charge and its state in order). Phase 1 moves the traffic and
  common's results route only warns on them; phase 2 makes that route refuse them
  (contract README). ☑

## Mobile (apparule-only)

> Mobile is authorized for apparule alone (2026-07-21, explicit) — no
> sibling product carries a mobile app in its PRD. These decisions execute the
> ratified org SKILL.md "Mobile (Flutter)
> implementation standard" against `mobile/flutter`; full detail lives in
> [mobile-implementation.md](mobile-implementation.md).

- **M-1 Flutter standard ratification (RATIFIED 2026-07-21)**: the org
  SKILL.md canon governs
  `mobile/flutter`; mobile-implementation.md carries the full contract.
  Toolchain: **Flutter 3.44.7 / Dart 3.12**, pinned via **FVM**
  (`.fvmrc` is the source of truth, mirrored in `pubspec.yaml`); Android
  floor **API 24**, iOS floor 15 (Firebase iOS SDK 12's minimum, the
  original floor-13 ratification predated the §9 auth wiring); **SwiftPM**
  is the iOS dependency
  default (CocoaPods' registry goes read-only 2026-12-02, so no new
  CocoaPods dependency is added, the salvaged iOS shell migrates to
  SwiftPM in the restructure phase). ☑
- **M-2 Architecture & state acceptances (RATIFIED 2026-07-21)**: the
  official Flutter **MVVM + Repository** vocabulary, organized
  **feature-first** (`lib/src/features/<feature>/{presentation,domain,
  data}` + `src/{app,routing,core}`, no separate `application/` layer);
  **Riverpod 3 with codegen** for state and DI (provider overrides per
  environment; no `get_it` second container), Bloc rejected as
  boilerplate for this app's size, GetX rejected as not standards-grade,
  and the legacy `provider ^6.0.5` package is superseded outright, not
  bridged; **go_router + go_router_builder** typed routes accepted **in
  maintenance mode** (first-party; revisit only on a successor package),
  `StatefulShellRoute` driving the tab shell (pages.md Part C: built
  Home·Explore·➕·Orders·Profile, target Home·Reels·Messages·Discover·You, C43) with one top-level auth `redirect` off the
  session provider. ☑
- **M-3 Legacy auth retirement, X-1 execution via the quarantine
  pattern (RATIFIED 2026-07-21, revised same day)**:
  the entire legacy `lib/src/features/auth/` (9 files: password +
  phone/SMS + email-OTP flows, the `sms_autofill` dependency,
  `form_provider`) is **quarantined into `lib/legacy/` at the auth
  cutover, never migrated**, canon-violation CV-1 in the legacy audit
  ledger, and actually removed only after the Google-only replacement
  ships AND the user gives an explicit removal go (the web legacy
  pattern: route-by-route replacement, end-of-program authorized
  sweeps). Replacement is the Google-only API-session flow (§9 of
  mobile-implementation.md); the retirement list per **flows/auth.md
  §5**: `login_page` becomes the single auth screen, and
  `sign_up_form`, `sign_up_screen`, `forgot_password`, `reset_password`,
  `verify_email`, `sms_verification`, `verify_account` are retired by
  name. `models/user.dart` (prefs-string identity, CV-2) quarantines
  with it. Quarantined code is excluded from assets, analysis, CI, and
  builds (mobile-implementation.md §11). *Executed 2026-07-22*: both
  removal conditions met, the Google-only replacement shipped (C1 at
  the auth cutover; QA-convergence ledger all-PASS/FIXED) and the user
  gave the explicit removal go (decided 2026-07-22) — the quarantine
  (`lib/legacy/`, `assets/legacy/`, `legacy/web-scaffold/`,
  `legacy/android-agp7/`) was deleted with its excludes;
  mobile-implementation.md §11 carries the removed register. ☑
- **M-4 Android API floor (RATIFIED 2026-07-21)**: **minSdkVersion 24**
  (the legacy value, confirmed against the ratified standard's floor), carried forward, not raised. The Android project is regenerated to
  current tooling (AGP 8+, Kotlin DSL, package renamed off the stale
  `com.example.apparule` to match the real `io.cuesoft.apparule`
  applicationId, ARCore/Sceneform dependencies dropped, DEBUG-key release
  signing replaced) as part of the toolchain-floor migration step — no
  behavior change. ☑
- **M-5 Mock-first sequencing, API last (RATIFIED 2026-07-21)**: mirrors
  the web `TEST_MODE` contract (web-implementation.md §5), every
  repository ships abstract with `*Remote` and `*Fake` implementations;
  fakes read seeded narrative JSON from flavor-scoped `assets/seed/`
  (`dev`/`prod` entrypoints run entirely on fakes), tied to the **same
  designer/order/vault personas** as the web mock server's seed
  (web-implementation.md §6) so both clients tell one coherent demo.
  API wiring is the **last** migration step, behind unchanged repository
  interfaces — no ViewModel or screen changes at that step.
  **Addendum, auth posture (user, 2026-07-22)**: the TEST_MODE-parity
  fakes (both flavors riding `AuthRepositoryFake` over the real
  session-lifecycle seam) are the **ratified state until phase 4**; the API sign-in wiring steps stay documented
  (mobile-implementation.md §9) but gated behind an explicit
  phase-4 go. ☑
- **M-6 Single-photo measurement reaffirmation (RATIFIED 2026-07-21, REVERSED by M-10, 2026-07-22; kept for the audit trail)**: reaffirmed
  the **one frontal photo + height** canon as the docs then stood (api.md
  `POST /measure`; capture-qc.md; flows/vault.md §1), leaving it
  unchanged by the mobile rebuild, the legacy two-pose
  `guide_screen.dart` (front + side) was to be **rewritten** to one
  pose, not extended (CV-4). C6 kept the silhouette overlay + 3-2-1
  countdown (the legacy `countdown.dart` salvaged as-is), the
  `mediapipe_2d_v2` height-scale correction, capture-qc.md's
  first-failure-only QC surfacing, and the manual-entry fallback — all
  of which carried into M-10's two-photo flow, the canon now in force. ☑
- **M-7 Flavor model, two flavors, sandbox is production (RATIFIED
  2026-07-22)**: mobile ships exactly `dev` (fake
  repositories, `applicationIdSuffix ".dev"`) and `prod` (bare
  `io.cuesoft.apparule`, the push-notification Firebase project, your secrets manager
  config), the single-environment model treats the one deployed
  environment as production, so a `prd`-vs-`stg` split encodes an environment
  that does not exist (X-6). The generic dev/stg/prd trio from the
  industry-standard research is explicitly rejected. A third flavor
  appears only if a separate production environment is ratified;
  the bare application id already rides `prod` so identity migrates
  cleanly. ☑
- **M-8 Canvas-first rule (RATIFIED 2026-07-22, org
  canon)**: every shipped screen
  has a Figma frame; a frameless screen is **designed first or dropped**.
  Applied same-day, both ways: the mobile `/create` composer placeholder
  was **dropped** (no frame, the designer composer arrives
  designed-first with its own canvas frames), and the C6 guide, where
  "existing guide screens restyled" had resolved to frameless 2023
  legacy art, was **designed first** (six GuidePage frames landed
  before the rebuild lane touched the screen). The canvas leads;
  pages.md rows may not point at unframed screens. ☑
- **M-9 Centered header-bar titles (RATIFIED 2026-07-22)**: sub and over-media app-bar titles center on the **full
  bar width** — an absolute, full-width, center-aligned text layer over
  the bar, never an in-flow element between the slots (in-flow titles
  grow into hidden trailing slots and skew off-center). Leading/trailing
  slots stay in-flow at the edges; the title's horizontal padding
  reserves the widest slot. `root` bars (brand wordmark/username, left)
  are exempt. **Chrome-scoped**: the rule governs header bars only, in-content page titles (the dashboard's h1s, IG-desktop idiom) stay
  left-aligned; never center page-body titles. Spec: design.md §8.2b
  AppBar row. ☑
- **M-10 Two-photo capture (RATIFIED 2026-07-22, REVERSES M-6)**: the product mechanic is **two photos, front + side
  (right profile), plus height**. The reversal chain, honestly: M-6 was
  ratified from the docs' one-photo contracts as they then stood (api.md
  `POST /measure`, capture-qc.md, flows/vault.md §1); the decision was that
  the web marketing copy ("Two photos. A perfect fit.") was the true
  product intent all along — the **docs, not the copy, had drifted**.
  The contracts now carry the two-photo canon: api.md `POST /measure`
  takes multipart `image_front` + `image_side` + `user_height_cm`;
  capture-qc.md defines **per-pose QC** (the front pose keeps the
  frontality table; the side pose gets a profile-orientation check, `not_side_profile`, and an arms-relaxed check in place of the front
  pose's arms rule; first-failure-only **per pose**, and a pose-2 failure
  never discards an accepted pose 1); flows/vault.md §1 runs the
  two-capture sequence (front → side → processing; a QC retry re-enters
  the failing pose, never advances the pose counter); pages.md C6 and
  mobile-implementation.md §10 describe the two-pose flow with the 5-step
  guide (side pose included); the `mediapipe_2d_v2` formula gains the
  side-pose contribution, girth estimation from two views, marked
  **[Specified: measurement pipeline recalibration needed]** for the
  backend phase. ☑
- **M-11 Unified create semantics (RATIFIED 2026-07-22)**: the ➕/Create action opens a **two-option chooser on
  both platforms** — "Take measurements" (capture) and "Post an outfit"
  (designer-gated: non-designers route to become-a-designer). Supersedes
  the divergence where web Create was composer-only and mobile ➕ was
  capture-only — each client was per its contract; the **contracts** had
  diverged. The mobile composer (**C15**) is **authorized design-first**
  (M-8): canvas frames come next, mirroring the web B5 composer, and the
  build follows once the frames ratify; until C15 ships, mobile's
  chooser offers capture + become-a-designer only. ☑
- **M-12 Web measurement capture is upload-only (RATIFIED 2026-07-22)**: web users **upload** the two photos, front + side
  files into the same endpoint and per-pose QC pipeline (M-10). The
  webcam capture flow is **removed** from web: full-body webcam capture
  is rejected UX (desk-height lens; no way to frame yourself and reach
  the controls). The web vault entry surfaces a "best experience: guided
  capture on the mobile app" hint; mobile keeps the live guided camera.
  The composer create flow is upload/import on **both** platforms
  (already the web idiom; C15 mobile uses the device picker) — no live
  camera enters the composer. api.md is unchanged beyond M-10: the
  endpoint takes two images regardless of source. ☑
- **M-13 Mobile sign-in rides the API's SSO handoff (RATIFIED
  2026-10-28: the same sign-in methods across
  every client)**: the app opens the API's Google or Apple sign-in in a browser tab, the
  API hands back to `apparule://app`, and the app exchanges the handoff
  (PKCE verifier) for a session token sent as Bearer. Firebase Auth is
  retired on mobile (`firebase_auth` and `google_sign_in` removed);
  `firebase_core` stays for push. Brings mobile in line with X-1's API-driven
  sign-in; the emailed code is two API calls with no browser tab. Apple shows on iOS and web. ☑
- **M-14 Offline scope: drafts and the kept account, nothing else (RECORDED
  2026-12-15, read from `mobile/flutter/lib/src`; closes system-design.md §15
  Q3 and #385)**: the app is online-first and keeps no offline copy of the
  vault, the feed or any other server data. There is no database and no
  connectivity package; what survives a lost connection or a killed app is
  exactly this:
  - **Capture draft** (`capture_draft_store.dart`): both accepted photos, the
    height, weight and the attempt's idempotency key, in secure storage beside
    the token, cleared on sign-out. Reopening Capture with both photos resends
    them under the same key; the upload itself retries a lost connection three
    times (1 s, 2 s, 4 s).
  - **Request draft** (`request_draft_store.dart`): the outfit, vault session,
    notes, budget, fabric, colour, date and delivery address typed, the step and
    the attempt's key, in secure storage until the order is created, cleared on
    sign-out.
  - **Signed-in account**: the token is in secure storage and the last `/me`
    answer is kept for it, so a relaunch opens signed in without waiting on the
    network; an unreachable API keeps the session (only a 401 signs out). The
    parent-approval hold uses the account this device last read as needing none
    and otherwise fails closed while offline.
  - **Capabilities report**: the last answer is kept in SharedPreferences and a
    cold start opens on it when the read fails; with none kept the boot screen
    offers Retry. Buying a promotion fails closed (never offered on a cached or
    unread answer).
  - **Settings and pictures**: theme, language, height unit and one-time flags
    in SharedPreferences; images fetched with a signed link are kept in the disk
    cache under the link without its signature, so seen pictures can redraw.
  - **Not kept**: vault sessions and measurements, the feed, posts, orders,
    messages and search results. Try On pictures are held in memory only (they
    are private to the shopper and never written to disk), and `/me` is reused
    for 10 seconds in memory. These read the API each time; a failed load shows
    one sentence and Retry, with the offline glyph on the ads campaign screen,
    and nothing queues a write to send later (a failed upload shows its offline
    or retry note).
  - **Unclear in the code**: no screen is documented or tested as working fully
    offline, and the disk-cache lifetime of pictures is the package's default,
    not set here. Whether the vault should read offline (the other option in
    §15 Q3) is not decided by this entry. ☑

## Customer bears Paystack fees (owner, 15 Dec 2026)

- **Rule**: the Paystack account makes the customer pay the processing fee. A charge is `requested_amount + fees`, and `amount` on `charge.success` and verify-transaction is that total.
- **Settlement**: a charge settles against `requested_amount` (`amount` when Paystack states no `requested_amount`), for ads, orders and tickets alike, and in the chargeback and reconcile checks. A charge for less than requested, or for more than requested plus `fees`, is rejected or flagged (`amount_mismatch`, `payment_amount_mismatch`). Currency must still match.
- **Escrow and payout**: both rest on the requested amount, so the seller's escrow, the platform fee and the payout never include the customer's fee. The ledger records no processor-fee line (provider fees are absorbed elsewhere, D76); the fee is logged by commerce ("paystack fees borne by the customer") with the reference, requested amount, fees and charged amount.
- **Refunds (owner, 15 Dec 2026: item price only)**: a refund returns the item price (the requested amount). The customer's Paystack processing fee is non-refundable; Paystack itself does not return its fee. Refund logic is unchanged. The rule is shown to the customer: "Paystack's processing fee is added at checkout and isn't refunded." beside the total before a Paystack payment (web ad and order pay, app ad and order pay), and the refund email and notification for a Paystack payment end with "Paystack's processing fee isn't refunded." beside the refunded amount. Copy is in all five languages.
- **From 25 January 2027, 00:00 in Lagos (`REFUND_TERMS_FROM`, `2027-01-24T23:00:00Z`)**: the day an order was paid decides. An order paid before it is refunded in full: commerce refunds the item price and a person gives Paystack's processing fee back by hand. Staff can't settle its dispute in part. An order paid from then on is refunded the item price, in full or in part, and the fee stays with Paystack. The paid time is the provider's own (`payment.paid_at`); an order booked from that moment on without one is not settled in part. The checkout line says the fee isn't refundable only from that moment (`fee_refunded` on the order).
