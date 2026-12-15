# Apparule — Pages, Screens & Features

> Every surface of the product, to component level, referencing the design
> system and microinteractions in [design.md](design.md) (`MI-n`). Three
> parts: **A** public home page, **B** web dashboard, **C** mobile app.
> The social model (posts, likes, requests, payments) is the 2026-07-16
> scope expansion **[Specified]**; entities in [data-model.md](data-model.md) §5.
> **Part D** (2026-12-04, ruling C38) adds the rest of the social set: stories,
> Reels, direct messages, live and events, ads and the ads manager, with every
> screen's states. **[Specified, not built]**; entities in
> [data-model.md](data-model.md) §7, endpoints in [api.md](api.md) §2.5 to §2.10.

## Part A — Public home page (apparule.cuesoft.io)

Standard CueLABS™ open-source product site (shared pattern across the three
products **[Specified]**): present the product → developers can set it up →
community links → preview → dual CTA **Try Cloud** / **Self Host**.

| # | Section | Content & components | Interactions |
| --- | --- | --- | --- |
| A1 | Nav bar | logo · text links Features · For designers · Docs (GitBook) · GitHub · theme toggle · **Sign in** (gradient CTA, `/signin`) — the parity-canon inventory (design.md §8.2b); the runtime star-count badge is A7b's alone | sticky, blurs on scroll; `github_click` fires on the GitHub link |
| A2 | Hero | H1 "Precision measurement meets social fashion" (copy pass pending); subcopy; dual CTA **Try Cloud** / **Self Host**; hero visual: phone frame auto-playing a silent feed→capture→request loop | CTA hover lifts 2px; visual loop pauses on hover/reduced-motion |
| A3 | Problem strip | 3 stat cards (manual-measurement error, fragmented records, lost designer reach) | cards fade-up on scroll-into-view (once) |
| A4 | Product walkthrough | 4-step horizontal scroll-jacked panel (Capture → Vault → Discover → Commission), each step = **real screen thumbnail** (exported from the Stage-4 Figma frames, not illustrative art **[Specified 2026-07-18]**) + 2 lines | step dots + keyboard arrows; scroll-jack disabled on mobile (vertical stack) |
| A4b | Feature deep-dives **[Specified 2026-07-18]** | benefit-led split panels (alternating media/text) going deeper than A4's steps: Capture ("a tape measure that lives in your camera"), Vault (history, freshness, consent), Discover & Commission (measurements attached, escrow-protected payment) — each = benefit headline · 2–3 line body · real screen thumbnail · quiet link (docs deep-dive) | panels fade-up on scroll-into-view (once, same rule as A3) |
| A5 | SMPL/AI section (APP-003) | short explainer "AI-assisted body modeling", looping landmark-constellation animation (same asset as MI-12), link → GitBook deep-dive | |
| A6 | For designers | split panel: "Post outfits, get commissioned, get paid" + earnings screenshot | |
| A7 | Open-source section | `docker compose up` snippet with copy button · architecture mini-diagram · GitHub + CONTRIBUTING links | copy button ✓ morph |
| A7b | For developers — Contribute **[Specified 2026-07-18]** | stack line (Flutter · Go `api/common` · Node `api/uploads` · Python `api/segmentation` + `api/commerce`, architecture.md) · "interesting problems" list (on-device capture QC, escrow ledger, single-image SMPL fitting) · links: good-first-issues filter, CONTRIBUTING.md, Discord · GitHub star badge (the live count is populated at runtime; static designs render the badge with no number per the accuracy standard, design.md §8.2b — the only star-count badge on the page) | link cards lift 2px on hover; `github_click` fires here too; star count animates count-up once |
| A7c | Self-host **[Specified 2026-07-18]** | data-ownership pitch (your measurements on your own metal — nothing leaves your server) · tabbed snippet **Docker Compose \| Helm** (CodeSnippetBlock `tabs=docker/helm`): mirrored two-line commands — `git clone https://github.com/cuesoftinc/apparule` then `cd apparule && APPARULE_TRIAL=1 make selfhost-up` (published images, no build, no token) vs `cd apparule && APPARULE_TRIAL=1 make helm-selfhost` (dependencies, secrets and chart on the current cluster); the trial flag is shown so nobody runs log-only mail unknowingly — only the final command differs **[Ratified 2026-07-20]** · "what ships" list (`common` · `uploads` · `segmentation` · `commerce` · `web`, per docker-compose.yml) · link → docs quickstart (GitBook) | copy button ✓ morph (shared with A7); `self_host_click` fires here too |
| A8 | Community | Discord card (member count), roadmap link, CueLABS™ note; the count is Discord's public invite `approximate_member_count`, read on the server and cached for an hour, shown as "{count} members · " before the neutral line, and any failure keeps the neutral line alone (no secret, no invented number) | |
| A9 | Cloud vs Self-host table (PRD §3) | feature comparison; Cloud column ends in Try Cloud CTA, OSS column in Self Host (→ docs quickstart) | |
| A9b | FAQ **[Specified 2026-07-18]** | 4–5 product Q&As as accordion rows: "How accurate are the measurements?" · "Who can see my measurements?" (never public; snapshot only inside a request) · "How do designers get paid?" (escrow → payout, order-lifecycle.md) · "Can I self-host?" (→ A7c) · "Is it really open-source?" (license) | one panel open at a time; rows deep-linkable (`#faq-n`) |
| A9c | Final CTA band **[Specified 2026-07-18]** | full-width gradient band: one-line close + dual CTA **Try Cloud** / **Self Host** (repeats the A2 pair — last conversion point before the footer) | CTA hover lifts 2px (as A2); `try_cloud_click` / `self_host_click` |
| A10 | Footer | brand block (wordmark + tagline) · Product / Docs / Community / Legal link columns, privacy (APP-005), terms and status live in the Legal column (`privacy/terms/status.cuesoft.io`) · legal bar `© Cuesoft Inc. 2026. Apparule™ is a Product of Cuesoft Inc. All Rights Reserved.` with security-policy link (SECURITY.md) · English language selector, the parity-canon inventory (design.md §8.2b) | |

Analytics events (→ the monitoring service, D2): `page_view`, `demo_start` (A4 engage),
`github_click` (A1/A7), `try_cloud_click`, `self_host_click`. **[PRD + Specified]**

Docs: hosted on **GitBook** (Git-synced from this `docs/` folder) **[Specified]**;
API reference via **Scalar** rendering the OpenAPI spec (docs/api/openapi.yaml)
embedded at the public `/docs/api` route — the footer Docs column's
"API reference" links it. **[Ratified 2026-07-20]**

## Part B, Web dashboard (`apparule.cuesoft.io/dashboard`, canonical [Decided]; "B" routes below are relative to it)

Desktop adaptation of the mobile IA (design.md §2 layout). Left rail: Home,
Explore, Create, Orders, Vault, Profile, Settings; bottom of rail: theme
toggle, support (`/support`, the Apparule support page).

### B1 `/app` — Feed
- Story rail (fresh outfits from followed designers, MI-8) above feed.
- `PostCard` column (630px): MI-1/2/3/4/9 all active; "Request this outfit"
  CTA on designer posts → request stepper (MI-10) in modal.
- Right column: own measurement-freshness card (MI-11) + suggested designers
  (Follow, MI-7).
- States: skeleton (MI-19) · empty ("Follow designers to fill your feed" +
  explore CTA) · caught-up divider (MI-6).

### B2 `/app/explore` — Discover
- Search bar (designers, styles, tags) with recent-searches dropdown.
- Masonry grid of outfit posts (1:1 crops); hover: like/comment counts
  overlay fade-in 120ms; click → post modal (IG desktop pattern: media left,
  detail right).
- Filter chips: style tags, price band, turnaround (≤1w / ≤2w / ≤1m), "Near me", Near me re-ranks results (city > state > country); it is not a hard filter **[Revised 2026-07-19]**
, proximity ranking by designer `profile_location` (data-model.md §2,
  X-10 tier 1); designers without a location simply don't rank in proximity
  results (no hard gate).
- Post permalinks: every post has a public web route `/p/{post_id}` (share
  target for MI-9; renders post detail, request CTA for signed-in users).
- Search-results state **[Specified 2026-07-18]**: submitting a query swaps
  the masonry for sectioned results, Designers (UserRow list, Follow MI-7)
  above Posts (grid), with per-section empty copy ("No designers match…").

### B3 `/app/orders` — Requests & orders (both roles)
- Tabs: **As customer** / **As designer** (designer tab only when creator
  profile enabled).
- `RequestCard` list; status pills (MI-14): `requested → quoted → paid →
  in_progress → shipped → delivered` (+ `refunded`, `declined`, `disputed`,
  `cancelled`).
- Click → order detail: outfit summary · **measurement snapshot** (the exact
  values sent, immutable) · thread (MI-17) · timeline (MI-14) · payment box
  (MI-15: quote → pay → escrow-held → released on delivery confirm)
  **[Proposed payment model — ratify]**.
- Designer actions per state: quote (price + due date) / decline with reason /
  mark in-progress / mark shipped (tracking optional) ; customer: pay, confirm
  delivery (releases payout), open dispute.
- Decline-with-reason sheet (designer) **[Specified 2026-07-18]**: reason enum
  (Select, design.md §8.2b) + optional note — reason required per
  flows/designer.md §2; sets the `declined` pill + notifies the customer.
- Order dispute flow (either party, order-lifecycle.md §1) **[Specified
  2026-07-18]**: open from paid/in_progress/shipped → reason picker + note →
  order enters `disputed` (payout frozen, PaymentBox dispute-frozen state
  MI-15) → staff-resolved thread (resolve = support/admin only).

### B4 `/app/vault` — Measurement vault
- Header: freshness ring avatar (MI-11) + "Retake" CTA → capture options
  (photo upload / manual entry MI-13). Web capture is **upload-only
  [Decided 2026-07-22, M-12]**: two files (front + side) into the same
  per-pose QC pipeline — no webcam flow (full-body webcam capture is
  rejected UX: desk-height lens, unreachable controls); the options sheet
  carries a "best experience: guided capture on the mobile app" hint.
  Phone hand-off QR was CUT from scope — mobile capture covers it
  **[Decided]**.
- `MeasurementCard` grid (shoulder, hip, +SMPL girths when available) with
  history sparklines; tap → history sheet (sessions list, method chips,
  delete session).
- Consent + retention notice inline (data-model.md §4); "Download my data" /
  "Delete all" links (rights parity with a sibling product **[Proposed]**).

### B5 `/app/create` — Post an outfit (designer)
- Entry **[Decided 2026-07-22, M-11]**: the rail's Create action opens the
  two-option chooser, "Take measurements" (→ B4 capture options) +
  "Post an outfit" (here; designer-gated, non-creators land on the
  upsell below).
- Dropzone (≤10 media, reorder by drag; MI-4 preview) → details form
  (caption, style tags, base price or "quote on request", turnaround days,
  fabric notes) → publish. Media limits **[Decided]**: images in a post (a video is a Reel, Part D-3), ≤10 items, ≤10 MB each, JPEG/PNG/WebP, client-resized
  to ≤2048px long edge; alt text required (default "Outfit by {designer}").
- Non-creator users see the creator-profile upsell here ("Become a designer").

### B6 `/app/{username}` — Profiles
- Designer: avatar + story ring, follower/following/posts counts, Follow
  (MI-7), Request CTA, bio, grid/saved tabs — saved is viewer-private, so
  the tabs render only on your own profile; other viewers see the grid
  alone **[Decided 2026-07-20]**; earnings tab visible only to
  self (payout balance, payout account setup, transaction list) **[Proposed]**.
- Regular user: private vault indicator (measurements NEVER public), saved
  looks tab, order history link. Privacy default: vault visible to no one;
  a measurement snapshot is shared **only** inside a request (APP-005 story).
- Followers/following lists **[Specified 2026-07-18]**: tapping either count
  opens a UserRow list sheet (Follow/Following morph MI-7; tabs switch the
  two lists).
- Counts derive from the FOLLOW graph / post list at read time, never from
  stored per-profile fields, so a header count and its list sheet can never
  disagree, and creating a designer profile preserves the account's counts.

### B7a `/dashboard/admin/moderation` (staff only)
- Moderation queue (A-6): open reports with subject preview, reporter
  context, actions hide_post / suspend_account / dismiss (api.md §5 T&S);
  audit trail via `REPORT.actioned_by`. Child Safety (`minor_safety`) rows
  sit on top. An event report adds Hide Event, a live report End Live
  Stream, an ad report Pause Ad. A message report shows its held lines and
  Remove Message, Restrict for 7 Days, Restrict for 30 Days, Suspend Account;
  a conversation report shows its held lines to pick for Remove Messages and
  the members they name to pick for Restrict, Suspend Account and, in a
  group, Remove from Group (ruling C115, flows/trust-safety.md §1). Like the
  other actions, these take effect on the press, with no confirm step.

### B7 `/app/settings`
- Account (sign-in in the app per X-1), creator profile toggle,
  payout account (designer), **profile location** (city/state/country,
  optional — explainer: "used to recommend nearby designers"; X-10 tier 1,
  data-model.md §2), notifications, privacy & data (export/delete,
  consent history), language, theme.
- Sub-screens **[Specified 2026-07-18]**: **Notifications** (per-event
  toggles: quotes, order status, social, payouts) · **Privacy & consent**
  (consent history, capture-data retention notice, data-model.md §4) ·
  **Account & data** (export / delete-all with confirm — the B4 rights links
  resolve here).

### B8 `/app/designer/onboarding` — Designer onboarding & KYC **[Specified 2026-07-18]**
- Intro screen (what you get: posts, commissions, payouts; flows/designer.md
  §1) → banking form: bank Select + account number with **Paystack
  resolution states** (resolving spinner → resolved account-name confirm /
  mismatch error, retry + support link after 3 fails) → done. An account the
  API never pays (`403`, reason `payouts_unavailable`) gets a final
  unavailable state instead: only the API's sentence, with no intro, inputs,
  footer, retry, save or support link. Such an account carries
  `designer.payouts_available: false` on `GET /me`, so the form opens on that
  state and nothing leads to it: no Payout Account row in Settings (the
  designer row reads "Designer profile active" over "Payouts aren't available
  on this account"; on the phone it opens nothing), no Add Payout Account on
  Earnings (it says "Payouts aren't available on this account, so its looks
  don't take requests." and its empty list says no payouts will show there),
  the composer's info banner says the same sentence in place of the
  verification banner, with Base Price kept ("Customers see this price on the
  look.") and no Quote on Request, Become a Designer reads "Designer profile
  active" with that sentence, and creating a designer profile lands on
  Earnings instead of the form.
- KYC-lapse banner state (Banner warn, design.md §8.2b): posts stop accepting
  requests, payouts queue until re-verification — persistent until resolved.

### B9 `/app/earnings` — Earnings & payouts (designer) **[Specified 2026-07-18]**
- Expands the B6 self-only earnings tab into a full screen: EarningsSummary
  cards (released balance / pending escrow) + TransactionRow list (payouts,
  escrow-held, itemized 10% fee lines, provider refs); payout-account status
  chip → B8 to fix.

### B10 `/dashboard/studio/clients`: Client book (designer) **[As built 2026-12-10, R21]**
- Reached from Studio > Business > Client Book. Header Client Book with Back to Studio and a primary Add Client; search
  (name or contact) and a Sort select (Name, Last Measured, Most Orders, Recently Added); rows show the client's name, contact,
  when they were last measured, the order count and a Shared or Asked chip for a linked account; the next page loads as the end of
  the list scrolls in, with Show More for a keyboard and for a page that failed (Couldn't load more. Try Again).
- Add Client opens ClientFormDialog: Name (required), Phone or Email, Notes, Measurement Set (Women or Men); saving opens
  the new client's page.
- States: loading (row skeletons), no clients yet (Add Client), no match for a search (Clear Search), load error (Try
  Again), and a non-designer sees Designers only with Become a Designer. The book is the caller's alone (`404` for another
  designer's client, `403 designer_profile_required` for a non-designer).
- Consent by link **[As built 2026-12-15, #404, #406]**: a client with no Apparule account is asked from the client's page (Ask for Consent, B11), and each row of the book shows its state as a chip (Pending, Consented, Declined, Withdrawn, Expired); nothing shows for a client nobody asked. Once asked, the client is measured and sent their copy only after they agree. A client added by hand and never asked holds typed measurements the designer took, and photos are taken on the client's behalf under the same consent checks as the designer's own capture, with the designer confirming the client agreed. A client with no account can also get their copy: B11's Send Their Copy emails or texts it to the saved contact.

### B11 `/dashboard/studio/clients/{id}`: Client **[As built 2026-12-10, R21]**
- Header Client with Back, Edit and Delete Client; the contact line (or "No contact saved") and the measurement set.
- Panels: Apparule Account (link state: none, request sent by you, request waiting for you, active, stopped, with Ask to
  Share Measurements, Cancel Request or Stop Reading Their Measurements); Measurements (newest value per measure with an
  in or cm unit toggle; Take Measurements or Measure Again, Copy Measurements, Share Measurements, Send Their Copy); History (each session
  marked Shared by the client, Typed by you or Photos you took, with its measure count, "not saved" while pending, a
  note when taken without weight, and a delete per session); Orders with this designer (or "Orders show here once the
  client links their Apparule account").
- Take Measurements asks the way: photos (a front and a side photo, with the client's height and weight, the same ticket
  flow and checks as a person's own capture) or tape (typed values). A photo result lands as Save These Measurements?
  (Retake or Save).
- Ask to Share Measurements takes the client's Apparule username; a client who shares first appears in the book without
  being asked. A client under 18 shares only once a parent approved, and a held account shows the designer nothing of
  itself.
- Send Their Copy (shown when the entry has a contact): a dialog says where it goes (an email address or a phone number
  with its country code) and asks the designer to confirm the client agreed to receive it; Send emails or texts the
  newest values with a link to `/client-copy#<token>`, a public page (no sign-in, never indexed) that shows the values
  for 14 days, in cm or in, with Stop Receiving Copies. Expired and stopped links say so and offer no values.
- Consent panel **[As built 2026-12-15, #404, #406]** (a client with no Apparule account): the state (Not asked, Pending, Consented
  with the date and who answered, Declined, Withdrawn, Expired) and Ask for Consent (Ask Again after an answer or an expiry,
  Cancel Request while Pending). Ask for Consent opens a dialog that shows the contact it goes to and the measures the page
  will list (the client's saved ones, else the template's) and Send emails or texts the link to `/client-consent#<token>`, a
  public page (no sign-in, never indexed, five languages). The page names Apparule and Cuesoft and the designer, lists the
  three purposes (keep the measurements in their client book, use them to make and fit garments, send a copy) and the
  measures, says what a No or a withdrawal does (everything held for them is deleted), asks the age (18 or over, 13 to 17
  with a parent or guardian answering, under 13 who can only decline), and has Agree and Decline; once agreed it shows
  Withdraw My Consent. Taking measurements and Send Their Copy are refused with "{name} hasn't agreed yet" until they agree.
- Delete This Client? (Keep or Delete) removes the entry, its sessions and photos; the client's own account and
  measurements are untouched.
- States: loading, load error (Try Again), the client no longer exists (`404`), and every toast (Saved to the client's
  book, Measurements copied, Request sent, Session deleted).

### B12 `/dashboard/settings/measurement-sharing`: Measurement sharing (the client's side) **[As built 2026-12-10, R5]**
- Reached from Settings. Groups: Requests (Decline or Share), Sharing With (Stop Sharing), Share With a Designer (a
  designer username field and Share), Stopped; with "No designer can see your measurements." when none. A designer sees
  the newest saved measurements and keeps up when the person measures again, never the photos; stopping ends the
  designer's reads at once.
- States: loading, load error (Try Again), and the held and parent-approval answers (`minor_cannot_share`,
  `parent_consent_pending`) shown in place.

## Part C, Mobile app (Flutter), primary surface

Bottom bar (C43, design.md §3): **Home · Reels · Messages · Discover · You**, icon only, You is the profile avatar
(a person outline until a photo is set). Orders live in Messages as order threads and on the profile; Try On opens from a post's Fits You badge and from the Look sheet;
Create is a plus at the top left of Home and Reels, not a tab. The bar is a glass pill on iOS and a Material 3 Expressive navigation bar on Android (C42);
at 744 pt and wider it becomes a left rail. **[Specified 2026-12-04, not built]**: the built shell is still Home · Explore · ➕ · Orders · Profile until the redesign pass (C41, C44).
Existing screens (splash/welcome/auth/capture) remain the entry path.

| # | Screen | Spec |
| --- | --- | --- |
| C1 | Onboarding | Google-only sign-in (flows/auth.md §5 — one CTA screen; password/verification screens retired); first sign-in hands off to C1b |
| C1b | Post-signup interstitial | "Take your first measurement" (→C6) or "Explore outfits" (→C3), skippable; split out of the C1 row 2026-07-18 (the QA loop built it as its own screen). **Mobile-only [Decided 2026-07-22]**: web has no interstitial, the web first-run lands on B1's empty state + the right-column freshness card |
| C2 | Home feed | = B1 minus right column; Following and For You tabs at the top; story rail under the header (Live ring first, D-0); MI-1/2/3/4/5/6/16/18/20 all active |
| C3 | Discover (the Discover tab; built as Explore) | search + 3-col grid, Fits You chip first, Runways and events section above the grid (D-4); long-press peek preview (scale 0.97 + dim, MI haptic light); pull-to-refresh MI-5; search-results state = B2 **[Specified 2026-07-18]** |
| C4 | Post detail | full-bleed carousel; action row; caption; comments sheet (swipe-up); Request CTA pinned bottom (safe-area) |
| C5 | Request stepper | MI-10 sheet: Step 1 pick measurement set (vault snapshot picker, freshness warnings); Step 2 notes + budget + delivery (pre-fills from most recent order — no saved address book in v1, data-model.md §6.3); Step 3 review → submit; success: confetti + "view order" |
| C6 | Capture | two-pose flow (M-10): 5-step guide (intro · get ready · phone setup · front pose · side pose — canvas-first frames, M-8) → front capture "Pose 1 of 2" then right-profile side capture "Pose 2 of 2", silhouette overlay + 3-2-1 countdown per pose (MI-12; centered over-media pose bar, M-9) → height step → processing constellation; results screen: measurement cards stagger-in, "Save to vault" primary, "Retake" quiet; QC failures re-enter the failing pose only (retry never advances the pose counter, capture-qc.md §2); manual-entry fallback (MI-13) |
| C7 | Vault | = B4 adapted; entry from the You tab header ring |
| C8 | Orders | = B3 list + detail, incl. the dispute flow and designer decline sheet **[Specified 2026-07-18]**; no bar tab (C43): each order is an order thread in Messages (D-2) and a link on You; push notifications deep-link to the thread (dot MI-16) |
| C9 | Profile (the You tab) | own: vault ring header, grid of liked/saved, settings gear; others: designer profile = B6. Bio is **designer-scoped** (follows web — `DESIGNER_PROFILE.bio`, data-model.md §5): the edit-profile screen hides the bio field for non-designers **[Decided 2026-07-22]**; it opens on the avatar with **Change Photo** (Choose from Library, Take Photo on a phone, Remove Photo while one is set), a square crop, then the upload (`PATCH /me {avatar_media_id}`, api.md §2.1) **[Built 2026-12-11]** |
| C10 | Notifications sheet | activity list (likes, follows, quotes, status changes); grouped by day; swipe-to-clear |
| C11 | Comments sheet (full) **[Specified 2026-07-18]** | C4's swipe-up sheet expanded to full height: CommentRow list (reply indent, like hearts), composer pinned above keyboard, optimistic post MI-18 |
| C12 | Followers/following **[Specified 2026-07-18]** | = B6 lists; UserRow + Follow morph (MI-7), tabs Followers / Following |
| C13 | Designer onboarding & KYC **[Specified 2026-07-18]** | = B8: intro → banking form (Paystack resolution states: resolving / resolved-name confirm / mismatch error) → done; KYC-lapse banner state |
| C14 | Earnings & payouts **[Specified 2026-07-18]** | = B9: EarningsSummary + TransactionRow list; payout push notifications deep-link here |
| ➕ | Create menu **[Decided 2026-07-22, M-11; revised C43, specified 2026-12-04, not built]** | a plus at the top left of Home and Reels (not a bar slot) opens a menu (pull-down on iOS, anchored menu on Android): **Story** for everyone → ST4; **Look** (a post of images) → C15 and **Reel** → RL2, both for designers (a buyer sees one item; a non-designer's Look or Reel route is become-a-designer, C13). "Take measurements" (C6) leaves the chooser and opens from the vault on You (C7) and the C1b interstitial (dated default 4 Dec 2026, the bar has no centre tab). At 744 pt and wider the plus moves into the left rail |
| C15 | Post composer **[Decided 2026-07-22, M-11]** | = B5 composer mirrored to mobile, trimmed to the ratified v1 contract: device media picker (≤10, JPEG/PNG/WebP, ≤10 MB), required caption, snapshot-attach toggle **default ON** (the post carries the vault's latest measurement-snapshot ref — buyers request with exact measurements; **dated default 2026-12-07**: the toggle is drawn and its value sent (`snapshot_session_id` on `POST /posts`) only once `GET /capabilities` has answered `posts_snapshot: true` in this session, which the API does not offer yet, so builds on the real API show no toggle and the fakes keep it), Post CTA disabled/default/loading with per-tile uploading strips; alt text defaults to "Outfit by {designer}"; style tags / base price / turnaround / fabric notes stay web-B5-only in v1 |
| C16 | Client book **[As built 2026-12-10, R21]** | = B10: opened from the designer Studio screen; header Client Book with Add Client, search, a four-way sort (Name, Last Measured, Most Orders, Recently Added), client rows, a bottom sheet to add (Name required, Contact, Notes, Women or Men); empty, no-match, load-error (Retry) and not-a-designer states |
| C17 | Client | = B11: contact and set, Apparule account block (ask, cancel, stop), Measurements with Take Measurements or Measure Again (a sheet picks photos or tape), Copy and Share, History with source and "not saved", Orders, Edit sheet and Delete This Client? confirm; load-error state with Retry |
| C18 | Measurement sharing **[As built 2026-12-10, R5]** | = B12: opened from Account Data and from a share-revoked notification; Requests (Decline, Share), Sharing With (Stop), Share With a Designer (username field), Stopped; load-error state with Retry |

Push notifications **[Proposed]**: quote received, payment confirmed, status
changes, delivery confirm reminder (customer), new request (designer).

## Feature register delta (extends prd.md §3)

| ID | Feature | Priority | Surfaces |
| --- | --- | --- | --- |
| SOC-001 | Designer posts (media, tags, price, turnaround) | Must | B5, C2–C4 |
| SOC-002 | Follow graph + home feed + explore | Must | B1/B2, C2/C3 |
| SOC-003 | Likes, saves, shares, comments | Must | feed/post surfaces |
| SOC-004 | Commission request with measurement snapshot | Must | B3, C5 |
| SOC-005 | Order lifecycle + thread messaging | Must | B3, C8 |
| SOC-006 | Payments: customer pay, escrow hold, designer payout, platform fee | Must | B3, B6 earnings **[payment provider + fee % to ratify]** |
| SOC-007 | Creator profiles (role toggle, earnings) | Must | B6, B7 |
| SOC-008 | Notifications (in-app + push) | Should | C10 |
| SOC-009 | Comments moderation, report/block | Should | trust & safety baseline for UGC **[Proposed — required before public launch]** |
| SOC-010 | Full DMs beyond order threads | Must (Phase 8) | D-2 **[Specified 2026-12-04]** |
| SOC-011 | Stories (24 hours, tray, viewer, creator) | Must (Phase 7) | D-1 |
| SOC-012 | Short video (Reels): in the feed and a full-screen tab | Must (Phase 6) | D-3 |
| SOC-013 | Live runway streams | Must (Phase 9) | D-4 |
| SOC-014 | Events and fashion weeks | Must (Phase 9) | D-4 |
| SOC-015 | In-feed ads: promoted posts and story ads, labelled Sponsored, capped | Must (Phase 10) | D-5 |
| SOC-016 | Ads manager: self-serve budget, audience, dates, billing in any currency | Must (Phase 10) | D-5 |
| SOC-017 | Trust and safety for the social set: reports, blocks, minors, ad review, DM abuse | Must, inside each phase | D-6, flows/trust-safety.md |
| SOC-018 | Repost after comment, with a count, on posts and Reels; attributed in Following, a Reposts profile tab; never on sponsored posts | Must (Phase 6) | D-3b **[Specified 2026-12-04]** |

## Part D, The social set (ruling C38, 2026-12-04) **[Specified, not built]**

Apparule is primarily a social media app (C28, C38): the feed, stories, Reels, messages, live and events, and ads belong to one product on the phone first (D64).
Defaults are in the handoff rulings D64 to D86; flows in [flows/ads.md](flows/ads.md) and [flows/trust-safety.md](flows/trust-safety.md).
The code has none of these screens.

**Frame naming** (Figma file A, iOS and Android, Light and Dark, `<Screen> · <State>` as the existing frames): the default frame has no suffix; the other states are
`· Loading`, `· Empty`, `· Error`, `· No Access`, and any extra named variant listed under Contents. A state that does not exist for a screen is `n/a` with the reason.
Loading mirrors the loaded layout in Skeleton (MI-19); Error says what failed in plain words with one Retry; No Access says why in plain words and offers the one way forward
(a screen never shows a control that does nothing). Copy follows the existing sentence-case rules; chrome is Title Case.

### D-0 Feed, tabs and the header

Per D66 and C43: the bottom bar is **Home · Reels · Messages · Discover · You** (see Part C). Home keeps **Following · For You** as two text tabs under the header; Reels is its own tab with the header tabs
**Reels · Following** (D-3); Runways is not a tab (Live ring and Discover section, D-4); Messages opens the Inbox (D-2), so the Inbox icon leaves the Home header and the unread dot sits on the Messages tab.
The Home header is a plus at the top left (create menu), the wordmark centred, and the notifications bell at the right with a Violet unread dot. The existing `Feed` frame (the full-screen look video with the Action Rail, Fit Badge and Video Track) is the Reels player
and is renamed `Reels` (D-3), not redrawn.

| ID | Frame | Contents | Default | Loading | Empty | Error | No Access |
| --- | --- | --- | --- | --- | --- | --- | --- |
| FD1 | `Feed · Following` | Feed Tabs, header icons, **Story Tray** (a Live ring first while a followed designer is live, D-4), Feed Post cards, Reel Cards, one Sponsored Feed Post after the third card (D77), Caught-up divider | cards and tray | Story Tray Loading + 2 Feed Post skeletons | "Follow designers to fill your feed" + Discover button | "Couldn't load your feed" + Retry (tray hides on its own error) | n/a: a signed-out user is sent to sign-in |
| FD2 | `Feed · For You` | as FD1, ranked (api.md §2.3); extra variant `· Sponsored` shows the Sponsored card | cards and tray | as FD1 | "Nothing to show yet" + Discover button | as FD1 | n/a: as FD1 |

### D-1 Stories (SOC-011)

Rules D67: 24 hours, photo or video of at most 15 seconds, followers by default, text line and look tag, replies are direct messages, only the author sees viewers.

| ID | Frame | Contents | Default | Loading | Empty | Error | No Access |
| --- | --- | --- | --- | --- | --- | --- | --- |
| ST1 | `Story Viewer` | full-screen media, **Story Progress Bar** segments, Story Viewer Header (Story Ring S, name, time, ⋯, close), Look Tag Chip, **Story Reply Bar**; variants `· Video` (progress follows the clip), `· Reply` (keyboard up) | a photo story | Story Ring spinning (MI-8), media placeholder | n/a: a viewer with no items is never opened | "Couldn't load this story" + Retry | "This story isn't available" for expired, followers-only and blocked alike |
| ST2 | `Story Viewer · Own` | as ST1, but the bottom strip shows "Seen by N" with a small stack of three viewer avatars in place of the Story Reply Bar; tap or swipe up opens ST3; progress pauses while ST3 is open | own story | as ST1 | n/a: an author with no story opens the creator | as ST1 | n/a: only the author reaches it |
| ST3 | `Story Viewers` (sheet) | half-height Sheet (grabber on iOS, drag handle on Android), "Viewers" with the count, **Viewer Row** list newest first (36 pt Avatar, bold name, grey time seen, the quick-reaction emoji at the right when they sent one, a Violet "Replied" tag that opens the direct conversation), footer row "Delete this story" in Danger (confirm sheet, then the story and its views go at once) | list | Skeleton rows | "No views yet" | "Couldn't load viewers" + Retry | n/a: the author only (others get 404, the sheet never opens) |
| ST4 | `Story Creator · Capture` | camera, Shutter (Kind Photo: tap, Video: hold, ring counts to 15 s), Duration Chip, gallery pick, close | camera ready | camera starting | n/a: always has a camera view | "Camera isn't available" + Retry | "Allow camera and microphone" + Open Settings |
| ST5 | `Story Creator · Edit` | preview, text overlay (80 characters), Look Tag picker, audience Segmented Control (Followers, Everyone for designers; minors see Followers only), Post button | edit | preview building | n/a | "Couldn't read this video" | n/a: the audience is limited, not blocked |
| ST6 | `Story Creator · Posting` | Processing Card stages (Uploading, Checking), gate result card ("Not accepted" + Ask for Review, as flows/upload-gate.md §5), done toast | uploading | Checking | n/a | "Not accepted" + reason, or "Couldn't post" + Retry | "You've reached today's limit of 30 stories" |

### D-2 Messages (SOC-010)

Rules D71, D72: one-to-one and group (2 to 32), open to any account, Requests for strangers, order threads appear in the Inbox but stay in the order.
Orders as order threads (C43): Orders have no bottom-bar tab; each order is a row of kind Order in the Inbox (garment thumbnail in place of the avatar, status line such as "Order in progress"), opening the order thread
with the order card (garment thumbnail, status Badge, price pair, "Quote sent", **View Order** outline button) that leads to C8's order detail; money and status stay in the order thread, never in a direct conversation.

| ID | Frame | Contents | Default | Loading | Empty | Error | No Access |
| --- | --- | --- | --- | --- | --- | --- | --- |
| DM1 | `Inbox` | header (compose icon opening DM5, "Messages" title, search), Segmented Control **Primary · Requests (N)**, Conversation Row list (kinds Direct, Group, Order with the order chip), Search Field | list | Skeleton rows | "No messages yet" + New Message | "Couldn't load your inbox" + Retry | n/a: any signed-in account has an inbox |
| DM2 | `Message Requests` | the Requests segment of DM1 (it shows a count dot when a request waits): Conversation Row list of Requests, each with the sender's one message as text only and the "Keep payments in Apparule" tip | list | Skeleton rows | "No requests" | as DM1 | n/a |
| DM3 | `Chat` | header (Avatar, name, ⋯), Message Bubbles (Text, Image, Shared Look, Shared Reel, Shared Story, Story Reply, Deleted, System; states in DM8), Date Divider, Typing Indicator, **Chat Composer** (text, image, send); sheet `Message Actions` (Reply, Copy, Delete for everyone, Report) | conversation | Skeleton bubbles | "Say hello" with the other person's profile card | load error banner, or a failed bubble with Retry | composer replaced by "You can't message this account" or "You're no longer in this group" |
| DM4 | `Chat · Request` | the recipient's view, a read-only thread: the sender's one message as text only, links and images shown as "Hidden until you accept", a bottom bar with **Accept** (Violet), **Decline** (outline) and the line "Declining mutes this person for 30 days" (D71), and an overflow menu with Block and Report; accepting slides the row into Primary (SI-3); variant `· Request Sent` (the sender's view: "Waiting for them to accept", composer off) | request | as DM3 | n/a | as DM3 | `· Request Sent` after the one message |
| DM5 | `New Message` | a Sheet opened by the compose icon in the Inbox header: Search Field, Recipient Chips, suggestions (people you follow) in a list with check circles, "Create a group" row (switches DM6 on in the same Sheet) | suggestions | searching | "No accounts match" | "Couldn't search" + Retry | n/a: accounts you cannot message are not listed |
| DM6 | `New Group` | the same Sheet in group mode: Search Field, Recipient Chips, list with check circles, a counter "3 of 32", an optional group name Input, and a **Create group** button (Violet) that appears once two people are chosen | form | creating | n/a: the form starts with no members and no Create button | "Couldn't create the group" or "A group can have 32 people" | "You can only add people you follow" (a minor's rule) |
| DM7 | `Group Info` | Member Row list (role, remove for the owner), Add people, Mute Switch, Leave group, Report | members | Skeleton rows | n/a: a group always has members | "Couldn't load this group" + Retry | "You're no longer in this group" |
| DM8 | `Chat · Message States` | on the last sent bubble: Sending (an Ink Soft clock glyph left of it), Sent (a grey "Sent" line under it), Not sent (a Danger glyph and "Not sent. Tap to retry", tap retries); no "Seen" line (read receipts are not ruled); Deleted (an outlined bubble, Line border and no fill, "This message was deleted", reactions and image removed, D71); Story Reply ("Replied to a story" over a 48 x 86 pt rounded story thumbnail, then the bubble; an expired story shows "Story no longer available"); Group system line (a centred grey pill: "Name joined the group", "Name left"); **Order card** in an order thread (garment thumbnail, status Badge, price pair, "Quote sent", View Order outline button, in the thread and not a bubble) | each state | n/a | n/a | "Not sent. Tap to retry" | n/a |

### D-3 Reels (SOC-012)

Rules D68: a Reel is a designer post of kind `reel`, 3 to 90 seconds, original audio, HLS, shown in the feed and in the full-screen tab.

| ID | Frame | Contents | Default | Loading | Empty | Error | No Access |
| --- | --- | --- | --- | --- | --- | --- | --- |
| RL1 | `Reels` | the existing Feed frame renamed: full-screen video, header tabs Reels and Following (Following plays Reels from followed designers, newest first; empty: "Follow designers to see their Reels" + Find Designers), plus at the top left, Action Rail (Liked, comments, Repost with a count, share, Saved; RP1), Fit Badge, Look Info (designer, caption, price in its own currency, Made to Measure), Video Track and Progress, **Sound Toggle**, Request this look | playing | poster + spinner | "No Reels yet" + Discover | "Couldn't play this video" + Retry | n/a: Reels are public to signed-in accounts |
| RL2 | `Reel Creator · Record` | camera, Shutter (Kind Video, ring to 90 s), Duration Chip, gallery pick | ready | camera starting | n/a | "Camera isn't available" + Retry | "Allow camera and microphone", or "Reels are for designer accounts" + Become a designer |
| RL3 | `Reel Creator · Details` | **Trim Bar**, **Cover Picker**, caption, look and price fields as the post composer (C15), Post button | form | building preview | n/a | "Reels can be up to 90 seconds", "at least 3 seconds" | "Reels are for designer accounts" |
| RL4 | `Reel Creator · Posting` | Processing Card stages: Uploading, Checking, Processing, Ready | uploading | Processing | n/a | "Not accepted" + Ask for Review, or "Couldn't process this video" + Try again | n/a |
| RL5 | `Profile · Reels` | the profile's Reels tab: Reel Grid Tile grid with view counts | grid | Skeleton tiles | "No Reels yet" | "Couldn't load Reels" + Retry | n/a: profiles are public (a blocked account sees "This profile isn't available") |
| RL6 | `Feed · Reel Card` (variant of Feed Post) | an inline autoplaying muted Reel in the list feed with Sound Toggle and the Sponsored variant | playing | poster | n/a | poster + "Tap to retry" | n/a |

### D-3b Repost (SOC-018, C43)

Posts and Reels carry **Repost** after comment, with a count, beside like, comment, share and save (C43). Dated defaults 4 Dec 2026 from the handoff pattern sheet (modern-social-ui.md §3.25); the owner points out what is wrong.

Rules: any signed-in account can repost a post or a Reel; a story, an ad, a message and a live are not repostable, and **a sponsored post carries no Repost control**. A tap reposts at once (the glyph fills Violet, the count rises, 220 ms, Light haptic) and a Toast reads
"Reposted to your followers" with Undo; tapping the filled glyph removes it with a Toast "Repost removed" and Undo; there is no confirm sheet. It shows in the Following feed (never For You) and on the reposter's Reposts tab, never in the reposter's Looks grid.
D82 has no repost notification type, so no push and no row until one is ruled.

| ID | Frame | Contents | Default | Loading | Empty | Error | No Access |
| --- | --- | --- | --- | --- | --- | --- | --- |
| RP1 | `Repost Control` (in the Feed Post action row and the Reels Action Rail) | repost glyph and count; states Off, On (filled Violet) | off or on | n/a: optimistic (MI-18) | n/a: a zero count shows no number | rolled back with Toast "Couldn't repost" + Try Again | n/a: the control is not drawn on sponsored posts, stories, messages or live |
| RP2 | `Feed Post · Reposted` | a slim row above the post header: repost glyph and "Reposted by name" (12 pt Ink Soft, the name in Ink Space Grotesk), "Reposted by name and 2 others" when several followed accounts did; tap opens the reposter's profile; the post keeps its Fits You badge and price | reposted post | poster | n/a | as FD1 | n/a |
| RP3 | `Reel · Reposted` | the same line above the author row in On Media on the Scrim | reposted Reel | poster + spinner | n/a | "Couldn't play this video" + Retry | n/a |
| RP4 | `Profile · Reposts` | the Reposts tab (icon tabs Looks, Reels, Reposts, Saved on your own profile; Saved is own only): a three-column grid of the same tiles with a small repost glyph | grid | Skeleton tiles | "No reposts yet" | "Couldn't load reposts" + Retry | n/a: profiles are public (a blocked account sees "This profile isn't available") |

### D-4 Live and events (SOC-013, SOC-014)

Rules D73, D74, D85: designer hosts of 18 and over, RTMPS from the app, low-latency HLS, frames checked while live; events free with RSVP and reminders, fashion weeks entered by staff.

Where Runways live (C43): there is no Runways tab. A live show shows as a **Live ring** at the front of the story row on Home (the unseen gradient ring with a small Live pill straddling its bottom, first in the row; tapping it opens LV2),
and Discover carries a **Runways and events** section above the grid: a horizontal row of Live Tiles and Event Cards with See all (LV1 is that section and its full list, LV11 the filtered list). No green ring: green belongs to Fits You alone.

| ID | Frame | Contents | Default | Loading | Empty | Error | No Access |
| --- | --- | --- | --- | --- | --- | --- | --- |
| LV1 | `Discover · Runways and Events` | the Runways and events section of Discover (C43), a horizontal row above the grid, and its See all page: **Live Tile** strip (Live now), upcoming Event Cards, replays (Reel Grid Tile), Fashion Weeks entry | strip and lists | Skeleton tiles | "No live shows or events right now" + Fashion Weeks | "Couldn't load Runways" + Retry (the Discover grid still loads) | n/a |
| LV2 | `Live Viewer` | full-screen HLS, Live Badge, Viewer Count Chip, host Avatar + Follow, **Live Comment Row** list, **Live Composer**, Live Reaction hearts, ⋯ report, close; variant `· Ended` ("This live has ended" + Watch replay) | live | Stream Status Banner "Connecting" | "Be the first to say hi" | Stream Status Banner "Reconnecting" or "Couldn't play this stream" + Retry | "This stream isn't available" (blocked, cut) |
| LV3 | `Go Live · Setup` | camera preview, title Input, Event Select, cover Photo Slot, "Go live" button | form | starting the channel | n/a | "Couldn't start the stream" or "You already have a live stream" | "Live is for designers aged 18 and over", or "Live hosting is paused until {date}" |
| LV4 | `Go Live · Broadcast` | preview, Live Badge, Viewer Count Chip, comments, **Broadcast Control Bar** (end, flip, mute, slow mode, pin) | live | Stream Status Banner "Connecting" | "No comments yet" | Stream Status Banner "Reconnecting", "Your connection is weak" | n/a |
| LV5 | `Go Live · Summary` | duration, peak and unique viewers, Publish as a replay, Done | summary | replay processing | n/a: a summary always has numbers | "Your live was stopped because it broke our rules" with Learn more (a cut), "Couldn't publish the replay" + Retry | n/a |
| LV6 | `Event` | cover, Date Block, title, host row, Info Rows (venue or online), RSVP Control (Not going, Interested, Going), Add to calendar, share, ⋯ report, description; variants `· Live` (Join live), `· Ended` (Watch replay), `· Cancelled` (banner) | event | Skeleton | n/a: an event always has content | "Couldn't load this event" + Retry | "This event isn't available" (a draft or a blocked host) |
| LV7 | `Event Create` | title, kind Select, **Date Picker**, **Time Picker**, timezone Select, venue or Online Switch, Fashion Week Select, cover Photo Slot, Publish | form | saving | n/a | "Pick a time in the future" and per-field errors | "Events are for designer accounts", or "Add a venue" is hidden for a minor |
| LV8 | `Event Attendees` | Member Row list of the going list (host only) | list | Skeleton rows | "No RSVPs yet" | Retry | n/a: not the host opens it |
| LV9 | `Fashion Weeks` | **Fashion Week Card** list (name, city, dates) | list | Skeleton | "Fashion weeks will appear here soon" (empty until the research lands, D74) | Retry | n/a |
| LV10 | `Fashion Week` | header, events grouped by day (Event Card rows) | list | Skeleton | "No events yet" | Retry | n/a |
| LV11 | `Events` | filter chips (date, city, fashion week), Event Card list | list | Skeleton | "No events match" + clear filters | Retry | n/a |

### D-5 Ads and the ads manager (SOC-015, SOC-016)

Rules D75 to D80, flow [flows/ads.md](flows/ads.md): fixed price per 1,000, frequency capped, Sponsored, billed in any currency (C37), never shown to minors.

| ID | Frame | Contents | Default | Loading | Empty | Error | No Access |
| --- | --- | --- | --- | --- | --- | --- | --- |
| AD1 | `Feed · Following · Sponsored` | a **Feed Post** of Kind Sponsored with the **Sponsored Chip** (bottom-left, D42) and its ⋯ menu | card | poster | n/a | n/a: a sponsored card that cannot load is simply not served | n/a: an account that is not served ads never sees it |
| AD2 | `Story Viewer · Sponsored` | **Story Ad Frame**: media, Story Progress Bar, header with the advertiser and the Sponsored Chip, headline, CTA Button | story ad | spinner | n/a | skipped to the next group | n/a |
| AD3 | `Ad Menu` (sheet) | Menu Items: Why am I seeing this, Hide this ad, Report ad | menu | n/a | n/a | n/a | n/a: one fixed list |
| AD4 | `Ad Why` (sheet) | plain reasons (advertiser, you follow, you like looks tagged, your region, everyone 18 and over) | reasons | Skeleton | n/a | "Couldn't load" + Retry | n/a |
| AD5 | `Ads Manager` | Stat tiles (Stat, Style Tile: Spend, Impressions, Reach, Clicks), Segmented status filter, **Campaign Row** list, New campaign button. In a store build that may not sell promotion a row names no amount (a paid ad shows when it starts or its dates) and Scheduled lists only paid ads that will run; a Campaign Row with nothing to open draws no chevron | list | Skeleton | "No campaigns yet" + Boost a look | "Couldn't load your campaigns" + Retry | "Ads are for designer accounts" + Become a designer, or "Ads aren't available for your account" (a minor) |
| AD6 | `Boost Sheet` | from an own post: audience preset Segmented, budget **Slider** and **Money Input**, duration, **Estimate Card**, Continue | sheet | estimating | n/a | "Budget is too low" with the minimum in the currency | "You can only boost your own looks" |
| AD7 | `Campaign Create · Creative` | **Step Indicator** (4 steps), promoted post picker or story ad (media, headline, CTA Select), placement Chips | step 1 | Skeleton | "Post a look first" + Create a post | "Not accepted" + reason, Retry | as AD5 |
| AD8 | `Campaign Create · Audience` | audience kind Segmented, regions, style tag Chips, Estimate Card | step 2 | estimating | n/a | per-field errors | as AD5 |
| AD9 | `Campaign Create · Budget and Dates` | **Currency Picker**, Money Input, daily cap, Date Pickers, frequency cap Segmented, Estimate Card | step 3 | estimating | n/a | "Budget is too low" per currency, dates in the past | as AD5 |
| AD10 | `Campaign Create · Review and Pay` | summary, Sponsored previews, total, "Submit for review" | step 4 | submitting | n/a | "Couldn't submit" + Retry | as AD5 |
| AD11 | `Campaign Review` | **Review Result Card** with variants `· In Review` (waiting, expected time), `· Approved` (Pay now), `· Rejected` (reason in plain words, Edit and resubmit). In the app, `· Draft` says the ad was not sent (Edit Ad), an ad not yet paid opens here from AD13's address and its notifications, and a store build that may not sell promotion shows the status only (no Pay, no Edit, no What Happens Next, no amount; a rejected ad reads `Not Approved` with its reason and Ask for Another Look) | in review | checking | n/a | "Couldn't load the review" + Retry | n/a: the advertiser only |
| AD12 | `Campaign Payment` | **Payment Box** with the Paystack or Stripe checkout, total in the campaign's currency; variants `· Paying`, `· Paid`, `· Error` | checkout | paying | n/a | "Payment didn't go through" or "Payment isn't available for {currency} yet" | n/a |
| AD13 | `Campaign Detail` | status Badge, **Spend Bar**, Stat tiles, **Daily Chart**, placement split, delivery line, actions (Pause, Resume, End, Add budget); variants `· Paused`, `· Budget Used`, `· Ended`. In the app, only a scheduled or running ad is told numbers will appear, and a store build's Spend Bar reads "Budget spent" with the percentage, no amount | active | Skeleton | "Your ad hasn't been shown yet" | "Couldn't load this campaign" + Retry | "This campaign isn't available" (not the advertiser) |
| AD14 | `Campaign End` and `Add Budget` (sheets) | the refund of the remainder in the currency with Confirm; the added amount and Pay | sheet | working | n/a | "Couldn't end the campaign" + Retry | n/a |
| AD15 | `Ad Receipts` | **Receipt Row** list (date, campaign, amount in its currency, number) | list | Skeleton | "No receipts yet" | Retry | n/a |

### D-6 Safety sheets (SOC-017)

| ID | Frame | Contents | Default | Loading | Empty | Error | No Access |
| --- | --- | --- | --- | --- | --- | --- | --- |
| SF1 | `Report Sheet` | Choice Rows (Radio) for the reasons of flows/trust-safety.md §1, note Input, Submit; variant `· Sent` ("Thanks, we'll review it") | reasons | sending | n/a | "Couldn't send" + Retry | n/a |
| SF2 | `Block Confirm` (sheet) | what blocking does, Block button, Cancel | sheet | working | n/a | Retry | n/a |
| SF3 | `Under Review` (Banner variant on an own item) | "This is under review and hidden for now" | banner | n/a | n/a | n/a | n/a |
| SF4 | `Messaging Restricted` (Banner variant in Inbox and Chat) | "You can't start new conversations until {date}" | banner | n/a | n/a | n/a | n/a |

Notifications (C10) gain the kinds of D82 as **Notification Row** variants (Message, Message Request, Story Reply, Event Reminder, Live Started, Ad Review, Ad Budget Used, Ad Ended); no new screen.

### D-7 Web

The web app adapts each phone screen into the existing rail layout: `/app` (FD1 with the tray), `/app/reels` (RL1 as a centred column with a side Action Rail), `/app/messages` (DM1 and DM3 as two panes, DM7 as a side panel),
`/app/live` and `/app/events` and `/app/fashion-weeks` (LV1, LV6, LV9 as pages), `/app/ads` (AD5 to AD15 as a console with a left step rail), story viewer and creator as modals. Web is designed in wave 5; the states above apply at every width.

### D-8 Social interactions

| ID | Interaction | Spec |
| --- | --- | --- |
| SI-1 | Story ring and progress | unseen ring is the gradient and crossfades to the 1 px border when seen (MI-8); segments fill linearly (5 s a photo, the clip's length a video), hold pauses, tap right or left steps, swipe down closes; light haptic on step |
| SI-2 | Reels | swipe up snaps to the next in 240 ms; double-tap likes (MI-1); tap toggles sound with a 150 ms fade; the Video Track fills as it plays; the next Reel preloads |
| SI-3 | Message send | the bubble rises 180 ms into place with a sending dot that becomes a tick; a failed bubble shows Retry (MI-18 optimistic); typing uses MI-17; accepting a request slides the row into Primary |
| SI-4 | Live | the Live ring appears first in the story row with a 180 ms fade and drops out when the stream ends; hearts float up 1.2 s and fade; comments enter from the bottom and fade after 8 s in the overlay; the viewer count changes with a soft count |
| SI-5 | RSVP | the RSVP Control morphs Not going to Going in 150 ms (as MI-7) with a light haptic |
| SI-6 | Sponsored | the Sponsored Chip never animates and never hides; Hide this ad collapses the card to "Ad hidden" in 200 ms |
| SI-7 | Campaign | status Badge pulses once on change (MI-14); budget Slider ticks haptically per step; paying reuses MI-15 |
| SI-8 | Repost | the glyph fills Violet and the count rises in 220 ms with a Light haptic; the Toast carries Undo for 3 s; a failed repost rolls back with Try Again (MI-18) |

All of D-0 to D-6 follow the shared rules (clickable controls show a pointer, hover, pressed and focus; no native select, date or time picker; reduced motion respected).

Cross-refs: data model additions → data-model.md §5; API additions →
api.md §5; sequencing → roadmap.md (revised phases).
