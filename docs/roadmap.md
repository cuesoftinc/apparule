# Apparule — Roadmap

> Phases turn the PRD/current-state gap (api.md §3) into an ordered plan. Each
> phase is shippable on its own. The phase sections keep their original scope;
> what is built is the Status section below.

## Phase 0 — Web property foundation

**Goal:** apparule.cuesoft.io stops being a template and becomes the product's
home. Everything here is achievable without new backend capabilities.

| Item | Requirement | Notes |
| --- | --- | --- |
| Landing page: hero, problem statement, cloud-vs-OSS comparison, CTAs | APP-001, PRD §3/§6 | Figma Home canvas is currently empty — either the design pass happens first or we ship a standards-based layout and retrofit (prd.md §8.5) |
| Interactive walkthrough (static/scripted, no live pipeline) | PRD §3 | Multi-step visualization of measurement entry → report |
| Docs hub `/docs` with deploy guides + SMPL explainer | APP-003 (explainer), APP-004 (seed) | Content sources: repo docs, README |
| API reference `/docs/api` rendering the api/common OpenAPI spec | APP-004 | Search can be client-side (flexsearch) at this scale |
| Privacy disclosure page | APP-005, D3 | Links to Apparule clause on privacy.cuesoft.io |
| Analytics events: Demo Starts, GitHub Clicks | ECO-ANALYTICS | **Blocked by D2** (the monitoring service event API) — ship with a no-op/queued client wrapper so events flow the day D2 lands |

**Exit criteria:** PRD §3 sitemap fully served; APP-001/005 acceptance met;
Lighthouse mobile score ≥ 90 (PRD's mobile-first bias).

## Phase 1 — Trustworthy auth + cloud access flow

**Goal:** APP-002 end-to-end, on real identity.

| Item | Requirement | Notes |
| --- | --- | --- |
| Replace auth stubs with Google-only sign-in in `api/common` (X-1 hardened); email endpoint deleted with no successor | PLAT-003 | flows/auth.md is the contract; removes the `TODO(security-prd)` debt |
| `account.cuesoft.io` integration once contract exists | ECO-AUTH, D1 | Until then the hardened local auth carries the flow |
| Consent gate (ToS + retention + accuracy disclaimer) | PRD §7 | `CONSENT_RECORD` model |
| Instance request flow + minimal dashboard page | APP-002 | Queue + manual ops provisioning via existing helm chart (prd.md §8.2) |

**Exit criteria:** a signed-in user can accept terms and file an instance
request; requests visible with status; zero unauthenticated access to any
record endpoint.

## Phase 2 — Measurement platform (the core product)

**Goal:** PLAT-001/002/004 — records exist server-side and survive the phone.

| Item | Requirement |
| --- | --- |
| Postgres data layer (S-3) + repository layer — **built 2026-10-20** | data-model.md |
| Customers CRUD + workspace scoping | PLAT-002 |
| Measurement sessions: create-then-upload → api/segmentation over Kafka → persisted results — **built** | PLAT-001 |
| Manual corrections (append-only) | data-model.md §2 |
| Exports (PDF/CSV, signed URLs) | PLAT-004 |
| Flutter: wire capture flow to sessions API; dashboard: records UI | PLAT-001/002 |
| Retention automation for capture assets | PRD §7 |

**Exit criteria:** capture on phone → stored session → visible in dashboard →
exported PDF, with images auto-purged at `retention_until`.

## Phase 3 — SMPL pipeline

**Goal:** APP-003 (demo) fully honest, PLAT-005 delivering girth measurements.

| Item | Notes |
| --- | --- |
| **Licensing decision first** (risk R1) | SMPL commercial license vs alternative body model — gates everything below for cloud use |
| Research spike: single-image SMPL fitting (HMR-family) accuracy on target demographics | Includes accuracy benchmark harness vs tape measurements |
| Pipeline v2: QC gate → fitting → mesh girths → confidence (architecture.md §5) | `method: smpl_v1`, additive response schema |
| Demo media for landing | APP-003 — can precede production pipeline |
| GPU inference deployment (cloud node pool) | Self-hosted default remains CPU 2-D method |

**Exit criteria:** side-by-side accuracy report published in docs; cloud
sessions can select `smpl_v1`; landing demo reflects the real pipeline.

## Dependencies

| ID | Dependency | Owner | Blocks |
| --- | --- | --- | --- |
| D1 | `account.cuesoft.io` facade | Cuesoft ecosystem | Nothing (X-1: API-driven Google sign-in ratified as the interim; facade is cosmetic later) |
| D2 | Monitoring service generic event-ingestion API | The monitoring service (its PRD names it the ecosystem tracker) | ECO-ANALYTICS in Phase 0 |
| D3 | Apparule clause on privacy.cuesoft.io | Cuesoft legal/content | APP-005 copy |
| R1 | SMPL commercial licensing | Product decision | Phase 3 in cloud |

## Sequencing rationale

Phase 0 needs no one's permission and creates the public face; Phase 1 makes
identity real (a hard precondition for storing body data); Phase 2 is the
value core and the biggest engineering slice; Phase 3 is the differentiator
but carries research + licensing risk, so it rides last with a demo shipped
early (Phase 0 explainer, Phase 3 media upgrade).

---

## Revision — social commerce expansion (2026-07-16)

The 2026-07-16 scope expansion (instagram-feel social commerce: posts, likes,
requests with measurement snapshots, designer payments) re-shapes the phases.
Phases 0–1 stand (home page per pages.md Part A; real auth). The build order
after them becomes:

- **Phase 2 — Vault + capture** (unchanged core, reframed): measurement vault
  = the social profile's data spine (pages.md B4/C6-C7).
- **Phase 3 — Social graph & feed**: designer profiles, posts, follows,
  likes/saves/comments, explore (SOC-001…003, 007).
- **Phase 4, Commerce**: requests + snapshots + order lifecycle + threads +
  payments/escrow/payouts (SOC-004…006), payment provider + KYC decisions
  gate this phase.
- **Phase 5 — SMPL pipeline** (was Phase 3): unchanged content; now also
  feeds richer snapshots into requests.

Trust & safety (SOC-009: report/block/moderation) ships **with** Phase 3, UGC without moderation doesn't go public.

Exit criteria for the revised phases: **P2 (Vault)** capture→save→history on
both surfaces with QC codes + retention job live; **P3 (Social)** post→follow
→feed→like/save/comment E2E with T&S actions working and counters reconciling;
**P4 (Commerce)** request→quote→pay→deliver→payout on Paystack sandbox with the
money invariant green and disputes freezing payouts; **P5 (SMPL)** accuracy
report published + cloud girth sessions selectable. Platform parity note: web dashboard
and mobile ship each phase together (shared component naming, design.md §6).

---

## Status — as built (2026-12-10)

Read from the code and the changelog (v1.1.0), phase by phase. Done means built in
the code with its tests; the production launch is a separate step.

| Phase | Status | What is left |
| --- | --- | --- |
| **0 Web property** | Built: landing, API reference at `/docs/api`, support and child-safety pages; the docs, privacy and terms link out from the footer | The analytics events wait on D2 (monitoring service event API) |
| **1 Auth and cloud access** | Built: Google, Sign in with Apple and emailed or texted codes, consent gate, instance requests | `account.cuesoft.io` facade (D1) is cosmetic |
| **2 Vault and capture** | Built: sessions, two-pose capture, QC codes, corrections, exports, retention sweeps, on web and mobile | Two-view benchmark that calibrates `mediapipe_2d_v2` (capture-qc.md §3) |
| **3 Social graph and feed** | Built: profiles, posts, follows, likes, saves, comments, explore, reports, blocks, moderation queue | None |
| **4 Commerce** | Built: requests, quotes, held payment, shipping, delivery, disputes, reviews, payouts through Paystack and Stripe Connect | None |
| **5 Body model** | Partly built: the Anny 3D body fit (`anny_fit_v1`) and Try On run; the SMPL path waits on the licence decision (R1) | R1; accuracy report against tape measurements |
| **6 Media and Reels** | Built: `api/media` transcodes video, Reels feed, signed playback | Google Transcoder and CDN key in the IaC for the cloud |
| **7 Stories** | Built: create, tray, viewers, replies, 24-hour purge | None |
| **8 Messages** | Built: Inbox, Requests, groups, `api/realtime`, attachments, abuse controls | None |
| **9 Live and events** | Built: live lifecycle, chat, replays, events, RSVPs, fashion weeks, tickets, organisers, models, press | Live provider in the IaC for the cloud |
| **10 Ads** | Built: rate card, campaigns, review, payment, serving, reports, receipts | Stripe keys for Stripe-only currencies (R3) |

Open work is tracked as GitHub issues, not here.

---

## Revision, the social set (2026-12-04, ruling C38)

Apparule is primarily a social media app (C28, C38), so the plan carries stories, short video, direct messages, live and events and self-serve
ads in the same product. **Placement (consistent with C18):** nothing here starts before the new-design apps run on the owner's iPhone and Samsung
(C35) and the measurement lanes (C18 priorities 1 to 3) close; each phase is built on the phone first and the web follows in the same phase once the phone
row is accepted (C18 priority 5). Trust and safety ships inside each phase, never after (D64).

| Phase | Holds | Wave (05-WAVES) | Needs first | Exit criteria |
| --- | --- | --- | --- | --- |
| **6 Media pipeline and Reels** | video upload route, `api/media`, HLS transcode, signed playback, Reel posts, Reels feed, view counters | 7 Video and For You | phones (C35); Google Transcoder API and Cloud CDN key in the IaC | upload → gate → transcode → plays in the feed and the Reels tab on both phones and the web; a refused or failed video never reaches a feed |
| **7 Stories** | story tables and purge, create, tray, viewer, viewers list, creator | follows 7 | 6 (video) | a story posts, shows in the tray, is seen, and is gone within an hour of its 24 hours; viewers visible to the author only |
| **8 Messages** | conversations, Requests, groups, `api/realtime`, Inbox union with order threads, attachments, pushes, abuse controls | follows 7 | 7 (story replies), FX-9 | two phones chat in real time over a socket and by polling when the socket is down; a stranger's message waits in Requests; a block reveals nothing |
| **9 Live and events** | live lifecycle, playback, chat and hearts, frame moderation, replays, events, RSVPs, fashion weeks | follows 7 and 8 | 6 (`api/media`), 8 (realtime) | a designer of 18 and over goes live from the phone, viewers watch and chat, an unsafe frame cuts the stream, the replay publishes; an event reminds its RSVPs |
| **10 Ads and the ads manager** | rate card, campaigns, review, targeting, payment, serving, impressions, spend, reports, receipts, Sponsored UI | 10 Promoted posts, after 9 Public launch | L22 (a currency on every amount), Stripe keys for Stripe-only currencies (owner), 7 (story ads) | a designer pays a budget in NGN, USD, GBP or EUR, the ad paces in the feed and stories with its label and caps, the report and the ledger agree, and the unspent remainder refunds |

Not in these phases (decided, rulings D64 to D86 in the handoff rulings): story highlights and an archive, a music library, paid event tickets, an ad auction, ads to anyone under 18, end-to-end encrypted messages.

New dependencies:

| ID | Dependency | Owner | Blocks |
| --- | --- | --- | --- |
| R2 | Google Transcoder API, Live Stream API and a Cloud CDN signed-URL key in `cuesoft-iac` (applied only on the owner's go, C17) | engineering | Phases 6 and 9 in the cloud (compose runs ffmpeg and MediaMTX meanwhile) |
| R3 | Stripe keys (C37) | the owner | Phase 10 for Stripe-only currencies |
| R4 | The fashion-weeks research | research | filling `FASHION_WEEK`; nothing else |
| R6 | L22, multi-currency prices | commerce lane | the money fields of Phase 10 |
