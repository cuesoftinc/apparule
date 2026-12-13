# Contributing to Apparule

This page is the Apparule-specific start for a new contributor. The shared
rules (commit style, pull requests, review, conduct) are in
[CONTRIBUTING.md](https://github.com/cuesoftinc/apparule/blob/main/CONTRIBUTING.md); read them first, then use this page to find your way around the code.

## 1. A tour of the architecture

One product, one repository, eight services and two clients (`api/common` is the one the clients talk to). Every request a
person makes goes through `api/common`, the only service that talks to
Postgres.

| Part               | Language             | What it owns                                                                                           | Read first                                                                     |
| ------------------ | -------------------- | ------------------------------------------------------------------------------------------------------ | ------------------------------------------------------------------------------ |
| `api/common`       | Go                   | The product API, all data, sign-in, authorization, upload tickets, the outbox and the scheduled sweeps | [system-design.md](system-design.md) §4, [engineering.md](engineering.md)      |
| `api/uploads`      | Node (NestJS)        | The upload gateway: takes a ticketed upload, strips metadata, asks the gate, stores the file           | [flows/upload-gate.md](flows/upload-gate.md)                                   |
| `api/moderation`   | Python               | The classifier behind the upload gate (fashion only, safety)                                           | [flows/upload-gate.md](flows/upload-gate.md)                                   |
| `api/segmentation` | Python               | Capture quality checks and body measurements from two photos                                           | [capture-qc.md](capture-qc.md), [flows/vault.md](flows/vault.md)               |
| `api/commerce`     | Python               | Every payment decision, payouts, notification delivery                                                 | [order-lifecycle.md](order-lifecycle.md), [flows/request.md](flows/request.md) |
| `api/media`        | Python               | Video transcoding into streamable ladders; no public ingress, work arrives over Kafka                  | [social-contract.md](social-contract.md)                                       |
| `api/realtime`     | Node                 | A thin WebSocket gateway that forwards pointer-only pings to a connected account                       | [social-contract.md](social-contract.md)                                       |
| `api/tryon`        | Python               | Garments drafted from measurements, fitted on a 3D body, and Try On renders                            | [flows/designer.md](flows/designer.md) §6                                      |
| `web`              | TypeScript (Next.js) | Marketing site and dashboard                                                                           | [web-implementation.md](web-implementation.md)                                 |
| `mobile/flutter`   | Dart (Flutter)       | The primary app                                                                                        | [mobile-implementation.md](mobile-implementation.md)                           |

How they fit:

- Clients call `api/common` over HTTP. The contract is
  [api/openapi.yaml](api/openapi.yaml); [api.md](api.md) is the narrative.
- `common` signs an upload ticket; the client sends the file to `uploads` with
  it. The services after that talk over the shared Kafka lanes, passing
  pointers to files, never the files.
- `common` stores what the Python services decide and never makes an image or
  money decision itself.
- Errors use one envelope with stable snake_case codes
  ([engineering.md](engineering.md) §1).
- Tracing is Datadog ([engineering.md](engineering.md), Telemetry).

The map of what each doc covers is [overview.md](overview.md); the decisions
behind it are in [decisions.md](decisions.md).

## 2. Run one service

You do not need the whole stack to work on one service. Start the
infrastructure once, then the service you are changing, from the repository
root. Copy the root `.env` from `.env.example` first; [setup.md](setup.md)
lists the few values that matter locally.

```bash
make deps-up            # Postgres, Kafka, Redis and object storage from compose
make run-common         # api/common on :8080
make run-uploads        # api/uploads on :8082
make run-segmentation   # api/segmentation on :8081
make run-commerce       # api/commerce on :8083
make run-moderation     # api/moderation on :8084 (a deterministic fake under TEST_MODE)
make run-web            # web on :3000
make run-mobile         # the Flutter app
make help               # every target
```

The web app also runs with no backend at all. Set
`NEXT_PUBLIC_TEST_MODE=true` and it answers from its in-app mock server, which
covers every API the app calls. The Flutter app has matching fakes behind its
repositories. A change to an API needs the route, the OpenAPI entry, the web
mock route and the Flutter fake together.

## 3. Test commands per area

Run the commands for the area you changed before you open a pull request. Each
is a `make` target that runs from the repository root.

| Area               | Command                            | Notes                                                                                                                                   |
| ------------------ | ---------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------- |
| `api/common`       | `make verify-common`               | Includes the row-level security suite on an embedded Postgres; `make test-common-short` runs only the unit tests                        |
| API contract       | `make check-api-contract`          | Fails when a route in `router.go` and an operation in `docs/api/openapi.yaml` disagree; `make test-check-api-contract` is its self-test |
| `api/uploads`      | `make verify-uploads`              | Jest, lint and typecheck                                                                                                                |
| `api/realtime`     | `make verify-realtime`             | Jest, lint and typecheck                                                                                                                |
| `api/segmentation` | `make verify-segmentation`         | pytest and ruff                                                                                                                         |
| `api/commerce`     | `make verify-commerce`             | pytest and ruff                                                                                                                         |
| `api/moderation`   | `make verify-moderation`           | pytest and ruff                                                                                                                         |
| `api/media`        | `make verify-media`                | Needs ffmpeg                                                                                                                            |
| `web`              | `make verify-web`                  | Vitest; lint is `npm run lint` and types are `npm run typecheck` in `web`                                                               |
| `web` end to end   | `npm run test:e2e` in `web`        | Playwright; run it once your change is whole                                                                                            |
| `mobile/flutter`   | `flutter test` in `mobile/flutter` | Use the Flutter version pinned in `mobile/flutter/.fvmrc`                                                                               |
| Everything         | `make verify`                      | Slow; CI runs it for you on a pull request                                                                                              |

CI runs only the jobs your change touches, and the required check is `CI done`.
Format with the repository's own tools (`gofmt`, Prettier, `dart format`,
`ruff format`); CI fails on unformatted files.

## 4. Pick a good first issue

1. Open the [issues labelled `good first issue`](https://github.com/cuesoftinc/apparule/labels/good%20first%20issue).
   These are small, need no secrets and run locally.
2. Read its `size:` label. `size: S` is under a day, `size: M` one to three
   days. Start with an S in an area you know (`area: api`, `area: web`,
   `area: mobile`, `area: docs`, `area: tests`).
3. Read the issue's "Done when" list and the docs it names. Those lists are the
   acceptance test: your pull request should make each line true.
4. Skip anything labelled `core` (it needs maintainer context, cloud access or
   a product decision). `help wanted` issues are open to outside
   contributors and link the docs you need.
5. Comment on the issue that you are taking it, branch as
   `feature/<short-description>` or `bugfix/<short-description>`, and keep the
   pull request to one issue.

Two habits that make a first pull request go through quickly:

- Change the docs in the same pull request as the code. A route change updates
  `router.go`, `docs/api/openapi.yaml` and [api.md](api.md) together, and CI
  fails if the router and the spec disagree.
- Add a test next to the code you change, in the style of the file beside it.
  A new error code lands in the flow doc first, with a test that produces it
  ([engineering.md](engineering.md) §1).
