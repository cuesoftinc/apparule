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
walls]**. When no person is found, brightness is judged on the whole frame and blur is **not judged**: there is nothing to be sharp or soft, so a
frame with nobody in it (a landscape, a desktop picture, a gadget, a fabric) goes on to the pose rows and fails `no_body`, which says what
is wrong **[Revised 2026-12-04: 161 of 204 non-body photos were told "Hold steady and retake"]**. A person is *found* only when the pose
model's pose is backed by the segmentation (the **person found** row): the pose model also reports a person in some scenery (rocks on a
beach, a patch of a desktop picture), and `partial_body` or `blurry` would then tell the user to fix a photo that has nobody in it
**[Revised 2026-12-04: Valley, iMac Green and The Beach Light were told "Include head to ankles" and "Hold steady and retake"]**. A pose that
is not backed counts as no pose at all.

| Check | Threshold | Fail code |
| --- | --- | --- |
| Decodable | cv2 decode succeeds | `undecodable_image` |
| Resolution | short edge ≥ 480px | `low_resolution` (new code) |
| Person found | the detector's one pose has a silhouette of ≥ 0.5% of the frame, both shoulders within 2% of the longer side of it, and the nose ≥ 20% of the frame height from the farther ankle (pixel distance, any direction; ≥ 40% when the figure is tilted past 15°); otherwise nobody was found (`min_person_area_fraction`, `person_edge_tolerance`, `min_figure_height_fraction`, `min_body_height_fraction`, `max_tilt_degrees`) | `no_body` (at the pose rows) |
| Brightness | mean luma of the person's pixels in [40, 215] | `poor_lighting` (new code) |
| Blur | Laplacian variance over the person's bounding box ≥ 60; not judged when no person is found | `blurry` (new code) |

## 2. Pose QC (after detection)

Let `vis(i)` = landmark i visibility. Key sets: HEAD = {nose}, SHOULDERS =
{11,12}, HIPS = {23,24}, ANKLES = {27,28}.

### Pose 1 — front

| Check | Rule | Fail code |
| --- | --- | --- |
| Body present | detector returns ≥1 pose, and the pose is a person found (§1) | `no_body` |
| Single subject | exactly 1 pose (`num_poses=2` probe run; if 2 detected → fail) | `multiple_bodies` |
| Full body | min vis over HEAD∪SHOULDERS∪HIPS∪ANKLES ≥ 0.5 | `partial_body` |
| In-frame margins | all key landmarks within [2%, 98%] of both axes | `partial_body` |
| Frontality | shoulder-width\_px ÷ hip-width\_px ∈ [0.9, 2.2] AND both shoulders' z within 0.15 of each other AND shoulder span ÷ torso length (shoulder to hip midpoints, pixels) ≥ 0.4 | `not_frontal` (new code) |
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

### The outline sets the scale (both poses)

Every measure is scaled by the outline's height, so the outline must be the person and nothing else
(`api/segmentation/qc/person.py`):

- **One person's outline**: only the pieces of the segmentation that a body point lies on are kept. A coat on a hook or a patterned rug
  that the segmentation also marked is dropped before anything is measured.
- **Its ends agree with the body**: as shares of the nose to ankle distance, the top lies 0.04 to 0.20 above the nose and the bottom
  -0.06 to 0.08 below the lowest foot point. A reflection on a shiny floor, or feet missing from the outline, refuses both photos with
  `not_measurable`.
- **The legs show** (front photo): the piece of outline at each knee and mid shin is at most 0.26 of the nose to ankle distance wide, room for
  two legs that touch. A robe, a gown or a long skirt refuses both photos with `not_measurable`.
- **No loose hem** (front photo, waist to ankles): the outline never steps inward by more than 0.015 of the nose to ankle distance at once. A
  body narrows little by little whatever its size (at most 0.007 on 850 synthetic bodies, the largest included); a wide shirt or a long tunic
  ends in a step of 0.023 and more, and refuses both photos with `not_measurable`. The rows an arm or a hand covers on its side are left out:
  fingers that rest on a hip end in the same kind of step.
- **The legs narrow** (front photo): a leg's outline a little above the ankle is at most 0.80 of its width at the knee. The same bodies gave at
  most 0.70; a loose trouser leg hangs straight or widens, and refuses both photos with `not_measurable`. Legs that touch are not judged.

  The last two rows are the loose-clothes check: they compare the outline with itself, never with a size, so a large body passes like a slim
  one. They do not catch every loose garment. Their refusals carry the log reasons `loose hem` and `loose trouser legs`, and
  `LOOSE_CLOTHES_CHECK=false` turns these two off and nothing else.

## 3. Height-scale plausibility

`scale = user_height_cm / body_height_px` uses the nose→ankle-midpoint
distance, which is ~93% of true stature (nose≠crown, ankle≠sole). Corrected:
`scale = (user_height_cm × 0.80) / body_height_px` (`Calibration.stature_correction`) **[Decided: ships as
`method: mediapipe_2d_v2` — the correction shifts all outputs, so it is a
new method identifier, never a silent change to v1 sessions]**. Plausibility band: if the
implied crown-to-sole pixel height maps outside 0.75–1.33× of the claimed
height when cross-checked against torso proportions (shoulder-to-hip ÷
stature expected ≈ 0.25±0.08), flag `pipeline_meta.qc.height_suspect = true`
(session still saves; UI shows "double-check your height" hint).

**Skin tone**: a measured result also carries `meta.skin_tone`, the tone of the face in the front photo as one of the 3D body's eight tones (`api/segmentation/measurement/skin_tone.py`): found by the pose landmarks (the cheeks, the hands when the face gives nothing), never by a colour range, graded mostly by lightness so warm or dim light moves it by at most a step, and left out when the photo gives no reliable reading. It is the body's default tone; a tone the shopper picks wins.

**Side-pose contribution (M-10)**: girth measures estimate from the two
views — front width + side depth per landmark pair, combined via an
elliptical-circumference approximation; the front image alone keeps owning
the height scale (the nose→ankle axis is most stable in the frontal view).
The v2 constants (the 0.80 stature correction, the plausibility band, and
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
  front.jpg    the front photo, as the capture guide asks (arms out at 45 degrees)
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
`height_cm` is 100 to 230: the subject's true height; the harness scores it as is (exact) and as a user would type it (see Heights). `measures` holds any of that template's
vault fields, in cm, each a positive number; a field left out is not scored, a field outside the
template is refused. A subject folder with a missing photo or a bad `truth.json` stops the run with
the file and the reason, and an empty folder is an error, never a clean run.

**Heights.** The estimator scales everything from the typed height, so the harness scores every
subject twice. Exact: the height in `truth.json`. Typed: that height plus a uniform error of up to 2 cm,
rounded to the nearest cm for half the subjects and to the nearest inch for the other half (chosen by a
fixed hash of the subject id, so a run repeats). Both are reported side by side (dated default, 3 Dec 2026).

**Report.** `results.md` is the tables; `results.csv` and `results_typed.csv` hold the same per
measure, `pooled.csv` the summaries, `subjects.csv` and `subjects_typed.csv` every subject and measure.
> **Void since 29 Dec 2026.** The accuracy figures here for shoulder, trouser, skirt and gown length and inside leg were scored against a
> tape that did not follow the tailor's definition: trouser, skirt, gown and inside leg stopped at the ankle, shoulder was a straight line
> beside the joints. Do not quote any figure from this page. New ones follow once the reference tape is corrected and real people are measured.

Per measure: n scored, missing (the estimator returned nothing), mean absolute error (MAE), median
absolute error and bias in cm and in inches (error is estimate minus truth, so a negative bias reads
short), and whether the MAE is inside the target. The pooled summary is medians only (the median of the
measures' MAEs, of their biases and of every absolute error, and how many measures meet the target), so
one broken measure cannot dominate it; a mean over rows is never reported. QC failures are listed by
pose and code and excluded from the scores. The target is C21, a dated default (3 Dec 2026): MAE at most
2.0 cm on circumferences and 1.5 cm on lengths, read from `benchmark/fields.py`. The run exits 2 when
nothing could be scored.

**Synthetic subjects.** `make benchmark-synth OUT=<folder> COUNT=48` samples Anny bodies
(`benchmark/synth`, needs `requirements-benchmark.txt`: torch and the `anny` package, code Apache 2.0
and assets CC0, default topology only, ruling C5) across sex, stature (women 163 ± 7 cm, men 176 ±
7.5 cm), weight (past Anny's nominal range through its phenotype extrapolation, for heavier bodies), muscle,
proportions and age. `ARGS="--profile heldout"` draws a wider set for scoring only (nothing is ever tuned on it):
race, cup size and firmness too, muscle over its whole range, weight from the lightest to well past the
heaviest of the standard set, and a wider stature and age. Each body is posed with both arms straight, 40 to 50 degrees
out from the sides for the front (the 45 degrees the capture guide draws and labels) and 5 to 12 degrees out for the
profile, and rendered as a phone photo: a pinhole camera at chest height with a level axis, a 3:4
frame (960 by 1280), the body filling 72 to 84% of the frame's height, Lambert shading on a plain wall,
a fitted top and shorts in random colours with smooth hems, sensor noise, JPEG. It is a mannequin: no
hair (the guide asks for it tied back), loose clothing or background clutter, a frame sharper than the
app's front camera, and it runs on macOS arm64 rather than the production image, so the scores are a
best case for the photo, not a forecast for real people. The truth is taped on the same body with both arms
hanging 5 degrees from the sides (`anny_fit.body.DOWN_DEG`), the posture a tailor and ANSUR II tape in, whatever
pose the photos show; sets drawn before 7 Dec 2026 were taped on the front-pose mesh (their sleeve reads about
3 cm short and men's chest about 1.5 cm wide of the hanging tape) and `benchmark/synth/retape.py` re-tapes them
from their recorded phenotype. Since 8 Dec 2026 the thigh is taped at the gluteal furrow (1 cm under the
crotch, was 5 cm) and the sleeve is ANSUR II's outseam over the shoulder (was the chord through the elbow and
wrist joints); older sets are re-taped the same way. Generated sets live under `~/work/apparule-ml/synth/`, not in the
repository; `tests/fixtures/benchmark/` holds three small subjects (480 by 640) that CI scores through
the real estimator.

**Arm angle.** The front pose's arm angle changes what the estimator can read: a torso girth needs the
arms clear of the trunk, while a wider angle moves the sleeve measures. The harness sweeps it
(`make benchmark-synth ARGS="--front-deg 40 40"` per angle, then `make benchmark` on each folder; synthetic
bodies, exact height, estimator `mediapipe_2d_v2`). Median over measures, in cm:

| Front arm angle | Subjects | Median MAE | Median MAE ÷ target | Bust MAE | Chest MAE | Sleeve length MAE |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 15° | 24 | 4.47 | 2.64 | 22.5 | 22.0 | 1.1 |
| 25° | 24 | 3.79 | 2.39 | 17.7 | 27.2 | 1.0 |
| 35° | 24 | 3.42 | 1.97 | 7.7 | 13.1 | 1.3 |
| 45° | 24 | 3.38 | 2.04 | 8.2 | 4.7 | 2.4 |
| 35° | 48 | 3.89 | 2.30 | 7.7 | 13.5 | 1.3 |
| 40° | 48 | 3.72 | 2.28 | 8.1 | 8.2 | 1.6 |
| 45° | 48 | 3.50 | 2.20 | 8.2 | 4.6 | 2.4 |

At 15° and 25° the arms still run against the trunk and the bust and chest read far too wide. From 35° to 45° the
medians are close; 45° has the lowest median MAE on the 48 subjects and by far the best chest, and costs
sleeve_length about 1 cm. The capture guide used to label the arms 45° while drawing rays about 15.5° from
vertical (and its copy said "about 45 degrees"); its label, rays, drawn silhouette and copy now all say 45°,
and the synthetic front photos use 40° to 50°.

**Truth on the mesh** (`benchmark/body_truth.py`). It is tested on shapes of known size in `tests/` and
on Anny bodies in `tests_anny/` (needs `requirements-benchmark.txt`: `make benchmark-test`). The mesh is in
metres, z up, with both arms hanging 5 degrees from the sides. A circumference is the convex-hull perimeter
of a section (a taut tape); a limb is cut square to its axis, an arm on its own vertices only (a hanging arm can
touch the trunk); arms are left out of trunk sections. Landmarks
are found on the surface, none pinned to the edge of its search band (a landmark that lands on a band edge
fails the body instead), and joints come from the skeleton. Each vault field has one definition below; a
field that is the same tape as another says so, and no field is a copy of an estimator formula.

| Measure | Definition |
| --- | --- |
| bust (women), chest (men) | The same tape: girth at the fullest chest, the most forward trunk point between 70.5% and 74.5% of stature and at least 4 cm below the shoulder joint. A template holds one of the two |
| under_bust | Trunk girth at the inframammary fold: on the sagittal profile through the left bust apex, the point 1 cm to 14% of stature below the apex where the front face bends back to the chest wall most sharply |
| waist | The natural waist as Anny defines it: the height of `anny.Anthropometry`'s waist ring, taped as trunk girth there; refused when it differs from the ring's own girth by more than 2 cm either way. Without a ring, the narrowest girth between the fold and the hip |
| hip | Trunk girth at the fullest part of the buttocks: the height, between 46% and 58% of stature, where the trunk reaches furthest back |
| neck | Narrowest girth between the neck-base joint and the skull-base joint |
| thigh | Left thigh cut square to the leg at the gluteal furrow, taken 1 cm under the crotch (on Anny meshes the buttock-thigh bend lies at the crotch) |
| knee | Left leg cut square to the leg at the knee joint |
| biceps (men), sleeve_width (women) | The same tape: left arm cut square to the arm halfway between the shoulder and elbow joints. A template holds one of the two |
| shoulder | Straight distance between the two shoulder tips (top of the shoulder cap, 2 cm outboard of each shoulder joint) |
| sleeve_length | ANSUR II's sleeve outseam: a tape from the shoulder tip to the wrist that follows the shoulder and deltoid and spans the hollows down the outside of the arm, in three planes through the shoulder tip and the wrist joint (the frontal one and 30 degrees either side), averaged; both arms averaged |
| shin | Knee joint to ankle joint, both legs averaged |
| bust_span | Straight distance between the most forward points of the two sides at the bust height |
| shoulder_to_bust_point, shoulder_to_under_bust, shoulder_to_waist, half_length, top_length | Along the front, from the neck base to the bust apex, the fold, the waist, the hip and the crotch: down a vertical section through the left bust apex for women and down the centre front for men |
| waist_to_knee | Along the left side outline (front view) from the waist to the knee joint |
| trouser_length | The outseam: along the left side outline from the waist to the ankle joint |
| skirt_length | A full-length skirt hangs plumb from the waist to the ankle bone: the height from the waist to the ankle joint (the vault gives no hem, so a shorter skirt is the customer's choice) |
| gown_length | A gown hangs plumb from the fullest front point: shoulder_to_bust_point plus the height from the bust apex to the ankle joint |
| trouser_inseam | Along the inside of the left leg from the crotch to the ankle joint |

Each definition is a choice a tailor could make differently (a shoulder tip is not a joint, a waist
is a convention, the model's own waist ring is not a tailor's), so a bias on a measure is first a question of which
definition the estimator and the tailor share. Joint heights are the skeleton's, not the photo model's.

### The corrected formulas `mediapipe_2d_v3`

`measurement/tailor.py` reads the same photos, pose and outlines as `mediapipe_2d_v2` and answers again for the measures that method
read far out: ten of the women's list and seven of the men's. Each is one small formula from the body's outline and height, fitted on
made-up bodies only (`measurement/outline_models.json`); the other measures keep their first formula. Trouser, skirt and gown lengths
then run to the floor, barefoot, and say so (`to_floor`). An outline outside the range the formulas were fitted on is read with the first
formulas and filed under `mediapipe_2d_v2`: no photo is refused for it. `MEASURE_METHOD=mediapipe_2d_v2` goes back without a release.
Every corrected measure stays marked as less certain (flows/vault.md §2) until it passes on people measured by hand.

### The Anny fit `anny_fit_v1` (apparule#410)

`api/segmentation/anny_fit/` is a second estimator beside `mediapipe_2d_v2`, selected by name
(`estimators.build_pipeline("anny_fit_v1")`, `make benchmark METHOD=anny_fit_v1`); the production pipeline, its QC and its
result are unchanged and only the object that answers for the measures differs (`CapturePipeline._estimator`). It also
fits the person's 3D body, for placing clothes. Anny is the body model (ruling C5: code Apache 2.0, assets CC0, default
topology; SMPL and SMPL-X are never loaded). The contract's `method` enum lists `anny_fit_v1`.

The service runs it when `MEASURE_METHOD=anny_fit_v1` (default `mediapipe_2d_v3`): `make up-measure` builds the image with torch and
Anny (`SEGMENTATION_WITH_ANNY=true`, `requirements-anny.txt`) and mounts the weights from `ANNY_FIT_MODELS_DIR`; the service loads the
body at start and stops there when the weights are missing. An image built with `WITH_ANNY=true` (the release image) carries the weights
pinned by SHA-256 in `anny_fit/weights.py`, fetched at build into `ANNY_FIT_MODELS` and refused on any other hash, and Anny's model cache
built at build time (`ANNY_CACHE_DIR`). `MODEL_THREADS` sets torch's threads to the service's vCPUs: torch otherwise starts a thread
per core the host has, not per vCPU of the CPU quota. warp compiles Anny's skinning kernel for a generic x86-64 target, so the kernel the
image build compiled is the one every host loads (`anny_fit/body.py`). Measured on one amd64 host (homebox, lightly loaded, 8 Dec 2026,
image of eedcaa61) at staging's size (1 vCPU, 2 GiB, `MODEL_THREADS=1`) on the Cloud Run code path (the fit inside
`POST /internal/settle`): 4.6 to 5.9 s of service time per capture on a warm instance (84 captures: the 64 held-out synthetic subjects
and 20 repeats), 5.9 to 8.2 s for a capture measured inside a cold start (20 starts), 4.6 to 8.2 s over all 104; 5.7 to 14.6 s from
publish to result on a warm instance, 653 MiB peak; a start with the image's files out of the page cache measured its waiting capture and
opened its port 53 to 100 s after `docker run` (20 starts). Over the 63 of 64 subjects the fit measured, once each, the way the old estimator was
measured, the fit's mean error is 0.50 cm and 2.7 % of measures are off by more than 2 cm (synthetic Anny bodies, not people). Cloud Run's own vCPU, disk and image pull are not in these figures. A measured result
carries its `method`, and common stores it on the session.

- **Features** (`anny_fit/features.py`): from each photo's 33 landmarks and person mask, in units of the person's own mask
  height: the landmarks, and the first, central and last run of mask pixels on 56 rows spread over the body and on 54 rows anchored between
  neck, shoulders, hips, knees and ankles. The typed height scales them to centimetres.
- **Model** (`anny_fit/regress.py`, `anny_fit/train.py`): one small MLP ensemble predicts all 24 measures directly and
  eight Anny shape parameters (age, muscle, weight, proportions, cup size, firmness, two race shares). Weights are a plain
  `net.npz` and `meta.json` in a models folder outside the repository (`ANNY_FIT_MODELS`, default
  `~/work/apparule-ml/models/anny_fit_v1_r3`, the model trained on the arms-down truth under ANSUR's thigh and sleeve); `make anny-fit-train` builds it. Each training capture is shown at its exact
  stature and at two typed heights (off by up to 2 cm, rounded to a cm or an inch), so the model learns the typed height's noise.
- **Refinement** (`anny_fit/refine.py`, `camera.py`, `observations.py`): the predicted body is held fixed and torch Adam fits,
  per photo, the four arm rotations and the camera (yaw, principal point, distance, height, pitch; one shared field of view) to the
  keypoints, the silhouette distance field and the contour. The arms are free over 15 to 85 degrees; no arm angle is assumed.
- **Body** (`anny_fit/body.py`, `tape.py`): the shape parameters, the sex's gender value (clipped to the sex's side of the
  axis) and the height parameter solved from the typed stature give the Anny body, built with its arms hanging (the refined
  arms pose it for the residual check only) and taped by `benchmark/body_truth.py`, the same tape in the same pose that
  measures the truth; a model trained on truth taped another way is not loaded (`truth_pose` in its `meta.json`). A measure is the direct prediction, the tape, or their
  mean, whichever scored lowest on captures held out from training. `CaptureFit.write_body` writes `body.obj`, `body.glb` and the
  parameters (`fit.json`).
- **Refusal**: a capture the model has not seen the like of is refused, never answered. Five checks, in order:
  `ARMS_OUT_OF_RANGE` when the front photo's arm angle, read from the shoulder and wrist landmarks, lies outside the trained
  range (12.3 to 80 degrees: 12.3 is the 0.1th percentile of the training captures' arm angles read from the landmarks, the 99.9th
  percentile is 86.4 and `ARM_CEILING_DEG` stops the range at 80, 6.5 degrees above the highest arms any benchmark set scores
  (73.5) and 5.6 below the lowest T-pose (85.6), so no arm raised toward a T-pose is measured whatever percentile a model was fitted
  with); `UNFAMILIAR_VIEW` when either photo's
  features are far from the training photos of that view (distance in 40 principal components, or what they cannot reproduce;
  the 99.9th percentile of held-out captures, per view); `LOW_CONFIDENCE` when the ensemble's members disagree (capture
  agreement below the floor, the 1st percentile of held-out agreement, 0.776); `BODY_UNREADABLE` when the tape cannot read any
  restart's body; `POOR_FIT` when the refinement residual is above the ceiling (the 99th percentile of held-out residual, 11.90).
  The first two read one photo at a time (`anny_fit/envelope.py`, numpy only), so a mismatched pair, which the agreement floor
  cannot catch, is still refused when either photo is out of range. All limits are written into `meta.json`; a model without
  them does not load. The pipeline reports a refusal as the QC failure `not_measurable` (its text names fitted clothes, the floor, the feet, hair
  and headwear, arms and background) with both poses marked failed. The app asks for both photos again (mobile restarts at Pose 1, web re-opens both dropzones and
  starts a fresh capture); the API also takes a retake ticket for either one pose and keeps the other photo. For
  `anny_fit_v1` a QC failure on the benchmark that is not a photo check is therefore a refusal, and the benchmark report lists the
  estimator's own reason beside the coverage.
  - Why the floor stays at 0.776: pairing the front of one held-out capture with the side of another of the same sex, the floor
    refuses 13.2% of those mismatched pairs and 1.1% of matched ones. Raising it to 0.80, 0.83 or 0.85 refuses 22%, 41% or 56% of
    mismatched pairs, and 3.2%, 10.7% or 21.6% of good captures. The agreement cannot separate a wrong pair from a good capture,
    so the per-photo checks carry the refusal.
  - What the evidence shows. `demo/input/image_test2.jpeg` is a photo of unknown origin with no tape measure: it is unscored and
    proves nothing about accuracy. Its arms are held 87.1 and 86.2 degrees from the body (read from the landmarks), above the 80 degree
    ceiling by 7.1 and 6.2, so it is refused `arms_out_of_range` whatever side photo it is paired with: 64 of 64 pairings with the
    `v2-heldout` sides and 16 of 16 with the `arms_low` sides, through the real pipeline. Before the ceiling the limit was the trained
    86.4 and the margin on that photo 0.7 degrees. The refusal says arms beyond the trained range, not that real photos are out of
    distribution as a class: a real photo with arms at 70 degrees passes the envelope. No real photo has been scored.
  - Synthetic arms raised beyond the range (`arms_t`, 16 subjects, T-pose arms, truth 88.1 to 97.5 degrees) are refused 16 of 16, all
    `arms_out_of_range` (before the 80 degree ceiling: 15, with 1 `low_confidence`).
  - Photos with nobody in them (`python -m anny_fit.probe --sides <arms_low> --limit 1 --other <folder> [--variants SEED]`, through
    `CapturePipeline._measure`, as both views, as front with a synthetic side and as side with a synthetic front): 204 images, each
    resized to 960 by 1280 (136 macOS desktop pictures, 60 texture swatches, 2 scenes from scikit-learn, 2 Stage Manager wallpapers and
    4 synthetic frames: a plain wall, noise, a phone and a laptop; the macOS images are not in the repository and the folder is
    `~/work/apparule-ml/probe/nonbody`). Result for each of the three pairings: 182 `no_body` ("Make sure your whole body is visible")
    and 22 `poor_lighting` (frames too dark or too bright: "Find better lighting, avoid strong backlight", the right advice for those);
    0 `partial_body`, 0 `blurry`, none measured, none reached the estimator. History: 161 of the 204 were told "Hold steady and retake"
    before D26; after it 179 `no_body`, 22 `poor_lighting`, 2 `partial_body` and 1 `blurry`, because the pose model reports a person in
    Valley, iMac Green and The Beach Light (an empty segmentation, or a figure 4% of the frame tall lying on rocks); the person-found row
    (§1, D43) closed that class. The thresholds were chosen on those 204 images and on three variant sets (seeds 1 to 3), so they are tuned to
    them. Held-out check: `--variants` with seeds 11, 12 and 13 never used to choose them, five variants of each image (three random crops at
    100%, 60% and 35% of the sides, a quarter turn, a mirror image), 3,060 frames per pairing: with the person-found row 2,708 `no_body`, 352
    `poor_lighting`, 0 `partial_body`, 0 `blurry`; with the row switched off 2,675 `no_body`, 358 `poor_lighting`, 12 `partial_body` and 15
    `blurry` (27 frames, 0.9%, told the wrong thing). The rule can still miss: in the design variants one frame of a cropped Peak_Dark
    picture (nose 27% of the frame above the ankle, both shoulders on a small silhouette, hips off it) passed the row and fell to `partial_body`, and one frame of The_Lake cropped to 35% (a pose with the nose below the ankles, 1.19 of the frame
    long) passed it and fell to `blurry`.
  - Real people are not lost to the row. Over the 483 synthetic front and side photos of `v2-heldout`, the arm sets and 300 training
    captures, and the 3 benchmark fixtures with the demo photo, 0 fail it; over `v2-heldout` photos cropped with the legs cut off, the head
    cut off, cut at the knees, at the waist and at the chest (640 crops, 612 detected), 0 fail it and each keeps its own copy
    (`partial_body` for the cropped ones). A person shrunk onto a plain frame (the 128 front and side photos of `v2-heldout`, each shrunk to a share of its sides and centred
    on a frame of its own corner colour) is measured by the same row: at 50% the pose model finds 128 of 128, all are figures (127
    `too_far`, 1 passes QC); at 35% (nose to ankle about 22% of the frame) it finds 99 of 128 and 93 are figures (91 `too_far`, 2
    `not_frontal`), while 6 become `no_body` instead of `too_far` because the silhouette is under 0.5% of the frame (2) or also has a
    shoulder off it (4), with the nose to ankle length long enough in all 6; at 25% it finds 9 of 128 and all 9 become `no_body`
    (8 for length, 1 for silhouette and length). The row is therefore not "a figure while it is 20% tall": a small figure also needs its
    silhouette and shoulders. Turned or tilted figures count by pixel distance, so a photo taken with the camera turned a quarter, upside
    down or tilted far is a person and is told `camera_tilt`, never `no_body` (the rotated-photo bullet below); the new rule keeps every
    photo the old one kept (224 uncropped synthetic photos and 508 detected crops: same counts).
    The benchmark is unchanged by the row: `v2-heldout` 63 of 64 answered (subject 048 refused `body_unreadable`), 0.66 and 0.37 cm
    exact, 0.71 and 0.56 typed; `arms_low` 100%, 0.82 and 0.33 cm, 21 of 24 within target; `arms_high` 100%, 0.71 and 0.46 cm, 24 of 24;
    `arms_t` 0 of 16 answered, 16 `arms_out_of_range`; tail 2.7% above 2.0 cm, maximum 7.77 cm.
  - A person turned in the frame is told `camera_tilt`. Both views of the 64 `v2-heldout` subjects were turned a quarter (90 and 270
    degrees) or upside down (180), each with the subject's other view upright, through `CapturePipeline._measure` (`python -m anny_fit.probe --sides <v2-heldout> --turn 90`, 180 and 270): 384 photos, all
    `no_body` before the figure was measured by pixel distance, now 371 `camera_tilt` and 13 `no_body` (3.4%: the selfie segmenter loses a
    sideways figure, so a shoulder lies off its silhouette; 7 of them a profile turned 270 degrees). Eight subjects turned 45 and 70
    degrees: 32 of 32 `camera_tilt`; turned 20 degrees: front 8 of 8, profile 3 of 8 (the other 5 pass QC, with the tilt
    read under 15 degrees, and are refused later as `unfamiliar_view`). The shoulder span
    over torso length of the frontality and profile rows is measured shoulder to hip in any direction, so a turned profile is judged
    a profile and not `not_side_profile`. A tilted figure (more than 15 degrees) needs 40% of the frame height, the `too_far` limit,
    not 20%: the one scenery pose that lies across the frame (The_Beach_Light, 25% long) would otherwise count as a person.
  - What the estimator does not refuse. Anything that passes QC and the per-photo envelope is measured unless the ensemble disagrees.
    The probe measures two cases (first 30 subjects of `v2-heldout`, `--squash` and `--cross-sex`): a front narrowed to a fraction of its
    width and paired with its own side is measured in 30 of 30 at 100%, 20 of 30 at 80% (8 refused `low_confidence`, 1 `body_unreadable`,
    1 `not_frontal`) and 1 of 30 at 60% (15 `not_frontal`, 14 `low_confidence`); a front paired with the side of a subject of the other
    sex is measured in 254 of 450 pairings (56%) and refused `low_confidence` in 196 (44%). A squeezed or mismatched capture is therefore
    often measured, as a thinner or different body. The same-sex floor table above (13.2% of mismatched pairs refused) covers only same-sex
    pairs. The estimator cannot tell a squeezed photo from a thinner person, or a wrong side photo from a right one, and no refusal is
    claimed for them. Only a photo with nobody in it, an arm angle outside the range, or a view unlike the training photos is refused for
    certain, and each of these is tested.
- **Training data** (`make benchmark-synth ARGS="--profile train --seed <S>"`, then `make anny-fit-features`): synthetic
  Anny captures with wider bodies, cameras, lights and clothes than the benchmark sets, drawn
  from seed ranges no benchmark set uses: 12,339 captures used of 12,452 generated (6,000, 2,452 and 4,000); 113 were dropped
  because no person was detected (62, 23 and 28 from the three sets; the earlier text counted 85, the first two sets only);
  of the 12,339, 11,105 trained the model and 1,234 were held out to choose the routes, the limits and the floors. The front arm
  angle differs by set, read from each capture's truth file (`meta.arm_abduction_deg`): the first set (6,000) has front arms 30 to
  60 degrees, none below 30; the second (2,452) and third (4,000, seed 27182818) have 15 to 85, with 499 and 863 captures below 30
  and 508 and 860 at 70 or above. Across all three, 15 to 85 degrees, 10.9% below 30 (1,362 of 12,452; 5.9% of the first two sets),
  and the side arm 0 to 20 (first set) or 3 to 15. An earlier text said every set ran 15 to 85 and that about 70% of the first two
  never showed arms below 30; the measured share is 94.1% (7,953 of 8,452). Everything it
  learns is SYNTHETIC; no real photo has been scored (ruling C20). `v2-heldout` and the arm sets are never trained or tuned on,
  but they informed design choices: which refusal checks to add, the arm range and the choice to generate more captures were all
  made after reading their scores. Their numbers are therefore a development check, not an untouched test.
- **Measured (SYNTHETIC)**: trained on CPU for 5 members of 100 epochs. Scored on `v2-heldout` (64 subjects, seeds no
  training capture uses), whose bodies the model has never seen but whose renderer it has, and on three arm sets of 16 subjects;
  these are not scores on real people. Coverage is the share of subjects the model answered; the rest were refused and are not
  in the error figures.

  | v2-heldout, SYNTHETIC | Height | Coverage | Circumferences within target | Lengths within target | Median MAE circumferences | Median MAE lengths |
  | --------------------- | ------ | -------: | ---------------------------: | --------------------: | ------------------------: | -----------------: |
  | `mediapipe_2d_v2`     | exact  |     100% |                      0 of 10 |               2 of 14 |                   7.30 cm |            2.48 cm |
  | `mediapipe_2d_v2`     | typed  |     100% |                      0 of 10 |               2 of 14 |                   7.38 cm |            2.48 cm |
  | `anny_fit_v1`         | exact  | 98.4% (63 of 64) |                     10 of 10 |              14 of 14 |                   0.66 cm |            0.37 cm |
  | `anny_fit_v1`         | typed  | 98.4% (63 of 64) |                     10 of 10 |              14 of 14 |                   0.71 cm |            0.56 cm |

  | Arm sets, SYNTHETIC, exact height | Arms                           | Coverage | Circumferences within target | Lengths within target | Median MAE circumferences | Median MAE lengths |
  | --------------------------------- | ------------------------------ | -------: | ---------------------------: | --------------------: | ------------------------: | -----------------: |
  | `anny_fit_v1`                     | 15 to 25 degrees (16 subjects) |     100% |                       9 of 10 |              12 of 14 |                   0.82 cm |            0.33 cm |
  | `anny_fit_v1`                     | 65 to 75 degrees (16 subjects) |     100% |                      10 of 10 |              14 of 14 |                   0.71 cm |            0.46 cm |
  | `anny_fit_v1`                     | T-pose, 88 to 98 degrees, beyond the trained range (16 subjects) |  0% (0 of 16) |                   none scored |            none scored |                         none |               none |

  The medians hide the tail. Every error beyond 2.0 cm is counted here (each subject and measure scored; exact height unless
  noted; the report's Tail section and `tail.csv` carry the same figures):

  | Set, SYNTHETIC | Errors scored | Share above 2.0 cm | 95th percentile | Maximum | Worst cases (cm) |
  | -------------- | ------------: | -----------------: | --------------: | ------: | ---------------- |
  | `v2-heldout`, exact | 1,010 | 2.7% | 1.45 cm | 7.77 cm | `top_length` +7.8 (subject_046_men) and -6.6 (subject_062_men), `under_bust` -4.8 (subject_057_women) |
  | `v2-heldout`, typed | 1,010 | 2.5% | 1.69 cm | 10.46 cm | `under_bust` -10.5 and `shoulder_to_under_bust` +6.2 (subject_057_women), `top_length` +7.3 (subject_046_men) |
  | arms 15 to 25 degrees | 256 | 3.9% | 1.78 cm | 14.14 cm | `shoulder_to_under_bust` -14.1 and `under_bust` +11.8 (subject_001_women), `top_length` -10.1 (subject_008_men) |
  | arms 65 to 75 degrees | 256 | 5.1% | 2.00 cm | 4.03 cm | `under_bust` +4.0 (subject_011_women), `waist` -3.4 (subject_007_women) |

  A subject's worst measure can be 5 to 14 cm out while the median stays under 1 cm; `under_bust`, `shoulder_to_under_bust` and
  `top_length` carry the tail on every set.

  `anny_fit_v1` scores 63 of the 64 `v2-heldout` subjects: `subject_048_men` (196 cm, heavy) is refused, `body_unreadable`
  (the tape cannot read the fitted body). On the arm sets the 15 to 25 degree misses are `under_bust` (2.56 cm), `shoulder_to_under_bust`
  (2.38 cm, target 1.5) and `top_length` (1.78 cm, target 1.5). A capture takes a median 2.6 to 3.1 s through the whole pipeline on a loaded
  machine (the refinement is most of it).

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

The thresholds version is `qc-2026-12-31` (`qc-2026-12-30` before a loose hem was refused, `qc-2026-12-29` before a robe or long skirt was refused, `qc-2026-12-05` before the outline had to end where the body does, `qc-2026-12-04` before a turned or tilted figure counted by pixel distance, `qc-2026-10-21` before the person-found row, `qc-2026-10-19` before the side-pose and on-the-person revisions). All constants above live in `api/segmentation/app/config.py :: QCThresholds` (one dataclass; the v2 calibration constants beside it in `Calibration`),
logged (as config, not per-image) at service start, echoed into
`pipeline_meta.qc.thresholds_version` per session so historical sessions
remain interpretable after tuning.

## 6. Acceptance

- [x] Golden image set: ≥1 fixture per fail code + 5 passing fixtures per
      pose; synthetic (`api/segmentation/tests/fixtures/qc`, `make golden-qc`)
- [x] Threshold changes bump `thresholds_version`; old sessions untouched (`api/segmentation/tests/test_qc_thresholds_version.py` pins each released version to the fingerprint of its values; the result echoes the version, `pipeline.py:88`)
- [x] First-failure-only reporting verified per pose (multi-fault fixture);
      a pose-2 failure leaves the accepted pose-1 image undisturbed
- [x] Confidence values populate and render; manual rows null (`api/segmentation/tests/test_estimate.py::test_confidence_in_unit_range_and_sharpness_lowers_it`; the API keeps it: `TestCaptureFlow`; the chip: `web/src/components/ui/MeasurementCard.test.tsx`, `mobile/flutter/test/src/core/ui/capture_results_test.dart`; manual rows null: `TestManualMeasurementsCarryNoConfidence`)
- [x] Height correction ships behind `pipeline_meta.method` rev with the
      benchmark harness comparing before/after against tape measurements
      (resolved by decision: the stature share shipped as `mediapipe_2d_v2` at 0.80, a new method id and never a silent change; the typed-height correction was scored against the tapes by `dataset_validation/accuracy.py::height_correction` and not kept, `docs/measurement/real-people-accuracy.md`)
- [x] `height_suspect` hint ("double-check your height", §3) — shown on
      the web and mobile results from `pipeline_meta.qc.height_suspect`
      [#381, #382]
