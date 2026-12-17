# Deployment — Cloud Contract

> Implements decision X-3 for the ratified system design (S-1…S-15,
> system-design.md §10). The step-by-step for an account owner is the
> [deploy runbook](deploy-runbook.md). Cloud deploys follow proven
> patterns; provisioning goes through the **infrastructure-as-code** Pulumi stack, > never ad-hoc gcloud. Self-hosting via `deploy/` (compose/helm/terraform)
> shares only images.

## 1. Topology

| Surface | Runs on | Provisioned by |
| --- | --- | --- |
| `api/common` (Go) | Cloud Run service `apparule-api-common` (the sweeps are its `/internal/jobs/<name>` routes) | infrastructure-as-code stack, your GCP project, `us-central1` |
| `api/uploads` (Node) | Cloud Run service `apparule-api-uploads` | infrastructure-as-code stack |
| `api/segmentation` (Python) | Cloud Run service `apparule-api-segmentation` | infrastructure-as-code stack |
| `api/commerce` (Python) | Cloud Run service `apparule-api-commerce` | infrastructure-as-code stack |
| `api/moderation` (Python) | Cloud Run service `apparule-api-moderation`, authenticated only, no ingress; called only by `api/uploads` | infrastructure-as-code stack |
| `web` (Next.js) | **Firebase App Hosting** | App Hosting backend |
| Postgres, Valkey | a managed Postgres instance and a managed Valkey instance (database `apparule`; keys `apparule:*`) | infrastructure-as-code |
| Kafka | a shared managed Kafka service (X-11); three lanes; SASL user `apparule` with topic ACLs | infrastructure-as-code; a sibling product keeps it awake |
| Object storage | your storage bucket, prefix `apparule/stg/`; media by signed URL | infrastructure-as-code |
| `mobile/flutter` | App/Play stores | out of band |

Each service has its `run.app` URL, `https://<service>-<project-number>.us-central1.run.app`.
The web proxies `/api/v1/*` to `api/common` (uploads to `api/uploads`); there
is no load balancer. Paystack posts to `api/common`'s `/webhooks/payments`.
`segmentation` and `commerce` accept only authenticated calls (the settle
calls carry a Cloud Run ID token).

## 2. Provisioning (infrastructure-as-code)

- **Pulumi, bun runtime**; state in a GCS state bucket;
  per-product stack (`Pulumi.<product>.yaml`).
- Cloud Run services instantiate the shared Cloud Run service
  module; the GitHub→GCP deploy identity uses **Workload Identity
  Federation** — no service-account keys in GitHub.
- One service account per service (`apparule-common`, `apparule-uploads`,
  `apparule-segmentation`, `apparule-commerce`), each limited to its
  prefixes of the shared bucket (S-11): `uploads` creates objects in `tmp/`
  only; `segmentation` reads `tmp/` and `compute/` and writes `compute/`;
  `commerce` reads and writes `compute/`; `common` reads and writes
  everything under `apparule/stg/` and signs URLs
  (`roles/iam.serviceAccountTokenCreator` on itself). No object is public:
  media is served by signed URLs.
- Bucket lifecycle: delete `apparule/stg/tmp/` and `compute/` objects after
  1 day.
- Postgres: the `apparule` database and user on the managed Postgres instance,
  a **non-superuser** role, so row-level security applies (superusers bypass
  it).
- Valkey: the `apparule` user on the managed Valkey instance, allowed keys
  `apparule:*` only (`REDIS_KEY_PREFIX`, default `apparule`).
- Kafka: the `apparule` SASL user with topic ACLs (read and write) on the
  three `cuelabs.*` lanes; consumer groups `apparule-common`,
  `apparule-segmentation`, `apparule-commerce`. If the free plan refuses
  SASL, client certificates take its place.
- Cloud Scheduler: `apparule-captures`, `apparule-orders`,
  `apparule-reconcile`, `apparule-retention` POST
  `/internal/jobs/<name>` on `apparule-api-common` with an OIDC token
  (audience the service URL, invoker `scheduler-invoker@<project-id>.iam.gserviceaccount.com`),
  created paused until the handlers are deployed.
- GitHub: the `Sandbox` environment of `cuesoftinc/apparule` gets the
  variables `GCP_PROJECT_ID`, `GCP_REGION`, `GCP_WORKLOAD_IDENTITY_PROVIDER`
  and `GCP_DEPLOY_SERVICE_ACCOUNT`; the `Production` environment, made by the
  cuesoft-iac apparule stack for project `apparule-website`, gets the same four
  plus `FIREBASE_APPHOSTING_BACKEND_ID` and `FIREBASE_PROJECT_ID`, and admits
  only `main` and tags `v[0-9]*.[0-9]*.[0-9]*`.
- Secrets flow from **your secrets manager** (project `apparule`, config `stg`) into Cloud
  Run env; the repo's `.env.example` files document every name, your secrets manager owns
  the values.

## 3. CI/CD (GitHub Actions)

| Workflow | Trigger | Does |
| --- | --- | --- |
| `build-and-test.yml` | PRs **and** push to `main` (skipped by `gate · tested tree` when the pushed tree already passed on its PR) | per service: Go vet + tests (with a Postgres service for the RLS suite), uploads typecheck/lint/test/build, ruff + pytest for segmentation, moderation and commerce, web and mobile gates — **no deploy, no image push** (X-6) |
| `release.yml` | **push to `main` touching `api/**`, `web/**` or `docs/api/openapi.yaml`, or a manual run from `main`** (a merge carrying `[skip ci]` starts nothing) | builds every image (segmentation with `WITH_ANNY=true`, so it carries the Anny fit, its pinned weights and its model cache) and pushes it to the project's Artifact Registry (tag: the 12 character sha) as the `Sandbox` environment through WIF, then points the Cloud Run services at each **digest** there, `apparule-api-tryon` first and Ready before `common` (common names the worker's stock clothing in each portrait it asks for; `check-production-release.sh` holds both release workflows to this order); each build also pushes the image to Docker Hub (`cuesoft/apparule-*`, tags: sha, `latest`) in the same step, when the Docker Hub login worked, so Hub holds the same digest and nothing is read back out of Artifact Registry (a copy from it on a runner is internet egress billed to the project); a separate best-effort job tags the retagged services on Docker Hub from Docker Hub itself and copies from Artifact Registry only an image whose Docker Hub push failed, and none of it fails or blocks the release; fails unless every new revision is Ready and `common` answers `/ready`; then runs the smoke journey (one capture started and deleted, one feed read, signed in as the store review account from the service's own review settings, no stored token) and, on any failure from the first deploy statement on, puts every service back on the digest, `DD_VERSION` and commit it ran before and fails the run; then records the digest each service runs, read back from Cloud Run, as the artifact `staging-digests`. It also builds and pushes `cuesoft/apparule-web` (tags: sha, `latest`; no TEST_MODE), which only the self-hosted chart and compose read; the hosted web app rides App Hosting. It also builds `cuesoft/apparule-api-{media,tryon}` and deploys `apparule-api-media`, `apparule-api-tryon` and `apparule-api-live-provider` (the common image's `/app/liveprovider`) when the stack declares them in the project, and skips them until then (`deploy-if-exists.sh`); `api/realtime` has no code here, so nothing builds it. Production promotes the same optional services only when staging ran them |
| `release-images.yml` | **a published release of a tag `vX.Y.Z` on a commit of `main`** | from `main`'s scripts, builds nothing and deploys nothing: tags the digests the staging run recorded, and the web image of the tested commit, `X.Y.Z` on Docker Hub (`cuesoft/apparule-api-*`, `cuesoft/apparule-web`), best effort (Docker Hub rate limits the shared login; the job never fails the workflow); refuses a version tag that already holds another digest. The release commit also bumps `version` and `appVersion` in `deploy/helm/Chart.yaml` to `X.Y.Z` (`make check-helm` fails a chart older than the newest CHANGELOG release) |
| `release-production.yml` | **a published release of a tag `vX.Y.Z` on a commit of `main`** (never a draft, prerelease, push, pull request or dispatch) | from `main`'s scripts, never the tag's, and signing in only after the gate: in the `Production` environment promotes the digests the staging run recorded (no rebuild) by copying them from the staging project's Artifact Registry into the `apparule-website` one (no Docker Hub), points the five Cloud Run services at them with `DD_VERSION=vX.Y.Z`, and fails unless every new revision is Ready, takes all traffic, runs that digest with zero minimum instances and `common` answers `/ready`; then rolls the web backend `apparule-website` out from the release commit and fails unless that rollout succeeded, takes all traffic and the site answers; when nothing under `api/`, `web/`, `docs/api/openapi.yaml`, `.github/scripts/` or the workflow changed since the last release that deployed, it deploys nothing and shows the job `production · deploy skipped, API and web unchanged` with the reason in a notice ([runbook §8.1](deploy-runbook.md#81-production-release-release-productionyml)) |

**Gating (X-6):** two environments. Staging (`stg`, the sandbox project): a
merge to `main` that touches `api/**` deploys the API services there; review
and merge rights on `main` are the gate, the deploy job runs in the `Sandbox`
environment, which holds the WIF variables, and images carry the commit sha and
`latest`. Production (`prd`, project `apparule-website`): only a published
`vX.Y.Z` release on `main` deploys, from the `Production` environment, and only
the digests staging recorded running; the job refuses any other event, ref or
project, and `make check-production-release` fails the build if the workflow
could run from anything else, ran a script from the tag's tree, signed in
before its gate, or if another workflow declares an environment but `Sandbox`
(the two store workflows excepted, which may use only `Store`, and only on a release tag).
The staging web keeps App Hosting rollouts from `main`; the production web
backend keeps rollouts disabled and rolls only from the release workflow.

Two hard-won rules, non-negotiable:

1. **Deploy by digest from Artifact Registry, never by tag and never from
   Docker Hub** — Cloud Run pulls Docker Hub images through the `mirror.gcr.io`
   cache, which has served stale manifests for tags and lagged fresh digests
   (616 retried deploys, each after a revision that could not pull its image,
   in 31 of the 41 release runs from 27 Oct to 7 Dec 2026, counted over all
   55 attempts including re-runs). The release builds push each image
   to `<region>-docker.pkg.dev/<project>/cuesoft` (Docker Hub, rate limited at
   429 on the org's shared login, is a best-effort copy only), the deploy job
   proves the registry serves each digest and its linux/amd64 image, and only
   then deploys it; production copies the same digests from the staging
   project's repository with a Cloud Build in the same region (`COPY_VIA=cloud-build`, run as the dedicated `apparule-image-copy` account), so no layer crosses the internet;
   `make check-deploy-registry` and `make test-deploy-scripts` fail the build
   otherwise, and `make check-deploy-registry` also fails when the segmentation
   image is built without `WITH_ANNY=true`. A push or copy that cannot land (no repository, or no write access for
   the deploy account) stops the release before the first deploy, so every
   service keeps its serving revision.
2. **WIF only** (`google-github-actions/auth`) — no JSON keys.

## 4. Runtime contract (Cloud Run) **[Decided]**

| Service | CPU / mem | Concurrency | Instances | CPU allocation | Ingress |
| --- | --- | --- | --- | --- | --- |
| api/common | 1 vCPU / 512 MiB | 80 | 0–2 | request | all, no IAM check (the app checks session tokens, webhook signatures and the scheduler token) |
| api/uploads | 1 vCPU / 1 GiB | 20 | 0–5 | request | all, no IAM check (auth is the upload ticket) |
| api/segmentation | 2 vCPU / 2 GiB | 2 | 0–2 | request | all, authenticated only (invoker `apparule-common`) |
| api/commerce | 1 vCPU / 512 MiB | 80 | 0–2 | request | all, authenticated only (invoker `apparule-common`) |

**Scale to zero** (S-9 as amended, shared-messaging.md): every service runs
at min 0 on request-based CPU, with no always-on instance, worker pool or
Cloud Run job. An instance has CPU only while it serves a request, so nothing
runs after a response: no background publisher, consumer loop or timer
(S-14). Work happens inside a request instead:

- `common` publishes the outbox rows a request created before it answers
  (writes, webhooks, and reads that queued rows), then settles the service
  that consumes them.
- Settling is `POST /internal/settle` on the consumer, answered only after it
  has drained its consumer group within its budget (`caught_up` says whether it
  finished). `common` settles `segmentation` or `commerce`; `uploads` settles
  `common` after each upload. Base URLs come from `WAKE_<TARGET>_URL`; a call
  waits at most 25 s (uploads: 30 s). A target that is still starting does not
  answer in that time, and the design relies on Cloud Run finishing a request
  after its caller gave up, so a call that was sent and timed out is logged as
  `settle dispatched` (information); a call that could not be sent (including
  a failed ID token fetch) is `settle failed` (warning). That Cloud Run keeps
  running the request is observed, not a documented guarantee: on staging on
  5 Dec 2026 `common` gave up on a cold `commerce` after 25 s (05:15:32Z; the
  event this code logs as `settle dispatched`) and `commerce`'s request log
  shows that request finishing with 200 after 104.5 s (`settled` at
  05:16:52Z); none of the apparule services has a 499 in 30 days of request
  logs. `segmentation` does not rely on it for a cold start: on Cloud Run it
  drains its consumer group (up to 60 s) before it opens its port, while the
  start still has CPU, so the capture whose settle started it is measured by
  the start itself; its start-up probe waits up to 600 s (`startupSeconds` in
  the IaC stack). A drain fetches up to 500 records at a time: other products'
  records on the shared lanes are skipped and committed together, and each of
  the service's own is committed as soon as it is handled, so a backlog costs a
  broker round trip per batch, not per record.
- `common` keeps in the outbox (`settled_at`) which published rows a settle has
  covered: an answer with `caught_up` after the rows were published covers
  them. Every settle pass ends by settling again the target of any row still
  uncovered 45 s after it was published (`settling again what no settle has
  confirmed`), and warns `published rows still unhandled` for rows uncovered
  after 10 minutes. The record is in Postgres, so it survives `common` scaling
  to zero. The pass reserves the last 10 s of its budget for this recheck, so a
  deep backlog cannot starve it. A pass runs for every upload (uploads settles
  `common`) and for every `captures` run, so the durable retry waits for the
  next of those: about a minute where `captures` runs every minute, and up to
  15 minutes on staging, where it runs at `*/15`.
- `POST /internal/settle` on `common` drains its own consumers, publishes the
  outbox and settles downstream, for up to four rounds in 40 s, so the
  results a settle caused are handled in the same call. It runs to its budget
  even when the caller stops waiting.
- The `captures` job (and `payments`, where it is scheduled) runs a settle
  after its work, so work stuck anywhere drains at the next pass. On staging
  Cloud Scheduler gives each job a 60 s attempt deadline and runs `captures`
  at `*/15`, `orders` at `0 * * * *` and `reconcile` at `15 * * * *`; there is
  no `payments` job there.
- `commerce`, `segmentation`, `media` and `tryon` reach the Kafka brokers through a small gate
  (`kafka/startup.py`, `worker/startup.py` in `tryon`): Direct VPC egress through Cloud NAT can delay the
  first connections of a new instance by a minute or more, and an unanswered
  connect holds one of the instance's NAT ports (64 by default) for about 30 s
  (`tcpTransitoryIdleTimeoutSec` 30 on `static-egress-us-central1`). Before
  the first connect to a host the gate probes it with 1 s TCP connects. At
  most one probe or connect to a host is outstanding, and after each failed
  attempt the next waits 0.5, 1, 2, then 4 s. Every aiokafka connect goes
  through it, including the ones to the brokers the cluster advertises after
  the bootstrap. The bound is per host, and the gate probes every bootstrap
  host: N hosts hold N times it (staging has one). Worst case, 8 ports per
  host are held in the first 30 s and 6 in each 30 s after. A refused connect
  frees its port at once, so it costs only its attempts: at most 10 attempts in
  30 s (at 0, 0.5, 1.5, 3.5 and 7.5 s, then every 4 s), 16 % of the 64 per
  host, each free again at once. A probe that answered holds one more port
  for 120 s (`tcpTimeWaitTimeoutSec`) once per host, and so does every connect
  that completes TCP and then fails (TLS, SASL or API version error): with the
  4 s backoff about 30 such ports are held at once per host.
  `uploads` (kafkajs) has no gate: its client waits 10 s per connect (the
  library default is 1 s) and logs `kafka connected` with the time taken.
- `realtime` (ioredis) probes Redis with 1 s TCP connects before it connects (`src/startup.ts`), waiting 0.5, 1, 2,
  then 4 s after each failed probe for up to 150 s, and only then connects both clients (10 s connect timeout,
  the same backoff between retries; the old 5 s ended a connect before the SYN retransmit at 7 s). A lost connect
  before the first `ready` and inside those 150 s logs `redis connecting` at info; `redis error` at warn is for
  anything later or any error from Redis itself. It logs `redis network ready` and `redis connected` with the time
  taken. `common` (go-redis) connects on first use and showed no cold-start connect error in the logs of 3 to 10 Dec.
- A probe that answered does not carry the next connect: on 26 of 54
  commerce cold starts (5 to 7 Dec 2026) the first connect after it lost its
  first packets for 1.3 to 31.4 s, and 5 connects waited out the whole 40 s
  `request_timeout_ms` and failed. The gate abandons a connect after 2 s, then
  4 s, then 8 s and dials a fresh socket after the backoff, without another
  probe, until the 40 s have passed: one call starts at most 5 connects (at 0,
  2.5, 7.5, 17.5 and 29.5 s once the probe answered). A connect lost at its
  SYN holds its port until 30 s after its last SYN (37 s at most), so at most
  6 ports per host are held at once with the answered probe; if every one
  completes TCP and is then lost (TLS or SASL), each holds 120 s and the
  150 s startup starts at most 14 in any 120 s, 15 ports with the probe, under
  the 30 above. Each connect is cut to the time left in the 40 s. When a call
  gives up, aiokafka logs the gate's reason in one of two lines: a bootstrap
  connect logs `Unable connect to "<host>:<port>": <reason>` and a connect to
  an advertised broker logs `Unable connect to node with id N: <reason>`. The
  reason is `<host>:<port> did not answer` when no probe answered, otherwise
  `<host>:<port> answered a probe S s ago, but N connects were lost in 40000 ms`,
  where S counts from the probe that answered, which stays answered for the
  life of the process (a call that gives up hours after the cold start says
  so). After a rollout count both lines with the Cloud Logging query
  `resource.type="cloud_run_revision" AND
  resource.labels.service_name=("apparule-api-commerce" OR "apparule-api-segmentation")
  AND jsonPayload.message:"Unable connect to"`. Startup gives up after 150 s.
- `commerce` sends the push summary of a closed social window inside a settle
  (or when the next social notification arrives), not on a timer.

`segmentation` and `commerce` check the caller themselves (`INTERNAL_AUDIENCE`,
their own URL; `INTERNAL_INVOKERS`, `common`'s service account; 503 when either
is unset). `common` accepts the scheduler's invoker and `SETTLE_INVOKERS`
(the uploads and segmentation accounts) with audience `SCHEDULER_AUDIENCE`:
`segmentation` settles `common` after each capture result (`WAKE_COMMON_URL`),
so a fit that outlasts common's own settle is read at once, not at the next
captures pass, whose sweep would fail the session first after 180 s. Compose and Helm run
every service all the time (no `K_SERVICE`): their publisher and consumers loop
and no settle is issued.

Cloud Scheduler POSTs `/internal/jobs/<name>` on `apparule-api-common` with
an OIDC token. The handler checks the audience (`SCHEDULER_AUDIENCE`, the
service URL) and the invoker (`SCHEDULER_INVOKER_EMAIL`) and answers 401, 403
or, when either is unset, 503.

| Job | Schedule |
| --- | --- |
| `captures` | every minute (staging: every 15 minutes) |
| `orders` | hourly |
| `reconcile` | hourly |
| `retention` | daily |

- Rollback: redeploy the previous image digest (recorded in the release run);
  `gcloud run services update-traffic` to the prior revision is the fast
  path. A broken release is rolled back before any forward fix.
- Web env: `API_URL` and `UPLOADS_URL` are server-side and read per request.

### 4.1 Stripe Connect payouts

Designers outside Paystack's countries are paid by Stripe Connect Express (`api/common` `internal/service/connect.go`; countries in `internal/payroute/payroute.go`).

- **Countries.** The list is Stripe's own for a US platform (the `get-requirement-selections-for-platform-country` endpoint behind <https://docs.stripe.com/connect/required-verification-information>, read 9 Dec 2026): every country whose Express accounts can request `transfers` under the recipient service agreement, plus the US and Gibraltar under the full agreement. Nigeria is Paystack's and is never in it. Re-read the endpoint when Stripe adds countries and update `payroute.go`.
- **Agreement.** `STRIPE_CONNECT_RECIPIENT_AGREEMENT=true` is required in production: a US platform pays accounts abroad only under the recipient agreement. The US and Gibraltar accounts are opened under the full agreement whatever the flag says.
- **Payouts on.** `account.updated` (and the studio's own read when a designer comes back from onboarding) stores the state; the first time it becomes `active` the designer gets a `payout_ready` notification in the app, a push, and an email (commerce `notify`, `EMAILED`). The Payouts switch in notification settings gates it.
- **Dashboard.** `POST /designer/payout-account/connect/dashboard` returns a one-time Express dashboard link; `409 connect_not_started` before an account exists, `409 dashboard_unavailable` while Stripe will not issue one (onboarding unfinished).
- **Account deletion.** The daily retention sweep closes the designer's Stripe account before it purges the Apparule account (after the 30-day grace, with no order or payout in flight): an empty account is deleted (`DELETE /v1/accounts/{id}`), one Stripe will not delete is rejected (`reason=other`), and one that holds funds is let go (the reference is dropped and Stripe pays the balance out to the designer's bank on its own schedule). If Stripe cannot be reached the account stays pending, the sweep reports `accounts wait on their Stripe account closing`, and the next run retries. Counts: `connect_deleted`, `connect_rejected`, `connect_detached`, `connect_absent`, `connect_held`.
- **Shared Stripe account.** Cueprise uses the same Stripe account, so deleting or rejecting a connected account touches only the account whose id Apparule stored; never run a bulk close from the Stripe dashboard on accounts whose `metadata[designer_id]` is missing.

## 5. Self-host

`make up` runs the whole stack on compose (system-design.md §10.2):
Postgres 18 with the non-superuser app role, Kafka 4 (KRaft) with the three
lanes, Redis, SeaweedFS for S3, the four
services, a sweep loop, and the web. The Helm chart (`deploy/helm`) deploys
the same images with per-service secrets, the sweeps as CronJobs, and an
optional API ingress host; Terraform installs the chart. Without Paystack
keys, `commerce` runs notify-only.
