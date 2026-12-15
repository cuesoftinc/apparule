# Flow: Designer Side (onboarding, quoting, fulfilment)

> The designer's half of the commerce loop — request.md is explicitly the
> customer side. State machine + permissions: [order-lifecycle.md](../order-lifecycle.md).
> Preconditions vary per section.

## 1. Becoming a designer (F3-1 / F4-2)

Designers are 18 and over (owner ruling of 14 Dec), the rule Live and Ads
already hold. `POST /designer-profile` and every payout account route
(`POST /designer/payout-account`, `/connect`, `/connect/dashboard`) read the
account's own `age_band` and refuse anything but `18_plus` (a missing band is a
minor, D72) with `403 forbidden`, `details.reason: age_band`. An account of 13
to 17 keeps its customer, model and creator roles; Become a Designer and Payout
Account on the phone and the web say why, with no form and no button. The seeds
never make a seeded minor a designer.

```mermaid
flowchart TD
    U["User taps 'Become a designer'"] --> UN{username claimed?}
    CLAIM["claim username, PATCH /me, 409 name_taken retry"]
    UN -->|no| CLAIM
    UN -->|yes| PROF[create profile: display name, bio]
    CLAIM --> PROF
    PROF --> POSTOK[can publish posts]
    POSTOK --> KYC[attach payout account, Paystack bank resolution BVN]
    KYC -->|verified| ACCEPT[posts can accept requests]
    KYC -->|failed| RETRY[error surface + retry; support link after 3 fails]
```

- Posting is allowed pre-KYC; **accepting requests is not** (A-2 gate:
  `post_unavailable` served to customers of non-KYC designers). This lets
  designers build a portfolio before banking details.
- KYC lapse (provider invalidates account): posts stop accepting requests
  (same `post_unavailable`), open orders continue, payouts queue until
  re-verification; designer sees a persistent banner. A payout the provider
  refuses because it no longer accepts the account (commerce reason
  `account_invalid`) sets `kyc_state` to `lapsed` once and sends the designer a
  `payout` notice; delivered orders are not paid or retried while the state is
  `lapsed` or `pending`, and verifying the account again sends them all.

## 2. Quoting

| Rule | Value |
| --- | --- |
| Quote window | 7 days from the first quote, expiry cancels (A-7); T-2d reminder to designer |
| Quote contents | `quote_cents` (NGN v1) + `due_at` (≥ today + 1) |
| Requote | allowed while `quoted` (replaces quote, resets the customer's view, does NOT reset expiry) |
| Decline | reason required (enum + text); snapshot purged on the 30-day terminal schedule |
| Concurrent requests | no cap on designer side; the pipeline view (§4) is the workload UI |

## 3. Fulfilment obligations (the escrow clock)

From order-lifecycle.md §1, designer-relevant deadlines:

| State | Deadline | Consequence |
| --- | --- | --- |
| `paid`, not started | **T+14d** | system auto-refund + `refunded`; strike recorded |
| past `due_at`, not shipped | due_at, due_at+7 reminders | customer gets one-click refund-dispute at due_at+14 |
| `shipped` | —   | auto-confirm pays out at T+14 if customer silent |

Strikes **[Decided]**: 3 auto-refund strikes in 90 days pauses the profile
(posts stop accepting requests) pending support review — protects customers
from serial ghosting without permanent bans.

## 4. Designer workspace (pages.md B3 "As designer" tab)

- Pipeline list grouped by state with deadline chips (quote expiry, due dates,
  auto-refund countdowns — the escrow clock made visible).
- Order detail: snapshot values (this order only), thread, status actions
  (`in_progress`, `shipped` + optional tracking), decline/quote forms.
- Earnings (pages.md B6): balance = released payouts; pending = held escrow on
  own orders; payout history with provider refs; fee line (10%) itemized per
  order.

## 5. Instrumentation & acceptance

Events: `request_quoted`, `request_declined{reason}`, `payout_released`, **must be added to the master event registry before
implementation** (registry-first rule).

- [x] Non-KYC designer's posts serve `post_unavailable` to request attempts: [`TestCommissionMoneyFlow`](../../api/common/internal/service/service_integration_test.go)
- [x] Quote expiry + requote semantics proven by fixture tests. Requote while quoted: [`TestCommissionMoneyFlow`](../../api/common/internal/service/service_integration_test.go) (a started checkout keeps its quote) and [`TestChangingTheParcelOrTheDeclaredValueQuotesAgain`](../../api/common/internal/service/shipping_integration_test.go); expiry: [#317](https://github.com/cuesoftinc/apparule/issues/317) Expiry: `TestAQuoteExpiresAfterSevenDaysAndARequoteDoesNotRestartTheClock` (a requote no longer restarts the window).
- [x] Auto-refund at T+14 fires with strike recording; 3-strike pause works: [#317](https://github.com/cuesoftinc/apparule/issues/317) Strikes: `TestThreeEscrowTimeoutRefundsPauseTheDesignerUntilStaffClearIt`, `TestStrikesOlderThan90DaysDoNotCount`.
- [x] Snapshot visible only within the order; purged post-terminal: [`TestCommissionMoneyFlow`](../../api/common/internal/service/service_integration_test.go) (party only); the purge after a terminal state: [`TestAWithdrawnOrdersMeasurementsLeaveThirtyDaysAfterItCloses`](../../api/common/internal/service/snapshot_purge_integration_test.go)
- [x] Earnings math ties to the money invariant (engineering §4): [`TestCommissionMoneyFlow`](../../api/common/internal/service/service_integration_test.go) (escrow empty once the payout is released) and [`TestEarningsTotalsAreInTheNewestPaymentsCurrency`](../../api/common/internal/service/orders_stripe_integration_test.go)

## 6. Post to 3D and sketch to 3D (R4, R10) **[Built 2026-12-09]**

- Every photo post a designer publishes is converted to a 3D garment on its own: the post's row is `queued`, the tryon worker answers, and when the garment is `ready` Try On turns on for shoppers (`try_on_ready`), with no review step. A designer may still describe fabrics and colours (`PUT /posts/{id}/try-on`); Try On works without them.
- A designer can sketch on the app or upload a sketch (`POST /media/tickets` `kind: sketch`, then `POST /designer/garment-sketches`), follow it in `GET /designer/garment-sketches` (`queued`, `ready` or `failed` with a reason), and attach a ready one to a post of theirs (`POST /posts/{id}/garment-3d`), which replaces the garment made from the post's pictures.
- A failed conversion leaves the post without Try On; nothing else about the post changes.
