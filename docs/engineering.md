# Apparule — Engineering Contracts

> Cross-cutting contracts the flow specs assume: error envelope + catalog,
> authorization matrix, rate limits, testing strategy, logging rules.
> Web implementation follows [web-implementation.md](web-implementation.md).
> Ecosystem-shared conventions originate here and are mirrored by the other
> products' engineering.md files.

## 1. Error envelope (ecosystem standard)

```json
{
  "error": {
    "code": "snake_case_stable",
    "message": "human copy",
    "details": {}
  }
}
```

- `code` is the API contract (clients switch on it); `message` is display
  copy and may change freely; `details` is optional structured context.
- gRPC-less product: HTTP only. Status ↔ code families:

| HTTP | Family                                                                                                                                                                 |
| ---- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 400  | `invalid_*` (malformed input)                                                                                                                                          |
| 401  | `unauthenticated`, `token_expired`                                                                                                                                     |
| 403  | `consent_required`, `forbidden`, `account_disabled`, `kyc_incomplete`                                                                                                  |
| 404  | `not_found` (never distinguishes "exists but not yours")                                                                                                               |
| 409  | `duplicate_request`, `post_unavailable`, `name_taken` (username claim, api.md `/me`), `idempotency_conflict`, `account_has_active_orders` (deletion, flows/auth.md §4) |
| 422  | QC codes (capture-qc.md §1–2), `snapshot_invalid`                                                                                                                      |
| 429  | `rate_limited` (+ `Retry-After`)                                                                                                                                       |
| 5xx  | `internal`, `pipeline_busy`, `provider_unavailable`                                                                                                                    |

Full product catalog = the union of codes in flows/* and capture-qc.md; new
codes land in those docs first, never invented ad-hoc in code review.

## 2. Authorization matrix

Roles: **visitor** (unauthenticated), **user** (account), **designer**
(user + verified designer profile), **moderator** (staff), plus workspace
membership for vault-of-customers use (SME mode).

| Resource / action                | visitor          | user                                                 | designer                                                                   | moderator                                                                                             |
| -------------------------------- | ---------------- | ---------------------------------------------------- | -------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------- |
| Feed/explore read, post detail   | ✓ (public posts) | ✓                                                    | ✓                                                                          | ✓                                                                                                     |
| Like/save/comment/follow         | —                | ✓                                                    | ✓                                                                          | ✓                                                                                                     |
| Create post                      | —                | —                                                    | ✓ (designer profile)                                                       | —                                                                                                     |
| Post accepts requests            | —                | —                                                    | ✓ (KYC complete, A-2 — `post_unavailable` otherwise; flows/designer.md §1) | —                                                                                                     |
| Own vault (read/write)           | —                | ✓ self only — **no role ever reads another's vault** | ✓ self                                                                     | —                                                                                                     |
| Workspace customers/sessions     | —                | workspace members                                    | —                                                                          | —                                                                                                     |
| Create request                   | —                | ✓ (verified, vault non-empty, consent)               | ✓ as customer                                                              | —                                                                                                     |
| Request read/messages            | —                | party only (customer or that designer)               | party only                                                                 | on dispute                                                                                            |
| Quote/decline/status             | —                | —                                                    | ✓ own requests                                                             | dispute resolution                                                                                    |
| Pay / confirm delivery / dispute | —                | ✓ own orders                                         | —                                                                          | resolve                                                                                               |
| Earnings/payout account          | —                | —                                                    | ✓ self                                                                     | —                                                                                                     |
| Reports/blocks                   | —                | ✓                                                    | ✓                                                                          | queue + actions (block semantics: data-model §6.2 — feed filtering, interaction bans, orders survive) |

Enforcement: middleware resolves `{account, designer?, workspace?}` from the
verified token once per request. A route's required capability is declared in
`api/common/internal/router/capabilities.go` (`router.CapabilityOf`): **open**
(the anonymous reads of `middleware.AnonymousRead`, the parent's approval page and the client's copy page), **account** (any signed-in
account), **designer** and **staff**. The router refuses a caller without the
capability before the handler runs, with the refusal the route has always
answered (`403 designer_profile_required`, or `403 forbidden` with
`details.reason` `designer_required` on ads; `403 forbidden` for staff).
Rules that depend on the record (party only, event or live host, owner) stay in
the service and answer `404 not_found` to a non-party. A router test runs every
route as visitor, user, designer and moderator, and fails when a route is
missing from the table below or the table lists a route the router does not
serve.

Routes that need more than a signed-in account:

<!-- capability-table:begin -->

| Route                                                     | Needs            |
| --------------------------------------------------------- | ---------------- |
| `DELETE /api/v1/designer/clients/{id}`                    | designer profile |
| `DELETE /api/v1/designer/clients/{id}/copy`               | designer profile |
| `DELETE /api/v1/designer/clients/{id}/share`              | designer profile |
| `DELETE /api/v1/designer/cueprise-store`                  | designer profile |
| `GET /api/v1/ads/campaigns`                               | designer profile |
| `GET /api/v1/ads/rate-card`                               | designer profile |
| `GET /api/v1/ads/receipts`                                | designer profile |
| `GET /api/v1/ads/receipts/{id}`                           | designer profile |
| `GET /api/v1/designer/banks`                              | designer profile |
| `GET /api/v1/designer/clients`                            | designer profile |
| `GET /api/v1/designer/clients/{id}`                       | designer profile |
| `GET /api/v1/designer/cueprise-store`                     | designer profile |
| `GET /api/v1/designer/earnings`                           | designer profile |
| `GET /api/v1/designer/garment-sketches`                   | designer profile |
| `GET /api/v1/designer/payout-account`                     | designer profile |
| `GET /api/v1/me/ship-from`                                | designer profile |
| `GET /api/v1/me/wholesale`                                | designer profile |
| `PATCH /api/v1/ads/campaigns/{id}`                        | designer profile |
| `PATCH /api/v1/designer/clients/{id}`                     | designer profile |
| `POST /api/v1/ads/audience-size`                          | designer profile |
| `POST /api/v1/ads/campaigns`                              | designer profile |
| `POST /api/v1/ads/campaigns/{id}/pay`                     | designer profile |
| `POST /api/v1/ads/campaigns/{id}/submit`                  | designer profile |
| `POST /api/v1/ads/campaigns/{id}/verify-payment`          | designer profile |
| `POST /api/v1/ads/estimate`                               | designer profile |
| `POST /api/v1/designer/clients`                           | designer profile |
| `POST /api/v1/designer/clients/{id}/copy`                 | designer profile |
| `POST /api/v1/designer/clients/{id}/share`                | designer profile |
| `POST /api/v1/designer/garment-sketches`                  | designer profile |
| `POST /api/v1/designer/payout-account`                    | designer profile |
| `POST /api/v1/designer/payout-account/connect`            | designer profile |
| `POST /api/v1/designer/payout-account/connect/dashboard`  | designer profile |
| `POST /api/v1/designer/payout-account/resolve`            | designer profile |
| `POST /api/v1/posts/{id}/garment-3d`                      | designer profile |
| `PUT /api/v1/designer/cueprise-store`                     | designer profile |
| `PUT /api/v1/me/press-kit`                                | designer profile |
| `PUT /api/v1/me/ship-from`                                | designer profile |
| `PUT /api/v1/me/wholesale`                                | designer profile |
| `PUT /api/v1/me/wholesale/looks/{post_id}`                | designer profile |
| `PUT /api/v1/posts/{id}/press-early-access`               | designer profile |
| `PUT /api/v1/posts/{id}/try-on`                           | designer profile |
| `DELETE /api/v1/staff/fashion-weeks/{id}/pictures/{kind}` | staff            |
| `GET /api/v1/moderation/disputes`                         | staff            |
| `GET /api/v1/moderation/queue`                            | staff            |
| `GET /api/v1/staff/shipping-variance`                     | staff            |
| `GET /api/v1/staff/verifications`                         | staff            |
| `PATCH /api/v1/staff/fashion-weeks/{id}`                  | staff            |
| `POST /api/v1/moderation/ads/{creative_id}/decision`      | staff            |
| `POST /api/v1/moderation/live/{id}/cut`                   | staff            |
| `POST /api/v1/moderation/reports/{id}/action`             | staff            |
| `POST /api/v1/moderation/consents/{id}/uphold`            | staff            |
| `POST /api/v1/moderation/consents/{id}/void`              | staff            |
| `POST /api/v1/moderation/requests/{id}/resolve`           | staff            |
| `POST /api/v1/staff/fashion-weeks`                        | staff            |
| `POST /api/v1/staff/verifications/{kind}/{username}`      | staff            |
| `PUT /api/v1/staff/fashion-weeks/{id}/pictures/{kind}`    | staff            |

<!-- capability-table:end -->

## 3. Rate limits (per account unless stated)

| Surface                                                 | Limit                                                                        |
| ------------------------------------------------------- | ---------------------------------------------------------------------------- |
| `POST sessions` (capture)                               | 10/min, 100/day                                                              |
| Likes/saves/follows                                     | 60/min combined (anti-spam), silent absorb over-limit for idempotent toggles |
| Comments                                                | 10/min                                                                       |
| Order thread messages (`AddMessage`)                    | 30/min                                                                       |
| Direct and group messages (`SendMessage`, `SendDirect`) | 30/min                                                                       |
| Reports (`FileReport`)                                  | 10/hour                                                                      |
| Session exports (`ExportSession`)                       | 20/day                                                                       |
| Requests                                                | 10 open total (flows/request.md), 20 created/day                             |
| Posts (designer)                                        | 20/day                                                                       |
| Auth attempts                                           | sign-in starts limited per source and overall (Redis, in-memory fallback)    |
| Media upload bandwidth                                  | 100 MB/day/account                                                           |

429 + `Retry-After`; limits enforced in api/common (shared Redis, X-5). Web and mobile answer a 429 on a message, a report or an export with a "slow down" line instead of the generic failure.

**Read cache (N280).** The same Valkey also keeps short-lived copies of the hot reads: the feed's organic page (30 s), Explore (45 s), a profile, its looks and a post (60 s). Entries are per signed-in viewer, with one shared key for a reader who is not signed in, so nothing viewer-specific is shared. Every entry carries a content generation and the viewer's own generation: any write that is not on the exempt list in `middleware/readcache.go` (posts, profile, follows, blocks, consent, deletion, moderation, staff), and every job and consumer, bumps the content generation, so a hidden, blocked or deleted item is gone from the next read. A viewer's own like, save and Not interested drop only their entries; other people's like and comment counts catch up within the TTL (so the feed's "engagement stays live" now means within 30 s). Sponsored cards are never cached. Valkey errors fall back to the database with one warning every 10 s. A new public read must be added to `cachedReads` or `uncachedPublicReads` in `router/readcache.go` (`TestEveryPublicReadIsCachedOrExempt`).

**Session cache (N288).** The session check every signed-in request makes (the account's session state, principal and roles) is kept in the same Valkey for 10 s, under a key derived from a hash of the token's subject, id and epoch; the raw token is never stored. An entry is valid only while the account's auth version and the global one match what it was stored under, read in the same round trip. Every write that revokes a session or changes what one resolves to (sign-out, sign-out everywhere, suspension, deletion, roles, staff, parent consent, age band, strikes and restrictions, KYC, designer enablement, the purge) calls `repository.TouchAuth` in its transaction; the DB wrapper bumps the version after commit, before the response. `TestAuthWritesTouchAuth` fails the build for a function that writes that state without it. Valkey errors fall back to the live check.

## 4. Testing strategy

| Layer                          | Scope                                                                             | Non-negotiables                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          |
| ------------------------------ | --------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Unit (Go table-driven; pytest) | handlers, services, QC math                                                       | capture-qc golden images (1 per QC code); order state-machine transition table (every legal + illegal edge); confidence formula fixtures                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| Contract                       | error catalog                                                                     | every documented code producible by a test                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               |
| Integration                    | api/common against a real Postgres as a non-superuser (embedded, or a CI service) | RLS isolation proven cross-account; idempotency under retries; the capture flow with a per-pose retake; the commission flow from webhook to payout                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       |
| E2E smoke (per deploy)         | auth → capture → save → request → quote → pay(sandbox) → deliver                  | runs against sandbox before the deploy completes (release.yml gate)                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      |
| Web performance                | the home page in TEST_MODE, Lighthouse mobile, median of five runs                | each gate is on the median run (`web/lighthouserc.json`, the `web-e2e` job): accessibility 90 or more, performance 87 or more (the home page's agreed target is 0.87, by owner decision of 15 Dec 2026, which loosened issue 458's 90 for this page; the floor is the lowest of the last two runner medians with the current code, 0.89 and 0.90, minus 0.02; five runs per page, because single runs spread 0.52 to 0.87), largest contentful paint 3.9 s or less (the highest of them, 3.56 s, plus 10%), first contentful paint 2 s or less, layout shift 0.1 or less. Before the first load was cut the shared runner scored 0.79 to 0.82 with largest contentful paint near 4.8 s. A mobile run is bounded by what the page loads before its largest contentful paint, so that load is held down: the root layout, the error pages and the home page take their icons from `web/src/components/icons/first-load.tsx`, never the whole icon set (`npm run check:first-load` fails the lint); a below-the-fold picture and the hero film wait until the page has settled or the picture is near the screen (`use-near.ts`, `settled.ts`); the hero's feed picture has a 640 px file and an AVIF; the home page carries only the part of the English catalog it can ask for (`web/src/i18n/messages/en.landing.json`, written by `npm run i18n:landing` from the TypeScript of every module the home route reaches; `npm run check:landing-catalog` fails the lint when it is stale or a home-page component gains a `t()` lookup not named in `web/src/i18n/landing-dynamic.json`); the home page's scripts are merged into fewer chunks (`next.config.ts`). Gate rule: a gate is never lowered, and is raised only in a later PR that shows a higher median on two consecutive CI runs; no PR retunes it after a single run. The scores are in the run summary and the `lighthouse-reports` artifact |
| Money invariants               | platform ledger                                                                   | each outcome's lines sum to zero (a deferred trigger rejects anything else); escrow returns to zero after payout                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                         |

Row-level security tests: vault, order and notification rows unreadable
cross-account by construction (the Postgres integration suite runs in CI,
not optional). Every service validates the Kafka contract's examples.

Dependency audit (build-and-test.yml): `govulncheck` on api/common (a
vulnerability the code reaches), `pip-audit` on each Python service's
requirements and `npm audit --omit=dev` on web, uploads and realtime (high or
critical) fail the PR that changes what they read. A push to main or a manual run reads every
dependency again but only reports (`AUDIT_REPORT_ONLY`): its PR just passed, so
a finding there is an advisory published since, and a red merge commit could
never go green, which would block every later release. The daily
dependency-audit.yml run enforces instead and keeps one issue, "Dependency
audit fails on main", open while it fails. `make audit-go`, `make audit-pip`
and `make audit-npm` run each audit locally. A finding the repository accepts is a row of
`scripts/audit-accepted.txt` with its reason and an expiry date; an expired or
unmatched row fails too. `make test-dependency-audit` runs the parsers offline.

## 5. Logging & observability

- slog JSON (Go) / structlog-style (Python); every request logs one line:
  `request_id, route, status, duration_ms, account_id?` — **account id only,
  never email**.
- **Never-log list** (CI grep-gated by `make check-never-log`; the fields are `scripts/never-log.txt`, accepted uses `scripts/never-log-allowlist.txt`): measurement values, capture image
  bytes/URLs with tokens, session tokens, handoff codes, payment provider payloads,
  message bodies, and a credential in a path. No route carries a token, code
  or secret in its path, since the load balancer and the web host log the raw
  path (`router.TestNoRouteCarriesACredentialInItsPath`): the parent's
  approval token rides in the link's fragment and the request body, a
  device's push token in the body. The request line logs the route template
  and fills in only the other values (`middleware.RouteOf`), and a signed ad
  serve id is logged as its wildcard.
- Events → the monitoring service per flow specs (counters only). Cloud Run structured
  logging picks up slog JSON natively.

## 6. Acceptance

- [x] Error catalog test suite covers every code in flows/* + capture-qc: [error_catalog_test.go](../api/common/internal/service/error_catalog_test.go) fails on a documented `<status> <code>` no source answers; and the capture-qc fail codes carry no status so are not read
- [x] Authz matrix encoded as a router capability table + tests per row (`router/capabilities_test.go`)
- [x] Postgres RLS integration tests in CI
- [x] Money invariant enforced by the database and tested
- [x] Never-log grep gate wired into build-and-test.yml

## CORS contract (ecosystem standard)

- Env: **`CORS_ORIGINS`** — comma-separated exact origins; no wildcard in
  cloud; `http://localhost:3000` default for native dev.
- Behaviour in api/common: echo the request Origin **only if allowlisted**;
  `Vary: Origin`; `Allow-Credentials: true`, because the web app signs in with
  an HttpOnly session cookie as well as the bearer header (flows/auth.md);
  methods `GET, POST, PUT, PATCH, DELETE, OPTIONS`; headers
  `Authorization, Content-Type, Idempotency-Key`; exposed headers
  `Retry-After, X-Request-Id`; preflight 204 with `Access-Control-Max-Age: 600`.
- A cookie-authenticated request is also origin-checked
  (`middleware.CookieRequestAllowed`): its Origin must be the web app exactly
  and Fetch Metadata must say same-origin or same-site, else `403 csrf_rejected`.
  A bearer request carries no cookie and needs no such check.
- api/uploads takes no cookie: `Allow-Credentials: false`, method `POST` (and
  `OPTIONS`), and the `Upload-Ticket` header, plus the trace propagation
  headers (`api/uploads/src/telemetry/cors.ts`).
- Both read the exact-origin allowlist from `CORS_ORIGINS`.

## Telemetry (Datadog APM, X-9, ruling R103)

- Traces: Datadog APM, `dd-trace` in every service (Go: `dd-trace-go` with
  Orchestrion; Python: `ddtrace-run`; Node and web: the shared observability
  library, pinned exactly), under `serverless-init` on Cloud Run. HTTP server
  and client, database and Kafka calls are traced; domain operations get manual
  spans. Trace context propagates on every outbound call, service to service
  included.
- Release identity: every deploy sets `DD_VERSION` (`make check-dd-version`),
  and `make check-observability` fails a service that is not wired the shared
  way (`scripts/check-observability.sh`).
- Logs: slog JSON (Go) or structlog-style (Python) to stdout; Cloud Run's
  native logging collects it and the contract logs reach Datadog on an export
  schedule, so a gap in Datadog is read in Cloud Logging. The never-log list
  applies to every pipeline.
- Browsers and phones: Datadog RUM and browser logs on the web app and the
  mobile app, joined to the API's traces by the propagation headers.
- Product analytics events (the flow specs' instrumentation sections) stay a
  separate pipeline to the monitoring service's `/v1/events`, never mixed with
  operational telemetry.
