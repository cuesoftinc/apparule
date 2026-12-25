# Changelog

All notable changes to Apparule are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Security

- On Pub/Sub, commerce's money events (payment outcomes and ad campaign states) travel on their own topic, `apparule-payments`, which only commerce may publish to; sharing one topic keeps an ad charge and the campaign state after it in order. common takes them from its new `/internal/pubsub/payments` route, which accepts nothing else. This is phase 1: the shared results route still handles them so none is lost while services roll, and logs a warning (`commerce money event on the shared results route`) for each; a later release makes it refuse them. During the roll, outcomes for one order can arrive on both topics; outcome slots are idempotent. Kafka (self-host) is unchanged. The topic and its push subscription must exist before commerce publishes there.

### Fixed

- A held payout could be booked twice when two runs of the hourly orders sweep overlapped. Cloud Scheduler retries an hourly job whose answer is late, and a cold start can take longer than its deadline, so a retry could start while the first run was still working. Both runs then asked commerce for the same payout. Paystack paid once, by the shared transfer reference, but common booked the escrow out twice and told the designer twice. Now one orders run holds a transaction-level lock, and a run that overlaps it skips its work. A `payout_released` for a payment that is no longer held writes no ledger lines and is kept for a person (`not_applied`). Tests prove both, and fail on the old code.

## [1.2.35] - 2026-12-24

### Fixed

- Notifications about a client's consent, an instance request, a report update, a wholesale sample request or a wholesale order now reach people. Their reference kinds (`customer`, `instance_request`, `report`, `sample_request`, `wholesale_order`) were missing from the `notifications.created` contract, so the outbox parked every one and no push or email was sent (ENG-234). A test now fails the build when the service sends a reference kind the contract does not list.

### Changed

- A release is server only unless its notes say `Apps: ship` on a line of their own: without it neither store workflow builds, and both show a `release skipped` job (`release-apps.sh`; an unreadable release event fails the job, so nothing uploads). A release that ships compares the app with the last release whose store run really uploaded (`release-changes.sh`, `SHIPPED_JOB`, read from the runs, not the notes), so app changes in a server-only release go with the next app release. `make check-production-release` fails the build if either store workflow builds without the marker. Found preparing v1.2.35: a server-only release would have uploaded an unchanged app, because a journey pass existed on its `mobile/` tree.
- The Google Play and TestFlight uploads now need the customer journey to have passed on both phones: each store workflow refuses to build unless a successful `mobile-journey` run on the release's exact `mobile/` tree holds a report of at least 13 steps PASS, none FAIL or NOT RUN, from both the Android emulator and the iOS simulator (`release-journeys.sh`). A missing or expired report refuses the upload. It gates only the two store uploads, never the API or website release; a refused upload is re-run with the workflow's failed jobs once a pass exists, without a new tag. `make check-production-release` fails the build if either store workflow drops this. v1.2.34 reached Google Play before any journey had passed on its code.

## [1.2.34] - 2026-12-23

### Security

- Outside production, api/common and api/commerce refuse to start with a live payment or shipping key (sk_live_, rk_live_, pk_live_ in PAYSTACK_*, STRIPE_SECRET_KEY, SHIPPING_*_API_KEY) or with a carrier adapter (Terminal, DHL) on its live API as the adapter resolves its URL, naming the setting and never its value (commerce also stops pydantic echoing its settings into a start-up error). Staging once ran production's live shipping pair. The Helm chart sets APP_ENV=production for the services that read these keys; any other self-hosted production must set it too, and a DD_ENV other than production overrides it.
- The Paystack webhook keeps only Apparule's own events (its charges, payouts, and refunds and disputes of its own charges). Every other event on the shared Paystack account is answered 200 and logged in one line, never stored, forwarded or raised as money needing attention.
- The Paystack webhook verifies the `Paystack-Signature` header with `whsec_` signing secrets (`PAYSTACK_WEBHOOK_SECRETS`, comma-separated, two during a rotation). The legacy `X-Paystack-Signature` header stays accepted only while `PAYSTACK_SECRET_KEY` is set. Each event logs which header verified it.
- A charge.success webhook no longer settles from its own fields: common asks Paystack for the transaction (`/transaction/verify`) and settles from that answer, through the same path as the customer's return.
- Every Paystack call (common and commerce) sends `PAYSTACK_API_KEY`, a restricted key, when set, and the secret key until then.

### Fixed

- A delivery label the carrier does not sell (for example when its prepaid wallet is empty) now tells the designer plainly that delivery can't be booked right now and that the team is on it (`503 label_unavailable`), on web and mobile, instead of saying the carrier could not be reached. The order stays in progress, so a later try may buy. Each such failure logs one `label not bought` error line with the reason's class (wallet, rate, address, auth or other), never the carrier's words.

### Added

- The 15-minute shipping poll reads each carrier wallet once an hour (Terminal: `SHIPPING_ACCOUNT_NUMBER` names the user whose wallet pays) and logs `carrier wallet low` below `SHIPPING_WALLET_LOW_BELOW`, or once the wallet is empty.

## [1.2.33] - 2026-12-22

### Fixed

- A payout delivered again reports the transfer already made (#963): commerce first looks Paystack up by the payout's reference and posts only when there is none, so a redelivered settlement no longer reports a failed payout for one that went out, and sends nothing when Paystack cannot say.

## [1.2.32] - 2026-12-22

### Added

- A bus seam, `BUS_DRIVER=kafka|pubsub`: hosted Apparule can run its services on Google Pub/Sub (push to each service, try-on by streaming pull with a doorbell push), while self-hosting keeps Kafka, the default; a blank value means Kafka (#946).

### Changed

- Dependency updates: common's Go modules, the moderation, commerce and segmentation Python groups, and the web, uploads and realtime npm groups (#955, #956, #957, #958, #959, #960, #961).

### Fixed

- A dispute settled in part pays the designer and books the payout: common claimed one payment outcome per message, so it kept the shopper's refund and dropped the payout that followed it under the same message; it now keeps the first decision of each kind (charge, payout, refund, recipient; each ad charge on its own) (#951).
- A refund is made once however often its message is delivered: commerce first asks Paystack or Stripe for a refund already made under the order's key (Paystack refunds carry no key of their own, and Stripe forgets its keys after 24 hours), refunds nothing when the provider cannot say or shows refunds it cannot account for (`refund_unconfirmed`), and a Stripe payout first looks for a transfer already made for the order.
- A spend batch delivered again no longer closes or reopens a campaign on stale totals: its state is dated by when the batch was taken.
- On Pub/Sub, the try-on doorbell holds its push open while a drape runs (up to `TRYON_DOORBELL_HOLD`, 540 s) and asks to be rung again while busy, so Cloud Run keeps the instance for drapes longer than 15 minutes (#949).
- Each platform registers for push with its own Firebase app's API key: store builds carry both keys and the iOS app no longer sends the Android key (#933).

## [1.2.30] - 2026-12-19

### Added

- llms.txt lists the App Store and Google Play listings, and Safari offers the iOS app with its Smart App Banner (#928).

### Changed

- Dependency updates for the app, web, uploads, realtime, common (Go), commerce, moderation and segmentation services (#916-#923, #927); moderation stays on tokenizers 0.x.
- Pull request CI runs every job the push-only gate used to skip, with a check that fails when one is skipped again (#926).

## [1.2.29] - 2026-12-19

### Changed

- The App Store badge on apparule.com links to the live iOS listing instead of showing Coming soon (#924).

## [1.2.28] - 2026-12-18

### Fixed

- Try On says a picture takes up to five minutes instead of about 20 seconds, on web and in the app, in all five languages (#912).

### Changed

- Dependency updates for the web, uploads, common (Go), commerce, moderation and segmentation services and the app (#903-#909).

## [1.2.27] - 2026-12-17

### Changed

- The iOS store release signs with the stored Apple Distribution certificate and App Store profile instead of minting a new development certificate on every run, so Apple's certificate limit can no longer stop an upload (#899).
- Release images go to Docker Hub straight from the build and production copies them inside Google in the same region, cutting Artifact Registry internet egress (#900).
- The live provider scales to zero on staging like every other service (#910).
- A push to main skips the full test suite when the same tree already passed on its pull request (#901).
- Dependabot reads the private npm packages and Go modules, so it can raise updates for them (#902).

## [1.2.26] - 2026-12-17

### Fixed

- Try On waits up to six minutes for a picture on web and in the app instead of two, matching the worker's own five-minute limit plus a cold start. A shopper's first look on their drawn body (stand-in photographed, then dressed) takes about three to five minutes from cold and was shown as "Couldn't Make Your Picture" while it was still being made; waiting costs no extra credits. The worker now logs how long each stand-in step takes and warns when it retries (#897).

## [1.2.25] - 2026-12-17

### Changed

- Try On for a shopper with no capture photo, or who declined photo consent, now dresses a photographed stand-in made from their 3D body (sex, skin tone, hair, build and pose) instead of the flat-shaded drawn body, so the Photo tab shows a real person rather than a CG mannequin. The stand-in is made once per body and look and is erased by every measurement, Try On, consent and account delete. Earlier mannequin pictures are made again on the next view (#895).
- The 3D tab draws nylon matte (roughness 0.78, sheen 0.12), so dark nylon jackets no longer read as striped satin (#895).

### Fixed

- Reels, feed, post and live video play in Chrome and other non-WebKit browsers: HLS goes through hls.js everywhere except WebKit, where Chrome's native player rejected the byte-range playlists with "Couldn't play this video". A Playwright reel playback test guards it (#894).
- A couple's post is drawn as one outfit for each wearer whatever the garment reading says the post sells, so the second wearer no longer gets only a top over their own clothes (#893).

## [1.2.24] - 2026-12-17

### Added

- apparule.com is open to search and sharing. A route table drives `robots.txt` (`Allow: /` for public marketing and content pages), the sitemap (with public profiles, posts and events from the new `GET /api/v1/public/index`), per-page titles, descriptions and canonicals, hreflang and JSON-LD (`MobileApplication` for Google Play, `WebSite`, `Organization`). Profiles, posts, Reels and events get 1200 x 630 share cards at `/og/...` with `summary_large_image`, and the default cards are 1200 x 630. The App Store badge reads "Coming soon" with no link until Apple approves; Google Play is a live link. `check:seo` fails the build when a public route loses its tags or robots and the sitemap regress (#882).

### Changed

- Staging, and the open-source edition host apparule.cuesoft.io (which serves staging data), are never indexed: pages and user content carry `X-Robots-Tag: noindex, nofollow`, sent from `next.config` headers instead of a proxy; the apparule.cuesoft.io landing pages stay indexable, and static files never carry the header. A spoofed `X-Forwarded-Host` cannot change the decision (#885, #886).
- The 3D body's default skin tone is read from the shopper's own capture photo (cheek, forearm and hand, white-balanced) instead of a fixed default; a tone the shopper chose still wins (#883).
- Reaching the daily Try On limit shows "Daily Limit Reached" with the time more become available, in all five languages, instead of "Try again in a few minutes"; the daily limits are five times higher and a server error from the fit service is tried again (#879, #883).
- Image builds retry apt and apk installs and registry pulls, and a lint check fails any Dockerfile that installs without the retry (#872).
- Web, uploads and test dependency updates, including jsdom 31.3.0 with a shared `matchMedia` test helper (#874, #876, #877).

### Fixed

- Try On on a couple's post draws the cloth of the shopper's own body: each wearer is cut out, the post's wearer tag picks the one used for the 3D garment, and the render uses the cut-out that matches the shopper. The second wearer's picture is the seller's own crop, trimmed halfway to the partner so his arm and cloth are not left in it. Before, one wearer (the man) was drawn on every shopper (#875, #887, #890).
- Try On draws each kind of garment as that kind: a top as a top, a bottom as a bottom, a dress, gown or jumpsuit as one piece, and a two-piece set as a top then a bottom. A cloth worn over the torso and a skirt (a kente set) is drawn as one piece with the shopper's own clothes taken off first, so no grey shorts show through; a head-tie, gele or sash keeps a set as two pieces, and a gown keeps its own drawing. Before, a blouse and long skirt became one long robe and a mermaid gown became flared trousers under a bodice (#878, #887, #889).
- The 3D garment's printed swatch no longer carries the wearer's hands or a mirrored centre stripe: a standing figure's swatch is cut from the middle of the torso as a square, and cloth in skin hues is no longer cut away in patches (#878).
- A photo of only the back of a garment is refused for Try On and the author is asked for a front photo, instead of the back being drawn as the front; a back photo beside a front photo is kept as an extra view (#875).
- The Try On worker stays awake while a drape is running, and a worker shutting down no longer cancels the drape job (#873).
- Looking for a running drape job no longer stalls every garment: a server error from the Cloud Run admin API is retried and logged, only the newest 100 executions are read, and a server error on an older page is taken as nothing running there (#881, #884).
- The 3D Try On tab stops after four minutes of "Fitting to your body" and offers Try Again (#879).
- Notifications show the sender's display name, not a raw handle such as `member_dcd33b` (#879).
- On iPad the profile grid and tab bar no longer slide under the side rail (#879).
- Log Out asks for confirmation, and the Settings body row shows a placeholder while it loads so Log Out does not jump (#879).
- The story ad header fits on a 320-point-wide screen (#880).
- The staging reels seed no longer leaves staging with no reels (#879).
- Public files (`/brand/...`, `/og-image.png`, landing images) answered 404 on staging: the share-card route read a file from `public/` at run time, so the standalone build kept a partial `public` folder. The wordmark is inlined and a check fails any run-time read of `public/` (#888).

## [1.2.23] - 2026-12-17

### Added

- Staff can resend a failed designer payout from the money queue. The failed attempt is reversed in the ledger first and a new transfer is sent once. A resend is offered only when the provider shows the transfer definitely did not go out (abandoned, failed, reversed, rejected or blocked); an unclear failure such as a timeout shows "Check at the provider first" with no resend (#858).

### Fixed

- Try On shows the garment exactly as the seller photographed it. When a photo has several people, the picture cut out for one of them is no longer told the caption, so it stops drawing details the photo never had (such as a patch on a plain jacket); the garment's shape is read from the seller's own photo as well, so a round neckline stays round; and a photo that cuts off the hem is now flagged on the first read, so the seller is asked for the garment length (#867).
- Photo Try On tells an empty picture-provider balance apart from a rate limit: FASHN answers "out of credits" with HTTP 429, which was retried as a connection fault and shown as "Something went wrong". It now fails at once with the reason `render_provider_out_of_credits` (no retry), logs the error `render provider out of credits` for a Datadog monitor, and the web and the apps show "Photo Try On is unavailable right now. Try again later." in all five languages. The tryon worker also reads the balance once a day, with the retention sweep (`POST /internal/credits`), and logs a warning under 50 credits and an error (`render provider balance empty`) at 0 (#869).
- A Try On garment is drawn by one 3D job, never two: when a deploy moved the drawing worker, the same request was handled twice and started two draping jobs, doubling the compute. The worker now skips a request it is already handling, and every 3D job it starts (garment, body, fit) first joins a job already running for the same request, starting a new one only if that job was cut short (#870, #871).
- A new listing's 3D garment no longer waits behind a bulk redraw: a listing published or a length edited is sent to the drawing worker first, and a backfill or redraw of many posts goes out one garment at a time, so a shopper's listing starts within about a minute instead of after the whole batch (#865).

### Changed

- Web, uploads and Python dependency updates (#860, #861, #862, #863, #864); jsdom stays at 31.0.1 because 31.3.0 breaks the web unit tests.

## [1.2.22] - 2026-12-16

### Changed

- Every order is charged in the currency its designer is paid out in, through the provider that pays them: a designer paid through Paystack (Nigeria) is in naira and charged through Paystack (a buyer abroad pays in naira and their bank converts), and every other designer is in their payout country's currency and charged through Stripe, so a payout always matches its charge. The server sets the order's currency; a post price or quote in another currency is refused (`price_currency_mismatch`), and an order is never moved to the other provider. `payout_account` now names the designer's `currency`. Stripe Global Payouts was declined by Stripe, so a non-naira order is no longer paid to a Nigerian account.
- A designer's payout counts as paid only when Paystack says the transfer is final. A transfer Paystack accepts but holds (for example, waiting for an OTP) stays pending, alerts staff in the money queue, and turns paid when `transfer.success` arrives; the designer is told once. Accepted transfers read "Sent, arrives next working day" in earnings on the web and the app, a held one reads Processing, and a dead one reads "Payout failed" (#853, #855).
- Pending payouts are flagged to staff after 72 hours, not 6, because live Paystack payouts land the next working day; a transfer that ends abandoned, failed, reversed, rejected or blocked fails the payout at once and keeps its amount for staff to resend (#855).

### Fixed

- Try On draws one person's garment from a photo of several people: a bridal party in five cuts of one lace, or a couple in a matching set, is no longer mixed into one garment. The garment reader counts the people and marks the one it read, that person is cut out onto a plain white ground, and the cut-out is read again, gives the 3D colour and is the picture the realistic preview dresses the shopper in. Before, the preview was handed the whole group photo and drew a bodysuit under an open robe with skin-coloured patches, and the 3D colour came from shadow and skin. A photo of one person keeps the reading it had.
- Release checks no longer fail on sign-in limits: the review and test sign-in addresses, which send no mail, skip the per-address and per-requester code limits, while the resend gap, the per-source and global limits and the wrong-guess lockout still apply (#852).
- Country, currency, bank and dial-code pickers never start on the first item in the list: the web picker no longer chooses an option you never reached when you press Enter or Space, a ticket tier keeps its own currency, and the server refuses a profile location with no country or an unknown one. A build check fails any first-item default (#856).
- A Try On garment that is never drawn no longer waits forever: a garment request still open after 24 hours, or after 3 hours when the drawing worker has answered nothing for an hour, is marked failed so it can be asked for again (#857).

## [1.2.21] - 2026-12-16

v1.2.20 never reached production (its deploy stopped before changing anything; see the release fix below), so everything listed under 1.2.20 ships to production in this release.

### Fixed

- Production releases no longer stop when the newest staging run rebuilt no images: every successful staging release now redeploys and records the images staging runs, a final check fails any staging run that ends without that record, and a build check stops either from being removed (#847).

### Changed

- Commerce and media start sooner: they connect to the message queue's producer and consumer together instead of one after the other (#835).
- A Try On garment keeps its shape across redraws: the post's tags and picture descriptions are read with its caption, the reading is stored per post and reused while the post is unchanged, and the reading is seeded so it is steady (#838).
- Under a Paystack test key the payout bank list includes Paystack's test bank (001), which takes any ten-digit test account without spending the test mode's three live bank resolves a day; a live key never lists it and refuses it.

### Added

- A seller can give a garment's length in centimetres when listing it, on the web and the app; Try On uses it when the photo cuts off the hem, and the seller is asked for it on the post when the reading finds the hem cut off. Length edits redraw at most three times an hour per post, and only for posts that can be redrawn (#840).
- A staging-only test designer sign-in (fixed code, its own settings) so the escrow release and Paystack payout can be proven with a real designer; production refuses it.

## [1.2.20] - 2026-12-16

### Fixed

- Try On keeps a printed garment's print even where it shares skin hues, and checks colour only on plain items, so a dark jacket stays dark (#837).
- Try On no longer takes a garment's shape from a single caption word: a dress, a set or an outfit, or the word short, leaves the shape to the photo, so a short kente dress and a wax shirt-and-dress set draw as dresses again. A caption names a shape only when it holds exactly one garment word; 65 captions in the app's languages are tested (#842).
- Order payments in any currency now settle: a dollar order paid with Stripe used to take the customer's money and never settle; every currency an order can carry now settles, escrows and refunds in the currency charged, and a naira Paystack payout for an order in another currency stops for a person to review instead of paying cents as kobo.
- Money requests are stricter and no longer leave an order stuck: a quote that names a different currency than the order is refused, requests with fields they never read are refused, a checkout that could not be created frees the order at once (instead of holding it for 30 minutes), and walking away from a hosted Stripe payment page frees the order too.
- When Paystack's account refuses a currency, checkout for orders, ads and tickets moves to Stripe instead of failing.
- Paying a Paystack fee-inclusive amount now settles: a payment that includes the fees the customer chose to bear is accepted for orders, tickets and ads, and a customer returning from a hosted checkout lands on a page that says paid or cancelled.
- A designer's own replay now offers Hide Replay and Show Replay in the post menu where it opens, as well as Delete.
- Try On's 3D garment keeps its own colour: an unprinted item takes the colour of its photo or listing (dark grey wool no longer comes out pink-tan), and a print is shown from clean cloth without skin or backdrop.
- A skirt in Try On 3D no longer stands 4 cm off the floor along one side seam: the skirt is laid out 0.4 cm off the body's middle, which closed that seam short, so it is now centred on the body before it is draped; a test fails without it.
- apparule.com and its public pages now show a Sign in button in the header (and in the phone Menu above Get the App) and a Sign in link in the footer, or Open Apparule for a visitor who is already signed in; a test fails the build if the shared header loses it.
- Signing in on a second web address no longer ends on "Sign-in was interrupted": sign-in now starts on the address that receives Google's and Apple's reply.
- A live stream stopped because our own frame check could not run no longer gives the host a strike or a 7-day pause (the stream still stops and staff review it), but a stream whose picture cannot be read is cut as a normal cut with a strike, and a host cut for an outage a third time within 24 hours gets the strike too; staff can cut a stream only as staff or unsafe frame.
- The home page's self-host snippets work on a clean machine: `make selfhost-up` starts the stack from the published images with no build or token, and `make helm-selfhost` installs the chart with its dependencies and random secrets. Both refuse to start without a mail key (`BREVO_API_KEY`, `BREVO_FROM_EMAIL`) unless `APPARULE_TRIAL=1` opts into log-only sign-in codes, with a warning.
- Self-host: the chart's services get a startup probe so the moderation model can load; compose no longer reports `jobs` unhealthy or fails `up` on a slow `uploads` start.
- Try On now shows you, never the garment's wearer: a woman trying on menswear gets her own body, face and measurements (and the reverse), and fits made on the wrong body are made again.
- A 3D garment is drawn from the item the post sells, read with its caption: a coach jacket worn over trousers is now the jacket alone, not a jumpsuit with legs (these garments are drawn again when they are next backfilled).
- Try On's 3D body is now your Measure body: the same face, skin and hair, in place of a plain faceless figure (your fitted looks are made again once).
- Describing or attaching a 3D garment to another designer's post now answers 404 not_found, as every other record of someone else's does, instead of 403; a test now fails the build if any designer route with an id answers otherwise.

### Added

- Replays: a host can hide a replay (and show it again) or delete it from the replay summary on the web and the app; a hidden replay disappears from comments, likes and reports for everyone else, one rule now decides who can open a replay, and the event page links to its replay.
- Try On's 3D body now wears the Measure base tee and shorts where the garment leaves it bare, drawn under the garment, and the garment's colour, print and fabric come from the seller's photo and listing; As Pictured is the first, default fabric.
- Try On's 3D garments now show real collars (shirt, coach, bomber and band collars, hoods and turtlenecks), and a front that opens, and paint the placket, buttons, zip, hem band and pockets on plain garments; colour chips still recolour them, and a printed garment keeps its print with no marks. Drawstrings, embroidery and hood cords are not drawn.
- A designer can now ask a shop customer who has no Apparule account for consent by link, from the client's page on the app and the web. The customer opens the emailed or texted link without signing in, sees who asks, what for and which measurements, and agrees or declines (a parent or guardian answers for a customer aged 13 to 17, and nobody under 13 can agree); they can withdraw from the same link at any time, which deletes what the designer holds for them. The answer is recorded with its time and the version of the text, the designer sees its status, and once a customer has been asked they are measured and sent their copy only after they agree. An agreement counts only for the contact it was given to; if the designer changes the contact, a new link must be agreed. A withdrawal from an old link whose agreement was replaced by another contact's erases only what the old agreement covered and suspends the new one for staff review (staff uphold or void it through two new moderation routes).

### Changed

- Releases hold a write lock on each project's Cloud Run services while they deploy, so an infrastructure sync can no longer overwrite a release halfway through; each project uses its own lock, and the lock checker fails the build if a workflow checks out code after signing in to Google (#825, #844, #845).
- The repository's list of the settings each service reads is checked against the infrastructure repository's copy, and a test fails the build if the two differ (#841, #843).
- Order payments, profiles and the signed-in session check are quicker: they make far fewer database trips (creating a request 29 down to 12, paying 17 down to 8, a signed-in profile 8 down to 5), and a test fails the build if one goes over its budget.
- Settling a payment is quicker when many happen at once: simultaneous settles now share one pass over the message queue instead of waiting in turn.
- Uploads start sooner: a new instance shares one Kafka connection, retries after 2 seconds and is no longer sent traffic before it is ready.
- Feed, Explore, profiles, looks and post pages are quicker: they are kept for a short time (30 to 60 seconds) and other people's new likes, comments and posts can take that long to appear; deleted, blocked, hidden, private and withdrawn content disappears on the next read, and ticket purchases and payment webhooks drop the saved copies at once.
- The signed-in session check is remembered for 10 seconds, so signed-in requests are quicker; signing out, signing out everywhere, suspension, role changes and deletion still take effect at once.
- On staging only, with a Paystack test key, the store-review accounts may hold test payout details and pay, so the commission journey can be proven; production and live keys stay closed.
- The home page Lighthouse gate rises to performance 87 (median of five), the page's agreed target by owner decision, and largest contentful paint 3.9 s, after two consecutive runner medians of 0.89 and 0.90.
- The home page now carries only the English catalog entries it can ask for (332 of 5,675, read from its code at build time); the rest loads once the page has settled, and at once on any other page. A test renders the home page with the small part alone, and the lint fails when the part is stale or a home-page component gains a lookup the list does not name.
- The home page's hero feed picture is also served as AVIF (36 KB against 53 KB at 640 px), so the first screen paints sooner on a phone (issue #458).
- The home page loads faster on a phone (issue #458, Lighthouse mobile performance 90 or more): its first load no longer carries the whole icon set, the pictures far below the first screen and the hero film wait until the page has settled, the hero's feed picture and film poster are smaller files, and its scripts come in fewer chunks. The look is unchanged; the CI gate is now performance 90 with a largest-contentful-paint budget, and `npm run check:first-load` fails the lint if the root layout or the home page imports the whole icon set again.
- Try On's 3D body and Measure's 3D body now share one lighting setup (light, exposure, shadow, tone mapping) on the app and the web, and a test fails the build if either one lights its own.

## [1.2.19] - 2026-12-15

### Fixed

- Try On's 3D view drapes top-and-bottom looks again: each release now updates the garment drape step in its own region, where it had been left on an old version.

## [1.2.18] - 2026-12-15

### Added

- Live streams are checked frame by frame while they run, and a stream stops if a frame is unsafe or the check cannot run.
- A sender who messages 26 people who don't follow them within an hour goes to staff review.

### Fixed

- Try Again on a 3D try-on that timed out stays on the 3D view.
- The budget hint in a made-to-measure request matches the look's price.
- Declining notifications is remembered after the app restarts.

## [1.2.17] - 2026-12-15

### Fixed

- Try On's 3D body wears the skin tone you chose, as Measure's body does.
- Try On's 3D view shows your fitted look as soon as it is ready, without switching tabs.
- Long dresses keep their length in Try On's 3D view instead of draping as a short top or mini dress; every look's 3D garment is redrawn once.
- Discover, Explore, posts, Inbox and your measurement list load faster: each request makes far fewer trips to the database.
- A designer's requote no longer restarts the 7-day quote window.
- Someone you blocked can no longer react to your messages.
- Staff see the kept evidence copy of a reported story, not the deleted original.

## [1.2.16] - 2026-12-15

### Changed

- The app, site and docs describe Apparule measuring first, then the social feed, try-on and the marketplace.

### Fixed

- Discover's Lagos chip no longer says "No results found": it now shows the posts of designers whose profile city is Lagos as well as posts tagged lagos.
- Discover's Men and Women chips find posts again: every published post with no audience tag, including older posts and posts with typed tags, is now tagged.
- 3D bodies for heavier builds now match their measurements instead of rendering slim; bodies already shown rebuild on their next view.
- Men's 3D faces no longer show dark specks on the nose, upper lip, jaw and ears.
- Landing pictures and other site files are cached for a year at their versioned address, so repeat visits load them from cache.

## [1.2.15] - 2026-12-15

### Changed

- A reserved App Review sign-up address (REVIEW_SIGNUP_EMAIL, REVIEW_SIGNUP_CODE) signs up with a fixed code; its account can never be a designer, take payouts, sell or pay.
- Designers must be 18 or over: accounts aged 13 to 17 keep the customer, model and creator roles but cannot become a designer or add a payout account.
- Docs now list the real sign-in methods and all eight services, record that both editions are one product, and drop Book a Demo and case studies.

### Fixed

- The App Review recording allows the photo consent before the camera and Try On, opens on the app launching, and shows only the iPhone Mirroring window.
- The sandbox seed runs against staging.apparule.com again; its guard now refuses only the production hosts.
- Posting, Reels, stories and Measure wait while the photo safety check starts up, showing "getting ready" instead of an error.
- The photo safety check starts as soon as you open the composer, a camera or Measure, so the first upload waits less.
- Upload errors now say what happened: the safety check starting, too many uploads at once, or uploads paused.
- New Reels and posts appear sooner after the upload is accepted.
- Events that are running say "On now" with their end date instead of a past start date.
- An event with no named host no longer shows an empty "Hosted by" line.
- Customers no longer see designer payout text in their order notifications.
- HEIC photos are no longer accepted: the server could not read them, and iPhones send JPEG anyway.
- A reel link that does not exist now shows Not Found on iPhone and Android instead of "No Reels yet".
- On iPad, Reset View no longer covers the 3D body's head, the Waist and Hips readouts have room, the profile fills the page, and the page beside the rail has no white strip.
- The Settings payout line keeps its space while it loads, so the list no longer shifts.
- Search fields on the web show a focus ring, and danger buttons change on hover.
- Missing pages are kept out of search results, and signed-out visitors no longer trigger a failed request on shared posts.
- The landing page sends phones smaller pictures.
- Cancelled-event and invite banners no longer name a host when a staff-published event has none.
- Tickets and event invites say "On now" with the end date for a running event, not its past start date.
- Measure's photo for a Unisex body shows you as photographed, never swapped into the women's or men's set.
- Feed videos autoplay muted and the Sound Toggle works; Low Power Mode no longer holds them.
- Feed and Reels videos fetch a fresh link after the app sits idle or a load fails.
- The feed Sound Toggle stays clear of the floating tab bar.
- The app draws its first screen without waiting for Datadog or the Low Power Mode check to start.
- A signed-in relaunch opens on the saved account at once and checks the session behind it, instead of holding the splash for the network.
- Story videos fetch a fresh link after the app sits idle or a load fails.
- A signed-in launch reads the account, notifications, the measurement vault and the phone's push registration once each instead of up to six times, so Home loads sooner.
- The sponsored card in the feed and stories reads the viewer and the campaigns in one database round trip instead of six.

## [1.2.14] - 2026-12-14

### Fixed

- Android no longer asks for photo library access; the camera gallery tile opens the system photo picker.

## [1.2.13] - 2026-12-14

### Fixed

- iPad no longer freezes after you discard a comment, and Discard works on the first tap on iPhone.
- iPad body rings and labels sit at the right heights, and the Your 3D Body lines wait for the body to load.
- The iPhone tab bar keeps its glass pill, and the Settings payout line no longer flickers.
- Share Profile opens beside its button on iPad, onboarding fills the iPad screen, and loading bars draw as one bar.
- Share links, payment returns and account deletion use apparule.com, and profiles open publicly at /u/<name>.
- Photos load as WebP sized to the slot, and uploads are compressed first.
- Reels start sooner, keep buffering ahead, and the progress bar follows the video.
- Sheets close on an outside tap and ask before discarding typed text.
- The tab bar shows on the five main screens only.
- Step footers stay pinned, the camera recovers after leaving the app, and system bars match media screens.
- Orders show their title, keep the iPad selection, and load each side on its own.
- Photo consent is honoured, the Try On footer fits, and copy says "you" or the person's name correctly.
- iPhone no longer sells paid tickets for events that stream in the app.
- Try-on renders follow the chosen body, sleeves drape evenly, and a render is charged once.
- The 3D body loads on iPhone, with one failure state and a skeleton frame while it loads.
- Settings icons draw correctly again.
- Onboarding no longer shows the old 3D body render.
- Every photo, reel and story upload names what went wrong, with the server's own reason when it refuses.
- Post an Outfit holds Publish until every photo has uploaded, and a failed photo can be retried.
- A 3D dress still being made says it is queued, then offers Check Again if it takes long.
- Measure asks for photo consent before it asks for your portrait.
- Unknown profile, post, event and reel addresses show Not Found.
- Press Kit shows on an event only once the host publishes it.
- Live chat and notifications wait for the server to be ready, so a cold start no longer drops them.
- Photo checks are warmed up before the first request, so the first post is not slow.
- The Reel camera opens on the first try, and you can delete your own Reel.
- Body Capture shows dark status bar icons on its light page.
- Measuring says it takes about a minute, which matches the real wait.
- Locations no longer repeat a city (Benin City, Benin City).
- Take Measurements reads your account again if the first read fails, and says so if it still can't.

### Security

- The private module token no longer lands in a Docker build layer; it reaches git through the environment of the one download command.
- A page opened from another site is read as a visitor, never with your sign-in, so it cannot reveal whether you follow or own something.

## [1.2.12] - 2026-12-13

### Added

- Redesigned Measure screen: cut-out body with rings, Front/Side/Back and Reset, and a three-stop sheet.
- Landing: a proper layout for phones held in landscape, and all seven app clips re-recorded from the current app.

### Changed

- Shared app parts across mobile screens (DRY round 2): hairlines, stats, icon buttons.
- Store workflows read the App Store Connect key ids as secrets and number builds above every earlier upload.

### Fixed

- Landing nav highlights the section you clicked, and lists sections in page order.
- A stale code chunk after a deploy reloads once instead of showing a broken diagram or viewer.
- Try-on drapes for trousers, top, two-piece and crop-top fit within 1 cm.

## [1.2.11] - 2026-12-13

### Fixed

- Store builds pass the sample-data preflight; CI now runs the same check.

## [1.2.10] - 2026-12-13

### Added

- Events have a searchable Country field that starts from your own country.
- Hosts can show the guest list to ticket and RSVP holders, off by default.
- Privacy settings gain Appear on Guest Lists, on by default.
- Not Interested hides a post at once, with Undo, on the feed, Explore and Reels.
- For You ranks the designer and style of a post you hid lower for a while.
- iPhone pays promotions with the App Store.
- Unspent App Store promotion budget returns as promotion credit.
- Promotion credit pays campaigns in boost, create and payment.
- Story and Reel cameras show your latest photo in the gallery tile.
- Measure photo stands on the page as a cut-out.
- Feed videos autoplay muted, one at a time, like Instagram.
- One sound choice carries across every feed video.
- Data saver and Low Power Mode keep feed videos on their poster.

### Changed

- Pull to refresh draws the ring in the gap, like Instagram.
- Loading screens show skeletons shaped like the page, never spinners.
- Story camera places gallery, shutter and flip on one balanced line.
- Measure 3D body is lit to match the photo.
- Measure sheet keeps its header and unit switch pinned while rows scroll.
- Reset View matches the Front, Side and Back buttons.
- Confirm sheets, person rows, list rows and order cards share one design.
- Error and empty states share one design on app and web.
- Web headers, tabs, menus, dialogs and status pills share one design.
- Dress try-ons fit A-line skirts, wrist cuffs and waists better.
- The Reels tab now opens with sound on.

### Fixed

- Home keeps the stories row visible when pulling to refresh.
- Scrolling Home no longer leaves a blank band under the top bar.
- Reels captions no longer show yellow underlines.
- Status bar icons stay visible in light and dark themes.
- Measure Front, Side, Back and Reset View buttons work again.
- Refunded App Store purchases never become promotion credit.
- Authors can delete their own posts on the app and web.
- Deleting a post twice no longer reports an error.
- Deleting a post removes its like and comment notifications.
- Orders keep their picture after the designer deletes the post.
- A declined order on a deleted post no longer offers another request.
- Order cards show a placeholder when the look picture is missing.

## [1.2.9] - 2026-12-13

### Fixed

- Live comments, viewer counts and chat stay connected instead of dropping.

## [1.2.8] - 2026-12-13

### Fixed

- Go Live no longer hangs waiting for the stream to open.
- Live stream state is settled within a minute.

## [1.2.7] - 2026-12-13

### Added

- Age question refuses anyone under 13 and stores nothing.
- Parent or guardian name is asked with their email.
- Teens cannot switch on photo use for model training.
- Comments can be deleted by their author or the post owner.
- Posts can be edited: caption, price and turnaround.
- Photos are checked for low light before measuring.
- Go Live waits for the stream to open before starting.
- Press kit pictures show as thumbnails with Remove.

### Changed

- Feeds, grids, inboxes, threads and lists load 20 at a time as you scroll.
- Pull to refresh uses the iOS and Android native control on every list.
- Older messages load as you scroll up, keeping your place.
- Web lists refresh when you return to the tab.
- Likes, saves, reposts, follows and comments show at once and settle behind.
- Rapid taps on a like or follow end on the last one.
- Measurements PDF uses the Apparule email branding and your chosen unit.
- Your chosen unit is saved to your account and used for every export.
- Measurements PDF no longer shows confidence or technical details.
- Missing profiles, messages and exports show clear not-found and slow-down messages.
- Event times show in your own time zone.
- Order pages show due date, tracking number and all measurements.
- Order threads update live and show local times.
- Home header puts Create left, wordmark centred, heart and messages right.

### Removed

- The separate photo processing switch in Privacy settings.

### Fixed

- A retried comment send no longer posts twice.
- Message Designer opens the chat from a look.
- Log Out ends only this device's session.
- Event cover uploads no longer refused for organisers.
- Blocked designers leave the feed at once.
- Deleted accounts no longer appear in For You.
- Studio, ads, client copy and measure portrait defects.
- Liked heart is red and the like count shows once.

## [1.2.6] - 2026-12-12

### Added

- Profiles without a photo show a default silhouette avatar.
- The tab bar collapses on scroll, like Instagram on iPhone.

### Changed

- Icons are rounder, at Instagram's size and stroke.
- The app header wordmark is set in Space Grotesk Medium.
- Profile shortcut pills align to the left.
- Only bars float; pages end with their actions and comments dock.

### Fixed

- Blocked accounts leave your feed, Explore, Reels and comments at once.
- Blocked accounts no longer show in followers, following or notifications.
- Deleting your account signs you out of every session.
- Requests and addresses start on your saved country.
- Profile photos fill their circle; rings show only for real stories.
- Live stream events from Cloudflare reach the live provider.
- Store builds require the push notification settings.

## [1.2.5] - 2026-12-12

### Fixed

- Landing show and scene stages fill the screen on iPhone and iPad Safari.
- Landing sections stop jumping while scrolling on iOS Safari.
- Try On photos start sooner; the body model is ready in the image.
- A slow 3D fit answers as processing instead of timing out.
- Garment requests no handler can take are kept, not dropped.
- Moderation loads its model offline.
- The live provider no longer logs lost traces.

## [1.2.4] - 2026-12-12

### Fixed

- Landing sections hand off colour with long, smooth blends.
- Scenes renders run their scene's full height and meet edge to edge.

## [1.2.3] - 2026-12-12

### Added

- Garments drape in parallel, waiting their turn when GPU quota is busy.
- The drape job can run in its own project and region.
- A worker can drape on its own machine's GPU.

### Fixed

- Fashion Weeks walks follow touch scrolling and fill phone and iPad screens.
- Scenes renders run edge to edge with the text beside them.
- Link cards use the site's own fonts and pill button.
- Every landing section fills the screen and never clips.
- How It Works step 1 shows the front photo, then the side.
- Phone hero cards show whole in a swipe strip.
- Labels inside copy objects are translated.
- The fitted body wears the shopper's hair.
- Try On body look matches Measure, and 3D shows your own body.
- Signed-in and signed-out layouts are fixed on iPad, phone and Dark.
- Landing reveals fail safe on touch and after jumps.

## [1.2.2] - 2026-12-12

### Fixed

- Every page shows the chosen language on the live site, not only titles.
- Try On pictures show the whole person, head to feet.
- Choose Body Look scrolls straight to the look picker.
- The app's push device store keeps its test double out of store builds.

## [1.2.1] - 2026-12-12

### Fixed

- Database updates move data past row-level security, so the API starts.

## [1.2.0] - 2026-12-12

### Added

- Landing has a colour per section, scrubbed motion and clay objects.
- Fashion week shows play their walks at 1080p and follow the scroll.
- Arabic pages use an Arabic typeface and announce every language to search.
- Capture guides trace the 3D body's own outline.
- Designers' published looks are converted to 3D garments for Try On.
- Reels and live video play through HLS on the web.
- Choose Body Look takes a shopper from Try On to the look picker.

### Changed

- Try On keeps waiting while a fit is made instead of giving up.
- Try On names the real next step: choose a body look or add a photo.
- Settings, post detail and events keep one edge and one width.
- Event covers keep faces in the frame.

### Fixed

- Feed, Explore and profile media run edge to edge on iPad.
- Post detail stacks in one column on iPad with the comment bar clear of comments.
- Request dialog is full screen on phones with Continue below the form.
- Country picker searches, lists real countries in order and selects with Enter.
- 3D body tab stops waiting after two minutes and offers Try Again.
- Measure and Vault show Height, Shoulder and Trouser in one balanced row.
- Settings rows wrap long titles; Buyer and Press say when the role is off.
- Help and Support opens inside the app with a back path.
- Reels viewer is full bleed on iPad.
- Empty story and Reels messages no longer ask followers to follow designers.
- Sign-in names the wait when too many codes are requested.
- Feed, profile and shell requests load in a lighter order.
- Web writes from every listed first-party origin pass the cookie check.
- Video check scores the frames before and after every cut.
- Video with too many scene changes is told to trim it or use fewer cuts.
- Video check never runs past its 90 second deadline.
- Messages a worker cannot handle are kept as identifiers, not dropped.
- Outbox rows that can never be sent are parked, not retried.
- Daily retention stops starting account purges once its time budget passes.
- 3D garments keep their colour, floor length and a hem above the floor.
- Try On's worker drains its queue before shutting down.
- Orders on iOS load, and the iPad home keeps one left edge.
- Signed-out pages fit every width, including French and Arabic navigation.
- Uploads from the web post through the site, not the ticket address.

## [1.1.7] - 2026-12-11

### Fixed

- Try On pictures finish instead of failing at the provider download.

## [1.1.6] - 2026-12-11

### Fixed

- Hand-entered measurements store height and weight and build the 3D body.

## [1.1.5] - 2026-12-11

### Fixed

- Store review sign-in takes more code requests and locks after wrong guesses.

## [1.1.4] - 2026-12-11

### Fixed

- Portrait Reels keep their shape; silent clips transcode.

## [1.1.3] - 2026-12-11

### Fixed

- Reels play in production; every playlist and segment loads signed.

## [1.1.2] - 2026-12-11

### Fixed

- Reels finish processing in production; every release deploys the media service.

## [1.1.1] - 2026-12-10

### Fixed

- Apple and Google sign-in on Android returns to the app signed in.
- Uploads reach the event bus instead of timing out.
- The try-on worker waits for the event bus instead of exiting.

## [1.1.0] - 2026-12-10

### Added

- Fashion week shows stream live, with replays, tickets and runway looks.
- Organisers run fashion weeks, castings, schedules and model bookings.
- Models keep portfolios, comp cards and booking calendars.
- Designers keep a client book with measurements, notes and orders.
- Photo-real Try On puts a look on the shopper's own photo.
- Photo-real body portrait and 3D body on Measure, matched to gender.
- Cross-border shipping with live carrier rates, tracking and insured parcels.
- Payment is held until delivery, then released to the seller.
- Shoppers review orders with photos once they arrive.
- Payouts to designers through Stripe Connect.
- Phone number sign-in with a text message code.
- Photos, videos and files in chat messages.
- Press accreditation and wholesale buyer accounts with quotes.
- French, Portuguese, Swahili and Arabic, with right-to-left layout.
- Landing page shows real fashion weeks in a wide scroll show.
- Datadog traces, contract logs and release versions on every API service.
- Datadog RUM, browser logs and sourcemaps on the web app and the mobile app.
- A public version route on every API service.

### Changed

- "Copy Measurements" shares measurements with any storefront.
- Grids and cards keep one 3:4 shape at every screen size.
- Loading skeletons match the content they load.
- Every input is boxed and every screen has one main action.
- Chat and caption text follows the direction of its own language.

## [1.0.1] - 2026-12-08

### Added

- Staff remove a reported chat message for everyone in the chat.
- Staff restrict, suspend or remove members named in chat and group reports.
- Child Safety report reason in the app and on the web.
- Child Safety reports sit at the top of the staff queue.
- Staff console shows held messages and ends live streams, hides events, pauses ads.
- Staff console hides a reported live stream chat comment.

### Fixed

- New web accounts can measure and enter measurements after signing in.

### Security

- Adults no longer find unconnected teen accounts in search, Explore or lists.
- The app asks each new account its age, not only each device.
- Unanswered accounts no longer find teen accounts in search or lists.
- Story look cards no longer show an unconnected teen's look.

## [1.0.0] - 2026-12-08

### Added

- iPhone and iPad sign in with Apple through the system sheet.
- Report and Block on profiles, posts, Reels, comments, stories, live and events.
- Blocked Accounts in Privacy settings lists blocked people with Unblock.
- A block takes the person's content off every screen at once.
- Each block tells the trust and safety team, never the blocked person.
- Reporters get a notification once staff decide on their report.
- Measurement photos pass a safety check before anything is stored.
- Capture names paused uploads, limits and a starting safety check.
- Uploads wait up to two minutes while the safety check starts.
- Teen accounts wait on Parent Approval until a parent approves by email.
- Parents approve, decline or later withdraw consent from an emailed link.
- Parent approval answers show in activity and on Parent Approval.
- App Store and Google Play icons and the Play feature graphic.
- Public Child Safety Standards page at `/child-safety`.
- Posts publish and ask for review through the API in store builds.
- A post sends its measurement snapshot only where the server accepts one.
- Web boost offers a currency choice when the advertiser has none.
- Store reviewers sign in with a review address and a fixed code.
- The store review account can design but never takes payouts.
- `GET /me` says whether the account takes payouts.
- Public Support and Delete Account pages, linked from sign-in and Settings.
- Try On reads each look's fabrics, colours and fit points from the API.
- Advertisers choose a priced currency when their country has none.
- Store release scripts for iPhone, iPad and Android, with a check that no secret is passed on a command line.
- Link cards use Apparule violet, the wordmark and a look photo.
- Landing page adds a fashion weeks calendar linking to event pages.
- Upload gate refuses non-fashion and unsafe photos and videos before storing them.
- Video check scores every 0.5 seconds and every cut to a new picture.
- Five refused uploads in an hour pause that account's uploads for an hour.
- Video uploads wait 105 seconds for the gate, then fail closed.
- Video sandbox runs under a narrow seccomp profile, never unconfined.
- Sandboxed ffmpeg cannot make namespaces or mount filesystems.
- Video check scores a cut that only looks like a safe frame at thumbnail size.
- Unreadable or oversized uploads are refused plainly, not told to retry later.
- Ask for Review sends an unsure photo to the staff moderation queue.
- Composer shows refused photos as Not accepted on web and mobile.
- Sign in with Apple on web and mobile.
- `GET /api/v1/auth/providers` reports which sign-in methods are configured; web hides Apple until it is.
- Sign in with an emailed one-time code on web and mobile.
- Proof of a person on the code request: Turnstile, Play Integrity, App Attest.
- Account deletion revokes the Apple token and keeps a 30-day grace period.
- Server-side Paystack reference verification on checkout return and scheduled
  recovery, with idempotent settlement and shared-account reconciliation.
- Google sign-in through the API with a PKCE handoff on web and mobile.
- `APP_RETURN_URLS` allowlist for the mobile app's sign-in return link.
- `POST /internal/jobs/<name>` on api/common, guarded by scheduler OIDC token.
- Rate limiter keys carry the `REDIS_KEY_PREFIX` product prefix.
- Staging estate documented: Cloud Run, Cloud Scheduler, managed Kafka and the staging secrets config.
- The backend of the ratified system design, on the shared CueLABS
  Kafka (#244):
  - `api/common` rebuilt as the Postgres CRUD owner: row-level security, the
    full HTTP contract of the web mock, create-then-upload capture with
    Ed25519 upload tickets and per-pose retakes, the transactional outbox,
    Paystack webhook intake, the double-entry ledger (a deferred trigger
    rejects unbalanced movements), and the sweeps (captures, orders,
    retention, reconcile).
  - `api/uploads`: the ticketed upload gateway (NestJS); strips EXIF and GPS
    and re-encodes every image before it touches storage.
  - `api/segmentation` (was `api/measure`): a Kafka worker running per-pose
    capture QC and measuring every A-10 template name with
    `mediapipe_2d_v2` (front widths × side depths from the segmentation
    mask, 93 % stature correction, two-view confidence).
  - `api/commerce`: every money decision (charge settlement, payouts,
    refunds, bank-account verification, reconciliation) and push/email
    delivery.
  - The Kafka contract in `api/common/contract` (JSON Schemas and examples
    for every event; the upload-ticket format).
- Compose and Helm run the four services with Postgres, Kafka (the three
  shared lanes), Redis, SeaweedFS and the Firebase auth emulator; CI jobs
  for every service, including the Postgres RLS integration suite (#244).
- The web runs against the real backend when TEST_MODE is off: Firebase
  Google sign-in, a server-side `/api/v1` proxy, create-then-upload capture
  with polling, ticketed composer uploads, Paystack checkout, asynchronous
  bank verification (#244).
- `docs/system-design.md` is ratified, with §16 implementation notes (#244).
- `release.yml`: on a `v*` tag, builds and pushes the four API images and
  points the Cloud Run services and sweep jobs at their digests in the
  protected `Sandbox` environment; `docs/deploy-runbook.md` walks an account
  owner through GCP, Kafka, Firebase, Paystack and GitHub (#244).

- Datadog service catalog entry for the Apparule system.
- Root README badge row — License (MIT) + `build-and-test` workflow
  status (shields.io; the workflow badge links to the actions page),
  matching the org repo shape (#172).
- Web co-located `test-mode-provider.test.ts` — unit coverage for the
  TEST_MODE provider's sign-in / sign-out / restore contract (shared test
  shape; corrupted-session and failed-`/me` paths read as signed out,
  never a throw) (#172).
- Machine-local iOS code signing for physical-device dev builds:
  `dev.xcconfig` optionally includes a gitignored `signing.local.xcconfig`
  carrying the developer's `DEVELOPMENT_TEAM` (#169).
- Mobile patrol E2E smoke journeys (mobile-implementation.md §8 gate 5 —
  the standing nightly regression net, deferred since the skeleton):
  - `integration_test/smoke_journeys_test.dart` — five journeys over the
    dev flavor's fake set, asserting user-visible outcomes only (screens
    reached, data shown): cold start signed-out → C1 → fake Google
    sign-in → C1b → the seeded home feed; ➕ → chooser → the five-step
    guide → front pose → side pose → height → processing → results →
    save → the vault shows the session; explore → post detail → the
    request stepper (snapshot · delivery · review) → submit → confetti →
    order detail reads Requested; a designer session → C14's seeded
    balances (₦82,500 available / ₦45,000 escrow) → a payout request
    moves the balance into a processing row; Settings → Account & data →
    Log out → C1.
  - `patrol_finders` (3.6.0, promoted to a direct dev dependency from
    the ratified patrol 4.7.1 pin) drives the SDK's own
    `integration_test` binding — plain `flutter test integration_test
--flavor dev` on a device, no native-automation runner.
  - `mobile-e2e` workflow — nightly + manual dispatch, never per-PR
    (§8's device-farm cost profile): Android API 34 x86_64 emulator
    (KVM-accelerated ubuntu runner) running the journey suite against
    the dev flavor (#168).
- Mobile C15 designer post composer (M-11 — the create chooser's second
  option goes live; canvas 551:2866 / 551:4152 / 552:2):
  - The composer screen at `/create/post`: centered "New post" bar,
    media grid (110px tiles with remove dots, dashed add-zone/add-tile),
    required caption (500 cap), the snapshot-attach toggle card
    (default ON — the published post carries the vault's latest
    measurement-snapshot ref, the fit-data differentiator) and the Post
    CTA's disabled/default/loading cells; the uploading state lays
    per-tile "Uploading…" strips and null-locks every input. The
    ratified v1 contract mirrors web B5's media picker (≤10,
    JPEG/PNG/WebP, ≤10 MB) + caption; style tags / base price /
    turnaround stay web-only.
  - `MediaPickerService` seam (the `CameraService` pattern):
    `image_picker` drives the platform photo picker on prod (pin
    FLAGGED — pending the standards-research ledger); dev/CI/tests ride
    the bundled §6 sample pool, so simulators complete the full publish
    journey without a photo library. Rejections voice the web B5 copy
    (type → size → count).
  - `PostRepository.createPost` + `Post.snapshotSessionId` (web store
    parity, trimmed to v1): the §6 viewer authors the post, the fake
    simulates the upload beat, and `homeFeed` now unions the viewer's
    own posts — publish lands the post at the top of the author's feed.
    The publish routes through `EngagementActions.createPost` inside
    `runAction` (CLASS 4: a failed publish toasts and keeps the draft)
    with its DECLARED create fan-out, feed + explore family +
    own-profile grid, pinned by the two-surface contract test.
  - The M-11 chooser now routes designers' "Post an outfit" to C15;
    non-designers keep C13 become-a-designer (#167).
- Mobile C6 two-pose capture wave (M-10/M-11 — the 2023 guide screens
  die here):
  - Canvas-first guide rebuild: ONE parameterized `GuidePage` module
    (Figma 526:33) rendering five token-bound CustomPaint illustration
    steps — intro (accent measure lines + height arrow), get ready
    (callout chips), phone setup (phone/sightline/light diagram), front
    pose (45° arm rays) and the NEW side pose (right-profile silhouette
    - turn arrow) — over the canvas-re-keyed ARB copy, including the new
      step-3 lighting bullet that teaches the `poor_lighting`/`blurry` QC
      checks up front. The legacy 2023 navy photo art
      (`guide1`/`guide3`/`guide4`/`guide5`/`step2`) is deleted; Skip
      renders on revisits only.
  - The M-10 two-pose capture flow: front "Pose 1 of 2" → side "Pose 2
    of 2" (centered over-media pose bar, M-9) → height step only when no
    height is on file → one-request submit (`image_front` +
    `image_side` + height) → processing → results. `CaptureOverlay`
    gains the Figma `pose` axis (539:2 right-profile silhouette, per-pose
    hints cleared below the pose bar); `QCHintChip` gains
    `not_side_profile` and pose-contextual `arms_position` copy (front
    "slightly away" / side "relaxed at your sides", centered regardless
    of code length). QC is per pose and first-failure-only: a retry
    re-enters the failing pose's camera only, never advances the pose
    counter, and a pose-2 failure keeps pose 1's accepted frame for the
    resubmit.
  - The honest fake, per pose: capture-qc.md's side-table deltas run in
    contract order (profile orientation at the frontality row, the
    inverted arms-relaxed rule at the arms row), the front table first;
    unknown/live side frames evaluate against side-passing defaults; the
    fake camera serves front + side sample frames (the side feed is the
    canvas's neutral dark frame) and the dev QC selector groups
    scenarios per pose so every side code is reproducible on demand. A
    per-session CSV export seam (`exportSessionCsv`, F2-9) joins the
    repository.
  - The ➕ unified create chooser (M-11 interim, canvas 548:2725): the
    centre tab opens a two-option sheet on the new `ChoiceCard` module —
    "Take measurements" (primary accent border; the guide-first-run
    logic survives behind it) and "Post an outfit" (designer-gated
    subtitle; routes to C13 become-a-designer for everyone until the
    C15 composer ships) (#164).

- `.cuelabs/project.yaml`: the CueLABS project manifest (standards
  catalog v2): declares surface truth, web and mobile flutter active; `api/common` + `api/measure` planned pending the backend go,
  so standards tooling audits declared state instead of inferring it (#178).

- A-10 tailor measurement vocabulary: manual entry speaks the field lists
  collected from a practicing Nigerian tailor, **women** (17 measures) and
  **men** (14; 7 shared), selected by the customer's new
  `measurement_template`. A one-time Women/Men chooser interposes on first
  manual entry and persists; Settings gains a "Measurement set" control.
  Web + mobile; canonical tables in flows/vault.md §2. Camera-pipeline
  names and historical sessions are untouched (open vocabulary; sessions
  immutable) (#184).

- A-10b, one vocabulary, every method: a camera scan now maps the
  customer's FULL tailor template (women 17 / men 14), TEST_MODE seeds
  and the mock pipeline speak only the A-10 vocabulary (mock-ahead of the
  backend recalibration), seeded history gives every field its sparkline,
  and capture is template-gated with the same one-time chooser as manual
  entry (web upload view + mobile capture launcher sheet) (#185).

- A-11, measurements ride the share sheet: the vault gains a Share
  action (latest values as readable text + the product link, the
  WhatsApp-to-tailor flow), and the post share becomes a two-option
  sheet ("share link" / "share link + my measurements") on web and
  mobile. Body data never rides a share by default (#187).

### Changed

- Child Safety page states parent approval, profile reports and unblocking.
- Store builds offer no boost or ad purchase; the web still sells them.
- Store builds show existing campaigns and results read only.
- Store build notifications and pushes name no ad amount or payment prompt.
- The app reads the signed-in account from the API, never a sample persona.
- Ads, Boost, Go Live and Everyone stories open only to adult designers.
- Ads and boosts reach the account’s own country, never an assumed one.
- Web prices and Discover bands use the API’s exchange rates.
- Location, venue and address forms preselect no country.
- A post without a price names no currency.
- Account deletion erases order addresses, measurements and payer details.
- Reports never delay a deletion; kept report previews last 30 days.
- Privacy and terms links open the Apparule pages.
- `support` is reserved and cannot be taken as a username.
- Reel creation and Reel comments use the real API in store builds.
- Your Body and the events avatar read the signed-in account from the API.
- Payout banks come from the API for the country on the profile.
- Prices show in the look's own currency, never an assumed one.
- Picture grids share one tile shape and a 2 px gap on web and app.
- Landing card pictures are equal height in every grid.
- Buttons stay still; cards holding controls fade in plainly.
- Each web element uses one text colour and one background.
- Footer legal line now credits Cuesoft Inc. as the maker of Apparule™.
- `NEXT_PUBLIC_TEST_MODE` is switched on with `true` instead of `1`.
- Docs describe provisioning without naming internal repositories.
- Release workflow deploys the API services on merge to main, not tags.
- Post images are served through signed URLs only.
- The system of record is Postgres again (S-3 reverses X-5's Firestore);
  architecture.md, deployment.md, api.md, data-model.md §3, setup.md,
  overview.md, the README, flows/vault.md's capture contract and
  engineering.md's test strategy are rewritten from the system design; the
  OpenAPI document gains the capture, upload, media and payout endpoints
  (#244).
- The landing page's self-host and developer sections name the new
  services (#244).

- Inches are the default measurement display unit on web (A-9, Nigerian
  tailors work in inches; storage, API payloads and the QC pipeline stay
  canonical cm): `formatCm` defaults to `"in"` ("16.7 in", one decimal +
  tnum kept), MeasurementCard and the MI-13 manual-entry toggle render
  with "in" active (cm stays one flip away), and the B4 upload flow's
  height field gains the MI-13 toggle, inches by default, entry converts
  to canonical cm so the payload stays `user_height_cm` (a prefilled 168
  survives unit flips and submits as exactly 168). The out-of-range
  advisory and the height helper speak the active unit, and the marketing
  accuracy claim reads "±0.8 in" (the canvas's inches display of the
  pipeline's canonical ±2 cm target). Seeds stay canonical cm (#173).
- Inches are the default measurement display unit on mobile (A-9,
  Nigerian tailors work in inches; storage, payloads and seeds stay
  canonical cm):
  `formatCm` and MeasurementCard default to `MeasureUnit.inch`, and the
  MI-13 unit state in the capture and manual-entry ViewModels boots on
  `inch`, the toggle renders "in" active first (cm stays one flip away),
  and C6 results, C7 vault, the order snapshot surfaces and the height
  tape-ruler all read in inches out of the box; committed values convert
  through canonical cm (`user_height_cm` payload unchanged). Canvas-truth
  copy rides along: the manual-entry explainer speaks inches, the
  out-of-range advisory ("Out of range — enter 4 to 79 in" for the 10–200
  cm sample band) and the height gate error ("Enter a height between
  39–91 in.") render their canonical-cm ranges in the active display
  unit, and the height-step explainer goes unit-neutral ("…pixels into
  real measurements…"). Screen goldens re-authored on linux/amd64 for
  every surface whose rendered strings changed (#174).
- Web toolchain on Node 24 end-to-end: the `build-and-test` web jobs move
  from Node 22 to 24 and a new `web/.nvmrc` pins 24 — the runtime major
  the web Dockerfile already ships, and the file dependabot's
  `@types/node` ignore-comment points at (#172).
- TEST_MODE auth provider converges on the shared shape:
  `test-mode-auth-provider.ts` → `test-mode-provider.ts` (shared name,
  storage const `SESSION_KEY`), and the `apparule.test-session`
  sessionStorage entry now holds the JSON user payload (the account
  snapshot at sign-in) instead of the `"1"` sentinel — one shape across
  the e2e tooling. Restore semantics are unchanged per the org
  gate canon (loading gate, `/signin` reverse redirect, failed restore →
  signed_out) and still re-resolve `/me`, so account-state changes are
  never served stale (#172).
- Web eslint carries the org restricted-import bans (`@mui/*`,
  `@emotion/*`, `dayjs`, `moment`) alongside the legacy quarantine, and
  `eslint-plugin-testing-library` (flat/react preset) now lints the
  co-located tests — `no-container`/`no-node-access` stay off (the
  component-reuse policy builds visual components bespoke from the token
  layer, so their tests assert non-semantic structure by design); the
  genuine findings it surfaced are fixed (`renderHook` results
  destructured, a redundant `act` around `fireEvent` dropped) (#172).
- `mobile-goldens.yml` uploads the regenerated goldens artifact via
  `actions/upload-artifact@v7` (shared action floor) (#172).
- api/common Dockerfile `HEALTHCHECK` `start-period` 5s → 10s (shared
  majority; api/measure keeps its model-load-sized 40s) (#172).
- `web/package.json` declares the `repository` field (org shape), and the
  Next.js dev indicator pins bottom-right (`devIndicators` — one
  position across all repositories) (#172).
- Docs currency pass — stale claims aligned to the shipped system:
  mobile-implementation.md (riverpod_lint as the native analyzer plugin
  with custom_lint retired upstream; the per-PR unsigned iOS-simulator
  build gate and the deferred coverage gate stated honestly; `intl`
  `^0.20.2` as the SDK-pinned range; the C6
  CAMERA/`NSCameraUsageDescription` declarations no longer "missing";
  dev-only seed scoping; `dev`/`prod` entrypoints; pending
  firebase_options annotations; C15 in the feed mapping; §11 trimmed to
  the salvage decisions that still shape the tree), web-implementation.md
  (the mock's two-photo `image_front`+`image_side` shape; upload-only
  vault e2e wording; `src/legacy/` as the standing guardrail, no tree
  present), setup.md's Node floor aligned to Node 24 (the web
  Dockerfile's runtime), and decisions.md M-6's body past-tensed under
  its REVERSED header (#171).
- Mobile core/ui enforces the null-handler prop-contract (CLASS 3: no
  handler ⇒ no control, web hides unwired affordances, mobile was
  rendering dead ones): `PostCard` hides the ⋯ overflow (spacer keeps
  the header anatomy), `PaymentBox` renders a CTA only when its handler
  exists (the paying spinner still renders, loading is state, not an
  affordance) and `UserRow` drops the trailing morph without its
  matching handler; per-component null-callback tests enforce it (#162).
- Mobile analyzer: `unawaited_futures` + `discarded_futures` at error
  severity (CLASS 4 — a dropped future is a dropped failure path;
  deliberate fire-and-forget sites declare `unawaited()`) (#162).
- Web manual entry carries no height: `input_height_cm` is `null` for
  `method: manual` (nullable by design; the fabricated 168 default is
  gone), out-of-range values prompt the flows/vault.md §2 "double-check"
  advisory (non-blocking), and the `waist_girth` advisory max aligns to
  the canonical 150 (#158).
- Web AppBar sub/over-media titles center on the FULL bar width (M-9):
  an absolute, full-width, center-aligned layer over the bar — never an
  in-flow element between the slots; root's left wordmark exempt.
  Propagates to order detail, the settings sub-screens, /p/{id}, the
  marketing phone mocks and the dev gallery (#158).
- Web B7 Account & data delete-all rides the full danger ladder:
  quiet-danger row rung → armed sheet with typed-DELETE gate, "Export
  everything first" escape hatch, and Cancel (filled destructive only
  on the armed surface) (#158).

- Docs ratify the 2026-07-22 product decisions (contracts only, builds
  follow in their own lanes). **M-10 two-photo capture (reverses
  M-6)**: the product mechanic is two photos, front + side (right
  profile), plus height; api.md `POST /measure` becomes `image_front`
  - `image_side` + `user_height_cm`, capture-qc.md defines per-pose QC
    (side pose: `not_side_profile` + arms-relaxed; first-failure-only per
    pose, pose-2 failures never discard pose 1), flows/vault.md §1 runs
    the two-capture sequence (QC retry never advances the pose), pages.md
    C6 and mobile-implementation.md §10 carry the two-pose flow with the
    5-step guide, and the `mediapipe_2d_v2` formula gains the two-view
    girth note ([Directive: measurement pipeline recalibration needed]).
    **M-8 canvas-first**: every shipped screen has a Figma frame —
    frameless is designed first or dropped. **M-9 centered header-bar
    titles**: true bar-width centering, chrome-scoped (design.md §8.2b
    AppBar spec; page-body titles stay left-aligned). **M-11 unified
    create semantics**: ➕/Create opens a two-option chooser on both
    platforms — "Take measurements" + "Post an outfit" (designer-gated;
    non-designers route to become-a-designer); the mobile composer (C15)
    is authorized design-first, and until it ships mobile's chooser
    offers capture + become-a-designer only. **M-12 web capture is
    upload-only**: web users upload the two photos (front + side files,
    same per-pose QC pipeline); the webcam capture flow is removed
    (rejected UX — desk-height lens, unreachable controls) and the vault
    entry hints "best experience: guided capture on the mobile app";
    mobile keeps the live guided camera; the composer create flow is
    upload/import on both platforms. **Auth posture**:
    TEST_MODE-parity fakes are the ratified state until phase 4; Firebase
    wiring stays documented but gated. **Bio scope**: designer-scoped —
    C9 edit-profile hides bio for non-designers. **Parity-audit items**:
    design.md Button `quiet-danger` + the danger-ladder row-rung rule and
    the entity-navigation rule; pages.md C1b marked mobile-only (web
    first-run = B1 empty state + freshness card); flows/auth.md §2
    platform-neutral session-restore decision; flows/vault.md §2 advisory
    ranges canonized (waist_girth settled at 150); data-model.md
    `input_height_cm` nullable for `method: manual` (the web 168
    fabrication ends); capture-qc.md §6 records the `height_suspect` hint
    as deferred (unimplemented on both clients) (#157).

- Mobile C14 empty-ledger CTA falls back to the module-canonical
  "Discover designers" → Explore (the C8-empty precedent): its previous
  "Create a post" target was the dropped `/create` placeholder; web
  B9's CTA targets the B5 composer, which mobile ships designed-first (#155).

- The iOS SwiftPM lockfile (`Runner.xcworkspace` `Package.resolved`) is
  committed for reproducible native resolution; the Xcode project-internal
  duplicate is gitignored (#154).

- Mobile C6 capture drops the explicit shutter button — the QA-convergence
  CONTESTED item ruled for canvas+docs (pages.md C6 "silhouette overlay +
  countdown"; the canvas capture frames 173:574/266:8419 carry no control
  layer). The viewfinder now arms the 3-2-1 automatically after a short
  searching beat (`kCaptureAlignDelay`; the fake camera's stand-in for a
  live alignment signal) and capture fires on countdown completion; Retake
  re-arms it. Kept: the over-media back chevron as the cancel affordance,
  the "Enter manually instead" escape, and the ring's per-tick live
  region, plus new screen-reader announcements when the countdown arms
  ("Hold still, capturing in 3") and the capture fires ("Photo
  captured"). The unused shutter label string is gone; camera/countdown
  goldens re-authored on the Linux gate platform (#152).
- Mobile flavors collapse to the org's two-environment model (product
  decision 2026-07-22): `dev` (fakes/TEST_MODE, applicationIdSuffix
  `.dev`) and `prod` (bare `io.cuesoft.apparule`; the staging
  secrets config name stays `stg`). `main_stg.dart` and the `stg`/`prd`
  Android flavors are gone; `main.dart` is the prod entrypoint, and a
  separate prd tier is added only when a production environment is
  ratified (#146).
- Mobile legacy quarantine, wave 2 (mobile-implementation.md §11): all of
  `lib/src/**`, the superseded `main.dart`, and the old l10n surface
  (`app_sq.arb` + committed generated localizations) moved
  structure-preserved to `mobile/flutter/lib/legacy/` — excluded from
  analysis, codegen, CI, and builds; `countdown.dart` salvaged live to
  `src/core/ui/` per the §11 KEEP register (C6's 3-2-1 countdown) (#143).
- Mobile pubspec adopts the ratified dependency set (Riverpod 3 + codegen,
  go_router + go_router_builder, dio, freezed/json_serializable, Firebase
  packages added but not initialized, flutter_secure_storage, mocktail/
  alchemist/patrol), replacing the legacy `provider`/`sms_autofill` pair;
  documented pin deviations where the ledger's set no longer co-resolves
  (riverpod_lint is a native analyzer plugin now — custom_lint retired
  upstream; build_runner ≤2.15.1; freezed 3.2.6-dev.1 as the analyzer-12
  compatibility build; intl ^0.20.2 per the SDK's own pin) (#143).
- Mobile CI lane steps up to the full mobile-implementation.md §8 static
  gate: live-tree format scope, a codegen-fresh check (build_runner + token
  generation must produce no diff), and `flutter analyze --fatal-infos`
  over very_good_analysis + riverpod_lint. The coverage gate joins with the
  feature waves, once there is non-placeholder logic to hold a floor
  against (#143).
- Mobile l10n re-keyed en-only (mobile-implementation.md §1): a minimal new
  `app_en.arb`; generated localizations now land in `lib/l10n/generated/`
  (gitignored, `nullable-getter: false`) instead of being committed (#143).
- Regenerated `mobile/flutter/android/` on the Flutter 3.44.7 template
  (mobile-implementation.md §11, decisions.md M-4): AGP 9.0.1 + Gradle 9.1
  wrapper + Kotlin 2.3.20 on Java/Kotlin 17, declarative `plugins {}`
  Kotlin-DSL settings, `namespace`/Kotlin package/manifest renamed off
  `com.example.apparule` to `io.cuesoft.apparule` (matching the
  applicationId), an environment-variable release-signing stub replacing the
  debug-key release config (debug fallback documented, no secrets), the
  minSdk 24 floor and both launcher mipmap sets carried forward, and the
  dead ARCore/Sceneform native dependencies dropped (#142).
- Replaced `mobile/flutter/.gitignore` (previously the Flutter framework
  repo's own template) with the app template plus the contract additions
  (`.fvm/`, `env/*.json`, generated l10n, golden `failures/`, Firebase
  config files); `.metadata` regenerated at the 3.44.7 revision (#142).
- Mobile legacy quarantine, wave 1 (web-legacy pattern, nothing deleted,
  phased out when replacements land): the pre-regeneration `android/` tree
  moved to `mobile/flutter/legacy/android-agp7/`, the unused web scaffold to
  `mobile/flutter/legacy/web-scaffold/` (platform de-registered from
  `.metadata`), and eight §11-listed assets to `mobile/flutter/assets/legacy/`
  (unbundled, outside the pubspec asset list); `legacy/` trees are excluded
  from analysis and the CI gates (#142).
- Reformatted the legacy Dart tree with `dart format` (whitespace-only) to
  seed the CI format gate (#142).
- External links converge on `rel="noreferrer"` (which implies `noopener`),
  the shared legal-link idiom, across anchors and `window.open` feature
  strings (#137).
- The skip-to-content link is now the canonical
  component: visually hidden via `sr-only` until keyboard focus reveals the
  pill; the first-Tab/Enter-to-`#main` contract is unchanged (#137).
- `/docs/api`'s Scalar reference now loads on user intent instead of shipping
  eagerly with the route, cutting settled pre-intent JS from ~1.38MB to
  ~223KB decoded (#131).
- Auth module rehomed from `controllers/auth/` to `src/auth/` for tree-shape
  parity with the sibling repos (#132).

- Home page LCP: the hero/demo image now loads with `priority` and sized WebP
  assets instead of blocking on an unoptimized full-size image (#127).
- Dead-code and env-plumbing cleanup: removed a dead hook, unused scaffold
  SVGs, and the dead `NEXT_PUBLIC_GOOGLE_CLIENT_ID` env plumbing; piped
  Playwright's `webServer` output so CI server deaths are diagnosable
  (#122, #123, #124).

- Mobile-responsive pass across every route, clean at the 390px and 768px
  breakpoints (scroll containers for wide elements, floating-layer viewport
  clamping, mobile panel and star-badge fixes).
- Cross-repo tooling parity with the other CueLABS™ repositories.

- Standard-form Helm chart (deploys api-common, api-measure, web; probes +
  recommended labels + runAsNonRoot) and cluster-agnostic terraform
  (kubeconfig-based); per-service README/.gitignore/.env.example added;
  api/measure requirements pinned to resolved versions (+ requirements-dev);
  applicationId io.cuesoft.apparule; CORS emits Vary: Origin (#52).
- README prerequisites aligned to the actual toolchain (Go 1.26, Node.js 24,
  Python 3.12); optional `envFrom` secret hook in the Helm deployment
  template (#54).
- Flutter iOS project migrated by current tooling: minimum deployment target
  iOS 13, UIScene lifecycle, Swift Package Manager integration (#54).
- iOS bundle identifier aligned with Android: `com.example.apparule` →
  `io.cuesoft.apparule` (`.RunnerTests` suffix included) (#55).

- Moved the Python measurement service from `api/common/measurement` to
  `api/measure`.
- Aligned `.gitignore`, `.editorconfig`, and `.dockerignore` to the shared
  standard (#45).
- Migrated `api/common` to `cmd/server` + `internal/` with singular
  purpose-based packages and `snake_case.go` files (#47).
- Standardized web naming (kebab-case folders + modules, PascalCase components)
  and Flutter to feature-first `lib/src` with `snake_case.dart` (#47).
- Aligned README + docs (overview, setup) to the shared CueLABS™ section
  structure; run commands use `make up` / `go run ./cmd/server` (#47).

- `SECURITY.md` and `CONTRIBUTING.md` synced to the v2 standards
  templates: the security policy gains the private-vulnerability-reporting
  flow with the dedicated `security@cuesoft.io` mailbox, and contributor
  setup routes through the README, `.env.example`, and `make help` (#178).

### Removed

- Firebase Auth on web and mobile; the API signs its own sessions.
- `POST /measure` and the synchronous common → measure call; the JWT
  session stub and `JWT_SECRET`; the web's `StubAuthProvider` and
  `NEXT_PUBLIC_BASE_URL` (#244).

- The mobile legacy quarantine (M-3 staged removal, both conditions met
  2026-07-22: every replacement shipped per the QA-convergence ledger +
  the explicit user removal go): `lib/legacy/` (password/phone/OTP auth
  screens, welcome screen, legacy themes/l10n/persistence/user model),
  `assets/legacy/` (8 superseded assets), `legacy/web-scaffold/`,
  `legacy/android-agp7/`, and their analysis/codegen/CI excludes
  (incl. `build.yaml`, which existed solely for the exclusion). The
  salvaged countdown widget and promoted guide art were already live
  outside the quarantine. Also dropped: the unreferenced
  Flutter-template `ic_launcher.png` mipmaps (the manifest binds
  `@mipmap/launcher_icon`) (#155).
- The mobile `/create` placeholder route + screen (canvas-first decision
  2026-07-22: frameless screens are designed first or dropped — no
  pages.md spec, no canvas frame). The ➕ tab keeps its five-slot canvas
  bar and remains the capture entry gesture over four shell branches;
  the designer composer arrives designed-first (#155).

- The iOS LaunchImage placeholder README and the dead ARCore/Sceneform
  native dependencies from the Android build (§11 ledger; the
  pre-regeneration build files are preserved under `legacy/android-agp7/`).
  The outer `mobile/android/` and `mobile/ios/` `.gitkeep` placeholders
  remain — reserved for possible future native (non-Flutter) apps (product
  decision 2026-07-22); the Flutter app's platform dirs live inside
  `mobile/flutter/` (#157).

- The legacy quarantine directory (`src/legacy/`), retired now that the
  system QA gate has passed.

- 4.9MB of unreferenced test images from git; dead Flutter files (empty
  profile screen, unimported app bar, no-op widget test); 5 unused pubspec
  dependencies; template web assets (#52).

- GitHub Actions CI workflow, the one-off `scripts/refactor-structure.sh`, stale
  `docs/devops` planning docs, and a generated pose-detector artifact.

### Fixed

- The app hides Reels, live, uploads and ads the server does not run.
- The splash waits for the server's answer, then offers Try Again.
- Create menus wait while reading, never claiming a part is off.
- Ads Manager and Boost say ads are off only once the server says.
- Event pages say no Live where the server runs no live.
- Camera, microphone and photo prompts name only what the app offers.
- The story camera asks for the microphone only where videos are on.
- Your own Reels show no Follow and no empty options menu.
- Story and Reel cameras drop Flash, Timer, Effects and Flip, which did nothing.
- Try Again on your own story reads it again after a failed load.
- Following or blocking someone refreshes the story tray from the server.
- Story posting, Reel posting and the ad form fill the iPad screen.
- An ad photo that did not upload says why, not "pick another".
- Web Campaign Review result titles use Title Case like the app.
- Ad refund notices in USD, GBP or EUR now reach push and email.
- Landing hero fills the first screen with the nav floating over it.
- Landing nav keeps its links and Get the App on screen at large text.
- Deleting a designer who bought a boost now finishes.
- Sign-in refuses a return path that leads to another site.
- Messages switch in Settings silences direct, group and request messages.
- A profile address opens that profile on the web.
- Scheduled jobs answer inside the scheduler's 60 s deadline.
- Rate limits count each visitor by their own address.
- Kafka clients redial quietly while the network comes up.
- Deploys pull service images from Artifact Registry by digest.
- Late settle answers are logged as dispatched and confirmed by a later pass.
- Commerce and segmentation connect to Kafka as soon as the network is up.
- Commerce and segmentation Kafka connects take a bounded share of NAT ports.
- Settle passes always keep time to confirm and report unhandled rows.
- Uploads logs a failed ID token fetch as a failed settle.
- Published outbox rows from before the upgrade count as settled.
- Release deploys also retry while the region is out of CPU quota.
- Retention sweep reports attempted, deleted, absent, failed and oldest outstanding deletions.
- Partial retention sweeps fail with HTTP 500 instead of reporting success.
- Uploads sent at once can no longer outrun the refusal pause.
- `PrivacySettingsView` shows a retry-able error instead of looking like an
  empty consent history when it fails to load, and `AccountDataView` shows a
  loading skeleton (previously a matching error state) while account data is
  fetching, so export/delete don't render with a stale or unknown
  `deletion_state` (#455).
- Deploys retry image pull errors for 45 minutes instead of 20.
- Outbox, wakes and consumer work finish inside requests, not after responses.
- Release deploys retry while Cloud Run cannot pull a fresh image.
- Mobile manual-entry advisory reverts to the soft double-check phrasing,
  `manualEntryDoubleCheck` reads "Double-check this one, outside the
  usual {min}–{max} {unit}.", matching web's `manualAdvisory` verbatim.
  #174 had followed a stale Figma cell into "Out of range, enter {min}
  to {max} {unit}", which reads as a hard gate; flows/vault.md §2's
  semantics are advisory (values outside the usual band still save), and
  the canvas cell has been fixed to match. The C6 height 100–230 hard
  gate (`captureHeightError`) keeps its own phrasing. The
  ManualMeasureRow error-state golden re-rendered on Linux (#176).
- Residual doc drift flagged by the #171 currency lane: decisions.md M-5
  reads `dev`/`prod` entrypoints (there is no `stg` entrypoint);
  web-implementation.md states that no `src/legacy/` tree exists (the
  eslint + `check-boundaries` guardrail stays armed) instead of
  "currently empty"; mobile-implementation.md's §6 seed table paths read
  `assets/seed/dev/` — the only seed directory pubspec declares (#172).
- Mobile feed/social/profile interaction defects (the audit's Lane A —
  C2/C3/C4/C9/C10/C11/C12 over the Wave-0 infrastructure):
  - Engagement converges on the `EngagementActions` façade: C2/C4
    like/save and the C11 composer all mutate through it inside
    `runAction`, so a comment posted over the feed echoes into "View
    all N comments" everywhere (D33), a failed toggle toasts at the old
    truth, and the composer clears only after a successful post — a
    failed send keeps the user's text (D34). The interim per-ViewModel
    invalidations from the live-QA wave are gone (D01 convergence), and
    every engagement body switch is value-preserving: a refresh or
    fan-out rebuild never drops rendered content to a skeleton (D28's
    CLASS 2 rule, applied to C2/C4/C11/C9/C12).
  - Follow morphs are optimistic everywhere they render: C3's designer
    rows converge on `FollowGraphController` (its fan-out re-derives
    the mounted home feed — D02), and C9 public headers, C12 rows and
    C10 follow rows read the controller's overlay
    (`overlay[username] ?? serverValue`) through `MorphSwap`, so the
    150ms morph lands the frame of the tap with rollback + toast on
    failure (D18/D19/D58/D55); `UserRow` labels come off the l10n
    catalog (D69). Pending-future morph tests pin C9 and C12.
  - The PostCard ⋯ overflow is live on C2 and C4: a post-options sheet
    with Copy link and the SOC-009 report flow (reason born unpicked,
    destructive CTA disarmed until one is chosen — CLASS 5) over the
    new `reportPost` repository seam (D23).
  - MI-5/MI-6 on the feed surfaces: C2 and C3 pull-to-refresh through
    `GradientRefreshSpinner` (72px threshold, haptic on trigger —
    MI-registry rows un-skipped, D28/D25); the C2 column is a builder
    with per-post identity keys (D61), a 4-post page window with
    prefetch at 3 cards from the end and ×2 fetch skeletons across the
    (stubbed-until-API) page seam, and the caught-up divider gated on
    the 48h freshness boundary instead of unconditional (D32).
  - MI-9 share is the native platform sheet via `share_plus` (^13.2.1,
    new dependency), degrading to the clipboard-copy idiom where no
    sheet exists (D30); the PostCard carousel rides `EdgeResistPhysics`
    so Android ends resist instead of glowing (D59).
  - C11: Reply is a real affordance — it prefills the composer with the
    author handle, arms the parent, and posted replies thread indented
    under their parent (`PostComment.parentId`, D27); the comment heart
    is the DS Lucide fill idiom shared with ActionRow (D60); the
    grabber drags the sheet to dismiss and C4 opens it on swipe-up
    (D37); heart/Close semantics own their nodes instead of merging
    into neighbours.
  - C3: long-press peeks a grid tile (scale 0.97 + dim + light haptic,
    D24); the search field grows the persisted recent-searches dropdown
    on focus (cap 5, key-value store) and an in-field clear (D36).
  - C9: edit-profile Save disarms on a blank display name and the
    ViewModel guards the API, with failures toasting instead of
    vanishing (D54); the own-profile freshness ring long-presses into
    the "Measured N days ago — retake?" tooltip so the MI-11 ladder is
    never color-only (D68).
  - Cross-fake designer-identity seam recorded: both the post and
    earnings fakes parse `designers.json`, and `enableDesigner`'s
    session-scoped divergence is documented at both sites (dissolves
    server-side with the `*Remote` wave).
  - Golden harness provides the app l10n scope (pixel-neutral); the six
    screen goldens that legitimately changed (the ⋯ overflow now
    renders on C2/C4, the C11 reply affordance) were regenerated on
    Linux per the authoring rule (#165).

- Mobile orders/commerce interaction defects (the audit's Lane B —
  C5/C8 plus the D03/D20/D22 earnings & shell items):
  - C8 danger ladder (CLASS 5): the dispute and decline sheets are born
    DISARMED — the reason starts unpicked behind a placeholder and the
    destructive confirm arms only on a deliberate pick (D11/D12; the
    three defect-encoding unit tests rewritten as arming tests);
    confirm-delivery and withdraw/reject pass ARMED confirm sheets
    before anything irreversible moves, with the quoted state finally
    labelled "Reject quote" (D08/D09); mark-shipped gets the ship sheet
    so optional tracking is enterable (D10); the decline note the sheet
    always collected now rides `decline(id, reason, note:)` instead of
    being silently discarded (D04).
  - C8 detail: the quoted-state designer can finally requote, the
    payment box's "Edit quote" opens the quote sheet prefilled and
    `quote()` replaces the amount without a transition (D06); MI-15's
    `paying` state is driven from an in-flight ViewModel flag with a
    double-tap guard (no more unhandled paid→paid StateError) and the
    escrow explainer expands only on the in-session just-paid moment
    (D07/D64); every lifecycle action runs through `runAction`, so
    races/double-taps toast instead of failing silently (D39); the
    MI-14 timeline adopts `TimelineConnector`, declined/disputed/
    refunded/cancelled events wear the terminal-error rung, never a
    green ✓ (D41, MI-registry row un-skipped; the primitive's connector
    draw re-painted, a fractional sizer at factor 0 reported an
    infinite intrinsic height and crashed IntrinsicHeight rows); the
    released/dispute-frozen quiet CTAs are wired (payout → C14, dispute
    CTAs scroll to the new dispute section) (D42); "Declined: {reason}"
    (+ note) and the open dispute's reason/detail render to the
    counterparty (D43).
  - C8 thread: the scripted counterparty reply hides behind a 1600ms
    `TypingBubble` hold-back instead of popping in the send's own frame
    (D13, MI-17 registry row un-skipped), and sends are optimistic with
    sending/failed states and tap-to-retry — a failed send keeps the
    text on stage (D40).
  - C5 stepper: step-2 Continue gates on the six-field
    REQUIRED_DELIVERY set and the delivery form gains the recipient-name
    field, deleting the hardcoded persona fallback (D14/D15); submit
    failures surface as an error banner with the flows/request.md §1
    taxonomy — duplicate_request offers "View orders" (D38, new
    `OrderException`); soft warn banners for budget-below-base-price and
    need-by-inside-turnaround (D44); MI-20 medium haptics on submit and
    pay success (D46); step bodies slide through `StepSlide` (D62,
    registry row un-skipped); the newest vault session starts
    preselected (D63); review gains the expandable frozen-snapshot
    values section (D65).
  - C13/C14/shell: the Paystack resolve state machine supersedes instead
    of wedging, edits during an in-flight resolve start a fresh resolve
    and stale completions are dropped, so `resolving` always terminates
    (D03, Completer-driven state-machine tests); designer-onboarding
    create runs through `runAction` with the CTA disabled while either
    identity field is empty (D20); the MI-16 Orders-tab badge clears on
    TAB VISIT via the new `markOrderKindsRead` repository seam +
    `OrdersBadgeSync` shell effect, social unreads survive for C10
    (D22) (#166).

- Mobile capture/vault interaction defects (the audit's Lane C
  capture-vault cluster): the empty-vault CTA now opens the
  capture-options sheet so manual entry is reachable from an empty vault
  (D17); the vault load error renders recovery copy + Retry instead of
  raw error text (D47); per-session delete routes through `VaultActions`
  - `runAction` with a "Session deleted" toast and rollback-on-failure
    (D48/D16 — capture and manual-entry saves now ride the same façade, so
    the C9 freshness ring re-derives after every vault mutation); history
    rows gain the CSV export action with a toast (D50); the MI-13 unit
    toggle actually flips through the shared `FlipUnitToggle` (D49,
    MI-registry row un-skipped); the tape slider is assistive-technology
    operable via increase/decrease steps (D51); manual-entry rows preview
    the metric's vault history as a sparkline that animates on value
    change (D66); the C1b measurement exit `go()`es home before pushing
    capture so backing out never lands on the dismissed interstitial
    (D72); `CaptureOptionCard`'s axis renamed `photo-upload` with the
    two-photo subtitle (M-12), and the C1b/processing/height copy swept to
    the two-photo canon (#164).

- Mobile Wave 0 interaction infrastructure (the interaction-audit CLASS
  locks — everything the fix lanes build on):
  - The MI primitive set in core/ui, each matching its design.md §4 spec
    (durations/easings from tokens, §4 exact values where the spec names
    one, reduced-motion fallbacks per §5): `MorphSwap` (MI-7 150ms),
    `FlipUnitToggle` (MI-13 200ms rotateX), `SpringBadge` (MI-16 springy
    pop, wired into the tab bar, replacing the static badge),
    `EdgeResistPhysics` (MI-4), `GradientRefreshSpinner` (MI-5, 72px
    threshold + haptic on trigger), `TypingBubble` (MI-17),
    `TimelineConnector` (MI-14 400ms draw + current pulse +
    terminal-error rung), animated `ConfettiBurst` (MI-10 ≤800ms behind
    a golden-freeze flag, the C5 success view animates to the canvas
    scatter), and `StepSlide` (MI-10 24px). Widget tests per primitive,
    goldens for the visual ones, and an MI-registry conformance harness:
    wired screens must instantiate the named primitive; lane-owned rows
    register skipped as the visible wiring ledger.
  - `AppHaptics` (MI-20 vocabulary: light/medium/error) replacing every
    direct `HapticFeedback` call, and `runAction()` — the shared
    mutation-failure seam (await → catch, `Error`s included → rollback →
    toast; input clears only on success) with l10n failure copy.
  - Mutation façades with DECLARED invalidation fan-outs, each pinned by
    a two-surface contract test (one container, keep-alive listeners on
    every declared derivation — the always-mounted-shell shape):
    `EngagementActions` (like/save/comment ⇒ homeFeed + postDetail(id) +
    profile), `FollowGraphController` rewritten optimistic-by-
    construction (synchronous follow-overlay flip, reconcile, rollback +
    rethrow; homeFeed joins the fan-out) and `VaultActions` (save/delete
    ⇒ vault + profile freshness ring). Plus the pending-future morph
    test helper (`expectMorphsWhilePending`/`expectNoSkeletons`) with a
    live demonstration over a never-resolving repository gate.
  - `failNext` throw-once seams on all six `*Fake` repositories, and
    persisted fake engagement: the viewer's like/save sets and follow
    list write through the key-value store and survive a relaunch
    (di.dart binds the real service; test helpers stay hermetic).
  - `parseAmount`/`parseAmountMinor` — one money parser (strip
    `[^0-9.]`), adopted in the C5 budget field and the C8 quote sheet,
    where the sheet's own "45,000" hint format used to permanently
    disable the CTA.
  - `notificationRoute()` — one exhaustive `NotificationKind → route`
    switch wired through C10's row tap (payout ⇒ Earnings, never
    OrderDetail), locked by an exhaustive per-kind route test (#162).
- Web B4 two-photo upload capture (M-10 + M-12): the vault measurement
  flow is the two-file upload per the dashboard canvas frame — labeled
  Front/Side dropzones with per-pose states (empty / uploaded thumbnail
  - Replace / QC-error + hint chip), a Height (cm) row (100–230,
    prefilled from the latest capture session — never a fabricated
    default), and the "Get measurements" CTA into the processing
    constellation and results stagger. QC is per pose: the 422 names the
    failing pose, only that pose's file re-picks (an accepted pose is
    never discarded), `QCHintChip` gains the `not_side_profile` code and
    the side-pose arms copy, and the mock reports the FIRST failure by
    the capture-qc.md table order (pre-checks before pose rows). The
    options sheet and upload view carry the "Best experience: guided
    capture on the Apparule app" hint; `openapi.yaml` POST /me/sessions
    takes multipart `image_front` + `image_side` + `input_height_cm` (#158).
- Web Create chooser (M-11 unified create semantics): the rail's Create
  pillar opens the two-option chooser — "Take measurements" (primary,
  accent border → B4 capture options via `/dashboard/vault?capture=1`)
  and "Post an outfit" (→ B5; designers see "Share a look with its fit
  data", non-designers "Become a designer to post"). NavRail items gain
  an `onSelect` action form (button + `aria-haspopup`); decorative
  marketing rails stay inert (#158).
- Web `Button` kind `quiet-danger` — the danger-ladder row rung (quiet
  chrome + error-token label, Figma 501:2), with gallery + test
  coverage (#158).

- Web profile counts derive from the follow graph (live bug): completing become-a-designer onboarding zeroed the profile
  header's follower/following counts — `enableDesigner` created the
  DESIGNER_PROFILE with stored zero counts and the B6 header switched
  to reading them, while the graph-backed followers/following sheets
  kept the real lists. The mock store now derives
  `followers_count`/`following_count`/`posts_count` from the follow
  graph and post list at every read through the same helpers that back
  the sheets (header-vs-sheet disagreement is structurally impossible;
  the stored-tick era's missing `posts_count` decrement on post delete
  is fixed by the same move). Locked by store unit tests
  (create-designer-profile preserves counts; follow/unfollow moves both
  sides; posts_count through create+delete — parity with mobile's
  unit-gated invariant) and an e2e assertion that onboarding preserves
  the pre-onboarding counts; documented as the pages.md B6
  derived-counts rule (#163).
- Web author links (entity-navigation rule; the web sibling of the
  user-found mobile PostCard bug): PostCard header avatar+username and
  the caption's leading username link to the designer profile
  (prop-gated — marketing mocks stay inert), PostDetailView's header
  link wraps the avatar (no dead zone), and CommentRow's avatar +
  username link to the author profile (#158).
- Web session-restore hardening (flows/auth.md §2): `SignInGate`
  replaces a signed-in visitor to /dashboard (a signed-in user never
  sees /signin), the restore effect catches provider rejections as
  signed-out (no stranded spinner), and the provider contract
  (resolve null, never reject) is documented on
  `AuthProviderAdapter.restore()`. e2e adds the cold-start pair (#158).
- Webcam capture flow REMOVED from web (M-12, rejected UX:
  desk-height lens, unreachable controls): `WebcamCaptureSheet`, its
  idle tips and the webcam-upload option mode are deleted;
  `CaptureOptionCard` renames the axis to `photo-upload` ("Upload
  photos · Two photos, we measure automatically"; mobile thumbs keep
  the C7 camera title). Mobile keeps the live guided camera (#158).

- Mobile real boot flow over fakes (product decision 2026-07-22, web
  TEST_MODE parity): cold start → native splash → session-restore gate →
  C1 when no session / straight into the tab shell when one persisted;
  sign-out (B7 Account & data) purges it back to C1.
  `AuthRepositoryFake` persists a labeled session marker through the
  same secure-storage seam the Firebase implementation uses for tokens
  at rest; `main_dev` no longer seeds a signed-in session — a first-ever
  dev launch lands on C1 and the instant fake "Continue with Google"
  survives relaunches. The restore runs behind a branded in-app
  `BootScreen` (gradient wordmark on the token `bg`; quiet spinner only
  past ~300ms) so the router mounts with a settled session — never a C1
  flash. Boot-flow suite + boot-frame goldens + notched coverage (#155).
- Mobile brand splash + launcher icons from the design.md §2 token
  construction (white Inter-Bold "A" on the accent gradient, the web
  favicon adjudication): `tool/gen_brand_assets.mjs` (web
  `generate-brand-assets.mjs` sibling; bundled Inter, sha256 provenance)
  renders the committed `assets/brand/` sources;
  `flutter_native_splash` (first configuration) centers the tile on the
  token `bg` light/dark incl. the Android 12+ splash API
  (gradient-disc icon), and `flutter_launcher_icons` ships the adaptive
  Android icon (gradient background + white-A foreground + Android 13
  monochrome), the rounded tile for pre-26 launchers, and the
  full-bleed iOS set, replacing the 2023-era launcher icons. Both
  flavors share the mark; display names distinguish installs (#155).

- Mobile iOS flavor pass (M-7 completes on iOS): `dev`/`prod` shared
  schemes over `Debug/Release/Profile-{dev,prod}` build configurations
  per Flutter's flavor convention, each layering a flavor xcconfig
  (`ios/Flutter/{dev,prod}.xcconfig`) over its mode base — iOS has no
  `applicationIdSuffix` mechanism, so `PRODUCT_BUNDLE_IDENTIFIER` is
  spelled per flavor (`io.cuesoft.apparule.dev` on dev, bare on prod),
  alongside the per-flavor display name (Apparule Dev / Apparule).
  `flutter build ios --simulator --debug --flavor dev -t
lib/main_dev.dart` now bundles the dev-scoped `assets/seed/` entries
  (verified in the built `.app`) — the flavorless raw-`xcodebuild` path
  shipped fakes with EMPTY seed. iOS deployment target 13.0 → 15.0
  (Firebase iOS SDK 12 requires iOS 15; docs §2 + M-1 amended); the
  generated `FlutterGeneratedPluginSwiftPackage` inherits the floor from
  the project on every `flutter build ios`
  (`SwiftPackageManager.updateMinimumDeployment`), so no generated file
  is hand-patched. CI grows a `mobile-ios` lane (macos runner, unsigned
  dev-flavor simulator build + a bundled-seed assertion) so iOS breakage
  surfaces at PR time (#153).
- Mobile display-cutout regression harness: `test/helpers/notched.dart`
  reshapes the test view like the live devices and
  `expectContentClearOfTopInsets` asserts under BOTH platform inset
  profiles, the iPhone 17 Pro notch (59px, 34px home indicator) and an
  Android punch-hole status bar (39px), failing any suite whose
  text/icons/tappables render inside the top inset. Wired into all 24
  screen widget-test suites (the C6 suite asserts the sub-bar height
  step AND the immersive viewfinder). One notched golden per shell
  chrome kind (root bar · sub bar · immersive over-media) pins the
  inset rendering instead of duplicating every screen golden (#153).

- Mobile QA convergence (screens phase 3 closer — the Figma↔code audit
  loop applied to the complete C-series app; canvas file
  `34GbYXm8TpxMMUaAGGuwMM` Mobile page vs main, parity-first). Code-side
  findings fixed: **C1b** (canvas 266:2, pages.md C1b) ships — the
  post-signup "Welcome, {name} 👋" interstitial at
  `/onboarding/first-action` with the two choice cards (→ C6 capture
  entry, → C3 explore) and "Skip for now"; the router's auth redirect
  hands a FIRST sign-in off to it behind a persisted `first_action_seen`
  flag (any exit flips it; returning sign-ins go straight home). **C1**
  drops the logo mark above the wordmark (the canvas frame opens on the
  gradient wordmark alone) and both auth screens gain screen-level
  goldens. **C6** converges on the canvas capture chrome: the
  camera/countdown/QC-fail steps go FULL-BLEED (true-black ground,
  transparent over-media AppBar, shutter + on-media manual link overlaid,
  `CaptureOverlay` gains an additive `expand` axis), processing
  becomes the immersive canvas 266:8446 surface ("Measuring…" +
  "Mapping 33 landmarks from your photo, about 15 seconds." on black,
  module status hidden via an additive `showStatus`), the results screen
  gains the canvas APP-005 footer ("Measurements stay private, shared
  only when you commission a designer"), and manual entry takes the
  canvas 267:2 copy ("Enter measurements manually" / "Use a tape
  measure and enter values in cm…") plus the "Use the camera instead"
  escape hatch. **C7** restructures to the canvas/B4 vault (173:698):
  MI-11 freshness-ring header ("Measured 12 days ago" · "Up to date · N
  measurements") with Retake opening the capture-options sheet, one
  MeasurementCard per METRIC (latest value, cross-session sparkline,
  "Updated 12d ago") whose tap opens the history sheet (session rows +
  per-session delete — `MeasurementRepository.deleteSession` joins the
  contract), the inline consent/retention note with the B4 rights links
  (→ Account & data), the EmptyState-only empty frame (212:5925) and
  the MI-19 skeleton loading frame (212:5983, replacing the spinner).
  **C10** follow rows complete the NotificationRow contract: an MI-7
  Follow/Following trailing morph (one graph mutation path via
  `FollowGraphController`, re-deriving C12/C9/C3) and the row links to
  the follower's C9 profile. **C8** dispute sheet gains the canvas
  "Tell us more" placeholder. Canvas-side divergences (stray sub-AppBar
  ⋯ placeholders, back chevrons on root tabs, the missing C9 bell, the
  C14 explainer, demo measurement content off the ratified §6 seed
  story, no shutter on the C6 frames) are recorded as canvas ops in the
  audit ledger, not code changes. 8 net-new tests (355 total); goldens re-authored on
  the Linux container for every touched screen (#151).

- Mobile profile + earnings wave (screens phase 3, the FINAL C-series
  wave — the dev flavor is now a complete C-series app over fakes;
  mobile-implementation.md §5/§6; pages.md C9, C12–C14 + B7 mobile).
  Screens: C9 own profile (the MI-11 vault-freshness ring header as THE
  C7 entry, social counts off the same follow graph the feed derives
  from, edit-profile + vault quiet pair, grid/saved icon tabs over the
  liked/saved projections, a designer side shows its published grid;
  the bell is C10's profile-tab entry, the gear opens B7), C9 designer
  public profile (B6 header, MI-7 Follow morph with the unfollow
  confirm sheet, quiet Request CTA → C5 over the newest post, published
  grid only, saved stays viewer-private) and the regular-account
  private-vault variant, C9 edit profile (display name · bio · X-10
  location), C12 followers/following (count-titled tabs over UserRows;
  every morph routes through one graph controller so C12/C9/C3
  re-derive together), B7 settings root (Google-identity block, creator
  rows off the KYC status, tri-state Appearance persisting through
  PersistenceService into MaterialApp.themeMode, canonical legal
  links) with the three canvas sub-screens, Notifications (seven
  per-event toggles, MI-18 optimistic + rollback), Privacy & consent
  (AI-processing + nearby toggles, the 30-day retention notice, the
  consent ledger), Account & data (export-everything-FIRST, Log out,
  and the quiet-danger delete ladder: the row arms a typed-confirm
  sheet where only DELETE enables the filled-destructive confirm and
  "Export everything first" is the escape hatch; deletion-pending
  disarms the row under a persistent banner), C13 designer
  onboarding (intro/create form → payout banking form with the
  scripted Paystack states: resolving → resolved-name confirm →
  save, or failed with retry + support link; `00…` numbers fail
  deterministically and `9999999999` attaches-then-lapses, raising
  the persistent KYC banner on the designer C8 book and C14), and
  C14 earnings & payouts (EarningsSummary over the ratified ₦82,500
  available / ₦45,000 escrow canvas story, the payout-account status
  line, the tabular-figure TransactionRow ledger, non-designer/empty
  states, and a ⋯ payout request whose confirm MOVES the balance
  into a processing row, fakes mutate honestly). Data: me.json grows
  the web-Account fields, accounts.json carries the community cast +
  the web `seedFollows` graph verbatim (counts mirror the graph — the
  web P1 realism invariant, now unit-gated on mobile), earnings.json
  the C14 canvas ledger; PostRepository gains the profile/social-list
  surface, ProfileRepository becomes the account domain (me/updates/
  prefs/export/deletion), EarningsRepository the designer-monetization
  domain. Four new golden-tested `core/ui` modules (AppTabs, UserRow,
  TransactionRow, AppSwitch) and typed routes `/profile/edit`,
  `/profile/{username}` (+ C12 children), `/settings` (+3 subs),
  `/designer/onboarding` (+ `/payout` sibling) (#150).

- Mobile feed + orders wave (screens phase 3, mobile-implementation.md
  §5/§6; pages.md C2–C5, C8, C10, C11; order-lifecycle.md): the
  dev-flavor app now carries the full social + commerce journey over
  fakes. The §6 seed narrative extends with the web mock's story
  VERBATIM (`assets/seed/dev/{me,designers,posts,orders,
notifications}.json`, same personas `kiki.adeyemi`/`amara.designs`/
  `tunde.o`/`maisonbisi`/`eniola.stitches`, same 11 posts + 33 comments
  with count==list invariants, the same ten-lifecycle-state order book
  `#APR-1005…#APR-1058` incl. the frozen child-size snapshot on
  #APR-1058 and the PR #102 event/thread cadence, the same notification
  set part-unread) plus the CC-licensed demo photography pool
  (byte-identical to `web/public/demo`, attributions carried,
  dev-flavor-scoped), a person QA-ing web and mobile sees ONE story.
  Screens: C2 home feed (story rail with MI-8 seen-state, PostCard
  column, MI-1/2/3 like/save as REAL fake-state mutations, MI-5
  pull-to-refresh, MI-6 caught-up divider, MI-9 permalink share, loading
  skeletons/empty/error states), C3 explore (search + 3-col grid, tag
  chips, near-me proximity RE-RANKING city>state>country, never a hard
  gate, B2-parity sectioned search results with the MI-7 follow morph
  mutating the graph, per-section empties), C4 post detail (carousel
  anatomy, comments entry, pinned Request CTA → C5), C11 full-height
  comments sheet over the dimmed post (CommentRow hearts, MI-18
  composer keeping count==list), C10 notifications (day-grouped, unread
  tint+dot for the visit with read-state persisting to the repository,
  swipe-to-clear, order/post deep links, MI-16 Orders-tab badge wired
  end-to-end, opening the sheet clears it), C5 request stepper (vault
  snapshot picker off the C6/C7 sessions with the freshness ladder +
  stale warning, notes/budget/need-by, §6.3 delivery pre-fill from the
  most recent order, review, submit freezing the snapshot per
  order-lifecycle.md §1, confetti success → view order), and C8 orders
  (list with all ten state chips + contextual actions, B3 role tabs
  only when a designer side exists; detail with MI-14 event timeline,
  MI-15 PaymentBox mapping incl. escrow-held/released/refunded/
  dispute-frozen, the immutable snapshot card, MI-17 thread with the
  scripted counterparty reply, and the danger ladder: quiet-danger
  Withdraw/Decline rows arming filled-destructive dispute/decline
  sheets per the canvas). Repositories: `PostRepository`,
  `OrderRepository`, `NotificationRepository` grow their full abstract
  interfaces with seed-backed fakes applying the web store's SEMANTICS —
  engagement toggles move counts, comment counts mirror lists, the
  follow graph re-derives feed/rail, and every order mutation passes
  the order-lifecycle.md §1 transition table + §2 permissions matrix
  (illegal moves throw, never no-op); the order fake's `viewer` seam
  walks the designer surfaces (quote/decline) over the same seed.
  Typed routes `/post/{id}`, `/post/{id}/comments`, `/request/{postId}`,
  `/orders/{id}`, `/notifications` join the §5 map (post permalinks and
  order pushes deep-link in). A `clockProvider` pins screen-side
  relative-time/freshness reads for byte-stable goldens. 95 new tests
  (repository semantics incl. the transition table edge-for-edge,
  role-gated actions, snapshot freeze, scripted thread reply; widget
  states per screen at the 390px canvas width; router deep links) plus
  16 Linux-authored screen goldens (both themes). No new dependencies (#149).
- Mobile C6 capture wave (screens phase 3 opener, mobile-implementation.md
  §10; pages.md C6/C7; capture-qc.md): the dev-flavor app completes the
  core product journey, one frontal photo + height → measurements → the
  vault, entirely over fakes. The instructional guide is rebuilt
  single-pose from the §11 salvage (kept artwork `guide1/step2/guide3/
guide4`, tightened legacy copy; the five copy-pasted `Page1..Page5`
  classes collapse into ONE parameterized page widget; the fifth
  side-pose page stays retired — one frontal photo is the canon),
  skippable only after a first completion (persisted flag), and the ➕
  tab becomes the capture entry gesture (guide on first run, camera
  after; the designer/composer branch joins with the composer wave). The
  capture screen runs height (collected once per session, 100–230 cm
  hard gate with the cm/in display toggle) → viewfinder (Capture Kit
  `CaptureOverlay` silhouette + 3-2-1 `CountdownRing` + shutter, MI-20
  error buzz on QC fail) → `ProcessingConstellation` → `CaptureResults`
  stagger with per-measurement capture-qc.md §4 confidence (<0.7 renders
  the low chip). The camera rides an abstract `CameraService`:
  `CameraServiceLive` (new `camera` plugin, front lens) for prod's real
  viewfinder, `CameraServiceFake` (bundled sample frontal frame) so
  simulators, CI, and `main_dev` need no hardware. `MeasurementRepository`
  grows the session flow (`submitCapture` → `pending_save` →
  `saveSession`/`discardSession`, `saveManualEntry`), and the fake
  implements capture-qc.md HONESTLY: `capture_qc.dart` executes the
  §1/§2 threshold table in table order (a `QcThresholds` single config
  block), the §3 `(height × 0.93) / body_height_px` scale
  (`mediapipe_2d_v2`), and the §4 confidence formula over simulated
  per-sample pipeline metrics (`assets/seed/dev/capture_samples.json`) —
  the seeded happy path and all 11 fail codes reproduce BY RULE through
  the capture screen's dev-only QC scenario selector (rides the fake
  camera, absent over the live one), surfaced first-failure-only with
  QCHintChip codes mapped 1:1. "Save to vault" persists into the seeded
  vault store (`assets/seed/dev/vault_sessions.json` — the web mock's
  three sessions verbatim, dev-flavor-scoped assets so seeds stay out of
  prod bundles) and C7 lists it on arrival; the vault placeholder grows
  into the real C7 surface (capture/manual `CaptureOptionCard` pair +
  seeded session groups over `MeasurementCard`); MI-13 manual entry
  (four-measure v1 vocabulary, advisory out-of-range double-checks,
  never a hard block, `confidence: null`) is the fallback wired from the
  camera-permission EmptyState and the QC dead end. Typed deep-linkable
  routes `/capture`, `/capture/guide`, `/capture/manual` join `/vault`;
  Android gains the `CAMERA` permission and iOS
  `NSCameraUsageDescription` with the retention-policy copy. 63 new
  tests (the QC table rule-by-rule incl. every fail code and
  first-failure ordering over a multi-fault frame, the repository
  session flow, guide/capture/manual/vault widget states over the fake
  camera, the router matrix) plus 18 Linux-authored screen-level goldens
  (both themes). Pin-ledger addition: `camera ^0.12.0` (CameraX/
  AVFoundation via SwiftPM — no CocoaPods). Known infra note: the
  `tool/update_goldens.sh` docker image has no 3.44.7 tag upstream yet —
  goldens author via the `mobile-goldens` workflow_dispatch fallback the
  script documents (#148).
- Mobile core/ui component wave (design phase 2, mobile-implementation.md
  §7 — one Flutter module per Figma C-series component set, golden-tested
  before any screen consumes it, the web W1 discipline): 23 new modules
  in `core/ui/` + 2 conformed. Mobile chrome — `AppTabBar` (49:384,
  icon-only tabs, gradient create FAB, MI-16 orders badge; `AppShell` now
  consumes it, replacing the Material-icon stand-in), `AppTopBar`
  (85:994, root/sub/over-media kinds, gradient wordmark), `Sheet`
  (50:296, grabber/centred title/MI-10 stepper header, `Sheet.show`
  bottom-layer presenter). The 7-set Capture Kit — `CaptureOverlay`
  (63:701, searching/aligned/countdown/qc-hint guides, pulsing
  silhouette, on-media white per the documented token exception),
  `CountdownRing` (60:590, 3/2/1), `QCHintChip` (62:634, all 11
  capture-qc.md fail codes with the canonical retake copy,
  first-failure-only), `ProcessingConstellation` (64:748, MediaPipe
  landmark pulse), `CaptureResults` (65:612, confidence-summary pill +
  MI-12 stagger), `ManualMeasureRow` (66:695, bespoke tape slider +
  cm/in flip, advisory out-of-range hint), `CaptureOptionCard` (66:721).
  Shared molecules/cards, `PostCard` (52:462, single/carousel/cta/
  skeleton, MI-1 double-tap heart), `ActionRow` (46:140, MI-2/3, filled
  Lucide heart/bookmark via inline SVG), `StoryRailItem` (46:95, MI-8
  rotating loading ring), `CaughtUpDivider` (96:1214), `StatusPill`
  (47:135, all 13 states, `-text` AA labels, MI-14 pulse), `Banner`
  (95:1220, four tones, dismiss + action slot), `MeasurementCard`
  (48:208, source chip, <0.7 low-confidence chip, bespoke sparkline),
  `PaymentBox` (90:1103, six states × two roles, itemized 10% fee line,
  MI-15 escrow explainer), `EarningsSummary` (97:1249, AA-large base
  hues), `EmptyState` (54:459, six kinds), `Skeleton` (54:464, MI-19
  shimmer), `Avatar` (42:189, ring/badge geometry per the [Decided
  2026-07-19] spec), `Button` (39:66) with the **new `quiet-danger`
  kind** (501:2, danger-ladder row rung, quiet chrome, error label).
  `GoogleAuthButton` and the salvaged `Countdown` conform to their
  inventory axes (pressed tint; ring module supersedes the m:ss text
  for C6). Constructor params mirror the Figma variant axes exactly;
  every color binds the ThemeExtensions (raw #FFFFFF only on-media);
  money/measurement text sets `FontFeature.tabularFigures()`. 56
  committed alchemist CI goldens cover every variant×state cell in
  light + dark (platform goldens disabled — images are byte-identical
  across hosts), plus behavior/a11y widget tests (icon-only controls
  carry semantics labels per the named-control canon). Pin-ledger
  addition: `lucide_icons_flutter ^3.1.15` (design.md §2 iconography) (#147).
- Mobile Google-only auth cutover (restructure step 4,
  mobile-implementation.md §9, X-1/M-3): the abstract `AuthRepository`
  grows the full contract (silent restore, `signInWithGoogle`, sign-out,
  session stream) with two implementations, `AuthRepositoryFirebase`
  (the google_sign_in 7 rewrite: `initialize(serverClientId)` →
  `authenticate()` → `GoogleAuthProvider.credential(idToken:)` →
  `signInWithCredential`; silent restore via
  `attemptLightweightAuthentication()`; tokens at rest through the
  secure-storage persistence seam, closing CV-2) and the seeded
  `AuthRepositoryFake` (instant sign-in as the web mock's `kiki.adeyemi`
  test user); C1 replaces the auth placeholder, logo, gradient wordmark,
  tagline, exactly one "Continue with Google" CTA (Google 'G' brand
  glyph, loading/notice states per flows/auth.md §4) and underlined legal
  links to the canonical Cuesoft policies; the router's auth redirect
  goes live (`refreshListenable` off the session provider, signed-out →
  `/signin`, signed-in never sees it, closing CV-7's push-only chains);
  `main_dev` boots signed in over fakes. 19 new tests cover the
  repository contract, the mocked Firebase call sequence and §4 error
  mapping, the C1 widget states, and the redirect matrix.
  `firebase_options*.dart` generation is pending `firebase login
--reauth` (expired CLI credentials); `bootstrap(firebaseOptions:)` +
  `firebaseAuthRepositoryOverride()` are the one-diff seam for when it
  lands. Pin-ledger addition: `url_launcher ^6.3.2` (legal links) (#146).
- Mobile feature-first skeleton (restructure step 3,
  mobile-implementation.md §3–§7): `lib/src/{app,routing,core,features}`
  with the six ratified features (`auth`, `feed`, `measurements`, `orders`,
  `profile`, `earnings`), each seeded with a placeholder screen, a
  `@riverpod` ViewModel, a freezed domain model, and an abstract repository
  - `*Fake` returning empty data; a typed go_router `StatefulShellRoute`
    five-tab shell (Home · Explore · ➕ · Orders · Profile) with the auth
    redirect stubbed always-allow until the auth wave; Riverpod 3 codegen DI
    (provider overrides per environment across `main_dev` / `main_stg` /
    `main.dart`); the `core/data` seams (configured Dio `api_client`,
    secure-storage `persistence_service`); and `assets/seed/` documenting the
    §6 narrative to come (#143).
- Design-token pipeline: `design/tokens/apparule.tokens.json`, the
  37-variable `apparule/tokens` Figma collection (17 color roles in true
  Light/Dark modes, spacing, radii, durations, z-layers), verified against
  design.md §2, generated into `lib/src/core/theme/tokens/` by
  `tool/gen_tokens.dart`; Material 3 light + true-black dark `ThemeData`
  built from the one token set through five `ThemeExtension`s
  (color/spacing/radius/type/motion); Inter 400/600/700 bundled with its
  OFL license (never fetched at runtime) (#143).
- Android `dev`/`stg`/`prd` product flavors (`applicationIdSuffix`
  `.dev`/`.stg`, per-flavor launcher label, pubspec `default-flavor: dev`),
  paired with the three flavor entrypoints; iOS schemes/xcconfigs deferred
  to an Xcode pass (#143).
- Mobile test suite (18 tests): a `pump_app` helper over the fake override
  set, widget tests for all eight placeholder screens, theme unit tests
  (tokens resolve; light/dark differ; true-black dark), a five-tab router
  navigation test, and countdown/persistence/api-client unit tests (#143).
- Mobile CI lane: a `mobile · format + analyze + test` job in
  `build-and-test.yml`, Flutter pinned by `.fvmrc` via
  `subosito/flutter-action@v2`, gating `dart format`, `flutter analyze`, and
  `flutter test`, closing the audit's no-mobile-CI gap (CV-7/X-6), seeded
  with the app's first test (a boot smoke test) (#142).
- `mobile/flutter/.fvmrc` pinning Flutter 3.44.7, mirrored as hard
  `environment:` pins in `pubspec.yaml` (Dart `^3.12.0`) (#142).
- Mobile implementation contract (`docs/mobile-implementation.md`): the
  Flutter rebuild plan for `mobile/flutter` — feature-first MVVM+Repository
  over Riverpod 3, a typed go_router tab shell, a mock-first data layer
  seeded to the same designer/order narrative as the web dashboard, the
  design-token pipeline, CI quality gates, and the legacy salvage/rewrite/
  drop ledger. Docs only — restructure, design/components, and screens land
  in following stages, with API wiring last (#140).
- Web app manifest at `/manifest.webmanifest`: product identity ("Apparule —
  Two photos. A perfect fit."), design-token colors, and the committed icon
  set — locked by the shared SEO spec's generic manifest assertion (#137).
- Self-host install snippet goes tabbed: Docker Compose and Helm (#118).
- SEO plumbing: sitemap, `robots.txt`, canonical URLs, an Open Graph card, and
  a real brand favicon in place of the placeholder (#129).

- Full web implementation: a marketing landing page and a dashboard
  application, composed from the shared component registry and running over
  a mock CRUD API (`TEST_MODE`), backed by a coherent seeded demo (designer
  profiles, orders across every lifecycle state, notifications, follows,
  comments, webcam capture sessions, and scripted Paystack payouts).
- Explore filter chips, feed/profile infinite scroll, and per-session vault
  export.
- Interactive Scalar API reference at `/docs/api`, rendered live from the
  repository's OpenAPI spec.
- Tri-state theme control (light / dark / system).
- Marketing nav: star badge, "Sign in" link, and "Try Cloud" call-to-action;
  a mobile hamburger disclosure for the canonical nav links.

- Standardized repository structure: `api/common` (Go) and `api/measure`
  (Python), plus `web`, `mobile/{flutter,android,ios}`,
  `deploy/{docker,helm,terraform}`, `docs`, and `scripts`.
- Shared community-health files from the CueLABS™ standard (SECURITY,
  CODE_OF_CONDUCT, CONTRIBUTING, CODEOWNERS, PR/issue templates) and a scoped
  Dependabot config (#45).
- `docs/overview.md` and `docs/setup.md`.
- Production service bootstrap: `/health` + `/ready`, structured `slog` logging,
  and graceful shutdown (Go); FastAPI `lifespan` startup (measure) (#47).
- Local Docker stack: root `docker-compose.yml` (api-common:8080,
  api-measure:8081, web:3000), compose-driven `Makefile`, and `.env.example`
  (#47).
- Committed `mobile/flutter/pubspec.lock` for reproducible app builds (#54).

- Mobile live-QA affordance sweep (found on-device, 2026-07-22):
  tapping a designer's avatar or name on a feed PostCard did nothing.
  Fixed at the component, `PostCard` gains `onProfileTap`; the header
  identity (avatar + username) is one labelled tappable and the
  caption's leading username span links too (web `PostDetailView`
  parity), and the sweep wired every other entity reference to its
  entity screen: C2 story-rail rings → the designer's C9 profile (web
  `FeedView` parity; previously hopped to the newest post), C11
  commenter avatar/name → C9, C8 order-detail counterparty line → C9
  (web `OrderDetailView` parity), C3 designer search rows → C9 (the
  bespoke row replaced by the canonical `UserRow`, whose unfollow now
  arms the MI-7 confirm sheet instead of toggling blind). Verified
  already wired: C8 list rows, C10 notification rows, C12 UserRows, C9
  grid + counts, C3 grid tiles; C14 payout rows have no payout-detail
  surface specced. Every new tappable is a single Semantics node
  ("View {username} profile"); widget tests assert tap → route per
  affordance (#159).
- Mobile `AppTopBar` centered-title decision (2026-07-22): sub and
  over-media titles now center on the BAR's full width, a
  measured-slot layout overlays leading/trailing at the edges and
  insets the title on both sides by the max slot width, instead of
  centering in leftover flow space, which skewed every back-only title
  right and let long titles run under the slots. The root brand bar
  keeps its left wordmark, exempt per the decision (#159).
- Mobile like/save to web level (found in live QA): MI-20/MI-1
  light haptics on like+save set (un-actions quiet, the MI-2
  asymmetry), the MI-3 "Saved to your looks" first-save toast (once per
  install, persisted gate, View action into the profile), and
  cross-surface read-back — C2/C4 like+save invalidate the C9 profile
  grids, which previously never refreshed while the tab branch stayed
  alive (#159).
- Mobile C9 edit profile scopes the Bio field to designer accounts
  ("follow web" decision: web has no account-level bio edit) —
  non-designer sessions hide the field and persist their existing bio
  unchanged (#159).

- Mobile top chrome under the display cutout (live-device defect,
  2026-07-22 — reproduced on the iPhone 17 Pro simulator AND a Galaxy
  S24 Ultra): `AppTopBar` was a fixed 56px bar that ignored
  `MediaQuery.viewPadding`, so every screen's header rendered into the
  status-bar/notch/punch-hole region on both platforms. The bar is now
  inset-aware at the chrome altitude — its surface (or the C6 over-media
  scrim) still extends behind the status bar while the 56px content row
  sits below the inset; no per-screen workarounds. The bottom tab bar
  already handled the home-indicator inset; body-`SafeArea` screens
  (C1/C1b/C3 comments/explore) were already correct (#153).

- Mobile golden tooling: `tool/update_goldens.sh` pinned a nonexistent
  `ghcr.io/cirruslabs/flutter:3.44.7` image (upstream's newest 3.44.x
  tag is 3.44.0) — the script now runs a two-stage pin: the fixed
  `:3.44.0` base image plus an in-container git checkout of the exact
  `.fvmrc` release tag, staying in lockstep with the version CI asserts
  (#149).
- Mobile C1 boot-surface overflow at ~390px (the C6-lane note): the
  GoogleAuthButton label now clamps with an ellipsis instead of
  overflowing its row; the feed/orders widget suites run at the 390px
  canvas width so any regression fails tests (#149).
- Mobile AppTabBar badge semantics: the MI-16 count rides the tab node's
  semantics `value` ("3 new") instead of merging into its label, keeping
  the named-control contract ("Orders" stays "Orders") (#149).
- Accessibility closeout: decorative phone mocks are now truly `inert`
  (keyboard focus can no longer land in invisible mock UI), signin's legal
  links gain underlines, nav landmarks carry distinct labels, and a
  skip-to-content link fronts every route (#135).
- Contrast-token canon: AA-compliant `-text` variants for the tinted-chip
  recipe (accent/success/warn/text-2) so tinted text clears 4.5:1 in both
  themes (#128).
- Signin's legal links now point at the canonical `terms.cuesoft.io` /
  `privacy.cuesoft.io` policies instead of dead internal routes (#133).

- Figma↔code convergence pass: timezone-stable timestamps, date-popover
  anatomy, marketing chrome naming parity, MI-11 profile avatars/ring, the
  low-confidence chip's reachability, landing typography (Inter via
  `next/font`), and assorted copy-parity nits (#113, #115, #116, #119, #120,
  #121).
- Seed-photo coherence: every demo image now matches the seeded narrative
  instead of generic stock art (#125).
- Accessibility: `Sheet` dialogs restore focus to the trigger on close and
  expose `aria-modal` (#126).

- An unset theme preference now boots the design default instead of forcing
  a theme choice; the `/docs/api` header now coexists cleanly with the rest
  of the app shell.
- CueLABS™ brand mark rendering and the disabled chip remove control.
- Demo-realism and usability QA passes: coherent seed narrative, in-app
  comments, and navigation accuracy across the app.

- Flutter: form validation restored (an `if (true)` bypassed it), generated
  l10n rewired (labels rendered as empty strings), password fields start
  obscured, nested `MaterialApp`s unwrapped, persistence load awaited, Android
  INTERNET permission added, cleartext third-party logo hotlink replaced
  (#52).
- Flutter: verification screens (email/SMS/account) show the signing-up user's
  contact info from local persistence instead of hardcoded sample text;
  deprecated Material color roles (`background`/`onBackground`) migrated to
  `surface`/`onSurface` (#54).

- Measure labels render sentence case on both clients ("Shoulder to bust
  point") — title-casing every word was a client-side divergence from the
  canvas; and the mobile manual advisory now renders one-decimal bounds
  ("19.7–59.1 in"), converging on the web/canvas format (the capture
  height gate keeps integer bounds by design) (#184).

- Vault measurement cards fill their grid cells (`h-full`, meta pinned
  to the bottom, chip top-aligned beside two-line names) — mixed card
  contents no longer rag the grid (#185).

### Security

- An upload ticket from before an upload pause never reaches the gate.
- Emailed code requests and verifies are limited per address, source and overall.
- Logout from an ended session no longer signs out a newer session.
- Cloud Run refuses short or equal `JWT_SECRET` and `SESSION_SECRET` values.
- Cloud Run refuses to start without a proxy hop count and client address secret.
- Pinned `postcss` (XSS advisory) and updated `js-yaml`.
