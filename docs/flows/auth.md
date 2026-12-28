# Flow: Authentication (Google, Apple, emailed code; API-issued session)

> Implements decision X-1: **sign-in is Google, Sign in with Apple or an
> emailed one-time code** — no username/password signup or login,
> product-wide. `api/common` runs the Google and Apple OAuth code flows,
> checks the emailed code, and signs its own session JWT; the web app only
> redirects and exchanges a one-time code. Both deployments
> (`apparule.cuesoft.io`, `apparule.com`) run the same build.

## 1. Hard rule & enforcement

- **Passwordless only.** Enforced at two layers:
  1. Backend: the sign-in routes are the Google flow, the Apple flow and the
     emailed code; there is no password endpoint, and a Google account without
     a verified email is rejected (an Apple ID with no verified real address
     signs in keyed on its Apple ID, with no email stored, and Apple's
     private-relay address is never stored or used to link);
  2. UI: three ways in: "Continue with Google", "Continue with Apple" (iOS
     and web) and one field labelled "Email or phone number" with one
     "Continue" button (all clients; R115). The kind is read from what is
     typed: an "@" is an email; digits, spaces, "+", "(", ")" and "-" with 7 or
     more digits are a phone number, written as E.164 with the device's or
     browser's country when it has no "+".
- Consequences embraced: no password storage, no reset flow, and no credential
  enumeration surface (the code request answers the same for any address).
  `email_verified` is provider-asserted, or proven by the code.

## 2. Session model

- `GET /api/v1/auth/sso/google?cv=<challenge>` starts the flow. `cv` is the
  base64url SHA-256 of a verifier the browser keeps in `sessionStorage`.
  The API stores a server-side state record (10 minute TTL), sets the
  `OAUTH_STATE_COOKIE` and redirects to Google with PKCE (S256).
- `GET /api/v1/auth/sso/google/callback?state=&code=` verifies the state and
  cookie, exchanges the code with Google, upserts the `ACCOUNT` row by Google
  subject (`google_sub`, idempotent; a legacy row is rebound by verified
  email), issues a one-time handoff code and redirects to
  `<WEB_URL>/auth/callback?handoff=<code>`. Failures redirect to
  `/signin?error=<code>`.
- `POST /api/v1/auth/sso/exchange` takes the handoff and the verifier, checks
  them against the stored hash and returns `{ access_token, expires_in }`. The API also sets the
  `SESSION_COOKIE_NAME` cookie (HttpOnly, SameSite) sealed with
  `SESSION_SECRET`. A handoff is single use; a replay is `401 handoff_invalid`.
- API calls send `Authorization: Bearer <JWT>` (HS256, `JWT_SECRET`, lifetime
  `JWT_ACCESS_TTL`) or the session cookie. Cookie requests must come from
  `WEB_URL` or a `WEB_ORIGINS` entry (Origin and Fetch Metadata check).
- `POST /api/v1/auth/logout` clears the cookie and ends this device's session
  only (the token's id is refused until the token and its clock leeway lapse),
  so the person's other devices stay signed in; the web client then purges
  local caches. `?scope=all` moves the account's session epoch instead and
  ends every session, and answers `401 session_invalid` for a token whose
  session was already ended or whose epoch is stale. Unsaved capture drafts
  warn.
- **Session restore [Decided 2026-07-22, platform-neutral]**: restore
  resolves **before either surface routes**: web calls `GET /api/v1/me` with
  the session cookie before dashboard routes render. A failed restore reads
  as **signed out** (never an error interstitial); a signed-in user never
  sees the auth screen.
- The web app reaches the API through its same-origin `/api/v1` proxy, so the
  state and session cookies are first-party. `GOOGLE_REDIRECT_URI` is the web
  origin's `/api/v1/auth/sso/google/callback` and `WEB_URL` is the web origin.
- The sign-in start is rate limited per source and overall (Redis, with an
  in-memory fallback).

### Sign in with Apple

- `GET /api/v1/auth/sso/apple?cv=&return_to=` starts it like Google's, with a
  state and a nonce bound to the stored state record. `cv` is mandatory: the
  callback is a cross-site POST, so the state cookie is `SameSite=None; Secure`
  on https (Lax on local http).
- `POST /api/v1/auth/sso/apple/callback` (`response_mode=form_post`) checks the
  state and cookie, exchanges the code for tokens (the client secret is a
  short-lived ES256 JWT signed with the Apple key), and verifies the identity
  token: signature against Apple's published keys (RS256 only; cached by
  `Cache-Control`, refetched on an unknown key id at most every 10 seconds),
  issuer, audience (`APPLE_CLIENT_ID`, the Services ID), expiry and
  the nonce. The account is found by `apple_sub`; failing that, by the verified
  email (never a private-relay address) and linked; otherwise created. Only a
  verified, non-relay Apple email is stored; otherwise the email stays empty
  and the account is keyed on `apple_sub` alone (one address names at most one
  account: a unique index on `lower(email)`). An Apple ID that would link to an
  account already bound to a different Apple ID is refused, and every token
  Apple issued on a failed sign-in, or that could not be kept, is revoked at
  once. Accounts that predate the index are resolved by migration 0009 without
  losing an address: the account that proved the mailbox keeps it (a Google
  subject, then an email-code account, then the oldest); an Apple-only account
  keeps none (nothing records whether it was proved); every address taken from
  an account is parked in `account_email_conflict` for review. Apple
  sends the name only on the first authorization, as an unsigned form field: it
  is trimmed and capped, and read only when the account is created. The
  Apple refresh token is kept sealed with `SESSION_SECRET`, for revocation at
  the final deletion sweep.
  Then the same handoff and redirect as Google. Failures redirect to
  `/signin?error=<code>`.
- **Native on iPhone and iPad.** The store app signs in through the system
  sheet (AuthenticationServices, Face ID or Touch ID), not a web page:
  `POST /api/v1/auth/sso/apple/native/start` reserves a start against the same
  per-source and overall limits as the web start and keeps a single-use state
  with a nonce (10 minute TTL); the app sets that nonce on the sheet request.
  `POST /api/v1/auth/sso/apple/native {state, identity_token,
authorization_code, given_name, family_name}` takes the state (a second use
  is `401 expired_state`), verifies the identity token as above with one of
  `APPLE_BUNDLE_IDS` as the audience (never the Services ID; the web callback
  accepts only the Services ID) and the state's nonce, redeems the code as that
  bundle id (the client secret's subject; no redirect URI) and checks the
  returned token names the same subject. The account is found, linked or
  created exactly as above, and the refresh token is kept tagged with its
  bundle id so the deletion sweep revokes it as that client. It answers
  `{access_token, expires_in}` and the session cookie, as the emailed code's
  verify does. Neither Apple flow carries the emailed code's device proof:
  Apple's own sign-in is the person check. Without `APPLE_BUNDLE_IDS` both
  answer `503 apple_native_unavailable`; the dev build and Android always use
  the web flow. The app never depends on the API shipping first: whenever the
  native path cannot finish, it runs the web flow instead and shows no error.
  That covers an API without these routes (it sends them through the auth
  middleware, which answers `401 unauthenticated`),
  `503 apple_native_unavailable`, a sheet that fails (a build without the
  capability gets `ASAuthorizationError.unknown`), and a code exchange that
  fails for any reason (`401 sso_failed` when the key is not set up for the
  App ID, an expired state, a timeout). Only outcomes the web flow would end
  in too are shown: a closed sheet, no network, `429 rate_limited` (both
  starts share one meter), `403 account_disabled` and `409 account_conflict`.
  Once the native finish has taken its state, each failure is logged by
  `common` under its step: `apple native: state from another flow`
  (`invalid_state`, a state the web or Google flow issued),
  `apple native: verify identity token`, `apple native: exchange code`,
  `apple native: exchanged token does not match`, `apple native: sign in` and
  `apple native: issue session`. So is a state store that fails
  (`apple native: load state`) or a start that fails on the server
  (`apple native start: ...`). A key set up wrongly shows as
  `apple native: exchange code`. A request refused before that is answered
  without a log line: `csrf_rejected`, `invalid_body`,
  `apple_native_unavailable`, `rate_limited`, `invalid_request` and
  `expired_state` (no state there to take). The Apple account steps are in
  the deploy runbook, section 2.1.
- Local proof without Apple keys: `make apple-issuer` runs a test-only Apple
  (not part of the production image); it prints the `APPLE_*` settings.
- `GET /api/v1/auth/providers` (public, no session, cacheable for a minute)
  answers `{"google": bool, "apple": bool, "email": bool}` and nothing else.
  `apple` is true only when the Apple routes are live, which takes all five
  `APPLE_*` settings. The web sign-in page reads it on the server and renders
  "Continue with Apple" only when `apple` is true; an unset, unreachable or
  malformed answer hides the button, so a deployment without Apple keys shows
  Google and email only and never a button whose flow answers
  `apple_unavailable`. TEST_MODE shows all three.

### Emailed code

- `POST /api/v1/auth/email/code {email, binding, proof}` answers `202 {expires_in,
resend_after}` for any address. A code is six digits, valid 10 minutes,
  single use, stored only as an HMAC (keyed with `SESSION_SECRET`, bound to the
  address) and sent through Brevo (`BREVO_API_KEY`). Without a key the request
  answers `503 email_unavailable`, unless a local run off Cloud Run sets
  `MAIL_LOG_ONLY=true` to log the code instead. The `binding` is a secret the
  client makes (32 random bytes, 43 base64url characters), keeps for the
  address (web: in memory and the tab's session storage; app: in memory), sends
  again with the code and reuses on a resend; it is stored only as an HMAC. A
  request for a code never ends one already sent. Limits: one per
  `EMAIL_CODE_RESEND_SECONDS` per address and source, per address and source
  per hour (`EMAIL_CODE_REQUESTER_HOURLY_LIMIT`) and per day
  (`EMAIL_CODE_REQUESTER_DAILY_LIMIT`, 6), per address per hour
  (`EMAIL_CODE_EMAIL_HOURLY_LIMIT`) and per day (`EMAIL_CODE_EMAIL_DAILY_LIMIT`),
  per source per hour and overall per hour (`429 rate_limited` with
  `Retry-After`); the limits live in Postgres and fail closed. Callers whose
  address cannot be read share one unattributed source, as sign-in starts do:
  together they get the per-source figure, and one per-address requester figure
  for each address.
- `POST /api/v1/auth/email/verify {email, code, binding}` returns the session
  like the handoff exchange (`{access_token, expires_in}` plus the cookie). A
  code can be tried only with the binding it was requested with: a call with
  any other binding, or none, is `401 code_invalid`, writes nothing and spends
  nobody's attempts. A right code ends every live code for the address. Wrong,
  expired or used: `401 code_invalid`. A wrong guess with the right binding is
  tried on every live code of that binding and counts against each (a code is
  spent after `EMAIL_CODE_MAX_ATTEMPTS`, so a resend does not multiply the
  guesses). Over a day a binding also takes at most
  `EMAIL_CODE_DAILY_FAILURE_LIMIT` wrong guesses, counted across its own codes;
  after that only a code that has taken none is tried, so the person who has
  just asked still gets their first try, but a second try after a typo waits for
  a new code or the day to pass. Only the binding's own guesses count: nobody
  else can try its codes, so another client's guesses, from however many
  sources and bindings, never cost the person a try, and a flood of wrong codes
  from other sources does not stop them (see the verify limits below). A guess
  equal to a code that is live for the address but was asked with another
  binding is an ordinary wrong guess: it is counted on the guesser's own codes
  and against the guesser's source, with the same write and the same answer as
  any other wrong code, on the same code path, so nothing, neither the answer,
  the count nor the timing, tells a guesser that a code is live. The cost falls
  on the person: a code from an email someone else asked for (a decoy), typed
  into the person's own client, is one of their wrong guesses (at most 30 such
  emails a day, each worth the person one try of their 20 a day). The
  per-code cap and the request limits bound an address however many sources and
  bindings ask: at most `EMAIL_CODE_EMAIL_DAILY_LIMIT` codes and emails to its
  owner a day, so at most that times `EMAIL_CODE_MAX_ATTEMPTS` guesses (30 x 5 =
  150 by default, against a million codes), all on the guesser's own codes; a
  code is never told to the guesser. The count and the guess are made under the
  address lock, so parallel calls cannot slip past the cap.
- Verify calls are metered before the database, in Redis (in process without
  it), and fail closed. Each call is counted against its source in one atomic
  step when it is admitted, and a right code (or a failure of ours) gives its
  count back, so calls that arrive together cannot slip past the limit: of 400
  wrong codes sent at once from one source, `EMAIL_VERIFY_SOURCE_HOURLY_LIMIT`
  (60) are admitted and the rest are `429` (the handler and the in-process store
  have that test; the Redis script was run against Redis 7 once, not in CI). A
  source that has that many calls this clock hour that did not redeem a code is
  refused `429 rate_limited` with `Retry-After` until the hour ends, whatever it
  sends next, a right code included; right codes cost a source nothing, so a
  person who sends the right code from a source that has sent few wrong ones
  redeems it however many sources are flooding. Every admitted call, right or wrong, also
  counts toward `EMAIL_VERIFY_GLOBAL_HOURLY_LIMIT` (30000, about 8 a second for
  an hour), a circuit breaker far above real traffic: past it every source is
  `429` until the hour ends, right codes included. Two things can therefore stop
  a person redeeming a code they hold: someone sending 60 wrong codes an hour
  from the person's own source (a shared carrier or office address), or a flood
  of 30000 calls an hour from many sources. In both the code expires after 10
  minutes, asking for a new one is never blocked by the verify limits, and
  Google or Apple sign-in is unaffected. Neither opens any guess budget: the
  per-code and per-address caps above are in the database, not here.
- A restarted app, or a browser tab opened fresh, has no binding for an address
  it asked about earlier; verify then answers `401 code_invalid` and the person
  asks for a new code.
- Left open (a risk in the project canon): someone who sends enough requests
  for an address from many sources can use up its hourly and daily request
  limits so the real person's request is answered `429` until they pass (no
  account is needed to do this; a code already sent still works while it lives,
  and Google or Apple sign-in is unaffected). One source cannot do it alone: it
  gets `EMAIL_CODE_REQUESTER_HOURLY_LIMIT` (3) requests per address an hour and
  `EMAIL_CODE_REQUESTER_DAILY_LIMIT` (6) a day. The hourly cap is the cheap one:
  the address takes 10 codes an hour, so 4 independent sources (3 + 3 + 3 + 1
  in under ten minutes) answer the person `429` for about an hour, at a time
  they choose, and 3 sources cannot. Each source has 6 requests a day, so holding the address for the whole day, past its 30 a day, takes at least 5 independent sources asking all the time. The address's owner is also sent up to 30 emails a day
  while it lasts; a code from one of those emails typed into the owner's own
  client is a wrong guess of theirs (see above).
  The fix is a proof the caller is a person (a challenge or app attestation),
  which is a product decision. Rotating IPv6 sources, or enough sources of any
  kind, can also reach the overall request limit, which is the cap on mail sent,
  and a targeted guesser keeps the 150 a day above, on codes of its own.
- The request answers, stores, limits and sends the same way for every
  address, whether it has no account, an active, suspended or deleting one.
- Per-source limits need the client address, and a caller reaches common in
  two ways. A direct caller (an app, or anyone using the API URL) is read from
  `X-Forwarded-For`: `TRUSTED_PROXY_HOPS` must name the proxies in front of
  common (at least 1 on Cloud Run) and match the real count; too low and every
  caller shares one source, too high and a caller writes the address it is
  counted under. The web app's `/api/v1` proxy reaches common through its own
  egress, so on Cloud Run common's `X-Forwarded-For` names the web server, not
  the person. The proxy therefore reads the person's address as the next
  bullet describes (Cloudflare's `CF-Connecting-IP` on a request the edge
  stamped, `x-fah-client-ip` on any other, and only as the fallback for a
  stamped request without `CF-Connecting-IP` the entry `TRUSTED_PROXY_HOPS`
  from the right of its own `X-Forwarded-For`) and sends it in `X-Apparule-Client` as `<ip>;<unix seconds>;<hex
HMAC-SHA256 of the first two fields>`, signed with `CLIENT_ADDRESS_SECRET`,
  the same secret in both services. Common believes the header only when the
  signature is valid and within two minutes of its own clock; otherwise it reads
  `X-Forwarded-For`, so a direct caller can never choose its source, and a
  browser cannot send the header through the proxy because the proxy copies only
  its allowed headers. An address that cannot be read shares the unattributed
  source. On Cloud Run common refuses to start without `TRUSTED_PROXY_HOPS`, a
  `CLIENT_ADDRESS_SECRET` of 32 characters or more, and a `JWT_SECRET` and a
  `SESSION_SECRET` that are each 32 characters or more and differ from each
  other; elsewhere it logs a
  warning when `TRUSTED_PROXY_HOPS` is unset, and the Helm chart refuses to
  render without it. The web app does the same for its half on Cloud Run (where
  it runs on Firebase App Hosting): it refuses to start when its
  `TRUSTED_PROXY_HOPS` is below 1 or its `CLIENT_ADDRESS_SECRET` is shorter than
  32 characters, and at start it signs the documentation address 192.0.2.1 and
  asks common (`GET /api/v1/auth/client-address`, public, answers
  `{"verified": true|false}` and nothing else) whether it accepts the signature;
  `false` (a secret that differs from common's, or clocks more than two minutes
  apart) also stops it. A common that does not answer, or does not have the
  route yet, does not stop the web app, since the two release on their own: it
  starts with a warning, and common then logs a `client address not verified`
  warning (at most one a minute) when a call carries an `X-Apparule-Client`
  value it cannot verify. Neither check can see a hop count of 1 or more that is
  wrong; the proxy reads the hop count only on the rare request described below
  and vouches for nothing it cannot prove. Without the secret every web caller
  would share the web app's own source, so one attacker could reach the
  per-source limits for the whole site: a site-wide `429`, not a bypass. In the Helm chart the web app
  reaches common over the cluster with no proxy in between and forwards the
  ingress's `X-Forwarded-For` unchanged, so `TRUSTED_PROXY_HOPS` 1 reads the
  person on both paths and the secret is optional (the web app's own checks run
  on Cloud Run only).
- The web app counts a caller by the address it can prove. Forwarded addresses
  are believed only on a request that carries `X-Origin-Proof`, the secret
  header Cloudflare's edge rule stamps on `apparule.cuesoft.io` (the same
  origin-proof pattern the sibling sites use; `ORIGIN_PROOF_SECRET` on the web
  app, or `ORIGIN_PROOF_SECRET_PREVIOUS` during a rotation, each compared in
  constant time). On such a request the address is
  Cloudflare's `CF-Connecting-IP` (Cloudflare sets it, and refuses a request
  that sends its own with error 1000), or without it the entry
  `TRUSTED_PROXY_HOPS` from the right of `X-Forwarded-For`, believed only when
  the entry after it is the last one equal to `x-fah-client-ip` (the edge
  appends the visitor, then App Hosting's load balancer appends the edge), so
  neither entries a caller wrote nor a wrong hop count can name the visitor. A
  request without the proof (the backend's `hosted.app` address) is counted by
  `x-fah-client-ip`, the peer App Hosting saw, which the platform sets over any
  value a caller sends, and every `X-Forwarded-For` entry and
  `CF-Connecting-IP` it carries is ignored, so a caller cannot choose its
  source. When that peer is in Cloudflare's published ranges it is an edge, not
  a person (a stamp that did not arrive or did not match, the secret unset, or
  a Cloudflare customer's traffic sent straight to `hosted.app`), so the proxy
  vouches for no address: common counts the request by the web server's own
  address, which every such request shares, and the proxy logs a
  warning, `web caller not attributed: …`, at most once a minute for each
  reason, each line saying how many such requests came since the last. A
  stamped request whose hop count does not reach the edge's entry is treated
  the same way. With the secret unset the web app also warns at start. On
  every path, when the address the proxy is about to vouch for is internal, in
  Google's front-end ranges (130.211.0.0/22, 35.191.0.0/16), or one of the two
  `X-Forwarded-For` entries App Hosting itself appends (its load balancer and
  Cloud Run's own peer, which no caller can write), it names a shared hop and not a person (`x-fah-client-ip` naming the platform's own hop,
  or a hop count read from the wrong entry): the proxy still sends it, since
  every caller behind that hop shares one source either way, and logs a
  warning, `web caller vouched for as a shared hop: …`, at most once a minute
  for each kind and source, with the same count.
- The hop count on Firebase App Hosting, read from the staging logs on 7 Dec
  2026: from the right of `X-Forwarded-For` the entries are Cloud Run's own peer
  (a Google address), App Hosting's load balancer (the same 35.219.200.x address
  on every request), the address the load balancer saw (`x-fah-client-ip`), and
  what that peer appended. Behind Cloudflare the third entry is Cloudflare's
  edge and the visitor is fourth, so the web app's count is `4`; reached through
  the `hosted.app` address the third entry is the visitor. `2` read the load
  balancer and put every web caller in one source, which the earlier proxy's "looks wrong" error log
  showed on every request. A site with one source for all its callers is not a
  bypass, but it is a real cost: one attacker needs 4 code requests to shut an
  address to the whole web audience for a day, and 60 wrong codes an hour from
  anyone answers every web caller's email verify `429` until the hour ends.

### Proof of a person (emailed code request)

The code request is the one call that costs money (an email) and needs no
account, so it carries a proof that the caller is a person or our own app: a
Cloudflare Turnstile token on web, a Google Play Integrity verdict on Android,
an Apple App Attest assertion on iPhone. The `proof` object names its
`platform` (`web`, `android` or `ios`) and carries that platform's evidence;
every platform's proof is bound to the request it travels with through the
`binding` (see below). Verify and the handoff exchange carry no proof.

| Platform | `proof`                                                                                                           | What the API checks                                                                                                                                                                                                                                                                                    |
| -------- | ----------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| web      | `{platform: "web", token}` from a widget rendered with the action `email-code`                                    | Cloudflare `siteverify` with `TURNSTILE_SECRET_KEY`: the token is valid, its `action` is `email-code`, its `hostname` is one of `TURNSTILE_HOSTNAMES` (the web app's host unless set), its `challenge_ts` is within 5 minutes, and it has not been used before (single use, remembered 15 minutes).    |
| android  | `{platform: "android", token}`, or `{platform: "android", error}` with the Play error name when there is no token | Play decodes the token (`PLAY_INTEGRITY_SERVICE_ACCOUNT`, impersonated keyless): package is `PLAY_INTEGRITY_PACKAGE_NAME`, `requestHash` equals the binding's hash, the request is within 5 minutes, the app is recognised, the device meets device integrity, and the token has not been used before. |
| ios      | `{platform: "ios", key_id, challenge, assertion}`                                                                 | The key was registered (below); the assertion's signature verifies with it, its app id hash is `APP_ATTEST_APP_ID`'s, its counter is higher than the last one stored (a replay is refused), and it signs the binding and a challenge the API issued, spent on use.                                     |

An iPhone registers its key once, before its first code request:
`POST /api/v1/auth/proof/challenge` answers `200 {challenge, expires_in}`; the
app attests a new App Attest key with `clientDataHash` = SHA-256 of
`apparule-app-attest`, a newline and the challenge; `POST
/api/v1/auth/proof/attest {key_id, challenge, attestation}` answers `204` once
Apple's certificate chain verifies to Apple's App Attestation root, the nonce
and app id match, the key id is the hash of the public key, the counter is 0
and the environment matches `APP_ATTEST_ENVIRONMENT`. The attestation is bound
to its challenge alone, so a key can be registered with no code request in
flight. Each code request then fetches a fresh challenge and signs `clientDataHash`
= SHA-256 of `apparule-email-code`, the binding and the challenge, newline
apart. An assertion the API cannot match to a key answers `403
human_proof_required` with `details.reason` `key_unknown` (the app drops the
key and registers a new one, once); one made under a spent or expired challenge
says `challenge_expired` (the app asks again with a new challenge, once).

The binding ties a proof to its request: Android's `requestHash` is the
unpadded base64url SHA-256 of `apparule-email-code`, a newline and the binding;
iOS signs the binding inside `clientDataHash`. Web's token carries no hash (the
widget cannot bind one), so a web token proves a person but is not tied to the
address typed.

Modes. Each platform has its own mode, `TURNSTILE_MODE`, `PLAY_INTEGRITY_MODE`
and `APP_ATTEST_MODE`:

| Mode      | Behaviour                                                                                       |
| --------- | ----------------------------------------------------------------------------------------------- |
| `off`     | nothing is checked or logged; a token is not read                                               |
| `monitor` | the proof is checked and the verdict logged (`human_proof.checked`, below); nothing is refused  |
| `enforce` | a request whose proof is missing or fails is refused; one whose check could not be run is `503` |

A mode left unset is `off` off Cloud Run and stops the server from starting on
it, so a deployment never runs without deciding. `monitor` and `enforce` need
their settings (the Turnstile secret key; the Play verifier account; the App
Attest app id), and `TURNSTILE_VERIFY_URL` (for runs against Cloudflare's dummy
keys) is refused on Cloud Run. A platform in `enforce` on Cloud Run also needs
`REDIS_HOST`: the single-use and hourly counters must be shared by every
instance, so the server refuses to start without it. The server also refuses to
start when the proof verifier is not wired to the configured modes, and a
handler with no verifier answers `503 human_proof_unavailable` whenever any
platform is on.

Every check writes one `human_proof.checked` line with `mode`, `purpose`
(`email-code` or `attest`), `platform`, `outcome`, `decision`, `reason` and the
client's own `token_error`. A Play check adds `app_recognition_verdict`,
`device_recognition_verdict`, `app_licensing_verdict`, `request_package_name`,
`token_age_ms` and, when set, `testing_response`; Cloudflare and Apple failures
carry their own error.

Refusals: `403 human_proof_required` (no proof, a wrong or reused one, or a
platform that is not named: a request that names no known platform is judged by
the strictest of the three modes), `503 human_proof_unavailable` (Google,
Cloudflare, Redis or our own credentials could not be read; never the caller's
fault, yet it is not free: the attempt counts against the source's hourly cap,
an iPhone's challenge is spent before its key is looked up, and a Turnstile token
is already consumed at Cloudflare, so the client asks for a new one), and `429
rate_limited` with `Retry-After` when a source spends more than
`HUMAN_PROOF_SOURCE_HOURLY_LIMIT` (120) checks and challenges an hour, so a
flood cannot use up Google's decode quota. `Retry-After` is the whole seconds
left in the source's current hour (1 to 3600). The challenge call can answer
`429` or `503` in any mode other than `off`, since it spends the same hourly
count. The check runs before the address is looked at or an email is sent, so a
refused request costs the address nothing. The code request body may be up to
32 KiB so that a 16 KiB Play token fits, and the App Attest registration up to
32 KiB (an attestation is about 8 KB as base64). The native Apple finish may be
up to 16 KiB, Apple's callback form up to 64 KiB, and the code verify and the
handoff exchange up to 4 KiB; a larger body is refused.

Without Redis the counters live in the process, capped at 10,000 entries.
When the table is full of live entries a new caller is let through uncounted
(and a `proof_guard.full` warning is logged at most once a minute) rather than
refused, so a flood cannot lock out new callers or reset an existing count; the
proof check itself still gates every request. A full table of single-use
claims can be replayed only with 10,000 valid proofs. Redis is required in
`enforce` on Cloud Run for this reason.

What the proof does not do. The platform is the caller's own claim, so a
caller can name a platform whose mode is weaker. The three platforms are
therefore enforced together at launch, and until then every mode stays at
`monitor`; the server logs a warning at start when some enforce and others do
not. A Turnstile token is not tied to
the address. Play Integrity and App Attest prove the app and device, not the
person. A person on a rooted phone or with no Play services gets
`403 human_proof_required` under `enforce` and can still use Google or Apple
sign-in. Web and the app send no proof when their check is unavailable (the
widget script blocked, no Play services) and the API decides: under `monitor`
the request goes through and is logged.

Settings: see `api/common/.env.example`. Release order is in the
[deploy runbook](../deploy-runbook.md#34-human-proof-for-the-emailed-code).

### Store review sign-in

App Review and Play review must reach a working account, but Google and Apple
sign-in need the reviewer's own account and an emailed code goes to an inbox
the reviewer cannot read. One address may therefore sign in on the emailed-code
screen with a fixed code.

- `REVIEW_SIGNIN_EMAIL` (one plain address, not on `apparule.test`) and
  `REVIEW_SIGNIN_CODE` (six digits, not one digit repeated or a run up or down)
  on common, both or neither: one alone, or a bad value, stops the server from
  starting; neither leaves the feature off, and the address is then an ordinary
  one. The code is held only in the secret store (Doppler `apparule`, delivered
  to the service as an environment value): the database never holds it in any
  form, and no log line carries it or the address.
- The code request for that address passes the same proof check (no
  exemption: review devices run the store builds, which carry App Attest and
  Play Integrity), the same address lock and limits (with the resend gap and the
  same answers), except that the per-address and per-requester caps do not apply
  to it (nor to the review sign-up and test designer addresses): those caps stop
  mail-bombing, and nothing is sent here, so they would only let a day of test
  sign-ins, or anyone, lock a reviewer or the release smoke test out. The resend
  gap and the per-source and global caps still bind it, and the lockout below is
  the guard on the fixed code, and the request writes the same row,
  but the code it stores is 32 random bytes nobody holds, nothing is sent, and
  the answer waits as long as a send takes on that instance (one of its last 32
  sends, picked at random; 300 to 500 ms before its first). The answer and its
  timing are those of any address. One difference stays: while Brevo is
  failing, other addresses answer `503 email_unavailable` and this one `202`.
- Verify takes the fixed code, compared in constant time, in place of the code
  that was never sent: it redeems a live request of that binding as an emailed
  code does, so it needs a request first and takes the 10-minute expiry, the cap
  of `EMAIL_CODE_MAX_ATTEMPTS` guesses per request, the daily failure limit of
  the binding and the verify limits of the source; a wrong guess is counted as
  any other.
- It opens only the one account marked `account.review_account`, which only the
  seed code writes: `make seed-sandbox` with `REVIEW_SIGNIN_EMAIL` in its
  environment on the sandbox ([deploy runbook](../deploy-runbook.md#91-seeding-the-sandbox-ruling-c76)),
  and `make review-account-production CONFIRM=production` on production, which
  has no seed ([deploy runbook](../deploy-runbook.md#101-store-review-sign-in)).
  The production path makes the account, its adult designer profile and nothing
  else: no looks, orders, follows, chats, measurements or other accounts.
  The database keeps at most one such account (`account_one_review`) and never
  lets it be staff, an inert seed account, or linked to Google or Apple
  (`account_review_is_plain`). Store review needs full access (App Store
  guideline 2.1), so the account is an adult designer from the start: both
  sides of the app can be walked. It never holds payout details and is never
  paid out (`review_account_no_payout` refuses payout details on its designer
  profile, a payout row for it, and marking an account that has payout
  details); the payout form's calls answer `403 forbidden`, reason
  `payouts_unavailable`, and `GET /me` says `designer.payouts_available: false`,
  so the phone and the web offer it no payout setup anywhere and the form, if
  opened by its address, says only "Payout details can't be added to this
  account." with nothing to fill, retry or save ([pages.md B8](../pages.md)); the one exception is staging run on a Paystack test key (`sk_test_`), where the account may hold test payout details so the commission journey can be proven (migration 0138, `reviewPayoutsAllowed`); production never opens it, and a payout row for the account stays refused everywhere;
  its looks take no requests, as for any designer without verified payouts. The
  fixed code never creates an account: with no account at the address, or one
  the seed did not mark, it is a wrong guess.
- The server refuses to start while `REVIEW_SIGNIN_EMAIL` is held by an account
  that is not the marked one, so nobody's emailed codes stop silently; the
  error names neither the address nor the code.
- One audit line per use, each with its own `event`: `auth.review_signin.enabled`
  (at start), `auth.review_signin.requested` (with the source hash),
  `auth.review_signin.request_refused` (with the source hash; `reason`
  `resend_gap`, `requester_limit`, `address_limit`, `source_limit`,
  `global_limit`, `human_proof`, `malformed_binding` or `email_unavailable`),
  `auth.review_signin.failed` (`reason` `wrong_code`; `no_live_request`, the
  right code with no live request of that binding, never asked, expired or
  spent; `malformed_binding`; or `verify_limit`, refused by the source's verify
  limit before the database), `auth.review_signin.locked_out` (a warn
  line: the fixed code was entered after the address took
  `REVIEW_SIGNIN_FAILURE_LIMIT` wrong guesses, 10 by default, over every binding
  in 24 hours; it is answered as a wrong code), `auth.review_signin.signed_in`
  (with the account) and `auth.review_signin.refused` (the right code, but the account at
  the address cannot sign in this way; `reason` is `no_account`, `not_marked`
  or `suspended`). Suspending the account stops it at once.
- Its strength is a lockout, since the code is six digits and does not change
  by itself: each request is tried at most `EMAIL_CODE_MAX_ATTEMPTS` times
  (the source and global request caps still bound how many are made), and once `REVIEW_SIGNIN_FAILURE_LIMIT` wrong
  guesses (10 by default; each is one append-only `review_signin_failure` row
  written when a guess spends an attempt on a live code of the caller's own
  binding, so asking for fresh codes never resets the count and verifies with
  no live code never count) have been made at the address over every binding in
  24 hours, the fixed code stops opening the
  account until the window passes, so a
  guesser who opens bindings one after another gets at most about 10 tries a
  day, a 1 in 100,000 chance of finding the code. Every guess
  that does not sign in is one `failed` or `refused` line, which the monitor in
  the [deploy runbook](../deploy-runbook.md#101-store-review-sign-in) counts. The settings
  stay set while an app is in review on either store; change the code after
  each review round.

### Store review sign-up

The App Review recording (`mobile/flutter/tool/review_recording.sh`) also
registers a new account and deletes it, and that account's emailed code would
otherwise need someone at its inbox. One more address may therefore sign up on
the emailed-code screen with a fixed code.

- `REVIEW_SIGNUP_EMAIL` and `REVIEW_SIGNUP_CODE` on common, both or neither,
  held to the same rules as the review sign-in (one plain address not on
  `apparule.test`, six digits that are not one digit repeated or a run) and to
  an address that is not `REVIEW_SIGNIN_EMAIL`; a bad value stops the server
  from starting, and neither leaves the feature off. Only that exact address
  (compared in constant time after the usual lower-casing) takes the code; the
  review sign-in code does not open it, and its code opens no other address.
  The values live only in Doppler `apparule`; no log line carries them.
- The code request and verify go exactly as for the review sign-in: a stored
  code nobody holds, nothing sent, the answer paced like a send, the same
  expiry, attempt caps and `REVIEW_SIGNIN_FAILURE_LIMIT` lockout (its wrong
  guesses are `review_signin_failure` rows of its own address). Unlike the
  review sign-in, a right code then signs in as any first sign-in does: it
  creates the account, or opens the one already at the address if that is a
  plain shopper's. Staff, the review account, an account linked to Google or
  Apple, a designer, or one with payout details at the address is refused.
- While the settings are on, the account at that address is a shopper and
  nothing more, enforced by the API: becoming a designer, adding payout details
  (Paystack or Stripe Connect), selling tickets at a price and paying for
  anything (orders, paid tickets, promotions by card or In-App Purchase,
  wholesale orders) answer `403 forbidden` with `details.reason` `review_signup`; paying is the one refusal staging opens, when the API runs as staging on a Paystack test key (`reviewMoneyTestAllowed`, the same gate as the review designer's test payout details), so the commission journey can be proven there.
  Free tickets, RSVPs and everything a shopper does without money work.
- Deleting the account is the ordinary in-app deletion, with its 30-day grace:
  signing in again at the address inside the grace cancels the deletion, as for
  anyone.
- Audit lines: `auth.review_signup.requested` (with the source hash),
  `auth.review_signup.failed` (`reason` `wrong_code`, `no_live_request` or
  `verify_limit`), `auth.review_signup.refused` (`reason` `staff`, `review`,
  `linked`, `designer` or `payout`) and `auth.review_signup.signed_in` (with
  the account).

### Test designer sign-in

The escrow release leg (buyer confirms, Paystack pays the designer) cannot run
with the store review designer: the database refuses it any payout row
(`payout_review_never`, migration 0138). One more address may therefore sign in
on the emailed-code screen with a fixed code and be a real designer. It is not
part of App Review.

- `TEST_DESIGNER_SIGNIN_EMAIL` and `TEST_DESIGNER_SIGNIN_CODE` on common (and the
  live provider), both or neither, held to the same rules as the review sign-in
  and to an address that is neither `REVIEW_SIGNIN_EMAIL` nor
  `REVIEW_SIGNUP_EMAIL`. The values live only in Doppler `apparule`: staging
  holds them, production holds both names empty (the settings guard needs every
  staging name in production) and the service refuses to start in production
  with either set. The feature is also off whenever the environment is production.
- The code request and verify go as for the review sign-up: a stored code
  nobody holds, nothing sent, the answer paced like a send, the same expiry,
  attempt caps and lockout. A right code signs in as any first sign-in does: it
  creates the account, or opens the one at the address. Staff, the review
  account and an account linked to Google or Apple are refused. Unlike the
  review sign-up account, it may become a designer and hold payout details.
- One audit line per use: `auth.test_designer.requested`, `.signed_in`, `.failed`
  and `.refused`, never the code or the address.

### Account deletion

- `POST /api/v1/me/deletion` is the in-app delete, in one transaction: refuse
  while money is in flight (`409 account_has_active_orders`), else flag
  `deletion_pending`. The account then has 30 days to change its mind.
- Signing in by any method during those 30 days cancels the deletion: the
  account is active again and gets an in-app notice and an email
  (`deletion_cancelled`). A suspended account is still refused
  (`account_disabled`).
- The retention sweep acts only on a deletion requested 30 or more days ago
  and settled (last order terminal, payouts settled). A report never holds
  it back, whoever filed it: what a review needs is left in place instead
  (below), so no one can delay another person's deletion by reporting them. It first revokes the
  Apple authorization if the account holds one and clears the stored token;
  an account whose revocation fails, or where Apple is not configured, waits
  for the next run and the sweep reports it. Then, one account per
  transaction so an account that cannot go holds back only itself
  (`api/common/internal/sweep/account_purge.go`):
  - For every account: its hosted events (by the account or its designer
    profile), its personal workspace (vault, captures, measurements) and the
    notifications in other people's records that name it go, and the
    messages it sent are tombstoned. Notifications name their actor and
    reports their subject's owner by account id (`actor_account_id`,
    `subject_account_id`, migration 0075), so a rename hides nothing; rows
    from before that migration match on the username.
  - Reports someone else made about the account or its content (its posts,
    comments, stories, messages, live streams, campaigns, and the events it
    made or hosts) stay, marked `subject_erased` (migration 0076). For its
    review each keeps its preview (the person's name and words) and its
    subject's evidence hold keeps its copies and messages for at most 30 days
    from the report (`EvidenceHoldDays`), open or closed, though the live row
    the report names (a post, an event, a stream) goes with the account. The
    preview is blanked (`ScrubErasedReports`) 30 days after the report even
    while it is still open, and sooner once the report is closed and no
    evidence is held on its subject: by the purge for a report already closed,
    when staff close the report, and by the daily `social_retention` pass once
    the hold ends.
    A report filed while the purge runs reads its subject again after its
    insert holds the account row, so it is refused once the subject is gone
    and can't store what the purge erased; one filed afterwards finds nothing.
  - A hold made for a report the account filed passes to another report on
    the same subject; one no other report needs goes with its copies, as the
    account's own reports do.
  - Every file the account owns is deleted from the store once the
    transaction commits, read before its rows go (`ownedObjects`): capture
    photos and exports, post images, posters, Reel files and sources,
    stories, every upload (message photos, event, live and ad covers), live
    recordings and the copies the upload gate held for its appeal.
  - An account no order and no paid sponsored post names is deleted, and
    every row that references it goes with it (`ON DELETE CASCADE`, or the
    link cleared where the row is someone else's).
  - An account an order, a paid campaign or a staff action on a report
    (`report.actioned_by`) names is anonymised, so the report keeps who acted
    on it: every row a
    foreign key ties to it or its designer profile goes as a deletion would
    take it, read from the catalogue; the account, designer profile and paid
    campaigns stay as Deleted user rows. Every column of the account and the
    profile is reset (`AnonymousAccount`, `AnonymousDesigner`) except the id
    and the date the account was made, which the profile and the suspension
    that refuses every sign-in take too, and
    `TestEveryAccountColumnIsAnonymisedOrKept` fails on a column in neither
    list; a paid campaign keeps its money fields and loses its name,
    creative and audience. An order the account placed keeps its amounts,
    dates, status and the country it was sent to, and loses the recipient,
    phone and address, the whole measurement copy (values, method and date),
    the notes, the tracking number and the dispute's words (`AnonymousOrder`; `KeptOrderColumns` gives why
    each other column stays, and the same test holds it). An order it sold
    keeps the customer's details, which are the customer's. Payouts, ad
    charges, receipts and ledger lines read back unchanged. `KeptReferences`
    lists the references kept on purpose; a new reference with no delete rule
    fails `TestEveryReferenceToAnAccountHasADeleteRule`.
  - Payment provider events (`provider_event`) never hold the payer: a
    webhook is stored and handed to `commerce` with its money fields only
    (`repository.ProviderEventFields`), and the daily sweep cuts any older
    row down to them.
  - `apple_sub` is cleared either way.

## 3. Sequences

### Google, first sign-in

```mermaid
sequenceDiagram
    actor U as User
    participant W as Web
    participant C as api/common
    participant G as Google

    U->>W: Continue with Google
    W->>C: GET /api/v1/auth/sso/google?cv=challenge
    C-->>W: 302 to Google (state cookie, PKCE)
    W->>G: consent
    G-->>C: callback?state&code
    C->>C: verify state, exchange code, upsert ACCOUNT
    C-->>W: 302 /auth/callback?handoff=code
    W->>C: POST /api/v1/auth/sso/exchange {handoff, verifier}
    C-->>W: {access_token} + session cookie
    W->>C: GET /api/v1/me
    C-->>W: account {consent: none}
    W-->>U: straight into the app (consent gate on first protected action)
```

### Sign in with Apple

```mermaid
sequenceDiagram
    actor U as User
    participant W as Web or app
    participant C as api/common
    participant A as Apple

    U->>W: Continue with Apple
    W->>C: GET /api/v1/auth/sso/apple?cv=challenge
    C-->>W: 302 to Apple (state cookie, nonce)
    W->>A: sign in
    A-->>C: POST callback {state, code, user (first time only)}
    C->>A: POST /auth/token (client secret JWT)
    A-->>C: id_token, refresh_token
    C->>C: verify id_token, find or link or create ACCOUNT
    C-->>W: 302 /auth/callback?handoff=code
    W->>C: POST /api/v1/auth/sso/exchange {handoff, verifier}
    C-->>W: {access_token} + session cookie
```

### Emailed code

```mermaid
sequenceDiagram
    actor U as User
    participant W as Web or app
    participant C as api/common
    participant M as Brevo

    U->>W: Continue (email or phone number)
    W->>C: POST /api/v1/auth/email/code {email, binding, proof}
    C->>C: check the proof for the platform (off, monitor or enforce)
    C->>M: send six-digit code
    C-->>W: 202 {expires_in, resend_after}
    U->>W: code from the email
    W->>C: POST /api/v1/auth/email/verify {email, code, binding}
    C-->>W: {access_token} + session cookie
```

## 4. Errors & edge cases

| Case                                                                                                               | Behaviour                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               |
| ------------------------------------------------------------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Consent screen dismissed (Google or Apple)                                                                         | redirect to `/signin?error=access_denied`; the sign-in page shows a short notice                                                                                                                                                                                                                                                                                                                                                                                                                        |
| Expired or reused state                                                                                            | `/signin?error=` with a retry notice; state records are single use                                                                                                                                                                                                                                                                                                                                                                                                                                      |
| Handoff replayed or expired                                                                                        | `401 handoff_invalid`; the callback page offers "Back to sign in"                                                                                                                                                                                                                                                                                                                                                                                                                                       |
| Exchange hits a server error or the network drops                                                                  | retried with backoff on the same handoff before an error is shown                                                                                                                                                                                                                                                                                                                                                                                                                                       |
| Google account without a verified email                                                                            | rejected at the callback                                                                                                                                                                                                                                                                                                                                                                                                                                                                                |
| Apple shares no verified email and no account is linked                                                            | a new account keyed on the Apple ID, with no email stored                                                                                                                                                                                                                                                                                                                                                                                                                                               |
| Apple ID already linked to a different account                                                                     | `/signin?error=account_conflict`; never merged silently                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| Apple identity token with a bad signature, wrong audience or issuer, expired, or the wrong nonce                   | refused; `/signin?error=sso_failed`                                                                                                                                                                                                                                                                                                                                                                                                                                                                     |
| Apple private-relay address                                                                                        | never stored and never used to link an existing account                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| Account is `deletion_pending`                                                                                      | sign-in succeeds and cancels the deletion, with a notice                                                                                                                                                                                                                                                                                                                                                                                                                                                |
| Account is suspended                                                                                               | `/signin?error=account_disabled` (code verify: `403`)                                                                                                                                                                                                                                                                                                                                                                                                                                                   |
| Emailed code wrong, expired, replayed, or sent with another binding                                                | `401 code_invalid`; a new code can be requested                                                                                                                                                                                                                                                                                                                                                                                                                                                         |
| Too many code requests                                                                                             | `429 rate_limited` with `Retry-After`                                                                                                                                                                                                                                                                                                                                                                                                                                                                   |
| Emailed code request with no proof, a wrong or reused one, from an app the platform does not vouch for (`enforce`) | `403 human_proof_required`; web reloads its check, the app is asked to update; Google and Apple sign-in still work                                                                                                                                                                                                                                                                                                                                                                                      |
| The proof could not be checked (Google or Cloudflare unreachable)                                                  | `503 human_proof_unavailable`; try again in a few minutes                                                                                                                                                                                                                                                                                                                                                                                                                                               |
| iPhone key or challenge the API does not know                                                                      | `403 human_proof_required` with `details.reason` `key_unknown` or `challenge_expired`; the app registers a new key or asks for a new challenge once                                                                                                                                                                                                                                                                                                                                                     |
| Apple cannot be reached at the final sweep                                                                         | the account waits for the next sweep; the sweep reports it                                                                                                                                                                                                                                                                                                                                                                                                                                              |
| In-app browsers blocking popups (IG/Twitter webviews)                                                              | no popup is used: the flow is full-page redirects                                                                                                                                                                                                                                                                                                                                                                                                                                                       |
| Account deletion                                                                                                   | blocked while money is in flight: any non-terminal order (either role) or unsettled payout → `409 account_has_active_orders`; otherwise account enters `deletion_pending` (no new social/commerce actions); signing in within 30 days cancels it; after 30 days, once the last order is terminal and payouts settle, the sweep deletes the account, whatever reports name it, or anonymises it when an order, a paid sponsored post or a staff action on a report names it (see Account deletion above) |

## 5. Screen inventory impact **[flags removals]**

`login_page` becomes the single auth screen (Google, Apple and email-code CTAs + legal links; the web hides Apple's CTA until the API reports Apple sign-in as configured).
`sign_up_form`, `sign_up_screen`, `forgot_password`, `reset_password`,
`verify_email`, `sms_verification`, `verify_account` are **retired** in the
social redesign (pages.md C1 updates accordingly) — phone verification may
return later for designer KYC, which Paystack owns anyway (A-2).

## 6. Instrumentation & acceptance

Events: `auth_signin_completed`, `auth_signin_failed`, `consent_recorded{document}` (emitted by the consent endpoints, F1-5) — counters only, per the master registry.

- [x] Handoff replay is rejected with `handoff_invalid` (test with a reused code: `TestAReusedHandoffIsRefusedWithHandoffInvalid`)
- [x] Cookie requests from another origin are rejected (`TestCookieRequestAllowed`, `TestAuthenticateGuardsTheSessionCookie`: foreign origin, sibling subdomain, missing headers)
- [x] Sign-in works inside IG/webview browsers (full-page redirects only): checked by hand on 15 Dec 2026 (below)
- [x] Stub endpoints deleted; retired screens removed from the router (`TestTheRetiredAuthRoutesAreGone` in `api/common/internal/router/auth_routes_test.go`; the web has only `/signin` and `/auth/callback`, the phone router none of the retired screens)
- [x] Exactly one ACCOUNT row under concurrent first-login race (`TestConcurrentFirstSignInsMakeOneAccount`, Google and Apple)
- [x] An Apple token with a bad signature, wrong audience, expired or wrong nonce is rejected (`TestVerifyIDTokenRejects`, `TestAppleNativeRefusesAWrongAudience`, `TestAppleNativeRefusesAWrongNonce`, `TestAppleNativeRefusesAnExpiredToken`)
- [x] An emailed code works once, expires after 10 minutes and is spent after too many wrong tries (`TestEmailCodeSignInAndReplay`, `TestEmailCodeExpires`, `TestEmailCodeIsSpentAfterItsAttemptCap` in `service/signin_integration_test.go`)
- [x] Code requests are rate limited per address and per source (`TestEmailCodeRateLimits`, `TestEmailCodeRequesterDailyLimit`, `TestEmailCodeVerifyIsMeteredPerSourceAndOverall`)
- [x] Deleting the account revokes Apple first and a deleted account cannot sign in (`TestDeletionWaitsThirtyDaysThenRevokesAppleOnceAndPurges`, `TestSweepPurgesAppleAccountAndAFreshSignInStartsClean`, `TestEmailCodeSuspendedAccountCannotSignIn`)
- [x] The fixed review code opens only the marked review account, only after a code request, under the limits of any code (`TestReviewSignInFixedCodeWorksForNoOtherAddress`, `TestReviewSignInNeedsARequestWithItsBinding`, `TestReviewSignInTakesTheSameAttemptLimitsAndExpiry` in `service/review_signin_integration_test.go`)
- [x] The review account is a designer with no payout details, and every refused request or guess at its address is one audit line (`TestReviewAccountIsADesignerThatIsNeverPaid`, `TestReviewSignInWritesADistinctAuditLineForEveryUse`, `TestReviewSignInRefusedRequestsEachWriteOneLine`)

The Instagram webview check is by hand, on a phone, on the deployed staging site: open the site from a link in an Instagram DM or story so it loads in the in-app browser, then sign in with Google, with Apple and with an emailed code, and confirm each lands signed in with no popup and no blank page. Record the date, the Instagram and OS versions and the result under this item; no test stands in for it.

Recorded 15 Dec 2026, Samsung Galaxy S24 Ultra (SM-S928B), Android 17, Instagram 458.0.0.58.163, staging (v1.2.18), opened from a link in an Instagram DM so it loaded in Instagram's in-app browser. Google: Google's sign-in page loaded as a full page (no popup, no "browser not secure" block) and, after the password and 2-Step Verification, landed signed in. Apple: Apple's page loaded as a full page and landed signed in. Emailed code: the code arrived and Sign In landed signed in. No popup and no blank page on any of the three. The first Google attempt ended on "Sign-in was interrupted" because it started on staging.apparule.com while staging's Google and Apple callbacks are on apparule.cuesoft.io, so the sign-in state saved on the first host was not there on the second; started on apparule.cuesoft.io it worked. Production starts and ends on apparule.com.
