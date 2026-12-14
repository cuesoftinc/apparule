# Mobile Store Release

> For the person shipping the `prod` flavor of `mobile/flutter` to the App
> Store and Google Play. Every step is a `make` target run from the repo root
> on a Mac with Xcode; every credential comes from the environment, and none
> is ever written into the repo.

## 1. What a store build is

| Item         | Value                                                                                                                           |
| ------------ | ------------------------------------------------------------------------------------------------------------------------------- |
| App id       | `io.cuesoft.apparule` on both platforms (the `prod` flavor)                                                                     |
| Apple team   | `NRV8VYHXC8` (ruling C79), set in `ios/Flutter/prod.xcconfig`                                                                   |
| Backend      | `API_URL` in `env/prod.json`, `https://api.apparule.com`                                                                        |
| Version      | `version:` in `pubspec.yaml` (`MAJOR.MINOR.PATCH`)                                                                              |
| Build number | the commit count of the checkout (`git rev-list --count HEAD`), one rising number for both stores; `BUILD_NUMBER=` overrides it. The store workflows set 4000 plus their run number, above the 3504 uploaded from local builds, because main's squashed history counts lower |

`make mobile-store-env` writes `env/prod.json` with `API_URL` and
`APPARULE_PLAY_INTEGRITY_CLOUD_PROJECT_NUMBER`, and the Datadog RUM pair
`DD_APPLICATION_ID` and `DD_CLIENT_TOKEN` when both are known, and the Firebase
project values push needs (`FIREBASE_API_KEY`, `FIREBASE_PROJECT_ID`,
`FIREBASE_MESSAGING_SENDER_ID`, `FIREBASE_APP_ID_IOS`, `FIREBASE_APP_ID_ANDROID`);
the preflight refuses a store build missing any of them, since push would be off. The values live in
the Doppler project `apparule-mobile` (configs `stg` and `prd`), which holds only
public values (`DD_APPLICATION_ID`, `DD_CLIENT_TOKEN`, `DD_ENV`, `DD_SITE`) and no
server secret; cuesoft-iac writes it. The script reads each key by name with
`doppler secrets get <KEY> --project apparule-mobile --config prd --plain`
(`APPARULE_MOBILE_DOPPLER_CONFIG` picks the config; exported values win). A store
build never runs `doppler secrets download` or `doppler run`, and never reads
the `apparule` project, whose configs carry server secrets; a bundled secret in a
public app cannot be taken back. The app takes its environment from the flavor and
the default site, so only the id and token reach `env/prod.json`.
`make mobile-store-preflight` (run first by every build target) refuses, with
exit 3:

- an env file carrying a key outside the allowlist (the defines the app reads,
  classified in `tool/store/prod_env_policy.dart`: `DATABASE_URL`, `JWT_SECRET`
  or `DD_API_KEY` fail it), a dev-phone switch (`SOCIAL_FAKE`,
  `CAPTURE_PHOTOS`, `HIDE_SIGN_IN_PROVIDERS`, any `SAMPLE_*`), or a backend
  that is not an https origin (`tool/store/prod_env_policy.dart`);
- a store script that downloads or runs a whole Doppler config
  (`doppler secrets download`, `doppler run`);
- a screen, shell or route that imports `core/sample/`, or an API repository
  that answers a call from its fake (`tool/store/check_sample_reach.dart`).

The release iOS build also drops the local-network keys the dev flavor's LAN
API needs (`ios/strip_dev_plist_keys.sh`), and the archive step fails if they
remain or if the App Attest or Sign in with Apple entitlement is missing.

## 2. Credentials

| Name                                                                                                | What it is                                                                                                       | Used by                                   |
| --------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------- | ----------------------------------------- |
| `ASC_KEY_ID`, `ASC_ISSUER_ID`                                                                       | App Store Connect API key (Admin role, so Xcode can manage the distribution certificate and profile)             | `mobile-ios-archive`, `mobile-ios-upload` |
| `ASC_KEY_P8` or `ASC_KEY_PATH`                                                                      | that key's `.p8` text, or a path to it                                                                           | same                                      |
| `APPARULE_ANDROID_KEYSTORE_PATH` or `APPARULE_ANDROID_KEYSTORE_BASE64`                              | Apparule's own Android upload keystore                                                                           | `mobile-android-bundle`                   |
| `APPARULE_ANDROID_KEYSTORE_PASSWORD`, `APPARULE_ANDROID_KEY_ALIAS`, `APPARULE_ANDROID_KEY_PASSWORD` | its passwords and alias                                                                                          | same                                      |
| `ACCESS_TOKEN`, or `PLAY_SERVICE_ACCOUNT` and `GCLOUD_ACCOUNT`                                      | a Play publishing token, or the service account to mint one as (the signed-in account needs Token Creator on it) | `mobile-android-upload`                   |

Without the keystore variables a release build falls back to the debug key for
local runs; `mobile-android-bundle` refuses a bundle the debug key signed.

## 3. Ship

| Platform        | Command                                        | Result                                                                                    |
| --------------- | ---------------------------------------------- | ----------------------------------------------------------------------------------------- |
| iPhone and iPad | `make mobile-store-env mobile-ios-release`     | a signed archive, uploaded to App Store Connect; it appears in TestFlight once processed  |
| Android         | `make mobile-store-env mobile-android-release` | a signed bundle on the `internal` track as a draft (`TRACK=`, `RELEASE_STATUS=` override) |

### From GitHub Actions

Both stores can also be released from a manual run on `main`, which calls the same
`make` targets: `mobile-android-store.yml` (Actions, mobile-android-store, Run workflow;
pick the Play track and release status) and `mobile-ios-store.yml`. Each needs these
repository secrets and variables, created by the account owner and never by the workflow:

| Where                          | Name                                                                     | For                                                                                                                                                                                                               |
| ------------------------------ | ------------------------------------------------------------------------ | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Repository secrets             | `APPARULE_ANDROID_KEYSTORE_BASE64`, `APPARULE_ANDROID_KEYSTORE_PASSWORD` | the Android upload keystore                                                                                                                                                                                       |
| Repository secrets             | `APPARULE_ANDROID_KEY_ALIAS`, `APPARULE_ANDROID_KEY_PASSWORD`            | its alias and key password                                                                                                                                                                                        |
| Repository secret              | `ASC_KEY_P8`                                                             | the App Store Connect API key text                                                                                                                                                                                |
| Repository variables           | `ASC_KEY_ID`, `ASC_ISSUER_ID`                                            | that key's id and issuer                                                                                                                                                                                          |
| Production environment secrets | `PLAY_WORKLOAD_IDENTITY_PROVIDER`, `PLAY_SERVICE_ACCOUNT`                | written by cuesoft-iac: the Workload Identity provider that trusts this repo and the shared `cueprise-mobile-play@cuesoft-website.iam.gserviceaccount.com` account it impersonates (the Cueprise app uses it too) |
| Repository variables, optional | `DD_APPLICATION_ID`, `DD_CLIENT_TOKEN`                                   | public Datadog RUM values; RUM stays off without both                                                                                                                                                             |

Still the owner's: the Play Console account with the app created, the upload keystore
and its SHA-256 fingerprint registered, the service account invited to the console,
and the Apple Developer account with the `io.cuesoft.apparule` record.

Google Play takes only draft releases until the app is first published. If
the Play API cannot find the new app, upload the first bundle by hand in the
Play Console (Test and release, Internal testing, Create new release); the API
takes every one after it. Submitting for review stays a click in each console.
