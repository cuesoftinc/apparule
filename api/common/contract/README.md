# Kafka message contract

JSON Schemas (draft 2020-12) for every message between Apparule's services
(system-design.md §5.3). Each service validates what it produces and what it
consumes against these files.

`api/common` owns them because it owns the data. The other services get them
at build time: their images are built from the repository root and copy
`api/common/contract/*.schema.json` in (see each service's Dockerfile).

## Envelope

Every message is an [envelope](envelope.schema.json):

```json
{
  "type": "apparule.capture.ready",
  "version": "1.0",
  "id": "6f1c…",
  "produced_at": "2026-10-19T10:00:00Z",
  "request_id": "5c2a…:1",
  "data_ref": { "bucket": "…", "key": "apparule/stg/compute/6f1c….json" }
}
```

`request_id` names the piece of work. Every request carries one, kept when
the owner re-sends it (a capture's is `<session id>:<attempt>`); every result
carries its request's, and common keeps the first result per `request_id`.
A message that keeps failing after a few attempts becomes a failed result
(or a recorded failure in common) and is committed: a stuck partition would
stall the other products on the lanes.

Apparule's events ride the three lanes of the shared message bus
(decisions.md X-11), which Expendit and Upstat read too. So every producer
writes the payload to `apparule/<env>/compute/<id>.json` and sends `data_ref`;
storage permissions keep Apparule's data to itself. `data` inline is accepted
by the schema for fixtures and tests only. Consumers read `type` first and
skip, without validating, anything that isn't an Apparule event they handle.

## Events and lanes

| Event (schema)                                                         | Lane               | Key                   | Producer → consumer            |
| ---------------------------------------------------------------------- | ------------------ | --------------------- | ------------------------------ |
| [capture.uploaded](capture.uploaded.schema.json)                       | `cuelabs.uploads`  | session id            | uploads → common               |
| [media.uploaded](media.uploaded.schema.json)                           | `cuelabs.uploads`  | target id             | uploads → common               |
| [moderation.decided](moderation.decided.schema.json)                   | `cuelabs.uploads`  | target id             | uploads → common               |
| [capture.ready](capture.ready.schema.json)                             | `cuelabs.requests` | session id            | common (outbox) → segmentation |
| [orders.transition](orders.transition.schema.json)                     | `cuelabs.requests` | request id            | common (outbox) → commerce     |
| [payments.provider_event](payments.provider_event.schema.json)         | `cuelabs.requests` | provider event id     | common (outbox) → commerce     |
| [payouts.recipient_requested](payouts.recipient_requested.schema.json) | `cuelabs.requests` | designer id           | common (outbox) → commerce     |
| [ledger.reconcile_requested](ledger.reconcile_requested.schema.json)   | `cuelabs.requests` | `reconcile`           | common's hourly job → commerce |
| [notifications.created](notifications.created.schema.json)             | `cuelabs.requests` | account id            | common (outbox) → commerce     |
| [capture.measured](capture.measured.schema.json)                       | `cuelabs.results`  | session id            | segmentation → common          |
| [payments.outcome](payments.outcome.schema.json)                       | `cuelabs.results`  | request / designer id | commerce → common              |
| [media.transcode_requested](media.transcode_requested.schema.json)     | `cuelabs.requests` | job id                | common (outbox) → media        |
| [media.transcode_result](media.transcode_result.schema.json)           | `cuelabs.results`  | job id                | media → common                 |
| [live.requested](live.requested.schema.json)                           | `cuelabs.requests` | stream id             | common (outbox) → media        |
| [live.state](live.state.schema.json)                                   | `cuelabs.results`  | stream id             | media → common                 |
| [social.post_tag_requested](social.post_tag_requested.schema.json)     | `cuelabs.requests` | post id               | common (outbox) → common       |
| [ads.spend_batch](ads.spend_batch.schema.json)                         | `cuelabs.requests` | campaign id           | common (counters_flush) → commerce |
| [ads.campaign_state](ads.campaign_state.schema.json)                   | `cuelabs.results`  | campaign id           | commerce → common              |
| [ads.refund_requested](ads.refund_requested.schema.json)               | `cuelabs.requests` | campaign id           | common (outbox) → commerce     |
| [tryon.garment_requested](tryon.garment_requested.schema.json)         | `cuelabs.requests` | job id                | common (outbox) → tryon        |
| [tryon.garment_result](tryon.garment_result.schema.json)               | `cuelabs.results`  | job id                | tryon → common                 |
| [tryon.render_requested](tryon.render_requested.schema.json)           | `cuelabs.requests` | job id                | common (outbox) → tryon        |
| [tryon.render_result](tryon.render_result.schema.json)                 | `cuelabs.results`  | job id                | tryon → common                 |
| [body.mesh_requested](body.mesh_requested.schema.json)                 | `cuelabs.requests` | customer id           | common (outbox) → segmentation |
| [body.mesh_result](body.mesh_result.schema.json)                       | `cuelabs.results`  | customer id           | segmentation → common          |

The social set (docs/social-contract.md) also widens three existing events,
all additive and sent only after common accepts them: `media.uploaded` and
`moderation.decided` 1.1 take the new upload target kinds (`media.uploaded` may
carry `video` instead of `images`), `payments.outcome` takes the `ad_*` kinds,
and `payments.provider_event` takes `provider: stripe` (L22) and an `ad_charge`
lookup beside `order`. Social-set money uses `money_any` (any ISO 4217 code,
C37); `money` takes any ISO 4217 code for the order events too.

On Pub/Sub (hosted, `BUS_DRIVER=pubsub`, decisions.md X-12) each lane is one
topic per product, `apparule-uploads`, `apparule-requests` and
`apparule-results`, except commerce's money events: `payments.outcome` (marks
orders paid and books the ledger) and `ads.campaign_state` (turns a paid ad on
or off). They go to their own topic, `apparule-payments`, which only commerce
may publish to (every worker may publish to `apparule-results`). They share it
so an ad charge's outcome and the campaign state after it, both keyed by the
campaign, stay in order. common takes them from `POST /internal/pubsub/payments`,
which accepts nothing else. The move has two phases. Phase 1: commerce
publishes to `apparule-payments`, and `POST /internal/pubsub/results` still
handles a money event (an older commerce may still send one there during the
roll) but logs a WARN line (`commerce money event on the shared results route`)
for each. Phase 2, once that count stays at zero: the results route acks and
refuses them with one error line (`commerce money event refused on a shared
route`). During the roll, outcomes for one order can arrive on both topics;
outcome slots are idempotent, so the second is a no-op. On Kafka both stay on
`cuelabs.results`.

There are no compacted topics (X-11): the measurement template travels inside
`capture.ready`, and the ledger slice to reconcile inside
`ledger.reconcile_requested`. Apparule sends no heartbeat; Expendit is the
bus's keep-alive owner.

Shared types (ids, poses, QC codes, money, object refs, ledger lines) are in
[defs.schema.json](defs.schema.json). Money is always an integer in minor
units (kobo) with its currency.

The upload ticket the gateway verifies is specified in
[upload-ticket.md](upload-ticket.md). The upload gate's HTTP answer (not an
event: `api/uploads` waits for it before it stores anything) is
[moderation.verdict.schema.json](moderation.verdict.schema.json); the decision
it becomes is `moderation.decided`.

## Currency table

[currency/currencies.json](currency/currencies.json) is the one table of ISO
code, symbol, disambiguated symbol and minor-unit exponent (ruling C60). Go
embeds it; `make gen-currencies` writes the web and Flutter copies and
[currency/golden.json](currency/golden.json), the cases every platform's tests
format and compare. `make check-currencies` fails when a generated file drifts.

## Changing a schema

1. Additive change (new optional field): edit the schema and bump the
   envelope's minor (`1.0` → `1.1`).
2. Breaking change: bump the major the producer sends. Consumers reject a
   major they don't support as a contract error, so upgrade every consumer
   to accept both majors before any producer sends the new one.
3. Update the matching example in `examples/`. Every service's tests validate
   the examples, so a schema and its consumers can't drift silently.
