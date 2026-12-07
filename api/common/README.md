# Apparule common (`api/common`)

The Go CRUD owner (docs/system-design.md §4): the whole product API, and the
only client of Postgres. It authorizes every upload and issues the ticket for
it, receives Paystack webhooks, publishes through a transactional outbox,
consumes the results of `segmentation` and `commerce`, and runs the
scheduled sweeps (Cloud Scheduler POSTs `/internal/jobs/<name>`). It makes no image or money decisions; it stores the ones
the Python services send.

## Layout

```
cmd/server/            API + Kafka consumers + outbox publisher
cmd/jobs/              one sweep by hand: captures | orders | payments | retention | reconcile | migrate
cmd/ticketkey/         generates an upload-ticket key pair
cmd/appleissuer/       test-only local Apple for sign-in (make apple-issuer); not in the image
contract/              JSON Schemas for every Kafka message (all services validate against them)
migrations/            forward-only SQL; Postgres with FORCE row-level security
internal/config        typed env config (fails fast)
internal/auth          Google and Apple OAuth flows, emailed codes, session JWTs (X-1)
internal/mail          Brevo REST sender and a logging stub for the emailed code
internal/currency      the one place an amount becomes text: symbol joined to the number, never an ISO code (C60)
internal/middleware    request id, logs, CORS, auth → principal
internal/router        the /api/v1 surface (the web mock's contract)
internal/handler       thin HTTP handlers
internal/service       the CRUD rules per domain: accounts, vault, social, orders, moderation
internal/repository    every SQL statement; account-scoped or system transactions
internal/kafka         events, lanes, envelope + claim-check, producer, consumers
internal/outbox        the outbox publisher (leased batches)
internal/sweep         the scheduled jobs (§6.7)
internal/storage       Cloud Storage (ADC) or MinIO; copy and signed URLs
internal/ticket        Ed25519 upload tickets (S-15)
internal/ratelimit     Valkey windows under `REDIS_KEY_PREFIX` (engineering.md §3)
internal/wake          settle calls to scaled-to-zero services
```

## How the pieces meet

- **Capture** (§6.1): `POST /api/v1/me/sessions {input_height_cm}` checks
  consent, the A-10 template, rate limits and the quota, then answers `201`
  with the session (`awaiting_upload`) and an `upload` ticket for
  `api/uploads`. `capture.uploaded` → `capture.ready` (with the template) →
  `segmentation` → `capture.measured` → `pending_save` or `failed_qc {code,
  pose}`. `POST /sessions/{id}/poses/{pose}/ticket` retakes one pose;
  `POST /sessions/{id}/save` moves the images to `captures/`.
- **Post media and attachments**: `POST /api/v1/media/tickets` and
  `POST /api/v1/requests/{id}/attachments/tickets` reserve a batch; the client
  polls `GET /api/v1/media/batches/{id}`, then names the media in
  `POST /posts` or a thread message.
- **Money** (§6.3): `POST /requests/{id}/pay` returns a Paystack `checkout`;
  the authenticated `POST /requests/{id}/verify-payment` and the `payments`
  sweep verify references server-side, while `POST /webhooks/payments`
  validates and stores signed events. Both feed `commerce`'s shared decision;
  `payments.outcome` moves the order and appends balanced ledger lines (a
  deferred trigger rejects anything that doesn't sum to zero).
- **Sweeps**: `POST /internal/jobs/<name>` runs one sweep (`captures`,
  `orders`, `payments`, `reconcile`, `retention`; never `migrate`) and answers
  `{"job","ms"}`. The caller is Cloud Scheduler: its OIDC token must carry
  the audience `SCHEDULER_AUDIENCE` and the verified email
  `SCHEDULER_INVOKER_EMAIL`. Missing token is 401, wrong email 403, either
  variable unset 503, unknown job 404. The `captures` job ends with a settle.
- **Settle** (S-14): `POST /internal/settle` drains common's consumers,
  publishes the outbox, settles segmentation and commerce, and drains again
  for the results, for up to four rounds in the first 30 s of a 40 s budget,
  then settles again the services whose published rows no answer has confirmed
  (`outbox.settled_at`) in the last 10 s, which the rounds cannot use. A
  service that got no answer in 25 s is dispatched, not failed (Cloud Run
  finishes the request, as staging's request logs show); the next pass confirms
  it, which on staging (`captures` at `*/15`) is up to 15 minutes later. It
  answers
  `{"caught_up","ms"}`. The caller's Google ID token must carry the audience
  `SCHEDULER_AUDIENCE` and the verified email `SCHEDULER_INVOKER_EMAIL` or one
  of `SETTLE_INVOKERS`. On Cloud Run (`K_SERVICE` set) nothing publishes
  or consumes between requests: a write's outbox rows are published before
  its response, and the consumers run inside a settle.
- **Tenancy** (S-11): handlers run as the caller (`app.account_id`), so RLS
  hides other accounts' vaults, orders and notifications; consumers, sweeps
  and staff run as system.

## Run

From the repo root (recommended): `make up`. Natively, with Postgres, Kafka,
Redis and MinIO from compose (`make deps-up`). `make run-common` copies `.env.example` to `.env` when it is missing, then starts the server; add `UPLOAD_TICKET_PRIVATE_KEY` from `make ticketkey` first. `make jobs JOB=captures` runs one sweep by hand.

## Test

From the repo root: `make verify-common` includes the RLS + flow integration suite on an embedded Postgres; `make test-common-short` runs the unit tests only.
