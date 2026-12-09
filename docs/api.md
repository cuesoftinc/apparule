# Apparule — API Surface

> The HTTP surface as built (system-design.md §7, S-1…S-15). The web mock
> server (`web/src/app/api/mock/v1`) defined the contract and `api/common`
> implements it; the only changes are the asynchronous flows the design calls
> for (§2.2), recorded in system-design.md §16. Markers: **[Built]**,
> **[Planned]**, **[Contracted 2026-12-05]** (the social set: routes in
> [openapi.yaml](api/openapi.yaml), tables in migrations 0012 to 0052, events in
> `api/common/contract/`, build split in [social-contract.md](social-contract.md); no handler exists yet).

## 1. Hosts and auth **[Built]**

| Host / path | Routes to | Auth |
| --- | --- | --- |
| `<common run.app URL>/api/v1/*` | `api/common` | session JWT (bearer or session cookie) issued after Google sign-in (X-1); sign-in routes under `/api/v1/auth/*` are public |
| `<uploads run.app URL>/api/v1/uploads` | `api/uploads` | an upload ticket (`Upload-Ticket` header), never a user token |
| `<common run.app URL>/webhooks/payments` | `api/common` | Paystack signature only (`X-Paystack-Signature`, HMAC-SHA512) |
| `<common run.app URL>/internal/jobs/<name>` | `api/common` | a Cloud Scheduler OIDC token: audience `SCHEDULER_AUDIENCE`, email `SCHEDULER_INVOKER_EMAIL` (401, 403, or 503 when unset) |
| `<common run.app URL>/internal/settle` | `api/common` | a Google ID token for `SCHEDULER_AUDIENCE` from `SCHEDULER_INVOKER_EMAIL` or `SETTLE_INVOKERS`; answers `{"caught_up","ms"}` (401, 403, or 503 when unset) |
| `<segmentation or commerce run.app URL>/internal/settle` | `api/segmentation`, `api/commerce` | a Google ID token for `INTERNAL_AUDIENCE` from `INTERNAL_INVOKERS`; answers `{"caught_up","ms"}` (401, 403, or 503 when unset) |
| `<realtime run.app URL>/v1/socket` | `api/realtime` **[Contracted 2026-12-05]** | a single-use `ws_ticket` from `POST /realtime/ticket` (§2.5), never a user token; the browser and phone connect to it directly because the web proxy cannot carry sockets |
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
| `POST /auth/sso/apple/native/start` · `POST /auth/sso/apple/native` | public: the iOS system sheet's Sign in with Apple; start answers `{state, nonce}` (metered like the web start), finish takes `{state, identity_token, authorization_code}` once and answers `{access_token}`; `503 apple_native_unavailable` without `APPLE_BUNDLE_IDS`; the app runs the web flow whenever this path cannot finish ([flows/auth.md](flows/auth.md)) |
| `POST /auth/email/code` · `POST /auth/email/verify` | public: email a six-digit sign-in code (`202 {expires_in, resend_after}`, the same for any address; `429 rate_limited`), then trade `{email, code, binding}` for the session (`401 code_invalid`, also for a code sent with another binding; `403 account_disabled`). The request takes `{email, binding, proof}`; the binding is a secret the client makes and keeps for the address, and `proof` is the platform's evidence that the caller is a person or our app (`{platform, token}`, or an iPhone's `{platform, key_id, challenge, assertion}`); `403 human_proof_required` and `503 human_proof_unavailable` refuse it, see [flows/auth.md](flows/auth.md#proof-of-a-person-emailed-code-request) |
| `POST /auth/phone/code` · `POST /auth/phone/verify` | public: text a six-digit sign-in code to `{phone, binding, proof}` (E.164 with the country code; `202 {expires_in, resend_after}`, the same for any number; `422 validation_failed`, `429 rate_limited`, `503 phone_unavailable` while no text-message provider is wired), then trade `{phone, code, binding}` for the session (`401 code_invalid`, also for a code sent with another binding; `403 account_disabled`); a first sign-in creates the account, as the email code does |
| `POST /auth/proof/challenge` · `POST /auth/proof/attest` | public, iPhone only: a one-time challenge (`200 {challenge, expires_in}`), then register an App Attest key from its attestation (`{key_id, challenge, attestation}`, `204`) |
| `GET /capabilities` | public, cacheable for a minute: `200 {uploads_images, uploads_video, reels, live, ads_media, realtime, buy_promotion, try_on_render, body_views}`, booleans only, derived from the deployment's settings at start; `try_on_render` (a look's draped render) and `body_views` (the rendered views of a person's own body) are off on every deployment until a service stores them ([deploy-runbook.md](deploy-runbook.md#capabilities-which-switch-turns-which-part-on)); a client hides the entry point of a part that is off, and a call to it anyway answers `503 capability_unavailable` with `details.capability`. A store build sends `X-Apparule-Store: app_store \| play`, which only turns `buy_promotion` off unless `PROMOTION_PURCHASE_STORES` lists that store |
| `GET /auth/providers` | public, cacheable for a minute: `200 {google, apple, email, phone}`, booleans only; `apple` is true only when all five Apple settings are set, so a client shows Apple's button only then; `phone` is true only when a text-message provider is wired |
| `POST /auth/sso/exchange` · `POST /auth/logout` | public: trade `{handoff, verifier}` for the session (`{access_token, expires_in}` plus the session cookie); end the session |
| `GET /me` · `PATCH /me` | the caller's account; `PATCH` takes `username` (unique, 1×/30 days → `409 name_taken` / `rename_too_soon`; the names of the app pages under `/dashboard` (`admin`, `ads`, `create`, `designer`, `earnings`, `events`, `explore`, `live`, `messages`, `notifications`, `orders`, `profile`, `reels`, `review`, `settings`, `vault`) and of the web's root routes and files, which a profile's public address `/{username}` would otherwise shadow (`_next`, `api`, `auth`, `dashboard`, `dev`, `docs`, `signin`, `favicon.ico`, `icon.svg`, `llms.txt`, `manifest.webmanifest`, `robots.txt`, `sitemap.xml`), are reserved and answer `name_taken`, and a first sign-in never takes one), `display_name` (1 to 60 characters, trimmed), `bio` (at most 300 characters, trimmed), `profile_location` (or `null`; `country` is required, `city` and `state` may be empty, so a country alone is a location), `notification_prefs` (partial), `privacy_prefs` (partial), `measurement_template` (`women` \| `men`, never cleared); a designer's `display_name` and `bio` are their designer profile's, so `GET /me` reads and `PATCH` writes the name and bio their profile, posts and search show |
| `GET /me/export` · `POST /me/deletion` | data export; in-app account deletion (`409 account_has_active_orders` while money is in flight; signing in within 30 days cancels it; the final sweep revokes any Apple authorization) |
| `PUT /me/age-band` **[Built 2026-12-05]** | `{band: 13_17 \| 18_plus, parent_consent?, parent_email?}` from the Age and Parent Consent screen (D72); `13_17` needs `parent_consent: true` (`422 parent_consent_required`) and the parent or guardian's address (`422 parent_email_required`, `422 parent_email_own` for the account's own); the date of birth is never sent or stored; `13_17` cannot be raised to `18_plus` by the account (`409 age_band_locked`); `GET /me` gains `age_band` (null until answered, held to the `13_17` rules) |
| Parent consent **[Built 2026-12-07]** | a `13_17` answer emails the parent or guardian a signed link (`{WEB_URL}/parent-consent#{token}`: the request id and its expiry, signed with `SESSION_SECRET`, in the fragment, which a browser never sends; the email carries nothing the child typed) that lives 7 days, with one reminder after 3 days (the hourly `parent_consent` job; a failed reminder is tried again); `POST /me/parent-consent {parent_email}` sends a new link that replaces every earlier one once its email is accepted (a failed email leaves the earlier link working; of two links sent at once, the one whose email is accepted last works; 10 minutes apart, 5 a day per account, 3 a day from one account to one address, so no other account's links count against a child's own parent, `429` with `details.reason: parent_consent_daily_limit` for the daily caps); after a decline only the address that declined can be asked again (`409 parent_consent_declined`, `details.declined_by`) and the email says so; `POST /parent-consent/open {token}` (the page, no side effects) and `POST /parent-consent/decision {token, decision: approve \| decline \| withdraw}` need no session and refuse the child's own (`403 consent_self`); a link decides once (`409 consent_already_decided`, `410 consent_link_expired \| consent_link_replaced`, `404` for a link the server did not sign or did not send), except that the approving link can withdraw that approval at any time (`withdraw`: the account is held again as declined and gets a `parent_consent_declined` notice; `409 consent_not_approved` on any other link); a newly sent link counts only if no parent answered an earlier one while its email went out; `GET /me` gains `parent_consent {state: pending \| approved \| declined, parent_email, sent_at, expires_at, expired, declined_by}` for a `13_17` account, where `expired` is true for any link that no longer works and `parent_email` is null once a replaced or expired link's address is forgotten (30 days after it closed); until `approved` the account is held: every route but `GET /me`, `GET /me/measurement-shares`, `PUT /me/age-band`, `POST /me/parent-consent`, `POST /me/deletion`, the device routes, `GET /notifications` and `POST /notifications/read` (which list only its `parent_consent_approved`, `parent_consent_declined` and `parent_consent_expired` notices) and the link itself answers `403 forbidden` with `details.reason: parent_consent_pending` (the list is `api/common/internal/router/parent_consent.go`), and nothing of the account is shown to anyone; no token reaches a request log, since no route carries a token or code in its path (`router.TestNoRouteCarriesACredentialInItsPath`) |
| `GET /me/saved` | saved posts |
| `POST /me/devices` · `DELETE /me/devices` | FCM device tokens `{token, platform}`; the delete takes `{token}` in the body, never the path |
| `GET /me` · `PATCH /me` switches **[Built 2026-12-06]** | `notification_prefs` carries `quotes`, `order_status`, `social`, `payouts`, the phone's Settings switches `new_requests`, `new_followers`, `fresh_outfits`, `freshness_reminders`, `email_digest` and the web's `likes`, `comments`, `messages`, `live_started`, `event_reminders`, `ads_and_offers` (a key missing from an older row reads true, except `email_digest` and `ads_and_offers`; `like` and `comment` notifications need `social` and `likes` or `comments`, `follow` needs `social` and `new_followers`, `live_started` and `event_reminder` need their switch, a direct or group message, a message request and a story reply need `messages` (off writes neither the in-app row nor the push, and the message itself still arrives; an order thread's messages send no notification, so no switch gates them), and a designer's new request needs `order_status` and `new_requests`; `quotes`, `fresh_outfits`, `freshness_reminders`, `email_digest` and `ads_and_offers` are stored and nothing sends those notifications yet; an unknown key is a 422); `privacy_prefs` carries `ai_processing` (off refuses a camera capture, `409 ai_processing_off`) and `nearby_recommendations` (off makes `near_me` keep recency order), both true until changed, and the opt-ins `model_training` and `share_links` (both false until changed; stored, and nothing reads them yet); `GET /me` adds `messaging_restricted_until` (null unless a staff restriction runs) and `designer.payouts_available` (false only for the store review account, which is never paid: the apps then offer no payout setup) |
| `GET /consent` · `POST /consent` | consent records `{document: tos \| privacy, version}`; each `POST` adds a row. The sign-in line is consent (C116): the web records only the documents an account is missing (version `1`), at sign-in once the account has answered the age step and again on a `403 consent_required`, then sends the refused call once more; the phone records both at its first `403 consent_required` from `POST /me/sessions`, whatever is already recorded; a held account is refused (`403 parent_consent_pending`). `POST /me/sessions` and `POST /instance-requests` answer `403 consent_required` without both |
| `GET /instance-requests` · `POST /instance-requests` | cloud instance requests (APP-002) |

### 2.2 The vault and capture

| Method & path | Purpose |
| --- | --- |
| `GET /me/body` | the caller's 3D body: `{status: ready, model_url, key, session_id, measured_at}` (`model_url` a signed `.glb`, 1 h) fitted on the Anny model to the newest saved session with a height, a waist and one other girth, built once per measurement set and kept in the store; `{status: no_measurements}` before then; `502 body_unavailable` when the fit fails, `503` where segmentation is not reachable |
| `GET /me/sessions` | saved and unsaved results (`complete`, `pending_save`), newest first; a session's `views` (`{front_url, side_url, back_url, model_url}`) are the rendered views of the body it measures, absent or null until a service stores them (`body_views` in `GET /capabilities`) |
| `POST /me/sessions` | JSON. `{method: "manual", measurements: [{name, value_cm}]}` stores tape values at once. `{input_height_cm}` creates a capture: `201` with the session (`awaiting_upload`) and `upload {ticket, url, fields, max_files, max_bytes, expires_at}`. Consent (`403 consent_required`), the photo-processing switch (`409 ai_processing_off`, capture only; a retake is refused the same way) and the A-10 template (`409 template_required`) are checked first; `Idempotency-Key` returns the same session: a retry meets the upload pause (`429 uploads_paused`), the daily quota and the capture rate limit (`429 rate_limited`; each sentence names when to try again, with `Retry-After`) like a new create, gets a fresh ticket only while the session is `awaiting_upload`, and otherwise answers the session as it stands with no `upload` |
| `POST /uploads` *(api/uploads)* | multipart `image_front` + `image_side` (or the one pose a retake ticket names) with `Upload-Ticket`; `202`. Synchronous errors name the pose: `413 file_too_large`, `415 unsupported_type`, `422 undecodable_image`; `503` with `Retry-After` while Kafka or storage is away |
| `GET /sessions/{id}` | poll: `status` `awaiting_upload` → `processing` → `pending_save` \| `failed_qc` (with `qc {code, pose, message, guidance}`) \| `failed` (`error_code: pipeline_busy`, which a later result still turns `pending_save`); `poses {front, side}` says which were accepted |
| `POST /sessions/{id}/poses/{front\|side}/ticket` | retake one pose of a `failed_qc` capture; the accepted pose is kept (`409 pose_accepted`) |
| `POST /sessions/{id}/save` | `pending_save` → `complete`; images move to `captures/` with a 30-day clock |
| `PATCH /sessions/{id}/measurements` | append `manual_correction` rows |
| `DELETE /sessions/{id}` | delete a session and its images ("Retake" discards unsaved results this way) |
| `POST /sessions/{id}/exports` | `{format: pdf \| csv}` → `{url}` (signed, 15 minutes) |

### 2.3 Social

**D72 discovery rule.** An account aged 13 to 17, or with no `age_band`, comes up in designer search, Explore, For You, Reels, the reposts in Following, event lists and fashion week pages, another account's Reposts and Tagged tabs, the look card on someone else's story and another account's follower and following lists only for a viewer who answered 13 to 17, follows them or shares an order with them; a viewer who has not answered, and a signed-out visitor, find adults only. A link to their profile, post or event still opens, and an owner's own lists are whole (`repository.discoverableFor`).

| Method & path | Purpose |
| --- | --- |
| `GET /feed` | `?tab=following\|for_you` (default `for_you`: every visible look and ready Reel of someone else, engagement over age, followed designers ahead); Following is followed designers' posts and Reels, ranked; cursor = frozen rank snapshot (24 h). Following also carries posts and Reels reposted by followed accounts (once each, with `reposted_by {account, others}`, one followed name and how many other followed accounts did too; **[Built 2026-12-05]**); For You never does; For You and the reposts in Following follow the D72 discovery rule (§2.3) |
| `GET /explore?q&tags&price_band&max_turnaround_days&near_me` | filtered posts; bands `budget` < ₦25k, `mid` ₦25k–₦100k, `premium` > ₦100k match only posts priced in naira (no exchange rate until C37's daily rate lands); `near_me=1` ranks by proximity tier (city > state > country), never a gate, unless the caller turned off `nearby_recommendations`; every result follows the D72 discovery rule (§2.3) |
| `POST /media/tickets` · `GET /media/batches/{id}` | reserve a composer upload `{count}` (designers) and poll it; items carry a preview URL; a refused batch carries `moderation {outcome, message, appeal, can_appeal}` |
| `POST /media/appeals` | Ask for Review `{appeal_token}`: send a photo the upload gate was unsure about to staff, once, by the account that was refused (`404 appeal_not_found` · `409 appeal_closed` · `410 appeal_expired`) |
| `POST /posts` · `GET /posts/{id}` · `DELETE /posts/{id}` | create (`media: [{media_id \| url, alt_text}]`, 1–10 images; a designer profile is needed, KYC is not; the price is `price {amount_minor, currency}`, and a bare `base_price_cents` is in the currency of the designer's profile country, `422 price_currency_missing` when the profile names none; a post with no price has `currency: ""`); read; delete (author). `GET /posts/{id}` is the share permalink's read and needs no sign-in: see the next row |
| `POST/DELETE /posts/{id}/like` · `POST/DELETE /posts/{id}/save` | idempotent toggles |
| `GET /profiles/{username}/tagged` · `DELETE /posts/{id}/tags/me` **[Built 2026-12-06]** | the Tagged tab: the looks designers tagged the account in, newest tag first, `{items, next_cursor}` as the Reposts tab, with the profile rule (`404` for a missing, suspended or blocked profile) and the visibility of a post; `POST /posts` takes `tagged` (at most 10 usernames; an unknown name is `422`, the author and a blocked account are left out); the tagged account takes its own tag off with `DELETE` (`404` when it has none); another viewer sees only looks whose designer the D72 discovery rule lets them find (§2.3) |
| `POST/DELETE /posts/{id}/repost` **[Built 2026-12-05]** | Repost after comment (C43): idempotent toggle, any signed-in account, on a post or a Reel that is `ready` and visible to the caller (`404 not_found` otherwise, as for a block); answers `{reposted, repost_count}`. A story, an ad serve, a message and a live have no repost route, and a sponsored card carries no control, so the app never calls it from one; a `serve_id` is never accepted here. No notification is sent (D82 has no repost kind) |
| `GET /profiles/{username}/reposts?cursor` **[Built 2026-12-05]** | the account's Reposts tab: posts and Reels it reposted, newest repost first, as tiles; another viewer sees only looks whose designer the D72 discovery rule lets them find (§2.3) |
| `GET /posts/{id}` · `GET /posts/{id}/comments` **[Built 2026-12-07]** | readable without a session, so a shared `/p/{id}` link opens for a visitor who is not signed in. A reader without a session gets only a post anyone may read: ready, not hidden by moderation, its author active, not deleting the account and not private; any other post (deleted, hidden, a private account's, not ready) is `404 not_found`, with no hint of which. The answer carries no viewer state (`liked`, `saved`, `reposted` and each comment's `liked` are `false`), is `Cache-Control: no-store` (media URLs are signed), and the read runs in a read-only transaction that sees no private row. Counted per caller address, not per account: `429 rate_limited` (`Retry-After`) past 120 a minute, shared by both reads. A request that carries a bad or expired credential is still `401`, as for the event page. Every other post route, and every write, still needs a session |
| `GET/POST /posts/{id}/comments` | comments (≤ 500 chars); `POST` takes `{body, parent_id?}`: a reply names a comment of the same post and is stored under its top-level comment (`404` otherwise); each comment carries `parent_id`, `like_count` and `liked` **[Built 2026-12-06]** |
| `POST/DELETE /comments/{id}/like` | idempotent toggle on a comment of a post the caller can see; answers the comment as the caller now sees it **[Built 2026-12-06]** |
| `POST /posts/{id}/share` | counts one share per account and post (the share sheet opened to copy or send the link); answers `{share_count}`; a post carries `share_count` **[Built 2026-12-06]** |
| `like_count`, `comment_count`, `save_count`, `share_count` | on every post, feed card, saved item, profile tile, Reel and replay the API returns, read from the post's own counters (moved in the transaction of the like, save, comment or share row, S-10); `repost_count` rides with them on a Reel, a replay and a feed card; a save by the caller shows in `saved` and in `save_count` together **[Built 2026-12-06]** |
| `POST/DELETE /follows/{designer}` | follow a designer (idempotent) |
| `GET /profiles/{username}` · `/posts` · `/followers` · `/following` | public profiles with derived counts (a regular user's `account` carries `bio`, `location` for the owner only, `followers_count` 0, `following_count` and `posts_count` 0); the profile, `/posts`, `/followers` and `/following` share one visibility rule: `404` for a missing, suspended or blocked profile, otherwise `200`, with an empty `items` for a profile with nothing to list (a regular user has no posts and no followers); a stranger reads a designer's city only (nothing for a 13 to 17 account or one with no age band, nothing for a regular account), and the full `location` only the owner reads; another account's `/followers` and `/following` list only accounts the D72 discovery rule lets the viewer find; the owner sees the whole list |
| `GET /designers?q=` · `GET /designers/suggested` | designer search and suggestions; search follows the D72 discovery rule (§2.3); suggestions leave out every 13 to 17 or unknown-age designer |
| `POST /reports` · `POST/DELETE /blocks/{account}` | reports on `post \| comment \| account \| story \| reel \| live \| event \| message \| conversation \| ad` (`{subject_kind, subject_id, reason, detail?}`; `404 not_found` for what the reporter cannot see; a second report on the same subject from the same account is the same report; `live_comment:{id}` reports a chat message; an ad is reported by campaign, creative or serve id; `429` past 20 an hour); silent blocks (`{account}` is a username or an id); `POST /blocks/{account}` takes an optional `{from_kind, from_id}` naming the content the block was made from, and a new block files one `blocked` row in the staff queue (flows/trust-safety.md §3) |
| `GET /me/under-review` · `GET /me/under-review/{id}` · `POST /me/restriction/review` **[Built 2026-12-06]** | Under Review and Messaging Restricted: the caller's own items held for a person (a photo sent for review, a story hidden by reports) as `{items: [{id, kind, title, posted_at, thumb_url, step, steps}]}`, one by id (`404 not_found` for anyone else's); Ask for Review on a restriction files one open `appeal` report on the account (`409 not_restricted` when none runs) |
| `GET /moderation/queue` · `POST /moderation/reports/{id}/action` | staff: queue (`?subject_kind=`; open reports one row per subject, and one more for its block signals, each with `report_count`, `due_at`, `source`, `preview` (a message or conversation report's held lines, and `conversation_kind` on a conversation report), `evidence_hold_until`, child safety (`minor_safety`) rows first, then sorted by the D86 target then count; the answered ones follow as the audit trail); action `hide_post \| hide_story \| hide_event \| cut_live \| pause_ad \| restrict_messaging` (`days` 7 or 30) `\| suspend_account \| remove_message \| remove_member \| dismiss`, and `approve_upload` on an appeal; `remove_message` on a message report removes that message, on a conversation report the held messages in `message_ids` (at most 20); a conversation report (a chat or a group) names the member `restrict_messaging`, `suspend_account` and `remove_member` (groups only) act on in `account` (an id or username of someone who is or was a member); a live chat message report (`live_comment:{id}`) takes `hide_post`, never `cut_live`; one action settles every open report on the subject (a block signal only the block signals), and dismissing another report never dismisses a `minor_safety` one; `409 already_actioned`, `409 live_not_open` |

The upload gate (ruling C25, [flows/upload-gate.md](flows/upload-gate.md)) sits in front of post media, thread attachments and the two measurement photos: `POST /uploads` answers a refused photo with `422 refused_not_fashion \| refused_unsure \| refused_unsafe` (`details {outcome, index, decision_id}`, plus `appeal_token` when unsure) and stores nothing; a slow or absent gate is `503 service_unavailable` with `details.reason: moderation_unavailable`, never an allow; the two measurement photos get the safety check only and an unsafe one is `422 refused_unsafe` with `details.pose`, never held; a deployment with no moderation service at all (`uploads_images` off in `GET /capabilities`) answers every upload, the measurement photos included, with `503 capability_unavailable` before reading the body, and `POST /me/sessions` and the retake ticket answer the same.

### 2.4 Orders and money

| Method & path | Purpose |
| --- | --- |
| `POST /posts/{id}/requests` | commission with `{session_id, notes, budget_cents, target_date, delivery}`; the snapshot freezes server-side; `409 post_unavailable` before the designer's KYC or when neither the post nor its designer's profile country names a currency (the request is quoted in the post's currency, else the designer's own), `409 duplicate_request`, `429` past 10 open; `Idempotency-Key` honored |
| `GET /requests?role=customer\|designer` · `GET /requests/{id}` | party only |
| `POST /requests/{id}/quote` · `/decline` · `/status` | designer: quote (requote while quoted), decline with a reason, `in_progress` \| `shipped` |
| `POST /requests/{id}/cancel` · `/confirm-delivery` · `/dispute` | customer: withdraw or reject the quote, confirm (releases the payout), dispute (either party) |
| `POST /requests/{id}/pay` | starts the hosted checkout, Paystack for the currencies it takes and Stripe for the rest: the order (still `quoted`) with `checkout {provider, reference, amount_cents, currency, email, public_key, url}`; `url` is the provider's hosted page (Stripe Checkout, or Paystack's initialize page) and is absent for Paystack's inline popup; `503 provider_unavailable` when no provider has a key, `502` when Stripe refuses the session |
| `POST /requests/{id}/verify-payment` | customer session; body `{reference}`. Verifies the pending current `apr_` reference from the backend (a Stripe checkout reads its Checkout Session, and may be polled every 2 seconds). `200 {status: pending\|verification_started}`; `404 not_found` for another customer's order, `409 payment_not_pending\|payment_reference_mismatch`, `422 validation_failed`, `429 rate_limited`, or `502 provider_unavailable`. A `verification_started` result is settled asynchronously through the same payment decision path as a webhook. |
| `GET/POST /requests/{id}/messages` · `POST /requests/{id}/attachments/tickets` | thread (≤ 1000 chars); image attachments upload through a ticket and are referenced by `image_url` |
| `GET /moderation/disputes` | staff: orders under dispute with who disputed, why, and the held payment |
| `POST /moderation/requests/{id}/resolve` | staff: resolve a dispute `{outcome: delivered \| refunded \| partial_refund, refund_cents?}`; `partial_refund` gives `refund_cents` (more than 0, less than the payment) back to the shopper and releases the rest less the fee; `409 under_dispute` when the shopper confirms a disputed order |
| `POST /requests/{id}/review` · `/review-photos/tickets {count 1-3}` | shopper of a delivered, paid order, once: `{rating 1-5, body 1-1000, photo_ids ≤ 3}`; photos upload through the ticket and are referenced by id; `409 not_delivered \| not_a_buyer \| already_reviewed` |
| `POST /reviews/{id}/reply` | the designer's one reply `{body}`; `409 already_replied` |
| `GET /profiles/{username}/reviews` · `GET /posts/{id}/reviews` | `{summary {average, count, stars[5]}, items, next_cursor}`; the profile also carries `rating`; report one with `POST /reports` kind `review`, staff action `hide_review` |
| `POST /designer-profile` | enable a designer profile |
| `POST /designer/payout-account` (`/resolve` is the same) · `GET /designer/payout-account` | submit a bank account `{bank_code, account_number}` (`202`, `kyc_state: pending`), then poll until `verified` or a `reason` (`name_mismatch`, `account_invalid`); the account reads `{provider_ref, bank_code, bank_name, account_last4, kyc_state, account_name?, reason?}`; the country is the designer's own profile country: `422 payout_country_missing` when the profile names none, `422 payout_country_unavailable` (`details.country`) where payouts cannot be completed; the bank must be one `GET /designer/banks` lists, else `422`, and the stored `bank_name` is the provider's |
| `GET /designer/banks` | designer: `{country, available, items: [{code, name, country}]}` for the designer's own profile country (ISO 3166, `""` when the profile names none); `available` is whether a payout account can be added there end to end today (Nigeria: a 10-digit account the provider's Nigerian check resolves), and `items` are the provider's (Paystack) banks there, by name, empty when unavailable; without a provider key a server off Cloud Run (the local stack) lists its seeded banks, and one on Cloud Run answers `503 payouts_unavailable` |
| `GET /designer/earnings` | balance, pending escrow, payouts and fee lines |
| `GET/POST /designer/clients` · `GET/PATCH/DELETE /designer/clients/{id}` | designer's client book (R21), visible to its designer only (`404` for anyone else's, `403 designer_profile_required` for a non-designer): `q` matches name or contact, `sort` is `name`, `measured`, `orders` or `added`; a client is `{name, contact, notes, template, origin, share, measured_at, session_count, order_count}` and its detail adds `latest` (newest value per measure), `sessions` (each `source: tailor \| shared`, with `input_weight_kg`) and `orders` with the caller |
| `POST /designer/clients/{id}/sessions` | measure a client: `{method: "manual", measurements}` or `{input_height_cm, input_weight_kg?}` (capture on the client's behalf, same ticket flow and checks as `POST /me/sessions`, R38); save, retake, correct and delete use `/sessions/{id}` |
| `POST/DELETE /designer/clients/{id}/share` | ask an adult account (by `username`) to share measurements; end or withdraw the link |
| `GET/POST /me/measurement-shares` · `POST /me/measurement-shares/{id}/accept` · `DELETE /me/measurement-shares/{id}` | the client's side (R5): list requests and shares, share with a designer `{designer}` (adds the caller to that designer's book; `403 minor_cannot_share` until the account answers the age question; a 13 to 17 account shares once its parent approved it, and a held one gets `403 parent_consent_pending`), accept a request, decline or revoke. A designer may ask a 13 to 17 account: the request stays `pending` on both sides without telling the teen and without showing the designer the teen's name or picture (a held teen reads it through `GET /me/measurement-shares`; the teen is told once the parent approves; a teen whose parent declined reads as `422` no such account) and the teen accepts once the parent approves; a parent's decline or withdrawal, a new 13 to 17 answer and an expired link end it (`declined`, or `revoked` for a running share) (R51). A designer reads a client's saved sessions live through an active share only; revoking ends the reads at once. Erasing the client's account removes the book entries it made |
| `GET /notifications` · `POST /notifications/read` | activity list (90 days); mark read (`{ids}` or all). A client whose `buy_promotion` is off (a store build sends `X-Apparule-Store`) reads an approved, unpaid ad's note without "Pay to start it" and an ended ad's refund note without its amount (`Vary: X-Apparule-Store`); the push carries the same line (`push_text` in `notifications.created`), the email the full one. Kind `report_update` (payload the report id, no actor) tells a reporter what staff decided on their report (flows/trust-safety.md §1) |
| `POST /webhooks/payments` | Paystack events; `200` once stored |

### 2.5 Realtime and the shared rules of the social set **[Contracted 2026-12-05]**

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
| 503 | `capability_unavailable` (`details.capability: uploads_images \| uploads_video \| reels \| ads_media \| live \| buy_promotion`) | the deployment does not run that part (api/moderation, video, api/media, a live provider); not retried, `GET /capabilities` says so up front | deploy-runbook.md |
| 403 | `forbidden` (`details.reason: age_band \| designer_required \| strike \| parent_consent_pending \| consent_self`) | a rule of D65 or D72 says no, or a 13 to 17 account waits for its parent's approval | flows/trust-safety.md §3 |
| 409 | `messaging_unavailable` | any reason a message cannot be sent or a conversation created (blocked either way, a minor's rule, the one-message request rule is `request_pending`): one code for all, so it never shows a block | flows/trust-safety.md §4 |
| 409 | `request_pending` | the sender already has a message waiting in a Requests folder | flows/trust-safety.md §4 |
| 409 | `conversation_full` | a group past 32 members | §2.8 |
| 410 | `story_expired` | the story's 24 hours are over | §2.6 |
| 422 | `video_too_short` · `video_too_long` | a Reel under 3 s or over 20 s, a story video over 15 s (`details.max_seconds`) | flows/upload-gate.md §6 |
| 409 | `live_already_active` · `stream_not_ready` | the host has a live stream open; start before the encoder connected | §2.9 |
| 410 | `live_ended` | joining an ended or cut stream | §2.9 |
| 422 | `event_in_past` | an event that starts or ends before now | §2.9 |
| 422 | `budget_too_low` (`details.min_budget_minor`) · `currency_unsupported` · `audience_invalid` | campaign validation | flows/ads.md §7 |
| 409 | `campaign_not_editable` · `campaign_not_approved` | an edit or a payment in the wrong status | flows/ads.md §7 |
| 409 | `live_not_ended` · `recording_unavailable` · `event_not_draft` · `slug_taken` | a summary or replay before the end, a deleted recording, deleting a published event, a duplicate fashion-week slug | §2.9 |
| 409 | `event_cancelled` · `event_ended` | a change or RSVP on a cancelled event, an RSVP after the end | §2.9 |
| 409 | `age_band_locked` | `13_17` raised to `18_plus` by the account | §2.1 |
| 422 | `parent_consent_required` | `13_17` without `parent_consent` | §2.1 |

### 2.6 Stories **[Built 2026-12-05, local stack; see social-contract.md §8]**

| Method & path | Purpose |
| --- | --- |
| `POST /media/tickets` (extended) | `{kind: post \| story \| reel \| ad_creative, count}`; a story takes 1 item, a Reel 1 video; the gate runs on upload exactly as for posts |
| `POST /stories` | `{media_id, audience: followers \| everyone, text_overlay?, look_post_id?}` → `201` story with `expires_at`; `Idempotency-Key` honored; `429 rate_limited` past 30 in 24 h; `403 forbidden` (`age_band`) for `everyone` on a minor or a non-designer; `422 video_too_long` past 15 s |
| `GET /stories/tray?cursor` | the ring row: followed accounts with an unexpired story, unseen first, then newest (an `everyone` story of an account the caller does not follow shows on that profile, not in the tray); each item `{account, unseen, latest_at, has_live}`; own entry first |
| `GET /profiles/{username}/stories` | that account's unexpired stories in order, each with `seen`, `media` (signed URL), `look` (the tagged post, price in its own currency; left off when the viewer may not see the post or the D72 discovery rule does not let them find its designer, §2.3), `expires_at`; `404 not_found` when none or not allowed (blocked, followers only and not following, minor rules) |
| `POST /stories/views` | `{ids: [...]}` (at most 50): marks seen; idempotent; counted for the author only once per viewer |
| `GET /stories/{id}/viewers?cursor` | author only: `{items: [{account, viewed_at, reaction?, replied}], next_cursor}`, newest view first; `reaction` is the quick reaction the viewer sent and `replied` is true when they sent a reply (read from the story-reply messages, which open from the row); `404` for anyone else, and for an expired story |
| `DELETE /stories/{id}` | author; removes it at once and starts the purge |
| `POST /stories/{id}/reply` | `{body? , reaction?}` (a reply or one of 6 quick reactions) → a message in the direct conversation with the author (`kind: story_reply`, `shared_ref.type: story`); the same `messaging_unavailable` and Requests rules as §2.8; `410 story_expired` |

### 2.7 Reels **[Built 2026-12-05, local stack; see social-contract.md §8]**

| Method & path | Purpose |
| --- | --- |
| `POST /media/tickets` (extended) · `POST /posts` (extended) | a Reel's upload is a ticket of `kind: reel` through `api/uploads` (gate, re-encode, `media.uploaded`); then `POST /posts` with `kind: "reel"` and `media: [{media_id, alt_text}]`, exactly one video; the post is created `playback_state: processing` and answers `202` with the post; `403 forbidden` (`designer_required`); a Reel counts against the designer's 20 posts a day |
| `POST /uploads` (clip) | a story, Reel or ad creative clip may carry the text parts `trim_start` and `trim_end` (seconds in the source; only that stretch is kept and the length cap applies to it), `cover_at` (seconds into the kept part; the Reel's poster is that frame) and a `cover` picture part (judged by the gate as a photo, replaces the poster); the original audio is kept as AAC; `422 invalid_clip_edit` for a trim or cover that is not a number or a range under half a second |
| `GET /posts/{id}` (extended) | adds `repost_count`, `reposted` (the caller's own repost), `kind`, `duration_ms`, `view_count`, `playback {state: processing \| ready \| failed, manifest_url, poster_url, error_code}`; `manifest_url` is a short-lived signed CDN prefix URL, absent until `ready`; a post not `ready` is `404` to everyone but its author |
| `GET /reels?cursor&limit` | For You: ranked Reels from the signed-in account's follows and affinity plus a recency floor, a frozen 24 h snapshot like `/feed`; items are posts with `playback`; follows the D72 discovery rule (§2.3) |
| `GET /reels/following?cursor&limit` | Reels from followed designers, newest first, plus Reels reposted by followed accounts with `reposted_by` as in `GET /feed` (C43); follows the D72 discovery rule (§2.3) |
| `GET /profiles/{username}/reels?cursor` | a designer's Reels grid |
| `POST /posts/{id}/views` | `{views: [{post_id, watched_ms}]}` batched by the client; the Reel's own stored length decides what qualifies, never a length the client sends; every post in the batch is checked for visibility and blocks (at most 20 a call; the path id is the first post, kept for the one-post case); counts a qualifying view once per account per 24 h; `204` always, so a client never learns the rule |

Likes, saves, comments, shares, requests ("Request this look") and reports are the existing post endpoints.

### 2.8 Messages **[Built 2026-12-05]**

| Method & path | Purpose |
| --- | --- |
| `GET /inbox?folder=primary\|requests&cursor` | `{items, next_cursor}`: conversations and order threads together, newest first; each `{kind: direct \| group \| order, id, title, participants, last_message {preview, at}, unread, muted}`; `requests` lists `requested` conversations; an order thread's `id` is the request id and opens the order; a row of kind `order` carries `order {request_id, order_number, thumb_url, status, status_label, price {amount_minor, currency}}`, the order card (garment thumbnail, status badge, price, View Order), which exists only on order rows and in the order thread and never in a direct conversation (D71) |
| `GET /inbox/unread` | `{primary, requests}` counts, for the badge |
| `GET /inbox/recipients?q&cursor` | people the caller may message (New Message, New Group): `q` empty lists people they follow; a blocked account, and for a minor an account the rules of D72 refuse, is never listed; only an account that answered 13 to 17 finds a 13 to 17 account, or one with no age band, by name |
| `POST /conversations` | `{members: [account_id,...], title?, message?}`: one other member is direct (idempotent by pair: the existing conversation is returned with `200`), two to thirty-one others is a group (`201`); `409 messaging_unavailable`; `409 conversation_full`; `429 rate_limited` |
| `GET /conversations/{id}` | members, title, mute state, `request {from, state}` when the caller is the recipient of a request |
| `PATCH /conversations/{id}` | `{title?, muted_until?}` (title: group owner) |
| `GET /conversations/{id}/messages?before=\|after=&limit` | `before` pages older (newest first), `after` catches up (oldest first); default 50, max 100 |
| `POST /conversations/{id}/messages` | `{kind, body?, media_id? or media_ids? (up to 10 photos), shared_ref?, reply_to_id?}`; the message carries `attachments [{id, url}]` and, for a reply, `reply_to {id, sender, kind, preview, deleted}`; `Idempotency-Key` is the client's message id: the same key and payload returns the same message; `409 messaging_unavailable` · `409 request_pending` · `413`/`422` from the gate for an image; `429 rate_limited` |
| `DELETE /conversations/{id}/messages/{message_id}` | sender: delete for everyone (tombstone); `204` |
| `PUT /conversations/{id}/messages/{message_id}/reaction` · `DELETE …/reaction` **[Built 2026-12-06]** | one reaction per member on a message: `{emoji}` is one of `❤️ 😂 😮 😍 👏 🔥 😢 🙌` (`422` otherwise), `204`; a message carries `reactions [{emoji, count}]` and the reader's own `my_reaction`; `404` for a stranger, a deleted message or a system line |
| `POST /conversations/{id}/read` | `{message_id}`: the read marker, monotonic |
| `POST /conversations/{id}/accept` · `POST /conversations/{id}/decline` | recipient of a request: accept moves it to Primary; decline hides it and mutes that sender for 30 days |
| `POST /conversations/{id}/members` · `DELETE /conversations/{id}/members/{account}` | group: the owner adds (`409 messaging_unavailable` per rule) or removes; any member may remove themself (leave) |
| `POST /conversations/{id}/attachments/tickets` | `{count: 1..10}` → a ticket for that many images through the `attachment` gate kind; the message then carries `media_ids` |
| `GET /blocks?cursor` | the caller's blocked accounts **[Built 2026-12-05]** ( `POST/DELETE /blocks/{account}` exist); owned by the safety and feed glue domain |

Dated defaults of the build (5 Dec 2026), each changed by saying so:

- Someone counts as known to the recipient when the recipient follows them or they share an order (either role, any status); a first message from anyone else is a request. A group add follows the same test: a follower joins at once, anyone else sees the group in Requests (accept joins; decline, or leaving the group while it is still a request, mutes the adder for 30 days), and a minor takes no group from someone they do not follow.
- A request holds one message from its sender until accepted (`request_pending`); declining hides it and mutes the sender 30 days, and the sender's next try still answers `request_pending`, at every limit (a pending request, a mute and a declined chat answer alike before the day's and the hour's caps are read, for a direct chat, a group add, a message and a story reply), and the sender's own reads keep the person as a request waiting (the inbox title and participants, `members[]` with `state: requested`, no line in a group when someone leaves a request). After the 30 days one more message, or a story reply, re-asks. A reply by the recipient accepts; so does sending after hiding.
- Requests folder: an image has no `image_url` and a link in text, in a group name or in a sender's display name (the inbox title and the "wants to message you" notification) reads `[link removed]` until accepted (so do a name and a username in `participants`, `members`, `request.from`, a message's `sender` and a notification's `actor`), whether it is a scheme, an email address, an IP address, a bare host in any script, or one dressed with any default-ignorable code point (a format character, a variation selector of any plane, a Hangul filler, a Khmer inherent vowel) or a look-alike dot; the sender sees their own message unchanged.
- A direct conversation with an account the caller blocked is gone for the caller (`404`) and locked for the blocked side (`locked: true`, every send `409 messaging_unavailable`). An unknown, suspended or deleted account answers `messaging_unavailable` too.
- A restricted sender (`restrict_messaging`) can start no conversation and write only where every other active member follows them.
- Message limits are counted in Postgres: 30 a minute, 20 new conversations a day, 10 an hour to accounts that do not follow the sender, the same text to more than 10 such accounts an hour; a group counts each person it puts in Requests as a new conversation with a stranger (the same person in two groups counts twice, and a direct message to a stranger counts toward the same cap of 10), holds one request per person, direct or group, until it is answered, answers someone who muted the sender as a request still waiting (`409 request_pending`, so a mute never shows, for a group and a direct message alike), holds a person the sender had removed, or who left, from being reached again for an hour by a group add, a direct message, a story reply or a message into a hidden chat, and from being added again by a new owner of the group inside the hour of their leaving whoever added them (`429`), answers a re-add by a new owner of someone who muted the account that first added them as a request still waiting (`409 request_pending`; the member row keeps its first adder), answers a story reply to someone who muted or declined the sender as a request still waiting (`409 request_pending`, and a story reply reopens a declined chat as a message does once the mute has lapsed), takes the sender's checks one request at a time (an advisory lock on the sender and the stranger), so parallel calls cannot pass a cap or a second request together, and lets its sender write one message until each such person accepts (`409 request_pending`), also after the person was removed and added again. Flagging at 25 for staff review is not built.
- Group lines (`system`, no sender): created, added, removed, left, renamed. A member sees messages from when they joined to when they left (in the database too), and may erase their own earlier message after they left or were removed. When the owner leaves the longest-standing member becomes owner.
- The Inbox lists a direct conversation once it has a message; an order row carries unread as its unread order notifications; `GET /inbox/unread` counts rows with something unread. Pings are published to Redis `rt:acct:<account>`, `{"t":"inbox.updated","conversation_id","message_id"}` only.
- `POST /realtime/ticket` answers `503 realtime_unavailable` while `REALTIME_URL` is unset; the ticket is `ws1.<claims>.<signature>` signed with the upload key and recorded in `ws_ticket`. `api/realtime` is not built.
- A story reply is `SendDirect` in `api/common` (kinds `story_reply`, optional `reaction`); `POST /stories/{id}/reply` calls it. A story's audience is one rule on every route (a reply, a report, a share into a chat and its `available` flag in a chat): followers only, or everyone for an author who is 18 and over, so an author who lowered their band is followers only for each of them (`404` or `422`).
- Answers to a request (accept, decline, leave, remove, a reply to a request) run one at a time on the same member row: parallel calls answer `404` or `409` and never `500`. Row-level security lets an owner insert a first request only for an account that has not muted or blocked them (and a minor only in a direct chat from a minor), and the guard trigger lets no one change `added_by`.

### 2.9 Live and events **[Built 2026-12-05]**

Settled where the contract was silent: [social-contract.md](social-contract.md) §6. New codes: `409 event_cancelled`, `409 event_ended`.

| Method & path | Purpose |
| --- | --- |
| `GET /live?cursor` | `{now: [...], upcoming: [...], replays: [...]}` for the Live ring and the Discover Runways and events section (C43); live items carry `viewers`, `host`, `event`, `cover`, `followed` (the caller follows the host: the app puts those first in the story row as the Live ring) |
| `POST /live` | host (a designer of 18 and over, no open strike and no live suspension: else `403 forbidden`): `{title, event_id?, scheduled_at?, cover_media_id?, look_post_id? (one of the host's looks, pinned over the stream), allow_comments? (default true; when false a viewer's comment is `409 comments_off`)}` → `201` with the stream, `status: preparing` (`scheduled` when `scheduled_at` is more than an hour away; the `live_reaper` sweep opens its channel 30 minutes before); `Idempotency-Key` honored; `409 live_already_active` |
| `POST /live/{id}/ingest` | host: the encoder address and key `{url, stream_key}`: `202` with `Retry-After` while `api/media` opens the channel (`live.state: channel_ready`), then `200` once (the sealed key is read and cleared); a second call after a `200` issues a new key and the old one stops working; `410 live_ended` |
| `POST /live/{id}/start` | host: `409 stream_not_ready` until the provider sees the encoder; then `status: live` |
| `POST /live/{id}/end` | host; the same effect as 5 minutes without ingest or the 4-hour cap |
| `GET /live/{id}` | `{status, host, title, viewers, event, comments_slow_mode_s}` (`playback {manifest_url}` only for the host and staff; a viewer gets it from `join`); `410 live_ended` for a joiner of an ended or cut stream (the summary stays with the host) |
| `POST /live/{id}/reactions` | `{kind: heart \| applause \| fire, count?: 1-20}` → `204`; the running totals by kind come back as `reactions` on `GET /live/{id}` while the stream is live (the app polls them until `api/realtime` exists); the room's total is stored as `heart_count` at the end |
| `GET /live/{id}/summary` | host only, once `ended` or `cut` (`409 live_not_ended` before): `{duration_s, peak_viewers, unique_viewers, comment_count, heart_count, new_followers (people who followed the host while it ran), replay {state, post_id}}`; a cut shows no reason (it is internal) |
| `POST /live/{id}/replay` | host: publishes the stream's recording as a `replay` post (a Reel kind) after transcode and gate; `202` with the post, `playback_state: processing`; `409 recording_unavailable` (a cut stream's recording is deleted unless a report holds it) |
| `POST /live/{id}/join` | counts the viewer once and answers `{playback {manifest_url}}`; any signed-in account may watch, a blocked one gets `404 not_found` |
| `GET /live/{id}/comments?after=&limit` · `POST /live/{id}/comments` | `{body ≤ 200}`; slow mode default 3 s a person; `429 rate_limited` |
| `POST /live/{id}/pin` · `POST /live/{id}/slow-mode` | host: `{comment_id}`; `{seconds: 0..30}` |
| `GET /events?mine=1&cursor` | the caller's own events (`mine=true` also works): those they host as organiser or designer, or made as staff, in every status (draft, published, cancelled, past), latest start first; one hidden by moderation shows to staff only; the same page shape |
| `GET /events?from&to&fashion_week&city&q&cursor` | published events, soonest first; an event whose host the D72 discovery rule does not let the viewer find is left out (§2.3); its page still opens by link |
| `POST /events` | host or staff: `{kind, title, description, starts_at, ends_at, timezone, venue?, online, fashion_week?, cover_media_id?}` → `201` draft; `PATCH /events/{id}` (`status: published \| cancelled` included); `DELETE /events/{id}` while a draft (`409 event_not_draft` after); `422 event_in_past`; `venue` is refused for a minor (D72) |
| `GET /events/{id}` · `GET /events/{id}.ics` | the page (counts, the caller's RSVP, the stream if any); a calendar file. A draft is `404` to everyone but its host |
| `POST /events/{id}/rsvp` · `DELETE /events/{id}/rsvp` | `{state: going \| interested, remind?}`; idempotent |
| `GET /events/{id}/attendees?state=going\|interested&cursor` | host only: the guest list; each row says whether the host follows that designer and carries the guest's `city` only for an account aged 18 and over (the profile's rule); `GET /events/{id}` carries `is_host` and `host_followed` for the reader |
| `GET /fashion-weeks` · `GET /fashion-weeks/{slug}` | the hub and one week's events by day, each week with a signed `cover_url` (null until staff add one); an empty list until staff enter rows (D74); a week's events follow the D72 discovery rule, and a signed-out visitor sees only events with an 18 or older host or none |
| `PUT /me/roles/{role}` · `DELETE /me/roles/{role}` | `role` is `organiser` or `model`; idempotent; answers `{roles}` (also on `GET /me`). `organiser` needs age band 18 and over (`403 forbidden`, `details.reason: age_band`); `model` is open to any band, but a minor's model profile is never listed or bookable |
| Organiser events | an organiser (18 and over), a designer or staff may `POST /events` (`403 organiser_required` otherwise); the host is the organiser (`host.is_designer: false`); `GET /events` and `GET /events/{id}` add `ticketing {from_minor, currency, sold_out, has_tiers}` (null when no tiers), `lineup [PersonRef]` (accepted invitees) and `my_invite {id, state}` (null unless the reader was invited). `POST /live` takes a designer or an organiser of 18 and over (`403 host_required` for anyone else, `age_band` under 18); an organiser's stream has no replay post |
| `GET /events/{id}/ticket-tiers` · `POST /events/{id}/ticket-tiers` · `PATCH /ticket-tiers/{tid}` · `DELETE /ticket-tiers/{tid}` | the list is public for a published event; the host (or staff) writes `{name ≤ 60, price_minor ≥ 0, currency, quantity 1..100000}`; a tier answers `{id, event_id, name, price_minor, currency, quantity, sold, remaining}`; once `sold > 0` the price and currency are fixed and the tier cannot be deleted (`409 tier_sold`); at most 10 tiers |
| `POST /events/{id}/tickets/checkout` | `{tier_id, quantity 1..6}` + `Idempotency-Key` → `201 {order {id, status, quantity, amount_minor, currency, reference, tier}, checkout {provider: free \| paystack \| stripe, url}, tickets}`; a free tier is `paid` at once with `tickets`; a paid tier opens the provider's hosted checkout by the tier's currency, as an order does (Paystack for the currencies it takes, Stripe for the rest, whichever is configured when only one is; `503 provider_unavailable` when neither) and holds its seats for 30 minutes; `409 sold_out` when the seats are not there (the tier row is locked, so a tier never oversells), `409 event_cancelled \| event_ended` |
| `POST /ticket-orders/{id}/verify-payment` | buyer only; `{reference?}` → `{order, tickets}`; the order's provider is asked from here (Paystack by reference, Stripe by its Checkout Session) and a paid charge of the order's amount and currency settles it once (`409 payment_amount_mismatch` otherwise); the signed Paystack and Stripe webhooks settle `tkt_` references the same way |
| `GET /me/tickets` · `GET /events/{id}/sales` | the caller's tickets `{ticket {id, code}, order, event}`, newest first; the host's totals `{sold, gross_minor, currency, by_tier}` |
| `POST /events/{id}/invites` · `GET /events/{id}/invites` · `DELETE /event-invites/{id}` | host only (the event published): `{username? \| designer_id?, message?}` → `201` invite; the invitee must be a designer the host may find (`422` otherwise), `409 already_invited`; `DELETE` withdraws a pending invite (`409 invite_not_pending`) |
| `GET /me/event-invites?state=pending\|accepted\|declined` · `POST /event-invites/{id}/accept` · `POST /event-invites/{id}/decline` | the invitee's list `{id, state, message, event {id, title, starts_at, cover_url, host}, created_at}`; answering a pending invite once (`409 invite_not_pending`); accepting adds the designer to the event's `lineup` and tells the host |
| `GET /me/model-profile` · `PUT /me/model-profile` | the model role is needed (`403 model_required`); `PUT` replaces `{headline ≤ 80, bio ≤ 600, height_cm 120..230, sizes {bust_cm, waist_cm, hip_cm, shoe_eu, dress}, city, bookable, rate_note}` |
| `POST /me/model-profile/portfolio` · `DELETE /me/model-profile/portfolio/{id}` | `{kind: walk \| shoot, title, occurred_on, event_id?, media_id?}`; `media_id` is an `event_cover` upload of the caller's; at most 100 items |
| `GET /models?city&q&cursor` · `GET /models/{username}` · `GET /models/{username}/tagged-posts` | discovery of adult models (minors, suspended accounts and blocked pairs are left out; a model who is not bookable is listed with `bookable: false`); the page is `{person, headline, bio, height_cm, sizes, city, bookable, rate_note, walks_count, shoots_count, portfolio, tagged_posts_count, my_booking_open}`; a minor's page is `404` to everyone but the minor; the looks that tag the model are a page of feed items |
| `POST /models/{username}/bookings` · `GET /me/bookings?as=model\|requester&state` | designer or organiser of 18 and over (`403 booker_required`, `age_band`) → `{starts_on, ends_on?, event_id?, note?, rate_offer_minor?, currency?}` + `Idempotency-Key`; `409 date_taken` over an accepted booking, `409 already_requested`, `409 not_bookable`; the list is `{id, state, starts_on, ends_on, note, rate_offer_minor, currency, model, requester, event}` |
| `POST /bookings/{id}/accept` · `/decline` · `/cancel` | the model accepts or declines a pending booking (accepting re-checks the dates); the model or the requester cancels a pending or accepted one; the other side is notified |
| `PUT /posts/{id}/model-tags` · `DELETE /posts/{id}/model-tags/me` | the look's designer replaces the models tagged on it `{usernames}` (at most 5; each holds the model role, is an adult and not blocked); every post carries `model_tags [PersonRef]`; a tagged model removes their own tag. Model tags are `post_tag` rows flagged `model`, so a tagged model's `GET /profiles/{username}/tagged` lists the look as well |
| `POST /moderation/live/{id}/cut` | staff: end a stream now; the reason is internal |
| `POST /staff/fashion-weeks` · `PATCH /staff/fashion-weeks/{id}` | staff entry from the research, with `cover_media_id?` (an `event_cover` upload; `409 slug_taken`) |

### 2.10 Ads **[Built 2026-12-05]**

Flow, states and rules: [flows/ads.md](flows/ads.md). Advertisers are designer profiles (D65). Every amount is `{amount_minor, currency}`.

| Method & path | Purpose |
| --- | --- |
| `GET /ads/rate-card?currency=&region=` | placements, price per 1,000, the minimum budget, supported currencies and the provider each routes to; with no `currency`, the currency of the advertiser's profile country when ads are priced in it, else that of `region` (the caller's own region, ISO 3166), else an empty `currency`, no placements and a `min_budget_minor` of 0 with the supported currencies to choose from: no currency is assumed and none is refused |
| `POST /ads/estimate` | `{placements, audience, budget_minor, currency, starts_at, ends_at}` → `{impressions {low, high}, reach {low, high}, cpm_minor, vat, total_minor}`; a reach under 1,000 answers `{under: 1000}` |
| `POST /ads/audience-size` | `{audience}` → `{about}` (rounded to 100) or `{under: 1000}` for an audience under 1,000 people (D78); 60 a minute with the estimates |
| `POST /ads/campaigns` | create a draft: `{name, creative {kind: promoted_post, post_id} \| {kind: story_ad, media_id, headline, cta}, placements, audience, currency, budget_minor, daily_cap_minor?, frequency_cap_per_day?, starts_at, ends_at}`; `Idempotency-Key`; `422 budget_too_low`, `currency_unsupported`, `audience_invalid` |
| `GET /ads/campaigns?status&cursor` · `GET /ads/campaigns/{id}` | the advertiser's own only |
| `PATCH /ads/campaigns/{id}` | a draft: any field; a live campaign: `name`, `ends_at` (later), `budget_minor` (higher, via a top-up charge); an audience or creative edit pauses delivery and re-enters review (D79); `409 campaign_not_editable` |
| `POST /ads/campaigns/{id}/submit` | `draft` → `in_review`; answers with the review state |
| `POST /ads/campaigns/{id}/pay` | a store build whose store may not sell promotion (`X-Apparule-Store` not in `PROMOTION_PURCHASE_STORES`) is refused first, `503 capability_unavailable` with `details.capability: buy_promotion`, and nothing is charged; after `approved` only (`409 campaign_not_approved`): the same shape as `/requests/{id}/pay`: the campaign with `checkout {provider, reference, amount_minor (budget plus VAT), budget_minor, vat {rate_bps, amount_minor, reason}, currency, email, public_key, url}`; `url` is the provider's hosted page (Stripe Checkout, or Paystack's initialize page); `Idempotency-Key`; `502 provider_unavailable` when the currency's provider has no key |
| `POST /ads/campaigns/{id}/verify-payment` | `{reference}`: as `/requests/{id}/verify-payment` |
| `POST /ads/campaigns/{id}/appeal` | Ask for Another Look: a rejected ad the system refused goes to the staff queue unchanged (24 h) and staff decide as for an unsure ad; one a person refused answers `409 campaign_not_editable` and is edited (`PATCH`, back to a draft) and submitted again |
| `POST /ads/campaigns/{id}/pause` · `/resume` · `/end` · `/cancel` | `end` stops now; `cancel` is for an approved campaign that has not run (a payment made is refunded); both refund the unspent remainder within 1 business day through `ads.refund_requested` |
| `DELETE /ads/campaigns/{id}` | a draft only |
| `GET /ads/campaigns/{id}/report?from&to&breakdown=day\|placement` | impressions, reach, clicks, CTR, spend, remaining, average frequency, from `AD_ROLLUP` |
| `GET /ads/receipts` · `GET /ads/receipts/{id}` | receipts; a signed PDF URL (15 minutes) |
| `GET /ads/preferences` · `PUT /ads/preferences` | `{use_follows, use_location}`, both on by default: the Ad Why controls; off drops who the viewer follows, or where they are, from the targeting that picks them |
| `POST /ads/events` | `{events: [{serve_id, kind: impression \| click, at}]}` (at most 50): a `serve_id` counts once; `204` |
| `POST /ads/serves/{serve_id}/hide` · `GET /ads/serves/{serve_id}/why` · `POST /reports` (`subject_kind: ad`) | Hide this ad (`{reason}`), Why am I seeing this (`{reasons: [...]}` in plain words, region, interest or "you follow this designer"), and report |
| `GET /moderation/queue` (extended) | gains the subject `ad`; `POST /moderation/ads/{creative_id}/decision` `{outcome: approve \| reject, reason}` |

Sponsored items inside `GET /feed` and `GET /stories/tray` carry `sponsored {serve_id, label: "Sponsored", advertiser, cta, expires_at}` and are never sent to a `13_17` or unknown-age account. `POST /webhooks/payments` also takes Stripe events (`Stripe-Signature`): a paid Checkout Session settles its ad charge (`adc_`) or its order (`apr_`).

### 2.11 Internal routes and seams of the social set **[Contracted 2026-12-05]**

Services never call each other over HTTP except where a stateless check cannot wait on a queue (system-design.md §4.1). Bus events are in [social-contract.md](social-contract.md) §3.

| Route | Caller → service | Purpose |
| --- | --- | --- |
| `POST /provider/events` | Google Pub/Sub push (OIDC) → `api/media` | the Transcoder's or Live Stream API's completion; `api/media` answers on the bus (`media.transcode_result`, `live.state`) |
| `POST /v1/moderate` with `gate_kind: show` | `api/media` → `api/moderation` | one live frame every 10 seconds; `refused_unsafe` stops the channel at once; no answer for 60 seconds also cuts it (existing route, [moderation.verdict](../api/common/contract/moderation.verdict.schema.json)) |
| `POST /v1/ad-policy` | `api/common` → `api/moderation` | the text policy of D79 on a creative's headline, the promoted post's caption and any text on the media; answers `{decision: allowed \| refused \| unsure, reason?, decision_id}` (`reason` one of `misleading`, `prohibited_product`, `text_policy`); `unsure` goes to the staff queue, subject `ad`; unreachable is `503 moderation_unavailable` on submit, never an approval |
| `GET /v1/socket` (WebSocket) | app → `api/realtime` | frames of §2.5; a `ws_ticket` signed by `common` (the upload ticket's pattern) |
| `ads.Slotter` (a Go interface inside `api/common`, no route) | feed and tray handlers → the ads domain | `Slot(ctx, viewer, placement, organicCount) → []Sponsored`: fails closed (empty) for a `13_17` or unknown-age viewer, an advertiser's own view, a blocked pair, an unknown campaign state, or a Redis that cannot count (D77); the feed and the tray only interleave what it returns |


### 2.12 Try On and reference data **[Built 2026-12-07]**

| Method & path | Purpose |
| --- | --- |
| `GET /posts/{id}/try-on` | the look Try On draws for the caller: `{post_id, title, designer, city, fabrics: [{id, name}], colours: [{id, name, tone}], fit_points: [{region, garment_max_cm}], size_label, size_note, lead_days, price: {amount_minor, currency} \| null, render_url, choice: {fabric_id, colour_id, saved_at} \| null}`; `title` falls back to the caption's first line, `lead_days` and `price` are the post's own terms, `render_url` is null until a draped render is stored (`try_on_render` in `GET /capabilities`); `city` is the designer's business city on the profile's rule (an account aged 18 and over; empty for a 13 to 17 account, one with no band or none named); the post's visibility rules (`404` when hidden or blocked) |
| `PUT /posts/{id}/try-on` | the post's designer describes the garment `{title, fabrics, colours, fit_points, size_label, size_note}`: at most 12 fabrics and colours with their own ids (`^[a-z0-9][a-z0-9-]{0,39}$`), `tone` one of `indigo \| rose \| sage \| ivory`, one fit point per region (`bust \| chest \| waist \| hips`, 20 to 300 cm); `403` for anyone else; answers the look |
| `PUT /posts/{id}/try-on/choice` | saves the caller's `{fabric_id, colour_id}` (each one the garment offers, or null), `422` otherwise; answers `{fabric_id, colour_id, saved_at}` |
| `GET /countries` | every ISO 3166 country CLDR names, `{items: [{code, name, currency}]}` by name: the ads audience picker and the app's own currency for the phone's region |
| `GET /fx-rates` | `{base: "NGN", rates: [{currency, per_unit, as_of}]}`: the indicative rates the ads rate card is derived from (`ad_fx_rate`), the base at 1, until the daily rate lands (C37) |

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
- **Social set rate limits** **[Contracted 2026-12-05]** (per account, 429 + `Retry-After`, enforced in `api/common` like engineering.md §3):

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
