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
| Backend      | `API_URL` in `env/prod.json`, `https://apparule.cuesoft.io` until the commercial site exists                                    |
| Version      | `version:` in `pubspec.yaml` (`MAJOR.MINOR.PATCH`)                                                                              |
| Build number | the commit count of the checkout (`git rev-list --count HEAD`), one rising number for both stores; `BUILD_NUMBER=` overrides it |

`make mobile-store-env` writes `env/prod.json` with exactly two keys,
`API_URL` and `APPARULE_PLAY_INTEGRITY_CLOUD_PROJECT_NUMBER`.
`make mobile-store-preflight` (run first by every build target) refuses, with
exit 3:

- an env file carrying any other key, a dev-phone switch (`SOCIAL_FAKE`,
  `CAPTURE_PHOTOS`, `HIDE_SIGN_IN_PROVIDERS`, any `SAMPLE_*`), or a backend
  that is not an https origin (`tool/store/prod_env_policy.dart`);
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

Google Play takes only draft releases until the app is first published. If
the Play API cannot find the new app, upload the first bundle by hand in the
Play Console (Test and release, Internal testing, Create new release); the API
takes every one after it. Submitting for review stays a click in each console.
