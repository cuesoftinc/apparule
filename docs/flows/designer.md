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
- Earnings (pages.md B6): balance = payouts Paystack has accepted (they are
  automatic and land the next working day; the row reads "Sent, arrives next
  working day" until Paystack confirms); pending = held escrow on own orders
  plus a payout held for an OTP, which is not sent (shown as Processing); payout
  history with provider refs; fee line (10%) itemized per order. A transfer
  still pending after 72 hours, or waiting for an OTP, is flagged for staff. A
  transfer that died at Paystack (failed, reversed, abandoned) fails the payout:
  it leaves the balance and the row reads "Payout failed".

## 5. Instrumentation & acceptance

Events: `request_quoted`, `request_declined{reason}`, `payout_released`, **must be added to the master event registry before
implementation** (registry-first rule).

- [x] Non-KYC designer's posts serve `post_unavailable` to request attempts: [`TestCommissionMoneyFlow`](../../api/common/internal/service/service_integration_test.go)
- [x] Quote expiry + requote semantics proven by fixture tests. Requote while quoted: [`TestCommissionMoneyFlow`](../../api/common/internal/service/service_integration_test.go) (a started checkout keeps its quote) and [`TestChangingTheParcelOrTheDeclaredValueQuotesAgain`](../../api/common/internal/service/shipping_integration_test.go); expiry: [#317](https://github.com/cuesoftinc/apparule/issues/317) Expiry: `TestAQuoteExpiresAfterSevenDaysAndARequoteDoesNotRestartTheClock` (a requote no longer restarts the window). Reminder once at 5 days, cancelled at 7, both sides told: [`TestAQuoteIsRemindedOnceAtFiveDaysAndExpiresAtSeven`](../../api/common/internal/service/orders_schedule_integration_test.go).
- [x] Auto-refund at T+14 fires with strike recording; 3-strike pause works: [#317](https://github.com/cuesoftinc/apparule/issues/317) Refund at 14 days with one strike: [`TestAnEscrowTimeoutRefundsAtFourteenDaysAndRecordsOneStrike`](../../api/common/internal/service/orders_schedule_integration_test.go). Strikes: `TestThreeEscrowTimeoutRefundsPauseTheDesignerUntilStaffClearIt`, `TestStrikesOlderThan90DaysDoNotCount`.
- [x] Snapshot visible only within the order; purged post-terminal: [`TestCommissionMoneyFlow`](../../api/common/internal/service/service_integration_test.go) (party only); the purge after a terminal state: [`TestAWithdrawnOrdersMeasurementsLeaveThirtyDaysAfterItCloses`](../../api/common/internal/service/snapshot_purge_integration_test.go)
- [x] Earnings math ties to the money invariant (engineering §4): [`TestCommissionMoneyFlow`](../../api/common/internal/service/service_integration_test.go) (escrow empty once the payout is released) and [`TestEarningsTotalsAreInTheNewestPaymentsCurrency`](../../api/common/internal/service/orders_stripe_integration_test.go)

## 6. Post to 3D and sketch to 3D (R4, R10) **[Built 2026-12-09]**

- Every photo post a designer publishes is converted to a 3D garment on its own: the post's row is `queued`, the tryon worker answers, and when the garment is `ready` Try On turns on for shoppers (`try_on_ready`), with no review step. A designer may still describe fabrics and colours (`PUT /posts/{id}/try-on`); Try On works without them.
- A designer can sketch on the app or upload a sketch (`POST /media/tickets` `kind: sketch`, then `POST /designer/garment-sketches`), follow it in `GET /designer/garment-sketches` (`queued`, `ready` or `failed` with a reason), and attach a ready one to a post of theirs (`POST /posts/{id}/garment-3d`), which replaces the garment made from the post's pictures.
- A failed conversion leaves the post without Try On; nothing else about the post changes.

## 7. Consent by link for shop customers (#404, #406) **[Built 2026-12-15, owner ruling: consent by link]**

A shop customer (a client-book entry with no Apparule account) agrees, or declines, from a link, without signing in. It reuses the parent approval link's design (trust-safety.md, Parent consent) and the client copy link's sender and limits (pages.md B11), not a new mechanism.

**Flow.** The designer opens the client's page and chooses Ask for Consent. The dialog shows the contact the link goes to and the list of measures the customer will see (the client's saved ones, else the template's standard set; the designer does not edit it). The list is the scope the page shows and records, not a filter on later captures. The API stores a `client_consent` request, sends the contact an email or a text (the entry's contact decides which, as for copies) and answers `{channel, sent_to (masked), expires_at}`. The customer opens `/client-consent#<token>` with no account and sees: who is asking (the designer's brand name and username), what for (three purposes: keep the measurements the designer takes for them in the designer's client book; use them to make and fit their garments; send them a copy), which measures, and what happens on a No or a later withdrawal. They first say their age: 18 or over answers for themselves; 13 to 17 means a parent or guardian answers (the page asks the parent to confirm they are the customer's parent or guardian and to read it); under 13 can only decline, because nothing is kept for anyone under 13. Then they choose Agree or Decline. The page then shows the answer, and a customer who agreed sees Withdraw My Consent on the same link at any time.

**Token.** The request id and its expiry, signed with the server secret for the purpose `client-consent` (a token signed for a parent link, a copy or anything else never opens it). No token is stored. It rides in the URL fragment (`/client-consent#<token>`), which a browser never sends, and the page posts it in a body; no route carries it in a path, and it is never logged. A wrong, forged or unsent link is `404`, one answer for all three.

**Expiry and decide-once.** A link that is not yet answered lives 7 days. Answering is once: a second Agree, Decline or a replay of either on the same link is `409 consent_already_decided`, and an expired link is `410 consent_link_expired`. An answered link has no expiry for the one thing it can still do, Withdraw (as the parent link can withdraw an approval at any time). A newer link replaces an open older one only once its message is accepted; a failed send kills nothing.

**What the record holds.** On an answer: the time (`decided_at`), the version of the text the customer saw (`text_version`, `1` today; the API refuses an answer made on another version, and the version is bumped whenever the purposes or their wording change), the age band and who answered (`self` or `parent`), the subject (the client entry id and the designer's account id, in the request row), the measure list the page showed, the channel, and the contact only as a keyed hash. Each answer writes one audit line (step `client_consent`, the request id and the decision, never the contact or the token).

**What the designer sees** (on the client's page, and as a chip in the book): None (never asked), Pending (asked, link open), Consented (with the date), Declined, Withdrawn (revoked by the customer) and Expired (the link ran out unanswered). Asking again is allowed from every state except Consented, once the 2-minute gap passes; 20 links a day per designer and 3 a day to one address from every designer (past it, one generic `409 consent_unavailable`, the same wording whichever limit); after a Decline or a Withdraw the same client cannot be asked again for 7 days (`409 consent_cooling_off`). The designer can cancel a link that has no answer (the entry then reads None).

**What the consent gates.** Once a client has been asked, the latest answer decides: measuring the client (tape values or photos, which is the capture ticket) and Send Their Copy are refused with `409 client_consent_required` (details `state`) unless the state is Consented. A Consented client needs no "client agreed" tick on a copy. A client who was never asked, and one whose link the designer cancelled, work as before (the designer confirms), so no existing entry stops working. An entry linked to an Apparule account is under its share, not this.

**Changing the contact.** A link belongs to the contact it was sent to. When the designer changes the entry's contact, unanswered links are cancelled and an agreement given to the old contact is superseded: it stays in the record but no longer counts, so the entry reads Expired, measuring and Send Their Copy are refused, and the designer sends a new link to the new contact (the client's consent then comes from that contact; asking is not blocked by the old agreement). The old link keeps one power: Withdraw, which always works on an agreement still standing, whatever the contact is now, so a designer cannot switch revocation off by editing the contact. Opened after a contact change, the page shows no name of the client or the designer, only the agreement and Withdraw, and it takes no other answer (`404`). **Replaced agreements.** When a new agreement is given, every earlier one for the entry is marked superseded (`superseded_at`) and kept for history. A withdrawal from the link of a superseded agreement deletes nothing: it is recorded on that row, and the page says the agreement was already replaced (state `replaced`). Only a withdrawal of the standing agreement erases what is held. **Re-creating an entry.** The gate also reads the contact: an entry nobody asked yet whose contact (as a recipient hash, within the workspace) was already asked for a deleted entry or another one inherits that answer, so a decline or withdrawal is not undone by deleting and re-creating the client; an earlier agreement reads Expired, so the new entry needs its own. The client's consent status carries it (`inherited: true`, state `declined`, `withdrawn`, `pending` or `needs_agreement`, and `ask_again_after` while the cooling-off runs), so the book and the client's page read the same as the gate: the Ask button is shown only when asking is allowed now. **Deleting the entry** keeps the consent record (its `customer_id` becomes null, and its links open nothing); the send gap and the one-week cooling-off also read the recipient hash within the designer or the workspace (every member, and a re-created entry), and the daily count reads the designer, so deleting and re-creating a client resets none of them. **Writes under the lock.** A measurement write (tape values, the capture ticket, saving a capture) takes the client's consent lock and reads the answer inside the same transaction, and a capture result that arrives after the answer is gone is dropped with its photos.

**Conflict on a replaced agreement.** A withdrawal from the link of an agreement that a later one replaced depends on who replaced it. If every later agreement went to the same recipient hash, the same person agreed again: only the old row is revoked and nothing is erased (page state `replaced`). If a later agreement went to a different recipient, the designer changed the contact and the new contact agreed. The withdrawal then deletes what the withdrawn agreement covered: the sessions (with their measurements and corrections; a correction added later to an older session goes with that session) recorded from the start of the unbroken run of agreements to the withdrawer's recipient (the earliest agreement to that recipient with no agreement to another recipient between it and this one) up to the conflicting agreement's answer; every copy link whose measurements were taken in that window (matched on `measured_at`, not on when the copy went out); and every copy link sent to the withdrawer's recipient. The current agreement is not revoked and not erased: it is **suspended** (`suspended_at`) and a staff report is filed (the designer's account as subject, reason `other`, detail beginning "Consent conflict:" and naming the agreement) so a person reviews the possible steering. While suspended it counts as no consent: the designer's writes are refused, the client's sessions are not shown to the designer, asking again is refused (`409 consent_under_review`), and the data and copy links are kept. Staff settle it with `POST /moderation/consents/{id}/uphold` (it counts again) or `POST /moderation/consents/{id}/void` (it is withdrawn and what it covers is erased: every session recorded from its answer, and the copies of that data or sent to its recipient); each closes the report and logs the staff account. The page tells the person their data from that period was removed (state `withdrawn`).

**State table.** Rows are the state of one agreement (one link; staff uphold restores a Suspended one to Granted, void turns it into Withdrawn with its data erased); columns are what can happen to it. "Refused" is `409 client_consent_required` for the designer's writes (tape values, capture ticket and photos, saving, retake, corrections, exports and Send Their Copy; reading the record and deleting it stay open), `404` for a link whose contact is stale or whose entry is gone, `410 consent_link_expired` for a link that can no longer be answered, and `409 consent_already_decided` or `409 consent_not_granted` as named.

| State | Open the link | Agree | Decline | Withdraw | Designer writes | Contact change | Client entry deleted |
|---|---|---|---|---|---|---|---|
| Pending (sent, unanswered, in time) | Page with details; marks opened | Granted; earlier agreements of the entry superseded | Declined; held data erased | `409 consent_not_granted` | Refused | The ask is cancelled; the link then shows nothing and answers `404`; the entry reads never asked | Row kept with no entry; link `404` |
| Granted (standing, contact current) | Agreed page with Withdraw | `409 consent_already_decided` | `409 consent_already_decided` | Revoked; every session, photo, export, training copy and copy link erased; designer told | Allowed | Superseded for the designer (reads Expired, writes refused until the new contact agrees); the old link shows no details, still withdraws (erasing everything) and takes no other answer | Row kept with no entry; link `404` (the entry's data went with it) |
| Granted, contact since changed | No client or designer details; Withdraw only | `404` | `404` | As Granted | Refused | A further change again needs the contact's own agreement | As Granted |
| Declined | Declined page | `409 consent_already_decided` | `409 consent_already_decided` | `409 consent_not_granted` | Refused (nothing is held) | No change (a stale link shows nothing, `404` to answers) | Row kept; the cooling-off and gap still count by recipient hash and workspace |
| Withdrawn | Withdrawn page | `409 consent_already_decided` | `409 consent_already_decided` | `409 consent_not_granted` | Refused (nothing is held) | No change | As Declined |
| Suspended (a standing agreement held for staff review) | The person sees their agreement and Withdraw | `409 consent_already_decided` | `409 consent_already_decided` | Revoked; every session, photo, export, training copy and copy link erased; designer told | Refused, and the designer is shown none of what is held (reads of the client's sessions answer `409`); asking again `409 consent_under_review` | A further change supersedes it as for Granted | Row kept; link `404`; staff uphold or void answer `404` |
| Replaced (a later agreement superseded it) | No client or designer details; says it was replaced and offers Withdraw (`withdrawn_at` set once it was used, then the page confirms) | `410` | `410` | Same recipient later: revoke this row only; another recipient later: erase what this agreement covered (the run's start up to the later answer, with the copies by `measured_at` and by recipient), suspend the current agreement, file a staff report, tell the person | Not the entry's state (the later agreement decides) | Not applicable | Row kept; link `404` |
| Expired (ran out unanswered) | Expired page | `410` | `410` | `409 consent_not_granted` | Refused until the designer cancels the ask or a new one is agreed | The ask is cancelled, so the entry reads never asked | Row kept; link `404` |

Everything above holds across requests because each write takes the entry's consent lock and reads the answer in its own transaction (`holdClientConsent`, `holdClientSession`); `TestEveryClientDataRouteIsListed` fails the build for any route under `/designer/clients/{id}` or `/sessions/{id}` that is in neither the gated nor the open list, and `TestClientDataRoutesAreGatedByConsent` calls every gated route while the answer is pending and expired.

**Decline or withdraw: the data.** Both stop use at once and delete: every measurement session saved for that client, its photos and exports, its training copies, and every copy link already sent (the links read expired and the values they held are dropped). The entry itself (name, contact, notes) stays so the designer sees the answer; the designer can delete it. Nothing was kept on a Decline except the consent record.

**Notifications.** The customer gets the one message with the link, by the existing senders (email in the Apparule layout, or the text), in the designer's language; no other message goes to them. The designer gets an activity row (kind `client_consent`, opening the client's page) for an answer and a withdrawal, and the status is on the client's page and book. Rate limits are as above; the public endpoints take only a signed token, and a token that fails its signature costs one HMAC and no database read.

**Routes.** `POST/DELETE /designer/clients/{id}/consent` (designer, session), `POST /client-consent/open` and `POST /client-consent/decision` `{token, decision: agree | decline | withdraw, text_version, age_band, answered_by}` (no session; held 13 to 17 accounts may call them, like the copy link). Web: `/client-consent`, and the Consent panel on the client's page and a chip in the book. App: the same panel, sheet and chip on the client screen and book. Five languages everywhere; every control has the pointer, hover, pressed and focus-ring states of the design system.
