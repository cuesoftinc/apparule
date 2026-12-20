# Apparule — Mobile Implementation Standard

> How `mobile/flutter` gets built: the **CueLABS™ Mobile (Flutter)
> Implementation Standard** (ratified 2026-07-21, org-wide
> the CueLABS engineering standard §"Mobile (Flutter) implementation
> standard", apparule is the first and only mobile product) carried by
> reference, plus the apparule-specific contract, phase plan, architecture
> tree, routing/data conventions, the C6 capture contract, and the legacy
> disposition ledger. This doc is the full detail the SKILL section points
> to; the SKILL section is never duplicated here beyond
> what apparule needs to build against it. Markers as in
> [design.md](design.md): **[Specified]** = stated direction,
> **[Proposed]** = ratifiable decision, **[Decided <date>]** = ratified.
> Companion contracts: [web-implementation.md](web-implementation.md) (the
> sibling client, same mock-first method), [flows/auth.md](flows/auth.md)
> (Google-only sign-in), [capture-qc.md](capture-qc.md) (QC thresholds +
> fail codes), [pages.md](pages.md) Part C (the C-series screen inventory),
> [design.md](design.md) §2 (tokens), [decisions.md](decisions.md) (M-series
> decisions this doc executes).

## 1. Scope & phases

Mobile is authorized for **apparule only** (2026-07-21, explicit) — no
sibling product carries a mobile app in its PRD. The build follows the same
"docs are the contract, mocks before API" method as `web/`, applied to the
existing `mobile/flutter` project rather than a greenfield tree: the legacy
app (124 tracked files, real UI, zero backend integration) is restructured
to the ratified standard before new screens land, not rewritten from
nothing.

Four phases, each closing before the next opens (mirrors the audit ledger's
**ratified migration order**):

1. **Restructure** — toolchain floor (FVM pin, Dart/AGP/Kotlin/Gradle raised,
   junk purged, no behavior change) → a mobile CI lane (analyze + test,
   closing the X-6/CV-7 gap) → the feature-first skeleton (§3), typed router
   (§5), Riverpod DI (§4), and the token theme (§7) with an en-only l10n
   re-key. Nothing user-visible changes yet.
2. **Design/components**, one `core/ui` module per Figma C-series component
   set (§7), widget-tested, before any screen consumes them, the same
   build-order discipline as `web/`'s W1 stage.
3. **Screens over seeded fakes** — every C-series screen (§5 route map)
   wired to its ViewModel and repository, backed entirely by `*Fake`
   repositories reading the seed narrative (§6). This is the bulk of the
   work and where the legacy salvage/rewrite/drop ledger (§11) executes.
4. **API last** — `*Remote` repositories implement the same interfaces the
   fakes already satisfy; `main.dart` (prod, M-7) swaps the provider
   overrides. No screen or ViewModel changes at this step by construction.

Backend integration timing follows the standing rule: mobile's API wiring and
the backend services it calls remain separately gated — this doc covers
phases 1–3 in full and phase 4's client-side contract; the backend itself is
unauthorized independent of this doc (roadmap.md).

## 2. Toolchain

- **Flutter 3.44.7 / Dart 3.12**, pinned via **FVM** — `.fvmrc` is the single
  source of truth (CI reads it via `subosito/flutter-action@v2` with
  `cache: true`; no `v3` of that action exists yet), mirrored as a hard
  `environment: flutter:` pin in `pubspec.yaml`. Android floor **API
  24**–37; iOS **15**–26 — Firebase iOS SDK 12 (`firebase_core` 4.x, §9)
  requires iOS 15, so the deployment target is 15.0 across every build
  configuration; the generated SwiftPM package inherits the floor from
  the Xcode project on each `flutter build ios` (no hand-patching).
- **SwiftPM is the iOS dependency default** at 3.44 — CocoaPods' registry
  goes read-only 2026-12-02, so no new CocoaPods dependency is added; the
  existing iOS shell (salvaged per §11) migrates its dependency graph to
  SwiftPM as part of the restructure, not deferred to a later cleanup.
- **Flavors — exactly two (M-7)**: `dev` and `prod`. There is
  ONE real environment, so the sandbox is production (X-6). `dev`
  carries `applicationIdSuffix ".dev"` and rides the fake repositories;
  `prod` carries the bare `io.cuesoft.apparule` id and runs on
  `<project-id>`. Two `main_<flavor>` entrypoints (`main.dart` =
  `prod`, the default; `main_dev.dart` = fakes). On iOS the pair is the
  `dev`/`prod` shared schemes over `Debug/Release/Profile-<flavor>`
  build configurations (Flutter's flavor convention), each layering a
  flavor xcconfig over its mode base — iOS has no suffix mechanism, so
  `PRODUCT_BUNDLE_IDENTIFIER` is spelled per flavor
  (`io.cuesoft.apparule.dev` / bare). Flavored builds are also what
  scopes the dev-only `assets/seed/` bundle entries: a flavorless
  `xcodebuild` produces an app whose fakes run EMPTY. A third flavor
  appears only if a separate production environment is ever ratified, the bare id already sits on `prod`, so identity would migrate
  cleanly.
- **Env from your secrets manager**: secrets reach the app via
  `--dart-define-from-file=env/<flavor>.json`, generated from
  your secrets manager (X-5) and gitignored; `dev` reads the `dev` config and
  `prod` reads the production config.
  No `envied` or build-time obfuscation stands in for real secret
  handling.
- **Firebase per flavor (push only; auth rides the API, §9)**: each flavor
  has its own Firebase project and app registrations (iOS and Android). The
  app starts Firebase from public values in the flavor's env file
  (`FIREBASE_API_KEY` and `FIREBASE_API_KEY_IOS`, each platform taking its own
  app's key, `FIREBASE_PROJECT_ID`, `FIREBASE_MESSAGING_SENDER_ID`,
  `FIREBASE_APP_ID_IOS`, `FIREBASE_APP_ID_ANDROID`, env/README.md), so no
  `google-services.json`, plist or generated options file is committed; with a
  value missing, push is off. After sign-in the app asks permission and
  registers the token with `POST /me/devices`; sign-out drops it first
  (`DELETE /me/devices`). A tapped notification opens C8 (order pushes), C14
  (payouts) or the activity sheet; the silent `capture_result` push refreshes
  the vault while the app is open. iOS delivery also needs the Push
  Notifications capability and its entitlement, and an APNs key uploaded to
  the Firebase project (docs/deploy-runbook.md, Mobile push).
- Icons/splash: `flutter_launcher_icons` + `flutter_native_splash`,
  configured from the design.md §2 Logo (the Story mark: an "a" stepping
  out of a stitched ring): the SVG sources live in `assets/brand/src/`
  and `tool/gen_brand_assets.mjs` (the mobile sibling of web's
  `generate-brand-assets.mjs`) draws the PNGs into `assets/brand/` with
  sha256 provenance and measured checks (opaque iOS tile, Android
  foreground inside the 66 of 108 dp safe circle, Android 12 mark inside
  the splash circle); the launcher icon ships adaptive on Android
  (Violet background + white mark foreground + 13+ monochrome, with
  `adaptive_icon_foreground_inset: 0` because the safe zone is in the
  artwork) and opaque full-bleed on iOS, and the splash is the mark
  centred on the solid Mist ground (#EEF1F6 Light, #1B2130 Dark, the
  Android 12+ splash API included). Both flavors share the mark — the per-flavor
  display name distinguishes side-by-side installs. Version stamp
  `x.y.z+build` — humans own `x.y.z`, CI stamps the build number from
  `GITHUB_RUN_NUMBER`.

## 3. Architecture

Official Flutter **MVVM + Repository** vocabulary (docs.flutter.dev/
app-architecture; reference implementation: `flutter/samples/compass_app`):
Views bind 1:1 to ViewModels; abstract repositories are the single source of
truth for their domain and never reference each other; services are
stateless single-source wrappers; data flows one direction (UI action →
ViewModel → repository → service → back up as new state); domain models are
immutable; a `domain/` use-case layer appears inside a feature only when
genuinely earned (multiple ViewModels sharing non-trivial orchestration), most features skip it.

Organization is **feature-first**, not layer-first — no separate top-level
`application/` layer exists anywhere in the tree:

```
mobile/flutter/
  .fvmrc
  analysis_options.yaml
  l10n.yaml
  pubspec.yaml
  env/                        # gitignored, generated from your secrets manager per flavor
  assets/
    images/ icons/ fonts/
    seed/                     # §6, dev-flavor-scoped narrative JSON
  android/ ios/                # INSIDE the flutter project root (outer mobile/android, mobile/ios are reserved native-app placeholders, §11)
  lib/
    main.dart                  # prod entrypoint (sandbox is production, M-7)
    main_dev.dart               # fakes wired by default
    firebase_options_dev.dart   # phase-4: flutterfire configure, pending
    firebase_options.dart       # prod (phase-4: flutterfire configure, pending)
    l10n/
      app_en.arb
      generated/               # gitignored, regenerates on `pub get`
    src/
      app/
        app.dart                # MaterialApp.router, ThemeExtension wiring
        bootstrap.dart           # shared bootstrap (error zones, flavor init)
        di.dart                  # Riverpod ProviderScope + per-env overrides
      routing/
        router.dart              # go_router config, StatefulShellRoute
        routes.dart               # go_router_builder typed route classes
      core/
        theme/
          tokens/                # GENERATED from Figma variables, never hand-edited
          app_theme.dart
          theme_extensions.dart  # one ThemeExtension per token group
        ui/                      # design system, one module per Figma C-series set (§7)
        data/
          api_client.dart         # single configured Dio + interceptors
          persistence_service.dart # flutter_secure_storage wrapper
        l10n/
        utils/
      features/
        auth/            {presentation,domain,data}   # C1, C1b
        feed/             {presentation,domain,data}   # C2, C3, C4, C11, C15
        measurements/     {presentation,domain,data}   # C6, C7
        orders/            {presentation,domain,data}   # C5, C8
        profile/           {presentation,domain,data}   # C9, C10, C12
        earnings/          {presentation,domain,data}   # C13, C14
  test/                       # mirrors lib/src, + helpers/
```

The six top-level features (`auth`, `feed`, `measurements`, `orders`,
`profile`, `earnings`) are the ratified set (ratified set); the C-series →
feature mapping above is this doc's scoping decision, made the same way
`web/`'s route map resolved pages.md's shorthand (web-implementation.md
§4): notifications (C10) sit in `profile` (its entry point is the profile
tab's bell affordance, the mobile analogue of a nav-bar icon) rather than
getting a seventh top-level feature; the request stepper (C5) sits in
`orders` since it is the order-creation flow, not a feed action; comments
(C11) and explore (C3) stay in `feed` alongside the home feed and post
detail (C2/C4) since all four operate over the same post/social-graph
repository. Designer onboarding/KYC (C13) sits with earnings (C14) — one
feature for the designer-monetization surface, matching web's B8/B9
pairing.

Naming: `XViewModel` / `XScreen` / `XRepository` / `XApiService` /
`XRepositoryFake`; files `snake_case`. Each feature's `presentation/` holds
Screens + their ViewModels 1:1; `domain/` holds models (freezed) and
use-cases (only when earned); `data/` holds the repository interface, its
`_remote` and `_fake` implementations, and any feature-scoped API service.

## 4. State & dependency injection

**Riverpod 3 with codegen**, `@riverpod` annotates ViewModels;
`riverpod_generator` emits providers; `riverpod_lint` (3.x, a native
analyzer plugin, `custom_lint` is retired upstream) enforces the
conventions, surfaced by `flutter analyze` in CI. Widgets are
`ConsumerWidget`/`ConsumerStatefulWidget`; form/action submissions use
Riverpod mutations rather than hand-rolled loading-state fields.

DI = **provider overrides per environment** — `main_dev.dart` /
`main.dart` each build a `ProviderScope` with the repository providers
overridden to `*Fake` or `*Remote` accordingly (§6, M-7).
No second DI container (`get_it` is not introduced) — Riverpod's provider
graph is the only injection mechanism, matching the ratified rejection of
Bloc (boilerplate at this app's size) and GetX (not standards-grade). The
legacy app's `provider ^6.0.5` package (`ChangeNotifier`-based state in
`main.dart`'s static `ValueNotifier`s) is superseded outright, not
bridged — see §11.

Naming convention: `xViewModelProvider` (or `xControllerProvider` for
non-screen-scoped orchestration), generated file `x_view_model.g.dart`
committed alongside its source (§3 codegen note).

## 5. Routing

**go_router + go_router_builder**, typed routes — accepted **in maintenance
mode** (first-party, revisit only if a successor package emerges; no
alternative router is introduced meanwhile). A `StatefulShellRoute` drives
the persistent tab shell; one top-level `redirect` (via `refreshListenable`
bound to the session/auth provider) gates every route behind sign-in except
the auth screen itself, replacing the legacy's push-only Navigator 1.0
chains (CV-7 in the audit ledger — back-at-root pushing again, "Log Out"
pushing Home without clearing the stack).

The router mounts only after the **C0 boot gate** settles the session
(§9): cold start runs the silent restore behind the branded `BootScreen`
(C0 — the Story wordmark on the token `bg`, continuing the native splash),
so a signed-in relaunch never flashes C1 and a signed-out boot lands on C1
with the answer known. The same gate waits up to 3 seconds for the server's
capabilities report (`GET /api/v1/capabilities`), so the shell opens on its
answer; past that it opens on the answer kept on the device from the last
run. With none kept it waits for the read itself, which counts as failed
after 8 seconds, and only a failed read shows "Couldn't reach Apparule" with
Try Again; Try Again shows the waiting splash while it reads once more. A
screen that makes something new (the Create menu, a create screen, the Ads
Manager's New Campaign, the Boost Sheet) offers it only once the server has
said this session that the part is on, says the part is off only once the
server has said so this session, and otherwise waits (skeleton rows or the
bare ground) or offers Try Again. A menu row that makes something new
(Boost Post in a post's ⋯, Boost Reel in a Reel's ⋯) is simply left out
until the server has said ads are on; a designer's own Reel, whose ⋯ holds
only Boost Reel, then has no ⋯ at all, and while who is signed in is still
being read no Reel shows one (it could be the viewer's own). C0 precedes the router — it has no route of
its own.

Tab shell per pages.md Part C: **Home · Explore · ➕ · Orders · Profile**
(design.md §3) as built. **Target [Specified 2026-12-04, not built, C43]:**
**Home · Reels · Messages · Discover · You**; `/explore` becomes the
Discover tab, `/orders` stops being a tab and opens from a Messages order
thread and from You, and the ➕ chooser becomes a plus at the top left of
Home and Reels opening Story (everyone), Look and Reel (designers), with
"Take measurements" opening from the vault. The centre `➕` tab opens the **two-option create
chooser** (M-11, both platforms): "Take measurements" pushes the
`/capture` flow (§10); "Post an outfit" is designer-gated — designers
open the post composer (`/create/post`, C15), non-designers route
to become-a-designer (`/designer/onboarding`). Deep links (App Links/Universal Links, per
the standard cookbook) are on by default — a post permalink
(`apparule.cuesoft.io/p/{post_id}`, web-implementation.md §4) opens the C4
post-detail screen in-app when the app is installed.

| Route                                                     | Screen                                                                                                                                                                                                             | pages.md              |
| --------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | --------------------- |
| `/signin`                                                 | Single Google-CTA auth screen                                                                                                                                                                                      | C1 (flows/auth.md §5) |
| `/onboarding/first-action`                                | Post-signup interstitial                                                                                                                                                                                           | C1b                   |
| `/` (Home tab)                                            | Home feed                                                                                                                                                                                                          | C2                    |
| `/explore` (Explore tab)                                  | Search + grid                                                                                                                                                                                                      | C3                    |
| `/post/{id}`                                              | Post detail                                                                                                                                                                                                        | C4                    |
| `/post/{id}/comments`                                     | Comments sheet (full)                                                                                                                                                                                              | C11                   |
| `/request/{postId}`                                       | Request stepper                                                                                                                                                                                                    | C5                    |
| `/capture` (via the ➕ chooser, M-11)                     | Measurement capture                                                                                                                                                                                                | C6                    |
| `/vault`                                                  | Measurement vault                                                                                                                                                                                                  | C7                    |
| `/orders` (Orders tab) · `/orders/{id}`                   | Orders list + detail                                                                                                                                                                                               | C8                    |
| `/profile` (Profile tab) · `/profile/{username}`          | Own / other profile                                                                                                                                                                                                | C9                    |
| `/profile/edit`                                           | Edit profile (profile photo · display name · bio — designer-scoped, hidden for non-designers (pages.md C9) · X-10 location)                                                                                                        | C9                    |
| `/notifications`                                          | Notifications sheet                                                                                                                                                                                                | C10                   |
| `/profile/{username}/followers` · `/following`            | Followers/following                                                                                                                                                                                                | C12                   |
| `/settings` · `/settings/{notifications,privacy,account}` | Settings root + the B7-mobile sub-screens (canvas 207:*) — account & data carries the export-first delete ladder                                                                                                   | pages.md B7           |
| `/designer/onboarding`                                    | Designer onboarding & KYC                                                                                                                                                                                          | C13                   |
| `/designer/onboarding/payout`                             | Payout banking form (Paystack states) — a sibling under the prefix, not a child (the capture-guide precedent: re-verification entries must not stack a stale intro)                                                | C13                   |
| `/earnings`                                               | Earnings & payouts                                                                                                                                                                                                 | C14                   |
| `/create/post`                                            | Post composer (designer) — media grid over the `MediaPickerService` seam (image_picker live / bundled-sample fake), caption, snapshot-attach toggle (drawn only when `GET /capabilities` reports `posts_snapshot`) | C15                   |

The ➕ tab is an entry **gesture**, not a shell branch: it opens the
M-11 chooser sheet over the current tab ("Take measurements" →
`/capture`, §10; "Post an outfit" — designer-gated → `/create/post`
for designers, `/designer/onboarding` otherwise).

## 6. Data layer & mock-first (TEST_MODE parity)

Every repository is **abstract**, with `*Remote` and `*Fake`
implementations satisfying the same interface — the compass-app pattern
(standards-research.md item 7). ViewModels depend only on the abstract
type; nothing above the repository boundary knows which implementation is
active. This is the mobile analogue of web's `TEST_MODE` seam
(web-implementation.md §5): the two entrypoints (`main_dev.dart`,
`main.dart`) pick the provider-override set (M-7) — both ride fakes
today; `main.dart` (prod) is where `*Remote` is introduced when API
wiring lands (§1 phase 4). No `if (kDebugMode)` branching inside
feature code.

The fakes run the **real session lifecycle** (decided
2026-07-22): `AuthRepositoryFake` persists a labeled session marker
through the same secure-storage seam the API-session implementation uses
for tokens at rest, so a first-ever launch boots signed out to C1, the
instant fake "Continue with Google" survives relaunches, and sign-out
purges it back to C1 — exactly web TEST_MODE's session behavior, over
the same boot gate prod will use (§9).

`*Fake` repositories read seeded JSON from `assets/seed/` — the
dev-flavor asset scope keeps seed data out of prod bundles. Domain seed
files (one per domain, mirroring the mock server's grouping,
web-implementation.md §6) tell the **same story** as the web dashboard's
seed so a person moving between the phone and the web app sees one
coherent world, not two disconnected demos; the C6 capture seam's
non-domain seeds and the shared photography pool ship alongside them.
The `assets/seed/dev/` bundle, in full:

| Seed file                              | Domain                                                                                                                                                                                                                                                         | Ties to (web parity)                     |
| -------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------- |
| `assets/seed/dev/me.json`              | Signed-in test user: non-designer, vault populated across all three freshness states, follows several designers; account fields (email · bio · notification/privacy prefs · consent ledger) for C9/B7                                                          | web §6 "signed-in test user"             |
| `assets/seed/dev/designers.json`       | Eight designers of the C47 international set (four Nigerian, four in London, Milan, Houston and Accra), each with their own photograph, incl. `aisha.garba.atelier` (Abuja, proximity-ranking exemplar)                                                        | web §6 designer cast                     |
| `assets/seed/dev/accounts.json`        | The community cast (C47 shoppers, each with their photograph, bio and city) + the full follow edge list — C12 lists and every profile count derive from these edges (follower counts mirror the graph)                                                         | web §6 `seedFollows` verbatim            |
| `assets/seed/dev/earnings.json`        | The designer-monetization story: `maisonadaora` carries the ratified C14 canvas ledger (₦82,500 available / ₦45,000 escrow, Paystack refs)                                                                                                                     | web canvas A6/B9 demo story              |
| `assets/seed/dev/posts.json`           | Published posts with the C47 photographs, captions, style tags and each designer's price in their own currency                                                                                                                                                 | web §6 posts / design.md §8.3 asset pool |
| `assets/seed/dev/vault_sessions.json`  | Scan + manual measurement sessions (the source for `me.json`'s vault and for measurement snapshots frozen into orders)                                                                                                                                         | web §6 vault seed / capture-qc.md        |
| `assets/seed/dev/orders.json`          | All ten order-lifecycle states, at least one per role view, incl. an escrow-held payment and a dispute-frozen order                                                                                                                                            | web §6 "all ten states"                  |
| `assets/seed/dev/notifications.json`   | Every notification kind, part unread                                                                                                                                                                                                                           | web §6 notifications                     |
| `assets/seed/dev/capture_samples.json` | The fake camera's QC scenario catalog — one scenario per fail code plus the happy path and a multi-fault exemplar, carrying the simulated pipeline metrics the real threshold evaluation runs against                                                          | capture-qc.md fail-code table            |
| `assets/seed/dev/sample_frontal.png`   | The bundled front-pose frame every fake-camera scenario previews/captures                                                                                                                                                                                      | C6 capture (M-10 front pose)             |
| `assets/seed/dev/sample_side.png`      | The bundled side-pose frame (right profile)                                                                                                                                                                                                                    | C6 capture (M-10 side pose)              |
| `assets/seed/dev/social/`              | The C47 photographs of the seed people (`avatars/<username>.jpg`) and their looks (`looks/<post key>.jpg`), the same images as the local stack's seed — `/social/…` URLs resolved to bundle assets by `seed_media`; `demo/` keeps the body and try-on fixtures | C47, `make seed-local`                   |

The web seed's moderation queue has no mobile counterpart: filing a
report (`PostRepository.reportPost`, held in-memory by the fake) is the
only moderation seam shipped — a `moderation.json` joins the bundle
if/when a queue surface lands.

`*Fake` implementations apply the same invariants the web mock store
unit-gates (comment counts match comment lists, follower counts mirror the
follow graph, snapshots are frozen copies, plausible event cadence) rather
than re-deriving them ad hoc — where practical, the fakes parse the
identical JSON shapes the web mock server already seeds from, so the two
seed sets can be regenerated from one source later without a divergent
schema.

**Data models**: `freezed` for domain models (immutable, one per
repository); `json_serializable` for API models — kept **separate** from
domain models because the Go API's JSON shapes drift from what the UI
wants (the same separation web's `models/` layer doesn't need to make,
since it talks to its own mock/API directly). `build_runner` generates
both; `.g.dart`/`.freezed.dart` are committed with a CI codegen-fresh
check (generated code is reviewed like any other diff, never silently
regenerated in CI only).

## 7. Design system

**Material 3 + one `ThemeExtension` per token group**, generated from the
apparule Figma variables collection (design.md §7) — the tokens JSON
committed in-repo is the reviewed artifact; the generated Dart
(`lib/src/core/theme/tokens/`) is never hand-edited, matching web's "no raw
hex in components" discipline (web-implementation.md §1) applied to
Flutter's theming model instead of CSS variables. Light and dark themes
build from the same token set (design.md §2's true-black dark palette);
fonts (Inter) are bundled, not fetched at runtime. Material widgets and
their localizations come from the standalone `material_ui` package; the
SDK's frozen `package:flutter/material.dart` and `cupertino.dart` are
never imported.

**One `core/ui` module per Figma C-series component set** — constructor
parameters mirror the Figma variant axes exactly, the same rule web's
`components/ui/*` follows for its component sets (web-implementation.md
§1). The shared parts (button, app bar, tab bar, sheet, status pill, empty state,
skeleton, banner) have widget tests; no golden or pixel baseline exists. MI specs that apply to mobile
(design.md §4; MI-20 haptics is mobile-only, the one MI not shared with
web) are implemented with the shared duration/easing tokens (§2 foundations
table, design.md §2) plus platform haptic feedback where named.

## 8. Quality gates

CI (mobile lane, closing CV-7 — the legacy app has zero tests and no
mobile CI lane today):

1. **Format check** — `dart format --set-exit-if-changed`.
2. **Codegen-fresh check** — `build_runner build` produces no diff against
   committed `.g.dart`/`.freezed.dart`.
3. **Static analysis** — `flutter analyze --fatal-infos` with
   `very_good_analysis` (strict casts/inference/raw-types) plus the
   `riverpod_lint` analyzer plugin.
4. **Tests** — `flutter test`; the coverage gate (`--coverage` held by
   `very_good_coverage`) is deferred to a later wave. Unit tests
   (`mocktail`, not `mockito`) cover ViewModels, repositories, and
   services; widget tests cover the screens that carry behaviour over their `*Fake`
   repositories; no golden or pixel baseline exists (§7). Every displayed price goes through
   `core/utils/money.dart` `formatMoney` and shows its currency symbol;
   `money_display_guard_test.dart` fails the build on a price written as an
   ISO code or a letter N (C60). A price shows only in the currency the
   server names, and a converted price follows the phone's region
   (`viewerCurrencyProvider`, read from `GET /countries`) at the rates
   `GET /fx-rates` serves; none is assumed, and
   `currency_default_guard_test.dart` fails the build on a hard-coded
   currency default or fallback (C37, C72).
5. **Live click-through** — after each deploy the live app is opened and
   clicked through by hand (R132); no automated device journeys run.
6. **Build gate** — every PR runs analyze+test plus an unsigned
   iOS-simulator build (`mobile-ios`, dev flavor: proves the Xcode flavor
   wiring, the SwiftPM graph at the iOS 15 floor, and that the flavored
   seed assets bundle); no `apk` build job exists yet, and `main`-merge
   itself never deploys (X-6, matching the web build+test-only gate).

## 9. Auth

Google sign-in **only**, carried from X-1/flows/auth.md unchanged in
substance — mobile has no "email stub" to delete because it never had a
production backend; the legacy screen surface implementing the forbidden
methods was quarantined at the cutover and removed 2026-07-22
(CHANGELOG.md).

**Auth posture [Decided 2026-07-22, user; sign-in method 2026-10-28]**:
the TEST_MODE-parity fakes are the **ratified state until phase 4**, and both
flavors ride `AuthRepositoryFake` over the real session lifecycle (§6).
The API wiring below stays documented but **gated**: no entrypoint wires
`apiAuthRepositoryOverride()` before the explicit phase-4 go (§1).

- **Same flow as the web (M-13)**: `AuthRepositoryApi` opens
  `GET {API_URL}/api/v1/auth/sso/google?return_to=apparule://app&cv=<S256
challenge>` in a browser tab (`flutter_web_auth_2`, callback scheme
  `apparule`); the API runs Google's code flow and returns to
  `apparule://app/auth/callback?handoff=<code>`. The app posts
  `{handoff, verifier}` to `/api/v1/auth/sso/exchange`, stores the returned
  access token in secure storage and sends it as `Authorization: Bearer`
  (`apiClient` interceptor). A dismissed tab or `error=access_denied` is
  `canceled`; connectivity failures are `network`; the rest is `unknown`.
- Silent restore reads the stored token back through `GET /api/v1/me` on
  app start (a 401 clears the token and boots signed out), replacing the
  legacy's splash-screen logic that could route a returning user back to
  `EmailVerificationPage` forever (audit ledger critical finding #4).
  Sign-out posts `/api/v1/auth/logout` and clears the token even when the
  call fails.
- `API_URL` must share its host with the API's `GOOGLE_REDIRECT_URI`
  (deploy-runbook.md §2): the sign-in state cookie is set on the start
  request and must reach the Google callback. Android registers the
  `apparule` scheme through the plugin's `CallbackActivity`; iOS needs no
  extra setup. Firebase stays for push only (`firebase_core`, §2).
- **Boot gate**: cold start runs the silent restore behind the branded
  in-app boot frame (`BootScreen` — Story wordmark on the token `bg`,
  continuing the native splash; a quiet spinner only past ~300ms). The
  router mounts only once the session value settles and the capabilities
  report is answered (at most 3 seconds, then the answer kept from the last
  run; with none kept, until the read answers or fails after 8 seconds,
  then the Try Again state), so a signed-in
  relaunch never flashes C1 and a signed-out boot lands on C1 with the
  answer known. A signed-in relaunch settles the session at once on the
  account kept beside the token (secure storage, bound to that token, not
  used once the token's `exp` has passed) and reads `/me` behind it: a
  changed account replaces it, a 401 signs out, an unreachable API keeps
  it (N248). Nothing is awaited before `runApp`: Datadog and the
  reduced-data read start beside the first frame. The dev fake persists
  its session through the same seam (§6), so both flavors exercise this
  exact flow.
- Session tokens live in `flutter_secure_storage` — never
  `SharedPreferences` (the legacy app's session model: plaintext PII as the
  session itself, audit ledger critical finding #3 / CV-2).
- Wrapped in an abstract `AuthRepository` with `AuthRepositoryApi` and
  `AuthRepositoryFake` (§6) — the fake satisfies the same interface so
  every screen downstream of sign-in works identically over seeded data
  before the API wiring lands.
- Screen inventory: `login_page` becomes the single auth screen (C1, Google CTA + legal links, same copy as web's `/signin`); `sign_up_form`,
  `sign_up_screen`, `forgot_password`, `reset_password`, `verify_email`,
  `sms_verification`, `verify_account` are retired **by name**, per
  flows/auth.md §5, the identical screen-removal list already ratified
  for the web auth surface, applied here to their Flutter equivalents.

## 10. Measurement capture contract (C6)

Canon: **two photos, front + side (right profile), plus height** (M-10,
decisions.md; api.md `POST /measure`; capture-qc.md; flows/vault.md §1).
The pose progress renders as a centered over-media bar title ("Pose 1 of
2" / "Pose 2 of 2", M-9).

- **Flow**: 5-step guide (intro · get ready · phone setup · front pose ·
  side pose — the canvas-first frames own copy and art, M-8; the ARB
  re-keys to the canvas strings) → front capture with the front
  **silhouette overlay** (frame the subject against a body outline) and a
  **3-2-1 countdown** (the legacy `countdown.dart` `AnimatedWidget` is
  salvaged as-is per §11) → side capture with the right-profile silhouette
  (arms relaxed) and its own countdown → height step (when not on file) →
  upload (`image_front` + `image_side` + height, one request) →
  processing state → results.
- **Height input**: collected once per session (`user_height_cm`, api.md
  `POST /measure` form field, the field displays inches by default per
  A-9, entry converts to canonical cm), feeding the
  `scale = (user_height_cm × 0.93) / body_height_px` correction from the
  front image (capture-qc.md §3,
  `method: mediapipe_2d_v2`); girths estimate from the two views, the
  **[Specified: measurement pipeline recalibration needed]** marker lives
  in capture-qc.md §3 and lands with the backend phase.
- **QC fail codes**: **per pose, first-failure-only** (capture-qc.md
  §1/§2). The front pose surfaces `undecodable_image`, `low_resolution`,
  `poor_lighting`, `blurry`, `no_body`, `multiple_bodies`, `partial_body`,
  `not_frontal`, `camera_tilt`, `arms_position`, `too_far`, and `not_measurable` when the estimator refuses a capture that passed QC; the side pose
  adds `not_side_profile` and swaps `arms_position` to the arms-relaxed
  rule with its side-pose copy. A failing pose re-enters its own camera, an accepted pose is never discarded, and a retry never advances the pose
  counter; `not_measurable` refuses the pair, so its retake restarts at Pose 1 and shoots both again. One actionable retake instruction, never a stacked list.
- **Results**: measurement cards stagger in with per-measurement
  `confidence` (capture-qc.md §4; values under 0.7 render a "low
  confidence, consider retaking" chip); values display in inches by
  default (A-9, the MI-13 toggle flips to cm; storage stays canonical
  cm); "Save to vault" is primary,
  "Retake" is quiet; a manual-entry fallback exists for QC that never
  clears. Saved results route into the `measurements` feature's vault
  screen (C7) — the same vault a request's measurement-snapshot picker
  (C5) reads from.
- What does **not** exist yet: the SMPL/girth pipeline (roadmap Phase 3)
  and the recalibrated two-view girth estimation — capture ships against
  the current 2-D MediaPipe method only; the response schema's
  `method`/`confidence`/`qc` fields are additive, so C6 requires no rework
  when either lands.

## 11. Legacy disposition

Read-only audit of the pre-standard `mobile/flutter` prototype (124
tracked files, UI-complete, **zero backend integration** — no URLs/`http`
calls anywhere in `lib/`) produced the salvage ledger the restructure (§1
phases 1–3) executed. What of that ledger still shapes the current tree
is below; the quarantine-and-removal history lives in CHANGELOG.md.

**KEEP**, `countdown.dart` (clean `AnimatedWidget`, reused as the C6 3-2-1
countdown, now `src/core/ui/countdown.dart`); the logo asset; the l10n
pipeline (`l10n.yaml` + `.arb` workflow, re-keyed en-only); the iOS shell
(patched, not replaced, freshest piece of the legacy tree: modern
`AppDelegate`/`SceneDelegate`, bundle `io.cuesoft.apparule`).

**REWRITE**, `main.dart` (the boot idea is kept; the static
`ValueNotifier`/locale plumbing and `didChangePlatformBrightness` override
are dropped for Riverpod + the theme system, §4/§7); `splash_screen.dart`
(routes on session state, not a hardcoded destination, fixes
critical finding #4); `home_screen.dart` → becomes C1's Google CTA screen;
`guide_screen.dart` → becomes C6's canvas-first 5-step guide (front + side
poses, M-8/M-10; copy re-keyed to the canvas strings); the localization
core (re-keyed en-only, the `sq`/Albanian locale dropped);
`persistence.dart` (narrowed to a theme-preference flag only, the
PII-as-session pattern is deleted, not migrated, CV-2);
`app_text_field.dart` (retokened against design.md §2); the `android/`
project (regenerated: AGP 8+/Kotlin DSL, package renamed off
`com.example.apparule` to match the `io.cuesoft.apparule` applicationId,
ARCore/Sceneform dependencies dropped, real release signing replaces the
DEBUG-key config); `README.md`/`.metadata`/`.gitignore`.

The outer `mobile/android/` and `mobile/ios/` directories are **reserved
placeholders for possible future native (non-Flutter) apps** (decided
2026-07-22, `.gitkeep`-held) — the Flutter app's platform dirs
live inside `mobile/flutter/`.

**Toolchain findings folded into the restructure phase (§1)**: Dart
constraint `>=3.1.2` (Sept 2023) raised to the ratified floor; `.metadata`
(pinned at a 3.13-era `flutter create`) regenerated; `provider ^6.0.5`
removed (superseded by Riverpod 3, §4); `sms_autofill` dropped with the
auth screens it served (its Android permission model was permissionless, no manifest change needed there; the `CAMERA` permission and
`NSCameraUsageDescription` that C6 requires are declared in
`AndroidManifest.xml` and `ios/Runner/Info.plist`); `flutter_svg`,
`shared_preferences` (narrowed use, see REWRITE), and
`flutter_launcher_icons` carry forward current-ish; `intl` stays
`^0.20.2`, the SDK's `flutter_localizations` pins intl 0.20.2 exactly,
so `^0.20.2` is the widest range the SDK admits and the ledger's
`^0.20.3` cannot resolve.

## 12. Acceptance

- [ ] Mobile CI lane green (format, codegen-fresh, analyze --fatal-infos
      with the riverpod_lint plugin, flutter test — the coverage gate is
      deferred to a later wave) before any feature PR merges
- [ ] `flutter/android`/`flutter/ios` are the Flutter app's platform
      directories and `flutter/web/` is gone; the outer `mobile/android`,
      `mobile/ios` placeholders stay reserved for future native apps (§11)
- [ ] Every repository is abstract with `*Remote` + `*Fake`; `dev`/`prod`
      entrypoints run entirely on fakes seeded from §6's narrative
- [ ] Zero password/phone/OTP auth surface remains; Google sign-in is the
      only CTA (flows/auth.md §5 parity verified)
- [ ] C6 two-pose capture produces a `mediapipe_2d_v2` result with
      per-measurement confidence and per-pose first-failure QC codes,
      saving into the vault (C7)
- [ ] API wiring (phase 4) changes zero ViewModel or screen code — only
      provider overrides move from `*Fake` to `*Remote`
