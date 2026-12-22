# Apparule garment drafting and fitting (`api/tryon`)

Drafts garments from the vault tailor measurements (women 18 including hip, men 14; owner ruling C24 and docs/flows/vault.md §2) and
places them on a person's NAVER Labs Anny body (C5; SMPL and SMPL-X are not used). Python library
and tools, plus the Kafka worker in `worker/`. `Dockerfile` builds one image (`cuesoft/apparule-api-tryon`, released by `release.yml`) that runs as the Kafka worker and as two Cloud Run jobs:

| Runs as | Command | Needs | Does |
| --- | --- | --- | --- |
| Service `apparule-api-tryon` (CPU, scales to zero) | `python -m worker` | Kafka, the bucket, `FASHN_API_KEY` | The only consumer: `render_requested` (FASHN, called here and only here), `garment_requested` (reads the design with the vision model, then asks the drape job), `POST /v1/fit` (asks the body job). It starts the jobs through the Cloud Run Admin API (`worker/cloudrun.py`) and passes every payload through the bucket. |
| Job `apparule-tryon-drape` (L4 GPU, 4 vCPU, 16 GiB) | `python -m worker.gpu_job drape` | upstream NVIDIA Warp | GarmentCode pattern and box mesh, then the cloth drape on this machine's GPU (`tools/drape_open.py` through `worker/drape.py` `LocalDrapeStage`); uploads the glb, preview, design and cloth. |
| Job `apparule-tryon-body` (CPU, 4 vCPU, 16 GiB) | `python -m worker.gpu_job`, kind `body` or `fit` in `TRYON_JOB_KIND` | torch and Anny | `body`: the shopper's 3D body as a portrait for a body-path render; `fit`: the saved drape moved onto the shopper's body (`tryon.service.fit` over the bucket). |

Jobs scale to zero and bill per second of an execution. `TRYON_DRAPE_JOB` and `TRYON_BODY_JOB` name them (with `TRYON_JOBS_PROJECT` and `TRYON_JOBS_REGION`); with neither set the worker is render-only as before, with `DRAPE_HOST` and `GARMENTCODE_DIR` the drape still runs over ssh on a GPU host, and with `DRAPE_LOCAL=1` it runs in the worker on the machine's own GPU (`tools/drape_open.py`, as the job does). `TRYON_DRAPE_JOB` also needs `GARMENTCODE_DIR`, for the design reading.
The draped cloth is uploaded beside the glb (`<prefix>/media/garment3d/<post or sketch id>/<job id>.cloth.npz`), and a fit is written to `<prefix>/media/garment3d/fit/<post id>-<measures hash>.glb`, the key the API signs: `TRYON_STORE` may be `gs://<bucket>` for `python -m tryon.service`, which then reads and writes the bucket instead of a directory. Job requests and answers sit under `<prefix>/compute/tryon-jobs/`; the runtime accounts only create objects, so nothing there is overwritten.
The drape is `tools/drape_open.py`: position based dynamics written on upstream NVIDIA Warp (Apache-2.0), with the box mesh's seam lengths, a weak bending term, the body as a collision mesh with friction, cloth against cloth, and the waist, collar and underarm holds GarmentCode uses. It replaces GarmentCode's simulator, which needs a Warp fork licensed for research only (`ASSET-LICENSES.md`); `tools/drape_warp.py` still runs that fork on the ssh GPU host, for development. On the mermaid gown of the review set the settled cloth is a mean 2.8 cm (median 0.5 cm) from the fork's drape of the same box mesh, vertex by vertex; the kaftan stays on the shoulders. It runs about 0.3 s a frame on a CPU and settles in 150 to 250 frames; it has not been run on an L4.

The worker sleeps between requests: with `TRYON_IDLE_EXIT` seconds of nothing to do and no lag left in its consumer group (committed against end offsets) it ends and Cloud Run keeps no instance. api/common wakes it after it publishes a try on request (`WAKE_TRYON_URL`, `POST /internal/settle` with its ID token, answered once the consumer group has committed everything or after `TRYON_SETTLE_BUDGET` seconds); a request the budget cut off is settled again by the outbox recheck. Cloud Run retires an instance about 15 minutes after its last request, and a drape outlives that, so while a record is handled the worker settles api/common every `TRYON_KEEPALIVE` seconds (default 240; 0 = off, and only with `TRYON_IDLE_EXIT`): common's pass settles the worker again for every row it has not confirmed, which reaches this instance or wakes it if it was retired. A retired worker leaves its drape's job execution running (the request is redelivered and the next worker joins it) instead of cancelling it. The callers of `/internal/settle` and `POST /v1/fit` are `TRYON_FIT_CALLERS`, with `TRYON_FIT_AUDIENCE` as the token audience.
The garment pictures are read by Gemini on Vertex AI (`VISION_GEMINI_MODEL`, default `gemini-3.1-flash-lite`, `global`; the runtime service account's own credentials), with Claude (`ANTHROPIC_API_KEY`, or Vertex AI when `ANTHROPIC_VERTEX_PROJECT_ID` and `CLOUD_ML_REGION` are set) as the fallback on no answer, 429, 5xx, no credentials, a refusal or an unusable reading (`worker/llm.py`).

| Piece | What it does |
| --- | --- |
| `tryon/measure.py` | Reads every vault measure back from a body mesh, tape style: a girth is the convex-hull perimeter of a horizontal section, a length is a drop from the high point of the shoulder. |
| `tryon/draft.py` | Garment drafts from the measures alone: fitted mermaid dress (women), long kaftan and straight trousers (men). A draft is a list of knots (girth or ease at a drop). |
| `tryon/loft.py`, `garment.py`, `mesh.py` | Lofts each draft over the body as a closed-ring shell, adds folds where the fabric is longer than the silhouette (mermaid flare), lifts every vertex at least 0.4 cm off the skin by exact signed distance (`clearance.py`), builds the triangle mesh. The draft's shape is approximate; `tools/drape.py` settles it under gravity. |
| `tryon/pattern.py` | Flattens the same shell into 2D pieces with seam allowance (1.5 cm sides and top, 4 cm hem), notches, grain line, fabric length, as an SVG sheet. |
| `tryon/clearance.py` | Exact signed distance from cloth to skin (closest point on every triangle, angle-weighted pseudonormal sign), the clearance read over vertices and face interiors, and the exposure test that finds skin nothing covers. |
| `tryon/fit.py` | Fit read-out per zone: ease in cm (garment girth minus body girth at that height), the smallest clearance, a label, plus a length check. A zone the cloth does not reach reads `not covered`. |
| `tryon/materials.py`, `export.py` | Procedural Ankara print and tonal damask over CC0 ambientCG weave maps, PBR with cloth sheen; body and garments as one `.glb`. |
| `tools/render_review.py`, `render_all.py` | Blender Cycles review renders (front, side, back). |
| `tools/persona.py`, `photoreal.py` | Six review people: the try-on Anny phenotype with the 3D body exporter's (`api/segmentation/body3d`, or `TRYON_BODY3D`) face, melanin skin, strand hair and eyes, posed like the try-on body, plus their outfit as a `.glb` with the print laid out edge to edge across the seams. |
| `tools/drape.py` | Blender cloth: trousers settle first, then the kaftan over them; pinned at the waist, yoke and sleeve roots, body and floor as colliders, one fabric preset per garment; writes the settled vertices. |
| `tools/render_look.py` | Cycles portrait of a person in their draped garments: skin, hair, eyes, cloth sheen, 85 mm, AgX, denoised, CC0 studio HDRI. |

## Run

```
make test          # numpy mannequin, needs requirements-dev.txt only
make assets        # CC0 fabric maps and HDRIs into ~/work/apparule-ml/clothes/assets, checked against assets.lock.json
make bodies        # six Anny bodies (needs requirements-anny.txt)
make review        # .glb, SVG pattern sheets and JSON fit read-outs for every outfit
make render        # Blender renders (needs bpy)
make test-anny     # the same checks on real Anny bodies
make looks         # photoreal people (needs the body3d package, anny, torch)
make drape         # cloth simulation of each person's garments (needs bpy)
make look          # Cycles front, side and back of each draped person
```

`make fit-table` turns the JSON read-outs into one page.

## Fit labels

Ease windows are product decisions, not evidence of fit; they are tunable in `fit.RULES`:
dress bust 2.5 to 10, waist 1.5 to 6, hip 3 to 12; kaftan 12 to 40 (waist and hip 45); trousers
waist 1 to 8, hip 6 to 22, thigh 3 to 16, knee 12 to 34 (thigh and knee read one leg). Below the
window is `tight`, above is `loose`. A zone is also `tight` when its smallest cloth to skin
distance is below 0 or the zone's girth grew by more than 1 cm when the cloth was moved off the skin.
A zone where the cloth has no section points, or leaves a gap wider than 90 degrees, reads
`not covered` with no ease. Length reads `short` or `long` beyond 1.5 cm of what the person needs.

## What the fit table shows

Each row says which body the draft came from and which body it was read on (`tools/fit_table.py`):

| Section | Drafted from | Read on | What it proves |
| --- | --- | --- | --- |
| Tape measures on the person | the person's own measures, each off by up to 1 cm in a seeded draw | the true body mesh | the draft fits a body the measures only approximate |
| Women with no hip measure | the same measures without hip, hip estimated from bust and thigh (about 3 cm either way) | the true hip | what an estimated hip costs |
| A stock size on someone else | another person's measures | this body | a size that is not theirs clears the skin and reads honestly |
| Same body, ease moved | the body's exact measures with the ease changed | the same body | the cloth realises the draft and the labels switch; not a fit test |

The 1 cm tape error is a simulation (`pipeline.TAPE_ERROR_CM`), not data from a real tailor.

## Clearance

Every vertex is lifted to at least 0.4 cm off the skin and every face sample to at least 0.2 cm,
by exact signed distance to the skin mesh. `tests/test_clearance.py` checks that distance
against an analytic box, and `tests_anny` checks the finished outfits against a second, dense
point-sample method, for the drafted size and for a stock size. A small bare patch under a sleeve
or at the back shoulder is filled by a thin lining surface 0.6 cm off the skin
(`garment._gap_patch`); it is cloth in the mesh, not a drafted pattern piece, and its face count
is in the read-out.

## Measures

`measure.WOMEN` has 18 measures, with hip after waist. A dress drafts from the measured hip. When
hip is absent the draft estimates it (`draft.estimate_hip`), and the draft, the read-out and the
fit table say so. Inputs that are not numbers, are not positive or are outside 10 to 200 cm (a value outside the usual range for its measure only adds a note), or have
drops that look swapped (a knee drop shorter than the thigh drop) or a kaftan hem above the waist raise `MeasureError`.
The kaftan hem is mid-calf (`draft.kaftan_length`); trousers run straight from the thigh line.

## Post to 3D (`tryon/post3d.py`, `service.py`)

Every photo post, and every designer sketch, becomes a draped 3D garment (R4, R10); Try On then re-fits it to the shopper's body.

| Stage | Where | Notes |
| --- | --- | --- |
| Read the picture into GarmentCode settings | an injected `read_design` (a vision model reads the photo against `ai-test/scripts/schema.py`'s parameter list) | `post3d.check_design` rejects unknown or out-of-range settings |
| Pattern and box mesh | `tools/garment_box.py` (GarmentCode, needs cairo) | solves the hem to the floor; box meshes finer than 1.0 cm are the reliable ones |
| Cloth drape | `tools/drape_warp.py` on the GPU host (NVIDIA Warp), about 5 to 10 minutes per garment on the MX250 | the host's CUDA setup is `env.sh` beside the GarmentCode checkout |
| glb and saved drape | `post3d.write_glb`, `run_job` | the garment mesh and its material are both named `garment`; the apps retint that material |
| Re-fit to a shopper | `service.py` `POST /v1/fit`, `post3d.transfer`, `gc_body.build`, `post3d.fit_phenotype` | the saved drape is moved onto the shopper's Anny body by displacement transfer, then lifted off the skin; the body comes from a phenotype fitted to height, bust, waist and hips |
| The fitted body is the Measure body | `head.py` `params_for`, `write_body_glb`, `post3d.garment_nodes`; body3d `build_glb(clothes=False, hold_body=True, extra=)`, `body.conform_to` | the glb's body is body3d's (the baseline character's photo-textured head, skin maps, eyes, brows, lashes, the shopper's hair or hijab), conformed to the body the cloth was draped on and held there from the neck's base down; the garment is one more node with its own material. The image ships `body3d/characters` and the CC0 eyes, brows and lashes (`body3d.fetch_assets`); `FIT_VERSION` in `worker/remote.py` and `fitVersion` in api/common name the composition, so a fit made before it is made again |

`tools/seed_garments.sh` builds the box meshes for `seed/designs/*.json`, the readings of 12 seeded posts (read by eye, not by the model).

Limits: the drape is a transfer, not a new simulation, so a body far from the reference one (very different height) gets a plausible, not tailored, drape;
GarmentCode has no outer robes, capes, lace or print, so those posts read as their nearest plain garment; the Kafka worker (below) feeds `run_job`.

## Kafka worker (`worker/`)

`make worker` (`python -m worker`) consumes `apparule.tryon.garment_requested` from `cuelabs.requests` (group `apparule-tryon`), runs `post3d.run_job`
and answers `apparule.tryon.garment_result` on `cuelabs.results`, keyed by job id and carrying the request's `request_id`. Install `requirements-worker.txt`
into a venv; `make test-worker` runs its tests (the Kafka-free logic needs a venv with jsonschema, `WORKER_PY`; the numpy parts run in `PY`).

| Piece | What it does |
| --- | --- |
| `dispatcher.py`, `kafka_io.py` | Skips other products' records silently; offsets are committed after the handler returns (at-least-once). A store or bus fault is retried 3 times with exponential backoff, then the record goes to `TRYON_DLQ_TOPIC` as `{original, error_type, detail, attempts, at}` and the job is answered `failed`. An invalid record (schema, major, lane) is dead-lettered at once; if its job id and post or sketch id read, the job is answered `failed` too. |
| `handler.py` | Pictures from the store into a scratch dir, the processor in a thread under `TRYON_JOB_TIMEOUT` (default 3000 s, cancelled and answered `failed`), then the preview, design and glb go to `<prefix>/media/garment3d/<post or sketch id>/<job id>.{preview.png,design.json,glb}`, `<prefix>` being everything before `/media/` in the first picture (refused when it is not the environment's `STORAGE_PREFIX`). The glb goes last. The draped cloth and the design stay in `TRYON_STORE` as `<job id>.cloth.npz` and `.design.json`, where `service.fit` reads them. |
| Idempotence | A glb already in the store (with its design) republishes the result without a rebuild; a failed job leaves `<job id>.failed.json` and is republished as it was; a job already built locally is only re-uploaded. A failure that looks transient (timeout, ssh, connection) is tried once more inside the job's time limit; the reason sent is at most 200 characters, plain words. |
| `drape.py` | `tools/garment_box.py` here, then rsync to `DRAPE_HOST` and `tools/drape_warp.py` over ssh (every ssh and rsync under `timeout`), the npz back, the last frame as the cloth. |
| `design.py` | A vision model (`anthropic_vision`, an injected callable) reads the pictures against GarmentCode's parameter list (`GARMENTCODE_DIR/assets/design_params/default.yaml`); `post3d.check_design` rejects what is unknown or out of range. |
| `isolate.py` | A photo of several people: the reader counts them and boxes the one it read; Gemini's image model (`VISION_ISOLATE_MODEL`, default `gemini-3.1-flash-image`, empty switches it off) redraws that person alone on white, which is read again, gives the material and is stored beside the glb as `<job>.garment.jpg`. A failure fails the garment; the group photo is never used in its place. A photo of one person is never sent. |
| `processor.py` | `run_job` over those adapters, then `post3d.preview_png` (front view, flat shaded, transparent ground). |
| `render_handler.py` | `apparule.tryon.render_requested` -> `render_result` through `tryon.render.handle_render`. Purpose `try_on`: the shopper's photo (or a portrait of their 3D body, `service.default_body_for` + `render.body_portrait`) and the garment picture (`<garment glb key without .glb>.garment.jpg` in the bucket, the one wearer cut out of a group photo, when present, else the post photo, recoloured for `colour_hex`). Purpose `portrait`: the customer's own photo and the stock fitted base clothing `assets/base-clothing/<wearer>.jpg` (`TRYON_BASE_CLOTHING_DIR` overrides), each a full outfit laid flat and sent as `one-pieces` (`PORTRAIT_CLOTHING`): female a bodysuit with leggings over its waist, male a fitted crew-neck tee above fitted shorts with `segmentation_free: false`, so the man's own trousers are taken off first; a portrait with no known wearer is refused, never the body path. A body render needs the shopper's `look`: the body is built for their sex and drawn in their skin tone (`render.SKIN_HEX`) with a hair mark, and the provider gets `hints` (`PromptProvider` turns them into a prompt; FASHN takes none and works from the tinted picture); a body job without a usable look is answered `failed`. Pictures are read into memory only; the result goes to `<prefix>/media/tryon-render/<account id>/<job id>.jpg`, a portrait cut out of its backdrop (`tryon.cutout`, MediaPipe's selfie segmenter, which needs `libegl1` and `libgles2` in the image) to `<job id>.png`; a cut-out that fails is tried once more on the same picture, and then the portrait is answered `failed` (logged at ERROR with its job id) and nothing is stored, never the opaque picture with the room behind the person. Provider `TRYON_RENDER_PROVIDER` = `fashn` (key `FASHN_API_KEY`, never logged) or `fake`; `TRYON_RENDER_TIMEOUT` (300 s). A rendered picture waits in memory for its upload, so a store fault never pays the provider twice. |
| Safety | A `data_ref` is read only when its bucket is ours and its key is a clean key under `<prefix>/compute/`, and only up to `TRYON_MAX_DATA_BYTES` (1 MiB); anything else is dead-lettered unread. Only `DesignError`, `StageError` and `RenderError` put their message in a result `reason`; every other exception is logged by type and job id and answered with a fixed sentence. `STORAGE_PREFIX` is required. |
| `store.py` | `STORAGE_DRIVER` = `gcs`, `s3` (MinIO) or `local` (a directory, for dev and tests). |

Jobs: `TRYON_JOBS_PROJECT`, `TRYON_JOBS_REGION`, `TRYON_DRAPE_JOBS_PROJECT` and `TRYON_DRAPE_JOBS_REGION` (where the drape job runs when apart from the others), `TRYON_DRAPE_JOB`, `TRYON_BODY_JOB`, `TRYON_DRAPE_JOB_TIMEOUT` (2700 s, under `TRYON_JOB_TIMEOUT`), `TRYON_BODY_JOB_TIMEOUT`, `TRYON_FIT_JOB_TIMEOUT`, `TRYON_FIT_PER_MINUTE`, `TRYON_DRAPE_CONCURRENCY` (2 garments draped at once, offsets committed in order; each execution takes 4 vCPU of the project's Cloud Run CPU quota, and 10 at once spent it on staging on 14 Dec 2026 so the other services could not start) and `TRYON_DRAPE_PER_MINUTE` (30 executions started per minute); a job process reads `TRYON_JOB_KIND` and `TRYON_JOB_REQUEST`.

Bus: `BUS_DRIVER` is `kafka` (default) or `pubsub`; an unknown value stops the worker at startup. With `pubsub` (`worker/pubsub_io.py`) `KAFKA_*`, `TRYON_KAFKA_GROUP`, `TRYON_DLQ_TOPIC`, `TRYON_KEEPALIVE`, `TRYON_SETTLE_BUDGET` and `WAKE_COMMON_URL` are not used: the worker streaming-pulls `TRYON_PUBSUB_SUBSCRIPTION` (default `<PUBSUB_TOPIC_PREFIX>-tryon-requests`, prefix default `apparule`) with flow control of one message (the garment concurrency, `TRYON_DRAPE_CONCURRENCY`, when a drape job is set), and the client extends each message's lease for `2 x TRYON_JOB_TIMEOUT + TRYON_TRANSIENT_WAIT + TRYON_CANCEL_GRACE + 600` seconds (6650 s by default). A message is acknowledged where Kafka commits (the dispatcher returned) and nacked when the handler crashed or a shutdown cut it off. Results publish to `<prefix>-results` (ordering key = the Kafka key; attributes `type`, `request_id`, `schema_version`, `product=apparule`) and dead letters to `<prefix>-dead-letter` (attribute `reason` = the error type). The project is `PUBSUB_PROJECT`, else `GOOGLE_CLOUD_PROJECT`; `PUBSUB_EMULATOR_HOST` points the clients at an emulator. The pull loop starts at boot and on `POST /internal/pubsub/doorbell`, a push subscription on the requests topic (ID token for `TRYON_FIT_AUDIENCE` from one of `PUBSUB_PUSH_INVOKERS`: 401 no or bad token, 403 another account). The doorbell stays open while the worker is busy, up to `TRYON_DOORBELL_HOLD` seconds (default 540): an open request is what keeps Cloud Run from retiring the instance mid-drape (drapes run up to ~47 min, retirement comes ~15 min after the last request). It answers 204 once the worker has been idle for 15 s in a row (so a cold first lease or the gap between two drapes does not count as done), and 503 when not settled after the hold or while the worker is leaving (checked last, so a SIGTERM that ends a drape never becomes a 204), so Pub/Sub rings again. Two doorbells hold at once; the rest ring and answer 204 at once, leaving Cloud Run request slots for `/v1/fit`. The service request timeout and the subscription ack deadline must both be at least 600 s, and the doorbell subscription has no dead-letter policy (it carries no work).; the worker ends after `TRYON_IDLE_EXIT` quiet seconds, as on Kafka, and the service needs CPU outside requests (the pull runs between them). `POST /internal/settle` stays and answers `{"caught_up": true}`.

Environment: `KAFKA_BROKERS`, `KAFKA_USERNAME`, `KAFKA_PASSWORD`, `KAFKA_SSL_CA`, `STORAGE_BUCKET`, `STORAGE_PREFIX`, `STORAGE_ENDPOINT`, `STORAGE_ACCESS_KEY`, `STORAGE_SECRET_KEY`,
`TRYON_STORE`, `DRAPE_HOST`, `DRAPE_LOCAL`, `DRAPE_REMOTE_DIR`, `DRAPE_ENV`, `DRAPE_PYTHON`, `DRAPE_STEPS`, `GARMENTCODE_DIR`, `TRYON_G3D_ROOT`, `ANTHROPIC_API_KEY`, `VISION_MODEL`, `VISION_GEMINI_MODEL`, `VISION_GEMINI_LOCATION`, `VISION_GEMINI_PROJECT`, `VISION_GEMINI_THINKING`, `VISION_ISOLATE_MODEL`,
`TRYON_JOB_TIMEOUT`, `TRYON_DLQ_TOPIC`, `PORT` (health, default 8087: `/health`, `/ready`); the rest are in `worker/config.py`. `POSE_MODEL` is read but not used yet.

## Limits

- Drape is a lofted approximation of how the cloth hangs, with flutes in the mermaid flare. It
  is not a cloth simulation and shows no wrinkles from movement or gravity.
- The kaftan armhole join is faceted where a sleeve meets the body; it is closed but not smooth.
- Large generated assets (bodies, textures, `.glb`, renders) live under `~/work/apparule-ml/`,
  not in git.

## Licences

Weave maps are ambientCG (CC0 1.0) and HDRIs are Poly Haven (CC0 1.0). `tools/fetch_assets.py`
reads each licence from its source page when it downloads, checks every file against the sha256
in `assets.lock.json` (and Poly Haven's own md5) and writes `LICENCES.md`. `make assets-relock`
re-pins the hashes after a deliberate change of asset. The prints and skin tones are generated here.
