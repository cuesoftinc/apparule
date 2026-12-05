# Apparule — API Surface

> The HTTP surface as built (system-design.md §7, S-1…S-15). The web mock
> server (`web/src/app/api/mock/v1`) defined the contract and `api/common`
> implements it; the only changes are the asynchronous flows the design calls
> for (§2.2), recorded in system-design.md §16. Markers: **[Built]**,
> **[Planned]**.

## 1. Hosts and auth **[Built]**

| Host / path | Routes to | Auth |
| --- | --- | --- |
| `<common run.app URL>/api/v1/*` | `api/common` | session JWT (bearer or session cookie) issued after Google sign-in (X-1); sign-in routes under `/api/v1/auth/*` are public |
| `<uploads run.app URL>/api/v1/uploads` | `api/uploads` | an upload ticket (`Upload-Ticket` header), never a user token |
| `<common run.app URL>/webhooks/payments` | `api/common` | Paystack signature only (`X-Paystack-Signature`, HMAC-SHA512) |
| `<common run.app URL>/internal/jobs/<name>` | `api/common` | a Cloud Scheduler OIDC token: audience `SCHEDULER_AUDIENCE`, email `SCHEDULER_INVOKER_EMAIL` (401, 403, or 503 when unset) |
| `<common run.app URL>/internal/settle` | `api/common` | a Google ID token for `SCHEDULER_AUDIENCE` from `SCHEDULER_INVOKER_EMAIL` or `SETTLE_INVOKERS`; answers `{"caught_up","ms"}` (401, 403, or 503 when unset) |
| `<segmentation or commerce run.app URL>/internal/settle` | `api/segmentation`, `api/commerce` | a Google ID token for `INTERNAL_AUDIENCE` from `INTERNAL_INVOKERS`; answers `{"caught_up","ms"}` (401, 403, or 503 when unset) |
| `<realtime run.app URL>/v1/socket` | `api/realtime` **[Specified, not built]** | a single-use `ws_ticket` from `POST /realtime/ticket` (§2.5), never a user token; the browser and phone connect to it directly because the web proxy cannot carry sockets |
| `apparule.cuesoft.io/api/v1/*` | the web's server-side proxy → the same | as above |

`common` verifies the session JWT on every request (HS256, `JWT_SECRET`);
cookie requests also need the web origin (flows/auth.md §2). First sign-in
creates the account. Every resource is
account-scoped with row-level security behind it; cross-account access is
`404 not_found`, never `403`. `/health` and `/ready` exist on every service.

## 2. Endpoints **[Built]**

### 2.1 Account and consent

| Method & path | Purpose |
| --- | --- |
| `GET /auth/sso/google?cv=` · `GET /auth/sso/google/callback` | public: start Google sign-in and receive Google's redirect; the callback redirects to the web with a one-time handoff |
| `GET /auth/sso/apple?cv=` · `POST /auth/sso/apple/callback` | public: start Sign in with Apple and receive Apple's form post; the callback redirects to the web with a one-time handoff, as Google's does |
| `POST /auth/email/code` · `POST /auth/email/verify` | public: email a six-digit sign-in code (`202 {expires_in, resend_after}`, the same for any address; `429 rate_limited`), then trade `{email, code, binding}` for the session (`401 code_invalid`, also for a code sent with another binding; `403 account_disabled`). The request takes `{email, binding}`; the binding is a secret the client makes and keeps for the address |
| `GET /auth/providers` | public: which sign-in methods this server has configured, `{google, apple, email}` as booleans, so a client shows only controls that can finish |
| `POST /auth/sso/exchange` · `POST /auth/logout` | public: trade `{handoff, verifier}` for the session (`{access_token, expires_in}` plus the session cookie); end the session |
| `GET /me` · `PATCH /me` | the caller's account; `PATCH` takes `username` (unique, 1×/30 days → `409 name_taken` / `rename_too_soon`), `display_name`, `profile_location` (or `null`), `notification_prefs` (partial), `measurement_template` (`women` \| `men`, never cleared) |
| `GET /me/export` · `POST /me/deletion` | data export; in-app account deletion (`409 account_has_active_orders` while money is in flight; signing in within 30 days cancels it; the final sweep revokes any Apple authorization) |
| `GET /me/saved` | saved posts |
| `POST /me/devices` · `DELETE /me/devices/{token}` | FCM device tokens `{token, platform}` |
| `GET /consent` · `POST /consent` | consent records `{document: tos \| privacy, version}` |
| `GET /instance-requests` · `POST /instance-requests` | cloud instance requests (APP-002) |

### 2.2 The vault and capture

| Method & path | Purpose |
| --- | --- |
| `GET /me/sessions` | saved and unsaved results (`complete`, `pending_save`), newest first |
| `POST /me/sessions` | JSON. `{method: "manual", measurements: [{name, value_cm}]}` stores tape values at once. `{input_height_cm}` creates a capture: `201` with the session (`awaiting_upload`) and `upload {ticket, url, fields, max_files, max_bytes, expires_at}`. Consent (`403 consent_required`) and the A-10 template (`409 template_required`) are checked first; `Idempotency-Key` returns the same session with a fresh ticket |
| `POST /uploads` *(api/uploads)* | multipart `image_front` + `image_side` (or the one pose a retake ticket names) with `Upload-Ticket`; `202`. Synchronous errors name the pose: `413 file_too_large`, `415 unsupported_type`, `422 undecodable_image`; `503` with `Retry-After` while Kafka or storage is away |
| `GET /sessions/{id}` | poll: `status` `awaiting_upload` → `processing` → `pending_save` \| `failed_qc` (with `qc {code, pose, message, guidance}`) \| `failed` (`error_code: pipeline_busy`); `poses {front, side}` says which were accepted |
| `POST /sessions/{id}/poses/{front\|side}/ticket` | retake one pose of a `failed_qc` capture; the accepted pose is kept (`409 pose_accepted`) |
| `POST /sessions/{id}/save` | `pending_save` → `complete`; images move to `captures/` with a 30-day clock |
| `PATCH /sessions/{id}/measurements` | append `manual_correction` rows |
| `DELETE /sessions/{id}` | delete a session and its images ("Retake" discards unsaved results this way) |
| `POST /sessions/{id}/exports` | `{format: pdf \| csv}` → `{url}` (signed, 15 minutes) |

### 2.3 Social

| Method & path | Purpose |
| --- | --- |
| `GET /feed` | followed designers' posts, ranked; cursor = frozen rank snapshot (24 h). Following also carries posts and Reels reposted by followed accounts (once each, with `reposted_by {account, others}`, one followed name and how many other followed accounts did too; **[Specified 2026-12-04]**); For You never does |
| `GET /explore?q&tags&price_band&max_turnaround_days&near_me` | filtered posts; bands `budget` < ₦25k, `mid` ₦25k–₦100k, `premium` > ₦100k match only posts priced in naira (no exchange rate until C37's daily rate lands); `near_me=1` ranks by proximity tier (city > state > country), never a gate |
| `POST /media/tickets` · `GET /media/batches/{id}` | reserve a composer upload `{count}` (designers) and poll it; items carry a preview URL; a refused batch carries `moderation {outcome, message, appeal, can_appeal}` |
| `POST /media/appeals` | Ask for Review `{appeal_token}`: send a photo the upload gate was unsure about to staff, once, by the account that was refused (`404 appeal_not_found` · `409 appeal_closed` · `410 appeal_expired`) |
| `POST /posts` · `GET /posts/{id}` · `DELETE /posts/{id}` | create (`media: [{media_id \| url, alt_text}]`, 1–10 images; a designer profile is needed, KYC is not); read; delete (author) |
| `POST/DELETE /posts/{id}/like` · `POST/DELETE /posts/{id}/save` | idempotent toggles |
| `POST/DELETE /posts/{id}/repost` **[Specified 2026-12-04, not built]** | Repost after comment (C43): idempotent toggle, any signed-in account, on a post or a Reel that is `ready` and visible to the caller (`404 not_found` otherwise, as for a block); answers `{reposted, repost_count}`. A story, an ad serve, a message and a live have no repost route, and a sponsored card carries no control, so the app never calls it from one; a `serve_id` is never accepted here. No notification is sent (D82 has no repost kind) |
| `GET /profiles/{username}/reposts?cursor` **[Specified 2026-12-04, not built]** | the account's Reposts tab: posts and Reels it reposted, newest repost first, as tiles |
| `GET/POST /posts/{id}/comments` | comments (≤ 500 chars) |
| `POST/DELETE /follows/{designer}` | follow a designer (idempotent) |
| `GET /profiles/{username}` · `/posts` · `/followers` · `/following` | public profiles with derived counts; the profile, `/posts`, `/followers` and `/following` share one visibility rule: `404` for a missing, suspended or blocked profile, otherwise `200`, with an empty `items` for a profile with nothing to list (a regular user has no posts and no followers) |
| `GET /designers?q=` · `GET /designers/suggested` | designer search and suggestions |
| `POST /reports` · `POST/DELETE /blocks/{account}` | reports (`post \| comment \| account`); silent blocks |
| `GET /moderation/queue` · `POST /moderation/reports/{id}/action` | staff: queue; `hide_post \| suspend_account \| dismiss`, and `approve_upload` on an appeal (a report with subject `upload`) |

The upload gate (ruling C25, [flows/upload-gate.md](flows/upload-gate.md)) sits in front of post media and thread attachments: `POST /uploads` answers a refused photo with `422 refused_not_fashion \| refused_unsure \| refused_unsafe` (`details {outcome, index, decision_id}`, plus `appeal_token` when unsure) and stores nothing; a slow or absent gate is `503 service_unavailable` with `details.reason: moderation_unavailable`, never an allow.

### 2.4 Orders and money

| Method & path | Purpose |
| --- | --- |
| `POST /posts/{id}/requests` | commission with `{session_id, notes, budget_cents, target_date, delivery}`; the snapshot freezes server-side; `409 post_unavailable` before the designer's KYC, `409 duplicate_request`, `429` past 10 open; `Idempotency-Key` honored |
| `GET /requests?role=customer\|designer` · `GET /requests/{id}` | party only |
| `POST /requests/{id}/quote` · `/decline` · `/status` | designer: quote (requote while quoted), decline with a reason, `in_progress` \| `shipped` |
| `POST /requests/{id}/cancel` · `/confirm-delivery` · `/dispute` | customer: withdraw or reject the quote, confirm (releases the payout), dispute (either party) |
| `POST /requests/{id}/pay` | starts the Paystack checkout: the order (still `quoted`) with `checkout {provider, reference, amount_cents, currency, email, public_key}` |
| `POST /requests/{id}/verify-payment` | customer session; body `{reference}`. Verifies the pending current `apr_` reference from the backend. `200 {status: pending\|verification_started}`; `404 not_found` for another customer's order, `409 payment_not_pending\|payment_reference_mismatch`, `422 validation_failed`, `429 rate_limited`, or `502 provider_unavailable`. A `verification_started` result is settled asynchronously through the same payment decision path as a webhook. |
| `GET/POST /requests/{id}/messages` · `POST /requests/{id}/attachments/tickets` | thread (≤ 1000 chars); image attachments upload through a ticket and are referenced by `image_url` |
| `POST /moderation/requests/{id}/resolve` | staff: resolve a dispute `{outcome: delivered \| refunded}` |
| `POST /designer-profile` | enable a designer profile |
| `POST /designer/payout-account` (`/resolve` is the same) · `GET /designer/payout-account` | submit a bank account (`202`, `kyc_state: pending`), then poll until `verified` or a `reason` (`name_mismatch`, `account_invalid`) |
| `GET /designer/earnings` | balance, pending escrow, payouts and fee lines |
| `GET /notifications` · `POST /notifications/read` | activity list (90 days); mark read (`{ids}` or all) |
| `POST /webhooks/payments` | Paystack events; `200` once stored |

### 2.5 Realtime and the shared rules of the social set **[Specified 2026-12-04, not built]**

Rules: D70, D71, D72, D80, D81. Every endpoint below is a signed-in account unless it says otherwise.

| Method & path | Purpose |
| --- | --- |
| `POST /realtime/ticket` | `{url, ticket, expires_at}`: a single-use ticket (60 s) for the WebSocket; `429 rate_limited` at 10 a minute |

WebSocket frames (JSON, pointer-only; the client always fetches the body over REST):

| Direction | Frame | Meaning |
| --- | --- | --- |
| server → client | `{"t":"inbox.updated","conversation_id","message_id"}` | a message or a state change; fetch `GET /conversations/{id}/messages?after=` |
| server → client | `{"t":"typing","conversation_id","account_id"}` | ephemeral, never stored |
| server → client | `{"t":"live.state","live_id","status","viewers"}` | stream status and the viewer count, at most once a second |
| server → client | `{"t":"live.comments","live_id"}` | new comments exist; fetch since the cursor (coalesced to one a second) |
| server → client | `{"t":"live.hearts","live_id","count"}` | ephemeral heart bursts |
| server → client | `{"t":"goodbye","reason":"ticket_expired\|replaced\|blocked"}` | reconnect with a new ticket (or stop) |
| client → server | `{"t":"typing","conversation_id"}` · `{"t":"subscribe","live_id"}` · `{"t":"unsubscribe","live_id"}` · `{"t":"hearts","live_id","count"}` | at most 4 frames a second per socket |

A socket lives at most 55 minutes; the client reconnects with a new ticket. If it cannot connect the app
polls (inbox every 15 s while open, a live room every 3 s) and FCM carries the rest.

New error codes of the social set (each is added to the catalog in the flow doc named):

| HTTP | Code | When | Doc |
| --- | --- | --- | --- |
| 403 | `forbidden` (`details.reason: age_band \| designer_required \| strike`) | a rule of D65 or D72 says no | flows/trust-safety.md §3 |
| 409 | `messaging_unavailable` | any reason a message cannot be sent or a conversation created (blocked either way, a minor's rule, the one-message request rule is `request_pending`): one code for all, so it never shows a block | flows/trust-safety.md §4 |
| 409 | `request_pending` | the sender already has a message waiting in a Requests folder | flows/trust-safety.md §4 |
| 409 | `conversation_full` | a group past 32 members | §2.8 |
| 410 | `story_expired` | the story's 24 hours are over | §2.6 |
| 422 | `video_too_short` · `video_too_long` | a Reel under 3 s or over 90 s, a story video over 15 s (`details.max_seconds`) | flows/upload-gate.md §6 |
| 409 | `live_already_active` · `stream_not_ready` | the host has a live stream open; start before the encoder connected | §2.9 |
| 410 | `live_ended` | joining an ended or cut stream | §2.9 |
| 422 | `event_in_past` | an event that starts or ends before now | §2.9 |
| 422 | `budget_too_low` (`details.min_budget_minor`) · `currency_unsupported` · `audience_invalid` | campaign validation | flows/ads.md §7 |
| 409 | `campaign_not_editable` · `campaign_not_approved` | an edit or a payment in the wrong status | flows/ads.md §7 |

### 2.6 Stories **[Specified, not built]**

| Method & path | Purpose |
| --- | --- |
| `POST /media/tickets` (extended) | `{kind: post \| story \| reel \| ad_creative, count}`; a story takes 1 item, a Reel 1 video; the gate runs on upload exactly as for posts |
| `POST /stories` | `{media_id, audience: followers \| everyone, text_overlay?, look_post_id?}` → `201` story with `expires_at`; `Idempotency-Key` honored; `429 rate_limited` past 30 in 24 h; `403 forbidden` (`age_band`) for `everyone` on a minor or a non-designer; `422 video_too_long` past 15 s |
| `GET /stories/tray?cursor` | the ring row: followed accounts with an unexpired story, unseen first, then newest (an `everyone` story of an account the caller does not follow shows on that profile, not in the tray); each item `{account, unseen, latest_at, has_live}`; own entry first |
| `GET /profiles/{username}/stories` | that account's unexpired stories in order, each with `seen`, `media` (signed URL), `look` (the tagged post, price in its own currency), `expires_at`; `404 not_found` when none or not allowed (blocked, followers only and not following, minor rules) |
| `POST /stories/views` | `{ids: [...]}` (at most 50): marks seen; idempotent; counted for the author only once per viewer |
| `GET /stories/{id}/viewers?cursor` | author only: `{items: [{account, viewed_at, reaction?, replied}], next_cursor}`, newest view first; `reaction` is the quick reaction the viewer sent and `replied` is true when they sent a reply (read from the story-reply messages, which open from the row); `404` for anyone else, and for an expired story |
| `DELETE /stories/{id}` | author; removes it at once and starts the purge |
| `POST /stories/{id}/reply` | `{body? , reaction?}` (a reply or one of 6 quick reactions) → a message in the direct conversation with the author (`kind: story_reply`, `shared_ref.type: story`); the same `messaging_unavailable` and Requests rules as §2.8; `410 story_expired` |

### 2.7 Reels **[Specified, not built]**

| Method & path | Purpose |
| --- | --- |
| `POST /posts` (extended) | `kind: "reel"` with `media: [{media_id, alt_text}]`, exactly one video; the post is created `playback_state: processing` and answers `202` with the post; `403 forbidden` (`designer_required`); a Reel counts against the designer's 20 posts a day |
| `GET /posts/{id}` (extended) | adds `repost_count`, `reposted` (the caller's own repost), `kind`, `duration_ms`, `view_count`, `playback {state: processing \| ready \| failed, manifest_url, poster_url, error_code}`; `manifest_url` is a short-lived signed CDN prefix URL, absent until `ready`; a post not `ready` is `404` to everyone but its author |
| `GET /reels?cursor&limit` | For You: ranked Reels from the signed-in account's follows and affinity plus a recency floor, a frozen 24 h snapshot like `/feed`; items are posts with `playback` |
| `GET /reels/following?cursor&limit` | Reels from followed designers, newest first, plus Reels reposted by followed accounts with `reposted_by` as in `GET /feed` (C43) |
| `GET /profiles/{username}/reels?cursor` | a designer's Reels grid |
| `POST /posts/{id}/views` | `{watched_ms, duration_ms}` batched by the client (at most 20 posts a call); counts a qualifying view once per account per 24 h; `204` always, so a client never learns the rule |
| `POST /posts/{id}/replay` | host only, on a stream's `recording_media_id`: publishes a `replay` post after transcode and gate (§2.9) |

Likes, saves, comments, shares, requests ("Request this look") and reports are the existing post endpoints.

### 2.8 Messages **[Specified, not built]**

| Method & path | Purpose |
| --- | --- |
| `GET /inbox?folder=primary\|requests&cursor` | `{items, next_cursor}`: conversations and order threads together, newest first; each `{kind: direct \| group \| order, id, title, participants, last_message {preview, at}, unread, muted}`; `requests` lists `requested` conversations; an order thread's `id` is the request id and opens the order |
| `GET /inbox/unread` | `{primary, requests}` counts, for the badge |
| `POST /conversations` | `{members: [account_id,...], title?, message?}`: one other member is direct (idempotent by pair: the existing conversation is returned with `200`), two to thirty-one others is a group (`201`); `409 messaging_unavailable`; `409 conversation_full`; `429 rate_limited` |
| `GET /conversations/{id}` | members, title, mute state, `request {from, state}` when the caller is the recipient of a request |
| `PATCH /conversations/{id}` | `{title?, muted_until?}` (title: group owner) |
| `GET /conversations/{id}/messages?before=\|after=&limit` | `before` pages older (newest first), `after` catches up (oldest first); default 50, max 100 |
| `POST /conversations/{id}/messages` | `{kind, body?, media_id?, shared_ref?, reply_to_id?}`; `Idempotency-Key` is the client's message id: the same key and payload returns the same message; `409 messaging_unavailable` · `409 request_pending` · `413`/`422` from the gate for an image; `429 rate_limited` |
| `DELETE /conversations/{id}/messages/{message_id}` | sender: delete for everyone (tombstone); `204` |
| `POST /conversations/{id}/read` | `{message_id}`: the read marker, monotonic |
| `POST /conversations/{id}/accept` · `POST /conversations/{id}/decline` | recipient of a request: accept moves it to Primary; decline hides it and mutes that sender for 30 days |
| `POST /conversations/{id}/members` · `DELETE /conversations/{id}/members/{account}` | group: the owner adds (`409 messaging_unavailable` per rule) or removes; any member may remove themself (leave) |
| `POST /conversations/{id}/attachments/tickets` | `{count: 1}` → a ticket for one image through the `attachment` gate kind; the message then carries `media_id` |
| `GET /blocks` | the caller's blocked accounts (new; `POST/DELETE /blocks/{account}` exist) |

### 2.9 Live and events **[Specified, not built]**

| Method & path | Purpose |
| --- | --- |
| `GET /live?cursor` | `{now: [...], upcoming: [...], replays: [...]}` for the Live ring and the Discover Runways and events section (C43); live items carry `viewers`, `host`, `event`, `cover`, `followed` (the caller follows the host: the app puts those first in the story row as the Live ring) |
| `POST /live` | host (a designer of 18 and over, no open strike: else `403 forbidden`): `{title, event_id?, scheduled_at?, cover_media_id?}` → `201` with `ingest {url, stream_key}` (the key is returned once); `409 live_already_active` |
| `POST /live/{id}/start` | host: `409 stream_not_ready` until the provider sees the encoder; then `status: live` |
| `POST /live/{id}/end` | host; the same effect as 5 minutes without ingest or the 4-hour cap |
| `GET /live/{id}` | `{status, host, title, playback {manifest_url}, viewers, event, comments_slow_mode_s}`; `410 live_ended` for a joiner of an ended or cut stream (the summary stays with the host) |
| `POST /live/{id}/join` | counts the viewer once; any signed-in account may watch, a blocked one gets `404 not_found` |
| `GET /live/{id}/comments?after=&limit` · `POST /live/{id}/comments` | `{body ≤ 200}`; slow mode default 3 s a person; `429 rate_limited` |
| `POST /live/{id}/pin` · `POST /live/{id}/slow-mode` | host: `{comment_id}`; `{seconds: 0..30}` |
| `GET /events?from&to&fashion_week&city&q&cursor` | published events, soonest first |
| `POST /events` | host or staff: `{kind, title, description, starts_at, ends_at, timezone, venue?, online, fashion_week?, cover_media_id?}` → `201` draft; `PATCH /events/{id}` (`status: published \| cancelled` included); `DELETE /events/{id}` while a draft; `422 event_in_past` |
| `GET /events/{id}` · `GET /events/{id}.ics` | the page (counts, the caller's RSVP, the stream if any); a calendar file. A draft is `404` to everyone but its host |
| `POST /events/{id}/rsvp` · `DELETE /events/{id}/rsvp` | `{state: going \| interested, remind?}`; idempotent |
| `GET /events/{id}/attendees?cursor` | host only: the going list |
| `GET /fashion-weeks` · `GET /fashion-weeks/{slug}` | the hub and one week's events by day; an empty list until staff enter rows (D74) |
| `POST /moderation/live/{id}/cut` | staff: end a stream now; the reason is internal |
| `POST /staff/fashion-weeks` · `PATCH /staff/fashion-weeks/{id}` | staff entry from the research |

### 2.10 Ads **[Specified, not built]**

Flow, states and rules: [flows/ads.md](flows/ads.md). Advertisers are designer profiles (D65). Every amount is `{amount_minor, currency}`.

| Method & path | Purpose |
| --- | --- |
| `GET /ads/rate-card?currency=` | placements, price per 1,000, the minimum budget, supported currencies and the provider each routes to |
| `POST /ads/estimate` | `{placements, audience, budget_minor, currency, starts_at, ends_at}` → `{impressions {low, high}, reach {low, high}, cpm_minor}`; a reach under 1,000 answers `{under: 1000}` |
| `POST /ads/campaigns` | create a draft: `{name, creative {kind: promoted_post, post_id} \| {kind: story_ad, media_id, headline, cta}, placements, audience, currency, budget_minor, daily_cap_minor?, frequency_cap_per_day?, starts_at, ends_at}`; `Idempotency-Key`; `422 budget_too_low`, `currency_unsupported`, `audience_invalid` |
| `GET /ads/campaigns?status&cursor` · `GET /ads/campaigns/{id}` | the advertiser's own only |
| `PATCH /ads/campaigns/{id}` | a draft: any field; a live campaign: `name`, `ends_at` (later), `budget_minor` (higher, via a top-up charge); an audience or creative edit pauses delivery and re-enters review (D79); `409 campaign_not_editable` |
| `POST /ads/campaigns/{id}/submit` | `draft` → `in_review`; answers with the review state |
| `POST /ads/campaigns/{id}/pay` | after `approved` only (`409 campaign_not_approved`): the same shape as `/requests/{id}/pay`: the campaign with `checkout {provider, reference, amount_minor, currency, email, public_key}`; `Idempotency-Key`; `502 provider_unavailable` for a Stripe-only currency until Stripe keys exist |
| `POST /ads/campaigns/{id}/verify-payment` | `{reference}`: as `/requests/{id}/verify-payment` |
| `POST /ads/campaigns/{id}/pause` · `/resume` · `/end` | `end` and `cancel` refund the unspent remainder within 1 business day |
| `DELETE /ads/campaigns/{id}` | a draft only |
| `GET /ads/campaigns/{id}/report?from&to&breakdown=day\|placement` | impressions, reach, clicks, CTR, spend, remaining, average frequency, from `AD_ROLLUP` |
| `GET /ads/receipts` · `GET /ads/receipts/{id}` | receipts; a signed PDF URL (15 minutes) |
| `POST /ads/events` | `{events: [{serve_id, kind: impression \| click, at}]}` (at most 50): a `serve_id` counts once; `204` |
| `POST /ads/{serve_id}/hide` · `GET /ads/{serve_id}/why` · `POST /reports` (`subject_kind: ad`) | Hide this ad (`{reason}`), Why am I seeing this (`{reasons: [...]}` in plain words, region, interest or "you follow this designer"), and report |
| `GET /moderation/queue` (extended) | gains the subject `ad`; `POST /moderation/ads/{creative_id}/decision` `{outcome: approve \| reject, reason}` |

Sponsored items inside `GET /feed` and `GET /stories/tray` carry `sponsored {serve_id, label: "Sponsored", advertiser, cta, expires_at}` and are never sent to a `13_17` or unknown-age account. `POST /webhooks/payments` also takes Stripe events (the Stripe route is L22's, ads reuse it).

## 3. Conventions **[Built]**

- Base path `/api/v1`; additive changes only within a version.
- Errors: `{"error": {"code", "message", "details"}}` with the stable codes of
  engineering.md §1; QC failures carry `pose` (and `guidance`) in `details`
  or the session's `qc`.
- Lists paginate with `?cursor=` + `limit` (default 50, max 100) and answer
  `{items, next_cursor}`.
- `Idempotency-Key` (UUID) on session creation, request submission and pay:
  scope = account + endpoint; same key + same payload replays; a different
  payload is `409 idempotency_conflict`.
- Rate limits answer `429 rate_limited` with `Retry-After` (engineering.md §3).
- Money is integer minor units (kobo) with an ISO 4217 currency (NGN in v1).
- Display never shows the code: a price reads £85, ₦45,000, €120 or $85 (a dollar is `$` alone; `US$`, `CA$` or `A$` only where two dollar currencies share a screen or message, C60). Go services write it with `internal/currency`; a guard test fails on a code or a letter N beside a number.
- **Social set rate limits** **[Specified]** (per account, 429 + `Retry-After`, enforced in `api/common` like engineering.md §3):

| Surface | Limit |
| --- | --- |
| `POST /stories` | 30 in any rolling 24 h |
| `POST /posts` (images and Reels together, designer) | 20 a day (unchanged) |
| `POST /posts/{id}/views`, `POST /stories/views`, `POST /ads/events` | absorbed past 600 a minute, never an error |
| `POST /conversations` | 20 a day, and 10 an hour to accounts that do not follow the sender |
| `POST /conversations/{id}/messages` | 30 a minute; a request allows one message |
| `POST /live/{id}/comments` | 20 a minute, plus the room's slow mode (default 3 s) |
| `POST /live` | 10 a day |
| `POST /events` | 10 a day |
| `POST /ads/campaigns` | 10 a day; `POST /ads/estimate` 60 a minute |
| `POST /realtime/ticket` | 10 a minute |

- Pagination and idempotency of the social set follow the rules above: every list is `?cursor=` + `limit` answering `{items, next_cursor}` (messages also take `before` and `after`); story creation, message sending, conversation creation, live and campaign creation and ad payment honor `Idempotency-Key`; likes, RSVPs, views and hides are natural toggles or set-once.


## 4. Events (ECO-ANALYTICS) **[Planned]**

Landing-page events post directly from the web client to the monitoring service's event API
(D2); product counters (sessions created, requests) are emitted server-side by
`api/common` once D2 exists. Never measurement values.

## 5. Internal: the bus **[Built]**

Services never call each other over HTTP; their hand-offs are the events in
system-design.md §5.3, on the CueLABS shared lanes, with schemas in
`api/common/contract/`.
