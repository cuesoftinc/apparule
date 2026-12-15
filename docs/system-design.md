# Apparule — System Design

> **Status: [Decided] v1 — ratified 2026-10-20** (S-1…S-15 in
> [decisions.md](decisions.md#system-design-s-1--s-15), approved by the boss,
> with the 2026-10-13 shared-bus amendment, X-11, folded in). Built the same
> day; §16 records what building it settled. This document replaces the
> system design described across `architecture.md` §1–§3, §6 and §8,
> `data-model.md` §3, and `deployment.md` §1 and §4, which were rewritten
> from it. It keeps every **product** decision in [decisions.md](decisions.md)
> (A-1…A-11, M-*, and X-1…X-11 apart from the datastore half of X-5) and
> every **behavioural** contract in the flow docs (vault, request, designer,
> auth, order lifecycle, capture QC thresholds). What it replaces is the
> **shape of the system**: service boundaries, transports, data ownership,
> and where each piece of work runs. It supersedes the earlier "Apparule
> Pipeline" draft, which covered the capture pipeline only.
>
> **Language rule (CueLABS standard, applied the same way as the monitoring service's
> system design):**
>
> - **Go does CRUD only.** `api/common` owns and persists all data.
> - **Python does all processing:** every decision, such as pose QC,
>   measurements, payout amounts, and whether a payment matches.
> - **The gateway is thin.** It validates and hands off (Node, NestJS).
> - **No serverless functions.** The standard reserves them for probes,
>   and Apparule has none.
>
> Services are named by function and connected through Kafka.
>
> **On the shared message bus (X-11).** Apparule's Kafka is the one service
> shared with the sibling products, under a shared messaging contract:
> three shared lanes, pointer-only
> payloads, no compacted topics, the service's own retention (up to 3 days),
> one Kafka user (`apparule`), and a sibling product as the keep-alive owner. Every
> section below is written for it.

## Contents

1. Why redesign — audit of the current design
2. Design drivers
3. Architecture overview
4. Services
5. Data architecture
6. Key flows
7. API surface
8. Security and tenancy
9. Reliability, failure modes, and capacity
10. Deployment topology
11. Repository layout
12. Doc map — keep, change, retire
13. Decisions to ratify
14. Migration plan
15. Open questions

---

## 1. Why redesign — audit of the current design **[Current docs]**

This audit is of the **documented design** (architecture.md, data-model.md,
deployment.md, api.md, and the flow docs), not the code, which is still a
prototype. The product grew on 2026-07-16 from a measurement tool into a
social-commerce app (prd.md §9), but the system shape stayed the
two-service one it started with.

| #   | Finding                                                                                                                                                                                                                                                                                                                                                     | Evidence                                                                            | Consequence                                                                                                                                          |
| --- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------- |
| F1  | **Clients read the database directly.** Firestore was chosen _for_ its real-time listeners and offline sync, which means the apps subscribe to the store themselves.                                                                                                                                                                                        | X-5 rationale; engineering.md §6 "Firestore emulator rules tests"; data-model.md §3 | Breaks "one owner per store": `api/common` stops being the only reader, and authorization splits between Go middleware and Firestore security rules. |
| F2  | **Money lives in a store without relational transactions.** The payments ledger, escrow, payouts and refunds need ACID across several rows; X-5 already concedes an "escape hatch" to Postgres for the ledger.                                                                                                                                              | X-5; order-lifecycle.md §3; the money-invariant test (engineering.md §6)            | Either two systems of record for one order, or money correctness resting on Firestore transaction limits.                                            |
| F3  | **Counters need a reconciliation job.** Likes, saves and follower counts drift in Firestore's distributed counters, so an hourly job repairs them.                                                                                                                                                                                                          | architecture.md §8 J5                                                               | A symptom of F1: work that a relational store does in the same transaction.                                                                          |
| F4  | **The measurement pipeline is a synchronous internal call.** `common` receives both images, stores them, then calls `api/measure` over HTTP and waits up to 30 s inside the user's request.                                                                                                                                                                 | architecture.md §4.3, §8; flows/vault.md "Pipeline timeout (>30s)"                  | A slow or cold `measure` fails the upload. The Go CRUD service handles 20 MB of image bytes per capture. There's no buffer if `measure` is down.     |
| F5  | **Go makes decisions.** Payment reconciliation, payout and fee arithmetic, and interpreting Paystack webhooks all sit in `api/common` job entrypoints and handlers.                                                                                                                                                                                         | architecture.md §8 (J4, `/webhooks/payments`)                                       | Breaks the standard, which says Go only does CRUD.                                                                                                   |
| F6  | **No gateway.** All uploads (captures, post media, thread attachments) land on the CRUD service.                                                                                                                                                                                                                                                            | api.md §2, §5                                                                       | The control-plane API and the byte-heavy upload path scale and fail together.                                                                        |
| F7  | **The pipeline draft gave the gateway a database.** `uploads` wrote a Postgres staging row, and that row had no cleanup path.                                                                                                                                                                                                                               | Apparule Pipeline artifact, open item 3                                             | Breaks the standard's "gateway owns no persisted state"; leaves stale rows.                                                                          |
| F8  | **Kafka consumers on scale-to-zero services.** The runtime table sets `common` and `measure` to min 0; a queue consumer at zero instances never wakes.                                                                                                                                                                                                      | deployment.md §4                                                                    | The pipeline draft would silently stop once idle.                                                                                                    |
| F9  | **The QC contract assumes a synchronous pipeline.** The upload request itself returns `422` per pose.                                                                                                                                                                                                                                                       | flows/vault.md §1 step contracts; capture-qc.md                                     | Any queue between upload and QC breaks this contract; it has to be restated as a status.                                                             |
| F10 | **The docs disagree with each other.** architecture.md §2 says Flutter may call `measure` directly for self-host; deployment.md §4 says `measure` has no public ingress; A-4 says Postgres, X-5 says Firestore, data-model.md §2 is drawn relationally. Apparule's place as an the monitoring service customer (events + OTLP) isn't in any system picture. | —                                                                                   | Contributors can't tell which design is current.                                                                                                     |

What _is_ solid and carries forward: every product decision (A-1…A-11,
M-*, X-1…X-10 except X-5's datastore), the flow docs and order state
machine, the capture-QC thresholds and error codes, the engineering
contracts (error envelope, authorization matrix, rate limits, never-log
list, CORS), the web mock API (already a complete HTTP contract, §7.3),
the CI/CD and merge-to-main deploy model (X-6), and the Helm/Terraform
self-host path.

---

## 2. Design drivers

| #   | Driver                                                 | Design response                                                                                                                                                                                                                                                                                                                                                                       |
| --- | ------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| D1  | **Body data is the most sensitive thing we hold.**     | Nothing is stored until `common` has authorized it: consent, ownership and account state are checked before a byte is accepted (upload tickets, §6.1). Claim-check: image bytes only ever sit in Cloud Storage, Kafka carries pointers. Temporary images expire in 24 h; confirmed ones after 30 days. Measurement topics keep 24 h. Nothing sensitive is logged (engineering.md §5). |
| D2  | **Language by role** (the standard's pipeline rule).   | Go = CRUD (`common`). Python = processing (`segmentation`, `commerce`). Node = thin gateway (`uploads`).                                                                                                                                                                                                                                                                              |
| D3  | **One owner per store.**                               | Postgres is read and written only by `api/common`. No client, and no other service, opens it. Go owns the schema.                                                                                                                                                                                                                                                                     |
| D4  | **Asynchronous between services, with no exceptions.** | Kafka carries every handoff. There are no synchronous internal calls at all; Python services get the reference data they need inside the message (no compacted topics, X-11). No gRPC.                                                                                                                                                                                                |
| D5  | **Money is exact and auditable.**                      | Ledger in Postgres with ACID transactions; raw provider events stored before anything acts on them; every money decision made in `commerce`, persisted by `common`, and reconciled hourly against Paystack; everything idempotent by provider reference.                                                                                                                              |
| D6  | **Reference data travels with the work.**              | `api/common` writes every hand-off through a transactional outbox; the request carries the reference data its decision needs (the customer's measurement template in `capture.ready`, the ledger slice in `ledger.reconcile_requested`).                                                                                                                                              |
| D7  | **Users see progress, not a hanging request.**         | Every asynchronous step has a status row owned by `common` that the client polls ("keep refreshing"), plus an FCM push when the result is ready.                                                                                                                                                                                                                                      |
| D8  | **Separate fates for separate work.**                  | Heavy image inference (`segmentation`) and money/notifications (`commerce`) are different services, so a slow model never delays a payout or a push.                                                                                                                                                                                                                                  |
| D9  | **One set of images for cloud and self-host.**         | Every managed dependency has a single-container self-host equivalent (Postgres, Kafka KRaft, Redis, MinIO for Cloud Storage).                                                                                                                                                                                                                                                         |

---

## 3. Architecture overview

```mermaid
flowchart LR
    subgraph Clients
        APP[Flutter app]
        BR[Browser]
        PS[Paystack]
    end

    subgraph Edge
        WEB[web — Next.js<br/>App Hosting + CDN]
    end

    COMMON[api/common, Go<br/>CRUD · auth · feed · orders · outbox · sweeps]
    UP[api/uploads, Node<br/>thin gateway]

    subgraph Python, processing
        SEG[api/segmentation, Python<br/>pose QC · measurements]
        MOD[api/moderation, Python<br/>upload gate classifier]
        COM[api/commerce, Python<br/>payouts · refunds · reconciliation · notify]
    end

    PG[(managed Postgres)]
    GCS[(Cloud Storage)]
    R[(managed Redis)]
    K[[Kafka]]
    UPS[the monitoring service<br/>events]
    EXT[Paystack API · FCM · Brevo]

    APP --> COMMON
    BR --> WEB
    BR -->|upload + ticket| UP
    WEB -->|/api/v1/* proxy| COMMON
    PS -->|webhooks| COMMON
    APP -->|upload + ticket| UP

    UP -->|cleaned images, before storing| MOD
    UP -->|temp images| GCS
    UP -->|pointers| K
    COMMON --> PG
    COMMON -->|move on save| GCS
    COMMON -->|config · ready · transitions| K
    K -->|results · outcomes| COMMON
    K -->|capture ready| SEG -->|measured| K
    SEG -.->|read temp images| GCS
    K -->|transitions · provider events · notifications| COM -->|outcomes| K
    COM --> EXT
    COMMON -.- R
    COMMON & UP & SEG & MOD & COM -.->|events| UPS
```

---

## 4. Services

Four deployables we write (web, one Go, one Node, two Python). Ports follow
the standard: `api/common` 8080, then each service in the order it was
added. `segmentation` is today's `measure` renamed, so it keeps 8081.
(The pipeline draft numbered these differently; this supersedes it.)

| Unit               | Lang              | Role         | Responsibility                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          | Owns                                                         | Port |
| ------------------ | ----------------- | ------------ | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------ | ---- |
| `web`              | Next.js           | Frontend     | Landing, docs hub, `/docs/api`, dashboard (feed, vault, requests, designer workspace, moderation)                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       | —                                                            | 3000 |
| `api/common`       | **Go**            | **CRUD**     | The whole product API: Google sign-in and session JWTs, accounts, workspaces, customers, consent, instance requests, vault and sessions, posts, follows, likes, saves, comments, feed and explore queries, requests and the order state machine's user-driven transitions, threads, reports and blocks, notification rows, exports. **Authorizes every upload** and issues a signed upload ticket for it, counting the bytes it authorizes against the daily upload quota (§6.1). **Receives Paystack webhooks** (verify signature, store the event's money fields). **Outbox publisher.** **Scheduled sweeps** (lookup-then-write: quote expiry, auto-confirm, escrow timeout, retention purge). Persists every decision Python makes. | **Postgres** (sole client), Cloud Storage confirmed prefixes | 8080 |
| `api/segmentation` | **Python**        | Processing   | Per-pose image pre-checks and pose QC (capture-qc.md), measurement extraction against the customer's A-10 template, per-measurement confidence. MediaPipe 2-D today; SMPL at Phase E.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   | nothing; reads temp images, emits via Kafka                  | 8081 |
| `api/uploads`      | **Node** (NestJS) | Thin gateway | Capture photos (front + side), post media, thread attachments: verifies the upload ticket `common` issued (public key, no call), type/size/decode checks against the ticket's limits, EXIF and GPS stripping, write to temporary Cloud Storage, pointer → Kafka. Stateless.                                                                                                                                                                                                                                                                                                                                                                                                                                                             | nothing: no database, no Redis, only `common`'s public keys  | 8082 |
| `api/moderation`   | **Python**        | Processing   | The upload gate (ruling C25, flows/upload-gate.md): fashion and safety verdicts on the cleaned images and sampled video frames `uploads` sends before it stores anything. Stateless; classifier behind one seam; fails closed.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          | nothing; reads nothing, writes nothing                       | 8084 |
| `api/commerce`     | **Python**        | Processing   | **Money:** interprets Paystack events (does this charge settle order X for amount Y?), computes payout = quote − 10 % fee, executes transfers and refunds through the Paystack API, reconciles the ledger against Paystack hourly. **Notify:** delivers push (FCM) and money emails (Brevo) for every notification row `common` writes.                                                                                                                                                                                                                                                                                                                                                                                                 | nothing; its view of the ledger comes from Kafka             | 8083 |

**Retired:** the synchronous `common → measure` HTTP call and its Cloud Run
IAM wiring; `/measure` as a public endpoint in cloud; the counter
reconciliation job (J5); the Firestore data layer and security rules; the
pipeline draft's Postgres staging table.

**Why these boundaries.**

- **`uploads` is separate from `common`** so 20 MB of image bytes per
  capture never queue in front of, or starve, the product API, and so
  the API can be scaled without scaling the upload path.
- **`commerce` is separate from `segmentation`** because a slow model,
  a cold 2 GiB instance or (later) a GPU queue must never delay a payout,
  a refund or an "order funded" push.
- **Notifications ride in `commerce`** because most push-worthy events are
  order transitions (order-lifecycle.md §4). Social pushes (likes, follows,
  comments) are batched and low-priority in the same consumer.
- **Feed ranking stays in `common`** for now. v1 ranking is recency plus
  follow affinity plus a proximity tier (api.md §5), which is an `ORDER BY`
  over data Go owns. When ranking becomes a model, it moves to Python
  (S-10).

### 4.1 The social set: stories, Reels, messages, live, ads **[Specified 2026-12-04, not built]**

Ruling C38 and defaults D64 to D86 add the rest of a social app. The design reuses the services above and adds two,
because two concerns have no owner yet. Nothing here is built; the code has no table, route or screen for any of it.

| Concern                                                             | Lives in                                                                                                                     | Why there                                                                                                    |
| ------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------ |
| Stories (rows, 24 h expiry, views, tray)                            | `api/common` (Postgres, `stories_purge` sweep)                                                                               | CRUD over data Go owns; the tray is a query like the feed                                                    |
| Story and Reel upload, re-encode, gate                              | `api/uploads` (video route) and `api/moderation`                                                                             | the gateway already has the sandboxed re-encoder and the gate already scores video (flows/upload-gate.md §6) |
| Reels: posts, feed, likes, comments, views                          | `api/common`                                                                                                                 | a Reel is a post of kind `reel`; likes, saves, comments and reports are unchanged                            |
| Reels transcoding and storage                                       | **new `api/media`** (Python) with Google Transcoder API (C12), output in Cloud Storage `media/video/`, played from Cloud CDN | see below                                                                                                    |
| Chat: persistence, authorization, blocks, requests, push rows       | `api/common`                                                                                                                 | the data is Postgres rows under row-level security; every rule is a check on it                              |
| Chat realtime (sockets)                                             | **new `api/realtime`** (Node)                                                                                                | see below                                                                                                    |
| Live streaming: channels, ingest, playback, frame checks, recording | **new `api/media`** with Google Live Stream API (self-host: MediaMTX); frames judged by `api/moderation`                     | the same long vendor jobs as transcoding                                                                     |
| Live comments, events, RSVPs, fashion weeks                         | `api/common` (the sockets only ping)                                                                                         | CRUD                                                                                                         |
| Ads: campaigns, creatives, rate card, serving, caps, reports        | `api/common`                                                                                                                 | serving is an `ORDER BY` with Redis counters, like the feed (§4 boundary on feed ranking)                    |
| Ads: charge, ledger, spend recognition, refunds, state              | `api/commerce`                                                                                                               | every money decision is made in `commerce` and persisted by `common` (D5)                                    |
| Ads: creative review                                                | `api/moderation` plus the existing staff queue                                                                               | the gate and the queue already own judgement and appeals                                                     |
| Notifications for all of it                                         | rows in `common`, delivery by `commerce`                                                                                     | unchanged (§6.5)                                                                                             |

**The two new services, each with its one-line reason.**

- `api/media` (Python, port 8085): transcoding and live channels are long, vendor-polled jobs (minutes to hours) that must not hold the stateless
  gateway or delay a payout in `commerce`. It owns no store; it consumes `media.transcode_requested` and `live.*` requests,
  talks to the provider through an adapter (`TRANSCODER=gcp|ffmpeg`, `LIVE_PROVIDER=gcp|mediamtx`, so a self-hosted edition has the same
  features, C15), receives the provider's completion as a Pub/Sub push to `POST /provider/events` (an OIDC token, like `/internal/settle`), and reports on the bus.
- `api/realtime` (Node, port 8086): a WebSocket pins a Cloud Run instance for the life of the connection, so it cannot share the product API's
  request path. It is a thin gateway in the standard's sense: it verifies a `ws_ticket` that `common` signed (the upload ticket's pattern), subscribes to Redis
  pub/sub for the connected accounts, and forwards pointer-only pings. It holds no Postgres or message body; the client fetches the body from `common`. A typing frame asks `common` (`POST /internal/realtime/audience`, its own invoker account, never the settle list) who may see it.

```mermaid
flowchart LR
    APP[Flutter app / Browser]
    UP[api/uploads<br/>video route, re-encode]
    MOD[api/moderation<br/>gate, ad text policy, live frames]
    COMMON[api/common<br/>stories, posts, chat, live, events, ads serving]
    MEDIA[api/media, Python<br/>transcode, live channels]
    RT[api/realtime, Node<br/>sockets, pings]
    COM[api/commerce<br/>ad charge, spend, refunds]
    TR[Google Transcoder API]
    LS[Google Live Stream API]
    CDN[(Cloud CDN, signed prefix)]
    GCS[(Cloud Storage)]
    R[(Redis)]
    K[[Kafka]]

    APP -->|upload + ticket| UP -->|frames| MOD
    UP --> GCS
    UP -->|media.uploaded| K --> COMMON
    COMMON -->|outbox: transcode_requested, live requests| K --> MEDIA
    MEDIA --> TR --> GCS
    MEDIA --> LS
    LS -->|HLS| CDN
    GCS --> CDN --> APP
    MEDIA -->|live frames, HTTP like the gate| MOD
    MEDIA -->|results| K --> COMMON
    APP -->|REST| COMMON
    COMMON -.->|ping, best effort| R -.-> RT
    APP <-->|WebSocket + ws_ticket| RT
    COMMON -->|ads.spend_batch| K --> COM -->|ads.campaign_state, payments.outcome| K
```

Two honest deviations from the rules above, both bounded:

1. **Pings do not ride Kafka.** A chat or live ping is an ephemeral signal (lost, the client polls and FCM still arrives), not a hand-off of work,
   so `common` publishes it to Redis pub/sub after the transaction commits. D4 ("Kafka carries every hand-off") is about work; the data stays in Postgres.
2. **`media` calls `moderation` over HTTP** for live frames, as `uploads` already does for the gate: the classifier is a stateless seam and a live stream cannot wait on a queue.
   On an unsafe frame `media` stops the channel at once and then tells `common` (the stream is cut before the record changes).

---

## 5. Data architecture

### 5.1 Stores and ownership

| Store                                                                     | Holds                                                                                                                        | Written by                   | Read by                                       | Source of truth?                                           |
| ------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------- | ---------------------------- | --------------------------------------------- | ---------------------------------------------------------- |
| **managed Postgres**                                                      | Every domain entity (data-model.md §2, §5, §6) + ledger + raw provider events + outbox                                       | `api/common`                 | `api/common`                                  | Yes                                                        |
| **Cloud Storage** `apparule/<env>/tmp/…`                                  | Uploaded images before a decision                                                                                            | `uploads`                    | `segmentation` (captures), `common` (to move) | No; 24 h lifecycle rule deletes leftovers                  |
| **Cloud Storage** `apparule/<env>/{captures,media,attachments,exports}/…` | Confirmed capture images (30-day retention), post media, thread attachments, exports                                         | `common` (moves from `tmp/`) | `common` (signed URLs)                        | Yes, for blobs                                             |
| **Kafka** (shared, X-11)                                                  | Hand-offs on the three lanes (§5.3), by pointer                                                                              | per event                    | per event                                     | No; a short buffer. Overdue work is re-sent from Postgres. |
| **managed Redis** (`REDIS_DB` index, X-5)                                 | Per-account rate limits (engineering.md §3) and the daily upload quota (100 MB/day/account, counted when tickets are issued) | `common`                     | `common`                                      | No. Losing it is survivable (§9.2).                        |

`uploads`, `segmentation` and `commerce` use no Redis and no database.
The gateway is stateless; the two Python services keep only in-memory
state rebuilt from Kafka on start.

### 5.2 Postgres

The entity model in data-model.md §2, §5 and §6 is already relational and
moves over unchanged; only the storage mapping (data-model.md §3) is
rewritten. Additions this design needs:

| Table                                                                                                       | Why                                                                                              |
| ----------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------ |
| `measurement_session.status` gains `awaiting_upload`, `processing`, `failed_qc` (with `qc_code`, `qc_pose`) | The polled status for asynchronous capture (§6.1)                                                |
| `measurement_session.idempotency_key` (unique per account)                                                  | A retried create returns the same session and a fresh ticket, never a second session             |
| `upload_ticket` (`jti`, `session_id` or media owner, `poses`, `expires_at`, `used_at`)                      | Single use: `common` marks a ticket used when its `capture.uploaded` arrives and ignores repeats |
| `provider_event` (`provider`, `provider_event_id` unique, `payload`, `received_at`, `processed_at`)         | Every Paystack webhook is stored before anything acts on it (D5)                                 |
| `ledger_entry` (append-only, double-entry: `escrow`, `platform_fee`, `designer_payable`, `refund`)          | The money invariant becomes a SQL constraint and a property test                                 |
| `outbox` (`topic`, `key`, `payload`, `created_at`, `published_at`)                                          | Transactional outbox (§6.6)                                                                      |
| `dead_message` (`topic`, `event`, `request_id`, `envelope`, `cause`, `attempts`, `created_at`)               | What identifies a message a consumer gave up on, never its payload; cleared after 30 days (§6.6)  |

Counters (`like_count`, `save_count`, `follower_count`) are updated in the
same transaction as the row that changes them, so they cannot drift and
need no reconciliation job. Tenancy is enforced with row-level security
keyed on `account_id` and `workspace_id` (S-11).

### 5.3 Kafka events (on the shared bus)

Apparule uses the shared message bus (decisions.md X-11; the shared
messaging contract is the source of lanes, envelope, limits and operations). This table lists only Apparule's events. Messages are JSON
envelopes validated against JSON Schemas in `api/common/contract/`; every
payload travels by pointer.

| Event                                  | Lane               | Key               | Producer → consumers                                                        |
| -------------------------------------- | ------------------ | ----------------- | --------------------------------------------------------------------------- |
| `apparule.capture.uploaded`            | `cuelabs.uploads`  | session id        | uploads → common                                                            |
| `apparule.media.uploaded`              | `cuelabs.uploads`  | owner id          | uploads → common                                                            |
| `apparule.moderation.decided`          | `cuelabs.uploads`  | target id         | uploads → common; every gate decision, and the appeal an unsure one opens   |
| `apparule.capture.ready`               | `cuelabs.requests` | session id        | common (outbox) → segmentation; carries the customer's measurement template |
| `apparule.orders.transition`           | `cuelabs.requests` | request id        | common (outbox) → commerce                                                  |
| `apparule.payments.provider_event`     | `cuelabs.requests` | provider event id | common (outbox) → commerce                                                  |
| `apparule.payouts.recipient_requested` | `cuelabs.requests` | designer id       | common (outbox) → commerce; a bank account to verify (pages.md B8, §16 I-9) |
| `apparule.ledger.reconcile_requested`  | `cuelabs.requests` | `reconcile`       | common's hourly job → commerce; carries the ledger slice to reconcile       |
| `apparule.notifications.created`       | `cuelabs.requests` | account id        | common (outbox) → commerce                                                  |
| `apparule.body.mesh_requested`         | `cuelabs.requests` | customer id       | common (outbox) → segmentation; fit one 3D body .glb (`GET /me/body`)       |
| `apparule.capture.measured`            | `cuelabs.results`  | session id        | segmentation → common                                                       |
| `apparule.body.mesh_result`            | `cuelabs.results`  | customer id       | segmentation → common; the .glb under `compute/`, or the reason it failed   |
| `apparule.payments.outcome`            | `cuelabs.results`  | request id        | commerce → common                                                           |

Measurement values never appear on the bus: `capture.measured` points at
an object under Apparule's storage prefix that only `common` can read.

### 5.4 Social set additions **[Specified, not built]**

| Store                              | Holds                                                                                                                                                                                                                                                                             | Written by                   | Read by                               |
| ---------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------- | ------------------------------------- |
| Postgres                           | `STORY_ITEM`, `STORY_VIEW`, `MEDIA_JOB`, `CONVERSATION`, `CONVERSATION_MEMBER`, `MESSAGE`, `LIVE_STREAM`, `LIVE_COMMENT`, `EVENT`, `EVENT_RSVP`, `FASHION_WEEK`, the ad tables, `EVIDENCE_HOLD` (data-model.md §7) and the ledger accounts `ad_escrow`, `ad_revenue`, `ad_refund` | `common`                     | `common`                              |
| Cloud Storage `media/stories/…`    | story photos and clips; a 2 day lifecycle rule is the backstop for the purge sweep                                                                                                                                                                                                | `common` (moves from `tmp/`) | `common` (signed URLs)                |
| Cloud Storage `media/video/<id>/…` | the HLS ladder and poster of a Reel or replay; source deleted 24 h after ready                                                                                                                                                                                                    | `media` (Transcoder output)  | Cloud CDN, behind a signed URL prefix |
| Cloud Storage `live/<id>/…`        | a live recording until published as a replay or deleted after 7 days                                                                                                                                                                                                              | `media`                      | `media`, `common`                     |
| Cloud Storage `evidence/…`         | copies of reported media for 30 days                                                                                                                                                                                                                                              | `common`                     | staff, through the queue              |
| Redis                              | story and Reel view sets, live viewer counts, ad `serve_id` tokens, frequency counters, impression and click counters, conversation ping channels                                                                                                                                 | `common`, `realtime`         | the same                              |

Only `common` opens Postgres, still (D3). Redis loss fails limits open, ads closed, and counters short (data-model.md §7.7).

New events on the shared lanes (names are final, schemas land in `api/common/contract/` with the code):

| Event                                    | Lane               | Key         | Producer → consumers                                                                         |
| ---------------------------------------- | ------------------ | ----------- | -------------------------------------------------------------------------------------------- |
| `apparule.media.transcode_requested`     | `cuelabs.requests` | job id      | common (outbox) → media; carries the source pointer, never bytes                             |
| `apparule.media.transcode_result`        | `cuelabs.results`  | job id      | media → common; ready (prefix, duration) or failed (`error_code`)                            |
| `apparule.live.requested`                | `cuelabs.requests` | stream id   | common (outbox) → media: create, start or end a channel                                      |
| `apparule.live.state`                    | `cuelabs.results`  | stream id   | media → common: preparing, ingest connected, ingest lost, ended, cut, recording ready        |
| `apparule.ads.spend_batch`               | `cuelabs.requests` | campaign id | common (flush sweep) → commerce: the rollup rows to recognise                                |
| `apparule.ads.campaign_state`            | `cuelabs.results`  | campaign id | commerce → common: `active` or `budget_used`, with `spent_minor`                             |
| `apparule.ads.refund_requested`          | `cuelabs.requests` | campaign id | common (outbox) → commerce: refund the unspent remainder; the result is a `payments.outcome` |
| `apparule.moderation.decided` (existing) | `cuelabs.uploads`  | target id   | also carries ad creative gate decisions                                                      |

Ad charges reuse `payments.provider_event` and `payments.outcome` (references are prefixed `adc_`). Messages and pings have no event: the
notification row and the ping are enough (§4.1).

---

## 6. Key flows

### 6.1 One capture, two poses

```mermaid
sequenceDiagram
    actor U as User (phone)
    participant F as Flutter app
    participant G as api/uploads (Node)
    participant S as Cloud Storage tmp/
    participant K as Kafka
    participant C as api/common (Go)
    participant P as api/segmentation (Python)

    U->>F: front + side photos, height
    F->>C: POST /api/v1/customers/me/sessions {height} (Idempotency-Key)
    C->>C: consent, ownership, account state, rate limit
    C->>C: insert session (awaiting_upload)
    C-->>F: 201 {session_id, upload_ticket}
    F->>G: POST /api/v1/uploads (Upload-Ticket, front + side)
    G->>G: verify ticket signature, type, size, decode, strip EXIF
    G->>S: put front.jpg, side.jpg
    G->>K: capture.uploaded {ticket id, session_id, keys}
    G-->>F: 202 {session_id, status: processing}
    K->>C: capture.uploaded
    C->>C: mark ticket used, status → processing, look up template
    C->>K: capture.ready {session_id, keys, height, template}
    K->>P: capture.ready
    P->>S: read both images
    P->>P: pre-checks + pose QC per pose → measurements + confidence
    P->>K: capture.measured {session_id, result | qc failure}
    K->>C: capture.measured
    C->>C: status → pending_save (or failed_qc {code, pose})
    loop until status changes
        F->>C: GET /api/v1/sessions/{id}
        C-->>F: status
    end
```

- **`common` authorizes before anything is stored.** Consent, customer
  or workspace ownership, blocked or deletion-pending accounts, and the
  capture rate limit (engineering.md §3) are all checked when the session
  is created, before the app sends a single photo. Without consent the
  capture stays on the phone as a local draft (flows/vault.md), so no body
  image ever reaches our storage unconsented.
- **The upload ticket.** A short-lived token (5 minutes) that `common`
  signs with its private key (Ed25519). Its claims are the account, the
  session, the poses allowed, the maximum bytes per image and a unique
  `jti`. The gateway verifies it with `common`'s public key: no call to
  `common`, no database, and the gateway never holds a key that can mint
  tickets. It's single use: `common` marks the `jti` used when it consumes
  `capture.uploaded` and ignores repeats.
- **Retake one pose.** On `failed_qc`, the app asks `common` for a ticket
  scoped to the failing pose (`POST /api/v1/sessions/{id}/poses/{front|side}/ticket`)
  and uploads only that image. The accepted pose's temp image is reused,
  so an accepted pose is never discarded (flows/vault.md), and a retake
  ticket can't replace the other pose.
- **Post media and thread attachments** use the same pattern:
  `POST /api/v1/media/tickets` (only a KYC-complete designer can get a
  post-media ticket) and `POST /api/v1/requests/{id}/attachments/tickets`
  (only a party to that order).
- **Validation stays synchronous.** The gateway still answers `422`
  immediately for `undecodable_image`, unsupported type and oversize files,
  naming the pose. Everything that needs the model (`no_body`,
  `partial_body`, `not_frontal`, `not_measurable`, …) arrives as `failed_qc`.
- **Timeouts.** A session still `awaiting_upload` after its ticket
  expires is deleted by the sweep. A session still `processing` after 180 s
  is marked `failed` with `pipeline_busy`; a result that lands later still
  reaches it, and the client keeps the session and reads it again when the
  person continues (flows/vault.md §1). Any other failure is discarded and
  the client sends the photos again with a new idempotency key.
- **Push.** When the session reaches `pending_save`, `common` writes a
  notification row, and `commerce` sends a silent push so a backgrounded
  app refreshes without waiting for the next poll.

### 6.2 Save, promote, expire

On **Save**, `common` moves both images from `tmp/` to `captures/`,
sets `retention_until` to 30 days, and flips the session to `complete`,
all in one request. **Retake** deletes the session and its temp objects.
A session never saved is purged by the daily sweep after 24 h; the
temp objects are already gone by the bucket's lifecycle rule. There is no
staging row to clean up.

### 6.3 Commission paid, delivered, paid out

```mermaid
sequenceDiagram
    participant PS as Paystack
    participant C as api/common (Go)
    participant K as Kafka
    participant M as api/commerce (Python)

    PS->>C: webhook charge.success (signed)
    C->>C: verify signature, insert provider_event (idempotent)
    C-->>PS: 200
    C->>K: payments.provider_event
    K->>M: provider event
    M->>M: match reference → order, amount, currency
    M->>K: payments.outcome {charge_settled, ledger lines}
    K->>C: outcome
    C->>C: order quoted → paid, ledger: escrow held, notification rows
    Note over C: … designer ships; customer confirms or auto-confirm at T+14 d …
    C->>K: orders.transition {delivered, payment, payout recipient}
    K->>M: delivered
    M->>M: payout = quote − 10 % fee
    M->>PS: Transfers API (idempotency = request id)
    M->>K: payments.outcome {payout_released, ledger lines}
    K->>C: outcome
    C->>C: ledger: fee + payout, PAYOUT released, notification rows
```

Refunds follow the same path from a `refunded` transition. Every Paystack
call carries the request id as its idempotency reference, so a consumer
restart can never pay twice.

### 6.4 Reconciliation

Hourly, `common`'s `reconcile` job sends `ledger.reconcile_requested`
with the window's charges, payouts and refunds; `commerce` lists Paystack's
transactions, transfers and refunds for the same window, compares, and
emits a `payments.outcome` of kind `mismatch` for anything that disagrees. `common` stores
it and raises an ops alert; a human resolves it. `commerce` never "fixes"
the ledger on its own.

### 6.5 Notifications

`common` writes the `NOTIFICATION` row in the same transaction as the
event that causes it (the row is the source of truth, data-model.md
§6.4), and the outbox publishes `notifications.created`. `commerce` sends
FCM push for everything in order-lifecycle.md §4, and Brevo email for
money events only. Social pushes are coalesced (e.g. "12 new likes") on a
5-minute window. Delivery is best-effort; the in-app activity sheet reads
rows from `common`.

### 6.6 The outbox

A `common` write and its outbox row commit in one transaction. The
publisher (every instance) leases a batch for one minute (`lease_until`,
`lease_owner`, `SKIP LOCKED`), holds no connection while it writes each payload to
`apparule/<env>/compute/` and sends the pointer on its lane within a 40 s budget, then stamps
`published_at` (retried); release and stamp check the owner, a failed send
releases at once, and a lease that lapses retries the batch, so a send can
repeat and consumers dedupe by `request_id` (the commerce notifier by
`notification_id`). A row the schema or the broker refuses for good is parked (`dead_at`, `dead_cause`, payload scrubbed) and
leaves the queue; a message a consumer's handler keeps failing on, or that cannot be read, is kept in `dead_message` and its
offset committed, so neither blocks a lane and neither holds anything an account owns. Both go after 30 days. After the batches it settles the services it published for.
On request-based CPU the publisher runs inside the request (or settle) that
queued the rows, before the response; where CPU is always allocated it loops.
Nothing is
compacted (X-11): reference data travels inside the request.

### 6.7 Scheduled sweeps

Cloud Scheduler POSTs `/internal/jobs/<name>` on `api/common` (`apparule-captures`, `apparule-orders`, `apparule-reconcile`, `apparule-retention`) with an OIDC token from `scheduler-invoker`; the handler checks the audience and the invoker and the jobs are created paused until the handlers deploy (architecture.md §8 kept, with
new owners):

| Job                                                                                                                              | Image             | Cadence      | Kind                                              |
| -------------------------------------------------------------------------------------------------------------------------------- | ----------------- | ------------ | ------------------------------------------------- |
| Quote expiry (7 d)                                                                                                               | common            | hourly       | lookup-then-write                                 |
| Auto-confirm + reminders (T+7, T+12, T+14)                                                                                       | common            | daily        | lookup-then-write                                 |
| Escrow timeout (paid, not started at T+14 d → refunded)                                                                          | common            | hourly       | lookup-then-write; `commerce` executes the refund |
| Retention purge (unsaved sessions 24 h, capture images 30 d, threads 30 d after terminal)                                        | common            | daily        | lookup-then-write                                 |
| Stuck sessions (`processing` > 60 s → re-sent once, > 180 s → `failed`; `awaiting_upload` past ticket expiry → deleted; §16 I-6) | common            | every minute | lookup-then-write                                 |
| Payment reconciliation (common sends the window; commerce compares)                                                              | common → commerce | hourly       | decision (§6.4)                                   |

Counter reconciliation (J5) retires (§5.2).

### 6.8 A Reel, from upload to playable **[Specified, not built]**

```mermaid
sequenceDiagram
    participant A as App / web
    participant C as api/common
    participant G as api/uploads
    participant M as api/moderation
    participant K as Kafka
    participant D as api/media
    participant T as Transcoder (or ffmpeg)
    A->>C: POST /media/tickets {kind: reel}
    C-->>A: ticket
    A->>G: POST /uploads (video + ticket)
    G->>G: re-encode in the sandbox, strip metadata
    G->>M: frames (kind video)
    M-->>G: allowed
    G->>K: media.uploaded
    K->>C: media.uploaded
    A->>C: POST /posts {kind: reel, media}
    C-->>A: 202, playback.state processing
    C->>K: transcode_requested (outbox)
    K->>D: transcode_requested
    D->>T: job (HLS ladder, poster)
    T-->>D: complete (Pub/Sub push)
    D->>K: transcode_result ready
    K->>C: transcode_result
    C->>C: playback_state ready, the Reel enters feeds
```

A refusal from the gate stops it at the gateway, nothing stored (upload-gate.md). A failed transcode leaves `playback_state: failed`; the
author sees "Couldn't process this video", can delete and retry, and no one else ever saw it. Playback is a signed URL prefix on Cloud CDN
that `common` mints on read (an hour); a Reel not `ready` is `404` to everyone but its author.

### 6.9 One chat message **[Specified, not built]**

`POST /conversations/{id}/messages` checks membership, blocks, the Requests rule and the minors rule (`messaging_unavailable` for all), writes the `MESSAGE`
row (and the notification row if the recipient is not already notified), commits, then publishes a ping `{conversation_id, message_id}` to Redis
pub/sub for each member. `realtime` forwards it to that member's sockets; the client fetches `GET /conversations/{id}/messages?after=`. If the member
has no socket, FCM (via the notification row and `commerce`) carries a push, except for a muted conversation or a Requests folder. The sender's
client retries with the same `Idempotency-Key`, so a flaky network never duplicates a message.

### 6.10 A live stream **[Specified, not built]**

`POST /live` creates the row and an outbox `live.requested`; `media` creates the provider channel (Live Stream API, or a MediaMTX path)
and `common` returns `ingest {url, stream_key}` once. The host's app publishes RTMPS; the provider's push (ingest connected) reaches `media`, which emits
`live.state` and the stream becomes `live` on `POST /live/{id}/start`. While live, `media` holds one long request per stream (re-issued before Cloud
Run's 60 minute limit) that takes a frame every 10 seconds from the HLS output to `moderation`; an unsafe frame stops the channel, then `live.state: cut`.
Viewers get a signed low-latency HLS URL from `GET /live/{id}`; the viewer count and hearts live in Redis and `realtime`; comments are rows in `common`
and a ping. No ingest for 5 minutes, the 4 hour cap, or `POST /live/{id}/end` ends it and the recording is optionally published as a replay.

### 6.11 An ad, from serving to billing **[Specified, not built]**

```mermaid
sequenceDiagram
    participant A as Viewer app
    participant C as api/common
    participant R as Redis
    participant K as Kafka
    participant M as api/commerce
    A->>C: GET /feed
    C->>R: caps, state, hidden
    C-->>A: organic cards + sponsored card {serve_id}
    A->>C: POST /ads/events (impression, 50% for 1 s)
    C->>R: count once per serve_id
    Note over C: one-minute flush sweep
    C->>C: AD_ROLLUP rows
    C->>K: ads.spend_batch
    K->>M: spend_batch
    M->>M: ledger: ad_escrow to ad_revenue at cpm_minor
    M->>K: ads.campaign_state (active or budget_used)
    K->>C: campaign_state
```

Serving reads the campaign state `commerce` last published; with no state, no Redis, or no budget left, no ad is served (fails closed). The
approved creative is paid before it can run (flows/ads.md §5); spend is recognised only from flushed rollups, so a Redis loss under-bills.

### 6.12 Social sweeps **[Specified, not built]**

| Job                                                                                                                                                                                                                                                               | Image  | Cadence          | Kind              |
| ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------ | ---------------- | ----------------- |
| `stories_purge` (rows, views, media past `expires_at` + 1 h)                                                                                                                                                                                                      | common | every 10 minutes | lookup-then-write |
| `counters_flush` (Reel and story views, live peak, ad impressions and clicks into `AD_ROLLUP`, then `ads.spend_batch`)                                                                                                                                            | common | every minute     | lookup-then-write |
| `ads_schedule` (`approved` and paid → `active` at `starts_at`, `ended` at `ends_at`, refund request for the remainder)                                                                                                                                            | common | every 5 minutes  | lookup-then-write |
| `media_resend` (a `queued` transcode over 10 minutes is re-sent; a `processing` one over 60 minutes fails)                                                                                                                                                        | common | every 5 minutes  | lookup-then-write |
| `live_reaper` (`preparing` over 30 minutes, `live` over 4 hours, no ingest over 5 minutes → end)                                                                                                                                                                  | common | every minute     | lookup-then-write |
| `live_sample` (every minute while a stream is open: common asks the live provider, which sleeps between requests, to sample a window of each connected output through api/media; a window that judges nothing counts toward the 60 s silence cut (`moderation_unreachable` when the platform failed in it, `frame_unreadable` when only the host's picture could not be read))                 | common | every minute     | lookup-then-write |
| `social_retention` (live comments 7 days after end, evidence hold at 30 days, direct conversations with no active member 30 days, `MEDIA_JOB` source files 24 h after ready)                                                                                      | common | daily            | lookup-then-write |
| `event_reminders` (24 hours and 15 minutes before, only for `remind` RSVPs)                                                                                                                                                                                       | common | every 5 minutes  | lookup-then-write |
| `parent_consent` (one reminder email for a parent approval link 3 days old, tried again next hour when it fails; the link closed as `expired` at 7 days with a notice to the 13 to 17 account; the address of a replaced or expired link forgotten after 30 days) | common | hourly           | lookup-then-write |

---

## 7. API surface

### 7.1 Hosts

| Host                                                                | Routes to                                                                                  | Protocol                                 |
| ------------------------------------------------------------------- | ------------------------------------------------------------------------------------------ | ---------------------------------------- |
| `apparule.cuesoft.io`                                               | web; its server-side proxy sends `/api/v1/*` to common                                     | HTTPS                                    |
| `https://apparule-api-common-<project-number>.us-central1.run.app`  | common (including session creation, every `…/ticket` endpoint and `/internal/jobs/<name>`) | HTTP/JSON                                |
| `https://apparule-api-uploads-<project-number>.us-central1.run.app` | uploads, `POST /api/v1/uploads` only                                                       | multipart with an `Upload-Ticket` header |
| common `/webhooks/payments`                                         | common                                                                                     | HTTPS, Paystack-signed                   |

The gateway has exactly one public route, and it accepts nothing without a
ticket from `common`. `segmentation` and `commerce` have **no ingress** at
all.

### 7.2 Protocol stance

HTTP/JSON everywhere (X-8: Apparule never adopts gRPC). Kafka between
services. No synchronous service-to-service calls.

### 7.3 The web mock server _is_ the contract

`web/src/app/api/mock/v1/**` plus the web models already specify, and
test, the HTTP API the dashboard and app need. The backend implements that
contract; it does not redesign it:

1. Generate `docs/api/openapi.yaml` from those routes and models. It
   becomes the source for Scalar (`/docs/api`) and for request validation
   in `common` and `uploads`.
2. **Contract tests:** the compose journey (`web/e2e-compose`, CI job
   `compose-journey`, `make test-compose`) boots the stack with the Stripe
   emulator, signs in a customer and a designer with `make mint-session`
   (`api/common/cmd/mintsession`: test-only, in no image, refused without
   `MINT_SESSION_CONFIRM=local-test` and for any database but the local
   one), and runs the post, capture with a retake, request, quote and
   stubbed pay steps twice, on the mock and on the stack. The divergence
   check compares the replies by shape at every step: a difference not in
   the journey's table of known divergences fails CI, and so does a listed
   one that has gone.
3. Change the mock once, for §6.1. Creating a session takes JSON only and
   returns `201 {session_id, upload_ticket}`; the photos go to
   `POST /api/v1/uploads`, which returns `202`; the session gains
   `awaiting_upload`, `processing` and `failed_qc`; retakes, post media
   and attachments get `…/ticket` endpoints. These are the only contract
   changes this design needs, and they all come from uploads.
4. Cut the web and app over surface by surface; TEST_MODE and the mock
   stay, as the web and mobile standards require.

Error envelope, pagination, idempotency keys and CORS follow
engineering.md unchanged.

---

## 8. Security and tenancy

| Concern              | Control                                                                                                                                                                                                                                                                                                                                                       |
| -------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **User auth**        | Google, Apple, emailed-code and phone-code sign-in: `common` (Go) runs the Google OAuth code flow with PKCE (and the Apple, email and phone flows) and a one-time handoff (flows/auth.md §2), then signs its own session JWT with `JWT_SECRET` (bearer or HttpOnly session cookie, cookie requests origin-checked). The gateway doesn't need it: it accepts only upload tickets, so `JWT_SECRET` is `common`'s alone.                |
| **Authz**            | engineering.md §2 matrix as a capability table in `common`, applied **before** any upload: `common` issues an upload ticket only after checking consent, ownership, account state and rate limits. The gateway verifies the ticket's signature, expiry and limits with `common`'s public key, and cannot mint tickets itself. Tickets are single use (`jti`). |
| **Tenancy**          | `account_id` / `workspace_id` everywhere; Postgres row-level security as defence in depth. Cross-account access returns `not_found`. No role ever reads another account's vault.                                                                                                                                                                              |
| **Machine identity** | Kafka: one user per product (`apparule`, X-11) on the shared bus; each service has its own consumer group (`apparule-<service>`), and the claim-check pointers (not the payloads) are what the lanes carry. Cloud Storage IAM per prefix: `uploads` write-only on `tmp/`, `segmentation` read-only on `tmp/`, `common` read/write on everything.                                                                        |
| **Money**            | Paystack signature verified before storing; events stored before acting, with their money fields only; all provider calls idempotent by request id; the Paystack secret key lives only in `common` (webhook HMAC) and `commerce` (API calls).                                                                                                                 |
| **Privacy**          | EXIF and GPS stripped at the gateway before the image touches storage. Measurement values only on one 24 h, single-reader topic. Never-log list (engineering.md §5) applies to all four services and both telemetry pipelines, CI-grep-gated.                                                                                                                 |
| **Secrets**          | your secrets manager → Cloud Run env. Per-service, least-privilege credentials for Kafka, Postgres and Redis. The ticket-signing private key lives only in `common`; `uploads` gets the public key. Rotation publishes the new public key first, keeps both for one ticket lifetime, then retires the old one.                                                |
| **Abuse**            | Every limit is enforced in `common` before a ticket exists: engineering.md §3 rate limits and the 100 MB/day upload quota. The ticket carries the byte and image limits (10 MB per image, 2 images per capture), and the gateway rejects anything without a valid ticket after a signature check, before reading the body.                                    |

---

## 9. Reliability, failure modes, and capacity

### 9.1 SLOs **[Proposed]**

| SLO                                                                  | Target                                   |
| -------------------------------------------------------------------- | ---------------------------------------- |
| Product API availability (`common`)                                  | 99.5 % monthly                           |
| Capture time-to-result (upload `202` → `pending_save` / `failed_qc`) | p95 ≤ 15 s                               |
| Payment confirmed after Paystack webhook                             | p95 ≤ 60 s                               |
| Refund issued after the resolving event                              | ≤ 1 business day (order-lifecycle.md §3) |
| Ledger mismatches unresolved > 24 h                                  | 0                                        |

### 9.2 Failure modes

| Failure                           | What happens                                                                                                                                                                                                                                       |
| --------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `segmentation` down or slow       | Uploads still succeed; sessions wait in `processing`. After 60 s the sweep re-sends `capture.ready` once from Postgres; after 180 s it marks the session `failed` with `pipeline_busy` (§16 I-6), which a later result still turns `pending_save`. |
| `commerce` down                   | Orders still move; money hand-offs wait on the bus (the service's retention) and apply when it returns. Webhooks are stored in Postgres first, and reconciliation catches anything the bus dropped.                                                |
| `moderation` down or slow         | Uploads of post media and attachments answer `503` (`details.reason: moderation_unavailable`, `Retry-After`); the gate never opens by default. Captures are unaffected, and so is everything that is not an upload.                                |
| `common` down                     | Product API down, and no new uploads start (no tickets). Uploads with a ticket already issued still land in `tmp/` and queue; webhooks fail and Paystack retries.                                                                                  |
| Kafka down (or powered off, X-11) | `uploads` returns `503` with `Retry-After`; `common` keeps serving and the outbox holds everything until the bus returns; overdue captures are re-sent from Postgres.                                                                              |
| Redis down                        | Rate limits and the upload quota in `common` fail open for at most the outage; the gateway doesn't notice. Idempotency and single-use tickets are enforced in Postgres, so nothing duplicates.                                                     |
| Cloud Storage down                | Uploads return `503`; nothing else is affected.                                                                                                                                                                                                    |
| A consumer crashes mid-message    | At-least-once delivery; every consumer is idempotent by key (session id, provider event id, request id).                                                                                                                                           |

### 9.5 Social set failure modes **[Specified, not built]**

| Failure                             | What happens                                                                                                                                                                                                                                                              |
| ----------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `media` down or the Transcoder slow | Uploads and posts still succeed; a Reel waits in `processing` and the sweep re-sends the job after 10 minutes; nothing playable is shown until `ready`.                                                                                                                   |
| `realtime` or Redis down            | Messages and live comments still save; clients poll (inbox 15 s, live room 3 s) and push still arrives; typing and hearts disappear.                                                                                                                                      |
| Live provider down                  | `POST /live/{id}/start` answers `502 provider_unavailable`; a running stream ends by the reaper after 5 minutes without ingest. A live stream is never left running with moderation unable to see it: if `moderation` cannot be reached for 60 seconds the stream is cut. |
| `moderation` down                   | Story, Reel and ad creative uploads answer `503` (`moderation_unavailable`); a live stream is cut after 60 seconds (above).                                                                                                                                               |
| Redis down                          | No ad is served; views and impressions in the lost minute are not counted (advertisers are under-billed, never over-billed); frequency caps are not held in memory.                                                                                                       |
| `commerce` down                     | Ad charges and refunds wait on the bus; a campaign keeps its last published state; a budget is never exceeded because spend is recognised only by `commerce` and serving stops when the last state says `budget_used`.                                                    |
| CDN signing key rotated             | Playback URLs minted before the rotation fail at once; the app refetches `GET /posts/{id}` and plays. Two keys overlap for an hour.                                                                                                                                       |

### 9.3 Who watches Apparule

Datadog (X-9, R83, R103): APM traces (dd-trace), logs (the shared log contract) and RUM from every service and
both clients, uptime checks on common's `/health` and the web, monitors and dashboards in cuesoft-iac
(`stacks/datadog`), and alerts on consumer lag for `capture.ready` and `payments.*`. The monitoring service takes
the product events (flows' instrumentation sections) at `/v1/events`.

Common also emits six measurements over DogStatsD (`internal/metrics`: the
`DD_DOGSTATSD_URL` address, else `DD_AGENT_HOST` and `DD_DOGSTATSD_PORT`, else
`127.0.0.1:8125`, which serverless-init and the Agent both listen on;
`DD_METRICS_ENABLED=false` turns it off). Names are prefixed `apparule.`, carry
the `service`, `env` and `version` tags, and are flushed before the response
(S-14). Gauges that only the database can answer are read by the `captures`
pass, so a quiet system still reports them.

| Metric                                             | Kind         | Tags                                         | Source                                                                             | Feeds                                               |
| -------------------------------------------------- | ------------ | -------------------------------------------- | ---------------------------------------------------------------------------------- | --------------------------------------------------- |
| `capture.time_to_result_seconds`                   | distribution | `outcome`                                    | capture result stored, from `processing_since` (`measured`, `failed_qc`, `failed`) | the 15 s p95 of §9.1                                |
| `payment.time_to_confirm_seconds`                  | distribution | `outcome`                                    | charge booked from its webhook (`held`), from the checkout attempt's start         | the 60 s p95 payment SLO (cuesoft-iac #413)         |
| `capture.pipeline_busy`                            | count        |                                              | sessions the `captures` pass failed with `pipeline_busy` (§9.2)                    | alert on any sustained rate                         |
| `outbox.unpublished_age_seconds`                   | gauge        |                                              | oldest outbox row with no `published_at`; 0 when none waits                        | alert when over 5 minutes (Kafka or publisher down) |
| `consumer.lag`                                     | gauge        | `lane`, `group`                              | messages the group has not committed, read at the end of each drain                | alert on `cuelabs.uploads` and `cuelabs.results`    |
| `money.unresolved`, `money.unresolved_age_seconds` | gauge        | `attention` (`refund_needed`, `not_applied`) | `payment_outcome` rows with `attention` set and no `resolved_at`; 0 when none      | alert on any open row older than 24 h (§9.1 ledger) |
| `garment3d.open`, `garment3d.open_age_seconds`     | gauge        |                                              | post garments and sketches `queued` or `processing`, aged from `updated_at`; 0 when none | alert when over 2 h (no drape configured, or the drape job down) |

Only `common`'s own consumer group (`apparule-common`, on the uploads and
results lanes) reports lag; the Python services do not emit it.

### 9.4 Capacity sketch

Images are compressed on the client to ≤ 2048 px (~0.5–1.5 MB each), so a
capture is ~3 MB. At 1,000 captures a day that's ~3 GB/day into `tmp/`,
all deleted within 24 h. `segmentation` on MediaPipe needs ~1–2 s of CPU
per pose, so one 2-vCPU worker handles ~1,000 captures an hour. Kafka
volume is negligible (pointers and small JSON).

---

## 10. Deployment topology

### 10.1 Cloud (X-3, X-6: `stg` deploys on merge to main, `prd` on a published `vX.Y.Z` release)

| Unit                      | Cloud Run kind                                                                                            | Scaling |
| ------------------------- | --------------------------------------------------------------------------------------------------------- | ------- |
| web                       | Firebase App Hosting                                                                                      | managed |
| api/common (Go)           | Service, request-based CPU                                                                                | **0**–2 |
| api/uploads (Node)        | Service, request-based CPU, 1 GiB                                                                         | 0–5     |
| api/segmentation (Python) | Service, request-based CPU, 2 vCPU / 2 GiB, authenticated only                                            | 0–2     |
| api/commerce (Python)     | Service, request-based CPU, authenticated only                                                            | 0–2     |
| api/moderation (Python)   | Service, request-based CPU, 2 vCPU / 2 GiB, authenticated only, no ingress                                | 0–2     |
| Sweeps (§6.7)             | Cloud Scheduler POSTs to common                                                                           | per job |
| Postgres, Valkey          | a managed Postgres instance and a managed Valkey instance; keys `apparule:*`                              | n/a     |
| Kafka                     | a shared managed Kafka service (X-11), one Kafka user (`apparule`) with topic ACLs                       | n/a     |
| Cloud Storage             | your storage bucket, `apparule/stg/…`, lifecycle rules on `tmp/` and `compute/`; media by signed URL only | n/a     |

Every service scales to zero (S-9 as amended). CPU is allocated only during requests (no always-on instance, worker pool or Cloud Run job), so nothing runs after a response. Whoever publishes for a sleeping service
settles it with `POST /internal/settle` inside the request that caused it
(shared-messaging.md "Scale to zero"): `uploads` settles `common`;
`common` publishes its outbox before it answers and settles `segmentation` or
`commerce`; `common`'s own settle drains its consumers again for the
results it caused; and `segmentation` settles `common` after each capture
result, so a measurement that outlasts common's settle is not left for the
captures sweep, which fails a session processing for 180 s before it drains. The `captures` sweep runs a settle every minute (staging:
every 15 minutes), and each settle settles again the services whose published
rows no answer has confirmed, so stuck work drains: the durable retry waits for
the next pass, up to 15 minutes on staging. A call that got no answer in time
is dispatched, not failed: the design relies on Cloud Run finishing a request
after its caller gave up, which staging's request logs show (a cold `commerce`
settle finished with 200 after 104.5 s, 5 Dec 2026) but Cloud Run does not
document as a guarantee.
The web proxies `/api/v1/*` to common (§7.1); there is no load balancer. Provisioning goes through the infrastructure-as-code stack.

### 10.2 Self-host (compose + Helm)

Compose runs `postgres`, `kafka` (Apache Kafka, KRaft, single node),
`redis`, `minio` (S3-compatible stand-in for Cloud Storage, with the same
24 h lifecycle on `tmp/`), and the four app services. Helm uses the same
images; stateful dependencies are external endpoints or opt-in subcharts.
Self-hosters without Paystack run with `commerce` in notify-only mode.

### 10.3 Environment variables (names only)

`DATABASE_URL` · `REDIS_HOST/PORT/USERNAME/PASSWORD/TLS/DB` ·
`KAFKA_BROKERS/USERNAME/PASSWORD/SSL_CA` · `GOOGLE_CLOUD_PROJECT` (commerce push) ·
`GOOGLE_CLIENT_ID/CLIENT_SECRET/REDIRECT_URI` · `JWT_SECRET` · `JWT_ACCESS_TTL` · `SESSION_SECRET` ·
`SESSION_COOKIE_NAME` · `OAUTH_STATE_COOKIE` · `WEB_URL` · `WEB_ORIGINS` · `APP_RETURN_URLS` (common) ·
`STORAGE_BUCKET` · `PAYSTACK_SECRET_KEY` (common, commerce) ·
`UPLOAD_TICKET_PRIVATE_KEY` (common) · `UPLOAD_TICKET_PUBLIC_KEYS` (uploads; a list, for rotation) ·
`BREVO_API_KEY/FROM_EMAIL/FROM_NAME` (commerce) · `DD_*` ·
`CORS_ORIGINS`.

Retired: `FIREBASE_CONFIG_PATH`, `FIREBASE_AUTH_EMULATOR_HOST`,
`MEASURE_URL`.

### 10.4 Social set deployables, providers and variables **[Specified, not built]**

Two more Cloud Run services (`api/media` on 8085, `api/realtime` on 8086; realtime sets the request timeout to 3600 s and `--session-affinity`, and
the app reconnects with a new ticket before 55 minutes), the Google Transcoder and Live Stream APIs and one Cloud CDN signed-URL key
on the media bucket, all declared in `cuesoft-iac` and applied only on the owner's go (C17). Compose adds `media` (ffmpeg adapter), `mediamtx` and `realtime`,
so the self-hosted edition has the same features (C15; live there is MediaMTX with an RTMP ingest and HLS out).

Names only: `TRANSCODER` · `LIVE_PROVIDER` · `TRANSCODER_LOCATION` · `CDN_SIGNING_KEY_NAME/VALUE` (common, rotation as a list) · `MEDIA_URL_TTL` ·
`REALTIME_URL` (common, to mint the ticket) · `WS_TICKET_PRIVATE_KEY` (common) · `WS_TICKET_PUBLIC_KEYS` (realtime) · `REDIS_*` (realtime) ·
`LIVE_MAX_SECONDS` (14400) · `LIVE_IDLE_END_SECONDS` (300) · `LIVE_FRAME_SECONDS` (10) · `STORY_TTL_HOURS` (24) · `AD_CPM_SEED` ·
`PAYSTACK_CURRENCIES` · `STRIPE_SECRET_KEY` and `STRIPE_WEBHOOK_SECRET` (commerce, common; the owner supplies them later, C37).

---

## 11. Repository layout (target)

```
api/
  common/          Go, CRUD owner (module github.com/cuesoftinc/apparule/api/common)
    cmd/{server,jobs}/
    internal/{config,handler,middleware,model,repository,service,router,outbox,consumer,sweep}
    migrations/    Go owns the schema
    contract/      JSON Schemas for every Kafka message (Go, Python, Node validate against them)
  uploads/         Node (NestJS), src/{health,upload,ticket,image,storage}
  segmentation/    Python (FastAPI shell + consumer), was api/measure; qc/, pose/, measurement/
  commerce/        Python (FastAPI shell + consumers), payments/, payouts/, reconcile/, notify/{fcm,brevo}
deploy/{docker,helm,terraform}
web/
mobile/flutter/
docs/
```

---

## 12. Doc map — keep, change, retire

| Doc                                                                                                 | Fate                                                                                                  |
| --------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------- |
| prd.md, pages.md, design.md, features.md, roadmap.md (phase content)                                | **Keep**                                                                                              |
| flows/auth.md, flows/request.md, flows/designer.md, order-lifecycle.md                              | **Keep**; behaviour unchanged                                                                         |
| flows/vault.md §1 step contracts, capture-qc.md response shape                                      | **Change**: `202` + polled status; per-pose QC via `failed_qc` (§6.1). Thresholds and codes unchanged |
| engineering.md §1–§5, CORS, telemetry                                                               | **Keep**; §6 "Firestore emulator rules tests" → Postgres RLS tests                                    |
| data-model.md §2, §5, §6                                                                            | **Keep** entities; add §5.2 columns and tables                                                        |
| data-model.md §3, architecture.md §1–§3, §6, §8, deployment.md §1, §4, api.md §2 (measure contract) | **Rewrite** from this document on ratification                                                        |
| decisions.md X-5 (datastore half), A-4 revision note                                                | **Update** per S-3                                                                                    |
| apparule-pipeline-design.md (local draft)                                                           | **Retire**; superseded by this document                                                               |

---

## 13. Decisions to ratify

| ID       | Decision                                                                                                                                                                                                                                                                                                                 | Supersedes                                                                 | Status                |
| -------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | -------------------------------------------------------------------------- | --------------------- |
| **S-1**  | Units: web · `api/common` (Go, CRUD) · `api/uploads` (Node, gateway) · `api/segmentation` (Python, was `measure`) · `api/commerce` (Python)                                                                                                                                                                              | architecture.md §2–§3, deployment.md §1                                    | ☑ 2026-10-20          |
| **S-2**  | **Kafka** between services; no synchronous internal calls                                                                                                                                                                                                                                                                | architecture.md §2 "internal call", §8 s2s IAM                             | ☑ 2026-10-20          |
| **S-3**  | **Postgres (managed) is the system of record**, `api/common` its only client. Real-time via FCM push + polling; offline via a local cache in the Flutter app. Keeps X-5's Redis, your secrets manager and Cloud Storage parts                                                                                            | X-5 datastore (Firestore); restores A-4                                    | ☑ 2026-10-20          |
| **S-4**  | **Asynchronous capture**: create the session on `common`, upload with a ticket, `202` + polled status; `failed_qc {code, pose}`; per-pose retake ticket; file checks stay synchronous at the gateway                                                                                                                     | flows/vault.md §1, capture-qc.md response, api.md measure contract         | ☑ 2026-10-20          |
| **S-5**  | **Claim-check**: bytes only in Cloud Storage `tmp/` (24 h lifecycle), pointers on Kafka, `common` moves on save                                                                                                                                                                                                          | pipeline draft's staging table                                             | ☑ 2026-10-20          |
| **S-6**  | **Money decisions in `api/commerce`**: provider-event matching, fee and payout arithmetic, transfers and refunds, reconciliation. `common` persists                                                                                                                                                                      | architecture.md §8 J4 + webhook handling in common                         | ☑ 2026-10-20          |
| **S-7**  | **Notification delivery in `api/commerce`** (FCM, Brevo); `common` writes the rows                                                                                                                                                                                                                                       | architecture.md §8 "common → FCM"                                          | ☑ 2026-10-20          |
| **S-8**  | Config and ledger propagate by **transactional outbox**; ~~compacted topics~~ no compacted topics (X-11)                                                                                                                                                                                                                 | —                                                                          | ☑ 2026-10-20, amended |
| **S-9**  | ~~Worker pools for `segmentation` and `commerce`; `common` min 1~~ every service scales to zero with settle calls (X-11); sweeps as Cloud Scheduler POSTs to common                                                                                                                                                      | deployment.md §4                                                           | ☑ 2026-10-20, amended |
| **S-10** | Counter reconciliation retires (transactional counters). Feed ranking stays SQL in `common` until it becomes a model, then moves to Python                                                                                                                                                                               | architecture.md §8 J5                                                      | ☑ 2026-10-20          |
| **S-11** | Tenancy defence in depth: Postgres RLS; per-prefix Storage IAM; one Kafka user per product (X-11)                                                                                                                                                                                                                                   | engineering.md §6 Firestore rules                                          | ☑ 2026-10-20          |
| **S-12** | Paystack webhooks land on `common` (verify + store raw + outbox); interpretation in `commerce`                                                                                                                                                                                                                           | —                                                                          | ☑ 2026-10-20          |
| **S-13** | Event types `apparule.<domain>.<event>` on the shared lanes `cuelabs.uploads/requests/results` (X-11)                                                                                                                                                                                                                    | pipeline draft's `apparule.uploaded/ready/processed`                       | ☑ 2026-10-20, amended |
| **S-14** | Ports: common 8080, segmentation 8081 (keeps `measure`'s), uploads 8082, commerce 8083, moderation 8084                                                                                                                                                                                                                  | pipeline draft (uploads 8081, segmentation 8082)                           | ☑ 2026-10-20          |
| **S-15** | **Upload tickets**: `common` authorizes every upload first and issues a single-use, 5-minute ticket signed with its private key (Ed25519); the gateway verifies it with the public key and accepts nothing without one. The gateway is stateless (no database, no Redis); all limits and quotas are enforced in `common` | the pipeline draft's gateway, which stored images before any authorization | ☑ 2026-10-20          |

Done on ratification (2026-10-20): S-1…S-15 recorded in decisions.md,
`.cuelabs/project.yaml` updated (`backend: {common, segmentation, uploads,
commerce}`), and the docs in §12 rewritten. Still to do in the standard:
add "apparule's uploads/segmentation/commerce" to
`repository-and-services.md`'s multi-service example list.

---

## 14. Migration plan

No production data exists (X-6), so there is no data migration. Phases
follow the roadmap's revised order; each ships behind the web's
per-surface API-base flip, so the mock keeps serving anything not yet
real.

| Phase                  | Delivers                                                                                                                                                                                                  | Exit criteria                                                                                                              | Maps to    |
| ---------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------- | ---------- |
| **A. Foundations**     | Provision Postgres, Kafka, Redis (cloud + compose); `common` on Postgres: Google sign-in, consent, instance requests, outbox, migrations, contract tests                                                  | Auth, consent and instance-request surfaces run against real `common`; contract suite green for them                       | Roadmap P1 |
| **B. Vault + capture** | `uploads`; `measure` → `segmentation` as a Kafka worker with per-pose QC and A-10 templates; capture topics; polling UI on web and app; save/retake; sweeps for stuck and unsaved sessions                | capture → QC fail → retake one pose → save, on both surfaces; retention jobs live                                          | Roadmap P2 |
| **C. Social**          | Post media and attachments through `uploads`; feed/explore SQL ranking; follows, likes, saves, comments with transactional counters; reports and blocks; notification rows + `commerce` notify-only (FCM) | post → follow → feed → like/comment E2E with T&S actions; pushes arrive                                                    | Roadmap P3 |
| **D. Commerce**        | Webhook receiver, `provider_event`, ledger; `commerce` money consumers; escrow timeout, quote expiry, auto-confirm sweeps; reconciliation job                                                             | request → quote → pay → deliver → payout on Paystack sandbox; money invariant property test green; disputes freeze payouts | Roadmap P4 |
| **E. SMPL**            | `segmentation` v2 (fitting, mesh girths) on GPU                                                                                                                                                           | Accuracy report published; cloud girth sessions selectable                                                                 | Roadmap P5 |

---

## 15. Open questions

1. **Kafka that powers off when idle.** _Answered 2026-10-13 (X-11): the
   shared Kafka powers off when idle and a sibling product's reaper keeps it alive;
   see the amendment at the top._ Original question: the shared Kafka powers off when idle,
   and this design has always-on consumers. Does Apparule wait for it?
2. **Self-host `/measure`.** Should `segmentation` keep a synchronous
   `POST /measure` for self-hosters who only want the measuring engine,
   without Kafka? It would sit behind a flag and be off in cloud.
3. **Offline scope in the Flutter app.** Which screens must work offline
   (vault read-only? drafts only?) now that Firestore's sync is gone.
   _Recorded 2026-12-15 as what the app does today: drafts, the kept account
   and the capabilities report survive offline, the vault does not
   (decisions.md M-14)._
4. **Exports.** PDF/CSV generation is formatting, not a decision, so it
   stays in `common` for now. Move to a job if generation gets slow.
5. **GPU for SMPL (Phase E).** Cloud Run GPU worker pool or a GKE node
   pool; decide with the licensing outcome (A-3).
6. **Shared Postgres.** Can a sibling product and Apparule share one managed Postgres
   service (two logical databases) within the provider's plan limits?
7. **Consent of a shop's customers.** Consent is recorded per account and
   per document version (`CONSENT_RECORD`, data-model.md §2). When a tailor
   shop captures one of _its_ customers (`CUSTOMER.kind = client`), the
   person in the photos isn't the account holder, and nothing records
   their consent. This needs a product and legal answer: for example a
   per-customer consent record the shop attests to, or the customer
   confirming by link. _Answered 2026-12-15 (A-14, #404, #406): the
   customer confirms by link; `common` checks it when it issues the ticket for that customer's session
   and when a copy is sent (flows/designer.md §7)._

8. **Tax on ad sales** (owner-only). Receipts state ads without tax (D76); whether to charge VAT on ad sales, and where, is a business and legal answer.
9. **Stripe keys** (owner-only, C37). Until they exist, an ad in a Stripe-only currency answers `provider_unavailable`; Paystack currencies work first.
10. **Music in Reels.** None in the first release (original audio only, D68); a licensed library is a later commercial decision.
11. **Paid events and tickets.** Events are free in the first release (D74); ticketing would go through `commerce` and the ledger.
12. **Fashion-weeks research.** `~/Code/handoff/apparule/research/` does not exist on 4 Dec 2026; the hub ships empty and is filled by staff when it lands (D74).

---

## 16. Implementation notes **[Decided, 2026-10-20]**

The design was built as written. These are the places where building it
settled a detail the draft left open, or corrected it. Each is reflected in
the code and in the docs rewritten from this one.

| #    | Topic                          | What was built                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          | Why                                                                                                  |
| ---- | ------------------------------ | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------- |
| I-1  | **Shared base layout**         | Every service has the same base: entry, typed fail-fast `config`, `health`, `kafka` (events, envelope, producer, consumer), a settle call or route, `storage` (`gcs` \| `s3`), `contract` (schema validation), `telemetry`. `uploads` starts from a sibling product's gateway; `segmentation` and `commerce` share the Python plumbing.                                                                                                                                                                                                                                                                                 | One mental model across Go, Node and Python, and across products.                                    |
| I-2  | **Contract**                   | `api/common/contract/`: the envelope, shared definitions, a schema and example per event, and `upload-ticket.md`. The Go binary embeds them; the other images build from the repo root and copy them in; every service's tests validate the examples. Money is integer minor units with a currency.                                                                                                                                                                                                                                                                                                                     | One copy, no drift across three languages.                                                           |
| I-3  | **Upload ticket format**       | `v1.<base64url claims>.<base64url Ed25519 signature>`; claims `kid, jti, account_id, target {kind: capture \| post_media \| attachment, id}, poses, max_files, max_bytes, iat, exp`. Multipart fields: `image_front`/`image_side` for captures, `images` otherwise.                                                                                                                                                                                                                                                                                                                                                     | The draft named the algorithm, not the wire format.                                                  |
| I-4  | **Capture contract**           | `POST /me/sessions` takes JSON: `{method: manual, measurements}` stores at once; `{input_height_cm}` answers `201` with the session (`awaiting_upload`) and an `upload` object (ticket, URL, fields, limits). `GET /sessions/{id}` adds `status` `awaiting_upload \| processing \| failed_qc \| failed`, `qc {code, pose, message, guidance}` and `poses {front, side: accepted \| failed \| uploaded}`. The vault list shows only `pending_save` and `complete`.                                                                                                                                                       | §7.3's one contract change, made concrete.                                                           |
| I-5  | **Attempts**                   | Each upload (first or retake) increments `attempt`; `capture.ready` carries it and `capture.measured` echoes it, so a late result for an older attempt is ignored. A retake replaces only its pose's image; the accepted pose's image is reused.                                                                                                                                                                                                                                                                                                                                                                        | Retakes and re-sends must not race.                                                                  |
| I-6  | **Timeouts on the shared bus** | Overdue `processing` sessions are re-sent once after 60 s (`resent_at`) and failed with `pipeline_busy` after 180 s, not 60 s; a result that lands after that still reaches the session. `awaiting_upload` sessions are deleted 10 minutes after their last live ticket.                                                                                                                                                                                                                                                                                                                                                | X-11's re-send rule, and a cold `segmentation` (scale to zero, MediaPipe load) needs more than 60 s. |
| I-7  | **mediapipe_2d_v2**            | Lengths from the front view's landmarks; girths as an ellipse from the front view's segmentation width and the side view's depth at the same body row; each view scaled by 93% of the stated height; capture-qc.md §4's confidence across both views; every name in the customer's A-10 template. Rows and factors live in one `Calibration` block, uncalibrated until the two-view benchmark (capture-qc.md §3).                                                                                                                                                                                                       | A-10b needs every template measure; the segmenter from #204 makes depth measurable.                  |
| I-8  | **Media**                      | Post media and attachments are create-then-upload batches: `POST /media/tickets`, `POST /requests/{id}/attachments/tickets`, polled by `GET /media/batches/{id}`. Published post images move to `media/`; every image, attachment and export is served by a short-lived signed URL. Posting needs a designer profile but not KYC (flows/designer.md §1 governs over §6.1's "KYC-complete designer").                                                                                                                                                                                                                    | Signed URLs only, by design; product docs win over a design slip.                                    |
| I-9  | **Bank verification**          | `POST /designer/payout-account` (and `/resolve`) answers `202` with `kyc_state: pending` and sends `payouts.recipient_requested`; `commerce` resolves the name, compares it with the designer's and creates the transfer recipient; the outcome sets `verified` or a reason.                                                                                                                                                                                                                                                                                                                                            | Paystack calls belong to `commerce` (S-6); B8's resolving state becomes a poll.                      |
| I-10 | **Pay**                        | `POST /requests/{id}/pay` returns the order with a `checkout` (reference, amount, email, Paystack public key); the order turns `paid` only when `commerce` settles the charge from the webhook. The webhook is stored by a hash of its raw body (Paystack sends no event id).                                                                                                                                                                                                                                                                                                                                           | Payments settle by webhook, never by a client's word (§6.3).                                         |
| I-11 | **Ledger integrity**           | `ledger_entry` is append-only (update and delete rules), and a deferred constraint trigger rejects a commit whose lines for one outcome don't sum to zero. Outcome ids are uuid5 of their source, so a redelivered decision is stored once.                                                                                                                                                                                                                                                                                                                                                                             | engineering.md §4's money invariant as a database rule.                                              |
| I-12 | **RLS mechanics**              | `FORCE ROW LEVEL SECURITY` on the vault, orders, threads, payments, notifications, consent and system tables. Transactions set `app.account_id`, or `app.bypass_rls` for consumers, sweeps, webhooks and staff; a notification for another account lifts RLS for that one insert. Public social tables have none. The app connects as a non-superuser that owns its database.                                                                                                                                                                                                                                           | The integration test proves isolation under a non-superuser.                                         |
| I-13 | **Notifications**              | The row is written with the event that causes it; `notifications.created` carries the device tokens (new `device_token` table, `POST /me/devices`), the email for money events, and the rendered text. `capture_result` rows drive a silent push and stay out of the activity list.                                                                                                                                                                                                                                                                                                                                     | `commerce` has no store to look these up in.                                                         |
| I-14 | **Scale to zero**              | Every service runs at min 0 on request-based CPU; publishers settle their consumers with `POST /internal/settle`, awaited inside the request that caused it (a call that got no answer in time is dispatched, and a later settle confirms it, so the retry waits for the next `captures` pass: a minute, 15 minutes on staging); `common` publishes its outbox before it answers; the `captures` sweep runs a settle every minute (staging `*/15`).                                                                                                                                                                     | S-9 as amended.                                                                                      |
| I-15 | **Local object storage**       | Compose runs SeaweedFS (S3 on :8333): MinIO's community images are no longer published. Cloud serves media by signed URL only.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          | Parity with the other products.                                                                      |
| I-16 | **Gateway runtime**            | NestJS 11, as a sibling product's: Nest 12 is ESM-only and Jest's decorator path doesn't support it cleanly yet.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        | Dependabot holds the major.                                                                          |
| I-17 | **Account deletion**           | The retention sweep deletes a `deletion_pending` account with nothing in flight, whatever reports name it; one that an order, a paid sponsored post or a staff action on a report names keeps an anonymized row with only its id and creation date (the kept records reference it). Either way its vault, posts, stories, uploads and their files, social activity, hosted events and personal workspace go, the messages it sent are erased, and others' notifications that name it go; a report about it keeps its preview, and its subject's evidence hold its copies, until the report is closed and the hold ends. | flows/auth.md §4, within foreign keys.                                                               |
