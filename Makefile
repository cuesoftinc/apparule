# CueLABS™ standard Makefile — compose-driven local development + terraform deploy.
# Run `make help` to list targets.
.DEFAULT_GOAL := help

DEPS   ?= postgres kafka kafka-init redis seaweedfs
KEY_ID ?= $(shell date +%Y-%m)
JOB    ?= captures
DEPLOYED_REF ?= origin/main

# LIVE_PUBLIC_HOST is where a phone reaches MediaMTX (RTMP 1935, HLS 8888) on this machine; compose reads it from the environment.
# Image builds fetch the private Cuesoft observability libraries with this token (compose build secrets gh_token and node_auth_token).
export GH_PACKAGES_TOKEN ?= $(shell gh auth token 2>/dev/null)
export NODE_AUTH_TOKEN ?= $(GH_PACKAGES_TOKEN)

export LIVE_PUBLIC_HOST ?= $(shell ipconfig getifaddr en0 2>/dev/null || echo localhost)

# seed-local reaches the compose stack through its published ports; SEED_HOST is where phones reach this machine.
SEED_HOST         ?= $(shell ipconfig getifaddr en0 2>/dev/null || hostname -I 2>/dev/null | cut -d' ' -f1)
# Stripe's hosted Checkout and Paystack's payout calls emulated: every order and ad currency pays on a phone and payouts release.
STRIPE_EMULATED = PAYSTACK_CURRENCIES=XOF STRIPE_SECRET_KEY=sk_test_local STRIPE_WEBHOOK_SECRET=whsec_local STRIPE_API_BASE=http://stripe-emulator:8091 COMMERCE_PAYSTACK_SECRET_KEY=sk_test_local PAYSTACK_BASE_URL=http://paystack-emulator:8092 STRIPE_EMULATOR_URL=http://$$(ipconfig getifaddr en0):8091
export SEED_DATABASE_URL ?= postgres://apparule_app:apparule_app@localhost:5432/apparule?sslmode=disable
SEED_DETECT       ?= 1
# The seed photographs are about 66 MB, so they stay out of git: seed-images copies them from SEED_IMAGES_SRC.
SEED_IMAGES_DIR   ?= $(CURDIR)/dev/seed/images
SEED_IMAGES_SRC   ?= $(HOME)/work/apparule-seed-intl/images
# The seed clips (9:16, 720p, at most 20 s) become HLS ladders by seed-reels; seed-local uploads them with the Reels and stories.
SEED_REELS_DIR    ?= $(CURDIR)/dev/seed/reels
SEED_REELS_SRC    ?= $(HOME)/work/apparule-seed-intl/reels
# <post key>.glb and .json of the seed posts that have a 3D garment (api/tryon/README.md); Try On is on for those posts.
SEED_GARMENTS_DIR ?= $(HOME)/work/tryon-g3d/seed-garments
# seed-sandbox and seed-sandbox-remove plan unless CONFIRM=sandbox; DATABASE_URL and STORAGE_* come from Doppler apparule/stg (ruling C76).
SEED_SANDBOX_ENV = SEED_TARGET=sandbox SEED_GCP_PROJECT=sandbox-e306a SEED_IMAGES_DIR='$(SEED_IMAGES_DIR)' SEED_GARMENTS_DIR='$(SEED_GARMENTS_DIR)' SEED_REELS_DIR='$(SEED_REELS_DIR)' \
	SEED_MODE=$(if $(filter sandbox,$(CONFIRM)),write,dry-run) $(if $(filter sandbox,$(CONFIRM)),SEED_CONFIRM=write-sandbox-e306a)
.PHONY: help selfhost-up helm-selfhost apple-issuer up down build rebuild logs ps restart clean iap-storekit iap-sync iap-status local-env mint-session test-compose tf-init tf-plan tf-apply tf-destroy \
        test-ads-redis seed-images seed-reels-fetch seed-reels seed-local seed-sandbox seed-sandbox-remove review-account-production post-tags-backfill garment3d-backfill gen-currencies check-currencies email-header email-golden deps-up ticketkey run-common jobs sandbox-migrate-preflight run-uploads run-moderation run-moderation-model up-moderation-model up-measure up-stripe-emulator run-segmentation run-commerce run-web run-mobile brand-assets store-graphics mobile-store-env mobile-store-preflight mobile-ios-archive mobile-ios-upload mobile-ios-release mobile-android-bundle mobile-android-upload mobile-android-release mobile-datadog-symbols og og-check runway-poster runway-scrub runway-film landing-media-upload ankara-print \
        test-common-short check-dd-version check-observability check-python-telemetry-parity check-deploy-registry check-apt-retry test-deploy-scripts check-production-release test-production-release-scripts check-secret-args check-dependabot-pat check-ios-signing test-credential-scripts check-prod-settings test-check-prod-settings check-api-contract test-check-api-contract check-api-test-jobs test-check-api-test-jobs check-skipped-needs check-public-host test-public-host-check check-never-log test-never-log-check check-env-reads test-env-reads-check test-dependency-audit audit-go audit-pip audit-npm verify verify-common verify-uploads verify-realtime check-video-sandbox seccomp-profile check-seccomp-profile check-helm check-decode-memory gate-time-image gate-time-clips measure-gate-time verify-moderation verify-segmentation verify-commerce verify-media check-video-pipeline verify-web \
        benchmark benchmark-synth benchmark-test golden-qc anny-fit-features anny-fit-train anny-fit-figure anny-fit-probe \
        body3d-assets body3d-export body3d-sample body3d-review verify-body3d \
        dataset-validation dataset-validation-fast dataset-validation-report dataset-validation-photos \
        measurement-retape measurement-refit measurement-accuracy-predict measurement-accuracy

IAP_PY ?= python3

help: ## List available targets
	@grep -E '^[a-zA-Z0-9_-]+:.*## .*$$' $(MAKEFILE_LIST) | sort | awk 'BEGIN{FS=":.*## "};{printf "  \033[36m%-20s\033[0m %s\n", $$1, $$2}'

up: ## Build and start the full stack (detached)
	docker compose up --build -d

selfhost-up: local-env ## Start the whole stack from the published images: no build, no GitHub token. Needs BREVO_API_KEY and BREVO_FROM_EMAIL, or APPARULE_TRIAL=1 (docs/setup.md)
	@mail=$$(sh deploy/selfhost-mail.sh .env) || exit 2; \
	if [ "$$mail" = real ]; then export MAIL_LOG_ONLY=; else export MAIL_LOG_ONLY=true; fi; \
	docker compose pull && docker compose up -d --no-build
	@echo "selfhost-up: web http://localhost:3000, API http://localhost:8080/health (docker compose ps; make down to stop)"

helm-selfhost: ## Install the chart on the cluster kubectl points at, with in-cluster dependencies and random secrets if missing. Needs BREVO_API_KEY and BREVO_FROM_EMAIL, or APPARULE_TRIAL=1 (docs/setup.md)
	sh deploy/helm/selfhost.sh

down: ## Stop and remove the stack
	docker compose down

build: ## Build all service images
	docker compose build

rebuild: ## Rebuild images from scratch (no cache)
	docker compose build --no-cache

logs: ## Follow logs from all services
	docker compose logs -f

ps: ## Show service status
	docker compose ps

restart: ## Restart all services
	docker compose restart

clean: ## Stop the stack and remove volumes + orphans
	docker compose down -v --remove-orphans

seed-images: ## Copy the generated seed photographs into dev/seed/images (SEED_IMAGES_SRC=<folder>; not in git)
	@test -d '$(SEED_IMAGES_SRC)' || { echo "seed-images: $(SEED_IMAGES_SRC) not found; set SEED_IMAGES_SRC" >&2; exit 2; }
	scripts/seed-images.sh '$(SEED_IMAGES_SRC)' '$(SEED_IMAGES_DIR)'

seed-reels-fetch: ## Download and cut the stock seed clips listed in reel_sources.json into SEED_REELS_SRC (needs ffmpeg and node; originals deleted)
	node scripts/seed-reels-fetch.mjs api/common/internal/localseed/reel_sources.json '$(SEED_REELS_SRC)'

seed-reels: ## Build the seed Reels' HLS ladders into dev/seed/reels (SEED_REELS_SRC=<folder>; needs ffmpeg; not in git)
	@test -d '$(SEED_REELS_SRC)' || { echo "seed-reels: $(SEED_REELS_SRC) not found; set SEED_REELS_SRC" >&2; exit 2; }
	scripts/seed-reels.sh '$(SEED_REELS_SRC)' '$(SEED_REELS_DIR)'

local-env: ## Write .env from .env.example with generated session secrets and placeholder Google values (leaves an existing .env alone)
	@if [ -f .env ]; then echo ".env exists; left as it is"; else \
		cp .env.example .env; \
		for k in JWT_SECRET SESSION_SECRET; do v=$$(openssl rand -base64 48 | tr -d '\n/+='); awk -v k=$$k -v v=$$v 'BEGIN{FS=OFS="="} $$1==k{$$2=v} {print}' .env > .env.tmp && mv .env.tmp .env; done; \
		for k in GOOGLE_CLIENT_ID GOOGLE_CLIENT_SECRET; do awk -v k=$$k 'BEGIN{FS=OFS="="} $$1==k && $$2==""{$$2="local-not-set"} {print}' .env > .env.tmp && mv .env.tmp .env; done; \
		echo "wrote .env: secrets generated; set GOOGLE_CLIENT_ID and GOOGLE_CLIENT_SECRET to a Google OAuth web client to sign in with Google"; fi

mint-session: ## Print a signed-in session for a local test account: make mint-session EMAIL=ada@example.test [DESIGNER=1 [COUNTRY=US]] (local stack only; a designer is in NG unless COUNTRY says)
	@test -n "$(EMAIL)" || { echo "mint-session: set EMAIL=<address>" >&2; exit 2; }
	@cd api/common && MINT_SESSION_CONFIRM=local-test DATABASE_URL="$$SEED_DATABASE_URL" JWT_SECRET="$$JWT_SECRET" go run ./cmd/mintsession -email '$(EMAIL)' $(if $(DESIGNER),-designer $(if $(COUNTRY),-country $(COUNTRY)))

test-compose: ## Run the compose journey (mock against the stack) on a running stack with the Stripe emulator; needs JWT_SECRET in the environment
	@env | grep -q '^JWT_SECRET=.' || { echo "test-compose: export JWT_SECRET (the stack's)" >&2; exit 2; }
	CUSTOMER_TOKEN=$$($(MAKE) -s --no-print-directory mint-session EMAIL=journey-customer@apparule.test | jq -r .access_token) \
	DESIGNER_TOKEN=$$($(MAKE) -s --no-print-directory mint-session EMAIL=journey-designer@apparule.test DESIGNER=1 COUNTRY=US | jq -r .access_token) \
	sh -c 'cd web && npx playwright test -c playwright.compose.config.ts'

seed-local: ## Fill the running local stack with the international synthetic seed: designers, shoppers, posts, orders (local only; safe to rerun)
	@test -d '$(SEED_IMAGES_DIR)/posts' || { echo "seed-local: no photographs in $(SEED_IMAGES_DIR); run make seed-images" >&2; exit 2; }
	@test -n "$(SEED_HOST)" || { echo "seed-local: set SEED_HOST to this machine's LAN address" >&2; exit 2; }
	cd api/common && SEED_TARGET=local DATABASE_URL="$$SEED_DATABASE_URL" STORAGE_DRIVER=s3 \
		STORAGE_BUCKET=apparule-local STORAGE_PREFIX=apparule/local STORAGE_ENDPOINT=localhost:8333 \
		STORAGE_ACCESS_KEY=minioadmin STORAGE_SECRET_KEY=minioadmin SEED_MEDIA_BASE_URL=http://$(SEED_HOST):8333 \
		SEED_IMAGES_DIR='$(SEED_IMAGES_DIR)' SEED_GARMENTS_DIR='$(SEED_GARMENTS_DIR)' SEED_REELS_DIR='$(SEED_REELS_DIR)' SEED_DETECT_ACCOUNTS=$(SEED_DETECT) go run ./cmd/seedlocal
	@docker compose exec -T common printenv STORAGE_ENDPOINT 2>/dev/null | grep -qx '$(SEED_HOST):8333' || \
		echo "seed-local: phones load post images from the API's STORAGE_ENDPOINT; set STORAGE_ENDPOINT=$(SEED_HOST):8333 in .env and run: docker compose up -d common"

seed-sandbox: ## Plan the international seed on the sandbox; CONFIRM=sandbox writes it (needs doppler and Google credentials; docs/deploy-runbook.md)
	@test -d '$(SEED_IMAGES_DIR)/posts' || { echo "seed-sandbox: no photographs in $(SEED_IMAGES_DIR); run make seed-images" >&2; exit 2; }
	cd api/common && doppler run --project apparule --config stg -- env $(SEED_SANDBOX_ENV) go run ./cmd/seedlocal

seed-sandbox-remove: ## Plan removing exactly the seed accounts and their content from the sandbox; CONFIRM=sandbox deletes them
	cd api/common && doppler run --project apparule --config stg -- env $(SEED_SANDBOX_ENV) SEED_ACTION=remove go run ./cmd/seedlocal

review-account-production: ## Plan the store review account on production; CONFIRM=production writes it (needs doppler; docs/deploy-runbook.md 10.1)
	cd api/common && doppler run --project apparule --config prd -- env REVIEW_GCP_PROJECT=apparule-website REVIEW_MODE=$(if $(filter production,$(CONFIRM)),write,dry-run) $(if $(filter production,$(CONFIRM)),REVIEW_CONFIRM=write-production-apparule-website) go run -trimpath ./cmd/reviewaccount

POST_TAGS_WRITE = $(if $(filter production,$(ENV)),$(filter production,$(CONFIRM)),$(filter staging,$(CONFIRM)))

post-tags-backfill: ## Count the posts with no audience tag on staging (dry run); CONFIRM=staging queues them, ENV=production CONFIRM=production on production, REQUEUE=1 also retries the ones tagging left without an audience; a write then runs the captures job so the tagging starts at once (needs doppler and gcloud; docs/deploy-runbook.md 10)
	cd api/common && doppler run --project apparule --config $(GARMENT3D_ENV) -- env POST_TAGS_BACKFILL=$(if $(POST_TAGS_WRITE),$(if $(REQUEUE),requeue,write),dry-run) go run -trimpath ./cmd/jobs post_tags_backfill
	$(if $(POST_TAGS_WRITE),timeout 120 gcloud scheduler jobs run apparule-captures --project $(GARMENT3D_PROJECT) --location us-central1)

GARMENT3D_ENV = $(if $(filter production,$(ENV)),prd,stg)
GARMENT3D_PROJECT = $(if $(filter production,$(ENV)),apparule-website,sandbox-e306a)

garment3d-backfill: ## Queue the 3D garment of every published photo post that has none, then publish the requests and wake the try on worker (scripts/wake-tryon.sh, common's service account by impersonation): staging by default, ENV=production CONFIRM=production for production, REQUEUE=queued also sends again the requests still open, REQUEUE=failed the failed ones too and REQUEUE=ready every garment, ready ones included (a redrape after a garment pipeline fix) (needs doppler and gcloud; docs/deploy-runbook.md 10)
	@test '$(ENV)' != production -o '$(CONFIRM)' = production || { echo "garment3d-backfill: ENV=production also needs CONFIRM=production" >&2; exit 2; }
	@case '$(REQUEUE)' in ''|queued|failed|ready) ;; *) echo "garment3d-backfill: REQUEUE is queued, failed or ready" >&2; exit 2;; esac
	cd api/common && doppler run --project apparule --config $(GARMENT3D_ENV) -- env $(if $(REQUEUE),GARMENT3D_BACKFILL_REQUEUE=$(REQUEUE)) go run -trimpath ./cmd/jobs garment3d_backfill
	timeout 120 gcloud scheduler jobs run apparule-captures --project $(GARMENT3D_PROJECT) --location us-central1
	sleep 30
	scripts/wake-tryon.sh $(GARMENT3D_PROJECT)

gen-currencies: ## Regenerate the web and Flutter currency tables and the golden cases from api/common/contract/currency/currencies.json
	node scripts/gen-currencies.mjs
	cd web && npx prettier --write src/lib/currencies.generated.ts
	cd mobile/flutter && dart format lib/src/core/utils/currencies.g.dart

check-currencies: gen-currencies ## Fail when the generated currency tables or golden cases differ from the canonical table
	git diff --exit-code -- web/src/lib/currencies.generated.ts mobile/flutter/lib/src/core/utils/currencies.g.dart api/common/contract/currency/golden.json

tf-init: ## Init terraform (deploy/terraform)
	terraform -chdir=deploy/terraform init

tf-plan: tf-init ## Preview the Kubernetes deployment
	terraform -chdir=deploy/terraform plan

tf-apply: tf-init ## Deploy the helm chart to the kubeconfig cluster
	terraform -chdir=deploy/terraform apply

tf-destroy: ## Tear down the deployed release
	terraform -chdir=deploy/terraform destroy

deps-up: ## Start only the infrastructure (Postgres, Kafka, Redis, S3) from compose
	docker compose up $(DEPS)

api/%/.env:
	cp api/$*/.env.example $@

ticketkey: ## Generate an upload-ticket key pair: make ticketkey KEY_ID=2026-10
	cd api/common && go run ./cmd/ticketkey "$(KEY_ID)"

run-common: api/common/.env ## Run api/common natively on :8080
	cd api/common && go run ./cmd/server

apple-issuer: ## Run the test-only local Apple on :9099 and print the APPLE_* settings to point api/common at it
	cd api/common && go run ./cmd/appleissuer

jobs: api/common/.env ## Run one api/common sweep: make jobs JOB=captures|orders|payments|retention|reconcile|migrate
	cd api/common && go run ./cmd/jobs "$(JOB)"

sandbox-migrate-preflight: ## Read-only: applied against pending migrations on the sandbox DB, refuses on a file that differs from DEPLOYED_REF (default origin/main)
	DEPLOYED_REF="$(DEPLOYED_REF)" doppler run -p apparule -c stg -- scripts/sandbox-migrate-preflight.sh

run-uploads: api/uploads/.env ## Run api/uploads natively on :8082
	cd api/uploads && npm ci && npm run dev

run-moderation: api/moderation/.env ## Run api/moderation natively on :8084
	cd api/moderation && pip install -r requirements-dev.txt && uvicorn app.main:app --port 8084

run-segmentation: api/segmentation/.env ## Run api/segmentation natively on :8081
	cd api/segmentation && pip install -r requirements-dev.txt && uvicorn app.main:app --port 8081

run-commerce: api/commerce/.env ## Run api/commerce natively on :8083
	cd api/commerce && pip install -r requirements-dev.txt && uvicorn app.main:app --port 8083

run-web: ## Run the web app natively on :3000
	cd web && npm install && npm run dev

og: ## Render both link cards (public/og-image*.png) in the landing's fonts and round button with web/tools/og-card
	cd web/tools/og-card && npm ci && npm run og

og-check: ## Fail when a link card is not what web/tools/og-card renders from its config
	cd web/tools/og-card && npm ci && npm run og:check

email-header: ## Redraw the email header bands (web/public/email) from the wordmark; needs web/node_modules
	cd web && node scripts/generate-email-header.mjs

email-golden: ## Rewrite the golden emails (api/common/contract/email/golden) from fixtures.json; api/commerce's tests then must pass unchanged
	cd api/common && go test -trimpath ./contract/email -update

WALKER_PY   ?= python

WALKER_SRC  ?= $(CURDIR)/web/public/landing/runway/runway-720p.mp4

runway-poster: ## Write the hero film's poster, the runway clip's first frame as an AV1 still (ffmpeg with libsvtav1)
	ffmpeg -v error -y -i $(WALKER_SRC) -frames:v 1 -c:v libsvtav1 -crf 16 -preset 2 -pix_fmt yuv420p web/public/landing/runway/runway-first.avif

runway-scrub: ## Build the Runway Walk scrub copies from the walk's master (a keyframe every 6th frame, mp4 and webm: with RUNWAY_MODE=wide 720p and 1080p, with RUNWAY_MODE=crop the centre 9:16 of a 16:9 master at 480, 720 and 1080 wide, RUNWAY_MODE=portrait the same from a 9:16 master) and its poster from RUNWAY_SRC into RUNWAY_OUT (needs ffmpeg with libx264, libvpx-vp9 and libsvtav1)
	sh web/scripts/runway-scrub.sh '$(or $(RUNWAY_SRC),web/public/landing/runway/runway-720p.mp4)' '$(or $(RUNWAY_OUT),web/public/landing/runway/runway-scrub)' '$(or $(RUNWAY_MODE),wide)'

runway-film: ## Build the hero film's files (1080p, 720p and 480p mp4, 480p webm) and its poster from its 9:16 master RUNWAY_SRC (needs ffmpeg with libx264, libvpx-vp9 and libsvtav1)
	sh web/scripts/runway-film.sh '$(RUNWAY_SRC)' '$(or $(RUNWAY_OUT),web/public/landing/runway/runway)' '$(or $(RUNWAY_POSTER),web/public/landing/runway/hero-walk-first.avif)'

landing-media-upload: ## Upload landing media files to an R2 media bucket (LANDING_MEDIA_BUCKET=apparule-media-staging or apparule-media, LANDING_MEDIA_FILES=<files>); needs CLOUDFLARE_API_TOKEN (doppler run -p cuesoft-iac -c ci)
	sh web/scripts/upload-landing-media.sh '$(LANDING_MEDIA_BUCKET)' $(LANDING_MEDIA_FILES)

ankara-print: ## Redraw the blue and orange Ankara fan print on the garment scene dress (WALKER_PY with numpy and cv2)
	$(WALKER_PY) web/scripts/ankara-print/make_print.py web/public/landing/models/ankara-print.webp

run-mobile: ## Run the Flutter app
	cd mobile/flutter && flutter pub get && flutter run

brand-assets: ## Redraw the app icons from the brand sources: mobile PNGs and the iOS icon bundle from assets/brand/src/mark.svg, the dark iOS icon from assets/brand/src/mark-dark.svg, web icon.svg, favicon and apple-touch icon from public/brand/mark.svg (NODE_PATH=<web/node_modules> in a worktree without one)
	cd mobile/flutter && node tool/gen_brand_assets.mjs && node tool/build_icon_bundle.mjs
	cd web && node scripts/generate-brand-assets.mjs

store-graphics: ## Redraw the store icons and the Play feature graphic from the Figma frame and the landing HERO (NODE_PATH=<web/node_modules> in a worktree without one)
	cd mobile/flutter && node tool/gen_store_graphics.mjs

# Store releases of the prod flavor (docs/mobile-release.md); every credential comes from the environment.
MOBILE_STORE = cd mobile/flutter && FLUTTER=$(FLUTTER) DART=$(DART)
FLUTTER ?= flutter
DART    ?= dart

mobile-store-env: ## Write mobile/flutter/env/prod.json for a store build (API_URL from STORE_API_URL, default the production API)
	$(MOBILE_STORE) tool/store/write_prod_env.sh

mobile-store-preflight: ## Refuse a store build whose env carries dev switches or whose code shows sample data on prod paths (exit 3)
	$(MOBILE_STORE) tool/store/preflight.sh

iap-storekit: ## Write mobile/flutter/ios/Products.storekit from api/common/internal/iap/tiers.json
	python3 mobile/flutter/tool/store/asc_iap.py storekit

iap-sync: ## Create and price the promotion consumables in App Store Connect (doppler run --project apparule --config ci --; SCREENSHOT=path.png)
	$(IAP_PY) mobile/flutter/tool/store/asc_iap.py sync $(if $(SCREENSHOT),--screenshot $(SCREENSHOT))

iap-status: ## Read the promotion consumables back from App Store Connect (doppler run --project apparule --config ci --)
	$(IAP_PY) mobile/flutter/tool/store/asc_iap.py status

mobile-ios-archive: ## Signed prod iOS archive under team NRV8VYHXC8 (ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8 or ASC_KEY_PATH)
	$(MOBILE_STORE) tool/store/ios_release.sh archive

mobile-ios-upload: ## Upload the prod iOS archive to App Store Connect for TestFlight (same App Store Connect key)
	$(MOBILE_STORE) tool/store/ios_release.sh upload

mobile-android-bundle: ## Prod Android app bundle signed with the upload key (APPARULE_ANDROID_KEYSTORE_PATH or _BASE64, _PASSWORD, APPARULE_ANDROID_KEY_ALIAS, APPARULE_ANDROID_KEY_PASSWORD)
	$(MOBILE_STORE) tool/store/android_release.sh bundle

mobile-android-upload: ## Release the prod bundle to Google Play (TRACK=internal, RELEASE_STATUS=draft; ACCESS_TOKEN or PLAY_SERVICE_ACCOUNT and GCLOUD_ACCOUNT)
	$(MOBILE_STORE) tool/store/android_release.sh upload

mobile-datadog-symbols: ## Upload the prod build's Dart symbols, Android mapping and iOS dSYMs to Datadog (VERSION=<pubspec x.y.z>; DD_API_KEY from Doppler)
	$(MOBILE_STORE) tool/upload_datadog_symbols.sh $(VERSION)

mobile-ios-release: mobile-ios-archive mobile-ios-upload ## Archive and upload the prod iOS app in one go

mobile-android-release: mobile-android-bundle mobile-android-upload ## Build and release the prod Android bundle in one go

verify: verify-common verify-uploads verify-realtime verify-moderation verify-segmentation verify-commerce verify-media verify-web ## Run every service's tests and checks

check-dd-version: ## Fail when a Cloud Run deploy statement does not set DD_VERSION
	@scripts/check-dd-version.sh

check-observability: ## Fail when a service is not wired to Datadog: serverless-init, exact ddtrace and library pins, obs.Init
	@scripts/check-observability.sh



check-python-telemetry-parity: ## Fail when the Python services' telemetry modules differ or miss the shared log contract fixtures
	@api/common/contract/observability/check-python-telemetry-parity.sh

check-deploy-registry: ## Fail when a Cloud Run deploy pulls from anywhere but Artifact Registry by digest, retries a missing image, or segmentation is built without the Anny fit
	@scripts/check-deploy-registry.sh

check-apt-retry: ## Fail (exit 3) when a Dockerfile or CI script installs system packages without the bounded retry loop (scripts/apt-install.sh is the runner helper)
	@python3 scripts/check-apt-retry.py
	@python3 scripts/check-apt-retry.py --self-test

test-deploy-scripts: ## Run the Artifact Registry copy and deploy retry scripts against stub docker and gcloud
	@scripts/test-deploy-scripts.sh

check-production-release: ## Fail when a production deploy can run from anything but a vX.Y.Z release on main, runs the tag's scripts, signs in before its gate, or skips the web
	@scripts/check-production-release.sh



test-production-release-scripts: ## Run the production gate, staging-digest, web rollout and read-back scripts against stub gh, docker, gcloud, curl and npx
	@scripts/test-production-release-scripts.sh
	@scripts/test-check-production-release.sh
	@scripts/test-release-journeys.sh
	@scripts/test-release-apps.sh

check-prod-settings: ## Fail (exit 3) when Doppler apparule/prd lacks a setting name that stg holds and the code reads (names only; needs doppler login)
	@.github/scripts/check-prod-settings.sh

test-check-prod-settings: ## Run the production settings gate against fixture name lists; it fails when a name the code reads leaves prd
	@scripts/test-check-prod-settings.sh

check-api-contract: ## Fail (exit 3) when a route api/common serves and an operation docs/api/openapi.yaml documents differ
	@python3 scripts/check-api-contract.py

test-check-api-contract: ## Run check-api-contract's self-test: each way of disagreeing must fail it
	@python3 scripts/check-api-contract.py --self-test

check-api-test-jobs: ## Fail (exit 3) when a service under api/ has a project but no build-and-test.yml job that runs its tests
	@python3 scripts/check-api-test-jobs.py

test-check-api-test-jobs: ## Run check-api-test-jobs's self-test: each way of leaving a service untested must fail it
	@python3 scripts/check-api-test-jobs.py --self-test

check-skipped-needs: ## Fail (exit 3) when a build-and-test job below the push-only gate has no status function, so pull requests skip it
	@scripts/check-skipped-needs.py --self-test
	@scripts/check-skipped-needs.py

check-ios-signing: ## Fail (exit 3) when the iOS store release can sign through cloud-managed signing, which mints a certificate per run until Apple's cap
	@scripts/check-ios-signing.sh

check-dependabot-pat: ## Fail (exit 3) when a workflow can read GH_PACKAGES_TOKEN, held here for Dependabot registries only
	@scripts/check-dependabot-pat.sh --self-test
	@scripts/check-dependabot-pat.sh

check-secret-args: ## Fail (exit 3) when a script, Makefile, workflow or process call in JS, TS, Python or Dart passes a token, password or key as a command argument
	@python3 scripts/check-secret-args.py

test-credential-scripts: ## Run the Play upload and migration preflight against stub curl, gcloud and psql; no secret reaches an argument
	@scripts/test-credential-scripts.sh

check-public-host: ## Fail (exit 3) when a user-facing string or link in mobile/flutter/lib, web/src or api names apparule.cuesoft.io, not apparule.com
	@python3 scripts/check-public-host.py

test-public-host-check: ## Plant apparule.cuesoft.io in each scanned tree and require check-public-host to catch it
	@python3 scripts/check-public-host.py --self-test

check-env-reads: ## Fail (exit 3) when a service reads an env name deploy/service-env-reads.json does not list
	@python3 scripts/check-env-reads.py

test-env-reads-check: ## Plant an env read, then require the check to fail on it
	@python3 scripts/check-env-reads.py --self-test

check-never-log: ## Fail (exit 3) when a Go, Python or TypeScript log call passes a field scripts/never-log.txt lists (allowlist: scripts/never-log-allowlist.txt)
	@python3 scripts/check-never-log.py


audit-go: ## Fail on a known vulnerability the api/common code reaches (govulncheck; AUDIT_REPORT_ONLY=true only warns)
	@python3 scripts/check-dependency-audit.py go api/common

audit-pip: ## Fail on a known vulnerability in a Python service's requirements (pip-audit; AUDIT_REPORT_ONLY=true only warns)
	@python3 scripts/check-dependency-audit.py pip api/commerce/requirements.txt api/moderation/requirements.txt api/segmentation/requirements.txt api/media/requirements.txt api/tryon/requirements-worker.txt

audit-npm: ## Fail on a high or critical advisory in web, uploads or realtime production dependencies (AUDIT_REPORT_ONLY=true only warns)
	@python3 scripts/check-dependency-audit.py npm web api/uploads api/realtime

test-dependency-audit: ## Run the npm, pip-audit and govulncheck parsers, the acceptances and the empty reads on canned output (offline)
	@python3 scripts/check-dependency-audit.py --self-test

test-never-log-check: ## Plant a never-log line in Go, Python and TypeScript, then require the check to fail on each, and the allowlist to hold
	@python3 scripts/check-never-log.py --self-test


verify-common: ## Test api/common (includes the RLS suite on an embedded Postgres)
	cd api/common && go test ./...

test-ads-redis: ## Run the ad counters and the serving path on a throwaway Redis (the tests skip without TEST_REDIS_ADDR)
	@id=$$(docker run -d --rm -p 127.0.0.1:0:6379 redis:7-alpine) && trap "docker rm -f $$id >/dev/null" EXIT && sleep 2 && \
	  addr=127.0.0.1:$$(docker port $$id 6379/tcp | head -1 | sed 's/.*://') && \
	  cd api/common && TEST_REDIS_ADDR=$$addr go test ./internal/ads ./internal/service -run 'TestRedisCounters|TestAdsServeCountAndFlushOnRedis' -count=1

test-common-short: ## Run only api/common's unit tests
	cd api/common && go test -short ./...

verify-uploads: ## Test, lint and typecheck api/uploads
	cd api/uploads && npm test && npm run lint && npm run typecheck

verify-realtime: ## Test, lint and typecheck api/realtime
	cd api/realtime && npm test && npm run lint && npm run typecheck

# The video sandbox (bubblewrap) runs in a container that has Docker's default seccomp profile plus five calls, all capabilities dropped,
# no privilege gain and its system paths masked. On a Linux host with AppArmor, Docker's default AppArmor profile also denies the
# mounts bubblewrap makes: pass SANDBOX_APPARMOR=unconfined there (CI does).
SANDBOX_PROFILE  := deploy/helm/files/seccomp/apparule-uploads-bwrap.json
SANDBOX_APPARMOR ?= docker-default
SANDBOX_IMAGE    := apparule-uploads-sandbox-check
SANDBOX_RUN      := docker run --rm --cap-drop ALL --security-opt no-new-privileges --security-opt apparmor=$(SANDBOX_APPARMOR) -v "$(CURDIR)/api/uploads/scripts:/check:ro"

check-video-sandbox: ## Build the api/uploads image; run a real sandboxed re-encode and the confinement checks under the custom seccomp profile, and show Docker's default profile fails closed
	docker build --secret id=node_auth_token,env=NODE_AUTH_TOKEN --target runner -f api/uploads/Dockerfile -t $(SANDBOX_IMAGE) .
	$(SANDBOX_RUN) --security-opt seccomp=$(SANDBOX_PROFILE) $(SANDBOX_IMAGE) node /check/video-sandbox-check.mjs
	$(SANDBOX_RUN) $(SANDBOX_IMAGE) node /check/video-sandbox-check.mjs --expect-unavailable

seccomp-profile: ## Rebuild the uploads seccomp profile from the pinned Docker default profile
	python3 scripts/seccomp-profile.py write $(SANDBOX_PROFILE)

check-seccomp-profile: ## Fail unless the committed uploads seccomp profile is the pinned Docker default plus the five calls
	python3 scripts/seccomp-profile.py check $(SANDBOX_PROFILE)

check-helm: ## Lint and render the chart with values.yaml, values-local.yaml and the sandbox overlay, and prove it refuses to render the uploads sandbox without user namespaces
	sh deploy/helm/check.sh

run-moderation-model: api/moderation/.env ## Run api/moderation natively with the real fashion classifier (downloads about 2 GB of weights on first start)
	cd api/moderation && pip install -r requirements-dev.txt -r requirements-model.txt && CLASSIFIER=classifier.siglip:create TEST_MODE=false uvicorn app.main:app --port 8084

up-moderation-model: ## Start the full stack with the real fashion classifier in the moderation image
	CLASSIFIER=classifier.siglip:create MODERATION_TEST_MODE=false MODERATION_WITH_MODEL=true docker compose up --build -d

up-measure: ## Start the full stack with the Anny fit measuring captures and Stripe's hosted Checkout emulated (orders and ads pay on a phone)
	$(STRIPE_EMULATED) SEGMENTATION_WITH_ANNY=true MEASURE_METHOD=anny_fit_v1 docker compose --profile stripe-emulator up --build -d

up-stripe-emulator: up-measure ## Same as up-measure (the name the ads and orders docs use)

# The moderation image without the model (the decode child never loads it). DECODE_PLATFORM=linux/amd64 runs it emulated on an arm64 machine.
DECODE_IMAGE    := apparule-moderation-decode-check
DECODE_PLATFORM ?=
DECODE_PLATFORM_FLAG = $(if $(DECODE_PLATFORM),--platform $(DECODE_PLATFORM))

check-decode-memory: ## Build the api/moderation image; fail when the longest clip the gate accepts needs over 85% of the decode child's 1.5 GiB address-space cap
	docker build $(DECODE_PLATFORM_FLAG) --build-arg WITH_MODEL=false -f api/moderation/Dockerfile -t $(DECODE_IMAGE) .
	docker run --rm $(DECODE_PLATFORM_FLAG) $(DECODE_IMAGE) python scripts/measure_decode_memory.py --percent 85

# The gate's time on the deploy's limits (2 CPU, 2 GiB, MODEL_THREADS=2) with the real model, on the x86-64 host the figures are for;
# MODEL_SECONDS_PER_FRAME and the frame budgets (docs/flows/upload-gate.md section 7) come from it. GATE_TIME_CLIPS is NAME:SECONDS
# (the names are the CLIPS table of api/moderation/scripts/measure_gate_time.py); PIN is the CPUs the container may use (1,5: two
# hyperthreads of one core, the slower figure; 2,3: two cores). Photos for the scenes are read from GATE_TIME_WORK/photos when it exists.
GATE_TIME_IMAGE ?= apparule-moderation-model
GATE_TIME_WORK  ?= $(HOME)/work/gate-timing
GATE_TIME_CLIPS ?= N0:20 D1.9:20
GATE_TIME_RUNS  ?= 3
GATE_TIME_PIN   ?= 1,5
gate-time-names = $(foreach c,$(GATE_TIME_CLIPS),$(word 1,$(subst :, ,$(c)))_$(word 2,$(subst :, ,$(c)))s)

gate-time-image: ## Build the api/moderation image with the real model, for measure-gate-time
	docker build -f api/moderation/Dockerfile -t $(GATE_TIME_IMAGE) .

gate-time-clips: ## Write the clips GATE_TIME_CLIPS names into GATE_TIME_WORK/clips, as the upload gateway makes them
	mkdir -p $(GATE_TIME_WORK)/clips && chmod 777 $(GATE_TIME_WORK)/clips
	for c in $(GATE_TIME_CLIPS); do docker run --rm -v $(CURDIR)/api/moderation/scripts:/bench:ro -v $(GATE_TIME_WORK)/clips:/clips \
	  $(if $(wildcard $(GATE_TIME_WORK)/photos),-v $(GATE_TIME_WORK)/photos:/photos:ro) $(GATE_TIME_IMAGE) \
	  python /bench/measure_gate_time.py gen --out /clips --noise 2 --soft 1.5 $(if $(wildcard $(GATE_TIME_WORK)/photos),--photos /photos) \
	  --only $${c%%:*} --seconds $${c##*:} || exit 1; done

measure-gate-time: ## Send each GATE_TIME_CLIPS clip through the real service on the deploy's limits (GATE_TIME_RUNS runs, GATE_TIME_PIN CPUs) and print the summary
	WORK=$(GATE_TIME_WORK) IMAGE=$(GATE_TIME_IMAGE) CLIPS="$(gate-time-names)" RUNS=$(GATE_TIME_RUNS) PIN=$(GATE_TIME_PIN) api/moderation/scripts/run_matrix.sh
	python3 api/moderation/scripts/summarise_gate_time.py $(GATE_TIME_WORK)/out/results.jsonl

verify-moderation: ## Test and lint api/moderation
	cd api/moderation && pytest && ruff check .

verify-segmentation: ## Test and lint api/segmentation
	cd api/segmentation && pytest && ruff check .

BENCH_PY ?= $(HOME)/work/venvs/apparule-ml/bin/python

golden-qc: ## Rewrite the synthetic golden capture-QC photos and manifest in api/segmentation/tests/fixtures/qc
	cd api/segmentation && $(BENCH_PY) tests/fixtures/qc/generate.py

benchmark-test: ## Run api/segmentation's Anny ground-truth tests in the shared venv (~/work/venvs/apparule-ml)
	cd api/segmentation && $(BENCH_PY) -m pytest tests_anny

benchmark-synth: ## Generate synthetic Anny subjects: make benchmark-synth OUT=~/work/apparule-ml/synth/v1 COUNT=48 [ARGS="--profile heldout --seed 7"]
	cd api/segmentation && $(BENCH_PY) -m benchmark.synth.generate $(OUT) --count $(or $(COUNT),48) $(ARGS)

benchmark: ## Score the estimator at exact and typed heights: make benchmark DATA=~/work/apparule-ml/synth/v1 OUT=results [METHOD=anny_fit_v1]
	cd api/segmentation && $(BENCH_PY) -m benchmark.run $(DATA) $(if $(OUT),--out $(OUT)) $(if $(METHOD),--method $(METHOD))

anny-fit-features: ## Photos to feature arrays for the learned fit: make anny-fit-features DATA=~/work/apparule-ml/synth/train-v2 OUT=~/work/apparule-ml/learned/train-v2.npz
	cd api/segmentation && $(BENCH_PY) -m anny_fit.dataset $(DATA) $(OUT) --workers $(or $(WORKERS),4)

anny-fit-train: ## Train anny_fit_v1 (weights stay outside the repo): make anny-fit-train SETS="--set NAME TRAIN.npz PHOTOS_DIR [--set ...]" OUT=~/work/apparule-ml/models/anny_fit_v1_r3
	cd api/segmentation && $(BENCH_PY) -m anny_fit.train $(SETS) --out $(OUT) --workers $(or $(WORKERS),4) $(ARGS)

anny-fit-figure: ## Fitted-body outlines over photos: make anny-fit-figure DATA=~/work/apparule-ml/synth/v2-heldout OUT=overlays.png ARGS="--pick 0 11 22 33"
	cd api/segmentation && $(BENCH_PY) -m anny_fit.figure $(DATA) $(OUT) $(ARGS)

anny-fit-probe: ## Does the refusal hold through the pipeline? make anny-fit-probe SIDES=~/work/apparule-ml/synth/v2-heldout ARGS="--photo PHOTO --height 168 --other IMAGE ..."
	cd api/segmentation && $(BENCH_PY) -m anny_fit.probe --sides $(SIDES) $(ARGS)

BODY3D_PY  ?= python
BODY3D_BPY ?= python
PRESET     ?= chosen
OUT        ?= $(CURDIR)/$(PRESET).glb
TEXTURE    ?= 2048

body3d-assets: ## Download the CC0 assets the 3D body export needs (MakeHuman pack, Poly Haven HDRI)
	cd api/segmentation && $(BODY3D_PY) -m body3d.fetch_assets

body3d-export: ## Export a body to .glb (PRESET=chosen OUT=path TEXTURE=2048; RINGS=--rings; PARAMS=body.json overrides preset fields)
	cd api/segmentation && $(BODY3D_PY) -m body3d export --preset $(PRESET) --out $(OUT) --texture-size $(TEXTURE) $(RINGS) $(if $(PARAMS),--params $(PARAMS))

body3d-sample: ## Rebuild the web dev sample body with a Cycles-baked occlusion map (BODY3D_PY, BODY3D_BPY set the interpreters)
	cd api/segmentation && $(BODY3D_PY) -m body3d export --preset chosen --height-cm 172 --texture-size 1024 --rings --out $(CURDIR)/web/dev-assets/sample.glb
	$(BODY3D_BPY) api/segmentation/body3d/tools/bake_ao.py $(CURDIR)/web/dev-assets/sample.glb $(CURDIR)/web/dev-assets/.sample-ao.png --size 1024 --samples 48
	cd api/segmentation && $(BODY3D_PY) -m body3d export --preset chosen --height-cm 172 --texture-size 1024 --rings --ao $(CURDIR)/web/dev-assets/.sample-ao.png --out $(CURDIR)/web/dev-assets/sample.glb
	rm -f web/dev-assets/.sample-ao.png

body3d-review: ## Render the four review bodies with Blender Cycles (OUT=dir; BODY3D_PY, BODY3D_BPY set the interpreters)
	PY_BODY3D=$(BODY3D_PY) PY_BPY=$(BODY3D_BPY) bash api/segmentation/body3d/tools/review.sh $(OUT)

verify-body3d: ## Test the 3D body exporter against real Anny (needs requirements-body3d.txt and body3d-assets)
	cd api/segmentation && $(BODY3D_PY) -m pytest -c tests_body3d/pytest.ini tests_body3d && ruff check body3d tests_body3d && ruff format --check body3d tests_body3d

# Public datasets of real people (ruling C58). Dataset files stay outside the repository; code reads them from these paths. python -I: the files are untrusted data.
ANSUR ?= $(HOME)/work/apparule-datasets/ansur2
MENDELEY ?= $(HOME)/work/apparule-datasets/mendeley-bjv6c9pmp4
SYNTH_TRAIN ?= $(HOME)/work/apparule-ml/synth/train-v3
SYNTH_HELDOUT ?= $(HOME)/work/apparule-ml/synth/v2-heldout
BENCH_EXACT ?= $(HOME)/work/apparule-ml/synth/results_r3_heldout_exact
BENCH_TYPED ?= $(HOME)/work/apparule-ml/synth/results_r3_heldout_typed
VALIDATION_OUT ?= $(HOME)/work/apparule-datasets-out/run
DV_PY = $(BENCH_PY) -I -c "import sys; sys.path.insert(0, '.'); from dataset_validation.$(1) import main; raise SystemExit(main())"
DV_ARGS = --ansur $(ANSUR) --mendeley $(MENDELEY) --synth-train $(SYNTH_TRAIN) --synth-heldout $(SYNTH_HELDOUT) --out $(VALIDATION_OUT)

dataset-validation-fast: ## Navel girths and landmark heights of the synthetic bodies (about 3 minutes), then measure map, coverage and prior baseline against ANSUR II and Mendeley: make dataset-validation-fast [VALIDATION_OUT=...] [WORKERS=4]
	cd api/segmentation && for s in levels map coverage prior; do $(call DV_PY,run) $$s $(DV_ARGS) --workers $(or $(WORKERS),4) || exit 1; done

dataset-validation: ## Everything above plus the definition check (Anny fitted to 432 real subjects under three runs, about 6 hours on 8 workers): make dataset-validation [WORKERS=5 PER_STRATUM=12]
	cd api/segmentation && $(call DV_PY,run) all $(DV_ARGS) --workers $(or $(WORKERS),5) --per-stratum $(or $(PER_STRATUM),12)

PHOTOS_OUT ?= $(HOME)/work/apparule-measure-photos
PHOTOS_PY = $(BENCH_PY) -I -c "import sys; sys.path.insert(0, '.'); from dataset_validation.photos import main; raise SystemExit(main())"

dataset-validation-photos: ## E: render the fitted bodies of a finished fit as photos and score both estimators against the real tape (hours; run on homebox): make dataset-validation-photos [VALIDATION_OUT=... PHOTOS_OUT=... WORKERS=4]
	cd api/segmentation && $(PHOTOS_PY) render $(VALIDATION_OUT) --ansur $(ANSUR) --out $(PHOTOS_OUT)/ansur432 --workers $(or $(WORKERS),4)
	cd api/segmentation && for m in anny_fit_v1 mediapipe_2d_v2; do $(PHOTOS_PY) estimate $(PHOTOS_OUT)/ansur432 --method $$m --out $(PHOTOS_OUT)/ansur432-$$m.jsonl --workers $(or $(WORKERS),4) || exit 1; done
	cd api/segmentation && $(PHOTOS_PY) summarise $(PHOTOS_OUT)/ansur432 --ansur $(ANSUR) --estimates anny_fit_v1=$(PHOTOS_OUT)/ansur432-anny_fit_v1.jsonl mediapipe_2d_v2=$(PHOTOS_OUT)/ansur432-mediapipe_2d_v2.jsonl --out $(PHOTOS_OUT)/ansur432-results.json
	cd api/segmentation && for h in exact self; do for s in women men; do echo "$$h $$s"; $(PHOTOS_PY) table $(PHOTOS_OUT)/ansur432-results.json --heights $$h --sex $$s; done; done

dataset-validation-report: ## Write the numbers into docs/measurement/dataset-validation.md
	cd api/segmentation && $(call DV_PY,report) $(VALIDATION_OUT) --doc ../../docs/measurement/dataset-validation.md --benchmark $(BENCH_EXACT) $(BENCH_TYPED)

# Round 2 (docs/measurement/real-people-accuracy.md): the truth taped with the arms hanging under ANSUR's thigh and sleeve, the stand-ins refitted
# under that tape, and the estimator scored on the held-out half of them.
ACCURACY_OUT ?= $(HOME)/work/apparule-measure-accuracy
ACC_PY = $(BENCH_PY) -m dataset_validation.accuracy
REFIT_OUT ?= $(HOME)/work/apparule-datasets-out/run5
SELF_OFFSET ?= 1.238 2.283

measurement-retape: ## Re-tape an old synthetic set (KIND=set) or feature array (KIND=npz) under today's tape: make measurement-retape KIND=set SRC=... DST=... [WORKERS=4]
	cd api/segmentation && $(BENCH_PY) -I -c "import sys; sys.path.insert(0, '.'); from benchmark.synth.retape import main; raise SystemExit(main())" $(KIND) $(SRC) $(DST) --workers $(or $(WORKERS),4) --check 16

measurement-refit: ## Refit the wide stand-ins under today's tape from their own bodies (minutes on 6 workers): make measurement-refit [VALIDATION_OUT=... REFIT_OUT=...]
	cd api/segmentation && $(call DV_PY,run) refit --ansur $(ANSUR) --from $(VALIDATION_OUT) --runs all_matched_wide --out $(REFIT_OUT) --workers $(or $(WORKERS),6)

measurement-accuracy-predict: ## A model's direct prediction and arms-down tape on the stand-ins' and synthetic sets' cached features: make measurement-accuracy-predict MODEL=dir TAG=name [WORKERS=4]
	cd api/segmentation && $(ACC_PY) predict --model $(MODEL) --features $(ACCURACY_OUT)/feat/feat-ansur432-r3.npz --set $(ACCURACY_OUT)/sets/ansur432-r3 --heights exact self self_corrected --self-offset $(SELF_OFFSET) --out $(ACCURACY_OUT)/pred/$(TAG)-ansur432-r3.jsonl --workers $(or $(WORKERS),4)
	cd api/segmentation && for s in v2-heldout arms_low arms_high arms_t; do $(ACC_PY) predict --model $(MODEL) --features $(ACCURACY_OUT)/feat/feat-$$s.npz --set $(ACCURACY_OUT)/sets/synth-r3/$$s --heights exact typed typed_corrected --self-offset $(SELF_OFFSET) --out $(ACCURACY_OUT)/pred/$(TAG)-$$s.jsonl --workers $(or $(WORKERS),4) || exit 1; done

measurement-accuracy: ## Score models on the stand-ins' held-out half and the synthetic sets beside the estimator before: make measurement-accuracy MODELS="tag=dir ..." OUT=results.json [FULL_TAG=tag]
	cd api/segmentation && $(ACC_PY) compare --ansur $(ANSUR) --fits $(REFIT_OUT) --sets $(ACCURACY_OUT)/sets --pred $(ACCURACY_OUT)/pred --models $(MODELS) \
		--before $(ACCURACY_OUT)/full/before-r3.jsonl --before-synth $(PHOTOS_OUT)/synth \
		$(if $(FULL_TAG),--full-tag $(FULL_TAG) --full $(ACCURACY_OUT)/full/$(FULL_TAG)-wide.jsonl --full-synth $(ACCURACY_OUT)/full) --out $(OUT)

verify-commerce: ## Test and lint api/commerce
	cd api/commerce && pytest && ruff check .

.PHONY: loadtest loadtest-teardown
loadtest: ## Load-test capture, feed and pay on staging (VUS=10 DURATION=3m JOURNEYS=feed,capture,pay; needs k6, doppler, LOADTEST_SQL; docs/deploy-runbook.md 10.4)
	doppler run --project apparule --config stg -- loadtest/run.sh
loadtest-teardown: ## Delete the load test's accounts on staging and rescan for zero (run.sh does this on every exit)
	doppler run --project apparule --config stg -- node loadtest/accounts.mjs down

check-video-pipeline: ## Post a real clip as a Reel and a story on the running stack and play the ladder (deletes what it makes)
	node scripts/check-video-pipeline.mjs $$(docker compose exec -T postgres psql -U postgres -d apparule -Atc "select d.account_id from designer_profile d join account a on a.id = d.account_id where a.deletion_state = 'active' and a.suspended_at is null and a.session_epoch = 0 order by a.username limit 1")

verify-media: ## Test and lint api/media (needs ffmpeg)
	cd api/media && pytest && ruff check .

verify-web: ## Test the web app
	cd web && npm test
