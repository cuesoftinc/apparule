# Env files (gitignored)

Secrets reach the app via `--dart-define-from-file=env/<flavor>.json`,
generated from your own secrets (mobile-implementation.md §2, X-5). Two
flavors (M-7 in decisions.md): `env/dev.json` configures the `dev` flavor
(fake repositories, local development), and `env/prod.json` configures the
`prod` flavor (the deployed environment). Generate each by exporting the
matching secrets set from your secrets manager as a flat JSON object of
`KEY: value` pairs. The JSON files are never committed, only this README is
tracked.

The first consumer is `API_URL` (`apiAuthRepositoryOverride()`): the origin
that serves `/api/v1`, with no path and no trailing slash. It must be the
same host as the API's `GOOGLE_REDIRECT_URI`, so the sign-in state cookie set
when the browser tab opens reaches the Google callback.

Keys the prod flavor file carries:

- `API_URL`: the origin that serves `/api/v1`.
- `APPARULE_PLAY_INTEGRITY_CLOUD_PROJECT_NUMBER`: `761227574628`, the number of
  the Google Cloud project `cuesoft-website` that the Play Console links
  `io.cuesoft.apparule` to. It is not a secret; without it Android sends no
  proof.

- `DD_CLIENT_TOKEN` and `DD_APPLICATION_ID` (optional): the client token and
  application id of the `apparule-mobile` RUM application, written by the IaC to
  the Doppler project `apparule-mobile` (public values only; `make
  mobile-store-env` reads each key with `doppler secrets get`). The client token is public by design. With either missing the app
  sends no RUM, crash or trace data. The dev flavor reports as `staging`, prod
  as `production`. Release builds upload their symbols with
  `tool/upload_datadog_symbols.sh <version>`.

- `FIREBASE_API_KEY`, `FIREBASE_PROJECT_ID`, `FIREBASE_MESSAGING_SENDER_ID`,
  `FIREBASE_APP_ID_IOS` and `FIREBASE_APP_ID_ANDROID` (required in the prod flavor): the public
  values of the flavor's Firebase project, read from its app registrations in
  the Firebase console. With the key, the project, the sender and the
  platform's app id set, the app registers the phone for push; with any
  missing, push is off for that platform, and a store build refuses to build. `make mobile-store-env` reads each
  key from the Doppler project `apparule-mobile` like the Datadog pair.
  `FIREBASE_API_KEY` is the API key of the platform being built: each app
  registration has its own key. The Android store build takes the repository
  variable `FIREBASE_API_KEY`; the iOS store build takes `FIREBASE_API_KEY_IOS`
  and writes it as `FIREBASE_API_KEY`. A local iOS build exports the iOS key
  (the iOS app's settings in the Firebase console) as `FIREBASE_API_KEY` before
  `make mobile-store-env` (an exported value wins over Doppler, which holds the
  Android key).

The prod entrypoint (`lib/main.dart`) runs the real API auth repository, so a
prod build made without `API_URL` cannot sign anyone in.

A store build's `env/prod.json` comes from `make mobile-store-env` and holds
only keys on the store allowlist; `make mobile-store-preflight` refuses any
other (docs/mobile-release.md).
