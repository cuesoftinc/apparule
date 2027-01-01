# Flow: Commission Request (customer side)

> UI + contract layer over the state machine in
> [order-lifecycle.md](../order-lifecycle.md). Covers the request stepper
> (pages.md C5/B3, MI-10), payment, and every edge case. Preconditions:
> authed (Google-only ⇒ email always verified, flows/auth.md §1) + non-empty
> vault + consent on file.

## 1. The stepper (3 steps, sheet/modal)

| Step | Content | Validation | Errors |
| --- | --- | --- | --- |
| 1 · Measurements | the values the order will send, each with how and when it was measured (`GET /me/order-measurements`); the measures with none are named with a way to add them, warning, not block; where a photo reading is newer than the typed value, either can be picked; freshness warning when every value is >90d | ≥1 value | vault empty → redirect to vault flow with return-path |
| 2 · Details | notes (0–500 chars), budget (optional, ≥ post base price if designer set one, soft warning below), delivery address (recipient, phone, line1/2, city, state, frozen into `REQUEST.delivery` at submit, data-model §6.3), target date (≥ designer turnaround, soft warning) | notes length; date ≥ today+turnaround → else "Designer's typical turnaround is 14 days" warning | |
| 3 · Review | outfit summary, snapshot values (expandable), notes, budget; legal line: accuracy disclaimer + "measurements shared only with this designer for this order" | —   | post deleted/designer deactivated since step 1 → `409 post_unavailable` → "This outfit is no longer available" + close |

Submit: `POST /api/v1/posts/{id}/requests` with `Idempotency-Key` (UUID per
stepper session) — double-taps and retries create exactly one request.
Success: MI-10 confetti + "View order". Failure taxonomy:

| Code | Cause | UX |
| --- | --- | --- |
| `409 duplicate_request` | open request already exists for this customer+post | jump to existing order |
| `409 post_unavailable` | deleted/paused/designer KYC-lapsed | copy above |
| `422 snapshot_invalid` | session deleted between steps | back to step 1, picker refreshed |
| `429` | >10 open requests **[Decided default cap]** | "You have too many open requests" |

## 2. Snapshot semantics (privacy-critical)

- Snapshot is a **server-side frozen copy** created at submit; the client
  never sends raw values.
- For each measure it takes the newest value the buyer typed, else the newest
  read from photos, out of all their own saved sessions. Each value keeps its
  source and date. `photo_measures` names those where the buyer picked a newer
  photo reading over their typed value.
- With a `session_id` (the apps, which show one set) that set's own values
  stand and the vault fills only its gaps.
- Only the buyer's own vault is read: never another account's, and never a
  client's in a designer's book.
- A measure a photo reads less well goes to the tailor with a mark
  (`lessCertain` in `api/common/internal/service/photo_measures.go`, women and
  men apart), and never in place of a value the buyer typed. It leaves the list
  only when its formula has passed the pass marks.
  An order placed before the mark existed is marked when it is shown
  (`markPlaced`); its numbers stay as placed. An order from before each value
  named its source is marked whole, typed or not: it could hold photo readings.
- A value in a typed set saved before 8 January 2027 that only repeats an
  earlier photo reading of the same vault counts as that photo reading: the
  website's typed form used to open filled in with them.
- The copy also names the measures of the buyer's list it goes without
  (`missing`), and the order's details show them as not measured yet. An order
  placed before this was recorded says nothing about it.
- Designer sees values only from `requested` on, only for this order
  (order-lifecycle.md §2 matrix).
- Withdrawing (`cancelled`) or `declined` requests: the snapshot's
  measurements are erased 30 days after the request closes (the daily
  retention sweep, `repository.PruneWithdrawnSnapshots`); the method and
  date stay.

## 3. Quote & payment (customer side)

```mermaid
sequenceDiagram
    actor C as Customer
    participant A as App
    participant API as api/common
    participant P as Paystack

    Note over C,API: designer quoted (push received)
    C->>A: open order, review quote (price + due date)
    alt accept
        C->>A: Pay
        A->>API: POST /requests/{id}/pay (Idempotency-Key)
        API->>P: initialize transaction (platform account)
        P-->>A: checkout (inline/redirect)
        C->>P: complete payment
        A->>API: POST /requests/{id}/verify-payment (reference)
        API->>P: GET /transaction/verify/{reference}
        P-->>API: transaction status, amount, currency and reference
        API->>API: publish verified charge through shared payment decision
        P->>API: optional signed charge.success webhook
        API->>API: PAYMENT held once · REQUEST→paid · notify both
    else reject / ignore 7d
        A->>API: decline quote → cancelled (or expiry job cancels)
    end
```

`POST /api/v1/requests/{id}/verify-payment` requires the customer's session
JWT and a JSON body `{ "reference": "apr_…" }`. The API checks ownership,
the pending order and its current checkout reference before contacting
Paystack. A `200` response is `{ "status": "pending" }` while Paystack has
not confirmed success, or `{ "status": "verification_started" }` when the
verified transaction has been handed to the shared settlement path. Errors
use the standard envelope: `401 unauthenticated`, `422 validation_failed`,
`404 not_found` (including another customer's order), `409 payment_not_pending` or
`409 payment_reference_mismatch`, `429 rate_limited`, and `502
provider_unavailable`.

| Code | Cause | UX |
| --- | --- | --- |
| `409 payment_not_pending` | Order is settled, no longer quoted, or has no matching pending checkout | Refresh the order |
| `409 payment_reference_mismatch` | Paystack's verified reference differs from the requested reference | Keep the order pending and alert support |
| `502 provider_unavailable` | Paystack could not be reached or returned an invalid response | Keep the order pending; allow retry |

Edge cases:

| Case | Behaviour |
| --- | --- |
| Payment window races quote expiry | expiry job skips orders with a pending payment intent (grace 1h) |
| Webhook lost | checkout return verification or the bounded `payments` sweep verifies pending intents against Paystack; settlement does not depend on a webhook |
| Late or duplicate webhook | verified and webhook events use the Paystack transaction id for the same outcome; database outcome uniqueness and the pending payment transition prevent duplicate settlement |
| Superseded checkout succeeds | verification retains the original attempt amount, but the active checkout reference is compared before settlement; stale charges remain visible to reconciliation for manual resolution |
| Charge succeeds, webhook signature invalid | log + alert ops; order stays `quoted`; reconciliation sweep resolves; NEVER trust unverified webhooks |
| Partial/failed payment | Paystack handles retry UX; order remains `quoted` |
| Customer pays after designer deactivated mid-window | charge refunded automatically, order → `cancelled`, apology copy |

## 4. Delivery confirmation & dispute (customer side)

- `shipped` push → order shows "Confirm delivery" + "Something wrong?".
- Confirm: type nothing, single tap + confirm dialog → `delivered`, payout
  releases, review prompt **[Later]**.
- Auto-confirm T+14d after `shipped`, reminders at T+7 and T+12 (order-lifecycle.md §1/§4 — the single schedule of record).
- Dispute: reason picker (not received / not as described / size wrong /
  other + text) → freezes payout, opens support thread; size-wrong disputes
  attach the snapshot for arbitration (the immutability pays off here).

## 5. Instrumentation

`request_started`, `request_submitted`, `request_paid`, `request_disputed{reason}`,
`request_delivered` — counters; amounts never in events.

## 6. Acceptance checklist

- [x] Stepper survives: post deletion mid-flow, vault edits mid-flow, app kill (draft restored): [#389](https://github.com/cuesoftinc/apparule/issues/389) Tests: `mobile/flutter/test/src/features/orders/presentation/request_stepper_screen_test.dart:359` (app kill, a deleted session, a look that is gone) and `data/request_draft_store_test.dart`. Server: [`TestARequestAfterTheMeasurementsOrThePostChangedMidFlow`](../../api/common/internal/service/request_midflow_integration_test.go) (a deleted session is `snapshot_invalid`, a deleted post is `not_found`, nothing is created).
- [x] Exactly-one request under retry; exactly-one charge under double-tap. Request: [`TestCommissionMoneyFlow`](../../api/common/internal/service/service_integration_test.go) (`duplicate_request`); charge: [`TestPaymentVerificationSweepAndConcurrentSettlement`](../../api/common/internal/service/payment_verification_integration_test.go) and [`TestLateDuplicateWebhookIsAcknowledgedWithoutAnotherOutcome`](../../api/common/internal/service/payment_verification_integration_test.go)
- [x] Webhook signature verification + reconciliation sweep proven by test: [`TestCommissionMoneyFlow`](../../api/common/internal/service/service_integration_test.go) (a bad signature is refused) and [`TestPaymentVerificationSweepAndConcurrentSettlement`](../../api/common/internal/service/payment_verification_integration_test.go)
- [x] Snapshot invisible to designer pre-request, purged post-terminal: [`TestCommissionMoneyFlow`](../../api/common/internal/service/service_integration_test.go) (a stranger reads `not_found`); the purge after a terminal state: [`TestAWithdrawnOrdersMeasurementsLeaveThirtyDaysAfterItCloses`](../../api/common/internal/service/snapshot_purge_integration_test.go)
- [x] Auto-confirm + reminders fire on schedule; disputes freeze payout. Auto-release: [`TestAShippedOrderReleasesItselfAfterTheWindow`](../../api/common/internal/service/orders_release_integration_test.go); dispute freeze: [`TestADisputeFreezesTheHeldPaymentAndStopsTheAutoRelease`](../../api/common/internal/service/orders_release_integration_test.go); due-date reminders: [#317](https://github.com/cuesoftinc/apparule/issues/317) Due-date reminders: [`TestAnOrderPastItsDueDateRemindsTheDesignerOnceAtEachClock`](../../api/common/internal/service/orders_clocks_integration_test.go); shopper arrival reminders at 7 and 12 days: [`TestAShippedOrderRemindsTheShopperAtSevenAndTwelveDays`](../../api/common/internal/service/orders_schedule_integration_test.go).
