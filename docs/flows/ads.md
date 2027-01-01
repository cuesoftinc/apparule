# Flow: Ads (promoted posts and story ads)

> Ruling C38, with C37 (money in any currency) and defaults D75 to D80. A
> designer or brand sets a budget, an audience and dates; the ad is labelled
> **Sponsored**, capped in frequency, shown in the feed and the story tray, and
> run from an ads manager. **[Built 2026-12-05 in `api/common`]**: the tables
> (migrations 0050 to 0053), the 21 routes, the review, the charge, the spend
> hand-off and the serving seam exist; commerce's side of `ads.spend_batch`,
> `ads.refund_requested` and the ad charge is its own build, and Stripe waits
> for L22 and the owner's keys. Screens: [pages.md](../pages.md) D-5. Tables:
> [data-model.md](../data-model.md) §7.6. Endpoints: [api.md](../api.md) §2.10.
> Preconditions: a signed-in designer profile (a brand is a designer profile,
> D65; designers are 18 and over, so `POST /designer-profile` refuses an
> account under 18 with the same `age_band` reason), 18 and over, with an email on the account for receipts.

## 1. What is sold, and to whom it is shown

| Item | Rule |
| --- | --- |
| Promoted post | An existing post or Reel of the advertiser, shown again in the feed with the **Sponsored** label. Likes, comments, saves and "Request this look" work as on the post; after the campaign it stays an ordinary post |
| Story ad | A photo or a video of at most 15 seconds, a headline of at most 40 characters and one call to action (`view_look`, `request_look`, `view_profile`), shown as a story group of one in the tray's viewer |
| Placements | `feed`, `story`, one or both; a campaign has one creative in the first release |
| Objective | Reach only. Clicks (the call to action) are reported and never charged |
| Who sees it | Signed-in accounts aged 18 and over who match the audience (§3); an account of 13 to 17, or one with no age band, is never served an ad (D72); the advertiser never sees or is counted for their own ad |
| Not sold | Third-party ads, ad networks, uploaded customer lists, pixels, anything outside fashion (the C25 gate refuses it) |

## 2. Pricing: fixed price per 1,000, not an auction (D75)

**Auction or fixed price: fixed price.** The advertiser pays a fixed price per 1,000 impressions (CPM) taken from a rate card; nobody bids.
A thin marketplace with a handful of advertisers per slot cannot make an auction clear fairly, and a fixed price is explainable to a designer
setting a first budget. The rate-card price is frozen on the campaign at approval (`cpm_minor`), so a later card change never changes a running campaign.
An auction is revisited when a placement shows 20 or more concurrent campaigns in one region for 14 days (D75).

| Seed rate card (per 1,000, config) | NGN | USD | GBP | EUR |
| --- | --- | --- | --- | --- |
| Feed | 2,500 | 2.00 | 1.60 | 1.90 |
| Story | 3,000 | 2.40 | 1.90 | 2.30 |
| Minimum budget, feed only (5,000 impressions) | 12,500 | 10.00 | 8.00 | 9.50 |
| Minimum budget, story, or feed and story (the dearer placement) | 15,000 | 12.00 | 9.50 | 11.50 |

- Any other currency (C37) is derived from the daily exchange rate and rounded up to the currency's smallest unit; the rate card stores a row per currency with `region_tier: all` (the column is there for a later regional price).
- A campaign runs 1 to 30 days; `starts_at` is at least one hour after submit. `daily_cap_minor` is optional and never above the budget.
- Delivery paces evenly to the end date: each hour's target is the remaining budget over the remaining hours, delivery stops for the day at `daily_cap_minor`, and when two campaigns are eligible for one slot the one furthest behind its schedule wins (no bid decides it).
- Estimates (`POST /ads/estimate`) are `budget / price × 1,000` impressions with a 25% band, and reach is impressions over the audience's expected frequency (2), bounded by the audience size; an audience under 1,000 people is shown as "Under 1,000" (D78).

## 3. Targeting inputs the product already holds (D78)

| Input | Source | Notes |
| --- | --- | --- |
| Region | `ACCOUNT.profile_location` (country, state, city) | an account with no location matches only country-wide and `everyone` campaigns; the advertiser picks one or more regions |
| Interests | style tags of posts the viewer liked or saved, and designers they follow, in the last 30 days | the same affinity the feed already computes |
| Followers | the advertiser's `FOLLOW` rows | audience `followers` |
| Age | fixed: 18 and over | not selectable |

Audience kinds: `everyone` (18 and over, optionally within regions), `followers`, `interests` (style tags, optionally within regions).
**Never used:** measurements or anything in the vault, orders and requests, uploaded lists, third-party data, anything inferred from a photograph.
Targeting is stored as the rule, never as a list of people.

## 4. Creative and review (D79)

```mermaid
stateDiagram-v2
    [*] --> draft
    draft --> in_review: submit
    in_review --> approved: gate + text policy pass
    in_review --> rejected: refused, with one reason
    in_review --> in_review: unsure, a staff decision (24 h)
    rejected --> draft: edit
    approved --> scheduled: paid, before starts_at
    approved --> active: paid, at or after starts_at
    scheduled --> active: starts_at
    active --> paused: advertiser, or an edit awaiting review, or a provider dispute
    paused --> active: resume, or the edit approved
    active --> budget_used: spend reaches the budget
    active --> ended: ends_at, or the advertiser ends it
    paused --> ended: end
    budget_used --> ended
    draft --> cancelled: delete
    approved --> cancelled: cancel, nothing paid
    ended --> [*]
    cancelled --> [*]
```

1. The creative's media passes the same gate as any upload (C25: fashion and safety; a story ad's video is judged on sampled frames); the headline, the promoted post's caption and any text on the creative pass the text policy in `api/moderation`.
2. The text policy refuses: a guaranteed or perfect-fit claim (measurements are estimates, prd.md §6), a price or discount that is not on the linked look, a prohibited product, and anything unsafe. An unsure case goes to the staff queue (subject `ad`), 24 hours to a decision; a clear case is decided in about 5 minutes.
3. A rejection carries one reason: `not_fashion`, `unsafe`, `misleading`, `prohibited_product`, `text_policy`, `low_quality`, in plain words on the Review Result screen. The advertiser edits and resubmits.
4. An edit to the creative or audience of a live campaign pauses it until it is approved again; a budget increase or a later end date does not.
5. Deleting the promoted post ends the campaign and refunds the remainder.

## 5. Billing and money (C37, D76)

1. The advertiser submits; once `approved` they **pay the whole budget, plus VAT, up front** (`POST /ads/campaigns/{id}/pay`), so nobody is charged for a creative that is rejected and the platform carries no credit risk.
2. `commerce` routes the charge by currency: **Paystack** for the currencies it supports (`PAYSTACK_CURRENCIES`), **Stripe** for the rest. Stripe is hosted Checkout: the engine makes the session (`STRIPE_SECRET_KEY`), the app opens its page, a signed `checkout.session.completed` webhook (`STRIPE_WEBHOOK_SECRET`) or the app's verify call settles it, and a currency whose provider has no key answers `502 provider_unavailable`. The owner's `sk_test_` key works unchanged; with no key the local stack runs `make up-stripe-emulator`, an emulator of the same three Stripe calls (`STRIPE_API_BASE`). The checkout object carries the total (budget plus VAT), the VAT line and the provider's page address.
3. A paid budget sits in the ledger as `ad_escrow`. Each minute the flush writes `AD_ROLLUP` rows and sends `ads.spend_batch`; `commerce` moves `impressions × cpm_minor / 1000` from `ad_escrow` to `ad_revenue` (rounded down to the minor unit, so rounding never over-bills) and publishes `ads.campaign_state` (`active` or `budget_used`). Every outcome sums to zero, and the hourly reconciliation covers ad charges and refunds (system-design.md §6.4).
4. Spend is recognised only from flushed rollups: a Redis loss under-bills (D80).
5. When a campaign ends, is cancelled after payment, or its post is deleted, `commerce` refunds the unspent remainder and its share of the VAT to the original method within **1 business day**. Paystack's processing fee, which the advertiser paid on top at checkout, isn't refunded ([order-lifecycle.md, section 3](../order-lifecycle.md)). A budget increase is a second charge on the same campaign.
6. A provider dispute or chargeback pauses the campaign and goes to staff.
7. Receipts (`GET /ads/receipts`) show the budget, the VAT as its own line with its reason, the total, currency, provider reference, campaign and dates, numbered `APR-AD-<yyyymm>-<sequence>`. VAT is added on top of the budget (C67): 7.5% for an advertiser whose profile country is Nigeria (or unset), 0% zero-rated export for any other, the rate and reason frozen on the campaign when it is made; the owner confirms the treatment with the accountant. The provider takes budget plus VAT; the budget goes to `ad_escrow` and the VAT to `vat_payable`; a refund of the unspent budget returns its share of the VAT. What an App Store purchase paid for (R109) is never refunded as money: its unspent budget comes back as promotion credit on the account (R112), spent first on the next campaign in the same currency on any platform; credit Apple takes back after it was spent comes off the campaigns it paid for and any rest is a debt that blocks new purchases until returning credit pays it; see api.md, Promotion credit. Budgets cannot be paid from designer earnings in the first release; they are paid through the provider only.
8. The advertiser sees every amount in the campaign's currency; the report shows no converted figure (money is exact, C37 converts prices for buyers, not ad invoices).

## 6. Serving (D77)

| Rule | Value |
| --- | --- |
| Feed slots | one sponsored card for every 5 organic cards, never among the first 3 |
| Story slots | one story ad for every 5 story groups in the viewer |
| Frequency cap | one campaign at most 3 times a day in the feed and 2 in stories per viewer; the advertiser may lower it (1 to 3, 1 to 2), never raise it |
| Hidden | a campaign the viewer hid never returns to that account (`AD_HIDE`) |
| Never served | to accounts of 13 to 17 or with no age band; to the advertiser; to an account blocked by the advertiser or blocking them; when the campaign state is not `active`, the budget is used, or `ends_at` has passed |
| Fails closed | an unknown campaign state, a Redis that cannot count, or a missing `serve_id` store means no ad is served |
| Label | every sponsored item shows the **Sponsored** chip from the first frame to the last: bottom-left on a photo or video card (D42, never over a head or face), beside the advertiser's name in a story ad's header; it cannot be hidden or dismissed |
| Menu | on the card's ⋯: **Why am I seeing this**, **Hide this ad**, **Report ad** |
| Why | plain reasons: the advertiser's name, "You follow this designer", "You like looks tagged {tag}", "You're in {region}", or "Shown to everyone 18 and over" |

An impression counts when a card is at least 50% visible for 1 second (a story ad: shown for 1 second); the app reports it with the single-use
`serve_id` the server issued with the card (`POST /ads/events`), and a forged, repeated or expired id counts once or not at all. A click is the call to
action tapped, once per `serve_id`. Impressions by the advertiser and by flagged accounts are not counted or billed.

## 7. Errors and states the clients handle

| Code | When | UX |
| --- | --- | --- |
| `403 forbidden` (`designer_required`) | no designer profile, or under 18 | the Ads Manager no-access state with "Become a designer" |
| `422 budget_too_low` (`min_budget_minor`) | below the minimum | inline, with the minimum in the campaign's currency |
| `422 currency_unsupported` | a currency with no rate and no provider | Select shows only supported ones; the error never normally appears |
| `422 audience_invalid` | an empty region and tag set for `interests`, a past date, `ends_at` before `starts_at` | inline per field |
| `409 campaign_not_editable` | the edit is not allowed in this status | a banner |
| `409 campaign_not_approved` | paying before approval | "Waiting for review" |
| `502 provider_unavailable` | Stripe not configured, or a provider outage | "Payment is not available for {currency} yet" or retry |
| `409 payment_not_pending` · `payment_reference_mismatch` | as order payments | as order payments |
| `429 rate_limited` | 10 campaigns a day | toast |

## 8. Acceptance

- [x] a campaign cannot be paid before approval, and a rejected creative is never charged (`TestAdsReviewPathsAndWhatMayBePaid`)
- [x] the money invariant holds across charge, spend, refund (property test over ad accounts) (`api/commerce/tests/test_ads_money_properties.py`, a Hypothesis property test: the ledger nets to zero, and what was charged is spent or refunded, never both)
- [x] spend never exceeds the budget under a replayed or duplicated `ads.spend_batch` (`api/commerce/tests/test_ads_money_properties.py`, `test_ads_money.py::test_spend_never_passes_the_budget_and_marks_it_used`, `TestAdsSpendNeverPassesTheBudgetAndReplaysChangeNothing`)
- [x] no ad is served to an account of 13 to 17, a null band, the advertiser, or a blocked pair (a test per case) (`TestAdsServeToWhomD77And72Allow`, one named subtest per case)
- [x] a lost Redis serves no ad and over-bills nothing (`TestAdsServeToWhomD77And72Allow` serves nothing with the counters down; `TestAdsEventsCountOnceAndOnlyForTheViewerWhoWasServed` bills nothing for an event the counters dropped)
- [x] the Sponsored label is present on every sponsored card in Light and Dark at every width (`web/e2e/ads-sponsored-label.spec.ts`: Light and Dark at 320, 375, 768, 1024 and 1440; the component tests cover the reel and story cards)
- [x] estimates under 1,000 never show a number (`TestAdsEstimateNeverNamesAReachUnderAThousand`, `web/src/components/ads/EstimateCard.test.tsx`, `mobile/flutter/test/src/features/ads/ads_create_flow_test.dart:48`)
- [x] a mixed-currency run (NGN, USD, GBP, EUR) pays, spends and refunds in its own currency (`TestAdsMixedCurrenciesPayAndRefundInTheirOwn`)
