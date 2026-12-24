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
| Version      | `version:` in `pubspec.yaml` (`MAJOR.MINOR.PATCH`); `BUILD_NAME=` overrides it, and the store workflows set it from the release tag (`v1.2.13` ships as `1.2.13`) |
| Build number | locally, the commit count of the checkout (`git rev-list --count HEAD`); `BUILD_NUMBER=` overrides it. The store workflows set 4000 plus their own run number, above the 3504 (Play) and 3505 (TestFlight) uploaded from local builds; each store keeps its own rising sequence, and a re-run of a failed run reuses its number |

`make mobile-store-env` writes `env/prod.json` with `API_URL` and
`APPARULE_PLAY_INTEGRITY_CLOUD_PROJECT_NUMBER`, and the Datadog RUM pair
`DD_APPLICATION_ID` and `DD_CLIENT_TOKEN` when both are known, and the Firebase
project values push needs (`FIREBASE_API_KEY`, `FIREBASE_API_KEY_IOS`,
`FIREBASE_PROJECT_ID`, `FIREBASE_MESSAGING_SENDER_ID`, `FIREBASE_APP_ID_IOS`,
`FIREBASE_APP_ID_ANDROID`); the preflight refuses a store build missing any of
them, since push would be off. Each app registration has its own API key:
`FIREBASE_API_KEY` is the Android app's and `FIREBASE_API_KEY_IOS` the iOS
app's, both go in the file, and the app uses its platform's. The values live in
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
| `ASC_KEY_ID`, `ASC_ISSUER_ID`                                                                       | App Store Connect API key; it only authenticates the TestFlight upload                                           | `mobile-ios-upload`                       |
| `IOS_DISTRIBUTION_P12_BASE64`, `IOS_DISTRIBUTION_P12_PASSWORD`                                      | the team's Apple Distribution certificate and key (base64 `.p12`) and its password; stored, never minted per run | `mobile-ios-archive` (`ios_signing.sh`)   |
| `IOS_APP_STORE_PROFILE_BASE64`                                                                      | the "Apparule iOS App Store" profile for `io.cuesoft.apparule` (base64); renew before it expires                  | same                                      |
| `ASC_KEY_P8` or `ASC_KEY_PATH`                                                                      | that key's `.p8` text, or a path to it                                                                           | `mobile-ios-upload`                       |
| `APPARULE_ANDROID_KEYSTORE_PATH` or `APPARULE_ANDROID_KEYSTORE_BASE64`                              | Apparule's own Android upload keystore                                                                           | `mobile-android-bundle`                   |
| `APPARULE_ANDROID_KEYSTORE_PASSWORD`, `APPARULE_ANDROID_KEY_ALIAS`, `APPARULE_ANDROID_KEY_PASSWORD` | its passwords and alias                                                                                          | same                                      |
| `ACCESS_TOKEN`, or `PLAY_SERVICE_ACCOUNT` and `GCLOUD_ACCOUNT`                                      | a Play publishing token, or the service account to mint one as (the signed-in account needs Token Creator on it) | `mobile-android-upload`                   |

Without the keystore variables a release build falls back to the debug key for
local runs; `mobile-android-bundle` refuses a bundle the debug key signed.

iOS signs manually with the stored certificate and profile. Cloud-managed signing
(`-allowProvisioningUpdates`) mints a new Apple Development certificate on every
ephemeral runner until the team reaches Apple's certificate cap, after which every
release fails; `make check-ios-signing` fails the build if it comes back.

## 3. Ship

| Platform        | Command                                        | Result                                                                                    |
| --------------- | ---------------------------------------------- | ----------------------------------------------------------------------------------------- |
| iPhone and iPad | `make mobile-store-env mobile-ios-release`     | a signed archive, uploaded to App Store Connect; it appears in TestFlight once processed  |
| Android         | `make mobile-store-env mobile-android-release` | a signed bundle on the `internal` track as a draft (`TRACK=`, `RELEASE_STATUS=` override) |

### From GitHub Actions

There is no manual run. Publishing a `vX.Y.Z` release (never a draft or prerelease;
only the `release-owners` team can create `v*` tags) starts both store workflows,
which call the same `make` targets on the release commit:

| Workflow                   | Result                                                                                       |
| -------------------------- | -------------------------------------------------------------------------------------------- |
| `mobile-android-store.yml` | the signed bundle released to the Google Play `production` track as `completed`              |
| `mobile-ios-store.yml`     | the signed archive uploaded to App Store Connect; it appears in TestFlight once processed     |

Each names the build after the release (`v1.2.13` ships as `1.2.13`). Each first gates
the tag (`assert-production-release.sh`: the release event, `vX.Y.Z`, a commit of `main`).

**A release is server only unless it says otherwise.** The apps ship only when the release
notes hold the line `Apps: ship` on its own (`release-apps.sh`). Without it, both workflows
build nothing and show the job `mobile · Android release skipped` (or the iOS one) with the
reason "a server-only release". If the release event can't be read, the job fails and
nothing is built. So a server-only release is published as usual, and an app release adds
`Apps: ship` to its notes before publishing (the event keeps the notes as published, so
adding the line later does not ship that release).

A release that ships then compares itself with the newest earlier published release whose
run of the same workflow ran its upload job to success (`release-changes.sh`, `SHIPPED_JOB`),
read from the runs and never from the notes. A server-only release uploaded nothing, so it is
never that base, and app changes it carried go with the next app release. Add `Apps: ship`
before publishing: editing the notes of a published release ships nothing; publish a new
release instead. The marker counts only once, outside code fences; a second `Apps:` line
(such as `Apps: no`) makes the release server only. When nothing under `mobile/` or the two
store workflows changed, it builds nothing and shows the same skipped job; with no such earlier release it builds.
When the app did change, nothing is built or uploaded until the job `mobile · Android needs both phone journeys
passed on this app` (or the iOS one) finds a successful `mobile-journey.yml` run on a commit with the release's exact
`mobile/` tree whose Android and iOS reports both show at least 13 steps `PASS`, none `FAIL` or `NOT RUN` (a pass that used the driver's one connect retry counts, and the job says so)
(`release-journeys.sh`). It fails closed: a missing or expired report (they are kept 7 days), a short report or a different
`mobile/` tree refuses the upload. The journey runs on every `chore/release-*` push, so let both phones pass on the release
pull request before publishing the release; a release whose journey has not passed fails its store jobs, and Google Play and
TestFlight get nothing.
Once both phones pass on that `mobile/` tree, re-run the store workflow's failed jobs: the gate reads the runs afresh and
the upload goes ahead with no new tag. Only the two store uploads wait on the journey; `release-production.yml` (API and
website) never does.
`make check-production-release` fails the build if either workflow gains a manual or any
other trigger, builds without reading the `Apps: ship` marker, lets the release job run without the journeys job, checks out anything but the gated release commit, or reads a store secret
outside its one job in the `Store` environment.

Both build jobs run in the `Store` environment, which admits only `v*` tags. cuesoft-iac
declares it (the apparule stack) and writes every secret in it. Doppler `apparule` `ci`
is not synced to GitHub; the stack publishes only named keys from it, the store keys into
`Store` alone, so no repository secret carries them:

| Where                     | Name                                                                                                                                          | For                                                                                                                         |
| ------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------- |
| Store environment secrets | `APPARULE_ANDROID_KEYSTORE_BASE64`, `APPARULE_ANDROID_KEYSTORE_PASSWORD`, `APPARULE_ANDROID_KEY_ALIAS`, `APPARULE_ANDROID_KEY_PASSWORD`         | the Android upload keystore, its passwords and alias, from Doppler `apparule` `ci`                                          |
| Store environment secrets | `ASC_KEY_P8`, `ASC_KEY_ID`, `ASC_ISSUER_ID`                                                                                                   | the App Store Connect API key text, its id and issuer, from Doppler `apparule` `ci`                                         |
| Store environment secrets | `PLAY_WORKLOAD_IDENTITY_PROVIDER`, `PLAY_SERVICE_ACCOUNT`                                                                                     | the Workload Identity provider that trusts this repo and the `apparule-mobile-play@apparule-website.iam.gserviceaccount.com` account it impersonates |
| Repository variables      | `FIREBASE_API_KEY` (Android), `FIREBASE_API_KEY_IOS`, `FIREBASE_PROJECT_ID`, `FIREBASE_MESSAGING_SENDER_ID`, `FIREBASE_APP_ID_IOS`, `FIREBASE_APP_ID_ANDROID` | public push values; the build is refused without them. The app uses its platform's API key |
| Repository variables      | `DD_APPLICATION_ID`, `DD_CLIENT_TOKEN`                                                                                                        | public Datadog RUM values, optional; RUM stays off without both                                                             |

Still the owner's: the Play Console account with the app created, the upload keystore
and its SHA-256 fingerprint registered, the service account invited to the console,
and the Apple Developer account with the `io.cuesoft.apparule` record.

Google Play takes only draft releases until the app is first published, so the
workflow's `completed` production release needs the app published (and the Play
Console declarations, such as photo and video permissions, accepted) first. If
the Play API cannot find the new app, upload the first bundle by hand in the
Play Console (Test and release, Internal testing, Create new release); the API
takes every one after it. Submitting for review stays a click in each console.
