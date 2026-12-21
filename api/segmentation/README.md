# Apparule segmentation (`api/segmentation`)

Pose QC and body measurements (Python, port 8081; docs/system-design.md §4,
§6.1). Formerly `api/measure`. No public ingress: HTTP serves only `/health`
and `/ready`, and the work arrives over Kafka. `BUS_DRIVER=pubsub` (GCP) replaces Kafka with Pub/Sub push: no `KAFKA_*`, consumer, drain or settle of common; two push subscriptions (`capture.ready`, `body.mesh_requested`) post to the one `POST /internal/pubsub` (Google ID token for `INTERNAL_AUDIENCE` from `PUBSUB_PUSH_INVOKERS`), and results publish to `<PUBSUB_TOPIC_PREFIX>-results` (project `PUBSUB_PROJECT`, else `GOOGLE_CLOUD_PROJECT`). A body build runs inside its push, so give the service a request timeout of at least 600 s.

1. Consume `apparule.capture.ready` from the shared bus's `cuelabs.requests`
   lane (consumer group `apparule-segmentation`). It points at both pose
   images in `tmp/` and carries the height and the customer's A-10 template.
2. Run the image pre-checks and pose QC on **each** pose
   (docs/capture-qc.md §1-§2; first failure in table order per pose).
3. If both poses pass, estimate every measure of the template with the
   `mediapipe_2d_v2` method and score each one (§3-§4).
4. Publish `apparule.capture.measured` on `cuelabs.results`, by pointer:
   `measured` with the values, `failed_qc` with `{code, pose}` and which
   poses were accepted, or `failed` when an image is gone.

It also fits 3D bodies, on their own consumer and group (`apparule-segmentation-body`) so a build of minutes never holds a capture's lane: `apparule.body.mesh_requested` (one measurement set, sex and look) is fitted on Anny, the .glb is written under
`compute/` and `apparule.body.mesh_result` points at it, or says why the build failed. It keeps no state: no database, no Redis.

## The method (`mediapipe_2d_v2`)

- MediaPipe's pose landmarker (`pose_landmarker.task`, probing for two
  people) and selfie segmenter (`selfie_segmenter.tflite`) run on each view.
- **Scale:** each view's nose-to-ankle height is 93% of the stated height.
- **Lengths** (sleeve, shin, trouser, gown, the shoulder drops) come from the
  front view's landmarks.
- **Girths** (bust/chest, under-bust, waist, hip, neck, thigh, knee) combine
  the front view's width with the side view's depth at the same body row, both
  read from the segmentation mask, as an ellipse.
- **Confidence** is capture-qc.md §4's formula across both views.

The rows and factors are in `app/config.py :: Calibration`. They are
uncalibrated defaults until the two-view benchmark against tape measurements
(capture-qc.md §3, the recalibration); the QC thresholds are in
`QCThresholds`, versioned as `thresholds_version`.

## Layout

```
app/main.py           FastAPI + lifespan: models, consumer, producer
app/config.py         env config, QC thresholds, calibration
pipeline.py           capture.ready -> capture.measured
body_build.py         body.mesh_requested -> body.mesh_result
qc/                   image pre-checks, pose QC
pose/                 pose landmarker + segmenter wrappers
measurement/          landmark geometry, the two-view estimator
kafka/ storage/ contract/ health/ telemetry/   shared service plumbing
demo_pose.py demo_segment.py                     local model demos
benchmark/            scores the estimator against known measurements (not in the image)
anny_fit/             the estimator anny_fit_v1: learned regression, arm and camera refinement, the 3D Anny body (not in the image)
estimators.py         the estimators by name
tests/                pytest suite (synthetic people; the benchmark tests also run the models on small fixtures)
```

## Run

From the repo root (recommended): `make up`. Natively, `make run-segmentation` copies `.env.example` to `.env` when it is missing, installs the requirements and starts the service on :8081.

## Test

From the repo root: `make verify-segmentation` (pytest and ruff).

The benchmark's Anny ground-truth tests need `requirements-benchmark.txt`: `make benchmark-test`.

## Anny fit

`anny_fit/` predicts the measures from the two photos by learned regression, refines the arms and cameras against the photos, fits the person's Anny body (`.obj`, `.glb`, shape parameters) and refuses a capture it cannot read (`arms_out_of_range` and `unfamiliar_view` from one photo alone, `low_confidence`, `body_unreadable`, `poor_fit`; the pipeline reports a refusal as QC code `not_measurable` on both photos). `python -m anny_fit.probe` pairs one photo with synthetic views and prints what the real pipeline does with each pair. Weights live outside the repository: an image built with `WITH_ANNY=true` fetches the files pinned in `anny_fit/weights.py` into `ANNY_FIT_MODELS` (from the release folder there, or the host in the `ANNY_WEIGHTS_URL` build arg; every file is checked against its pin) and builds Anny's model cache, and a mounted folder there wins. `make up-measure` runs the service on it in the stack (`MEASURE_METHOD=anny_fit_v1`, image built with `SEGMENTATION_WITH_ANNY=true`, weights mounted from `ANNY_FIT_MODELS_DIR`). `make anny-fit-features` and `make anny-fit-train` build it from synthetic captures; `make benchmark METHOD=anny_fit_v1` scores it. Details: [docs/capture-qc.md §3](../../docs/capture-qc.md).

## Benchmark

`make benchmark DATA=<folder of subjects> OUT=<results folder>` scores the estimator per measure (mean absolute error, median absolute error and bias in cm and in) at each subject's exact height and at a typed height (off by up to 2 cm, rounded to a cm or an inch). `make benchmark-synth` generates synthetic Anny subjects (`ARGS="--profile heldout"` for the wider held-out bodies). Both run in the shared venv (`BENCH_PY`, default `~/work/venvs/apparule-ml`). Data format, truth definitions and the target: [docs/capture-qc.md §3](../../docs/capture-qc.md).
