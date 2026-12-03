# Apparule — Capture QC & Measurement Confidence Contract

> The numeric thresholds behind flows/vault.md's QC gate and the confidence
> value stored per measurement (data-model.md `MEASUREMENT.confidence`).
> Grounded in the current MediaPipe pipeline (33 pose landmarks, each with a
> `visibility` score 0–1). Thresholds are **[Decided defaults]**, tuneable
> constants in one config block, revisited against the accuracy benchmark
> (roadmap Phase 5 harness), never scattered magic numbers.
> A capture is **two photos**, front + side (right profile), plus height
> (M-10, decisions.md); QC runs and reports **per pose**.

## 1. Image checks

Run **per image** — each pose's photo passes the same table. Brightness
and blur are judged **on the person** (the segmentation mask and its
bounding box), not the whole frame: a person against a bright white wall
is well lit, and a plain wall is not a blurry photo **[Revised 2026-10-21:
the whole-frame rules failed well-lit, sharp photos taken against white
walls]**. When no person is segmented, the whole frame is used.

| Check | Threshold | Fail code |
| --- | --- | --- |
| Decodable | cv2 decode succeeds | `undecodable_image` |
| Resolution | short edge ≥ 480px | `low_resolution` (new code) |
| Brightness | mean luma of the person's pixels in [40, 215] | `poor_lighting` (new code) |
| Blur | Laplacian variance over the person's bounding box ≥ 60 | `blurry` (new code) |

## 2. Pose QC (after detection)

Let `vis(i)` = landmark i visibility. Key sets: HEAD = {nose}, SHOULDERS =
{11,12}, HIPS = {23,24}, ANKLES = {27,28}.

### Pose 1 — front

| Check | Rule | Fail code |
| --- | --- | --- |
| Body present | detector returns ≥1 pose | `no_body` |
| Single subject | exactly 1 pose (`num_poses=2` probe run; if 2 detected → fail) | `multiple_bodies` |
| Full body | min vis over HEAD∪SHOULDERS∪HIPS∪ANKLES ≥ 0.5 | `partial_body` |
| In-frame margins | all key landmarks within [2%, 98%] of both axes | `partial_body` |
| Frontality | shoulder-width\_px ÷ hip-width\_px ∈ [0.9, 2.2] AND both shoulders' z within 0.15 of each other AND shoulder span ÷ torso length ≥ 0.4 | `not_frontal` (new code) |
| Upright | angle of nose→ankle-midpoint axis within 15° of vertical | `camera_tilt` (new code) |
| Arms clearance | wrist landmarks ≥ 5% image-width away from hip landmarks horizontally (arms slightly out, not fused to torso) | `arms_position` (new code) |
| Scale sanity | body_height_px ≥ 40% of image height | `too_far` (new code) |

### Pose 2 — side (profile) deltas

**[Revised 2026-10-21]** In a true profile the far shoulder, hip, wrist
and ankle are hidden behind the body, and the pose model only guesses where
they are, so the side pose judges **the side facing the camera**: the
side the model sees more clearly (higher visibility of shoulder + hip +
ankle), and on a tie the one with the nearer shoulder (smaller z). The
earlier rules applied the front's both-sides visibility test and a
shoulder ÷ hip width ratio < 0.9; a correct profile photo fails both (far
ankle visibility 0.17; ratio 1.48, because shoulder and hip widths shrink
together in profile). Either profile is accepted, left or right side to
the camera, since measuring doesn't depend on which; the app's guide and
copy still ask for the right side.

| Check | Rule | Fail code |
| --- | --- | --- |
| Body present, single subject | as the front pose | `no_body`, `multiple_bodies` |
| Full body | min vis over HEAD ∪ the camera-side shoulder, hip and ankle ≥ 0.5 | `partial_body` |
| In-frame margins | those landmarks within [2%, 98%] of both axes | `partial_body` |
| Profile orientation | shoulder span ÷ torso length < 0.4 (≈ 0.1 in profile, ≈ 0.5 facing the camera) | `not_side_profile` (new code) |
| Upright | angle of the nose → camera-side-ankle axis within 15° of vertical | `camera_tilt` |
| Arms relaxed | the camera-side wrist within 5% image-width of its hip horizontally (arm hanging at the side) | `arms_position` (side-pose guidance copy) |
| Scale sanity | nose → camera-side ankle ≥ 40% of image height | `too_far` |

Each code carries guidance copy (flows/vault.md table extends with the new
codes; `arms_position` copy is per pose). Multiple failures report the
**first by the table order above**, one actionable instruction beats a
list, and reporting is **per pose**: the error names the failing pose,
and an accepted pose is never discarded by the other pose's failure
(flows/vault.md §1, the client re-enters the failing pose's camera only).

## 3. Height-scale plausibility

`scale = user_height_cm / body_height_px` uses the nose→ankle-midpoint
distance, which is ~93% of true stature (nose≠crown, ankle≠sole). Corrected:
`scale = (user_height_cm × 0.93) / body_height_px` **[Decided: ships as
`method: mediapipe_2d_v2` — the correction shifts all outputs ~7%, so it is a
new method identifier, never a silent change to v1 sessions]**. Plausibility band: if the
implied crown-to-sole pixel height maps outside 0.75–1.33× of the claimed
height when cross-checked against torso proportions (shoulder-to-hip ÷
stature expected ≈ 0.25±0.08), flag `pipeline_meta.qc.height_suspect = true`
(session still saves; UI shows "double-check your height" hint).

**Side-pose contribution (M-10)**: girth measures estimate from the two
views — front width + side depth per landmark pair, combined via an
elliptical-circumference approximation; the front image alone keeps owning
the height scale (the nose→ankle axis is most stable in the frontal view).
The v2 constants (the 0.93 stature correction, the plausibility band, and
the ellipse-eccentricity defaults for two-view girths) must be
re-benchmarked for the two-view method — **[Specified: measurement
pipeline recalibration needed, backend phase]**.

### Benchmark: scoring the estimator against known measurements (apparule#410)

`api/segmentation/benchmark/` scores the production estimator (`CapturePipeline._measure`, called as
the service calls it) on subjects whose true measurements are known, and reports the error per
measure. It is the re-benchmark the constants above are waiting for. Run it with
`make benchmark DATA=<folder> OUT=<results folder>` (or `python -m benchmark.run`), from
`api/segmentation`.

**Subject folders.** One folder per subject under the data folder:

```
subject_001/
  front.jpg    the front photo, as the capture guide asks (arms slightly out)
  side.jpg     the right-profile photo (arm hanging at the side)
  truth.json
```

```json
{
  "schema": 1,
  "source": "tape",
  "sex": "women",
  "height_cm": 168.0,
  "measures": { "bust": 92.4, "waist": 74.0, "shoulder": 38.5 }
}
```

`source` is `tape` (a person measured by hand) or `synthetic-anny`; a report is titled SYNTHETIC,
TAPE or MIXED from it, so synthetic scores are never read as real ones (ruling C20). `sex` is
`women` or `men` and selects the template (flows/vault.md §2); the estimator never sees it.
`height_cm` is 100 to 230, the value the user would type. `measures` holds any of that template's
vault fields, in cm, each a positive number; a field left out is not scored, a field outside the
template is refused. A subject folder with a missing photo or a bad `truth.json` stops the run with
the file and the reason, and an empty folder is an error, never a clean run.

**Report.** `results.md` is the table, `results.csv` the same per measure, `subjects.csv` every
subject and measure. Per measure: n scored, missing (the estimator returned nothing), mean absolute
error (MAE) and bias in cm and in inches (error is estimate minus truth, so a negative bias reads
short), and whether the MAE is inside the target. Pooled rows cover all circumferences and all
lengths; a section per sex follows. QC failures are listed by pose and code and excluded from the
scores. The target is C21, a dated default (3 Dec 2026): MAE at most 2.0 cm on circumferences and
1.5 cm on lengths. The run exits 2 when nothing could be scored.

**Synthetic subjects.** `make benchmark-synth OUT=<folder> COUNT=48` samples Anny bodies
(`benchmark/synth`, needs `requirements-benchmark.txt`: torch and the `anny` package, code Apache 2.0
and assets CC0, default topology only, ruling C5) across sex, stature (women 163 ± 7 cm, men 176 ±
7.5 cm), weight (past Anny's nominal range through its phenotype extrapolation, for heavier bodies), muscle,
proportions and age. Each body is posed with arms
straight and 22 to 34 degrees out for the front and 5 to 12 degrees out for the profile, and rendered
as a phone photo: a pinhole camera at chest height with a level axis, a 3:4 frame (960 by 1280), the
body filling 72 to 84% of the frame's height, Lambert shading on a plain wall, a fitted top and
shorts in random colours, sensor noise, JPEG. It is a mannequin: no hair, loose clothing or
background clutter, so the scores are a best case for the photo, not a forecast for real people.
Generated sets live under `~/work/apparule-ml/synth/`, not in the repository; `tests/fixtures/benchmark/`
holds three small subjects (480 by 640) that CI scores through the real estimator.

**Truth on the mesh** (`benchmark/body_truth.py`). It is tested on shapes of known size in `tests/` and
on Anny bodies of known height in `tests_anny/` (needs `requirements-benchmark.txt`:
`make benchmark-test`). The mesh is in metres, z up. A circumference is the convex-hull perimeter of a
section (a taut tape); a limb is cut square to its axis. Landmarks are found on the surface inside bands
of the stature, and joints come from the skeleton.

| Measure | Definition |
| --- | --- |
| bust, chest | Girth at the fullest chest: the most forward trunk point between 70.5% and 74.5% of stature and at least 4 cm below the shoulder joint, arms excluded |
| under_bust | Narrowest trunk girth from 3.5% to 10% of stature below the bust |
| waist | Narrowest trunk girth between 57% and 67% of stature, at or below the under-bust |
| hip | Fullest trunk girth between 47% and 56% of stature, above the crotch |
| neck | Narrowest girth between the neck-base joint and the skull-base joint |
| thigh | Left thigh cut square to the leg 5 cm below the crotch |
| knee | Left leg cut square to the leg at the knee joint |
| biceps, sleeve_width | Left arm cut square to the arm halfway between the shoulder and elbow joints |
| shoulder | Straight distance between the two shoulder tips (top of the shoulder cap, 2 cm outboard of each shoulder joint) |
| sleeve_length | Shoulder tip, elbow joint, wrist joint; both arms averaged |
| shin | Knee joint to ankle joint, both legs averaged |
| bust_span | Straight distance between the most forward points of the two sides at the bust height |
| shoulder_to_bust_point, shoulder_to_under_bust, shoulder_to_waist, half_length, top_length | Along the front, from the top of the shoulder to the bust apex, the under-bust height, the waist, the hip and the crotch: down a vertical section through the left bust apex for women and down the centre front for men |
| waist_to_knee, trouser_length | Along the left side outline (front view) from the waist to the knee joint and to the ankle joint |
| skirt_length | The same as trouser_length (the vault gives no hem to measure to) |
| gown_length | shoulder_to_waist plus trouser_length |
| trouser_inseam | Along the inside of the left leg from the crotch to the ankle joint |

Each definition is a choice a tailor could make differently (a shoulder tip is not a joint, a waist
band is a convention), so a bias on a measure is first a question of which definition the estimator
and the tailor share. Joint heights are the skeleton's, not the photo model's.

## 4. Per-measurement confidence (2-D method)

```
confidence(m) = clamp01( mean_vis(m) × frontality_factor × sharpness_factor )
  mean_vis(m)        = mean visibility of the landmarks defining m
  frontality_factor  = 1.0 if shoulder/hip ratio in [1.2, 1.9]; else 0.85
  sharpness_factor   = 1.0 if Laplacian var ≥ 120; 0.9 if ≥ 60
```

Stored per `MEASUREMENT` row; UI renders <0.7 with a "low confidence, consider retaking" chip. Two-view girths (M-10) span both images:
`mean_vis(m)` covers the landmarks of both contributing views, and the
orientation factor applies per view (frontality on the front image, profile
orientation on the side) — exact factors settle with the recalibration
(§3). Manual entries have `confidence = null` (human
truth isn't scored). SMPL-era confidences (Phase 5) replace this formula
per-method — the field is method-agnostic by design.

## 5. Config block (single source)

The thresholds version is `qc-2026-10-21` (it was `qc-2026-10-19` before the side-pose and on-the-person revisions). All constants above live in `api/segmentation/app/config.py :: QCThresholds` (one dataclass; the v2 calibration constants beside it in `Calibration`),
logged (as config, not per-image) at service start, echoed into
`pipeline_meta.qc.thresholds_version` per session so historical sessions
remain interpretable after tuning.

## 6. Acceptance

- [ ] Golden image set: ≥1 fixture per fail code + 5 passing fixtures per
      pose; CI-run
- [ ] Threshold changes bump `thresholds_version`; old sessions untouched
- [ ] First-failure-only reporting verified per pose (multi-fault fixture);
      a pose-2 failure leaves the accepted pose-1 image undisturbed
- [ ] Confidence values populate and render; manual rows null
- [ ] Height correction ships behind `pipeline_meta.method` rev with the
      benchmark harness comparing before/after against tape measurements
- [ ] `height_suspect` hint ("double-check your height", §3) — **deferred
      [Decided 2026-07-22]**: implemented by neither client; it ships
      with the backend phase's pipeline work, not before
