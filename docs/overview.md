# Overview

Apparule is first a body-measurement app: two phone photos (front and side)
become the measurements a tailor needs, kept with a 3D body in a private vault.
Around that sits a fashion social app. People follow designers, watch looks,
reels and stories, try a look on their own 3D body, and commission outfits with
a frozen copy of their measurements; designers quote, get paid through escrow,
and deliver.

## Architecture

```mermaid
flowchart LR
    subgraph clients
        WEB[web + dashboard<br/>Next.js, App Hosting]
        MOB[Flutter mobile]
    end
    GO[Sign-in<br/>Google, Apple, emailed code, phone code]
    subgraph server["GCP Cloud Run (scale to zero)"]
        AC[api/common, Go<br/>CRUD]
        UP[api/uploads, Node<br/>upload gateway]
        SG[api/segmentation, Python<br/>pose QC · measurements]
        CM[api/commerce, Python<br/>payments · notifications]
        MD[api/moderation, Python<br/>fashion-only upload gate]
        MV[api/media, Python<br/>video transcoding]
        RT[api/realtime, Node<br/>WebSocket gateway]
        TO[api/tryon, Python<br/>3D garments · Try On]
    end
    subgraph data
        PG[(managed Postgres)]
        CS[(Cloud Storage)]
        RD[(managed Redis)]
        K[[shared Kafka]]
    end
    WEB --> FB
    MOB --> FB
    WEB --> AC
    MOB --> AC
    WEB --> UP
    MOB --> UP
    AC --> PG
    AC --> RD
    UP --> CS
    UP --> K
    AC <--> K
    K <--> SG
    K <--> CM
    SG --> CS
```

- **`web`** — Next.js marketing site + dashboard (Firebase App Hosting).
- **`mobile`** — Flutter app (iOS/Android): guided two-pose capture, feed, orders.
- **`api/common`** — Go: the product API, the only client of Postgres; authorizes uploads and stores every decision.
- **`api/uploads`** — Node (NestJS): the ticketed upload gateway; strips EXIF and GPS.
- **`api/segmentation`** — Python: per-pose quality checks and measurements (MediaPipe).
- **`api/commerce`** — Python: payment decisions and payouts (Paystack and Stripe), push and email delivery.
- **`api/moderation`** — Python: the classifier behind the fashion-only upload gate.
- **`api/media`** — Python: video transcoding into streamable ladders; no public ingress.
- **`api/realtime`** — Node: the WebSocket gateway that pushes pointer-only pings to a connected account.
- **`api/tryon`** — Python: garments drafted from posts, fitted on a 3D body, and Try On renders.
- **Auth**: Google, Apple, emailed six-digit code and phone code; `GET /api/v1/auth/providers` reports which are on for a deployment. `api/common` runs every flow and signs its own session JWT ([flows/auth.md](flows/auth.md)).
- **Data** — Postgres (system of record, S-3), Cloud Storage, shared managed Redis, and the shared Kafka (X-11).

## Editions

There are two editions of one product: Apparule at apparule.com and the
open-source edition at apparule.cuesoft.io. They share one MIT codebase and one
set of features. They differ only in the landing and in configuration; the
backend has no edition flag. Anything that only makes sense hosted goes behind
a capability reported by `GET /api/v1/capabilities`, never into a separate
build. Apparule Cloud (the request queue for a hosted instance) is offered on
the open-source edition only.

## Self-host

The repository has eight services: `api/common`, `api/uploads`,
`api/moderation`, `api/segmentation`, `api/commerce`, `api/media`,
`api/realtime` and `api/tryon`.

- `make up` starts Docker Compose with Postgres, Kafka, Redis and SeaweedFS
  (S3), the web app and seven of the eight services: every one except
  `api/tryon`, which has no compose entry. Compose also runs the sweep loop
  and MediaMTX for live streams.
- The Helm chart in `deploy/helm` deploys `common`, `uploads`, `moderation`,
  `segmentation`, `commerce` and `web`, with the sweeps as CronJobs. It leaves
  out `media`, `realtime` and `tryon`, and it does not deploy Postgres, Kafka,
  Redis or object storage. `deploy/terraform` applies the chart.
- Try On renders and 3D drape need paid keys and a GPU that a self-hoster
  supplies; `GET /api/v1/capabilities` reports the parts a deployment does not
  run.

The [system design](system-design.md) explains why it is shaped this way. See
[setup.md](setup.md) to run the stack locally, and the
[repository structure](https://github.com/cuesoftinc/apparule#repository-structure) in the README.

## Product & design documentation
> Published site: **https://cuesoft.gitbook.io/apparule** (Git-synced from this folder on every merge to main).

- [prd.md](prd.md) — product requirements breakdown (personas, requirements, compliance, open questions)
- [system-design.md](system-design.md) — the ratified system design: services, transports, data ownership, flows
- [architecture.md](architecture.md) — the system as built: services, sequences, SMPL plan
- [data-model.md](data-model.md) — entities, storage mapping, data classification
- [api.md](api.md) — the HTTP surface and conventions
- [roadmap.md](roadmap.md) — phased plan with cross-repo dependencies
- [design.md](design.md) + [pages.md](pages.md) — design language, screens, microinteractions
- [order-lifecycle.md](order-lifecycle.md) — commission order state machine, permissions, notifications
- [decisions.md](decisions.md) — the decision register
- [deployment.md](deployment.md), Cloud Run + App Hosting contract (infrastructure-as-code provisioning, CI/CD)
- flows/ — feature flow specs with edge cases: [auth](flows/auth.md), [vault](flows/vault.md), [request](flows/request.md), [designer](flows/designer.md)
- [capture-qc.md](capture-qc.md) — QC thresholds + measurement-confidence formulas
- [engineering.md](engineering.md) — error catalog, authz matrix, rate limits, testing strategy, logging rules
- [features.md](features.md) — granular build backlog (stable unit IDs per phase)
