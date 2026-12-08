# Apparule — Data Model

> Companion to [prd.md](prd.md) and [architecture.md](architecture.md).
> Markers: **[Current]**, **[PRD]**, **[Proposed]**.

## 1. Where the data lives **[Built]**

Postgres (managed) is the system of record (S-3), read and written only by
`api/common`; the entities below are its tables (`api/common/migrations`),
with the system-design.md §5.2 additions (capture status, upload tickets,
provider events, the ledger, the outbox). Private rows have row-level
security (§3). Images live in object storage; Redis holds rate-limit
windows. The apps never read the database directly.

## 2. Target entity model **[Proposed]** (satisfies PLAT-001/002, APP-002, §7 compliance)

```mermaid
erDiagram
    ACCOUNT ||--o{ WORKSPACE_MEMBER : "belongs to"
    WORKSPACE ||--o{ WORKSPACE_MEMBER : has
    WORKSPACE ||--o{ CUSTOMER : manages
    WORKSPACE ||--o{ INSTANCE_REQUEST : submits
    ACCOUNT ||--o{ CONSENT_RECORD : signs
    CUSTOMER ||--o{ MEASUREMENT_SESSION : "is measured in"
    MEASUREMENT_SESSION ||--o{ MEASUREMENT : produces
    MEASUREMENT_SESSION ||--o{ CAPTURE_ASSET : "captured from"
    MEASUREMENT_SESSION ||--o{ EXPORT : "exported as"

    ACCOUNT {
        uuid id PK
        string google_sub "identity key (X-1): the Google subject; the future facade fronts the same id"
        string email
        string username "unique (case-insensitive), 3-30 chars [a-z0-9._]; claimable on demand, required to enable a designer profile; rename max 1x/30d"
        json profile_location "optional, self-attested {city, state, country}, X-10 tier 1; powers near-me designer ranking + delivery pre-fill; sensitive PII (see section 4)"
        string deletion_state "active | deletion_pending"
        boolean is_private "default false; a private account's posts are not readable without signing in"
        datetime created_at
    }
    WORKSPACE {
        uuid id PK
        string name "the SME / tailor shop"
        string plan "oss | cloud"
        datetime created_at
    }
    WORKSPACE_MEMBER {
        uuid workspace_id FK
        uuid account_id FK
        string role "owner | member"
    }
    CUSTOMER {
        uuid id PK
        uuid workspace_id FK
        string kind "self | client, exactly one self per account"
        string display_name
        string contact "optional email/phone"
        string notes
        string measurement_template "women | men, nullable; manual-entry field set (A-10)"
        datetime created_at
        datetime deleted_at "soft delete"
    }
    MEASUREMENT_SESSION {
        uuid id PK
        uuid customer_id FK
        string method "mediapipe_2d | mediapipe_2d_v2 | anny_fit_v1 | smpl_v1 | manual"
        float input_height_cm "nullable, null for method: manual"
        string status "pending_save (results unsaved, 24h TTL) | complete | failed"
        json pipeline_meta "model version, confidence, QC flags"
        datetime created_at
    }
    MEASUREMENT {
        uuid id PK
        uuid session_id FK
        string name "open vocabulary: A-10 templates + pipeline names (shoulder_width, hip_width) + ..."
        float value_cm
        string source "pipeline | manual_correction"
        float confidence "nullable"
    }
    CAPTURE_ASSET {
        uuid id PK
        uuid session_id FK
        string object_key "object storage reference"
        string kind "image"
        datetime retention_until "deletion deadline"
    }
    EXPORT {
        uuid id PK
        uuid session_id FK
        string format "pdf | csv"
        string object_key
        datetime created_at
    }
    INSTANCE_REQUEST {
        uuid id PK
        uuid workspace_id FK
        string status "queued | provisioning | active | rejected"
        string notes
        datetime created_at
    }
    CONSENT_RECORD {
        uuid id PK
        uuid account_id FK
        string document "tos | privacy"
        string version
        datetime accepted_at
    }
```

Modeling notes:

- **Measurement names are an open vocabulary** (a `name` string + registry
  table later, not an enum): the 2-D method produces `shoulder_width`/`hip_width`;
  SMPL adds girths; tailors add manual tape values from the A-10 templates
  (flows/vault.md §2 holds the canonical women/men field lists). Each row
  carries its `source` so pipeline output and human corrections coexist per
  session (sequence 4.3 in architecture.md).
- **`measurement_template` selects the manual-entry field set** (A-10):
  `women` (17 tape measures) or `men` (14) — the tailor-sourced templates
  in flows/vault.md §2. Nullable: the manual sheet asks once and persists
  the answer; editable in profile settings. It templates the entry UI
  only — stored measurement rows stay free-form open vocabulary, so
  legacy names on historical sessions remain valid.
- **Sessions are immutable captures; corrections append** — an audit-friendly
  history rather than destructive edits, given production garments hang off
  these numbers.
- **`input_height_cm` is nullable, null for `method: manual`** **[Decided
  2026-07-22, parity adjudication]**: height is a capture-pipeline input
  (the capture-qc.md §3 scale correction), not a property of a manual tape
  session, clients never invent a height to satisfy the field (the web
  manual-entry sheet's fabricated 168 default ends here; the
  mobile/canvas position is the model).
- **`CONSENT_RECORD` is deliberately account-scoped, not workspace-scoped**, the PRD's ToS gate (§7) binds the person accepting.
- **`CAPTURE_ASSET.retention_until`** operationalizes the retention disclosure:
  source images are the most sensitive artifact and get the shortest default
  retention (e.g. 30 days **[Proposed]**), while derived measurements persist.
- **`ACCOUNT.profile_location` is self-attested tier-1 profile data (X-10)**, optional `{city, state, country}`, edited in settings (pages.md B7). It
  powers proximity-ranked designer recommendations ("near me", pages.md B2)
  and pre-fills the request stepper's delivery address (the delivery address
  itself stays frozen per order, §6.3). Designers must set it to be eligible
  for proximity ranking; without it they simply don't rank in "near me"
  results — no hard gate. Classification: sensitive PII (§4), never logged.

## 3. Storage mapping **[Decided, S-3; built]**

| Concern               | Choice                                                                                                                                                                                                                       | Rationale                                                                                                                                                                         |
| --------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| System of record      | **managed Postgres**, `api/common` its only client (S-3, restoring A-4; X-5's Firestore datastore retired)                                                                                                                   | The model is relational (workspace → customer → session → snapshot), money needs ACID across rows (D5), and counters update in the same transaction as the row that changes them. |
| Tenancy               | `FORCE ROW LEVEL SECURITY` keyed on the caller's account and workspace; orders visible to their two parties; system tables only to consumers and sweeps (S-11)                                                               | Defence in depth behind the service's checks; the app connects as a non-superuser.                                                                                                |
| Images and exports    | Cloud Storage (MinIO-compatible S3 for self-host): `tmp/` 24 h, `captures/` 30 days after save, `media/` published post images, `attachments/` and `exports/`, all behind signed URLs, `compute/` claim-check payloads 1 day | Large binaries out of the database; bytes never ride the bus.                                                                                                                     |
| Rate limits and quota | managed Redis (`REDIS_DB` tenancy, X-5)                                                                                                                                                                                      | Losing it fails limits open for the outage; idempotency and single-use tickets stay in Postgres.                                                                                  |
| Real-time             | FCM push for what changed + polling                                                                                                                                                                                          | Replaces Firestore listeners (S-3).                                                                                                                                               |

## 4. Data classification & handling **[PRD §7]**

| Class            | Data                                                                                                | Rules                                                                                                                                                                                           |
| ---------------- | --------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| High-sensitivity | Capture images, measurements, customer identity                                                     | Encrypted at rest; never logged (no image bytes, no measurement values in logs); shortest retention for images; deletion honours `retention_until`; export/delete rights surfaced in dashboard. |
| Sensitive        | Account email, consent records, `profile_location` (self-attested city/state/country — X-10 tier 1) | Standard PII handling; consent rows immutable; profile location never in logs or events.                                                                                                        |
| Operational      | Session status, pipeline metadata, event counters                                                   | No special handling; safe for logs/metrics.                                                                                                                                                     |

Deletion semantics: deleting a `CUSTOMER` soft-deletes then hard-purges
sessions, measurements, and capture assets on a fixed schedule (columns above);
the monitoring service events must only ever carry anonymous counters, never measurement data.

---

## 5. Social commerce entities (2026-07-16 expansion) **[Proposed]**

```mermaid
erDiagram
    ACCOUNT ||--o| DESIGNER_PROFILE : "may enable"
    ACCOUNT ||--o{ FOLLOW : follows
    DESIGNER_PROFILE ||--o{ POST : publishes
    POST ||--o{ POST_MEDIA : carries
    POST ||--o{ LIKE : receives
    POST ||--o{ SAVE : receives
    POST ||--o{ COMMENT : receives
    POST ||--o{ REQUEST : "commissioned via"
    ACCOUNT ||--o{ REQUEST : places
    REQUEST ||--|| MEASUREMENT_SNAPSHOT : "carries (immutable)"
    REQUEST ||--o{ ORDER_EVENT : "timeline"
    REQUEST ||--o{ THREAD_MESSAGE : discusses
    REQUEST ||--o| PAYMENT : "paid by"
    PAYMENT ||--o| PAYOUT : "released as"
    DESIGNER_PROFILE ||--o{ PAYOUT : earns

    DESIGNER_PROFILE { uuid id PK
        uuid account_id FK
        string display_name
        string bio
        string payout_account "provider ref, KYC state"
        bool verified }
    POST { uuid id PK
        uuid designer_id FK
        string caption
        json style_tags
        int base_price_cents "nullable = quote on request"
        string currency "ISO 4217, the designer's own; null with no price, never assumed"
        int turnaround_days
        datetime created_at }
    REQUEST { uuid id PK
        uuid post_id FK
        uuid customer_id FK
        string status "requested|quoted|paid|in_progress|shipped|delivered|refunded|declined|disputed|cancelled"
        int quote_cents
        string currency "ISO 4217; NGN-only v1 (A-1), international arrives with Stripe"
        datetime due_at }
    MEASUREMENT_SNAPSHOT { uuid id PK
        uuid request_id FK
        json values "frozen copy of vault values + method + measured_at"
        datetime created_at }
    PAYMENT { uuid id PK
        uuid request_id FK
        string provider "paystack|stripe, to ratify"
        string state "held | released | refunded, charge.success lands directly in held (Paystack capture model)"
        string currency "ISO 4217, matches REQUEST"
        int amount_cents
        int platform_fee_cents }
```

Rules: measurement snapshots are **frozen copies** (vault changes never
mutate an order); vault data is never public, a snapshot exists only inside
a request the customer initiated (privacy story for APP-005); social counters
(likes, comments) are denormalized on POST and updated in the same
transaction (S-10); payments
follow escrow: `held` at pay, `released` on delivery confirmation (dispute
pauses release); proximity ranking ("near me", pages.md B2) reads the
designer's `ACCOUNT.profile_location` (§2, X-10 tier 1), designers without
one don't appear in proximity-ranked results (no hard gate).

---

## 6. Completeness additions (2026-07-16 review)

### 6.1 The personal vault mapping (self-customer) **[Decided]**

Every `ACCOUNT` owns exactly one `CUSTOMER` with `kind: self`, auto-created in
its personal workspace on first session. **The vault IS the self-customer's
sessions** — `/api/v1/me/sessions` routes alias `customers/{self-id}/sessions`.
SME mode manages additional `kind: client` customers; the entity path is
identical, so vault and client-record code share one implementation.

### 6.2 Trust & safety entities (A-6)

```mermaid
erDiagram
    ACCOUNT ||--o{ REPORT : files
    ACCOUNT ||--o{ BLOCK : places
    REPORT {
        uuid id PK
        uuid reporter_id FK
        string subject_kind "post | comment | account"
        uuid subject_id
        string reason "spam | inappropriate | counterfeit | harassment | other(+text)"
        string status "open | actioned | dismissed"
        uuid actioned_by "moderator"
        datetime created_at
    }
    BLOCK {
        uuid blocker_id FK
        uuid blocked_id FK
        datetime created_at
    }
```

**Block semantics** (engineering.md §2): blocked accounts cannot follow,
comment, request, or message the blocker; their posts/comments disappear from
the blocker's feed/explore/search (soft filter, not deletion). **Existing
orders survive a block**, money outranks social, but their threads lock to
order-essential messages only. Blocks are silent (no notification).

### 6.3 Delivery address **[Decided]**

`REQUEST.delivery` embeds `{recipient_name, phone, line1, line2?, city,
state, country}` frozen at submit (like the snapshot — later address-book
edits never mutate an order). Classification: **sensitive PII** — same
handling row as customer identity (§4); never in logs or events. When the
customer's account is deleted and the order is kept as a transaction record,
everything but `country` is cleared, with the snapshot's measurements
(flows/auth.md, Account deletion).

v1 posture **[Proposed]**: **no stored address book** — the request stepper
pre-fills from the account's most recent `REQUEST.delivery` (first order:
city/state/country seed from `ACCOUNT.profile_location`, §2); a saved
`ADDRESS` entity is tier-1 (X-10) later scope.

### 6.4 Notifications

`NOTIFICATION { id, account_id, kind, payload_ref (order/post id), read_at,
created_at }` — retention 90 days; `kind` `report_update` (payload the report
id) tells a reporter what staff decided (flows/trust-safety.md §1); unread badge counts derive from
`read_at IS NULL`; push delivery via FCM is fire-and-forget (the in-app row
is the source of truth).

### 6.5 Attribute completions

- `POST_MEDIA { id, post_id, object_key, position 0-9, alt_text (required at
publish; default "Outfit by {designer}" per design.md §5), width, height }`
- `COMMENT { id, post_id, author_id, body ≤ 500 chars, created_at,
hidden_by_moderation bool }`
- `LIKE / SAVE { post_id, account_id, created_at }` (composite PK)
- `FOLLOW { follower_id, designer_id, created_at }` (composite PK)
- `ORDER_EVENT { id, request_id, kind (state transitions + reminders), actor
(customer|designer|system|moderator), created_at }`
- `THREAD_MESSAGE { id, request_id, author_id, body ≤ 1000 chars,
image_object_key?, created_at }`
- `PAYOUT { id, designer_id, request_id, amount_cents, currency,
provider_transfer_ref, state (pending|paid|failed), created_at }`
- `INSTANCE_REQUEST.status` gains terminal states: `queued | provisioning |
active | rejected | cancelled | deprovisioned`; every transition notifies
  the requester (in-app + email) per APP-002 "acknowledged".

### 6.6 Operational notes

- Image rollback is one-way once an account with no Google subject or no email
  exists (an Apple-only or email-code sign-up). Migrations 0008 and 0009 drop
  `NOT NULL` on `account.google_sub` and `account.email`, and an image from
  before them scans those columns into plain strings, so `/me` answers `500`
  for such a row. Migrations are forward-only and never undone: restore a
  database backup or ship a forward fix instead of redeploying an older image.

- Postgres reliability: the provider's point-in-time recovery and daily backups.
  Social counters update in the same transaction as their row (S-10), so
  there is no reconciliation job.
- Draft captures on device use the platform keystore
  (Keychain / Android Keystore via `flutter_secure_storage`).

---

## 7. The social set: stories, Reels, messages, live, events, ads (2026-12-04) **[Contracted 2026-12-05, not built]**

> Ruling C38; defaults D64 to D86 in the handoff rulings. The code has none of
> these tables in the running code; the schema is contracted as migrations `0012` to `0052` in `api/common/migrations/` (docs/social-contract.md §2). Every table is owned by `api/common`
> (D3); `api/media` and `api/realtime` own no store (system-design.md §4). Money
> is an integer in minor units with an ISO 4217 `currency` on every amount
> (ruling C37); today's commerce tables are NGN-only until L22 lands.

```mermaid
erDiagram
    ACCOUNT ||--o{ STORY_ITEM : posts
    STORY_ITEM ||--o{ STORY_VIEW : "seen by"
    DESIGNER_PROFILE ||--o{ POST : publishes
    POST ||--o| MEDIA_JOB : "transcoded by"
    ACCOUNT ||--o{ REPOST : makes
    POST ||--o{ REPOST : "passed on by"
    ACCOUNT ||--o{ CONVERSATION_MEMBER : joins
    CONVERSATION ||--o{ CONVERSATION_MEMBER : has
    CONVERSATION ||--o{ MESSAGE : holds
    DESIGNER_PROFILE ||--o{ LIVE_STREAM : hosts
    LIVE_STREAM ||--o{ LIVE_COMMENT : receives
    EVENT ||--o| LIVE_STREAM : "airs on"
    EVENT ||--o{ EVENT_RSVP : receives
    FASHION_WEEK ||--o{ EVENT : groups
    DESIGNER_PROFILE ||--o{ AD_CAMPAIGN : runs
    AD_CAMPAIGN ||--|| AD_CREATIVE : shows
    AD_CREATIVE ||--o{ AD_REVIEW : "judged by"
    AD_CAMPAIGN ||--o{ AD_CHARGE : "paid by"
    AD_CAMPAIGN ||--o{ AD_ROLLUP : "counted in"
    ACCOUNT ||--o{ AD_HIDE : hides
```

### 7.0 Account additions

| Column                               | Meaning                                                                                                                                                                                                                     |
| ------------------------------------ | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `ACCOUNT.age_band`                   | `13_17` \| `18_plus`, set from the Age and Parent Consent screen; the date of birth itself is not stored. Null until answered, and a null account is held to the `13_17` rules (D72). No such column exists in the code yet |
| `ACCOUNT.age_checked_at`             | when the band was last set                                                                                                                                                                                                  |
| `ACCOUNT.messaging_restricted_until` | set by the staff action `restrict_messaging` (7 or 30 days): no new conversations, no sends to non-followers; every attempt answers `messaging_unavailable`                                                                 |
| `ACCOUNT.live_suspended_until`       | set by a stream cut for 7 days (D85); with `ACCOUNT_STRIKE` `{account_id, kind live_cut, reason, subject_id, created_at}`, which a second cut within 90 days sends to staff review                                          |

### 7.1 Stories

| Table        | Columns                                                                                                                                                                                                                                                                                                                                                                             |
| ------------ | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `STORY_ITEM` | `id`, `author_id`, `media_id`, `kind` (`photo` \| `video`), `duration_ms` (video, at most 15000), `audience` (`followers` \| `everyone`, `everyone` only for designer accounts), `text_overlay` (at most 80 characters, nullable), `look_post_id` (nullable, the tagged look), `view_count`, `hidden_by_moderation`, `created_at`, `expires_at` (`created_at` + 24 h), `deleted_at` |
| `STORY_VIEW` | `story_id`, `viewer_id`, `viewed_at`; composite primary key, so a second view is the same row                                                                                                                                                                                                                                                                                       |

Expiry: every read filters `expires_at > now()`, so an item is invisible the
second it expires; the sweep `stories_purge` (every 10 minutes) deletes rows,
views and the object in `media/stories/` older than `expires_at + 1 h`. There is no archive.
The ring state is derived at read time (unseen = an unexpired item with no
`STORY_VIEW` for the viewer), never stored. A reported item is copied to the
evidence hold (§7.8) before the purge. The author's viewer list is `STORY_VIEW`
newest first, each row joined at read time to that viewer's `story_reply` messages (§7.3)
for the reaction and the replied flag; nothing more is stored, and the list ends with the story. Cap: 30 items per author in any rolling
24 hours, counted in Redis and checked again in Postgres.

### 7.2 Reels and media jobs

`POST` carries `like_count`, `comment_count`, `save_count` and `share_count`, each moved in the same transaction as its row (S-10); `save_count` counts `POST_SAVE` rows and `share_count` counts `POST_SHARE` rows.

`POST` gains: `kind` (`image` \| `reel` \| `replay`, default `image`),
`duration_ms` (null for images), `view_count` (qualifying views, §7.7),
`playback_state` (`processing` \| `ready` \| `failed`, `ready` for images). A
post with `playback_state != ready` is excluded from every feed, explore and
search query and visible only to its author, who sees its stage.
`POST_MEDIA` gains `kind` (`image` \| `video`), `duration_ms`, `poster_object_key`
and `hls_prefix` (`media/video/<id>/`, outputs of the ladder).

| Table       | Columns                                                                                                                                                                                                                                                                                                                                          |
| ----------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `MEDIA_JOB` | `id`, `owner_id`, `post_id` (nullable), `kind` (`transcode`), `source_object_key`, `state` (`queued` \| `processing` \| `ready` \| `failed`), `provider_job` (the Transcoder job name or the ffmpeg run id), `error_code` (`transcode_failed`, `unsupported_codec`, `provider_unavailable`), `attempts` (at most 3), `created_at`, `finished_at` |

`common` writes the row from `media.uploaded` and updates it from
`media.transcode_result` (system-design.md §5.3); the sweep re-sends a `queued`
job older than 10 minutes. The source file is deleted 24 hours after `ready`.

### 7.3 Conversations and messages

| Table                 | Columns                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        |
| --------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `CONVERSATION`        | `id`, `kind` (`direct` \| `group`), `title` (groups, at most 60 characters), `created_by`, `direct_key` (the two account ids sorted and joined; unique, null for groups; makes a direct conversation idempotent by pair), `last_message_id`, `last_message_at`, `created_at`                                                                                                                                                                                                                                                                                                                                                                                                                   |
| `MESSAGE_MUTE`        | `account_id`, `muted_id`, `until`: a declined request mutes that sender for 30 days (D71)                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      |
| `CONVERSATION_MEMBER` | `conversation_id`, `account_id`, `role` (`owner` \| `member`), `state` (`active` \| `requested` \| `left` \| `removed`), `muted_until`, `last_read_message_id`, `joined_at`, `added_by` (who put the member in; a declined request mutes them), `request_started_at` (the first time the member was put in Requests; never reset, so a re-add starts no new request), `left_at`, `declined_at` (set when the member declined a request or left one, cleared when they are put back; the account in `added_by` reads the row as a request still waiting); `added_by` never changes, a re-add keeps the first adder; composite primary key. `requested` is the recipient's Requests folder (D71) |
| `MESSAGE`             | `id`, `conversation_id`, `sender_id`, `kind` (`text` \| `image` \| `shared_post` \| `shared_reel` \| `shared_story` \| `story_reply` \| `system`; `sender_id` is null for `system`), `body` (at most 1000 characters), `media_id` (one image), `shared_ref` (`{type: post \| reel \| story, id}`), `reaction` (`love \| fire \| clap \| laugh \| wow \| sad`, a story_reply with no text; the six names are a dated default), `reply_to_id`, `client_key` (the client's `Idempotency-Key`, unique per sender), `created_at`, `deleted_at` (a tombstone: the body and media are erased, the row stays so replies and read markers keep their place)                                             |

Row-level security: a member reads a conversation and its messages (including
`requested` and `left` members for what they saw before leaving); a non-member
reads nothing; staff read a message only through the evidence hold (§7.8).
Order threads stay in `THREAD_MESSAGE` (§6.5) and are never copied; the Inbox
union is a query. Message bodies are classified sensitive and sit on the
never-log list already (engineering.md §5); no message value rides the bus or any ping: the Redis ping carries
`{conversation_id, message_id}` only (D70). Retention: until
deleted; deleting an account tombstones its messages and removes it from its
groups; a direct conversation with no active member left is purged after 30 days.

### 7.4 Live

| Table          | Columns                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      |
| -------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `LIVE_STREAM`  | `id`, `host_id`, `event_id` (nullable), `title` (at most 80 characters), `cover_media_id`, `status` (`scheduled` \| `preparing` \| `live` \| `ended` \| `cut`), `provider_channel` (the Live Stream API channel or the MediaMTX path), `stream_key_hash` (SHA-256; the key itself is shown once), `playback_manifest` (object or URL prefix, signed on read), `ingest_url` and `ingest_sealed` (the encoder address and key from `live.state channel_ready`, sealed until the host reads them once, then cleared), `comments_slow_mode_s`, `ended_reason`, `comment_count`, `heart_count` (flushed at the end; the host's ended summary), `scheduled_at`, `started_at`, `ended_at`, `peak_viewers`, `unique_viewers` (flushed), `cut_reason` (nullable, internal), `recording_object_key` (nullable, under `live/<id>/`), `recording_duration_s`, `replay_post_id` (nullable), `ingest_connected_at`, `ingest_lost_at` (the encoder, from `live.state`), `followers_notified_at` (one push an hour per host) |
| `LIVE_COMMENT` | `id`, `stream_id`, `author_id`, `body` (at most 200 characters), `pinned`, `hidden_by_moderation`, `created_at`; purged 7 days after `ended_at` unless on the evidence hold                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  |

One `live` or `preparing` stream per host (partial unique index). Current viewer
count lives in Redis only. Hearts are never stored.

### 7.5 Events and fashion weeks

| Table                 | Columns                                                                                                                                                                                                                                                                                                                                                                                                                                                     |
| --------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `EVENT`               | `id`, `host_id` (a designer profile; null for staff events), `kind` (`runway_show` \| `fashion_week` \| `launch` \| `popup` \| `workshop`), `title`, `description`, `cover_media_id`, `starts_at`, `ends_at`, `timezone` (IANA), `venue` (`{name, city, country}` or `null`), `online` (bool), `fashion_week_id` (nullable), `live_stream_id` (nullable), `status` (`draft` \| `published` \| `cancelled`), `going_count`, `interested_count`, `created_at` |
| `EVENT_REMINDER_SENT` | `event_id`, `account_id`, `moment` (`t_24h` \| `t_15m` \| `live`), `sent_at`; one reminder per person and moment                                                                                                                                                                                                                                                                                                                                            |
| `EVENT_RSVP`          | `event_id`, `account_id`, `state` (`going` \| `interested`), `remind` (bool, default true), `created_at`; composite primary key                                                                                                                                                                                                                                                                                                                             |
| `FASHION_WEEK`        | `id`, `slug` (unique), `name`, `city`, `country`, `starts_on`, `ends_on`, `source_url`, `cover_object_key` (nullable), `created_by` (staff)                                                                                                                                                                                                                                                                                                                 |

A minor's event has no `venue` (D72). A cancelled event keeps its RSVPs and
notifies them once. `FASHION_WEEK` is empty until the fashion-weeks research
exists (D74).

### 7.6 Ads

| Table            | Columns                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            |
| ---------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `AD_CAMPAIGN`    | `id`, `designer_id`, `name`, `placements` (`feed`, `story`, one or both), `audience` (`{kind: everyone \| followers \| interests, regions: [{country, state?, city?}], style_tags: []}`), `currency` (ISO 4217), `budget_minor`, `spent_minor`, `daily_cap_minor` (nullable), `cpm_feed_minor` and `cpm_story_minor` (the rate-card price of each chosen placement, frozen at approval), `account_id`, `commerce_state` (`none \| active \| budget_used`, the last `ads.campaign_state` commerce published; serving needs `active`), `paused_reason`, `paid_at`, `refund_requested_at`, `frequency_cap_per_day` (1 to 3 for feed, 1 to 2 for story), `starts_at`, `ends_at`, `status` (`draft` \| `in_review` \| `rejected` \| `approved` \| `scheduled` \| `active` \| `paused` \| `budget_used` \| `ended` \| `cancelled`), `idempotency_key` (unique per account), `created_at` |
| `AD_CREATIVE`    | `id`, `campaign_id` (one creative per campaign in the first release), `kind` (`promoted_post` \| `story_ad`), `post_id` (promoted post: an own post or Reel), `media_id` (story ad), `headline` (story ad, at most 40 characters), `cta` (`view_look` \| `request_look` \| `view_profile`), `review_state` (`pending` \| `approved` \| `rejected`), `rejection_reason`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             |
| `AD_REVIEW`      | `id`, `creative_id`, `outcome` (`approved` \| `rejected`), `reason`, `decided_by` (`system` or a staff id), `gate_decision_id`, `created_at`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       |
| `AD_RECEIPT`     | `id`, `number` (`APR-AD-yyyymm-sequence`), `campaign_id`, `charge_id`, `amount_minor`, `currency`, `issued_at`; no tax (D76)                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       |
| `AD_SPEND_BATCH` | `id` (the `request_id` of `ads.spend_batch`), `campaign_id`, `impressions_feed`, `impressions_story`, `created_at`; each batch carries the cumulative totals, so a replay recognises nothing twice                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| `AD_RATE_CARD`   | `placement`, `region_tier`, `currency`, `cpm_minor`, `effective_from`; the seed is in D75                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          |
| `AD_CHARGE`      | `id`, `campaign_id`, `provider` (`paystack` \| `stripe`), `provider_reference`, `amount_minor`, `currency`, `state` (`pending` \| `held` \| `refunded` \| `partly_refunded`), `refunded_minor`, `created_at`; settled through the same provider-event path as order payments (system-design.md §6.3)                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               |
| `AD_ROLLUP`      | `campaign_id`, `day`, `placement`, `impressions`, `reach_est` (distinct viewers, estimated), `clicks`, `spend_minor`; composite primary key; written only by the one-minute flush                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  |
| `AD_HIDE`        | `account_id`, `campaign_id`, `created_at`; a hidden campaign never serves to that account                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          |

Ledger: `ledger_entry` gains the accounts `ad_escrow` (budget held), `ad_revenue`
(recognised spend) and `ad_refund`; each outcome still sums to zero. Serve tokens
(`serve_id`: campaign, viewer, placement, expiry, single use) are signed and held
in Redis only; an ad is never stored per impression (D80).
`spent_minor = SUM(AD_ROLLUP.spend_minor)` and never exceeds `budget_minor`.

### 7.7 Counters and expiry, in one place

| Counter or clock                                                                                                  | Where it counts                      | Flushed to                            | Loss on a Redis outage                     |
| ----------------------------------------------------------------------------------------------------------------- | ------------------------------------ | ------------------------------------- | ------------------------------------------ |
| Reel qualifying views (`POST.view_count`)                                                                         | Redis set per post and account, 24 h | one-minute sweep                      | at most a minute of views                  |
| Story views (`STORY_VIEW`, `view_count`)                                                                          | Redis, then rows                     | one-minute sweep                      | at most a minute                           |
| Live viewers now, peak and unique                                                                                 | Redis                                | at the end, and every minute for peak | the live number only                       |
| Ad impressions, clicks, reach                                                                                     | Redis with the single-use `serve_id` | `AD_ROLLUP`, one-minute sweep         | under-billed, never over-billed (D80)      |
| Frequency caps (per viewer, campaign, day)                                                                        | Redis                                | not stored                            | a lost count fails closed: no ad is served |
| Likes, saves, shares, comments, follows, reposts (`POST.like_count`, `save_count`, `share_count`, `repost_count`) | Postgres, same transaction (S-10)    | n/a                                   | none                                       |
| Story item, story views                                                                                           | `expires_at` + 1 h purge             | n/a                                   | n/a                                        |
| Live comments                                                                                                     | `ended_at` + 7 days purge            | n/a                                   | n/a                                        |
| Evidence hold                                                                                                     | 30 days                              | n/a                                   | n/a                                        |

### 7.8 Reports and the evidence hold

`REPORT` also gains `source` (`user \| system`; a system report has no `reporter_id`, for a fan-out flag, an unsure ad text check or a live frame), `due_at` (the D86 review target, set when filed) and `action_days` (7 or 30 for `restrict_messaging`). `REPORT.subject_kind` gains `story`, `reel` (a post of kind `reel`), `live`, `event`,
`message`, `conversation`, `ad` (the existing `post`, `comment`, `account`, `upload`
stay) and `REPORT.reason` gains `minor_safety`, `scam`, `impersonation`,
`misleading_ad`, `intellectual_property`, and `blocked` (migration 0078: filed
only by a block, as the staff signal of flows/trust-safety.md §3; a person
cannot file it). `EVIDENCE_HOLD` is `{id, report_id,
subject_kind, subject_id, object_key (copied media), messages (the reported
message and the 20 around it, as JSON), held_until (30 days), created_at}`;
the hold is the only place staff read message text, and it is deleted at
`held_until` or when the report is dismissed, whichever is first.
`REPORT.subject_erased` (migration 0076) marks a report whose subject an
account deletion erased: its preview stays for at most 30 days from the
report, while it is open or a hold is live on its subject, then is blanked
(flows/auth.md §4).

### 7.9 Reposts (C43)

Repost after comment, with a count, on posts and Reels (dated default 4 Dec 2026 from the handoff pattern sheet (modern-social-ui.md §3.25)).

| Table    | Columns                                                                                                                                                 |
| -------- | ------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `REPOST` | `post_id`, `account_id`, `created_at`; composite primary key (`post_id`, `account_id`), so a second repost is the same row and the toggle is idempotent |

`POST` gains `repost_count`, updated in the same transaction as the `REPOST` row (S-10). Reads: the Following feed and `GET /reels/following` add the posts and Reels
reposted by followed accounts, once each, attributed to one followed name plus the number of other followed accounts that did too; For You and the reposter's Looks grid never carry a repost,
and the reposter's Reposts tab lists their own rows newest first. A repost is hidden whenever its post is (a hold, a delete, a Reel not `ready`, a block either way) and its rows go with the post.
Only a post or a Reel can be reposted: there is no repost of a story, an ad serve (`AD_CREATIVE` promotes a post, and the sponsored card carries no control), a message or a live. `NOTIFICATION.kind` gains nothing: D82 has no repost kind.
