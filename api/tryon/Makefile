# Garment drafting and fitting on Anny bodies. Run `make help` to list targets.
.DEFAULT_GOAL := help

PY      ?= python
ASSETS  ?= $(HOME)/work/apparule-ml/clothes/assets
BODIES  ?= $(HOME)/work/apparule-ml/clothes/bodies
OUT     ?= $(HOME)/work/apparule-ml/clothes/out
RENDERS ?= $(HOME)/work/apparule-ml/clothes/renders
BPY     ?= $(HOME)/work/venvs/apparule-bpy/bin/python
HDRI    ?= $(ASSETS)/polyhaven/pav_studio_03_2k.hdr
LOOKS   ?= $(HOME)/work/apparule-ml/clothes/looks
BODY3D  ?= $(CURDIR)/../segmentation
BODY3D_PY ?= $(HOME)/work/venvs/apparule-body3d/bin/python
WORKER_PY ?= $(HOME)/work/venvs/apparule-media/bin/python
WORKER_SITE ?= $(HOME)/work/venvs/apparule-media/lib/python3.12/site-packages
PEOPLE  ?= f_average f_petite_curvy f_tall_slim m_average m_tall_athletic m_stocky


PORTRAITS ?=
BACKFILL_ROOT ?=
.PHONY: help backfill-cutout test test-worker worker test-anny lint format assets assets-relock bodies review render fit-table looks drape look
help: ## List available targets
	@grep -E '^[a-zA-Z_-]+:.*## .*$$' $(MAKEFILE_LIST) | sort | awk 'BEGIN{FS=":.*## "};{printf "  \033[36m%-12s\033[0m %s\n", $$1, $$2}'

backfill-cutout: ## One-off: write a cut-out .png beside each portrait .jpg listed in PORTRAITS, in the local folder BACKFILL_ROOT (add DRY_RUN=1 to only count; never touches a bucket or a jpg)
	$(PY) tools/backfill_cutout.py --root '$(BACKFILL_ROOT)' --portraits '$(PORTRAITS)' $(if $(DRY_RUN),--dry-run)

test: ## Unit tests on the numpy mannequin (no Anny, no assets)
	$(PY) -m pytest

worker: ## Run the Kafka worker (garment_requested in, garment_result out); config is the environment, see worker/config.py and the README
	$(PY) -m worker

test-worker: ## Worker tests: the Kafka-free logic in a venv with jsonschema (WORKER_PY), then the numpy parts in PY (WORKER_SITE lends it jsonschema)
	$(WORKER_PY) -m pytest --noconftest tests/test_worker*.py
	WORKER_SITE=$(WORKER_SITE) $(PY) -m pytest tests/test_worker*.py

test-anny: ## Tests on real Anny bodies (needs requirements-anny.txt and `make assets`)
	TRYON_ASSETS=$(ASSETS) $(PY) -m pytest tests_anny

lint: ## Ruff check and format check
	ruff check . && ruff format --check .

format: ## Ruff format
	ruff format .

assets: ## Download the CC0 fabric maps and studio HDRIs (ambientCG, Poly Haven) with their licences
	$(PY) tools/fetch_assets.py --out $(ASSETS)

assets-relock: ## Re-pin assets.lock.json after a deliberate change of asset
	$(PY) tools/fetch_assets.py --out $(ASSETS) --update-lock

bodies: ## Build the six Anny review bodies as .npz (needs requirements-anny.txt)
	$(PY) tools/make_bodies.py --out $(BODIES)

review: ## Draft, fit and export every review outfit: .glb, SVG pattern sheets, JSON fit read-outs
	$(PY) tools/make_review.py --bodies $(BODIES) --assets $(ASSETS) --out $(OUT)

fit-table: ## One HTML page of the fit read-outs, by what each draft was read on
	$(PY) tools/fit_table.py --out $(OUT) --html $(OUT)/fit.html

render: ## Photoreal front, side and back renders of every outfit (Blender Cycles, CPU)
	TRYON_BPY_PYTHON=$(BPY) $(PY) tools/render_all.py --glbs $(OUT) --hdri $(HDRI) --out $(RENDERS)

looks: ## Photoreal people: draft each outfit on the 3D body exporter's skin, hair and eyes (needs body3d and its assets)
	TRYON_BODY3D=$(BODY3D) $(BODY3D_PY) tools/photoreal.py --assets $(ASSETS) --out $(LOOKS)

drape: ## Settle every person's garments with Blender cloth physics (writes NAME_drape.npz)
	for n in $(PEOPLE); do $(BPY) tools/drape.py $(LOOKS)/$$n --frames 60 || exit 1; done

look: ## Cycles front, side and back renders of every draped person
	for n in $(PEOPLE); do TRYON_BODY3D=$(BODY3D) $(BPY) tools/render_look.py $(LOOKS)/$$n --hdri $(HDRI) --drape $(LOOKS)/$${n}_drape.npz --views front,side,back || exit 1; done
