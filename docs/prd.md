# Apparule — Product Requirements Breakdown

> Source: "Apparule Product Requirement Document" (provided 2026-07-15) combined
> with the repository state on `main`. The linked
> [Figma file](https://www.figma.com/design/34GbYXm8TpxMMUaAGGuwMM/Apparule)
> currently contains an empty "Home" canvas, so the PRD's component table is the
> authoritative sitemap until designs land.
>
> Markers used throughout the docs set: **[PRD]** = stated requirement,
> **[Current]** = verified repository fact, **[Proposed]** = design decision
> introduced by this breakdown that needs ratification.

## 1. Product definition

Apparule is an open-source measurement and apparel platform: it collects,
stores, and manages customer physical dimensions and bridges that body data
into garment-production workflows. **[PRD]**

Two distinct things carry the name and must not be conflated:

| Surface | What it is | Commercial status |
| --- | --- | --- |
| The open-source product (this repo) | Go core API, Python measurement service, Next.js web, Flutter mobile | Free, self-hostable |
| Apparule Cloud | Hosted instances of the same stack, managed by Cuesoft | Separate commercial offering **[PRD §5]** |

`apparule.cuesoft.io` is the single web property serving both: product-led
landing, documentation hub, and the cloud access point. **[PRD §1.1]**

Owner ruling, 14 Dec 2026 (Q4): the open-source and commercial editions are the
same product, with the same features. They differ only in the landing and in
configuration, and anything hosted-only goes behind a capability
(`GET /api/v1/capabilities`). Apparule Cloud stays on the open-source edition
only (Q6).

## 2. Personas and jobs-to-be-done

| Persona | Job-to-be-done | Primary surface |
| --- | --- | --- |
| Fashion SMEs & tailors | Replace paper/manual measurement records; retrieve a customer's dimensions when producing a garment | Mobile app (capture) + cloud dashboard (manage) |
| Apparel product evaluators | Assess whether Apparule fits their workflow before committing | Landing page, interactive walkthrough |
| Software engineers | Integrate measurement APIs into their own apps; contribute to the project | Developer docs, API reference, GitHub |
| Internal Cuesoft teams (CueLABS™) | Product experimentation and talent development | Whole stack |

Mobile-first bias: tailors and fashion SMEs predominantly operate on phones, so
measurement entry must be touch-friendly and responsive. **[PRD §5]**

## 3. Functional requirements

### 3.1 Stated requirements (web property)

| ID | Requirement | Priority | Expanded acceptance criteria |
| --- | --- | --- | --- |
| APP-001 | Open-Source Gateway | Must | Prominent GitHub link + contribution guidelines from the landing page; repository README/CONTRIBUTING are the landing targets. |
| APP-002 | Cloud Access Flow | Must | Sign-in via `account.cuesoft.io` *(X-1: in-app Google sign-in with an API-issued session, interim)*; authenticated users can request a cloud instance; request is tracked and acknowledged. Users must accept product-specific ToS (data retention + accuracy disclaimer) before cloud access. **[PRD §7]** |
| APP-003 | SMPL Pipeline Demo | Should | Visual/video walkthrough of the SMPL-based measurement process embedded on the landing page. |
| APP-004 | API Reference | Should | Searchable API documentation for third-party integration. |
| APP-005 | Privacy Disclosure | Must | Explicit page/section describing how measurements and personal physical data are handled, linking to the Apparule clause in `privacy.cuesoft.io`. |

### 3.2 Ecosystem requirements

| ID | Requirement | Notes |
| --- | --- | --- |
| ECO-AUTH | All login/session management via `account.cuesoft.io` *(X-1 hardened: in-app Google-only sign-in handled by `api/common` now; facade later)* | Not blocking (D1 demoted). **[PRD §4.2]** |
| ECO-SUPPORT | Route active users needing help to the Apparule support page (`/support`: email and phone) | Link-out only in v1. |
| ECO-ANALYTICS | Track "Demo Starts" and "GitHub Clicks" via the monitoring service | Depends on the monitoring service exposing a generic event-ingestion API (cross-repo dependency D2, the monitoring service currently has none). |

### 3.3 Implied platform requirements **[Proposed]**

The executive summary ("collecting, storing, and managing customer physical
dimensions … actionable garment production workflows") implies product
capabilities beyond the web property. Made explicit so they can be scheduled:

| ID | Requirement | Rationale |
| --- | --- | --- |
| PLAT-001 | Server-side measurement records | Today `POST /measure` is stateless; nothing is stored anywhere but the phone. "Storing and managing" requires persistent records. |
| PLAT-002 | Customer management | A tailor manages many customers, each with measurement history. |
| PLAT-003 | Real authentication | `api/common` runs Google OAuth (PKCE) sign-in, rejects unverified Google emails and issues its own session JWT and cookie (X-1); no email or password endpoint exists. Real identity is a precondition for storing sensitive records. |
| PLAT-004 | Garment-workflow export | The "bridge to production" — export measurement sets in shareable/printable form (v1: PDF/CSV export; later: size-chart mapping). |
| PLAT-005 | SMPL measurement pipeline | Upgrade from the current 2-D landmark approach to SMPL-based 3-D body modeling (see architecture.md §5 for the technical gap and licensing note). |

## 4. Non-goals (v1)

- Building `account.cuesoft.io`, `clients.cuesoft.io`, or `privacy.cuesoft.io`
  themselves — they are ecosystem dependencies, consumed not implemented here.
- A general shop: carts, stock levels or a catalogue of ready-made goods.
  Commissions are in scope since the social-commerce expansion (§9): a request
  carries a measurement snapshot, the buyer pays by hosted checkout, payment is
  held until delivery and then paid out to the designer.
- Garment CAD or pattern drafting.
- Real-time in-browser 3-D fitting; the SMPL demo is pre-rendered media. **[PRD APP-003]**
- Direct integrations with garment factories (v1 bridges via exports).

## 5. Brand & content requirements

- Aesthetic: product-led, technical, visual; high-quality product screenshots,
  workflow diagrams, code-style documentation blocks. **[PRD §2]**
- Subtle Afrocentric geometric patterns for Cuesoft ecosystem alignment. **[PRD §2]**
- Terminology: "AI-assisted body modeling" in marketing copy; "SMPL pipeline"
  reserved for developer docs. **[PRD §6]**
- CTAs: "Try Apparule Cloud", "View on GitHub". Book a Demo and case studies were dropped on 13 Dec 2026.

## 6. Compliance & safety requirements

| Concern | Requirement |
| --- | --- |
| Data classification | Measurements + body images are **high-sensitivity personal data**; handling rules in data-model.md §4. **[PRD §7]** |
| Privacy disclosure | Site links to the Apparule-specific clause in `privacy.cuesoft.io` (APP-005). |
| Terms gate | Cloud users must accept product-specific ToS covering data retention and measurement-accuracy disclaimers *before* access. Consent must be recorded (data-model.md `ConsentRecord`). |
| Accuracy disclaimer | Measurements are estimates; garment production decisions are the user's responsibility. Surface wherever measurements render. **[Proposed]** |

## 7. Success metrics

| Metric | Source | Requirement |
| --- | --- | --- |
| Demo Starts | Monitoring service event from walkthrough/demo CTA | ECO-ANALYTICS **[PRD]** |
| GitHub Clicks | Monitoring service event from APP-001 gateway | ECO-ANALYTICS **[PRD]** |
| Cloud instance requests | api/common (APP-002 flow) | **[Proposed]** |
| Measurement sessions created / stored records | api/common | **[Proposed]** — the core-value metric |

## 8. Open questions

1. ~~**`account.cuesoft.io` contract**~~ **RESOLVED (X-1)**: in-app Google-only sign-in handled by `api/common` (Google OAuth with PKCE, API-issued session JWT and cookie); the facade comes later. Original question, protocol (OIDC? opaque token introspection?),
   token audience/claims, and timeline. Blocks APP-002 and PLAT-003's final shape
   (roadmap D1). Interim: local JWT auth hardened enough for records **[Proposed]**.
2. ~~**Cloud instance model**~~ **RESOLVED (A-5)**: request queue + manual provisioning. Original, "request a cloud instance" reads as
   instance-per-customer provisioning rather than one multi-tenant app. v1 treats
   it as a *request queue + manual provisioning* (helm chart already exists per
   instance) **[Proposed]**, confirm.
3. ~~**SMPL licensing**~~ **RESOLVED (A-3)**: launch on 2-D, licensing quote in parallel. Original — SMPL model weights are free for research; commercial use
   requires a license from Meshcapade/MPI. The hosted commercial cloud likely
   needs SMPL commercial licensing or an alternative body model. Must be resolved
   before PLAT-005 ships in cloud (roadmap risk R1).
4. ~~**Where records live**~~ **RESOLVED (X-5), then S-3 (2026-10-20)**: Postgres, `api/common` its only client. Original question — the README named both Firestore and managed Postgres.
   data-model.md proposes Postgres as the system of record; confirm.
5. **Figma designs** — Home canvas is empty; landing implementation (roadmap P0)
   needs the design pass, or we proceed with a standards-based layout and
   retrofit.
6. **OPEN (tracked)**: hero H1 copy (pages.md A2, owner: brand pass) and the
   Discord server URL (pages.md A8, owner: community setup) are unresolved
   content dependencies for Phase 0.
7. **Metrics targets**: prd §7 metrics are baseline-gathering in v1 — numeric
   targets set after 90 days of data **[Decided]**.

---

## 9. Scope expansion — social commerce (2026-07-16) **[Specified]**

Apparule is a **social network**: users add/take measurements; designers post
outfits; users like, save, share, and **commission** outfits — a request
carries the user's measurement snapshot; the designer produces the garment and
**gets paid**. Look and feel: **instagram.com** (design.md). Platform
structure: public home page + web dashboard + mobile app (mobile is the
primary social surface; all products converge on this three-surface parity).

- New requirement register: SOC-001…010 in [pages.md](pages.md) (feature
  delta table). PLAT-001/002 (records) become the **measurement vault**
  feeding SOC-004.
- Page/screen inventory: [pages.md](pages.md). Design system +
  microinteractions: [design.md](design.md).
- New open questions: payment provider + escrow model + platform fee
  (SOC-006); UGC trust & safety baseline (SOC-009) required before public
  launch; designer verification (KYC for payouts).
- Docs platform **[Specified]**: product docs on GitBook (Git-synced from
  this `docs/` folder); API reference via Scalar from OpenAPI.

---

## 10. Scope expansion, the full social set (2026-12-04, ruling C38) **[Specified, not built]**

Apparule is **primarily a social media app for fashion** (C28, C38). Beyond follows, the home feed, likes, saves, comments, explore, in-app
notifications and order threads (features.md Phases 3 and 4), the product carries stories, short video, direct messages, live and events, and
self-serve ads. The code has none of this yet; build starts after the new-design apps are on the owner's phones (C35) and the measurement lanes close.

| Persona | Job-to-be-done | Surface |
| --- | --- | --- |
| Fashion fans | Watch looks and runway walks, follow designers, message people, go to a show | Home, Reels, Discover (Runways and events), Messages |
| Creators (any account, designers for Reels) | Share a story, post a Reel, host a live show, announce an event | Story Creator, Reel Creator, Go Live, Event Create |
| Designers and brands | Promote a look or a story to people who would like it, in any currency, and see the result | Ads Manager, Boost Sheet |
| Staff (moderators) | Review reports, ads and appeals, cut a live stream | Moderation queue |

### 10.1 Requirements

| ID | Requirement | Priority | Acceptance |
| --- | --- | --- | --- |
| SOC-010 | Direct messages: one-to-one and group (2 to 32), open to any account, Requests folder, order threads in the same Inbox | Must | A first message from a non-follower lands in Requests with no push; a blocked pair gets the same `messaging_unavailable` as any refusal; text 1000 characters, one image per message; delete for everyone leaves a tombstone |
| SOC-011 | Stories: photo or 15-second video, 24 hours, tray on the feed, viewer, creator, replies as messages | Must | An item is invisible the second it expires and purged within an hour; only the author sees viewers; 30 a day |
| SOC-012 | Short video: Reels in the feed and a full-screen tab | Must | 3 to 90 seconds, gated, transcoded to HLS, hidden until ready; likes, comments, saves, "Request this look" work as on a post |
| SOC-013 | Live runway streams | Must | A designer of 18 and over streams up to 4 hours; frames are checked every 10 seconds and an unsafe frame cuts the stream; viewers chat and send hearts |
| SOC-014 | Events and fashion weeks | Must | Free events with RSVP, reminders, calendar file and share link; fashion weeks entered by staff (empty until the research lands) |
| SOC-015 | In-feed ads: promoted posts and story ads | Must | Fixed price per 1,000, labelled Sponsored, capped at 3 a day per viewer in the feed and 2 in stories, never to under-18s, hide and report on every ad |
| SOC-016 | Ads manager: budget, audience, dates, billing in any currency (C37), reports, receipts | Must | Pay after approval, refund the unspent remainder within one business day, Paystack for its currencies and Stripe for the rest |
| SOC-017 | Trust and safety for all of it | Must | Reports on every new subject, evidence hold of 30 days, minors rules, DM abuse limits, ad review ([flows/trust-safety.md](flows/trust-safety.md)) |

Surfaces: [pages.md](pages.md) Part D. Features by phase: [features.md](features.md) Phases 6 to 10. Flows: [flows/ads.md](flows/ads.md), [flows/trust-safety.md](flows/trust-safety.md).

### 10.2 Compliance and safety additions

| Concern | Requirement |
| --- | --- |
| Minors | Accounts of 13 to 17 (13+ with a parent's consent) are never served an ad, post stories to followers only, receive messages only from people they follow or other minors, cannot host live and carry no location on anything they create (flows/trust-safety.md §3) |
| Direct messages | Encrypted in transit and at rest, not end to end, so a report can carry the reported messages; never logged; staff read a message only through a 30-day evidence hold |
| Advertising | Targeting uses only what the product holds (region, interests from likes and follows, followers, age 18 and over); never the vault, measurements or orders; no third-party networks or uploaded lists (00-PROJECT) |
| Accuracy disclaimer | An ad may not claim a guaranteed or perfect fit; measurements are estimates (§6) |
| Fashion-only | Stories, Reels, live frames and ad creatives pass the upload gate (C25) |

### 10.3 Success metrics (baseline-gathering, as §7)

| Metric | Source |
| --- | --- |
| Story views, Reel qualifying views, live peak viewers | the counters of data-model.md §7.7 |
| Conversations started, request accept rate | `common` |
| RSVPs going, events with a live stream | `common` |
| Campaigns approved, impressions, click-through, spend by currency | `AD_ROLLUP` and the ledger |

### 10.4 Open questions (owner-only)

1. Tax on ad sales (receipts carry none, D76).
2. Stripe keys for non-Paystack currencies (C37); Stripe-only currencies answer "not available" until then.
3. A music library for Reels (none in the first release, D68).
4. Paid event tickets (events are free, D74).
5. The fashion-weeks research (`~/Code/handoff/apparule/research/`, absent on 4 Dec 2026): the hub ships empty.
