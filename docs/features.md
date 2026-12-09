# Apparule — Granular Feature Register

> Every roadmap phase decomposed into implementation-sized units (each unit ≈
> one PR). Columns: unit · what it delivers · spec references · depends on.
> This is the build backlog; flows/engineering docs carry the acceptance
> detail. IDs are stable — reference them in PRs (`feat(F0-3): …`).

## Phase 0 — Home page + foundations

| ID | Unit | Delivers | Refs | Deps |
| --- | --- | --- | --- | --- |
| F0-1 | Design tokens package | tokens from `apparule/tokens` (Figma) as CSS vars + Tailwind config; light/dark | design.md §2, §7 | —   |
| F0-2 | Web app shell | Next.js layout, nav (A1), footer (A10), theme switch, Lucide setup | pages.md A1/A10 | F0-1 |
| F0-3 | Hero + problem strip | A2 hero with device-frame loop, A3 stat cards | pages.md A2–A3 | F0-2 |
| F0-4 | Walkthrough + SMPL explainer | A4 scroll panel, A5 constellation animation asset | pages.md A4–A5, design.md MI-12 | F0-2 |
| F0-5 | Designers/open-source/community/cloud-vs-oss sections | A6–A9 | pages.md | F0-2 |
| F0-6 | Privacy page | APP-005 disclosure, retention copy from data-model §4 | pages.md A10, prd §6 | F0-2 |
| F0-7 | Analytics client wrapper | queued no-op monitoring client; events per master registry | the monitoring service api.md §3.4 | F0-2 |
| F0-8 | Docs hub links | GitBook space links, Scalar embed at /docs/api **[Shipped 2026-07-20]** — public `/docs/api` renders docs/api/openapi.yaml; footer "API reference" points there | openapi.yaml | F0-2 |

## Phase 1 — Auth + cloud access

| ID | Unit | Delivers | Refs | Deps |
| --- | --- | --- | --- | --- |
| F1-1 | Google OAuth client config | Google-only sign-in, redirect URI wiring, secrets-manager secrets | flows/auth §1, X-1/X-5 | —   |
| F1-2 | api/common: token verification middleware | session JWT verify + Google code-flow callback and exchange + ACCOUNT upsert (Postgres) | flows/auth §2/§4, engineering §2 | F1-1 |
| F1-3 | Web sign-in | single Google CTA screen, redirect flow and callback page, session handling | flows/auth §2–4 | F1-1 |
| F1-4 | Flutter sign-in rewire | API Google SSO handoff via browser tab (flutter_web_auth_2); retire password screens | flows/auth §5 | F1-1 |
| F1-5 | Consent gate | consent sheet + GET/POST /consent + CONSENT_RECORD | prd §6, api.md | F1-2 |
| F1-6 | Instance requests | POST/GET /instance-requests + dashboard status page | architecture.md §4.2, prd APP-002, A-5 | F1-2 |
| F1-7 | Stub removal | delete legacy /api/auth/*, TODO(security-prd) retired | flows/auth §6 checklist | F1-2..4 |

## Phase 2 — Vault + capture

| ID | Unit | Delivers | Refs | Deps |
| --- | --- | --- | --- | --- |
| F2-1 | Postgres data layer | tables per data-model §2; row-level security (vault isolation); integration tests | data-model, engineering §4 | F1-2 |
| F2-2 | QC gate in api/segmentation | pre-checks + pose QC + codes + thresholds config | capture-qc §1–2, §5 | —   |
| F2-3 | Sessions API | POST/GET sessions (idempotent, multipart), Cloud Storage assets, retention field | flows/vault §1, api.md | F2-1, F2-2 |
| F2-4 | Confidence + plausibility | per-measurement confidence, height-suspect flag | capture-qc §3–4 | F2-2 |
| F2-5 | Manual entry + corrections | manual sessions, append-only corrections, sanity ranges | flows/vault §2 | F2-1 |
| F2-6 | Vault UI (web + Flutter) | B4/C7 cards, history, freshness ring MI-11; drafts + retry | pages.md, flows/vault edge cases | F2-3 |
| F2-7 | Capture UX | C6 silhouette/countdown/constellation; QC-code copy per table | flows/vault, MI-12 | F2-2, F2-6 |
| F2-8 | Retention job | daily purge of expired capture assets + unsaved sessions | data-model §4, flows/vault | F2-3 |
| F2-9 | Exports | PDF/CSV session exports, signed URLs | api.md, PLAT-004 | F2-3 |

## Phase 3 — Social graph & feed (T&S ships inside this phase)

| ID | Unit | Delivers | Refs | Deps |
| --- | --- | --- | --- | --- |
| F3-1 | Designer profiles | role enable, profile docs, KYC state (gate only, provider in F4-2) | data-model §5 | F2-1 |
| F3-2 | Posts | create (media ≤10, tags, price), post docs + Cloud Storage | pages.md B5, api.md §5 | F3-1 |
| F3-3 | Follow graph + feed | follows, home feed (recency+affinity), caught-up divider | pages.md B1/C2, api.md §5 | F3-2 |
| F3-4 | Explore + search | grid, filters (incl. "near me" ranked by designer `profile_location`, captured in settings B7 — X-10 tier 1; locationless designers don't rank), search | pages.md B2/C3/B7, data-model.md §2 | F3-2 |
| F3-5 | Engagement | likes/saves/comments (optimistic, idempotent toggles) + counters | MI-1..3, MI-18, engineering §3 | F3-2 |
| F3-6 | PostCard component set | web + Flutter parity components (design.md §3 anatomy) | design.md, F0-1 | F3-2 |
| F3-7 | Trust & safety baseline | report/block, moderation queue, hide/suspend | A-6, engineering §2 | F3-2 |
| F3-8 | Notifications (in-app) | activity feed C10 + badge MI-16 | pages.md | F3-5 |

## Phase 4 — Commerce

| ID | Unit | Delivers | Refs | Deps |
| --- | --- | --- | --- | --- |
| F4-1 | Request stepper + snapshot | 3-step flow, server-frozen snapshot, idempotent submit | flows/request §1–2, order-lifecycle | F2-3, F3-2 |
| F4-2 | Paystack integration + KYC | init/webhook (signature), payout accounts, KYC gating | flows/request §3, A-1/A-2 | F3-1 |
| F4-3 | Platform ledger | held/released/refunded states + money invariant test | order-lifecycle §3, engineering §4 | F4-2 |
| F4-4 | Order lifecycle engine | state machine, expiry + auto-confirm jobs, reminders | order-lifecycle §1 | F4-1 |
| F4-5 | Order threads | messaging scoped to orders, images | order-lifecycle §5 | F4-1 |
| F4-6 | Orders UI | B3/C8 lists, detail, timeline MI-14, payment box MI-15 | pages.md | F4-1..4 |
| F4-7 | Disputes | dispute flow, payout freeze, support routing | flows/request §4 | F4-3 |
| F4-8 | Push notifications | FCM: quote/paid/status/reminders | pages.md C-notes, order-lifecycle §4 | F4-4 |
| F4-9 | Earnings dashboard | designer balance/payouts view | pages.md B6 | F4-3 |

## Phase 5 — SMPL (gated on A-3 licensing outcome)

| ID | Unit | Delivers | Refs | Deps |
| --- | --- | --- | --- | --- |
| F5-1 | Licensing decision execution | Meshcapade quote → go/no-go | A-3 | —   |
| F5-2 | Accuracy benchmark harness | tape-vs-pipeline comparison suite | capture-qc §6 | —   |
| F5-3 | Pipeline v2 | QC → fitting → mesh girths → confidence (`method: smpl_v1`) | architecture §5, capture-qc §4 | F5-1, F5-2 |
| F5-4 | GPU deploy (cloud) | inference node pool / GPU Cloud Run | deployment.md | F5-3 |
| F5-5 | Landing demo media upgrade | real-pipeline demo replaces preview | pages.md A5 | F5-3 |

## Phase 6 — Media pipeline and Reels **[Specified 2026-12-04, not built]**

Social set (ruling C38, build order D64): starts after the phones carry the new design (C35). Rules: D68, D69, D80.

| ID | Unit | Delivers | Refs | Deps |
| --- | --- | --- | --- | --- |
| F6-1 | Video upload route | `api/uploads` accepts MP4/MOV/WebM on a `reel` or `story` ticket (today `415`), re-encodes inside the sandbox, sends it to the gate | flows/upload-gate.md §6, api.md §2.7 | F3-2 |
| F6-2 | `api/media` service | Python service on port 8085: job consumer, transcoder and live adapters behind `TRANSCODER` and `LIVE_PROVIDER`, compose and Helm entries | system-design.md §4, D69 | F6-1 |
| F6-3 | Transcode jobs | HLS ladder (240p to 1080p), poster frame, `MEDIA_JOB` rows, `media.transcode_*` events, failure codes | data-model.md §7.2, system-design.md §5.3 | F6-2 |
| F6-4 | Playback signing | Cloud CDN signed URL prefix per video; `playback` block on `GET /posts/{id}` | api.md §2.7, D68 | F6-3 |
| F6-5 | Reel posts | `POST.kind = reel`, hidden until `ready`, delete, report; composer on web and phone | pages.md D-3, api.md §2.7 | F6-3, F3-2 |
| F6-6 | Reels feed | `GET /reels` and `/reels/following`, For You heuristics (frozen 24 h snapshot), blends sponsored slots later | api.md §2.7 | F6-5, F3-3 |
| F6-7 | View counters | qualifying view rule, Redis count, one-minute flush to `post.view_count` | D80, data-model.md §7.7 | F6-5, FX-3 |
| F6-8 | Reels UI (phone) | Reels tab player, Reel Card in the feed, Reel Creator, profile Reels tab | pages.md D-3 | F6-5, F6-6 |
| F6-9 | Reels UI (web) | `/app/reels`, inline Reel Card, composer | pages.md D-3 | F6-8 |
| F6-10 | Reel trust and safety | reel reports, 30-day evidence hold, minors rules, upload-gate frames | flows/trust-safety.md §1, §3 | F3-7, F6-5 |
| F6-11 | Repost | `REPOST` table, `POST/DELETE /posts/{id}/repost`, `repost_count` in the post's transaction, attribution in the Following feed and `GET /reels/following`, `GET /profiles/{username}/reposts`; never for sponsored, stories, messages or live | data-model.md §7.9, api.md §2.3, pages.md D-3b, C43 | F6-5, F3-3 |
| F6-12 | Repost UI (phone and web) | Repost Control in the post action row and Reels rail, Reposted attribution row, Reposts profile tab, Undo toasts | pages.md D-3b | F6-11, F6-8 |

## Phase 7 — Stories **[Specified 2026-12-04, not built]**

| ID | Unit | Delivers | Refs | Deps |
| --- | --- | --- | --- | --- |
| F7-1 | Story tables and expiry | `STORY_ITEM`, `STORY_VIEW`, read-time expiry, purge sweep within one hour | data-model.md §7.1, D67 | F2-1 |
| F7-2 | Story create | photo or 15 s video through the gate, caps (30 a day), text overlay, look tag, audience | api.md §2.6 | F7-1, F6-1 |
| F7-3 | Tray and viewer API | `GET /stories/tray`, per-author stories, seen state, `POST /stories/views` | api.md §2.6 | F7-1, F3-3 |
| F7-4 | Viewer list | author-only `GET /stories/{id}/viewers`, view counter flush | D67, D80 | F7-3 |
| F7-5 | Stories UI (phone) | Story Tray on both list feeds (Live ring first when a followed host is live, F9-9), Story Viewer, Story Creator | pages.md D-1 | F7-2, F7-3 |
| F7-6 | Stories UI (web) | tray on `/app`, viewer modal, creator modal | pages.md D-1 | F7-5 |
| F7-7 | Story trust and safety | audience rules, minors (followers only), evidence hold, reports | flows/trust-safety.md §1, §3 | F3-7, F7-2 |

## Phase 8 — Messages **[Specified 2026-12-04, not built]**

| ID | Unit | Delivers | Refs | Deps |
| --- | --- | --- | --- | --- |
| F8-1 | Conversation tables | `CONVERSATION`, `CONVERSATION_MEMBER`, `MESSAGE` with row-level security (members only) | data-model.md §7.3 | F2-1 |
| F8-2 | Conversations and messages API | create (direct is idempotent by pair), send with `Idempotency-Key`, history, delete-for-everyone, read marker | api.md §2.8 | F8-1 |
| F8-3 | Message requests | Requests folder, accept and decline, one-message rule, mute on decline | D71, flows/trust-safety.md §4 | F8-2 |
| F8-4 | Groups | 2 to 32 members, add, remove, leave, title, mute | api.md §2.8 | F8-2 |
| F8-5 | `api/realtime` | Node WebSocket gateway on port 8086, `ws_ticket`, pointer pings, typing, Redis pub/sub | system-design.md §4, D70 | F8-2 |
| F8-6 | Inbox | read-time union of conversations and order threads, unread counts, badge | api.md §2.8, D71 | F8-2, F4-5 |
| F8-7 | Attachments and cards | image attachments through the `attachment` gate kind; shared look, Reel and story cards; story replies and reactions | api.md §2.8 | F8-2, F7-3 |
| F8-8 | Message pushes | immediate push, never for muted or Requests, in-app row is the source; the Messages switch off writes neither | D82 | F8-2, F4-8 |
| F8-9 | Chat UI (phone) | Inbox, Chat, New Message, New Group, Group Info, Request view | pages.md D-2 | F8-2, F8-5 |
| F8-10 | Chat UI (web) | `/app/messages` two-pane | pages.md D-2 | F8-9 |
| F8-11 | DM abuse controls | per-hour new-conversation caps, fan-out throttle, link and image holds, minors rules | flows/trust-safety.md §4 | F8-3, FX-9 |

## Phase 9 — Live and events **[Specified 2026-12-04, not built]**

| ID | Unit | Delivers | Refs | Deps |
| --- | --- | --- | --- | --- |
| F9-1 | Live tables and provider | `LIVE_STREAM`, `LIVE_COMMENT`, `api/media` live adapter (`gcp` or `mediamtx`) | data-model.md §7.4, D69 | F6-2 |
| F9-2 | Live lifecycle API | create, start, end, join, one live per host, 4 h cap, 5 min idle end | api.md §2.9, D73 | F9-1 |
| F9-3 | Live playback and counts | low-latency HLS URL, viewer count (Redis), peak | api.md §2.9, D80 | F9-2 |
| F9-4 | Live chat and hearts | comments (200 chars, 7 day store), ping plus fetch, slow mode, pin | api.md §2.9, D70 | F9-2, F8-5 |
| F9-5 | Live frame moderation | a frame every 10 s to the gate, unsafe cuts the stream, staff cut | flows/trust-safety.md §5, D73 | F9-2 |
| F9-6 | Replays | publish the recording as a `replay` post after transcode and gate | D73 | F9-2, F6-3 |
| F9-7 | Events and RSVP | `EVENT`, `EVENT_RSVP`, reminders (24 h, 15 min, live), `.ics`, share link | data-model.md §7.5, api.md §2.9 | F2-1, F4-8 |
| F9-8 | Fashion weeks | `FASHION_WEEK`, hub API, staff entry; empty until the research lands | D74 | F9-7 |
| F9-9 | Runways and events on Discover, Live ring (phone) | Live ring first in the story row, Discover section with Live Now strip, upcoming events, replays, fashion weeks (no Runways tab) | pages.md D-4, C43 | F9-3, F9-7 |
| F9-10 | Live UI (phone) | Live Viewer, Go Live setup, broadcast and summary | pages.md D-4 | F9-4 |
| F9-11 | Event UI (phone) | Event, Event Create, Event Attendees, Fashion Week | pages.md D-4 | F9-7, F9-8 |
| F9-12 | Live and events (web) | `/app/live`, `/app/events` | pages.md D-4 | F9-9..11 |

## Phase 10 — Ads and the ads manager **[Specified 2026-12-04, not built]**

After public launch (wave 9). Rules: D75 to D80; flow: [flows/ads.md](flows/ads.md). Money needs L22 (an ISO currency on every amount) first.

| ID | Unit | Delivers | Refs | Deps |
| --- | --- | --- | --- | --- |
| F10-1 | Rate card and currencies | `AD_RATE_CARD` seed, supported currencies and provider per currency, `GET /ads/rate-card` | flows/ads.md §2, D75 | L22 |
| F10-2 | Campaign tables and CRUD | `AD_CAMPAIGN`, `AD_CREATIVE`, draft edit rules, `Idempotency-Key` | data-model.md §7.6, api.md §2.10 | F3-1, F10-1 |
| F10-3 | Ad review | creative through the gate, text policy check, staff queue subject `ad`, rejection reasons | flows/ads.md §4, D79 | F10-2, F3-7 |
| F10-4 | Targeting and estimates | region, interests and followers audiences, `POST /ads/estimate` with the under-1,000 floor | flows/ads.md §3, D78 | F10-2 |
| F10-5 | Budget payment | pay after approval, Paystack or Stripe by currency, `ad_escrow` ledger accounts, reconciliation | flows/ads.md §5, D76 | F10-3, F4-2, F4-3 |
| F10-6 | Serving | sponsored slots in `GET /feed` and the story tray, caps, hide, fail closed | flows/ads.md §6, D77 | F10-5, F3-3, F7-3 |
| F10-7 | Impressions and clicks | `POST /ads/events`, `serve_id` check, Redis count, one-minute rollup | D80, data-model.md §7.7 | F10-6 |
| F10-8 | Spend and state | spend recognition from rollups, `ads.campaign_state`, budget used, end, unspent refund | flows/ads.md §5, D76 | F10-7, F4-3 |
| F10-9 | Reports and receipts | `GET /ads/campaigns/{id}/report`, receipts PDF | api.md §2.10 | F10-8 |
| F10-10 | Ads manager (web) | `/app/ads` list, create stepper, detail, billing | pages.md D-5 | F10-2..9 |
| F10-11 | Ads manager (phone) | list, Boost sheet from an own post, detail, create | pages.md D-5 | F10-10 |
| F10-12 | Sponsored UI | Sponsored chip, ad menu, Why am I seeing this, Hide this ad, Story Ad | pages.md D-5 | F10-6 |
| F10-13 | Ad trust and safety | report ad, five-reporter hold, minors never served | flows/trust-safety.md §6, D72 | F10-3, F10-6 |

## Cross-phase engineering units

| ID | Unit | Refs |
| --- | --- | --- |
| FX-1 | Error envelope + code middleware | engineering §1 |
| FX-2 | Authz capability middleware + matrix tests | engineering §2 |
| FX-3 | Rate limiting (shared Redis, X-5 index) | engineering §3 |
| FX-4 | Never-log CI grep gate | engineering §5 |
| FX-5 | build-and-test.yml + release.yml (deploys on merge) | deployment.md, X-6 |
| FX-6 | infrastructure-as-code stack (Cloud Run ×2, WIF, your secrets manager) | deployment.md §2 |
| FX-7 | E2E smoke suite (release gate) | engineering §4 |
| FX-8 | OTel instrumentation (traces/metrics/log bridge, env-gated export → the monitoring service) | engineering §Telemetry, X-9 |
| FX-9 | Age band middleware: reads `age_band` once per request and exposes it to every social handler (no ads, followers-only stories, DM and live limits); the field itself comes with the Age and Parent Consent screen | flows/trust-safety.md §3, D72 |
| FX-10 | Social rate limits: stories, messages, conversations, live comments, campaigns, events | api.md §3 |
| FX-11 | Counter flush sweeps: one-minute Redis to Postgres flush for views, impressions and live viewers | D80 |
| FX-12 | Evidence hold: 30-day copy of reported media and messages, separate from purges | flows/trust-safety.md §2, D81 |
| FX-13 | Social events on the bus: `media.*`, `live.*`, `ads.*` contracts and schemas (chat pings are Redis, not the bus) | system-design.md §5.3 |
