# Social set: API contract and build split

> Rulings C37, C38, C47, C60, D64 to D91 (handoff `04-RULINGS.md`), written on 5 Dec 2026 ahead of the code so five builders can work in parallel on the real backend while the app team builds the screens on fakes behind repository interfaces. **[Contracted 2026-12-05]**: the routes, the schema and the events below are fixed; no handler exists yet. The narrative is [api.md](api.md) §2.5 to §2.11, the machine-readable contract is [api/openapi.yaml](api/openapi.yaml) (every social operation carries `x-domain`), the tables are [data-model.md](data-model.md) §7 as `api/common/migrations/0012` to `0052`, the events are `api/common/contract/*.schema.json` with examples.

## 1. The five domains

| Domain | Owns | Migration block | Services touched | Sweeps (system-design.md §6.12) |
| --- | --- | --- | --- | --- |
| **safety-feed-glue** | age band, reports, blocks, evidence hold, reposts, the feed and tray seams, staff queue actions | `0012` to `0019` (used `0012` to `0016`) | `common`, `moderation` | `social_retention` (evidence hold, with messaging and live parts) |
| **stories-reels** | stories, story views and replies, Reels, playback, transcode jobs, view counters | `0020` to `0029` (used `0020` to `0022`) | `common`, `uploads` (video route), `media` | `stories_purge`, `media_resend`, `counters_flush` (views) |
| **messaging** | conversations, requests, groups, messages, realtime ticket and pings, order cards in the Inbox | `0030` to `0039` (used `0030`, `0031`) | `common`, `realtime` | `social_retention` (direct conversations with no member) |
| **live-events** | live streams, ingest, comments, summary, replay, events, RSVPs, fashion weeks, reminders | `0040` to `0049` (used `0040` to `0042`) | `common`, `media`, `moderation` (frames) | `live_reaper`, `event_reminders`, `social_retention` (live comments) |
| **ads** | rate card, campaigns, creatives, review, charge, rollups, spend, refunds, receipts, serving | `0050` to `0059` (used `0050` to `0052`) | `common`, `commerce`, `moderation` (text policy) | `ads_schedule`, `counters_flush` (impressions, `ads.spend_batch`) |

**Migration rules.** A migration number belongs to the block of its domain; a builder takes the next free number in its own block and never one in another block (an unused number is skipped, never reused: the runner applies by file name and records each). The blocks apply in this order and only forward references exist: the glue block first (age band, upload kinds, report subjects, reposts, `app_blocked`), then stories-reels (`post` and `post_media` columns), messaging, live-events (`event` and `live_stream`; `event.live_stream_id` is added by the live migration), ads (the ledger accounts and `ledger_entry.campaign_id`). A change to a table another domain created is made by the glue domain in its block. `0010_app_attest_keys.sql` (on `main`) and `0011_outbox_settled.sql` (on `bugfix/settle-timeout`) are not on this branch; they touch no table used here, so the gap is expected. The set was applied in file order on a clean Postgres 18, and row-level security (conversation members, story viewers, campaign owners, system-only tables) and the ad ledger sum-to-zero were exercised as a non-superuser.

## 2. Routes per domain

### safety-feed-glue (12)
- `GET /feed`
- `POST /reports`
- `POST /blocks/{account}`
- `DELETE /blocks/{account}`
- `GET /moderation/queue`
- `POST /moderation/reports/{id}/action`
- `GET /notifications`
- `PUT /me/age-band`
- `GET /blocks`
- `POST /posts/{id}/repost`
- `DELETE /posts/{id}/repost`
- `GET /profiles/{username}/reposts`

### stories-reels (14)
- `POST /posts`
- `GET /posts/{id}`
- `POST /media/tickets`
- `POST /stories`
- `GET /stories/tray`
- `GET /profiles/{username}/stories`
- `POST /stories/views`
- `GET /stories/{id}/viewers`
- `DELETE /stories/{id}`
- `POST /stories/{id}/reply`
- `GET /reels`
- `GET /reels/following`
- `GET /profiles/{username}/reels`
- `POST /posts/{id}/views`

### messaging (16)
- `GET /inbox`
- `GET /inbox/unread`
- `GET /inbox/recipients`
- `POST /conversations`
- `GET /conversations/{id}`
- `PATCH /conversations/{id}`
- `GET /conversations/{id}/messages`
- `POST /conversations/{id}/messages`
- `DELETE /conversations/{id}/messages/{message_id}`
- `POST /conversations/{id}/read`
- `POST /conversations/{id}/accept`
- `POST /conversations/{id}/decline`
- `POST /conversations/{id}/members`
- `DELETE /conversations/{id}/members/{account}`
- `POST /conversations/{id}/attachments/tickets`
- `POST /realtime/ticket`

### live-events (27)
- `GET /live`
- `POST /live`
- `POST /live/{id}/ingest`
- `POST /live/{id}/start`
- `POST /live/{id}/end`
- `GET /live/{id}`
- `GET /live/{id}/summary`
- `POST /live/{id}/join`
- `GET /live/{id}/comments`
- `POST /live/{id}/comments`
- `POST /live/{id}/pin`
- `POST /live/{id}/slow-mode`
- `POST /live/{id}/replay`
- `POST /moderation/live/{id}/cut`
- `GET /events`
- `POST /events`
- `GET /events/{id}`
- `PATCH /events/{id}`
- `DELETE /events/{id}`
- `GET /events/{id}.ics`
- `POST /events/{id}/rsvp`
- `DELETE /events/{id}/rsvp`
- `GET /events/{id}/attendees`
- `GET /fashion-weeks`
- `GET /fashion-weeks/{slug}`
- `POST /staff/fashion-weeks`
- `PATCH /staff/fashion-weeks/{id}`

### ads (21)
- `GET /ads/rate-card`
- `POST /ads/estimate`
- `POST /ads/campaigns`
- `GET /ads/campaigns`
- `GET /ads/campaigns/{id}`
- `PATCH /ads/campaigns/{id}`
- `DELETE /ads/campaigns/{id}`
- `POST /ads/campaigns/{id}/submit`
- `POST /ads/campaigns/{id}/pay`
- `POST /ads/campaigns/{id}/verify-payment`
- `POST /ads/campaigns/{id}/pause`
- `POST /ads/campaigns/{id}/resume`
- `POST /ads/campaigns/{id}/end`
- `POST /ads/campaigns/{id}/cancel`
- `GET /ads/campaigns/{id}/report`
- `GET /ads/receipts`
- `GET /ads/receipts/{id}`
- `POST /ads/events`
- `POST /ads/serves/{serve_id}/hide`
- `GET /ads/serves/{serve_id}/why`
- `POST /moderation/ads/{creative_id}/decision`

Existing routes a domain extends (`GET /feed`, `POST /posts`, `GET /posts/{id}`, `POST /media/tickets`, `POST /reports`, `GET /moderation/queue`, `POST /moderation/reports/{id}/action`, `GET /notifications`, `/blocks/{account}`) keep their path and gain only optional fields, kinds and codes. `POST /posts/{id}/views` takes the batch in its body (the path id is the first post).

## 3. Events (Kafka, shared lanes)

| Event | Lane | Key | Producer to consumer | Domain |
| --- | --- | --- | --- | --- |
| `apparule.media.transcode_requested` | `cuelabs.requests` | job id | common (outbox) to media | stories-reels |
| `apparule.media.transcode_result` | `cuelabs.results` | job id | media to common | stories-reels |
| `apparule.live.requested` | `cuelabs.requests` | stream id | common (outbox) to media | live-events |
| `apparule.live.state` | `cuelabs.results` | stream id | media to common | live-events |
| `apparule.ads.spend_batch` | `cuelabs.requests` | campaign id | common (`counters_flush`) to commerce | ads |
| `apparule.ads.campaign_state` | `cuelabs.results` | campaign id | commerce to common | ads |
| `apparule.ads.refund_requested` | `cuelabs.requests` | campaign id | common (outbox) to commerce | ads |

Widened, additive: `media.uploaded` and `moderation.decided` 1.1 (target kinds `story`, `reel`, `ad_creative`, `event_cover`, `live_cover`; `media.uploaded` carries `video` for a clip), `payments.outcome` (kinds `ad_charge_settled`, `ad_charge_rejected`, `ad_refund_issued`, `ad_refund_failed`; ledger accounts `ad_escrow`, `ad_revenue`, `ad_refund`), `payments.provider_event` (`provider: stripe` from L22, an `ad_charge` lookup beside `order`). Social-set money is `{amount, currency}` with any ISO 4217 code (`money_any`); `money` stays NGN-only for orders until L22. Messages, pings, views and counters have no event (pings ride Redis pub/sub, system-design.md §4.1). Ad spend is idempotent by construction: each `ads.spend_batch` carries cumulative impressions, so a replay recognises nothing twice and a refund is worked out from commerce's own ledger.

## 4. Seams between domains

| Seam | Owner | Used by | Rule |
| --- | --- | --- | --- |
| Age band middleware (FX-9) | glue | every domain | read once per request; a null band is `13_17` (D72) |
| `app_blocked(a, b)` SQL function and the `messaging_unavailable` code | glue | stories, Reels, live, events, messaging, ads | one definition of blocked either way; every messaging refusal is one code |
| Report subjects, reasons, staff actions, evidence hold, system reports | glue | every domain files reports through it | a domain registers how its subject is hidden (`hide_story`, `cut_live`, `pause_ad`, `hide_event`) and what its evidence is |
| `ads.Slotter` (Go interface in `common`) | ads | feed (glue), tray (stories) | returns sponsored items to interleave; empty when it must fail closed; the feed and the tray never decide ads |
| Upload kinds and the gate | glue (migration, ticket route) with stories-reels (video) | stories, Reels, messages, ads, live and event covers | one `POST /media/tickets`, one `media.uploaded` |
| Notification rows | existing | all | new kinds `message`, `message_request`, `story_reply`, `event_reminder`, `live_started`, `ad_review`, `ad_budget_used`, `ad_ended` (D82) |
| `api/realtime` pings | messaging | live-events | one gateway, one `ws_ticket`; frames in api.md §2.5 |

Suggested order when builders start together: glue's `0012` to `0016` and the age band middleware land first (everything reads them); the other four then run in parallel against the contract; the ads domain's serving waits on the glue feed seam but its manager, review and billing do not.

## 5. Live video provider

The rulings name it: D69 and D73 fix Google Live Stream API for the cloud and MediaMTX (MIT) in compose behind `LIVE_PROVIDER=gcp|mediamtx`, and D69 fixes `TRANSCODER=gcp|ffmpeg` for video. The API and events above are provider-agnostic, so the whole set builds and tests on the local stack with MediaMTX and ffmpeg and adds no spend. **Owner decision, not taken here:** turning on Google Transcoder API, Live Stream API and the Cloud CDN signing key in the cloud is paid usage declared in `cuesoft-iac` and applied only on the owner's go (C17, system-design.md §10.4); until then staging serves Reels and live from the compose adapters or answers `provider_unavailable`.

## 6. Where the contract settles what the 4 Dec text left open

Each is a dated default (5 Dec 2026), changed by saying so.

| Gap | Settled as |
| --- | --- |
| `POST /live` returned `ingest` at once, but a Google input address is only known after the provider answers | `POST /live` returns the stream; `POST /live/{id}/ingest` answers `202` until `live.state channel_ready`, then `200` once; asking again re-keys; the sealed pair is cleared after reading |
| `POST /posts/{id}/replay` took a post id for a stream's recording | `POST /live/{id}/replay` (the host publishes the stream's recording); `GET /live/{id}/summary` is the ended summary |
| The Add People sheet needs a search across accounts | `GET /inbox/recipients?q` lists only accounts the caller may message |
| No route set the age band (FX-9 "comes with the screen") | `PUT /me/age-band`; raising `13_17` to `18_plus` is `409 age_band_locked` |
| An ad on both placements has two prices | `cpm_feed_minor` and `cpm_story_minor` frozen at approval; spend per placement |
| `/ads/{serve_id}/hide` collides with `/ads/campaigns/{id}` in Go's `ServeMux` | `/ads/serves/{serve_id}/hide` and `/why` |
| `/events/{id}.ics` is not a legal `ServeMux` wildcard | route `/events/{id}` and serve the calendar when the id carries `.ics` |
| Six story quick reactions were never named | `love`, `fire`, `clap`, `laugh`, `wow`, `sad` (rendered by the client) |
| Reports on an event had no staff action; a system flag had no reporter | action `hide_event`; `report.source = system` with no reporter |
| Cancelling an approved campaign had no route | `POST /ads/campaigns/{id}/cancel` |
| Ad text policy had no endpoint | `POST /v1/ad-policy` on `api/moderation` (api.md §2.11) |
| Live: the encoder's state and a re-key had no home | `0042` adds `ingest_connected_at`, `ingest_lost_at`, `followers_notified_at`, `recording_duration_s` to `live_stream`; `start` needs the encoder connected (last of `ingest_connected` and `ingest_lost`); `POST /live/{id}/ingest` re-keys by clearing the key hash and asking `rotate_key` with request id `<id>:rotate:<n>` |
| Live: the first page of `GET /live` and its cursor | `now` and `upcoming` come on the first page only; `cursor` pages `replays` |
| Live: comment polling | `GET /live/{id}/comments` answers `next_cursor` = the last comment id to pass as `after` next (the id sent, when nothing is new); the per-person slow mode and the 20 a minute are counted in Postgres, not Redis; the text filter refuses off-platform payment links, and slurs wait for the moderation owner's word list |
| Live: viewers | Redis sorted set per room (`live:<id>:v`, 45 s window, refreshed by `join` and by reading the room), set of everyone who joined (`live:<id>:u`); pings go to channel `live:<stream id>`; without Redis a process-local room is used |
| Live: a scheduled stream and a start | a stream more than an hour away is `scheduled` and has no channel (`ingest` and `start` answer `409 stream_not_ready`); `live_reaper` opens it 30 minutes before; a stream preparing 30 minutes past its time, a live one past 4 hours, and one without an encoder for 5 minutes end (`idle`, `cap`, `idle`) |
| Live: a second cut and staff | the second cut in 90 days files a system report on the account (no reporter) and holds hosting until review; staff with a designer profile host without the age or strike checks |
| Events: who may see and change one | a draft or hidden event is for its host (or the staff member who made a staff event) and staff; edits by anyone else are `404`; a cancelled event is final (`409 event_cancelled` on any change or RSVP); an RSVP after the end is `409 event_ended` |
| Events: public reads | `GET /events/{id}`, its `.ics`, `GET /fashion-weeks` and `/fashion-weeks/{slug}` answer without a session (a bad token is still `401`); the list needs one |
| Events: lists | `GET /events` lists published events that have not ended (`from` moves that edge back), soonest first; the hub lists weeks not yet over first |
| Events: reminders | `event_reminders` sends `t_24h` for starts in (23 h, 24 h] and `t_15m` for starts in (0, 15 m], once per person and moment; the `live` moment goes out when a stream linked to the event starts; the 24-hour text says "starts tomorrow" or "starts today" from the clock in the event's timezone |

## 7. Still owner-only

Tax on ad sales (D76), Stripe keys (C37), the paid cloud providers above (C17), the fashion-weeks research rows (D74), and music in Reels (D68).
