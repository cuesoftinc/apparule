# CueLABS™ standard Makefile — compose-driven local development + terraform deploy.
# Run `make help` to list targets.
.DEFAULT_GOAL := help

DEPS   ?= postgres kafka kafka-init redis seaweedfs
KEY_ID ?= $(shell date +%Y-%m)
JOB    ?= captures
.PHONY: help up down build rebuild logs ps restart clean mobile-goldens tf-init tf-plan tf-apply tf-destroy \
        deps-up ticketkey run-common jobs run-uploads run-moderation run-moderation-model up-moderation-model run-segmentation run-commerce run-web run-mobile \
        test-common-short verify verify-common verify-uploads check-video-sandbox seccomp-profile check-seccomp-profile check-helm verify-moderation verify-segmentation verify-commerce verify-web

help: ## List available targets
	@grep -E '^[a-zA-Z_-]+:.*## .*$$' $(MAKEFILE_LIST) | sort | awk 'BEGIN{FS=":.*## "};{printf "  \033[36m%-20s\033[0m %s\n", $$1, $$2}'

up: ## Build and start the full stack (detached)
	docker compose up --build -d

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

mobile-goldens: ## Regenerate mobile CI goldens on Linux when mobile is implemented
	@test -x mobile/flutter/tool/update_goldens.sh || (echo "mobile-goldens is unavailable until mobile/flutter/tool/update_goldens.sh exists" >&2; exit 2)
	cd mobile/flutter && ./tool/update_goldens.sh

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

jobs: api/common/.env ## Run one api/common sweep: make jobs JOB=captures|orders|payments|retention|reconcile|migrate
	cd api/common && go run ./cmd/jobs "$(JOB)"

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

run-mobile: ## Run the Flutter app
	cd mobile/flutter && flutter pub get && flutter run

verify: verify-common verify-uploads verify-moderation verify-segmentation verify-commerce verify-web ## Run every service's tests and checks

verify-common: ## Test api/common (includes the RLS suite on an embedded Postgres)
	cd api/common && go test ./...

test-common-short: ## Run only api/common's unit tests
	cd api/common && go test -short ./...

verify-uploads: ## Test, lint and typecheck api/uploads
	cd api/uploads && npm test && npm run lint && npm run typecheck

# The video sandbox (bubblewrap) runs in a container that has Docker's default seccomp profile plus five calls, all capabilities dropped,
# no privilege gain and its system paths masked. On a Linux host with AppArmor, Docker's default AppArmor profile also denies the
# mounts bubblewrap makes: pass SANDBOX_APPARMOR=unconfined there (CI does).
SANDBOX_PROFILE  := deploy/helm/files/seccomp/apparule-uploads-bwrap.json
SANDBOX_APPARMOR ?= docker-default
SANDBOX_IMAGE    := apparule-uploads-sandbox-check
SANDBOX_RUN      := docker run --rm --cap-drop ALL --security-opt no-new-privileges --security-opt apparmor=$(SANDBOX_APPARMOR) -v "$(CURDIR)/api/uploads/scripts:/check:ro"

check-video-sandbox: ## Build the api/uploads image; run a real sandboxed re-encode and the confinement checks under the custom seccomp profile, and show Docker's default profile fails closed
	docker build --target runner -f api/uploads/Dockerfile -t $(SANDBOX_IMAGE) .
	$(SANDBOX_RUN) --security-opt seccomp=$(SANDBOX_PROFILE) $(SANDBOX_IMAGE) node /check/video-sandbox-check.mjs
	$(SANDBOX_RUN) $(SANDBOX_IMAGE) node /check/video-sandbox-check.mjs --expect-unavailable

seccomp-profile: ## Rebuild the uploads seccomp profile from the pinned Docker default profile
	python3 scripts/seccomp-profile.py write $(SANDBOX_PROFILE)

check-seccomp-profile: ## Fail unless the committed uploads seccomp profile is the pinned Docker default plus the five calls
	python3 scripts/seccomp-profile.py check $(SANDBOX_PROFILE)

check-helm: ## Render the chart and prove it refuses to render the uploads sandbox without user namespaces
	sh deploy/helm/check.sh

run-moderation-model: api/moderation/.env ## Run api/moderation natively with the real fashion classifier (downloads about 2 GB of weights on first start)
	cd api/moderation && pip install -r requirements-dev.txt -r requirements-model.txt && CLASSIFIER=classifier.siglip:create TEST_MODE=false uvicorn app.main:app --port 8084

up-moderation-model: ## Start the full stack with the real fashion classifier in the moderation image
	CLASSIFIER=classifier.siglip:create MODERATION_TEST_MODE=false MODERATION_WITH_MODEL=true docker compose up --build -d

verify-moderation: ## Test and lint api/moderation
	cd api/moderation && pytest && ruff check .

verify-segmentation: ## Test and lint api/segmentation
	cd api/segmentation && pytest && ruff check .

verify-commerce: ## Test and lint api/commerce
	cd api/commerce && pytest && ruff check .

verify-web: ## Test the web app
	cd web && npm test
