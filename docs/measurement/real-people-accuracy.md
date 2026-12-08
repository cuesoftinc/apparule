# Measurement model, round 2: fixes scored on held-out real people

> Rulings C58 and C71: the model is built and validated on public datasets of real people; the owner's own photos and tape are the owner's held-out test and are never used here. Ruling C20: every score below is on **SYNTHETIC photos** (Anny bodies fitted to real people's tape, then rendered), never on photos of people.
> Branch `feature/measurement/real-people-accuracy`, from `feature/measurement/dataset-validation` (round 1: [dataset-validation.md](dataset-validation.md)). Source level: full code and data files, the runs named in [Rerun](#rerun). Tables between the `written by` markers come from `python -m dataset_validation.accuracy tables --final`; the text around them is by hand.

## Summary

- **Made.** (1) Every measure is now taped with the arms hanging, the truth and the estimate alike (ANSUR II's posture, handbook 6.4.74); the 12,338 training captures were re-taped from their phenotypes and the model retrained. (2) A training set drawn over the ranges the estimator's body builder allows (gender within its side, proportions 0 to 1, age to Anny's "old", front arms from 12 degrees; 1,986 captures) was added and the model retrained. (3) An optional typed weight: each girth is moved towards the height-and-weight guess by a share fitted on the tune half, and released only where the photo reading beats that guess, otherwise withheld as not measured well. (5) Tests pin the 15 degree tilt cutoff on both QC rules. Routes are now chosen on every held-out training capture instead of 200.
- **Tried and not kept**: routes re-chosen on the stand-ins' tune half (moved no scored MAE by more than 0.15 cm either way); taking the mean over-report off a reported height (women 1.24, men 2.28 cm, from ANSUR outside the sample: lengths improve, chest, thigh and women's waist worsen, no net gain).
- **Held-out real-people stand-ins (wide set, 108 per sex), meets / unresolved / misses, before to after.** Measured height: women 8/4/3 to 9/5/1, men 2/6/6 to 3/6/5. Typed height: women 4/9/2 to 6/9/0, men 1/4/9 to 1/7/6. The trained-range set: women 9/3/3 to 8/5/2 and 6/8/1 to 6/9/0, men 2/6/6 to 2/8/4 and 0/4/10 to 0/6/8.
- **The sleeve is fixed by the definition**: 4.17 to 1.58 cm (women) and 3.05 to 1.55 (men) at measured height on the wide set, 4.17 to 1.56 and 3.05 to 1.61 on the trained one. It is still unresolved because the stand-in body's own arm is 1.40 and 1.51 cm off the tape.
- **Wider training bought the girths and trunk lengths on bodies outside the old ranges** (wide set, measured height): women's waist 2.26 to 1.60 (now meets), bust 1.64 to 1.53; men's waist 2.05 to 1.47, top length 2.94 to 1.91, neck 2.60 to 1.78, thigh 2.24 to 2.04.
- **Men's chest got worse**: 2.03 to 2.63 cm (wide), 1.79 to 2.47 (trained). It is now taped as ANSUR tapes it, with the arms hanging, and the stand-in body's own arms-down chest is 2.38 cm off the tape (bias -2.19): no Anny body in these ranges holds a soldier's chest together with his neck, arm and thigh (round 1, C2). The 45 degree tape read the same bodies about 2 cm larger, which happened to cancel that.
- **A typed weight** (reported height and weight) releases women's bust, waist and hip and men's chest, waist and thigh, and withholds women's thigh, knee and upper arm and men's hip, knee, biceps and neck, where the guess from height and weight beats the photos on these bodies. Men's chest 2.60 to 2.33, waist 2.08 to 1.80, thigh 1.91 to 1.69 at typed height. Three of the withheld girths meet the target from the photos alone at typed height (women's upper arm 1.09 and knee 1.67, men's knee 1.54).
- **Synthetic held-out sets** (arms-down truth): every set and sex keeps the same number of measures within target as before (v2-heldout 18 of 18 and 14 of 14, arms_low 16 of 18 and 13 of 14, arms_high 18 of 18 and 14 of 14); of 192 paired before-after comparisons 17 are better and 5 worse (by 0.08 to 0.48 cm, four of them on arms_high's 8 bodies per sex), about what chance gives at a 95% interval (4.8 of 192). arms_t is still refused 16 of 16. The arms-low misses remain: under bust 2.26 (from 2.56), shoulder to under bust 2.42 (2.40), men's top length 2.01 (1.77).
- **Stopped** with misses left: the two changes after the wider training (tuned routes, the typed-height correction) brought no gain, and what is left is not the photo reading. At measured height the estimate is within 0.2 to 1.0 cm of the stand-in body it was shown on every measure of the wide set, while on each miss the closest Anny body to the person is itself 1.4 to 2.4 cm off the tape. **The limit is the body model** (Anny's shape space cannot take these people's proportions), then the **proxy definitions** (gown length, top length, shin, inseam and neck are not taped the way ANSUR tapes them) and **the typed height** (the soldiers report 2.3 cm too tall, men; it costs men 0.3 to 0.9 cm on lengths, hip and neck). Real photos (clothes, hair, light, cameras) are not measured at all.


## What is scored

**Real people, as stand-ins.** No public set pairs photos of people with their tape. Round 1 (section E) fitted an Anny body to each of 432 ANSUR II soldiers' own tape (216 women, 216 men, stratified by height and BMI and weighted back to the survey) and rendered it as the capture guide's front and side photos. Two such sets are scored here:

- **wide**: the bodies of round 1's `all_matched_wide` fit (gender over its whole side, age and proportions over 0 to 1). They are closer to the people: on the held-out half their own arms-down tape is off the soldiers' by a weighted MAE of 0.71 to 1.68 cm per measure (women) and 1.09 to 2.38 (men), against 0.72 to 2.07 and 1.06 to 2.69 for the trained-range fit. This is the main set; its photos were rendered for this round (`dataset_validation/photos.py render --run all_matched_wide`).
- **trained**: the bodies of `all_matched` (the estimator's trained ranges), the photos round 1 scored, kept so this round compares with that one.

Each score is the estimate against the soldier's ANSUR II tape. Beside it: the height-and-weight guess (least squares on every ANSUR subject outside the 432), the **stand-in body against the tape** (the fitted body's own arms-down tape: what a perfect reading of these photos would still leave, the body model's share) and the **photo reading against the stand-in** (the estimate against that body: the estimator's share).

**A fixed held-out half.** Each stratum of the 432 (height tercile by BMI band, 12 subjects) is split in two by a fixed seed (`accuracy.SPLIT_SEED`, 20261208): 108 women and 108 men are **scored**, the other 108 and 108 are the **tune** half. Nothing is chosen or fitted on the scored half; the only thing fitted to real people, the typed-weight gate, is fitted on the tune half of the wide set. Training and its route choice use synthetic captures only.

**Synthetic held-out sets.** v2-heldout (64), arms_low (16, front arms 15 to 24 degrees), arms_high (16, 66 to 74) and arms_t (16, 88 to 98), with their truth re-taped arms down (`benchmark/synth/retape.py`). The estimator before is scored on the truth it was built for (front-pose mesh), the estimator after on the arms-down truth, and the change is a paired bootstrap over subjects ("worse" only when the whole 95% interval of the change is above zero).

**Intervals and verdicts** are round 1's: weighted MAE with a 95% bootstrap interval over subjects (2,000 draws); **meets** when the whole interval is at or under the target (2.0 cm girths, 1.5 cm lengths), **misses** when it is wholly above, **unresolved** otherwise. With 108 per sex the intervals are about 1.4 times round 1's, so more rows are unresolved.

**Before** is the estimator on main (`anny_fit_v1`, its 4 Dec model) through the full service pipeline: round 1's records for the trained set, a new run of the same code for the wide set. **After** is the final model of this round through the same full pipeline (QC, detection, refinement, refusals); the steps between were scored from cached photo features (`accuracy.py predict`: the learned part and the arms-down tape, no refinement), which agree with the full pipeline on the final model to within 0.03 cm on every measure (the full pipeline also refuses one capture QC finds two people in).

## The fixes

### 1. Tape with the arms hanging

The truth and the estimator taped each body in the front photo's pose (arms 15 to 85 degrees out), so the sleeve read 2.8 to 4.6 cm shorter and men's chest 1.3 to 2.1 cm larger than a tape on the same body with the arms down (round 1, C3). ANSUR II tapes standing, arms straight and hanging with the elbows lightly touching the sides (handbook 6.4, 6.4.74), and so does a tailor. Now:

- `anny_fit/body.py` hangs both arms 5 degrees from the sides (`DOWN_DEG`, the oracle fit's posture: 5 degrees keeps an arm off a heavy hip) with a solver on the bone poses alone, run to convergence (within 0.05 degrees; on one body the generator's 36-step pose left the forearm 6 degrees forward). `anny_fit/tape.py` tapes that body; the refined front pose is kept for the residual check and the overlay. On 8 fitted bodies its tape matches the oracle fit's own arms-down tape to 0.03 cm.
- `benchmark/body_truth.py` cuts the arm girth on the arm's own vertices, because a hanging arm can meet the trunk: before this, the hanging arm girth of the heaviest held-out women read up to 79 cm over the raised one (95th percentile of 12 checked). The front-pose truth is unchanged by it (0.01 cm on the 64 v2-heldout bodies).
- `benchmark/synth/generate.py` tapes new truth arms down; `benchmark/synth/retape.py` re-taped the old sets from their recorded phenotypes. Rebuilt in the recorded front pose they land on the stored truth within 0.09 cm on v2-heldout; on the training sets a few fragile landmarks move (the bust apex section, up to 1.9 cm on one body in 100). On the same bodies, arms down minus the old truth (mean over each set checked): sleeve +2.85 to +3.64 cm, chest -1.06 to -1.93, bust -0.61 to -0.75, neck +0.16 to +0.20, the women's front lengths through the bust apex about 0 on average but -1.8 to +1.3 at the 5th and 95th percentiles; waist, hip, thigh, knee and leg lengths 0.00.
- `anny_fit/estimate.py` will not load a model whose truth was taped another way (`truth_pose` in `meta.json`), so a front-pose model cannot be paired with the arms-down tape. The new model lives in `~/work/apparule-ml/models/anny_fit_v1_r2`, the default folder now (`docker-compose.yml`, `.env.example`).

Retrained on the re-taped sets (`fix1b`, 11,104 training captures and 1,234 held out) and scored from cached features, the sleeve came to 1.66 and 1.54 cm on the wide stand-ins. The same retraining moved women's bust and waist on the wide set from 1.64 to 1.87 and 2.26 to 2.49: another training of the same network reads bodies outside its ranges differently, and fix 2 is what brought them down. Keeping the old model and reading only its pose measures off the arms-down tape was scored too and rejected: its other front lengths keep the old pose-dependent truth (women's shoulder to waist +0.37 [+0.13, +0.63] cm worse on v2-heldout).

### 2. Train over the ranges the body builder allows

The estimator was trained with gender 0.9 to 1.0 (women) and 0 to 0.1 (men), age 0.3 to 0.85 and proportions 0.05 to 0.95, while real people fitted with the wider ranges sit at those limits (round 1, C1, C6). Profile `train-wide` (`benchmark/synth/generate.py`) draws gender over each sex's whole side (0.5 to 1.0, 0 to 0.5), proportions 0 to 1, age 0.3 to 1.0 and front arms 12 to 80 degrees; 2,000 captures were drawn on homebox (seed 16180339) and 1,986 kept (14 with no person found), and the model was retrained on all four sets (`fix2`: 12,892 training captures, 1,432 held out). These ranges come from the body builder and the arm range from the arms-low misses; nothing in them was fitted to the soldiers.

What it changed, beside the photo reading against the stand-in body (wide set, measured height): women's waist 2.49 to 1.61 (reading 1.69 to 1.02), bust 1.87 to 1.54 (1.39 to 0.85); men's top length 2.39 to 1.91 (1.20 to 0.72), neck 2.10 to 1.78, thigh 2.29 to 2.04, biceps 1.81 to 1.72; men's hip went the other way, 2.38 to 2.59. The refusal limits follow the new training set by their own rules: the envelope's arm range is now 9.1 to 80 degrees (was 12.3 to 80; D21's 0.1th percentile of the training arms), the agreement floor 0.760 (0.776; D22's 1st percentile) and the residual ceiling 15.8 (11.9; the 99th percentile).

### 3. An optional typed weight

`AnnyFit.fit(..., weight_kg=...)` and the pipeline's `weight_kg` on a capture message (`anny_fit/estimate.py` `gated`). For each girth the model's `weight_gate` holds the least-squares guess from reported height and weight (fitted on every ANSUR subject outside the 432, the inputs a customer types), the share by which the photo estimate is moved towards it, and whether it is released. Both were fitted on the tune half of the wide set (`dataset_validation/accuracy.py` `fit_gate`): the share by least squares, release only where the photo reading alone beats the guess by 0.05 cm; a blend that leans on the guess is the guess, not a measurement. A person's girth is also withheld when the photo reading lies more than 3 of the guess's own spreads from it. Lengths are left as the photos read them. Without a weight nothing changes.

The capture message's schema (`api/common/contract/capture.ready.schema.json`, `additionalProperties: false`) has no `weight_kg`, and neither the API nor the apps ask for one; until they do this code is not reached in the service.

### 4. Arms held low

train-wide draws front arms from 12 degrees. On arms_low (15 to 24 degrees) under bust went from 2.56 to 2.26 cm (measured height) and 2.80 to 2.18 (typed); shoulder to under bust (2.40 to 2.42) and men's top length (1.77 to 2.01) did not move beyond their noise. Nothing public tapes the under bust, so these three are synthetic only. With arms that low the arm covers the side of the chest in the front photo; the capture guide asks for 40 to 50 degrees and the envelope still accepts 9.1.

### 5. The 15 degree tilt cutoff

`tests/test_qc.py`: a figure 32% of the frame long is a person 0.3 degrees under `QC.max_tilt_degrees` and nobody found 0.3 degrees over it (`qc/person.py`), and the pose check says `camera_tilt` only past the cutoff on its own axis (`qc/pose.py`), front and side. Each guard was broken by a degree and its test failed (2 failures each), then restored.

### 6. From the error analysis

- **Routes on every held-out capture.** The route of each measure (direct prediction, tape, or their mean) was chosen on 200 held-out captures, and under bust's chosen route, the mean, scored 2.25 cm on those 200 while the direct route scored 1.82 over all 1,234. The arms-down tape needs no photo, so routes are now chosen on every held-out capture (`evaluate.hanging_measures`); the refinement still runs on 200 for the residual ceiling.
- **Routes re-chosen on the stand-ins** (`accuracy.tune_routes`, kept only where the tune half gains 0.05 cm and the synthetic held-out captures lose no more): chest, gown length and hip changed and moved the scored MAEs by -0.15 to +0.08 cm. Not kept.
- **The typed height.** ANSUR's soldiers report a height 1.24 (women) and 2.28 cm (men) above their stature (outside the sample); the estimator builds the body to the typed height. Taking that mean off before measuring (`--heights self_corrected`, scored on the arms-down retrain) helps men's hip (3.43 to 2.67), top length and trouser lengths and hurts chest (2.64 to 2.98), thigh and women's waist and sleeve: no net gain, and the offset is a soldiers' habit, not necessarily a customer's. Not kept.


## Before and after

Before: `anny_fit_v1` on main with its 4 Dec model. After: this round's model (`anny_fit_v1_r2`: fix 2 with the weight gate), both through the full pipeline. "With typed weight" runs the after estimates through the model's gate (fitted on the tune half: measured weight with the measured height, reported weight with the reported height). Each stand-in table is followed, after them all, by the steps that led there (fixes 1 and 2 scored from cached features, which agree with the full pipeline to 0.03 cm) and by the synthetic sets.

<!-- written by `python -m dataset_validation.accuracy tables --final` from a `compare` result -->

Meets / unresolved / misses:

| Stand-ins | Height | Sex | Before | After | After, with typed weight (girths released) |
| --- | ---: | ---: | ---: | ---: | ---: |
| wide | measured height | women | 8 / 4 / 3 | 9 / 5 / 1 | 8 / 3 / 1 (3 of 6) |
| wide | measured height | men | 2 / 6 / 6 | 3 / 6 / 5 | 2 / 4 / 3 (2 of 7) |
| wide | typed (reported) height | women | 4 / 9 / 2 | 6 / 9 / 0 | 4 / 8 / 0 (3 of 6) |
| wide | typed (reported) height | men | 1 / 4 / 9 | 1 / 7 / 6 | 1 / 5 / 4 (3 of 7) |
| trained | measured height | women | 9 / 3 / 3 | 8 / 5 / 2 | 7 / 3 / 2 (3 of 6) |
| trained | measured height | men | 2 / 6 / 6 | 2 / 8 / 4 | 1 / 7 / 1 (2 of 7) |
| trained | typed (reported) height | women | 6 / 8 / 1 | 6 / 9 / 0 | 4 / 7 / 1 (3 of 6) |
| trained | typed (reported) height | men | 0 / 4 / 10 | 0 / 6 / 8 | 0 / 6 / 4 (3 of 7) |

#### wide stand-ins, measured height, women (answered 107 of 108; refused {'multiple_bodies': 1})

| Measure | Match | Target (cm) | Before: MAE [95% CI] | Before | After: MAE [95% CI] | After | Bias after | With typed weight: MAE [95% CI] (released) | With weight | Height-and-weight guess | Stand-in body against tape | Photo reading against stand-in |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | direct | 1.5 | 1.13 [0.97, 1.30] | meets | 1.09 [0.93, 1.25] | meets | -0.42 | 1.09 [0.93, 1.25] (107 of 107) | meets | 1.01 | 1.00 | 0.32 |
| `bust` | direct | 2.0 | 1.64 [1.37, 1.91] | meets | 1.53 [1.27, 1.80] | meets | +0.78 | 1.53 [1.27, 1.80] (106 of 107) | meets | 3.22 | 1.11 | 0.85 |
| `waist` | proxy | 2.0 | 2.26 [1.92, 2.61] | unresolved | 1.60 [1.33, 1.89] | meets | -0.84 | 1.60 [1.33, 1.89] (107 of 107) | meets | 3.52 | 1.09 | 1.02 |
| `hip` | direct | 2.0 | 1.55 [1.29, 1.81] | meets | 1.63 [1.36, 1.93] | meets | +0.79 | 1.60 [1.34, 1.88] (107 of 107) | meets | 2.20 | 1.42 | 0.86 |
| `shoulder_to_bust_point` | proxy | 1.5 | 1.46 [1.23, 1.70] | unresolved | 1.34 [1.11, 1.58] | unresolved | -0.43 | 1.34 [1.11, 1.58] (107 of 107) | unresolved | 1.78 | 1.04 | 0.64 |
| `shoulder_to_waist` | proxy | 1.5 | 1.75 [1.51, 2.00] | misses | 1.53 [1.32, 1.75] | unresolved | -0.42 | 1.53 [1.32, 1.75] (107 of 107) | unresolved | 1.72 | 1.35 | 0.47 |
| `half_length` | proxy | 1.5 | 1.25 [1.08, 1.43] | meets | 1.24 [1.07, 1.42] | meets | -0.07 | 1.24 [1.07, 1.42] (107 of 107) | meets | 1.94 | 1.09 | 0.59 |
| `waist_to_knee` | proxy | 1.5 | 1.13 [0.96, 1.30] | meets | 1.03 [0.88, 1.18] | meets | +0.41 | 1.03 [0.88, 1.18] (107 of 107) | meets | 1.33 | 0.83 | 0.41 |
| `gown_length` | proxy | 1.5 | 2.34 [2.12, 2.59] | misses | 1.95 [1.70, 2.20] | misses | -1.94 | 1.95 [1.70, 2.20] (107 of 107) | misses | 0.84 | 1.57 | 0.60 |
| `skirt_length` | proxy | 1.5 | 0.80 [0.66, 0.95] | meets | 0.75 [0.62, 0.88] | meets | -0.32 | 0.75 [0.62, 0.88] (107 of 107) | meets | 1.39 | 0.71 | 0.22 |
| `trouser_length` | proxy | 1.5 | 0.90 [0.78, 1.02] | meets | 0.86 [0.74, 0.97] | meets | +0.52 | 0.86 [0.74, 0.97] (107 of 107) | meets | 1.39 | 0.76 | 0.24 |
| `thigh` | direct | 2.0 | 1.93 [1.62, 2.24] | unresolved | 1.91 [1.64, 2.20] | unresolved | -1.50 | withheld |  | 1.80 | 1.68 | 0.54 |
| `knee` | proxy | 2.0 | 1.69 [1.40, 2.04] | unresolved | 1.68 [1.40, 2.01] | unresolved | -1.17 | withheld |  | 1.34 | 1.64 | 0.38 |
| `sleeve_length` | direct | 1.5 | 4.17 [3.86, 4.50] | misses | 1.58 [1.33, 1.85] | unresolved | -1.25 | 1.58 [1.33, 1.85] (107 of 107) | unresolved | 1.42 | 1.40 | 0.27 |
| `sleeve_width` | proxy | 2.0 | 1.07 [0.91, 1.25] | meets | 1.01 [0.83, 1.20] | meets | +0.24 | withheld |  | 1.10 | 1.14 | 0.56 |

#### wide stand-ins, measured height, men (answered 105 of 108; refused {'body_unreadable': 3})

| Measure | Match | Target (cm) | Before: MAE [95% CI] | Before | After: MAE [95% CI] | After | Bias after | With typed weight: MAE [95% CI] (released) | With weight | Height-and-weight guess | Stand-in body against tape | Photo reading against stand-in |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | direct | 1.5 | 1.29 [1.11, 1.49] | meets | 1.26 [1.06, 1.46] | meets | +0.25 | 1.26 [1.06, 1.46] (105 of 105) | meets | 1.08 | 1.09 | 0.37 |
| `chest` | direct | 2.0 | 2.03 [1.65, 2.45] | unresolved | 2.63 [2.17, 3.14] | misses | -2.35 | 2.30 [1.88, 2.76] (105 of 105) | unresolved | 2.57 | 2.38 | 0.83 |
| `waist` | proxy | 2.0 | 2.05 [1.73, 2.42] | unresolved | 1.47 [1.26, 1.70] | meets | +0.07 | 1.43 [1.20, 1.67] (105 of 105) | meets | 3.42 | 1.20 | 0.89 |
| `top_length` | proxy | 1.5 | 2.94 [2.54, 3.35] | misses | 1.91 [1.61, 2.21] | misses | +1.79 | 1.91 [1.61, 2.21] (105 of 105) | misses | 1.55 | 1.42 | 0.72 |
| `thigh` | direct | 2.0 | 2.24 [1.90, 2.60] | unresolved | 2.04 [1.73, 2.40] | unresolved | -1.62 | withheld |  | 1.73 | 1.81 | 0.50 |
| `hip` | direct | 2.0 | 2.72 [2.37, 3.10] | misses | 2.59 [2.25, 2.95] | misses | +2.45 | withheld |  | 2.13 | 2.22 | 0.87 |
| `knee` | proxy | 2.0 | 1.59 [1.34, 1.85] | meets | 1.64 [1.39, 1.91] | meets | -1.32 | withheld |  | 1.15 | 1.71 | 0.29 |
| `shin` | proxy | 1.5 | 1.90 [1.63, 2.17] | misses | 1.95 [1.66, 2.24] | misses | +1.73 | 1.95 [1.66, 2.24] (105 of 105) | misses | 1.29 | 1.67 | 0.43 |
| `waist_to_knee` | proxy | 1.5 | 1.49 [1.25, 1.76] | unresolved | 1.46 [1.22, 1.70] | unresolved | -0.80 | 1.46 [1.22, 1.70] (105 of 105) | unresolved | 1.47 | 1.20 | 0.43 |
| `trouser_length` | proxy | 1.5 | 1.54 [1.30, 1.80] | unresolved | 1.52 [1.29, 1.76] | unresolved | +0.89 | 1.52 [1.29, 1.76] (105 of 105) | unresolved | 1.79 | 1.45 | 0.26 |
| `trouser_inseam` | proxy | 1.5 | 1.91 [1.64, 2.19] | misses | 1.76 [1.51, 2.03] | misses | +1.32 | 1.76 [1.51, 2.03] (105 of 105) | misses | 1.83 | 1.67 | 0.29 |
| `biceps` | proxy | 2.0 | 1.90 [1.64, 2.17] | unresolved | 1.72 [1.44, 2.01] | unresolved | +0.91 | withheld |  | 1.37 | 1.77 | 0.72 |
| `sleeve_length` | direct | 1.5 | 3.05 [2.71, 3.41] | misses | 1.55 [1.30, 1.80] | unresolved | +0.09 | 1.55 [1.30, 1.80] (105 of 105) | unresolved | 1.47 | 1.51 | 0.22 |
| `neck` | proxy | 2.0 | 2.60 [2.27, 2.91] | misses | 1.78 [1.51, 2.07] | unresolved | +1.72 | withheld |  | 1.13 | 1.43 | 0.59 |

#### wide stand-ins, typed (reported) height, women (answered 107 of 108; refused {'multiple_bodies': 1})

| Measure | Match | Target (cm) | Before: MAE [95% CI] | Before | After: MAE [95% CI] | After | Bias after | With typed weight: MAE [95% CI] (released) | With weight | Height-and-weight guess | Stand-in body against tape | Photo reading against stand-in |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | direct | 1.5 | 1.08 [0.92, 1.24] | meets | 1.06 [0.91, 1.23] | meets | -0.25 | 1.06 [0.91, 1.23] (107 of 107) | meets | 1.06 | 1.00 | 0.38 |
| `bust` | direct | 2.0 | 1.96 [1.63, 2.29] | unresolved | 1.91 [1.60, 2.23] | unresolved | +1.25 | 1.89 [1.57, 2.22] (106 of 107) | unresolved | 3.50 | 1.11 | 1.21 |
| `waist` | proxy | 2.0 | 2.07 [1.76, 2.40] | unresolved | 1.62 [1.35, 1.90] | meets | -0.38 | 1.62 [1.36, 1.91] (106 of 107) | meets | 3.99 | 1.09 | 1.18 |
| `hip` | direct | 2.0 | 1.73 [1.43, 2.02] | unresolved | 1.86 [1.56, 2.17] | unresolved | +1.27 | 1.81 [1.53, 2.09] (105 of 107) | unresolved | 2.51 | 1.42 | 1.12 |
| `shoulder_to_bust_point` | proxy | 1.5 | 1.46 [1.23, 1.70] | unresolved | 1.31 [1.09, 1.55] | unresolved | -0.29 | 1.31 [1.09, 1.55] (107 of 107) | unresolved | 1.81 | 1.04 | 0.57 |
| `shoulder_to_waist` | proxy | 1.5 | 1.72 [1.47, 1.97] | unresolved | 1.46 [1.26, 1.69] | unresolved | -0.19 | 1.46 [1.26, 1.69] (107 of 107) | unresolved | 1.78 | 1.35 | 0.53 |
| `half_length` | proxy | 1.5 | 1.29 [1.11, 1.48] | meets | 1.35 [1.18, 1.53] | unresolved | +0.24 | 1.35 [1.18, 1.53] (107 of 107) | unresolved | 1.95 | 1.09 | 0.73 |
| `waist_to_knee` | proxy | 1.5 | 1.31 [1.12, 1.51] | unresolved | 1.18 [1.01, 1.38] | meets | +0.77 | 1.18 [1.01, 1.38] (107 of 107) | meets | 1.48 | 0.83 | 0.72 |
| `gown_length` | proxy | 1.5 | 1.84 [1.58, 2.12] | misses | 1.55 [1.31, 1.78] | unresolved | -1.16 | 1.55 [1.31, 1.78] (107 of 107) | unresolved | 1.63 | 1.57 | 1.10 |
| `skirt_length` | proxy | 1.5 | 1.04 [0.91, 1.18] | meets | 1.05 [0.92, 1.19] | meets | +0.24 | 1.05 [0.92, 1.19] (107 of 107) | meets | 1.86 | 0.71 | 0.82 |
| `trouser_length` | proxy | 1.5 | 1.36 [1.17, 1.57] | unresolved | 1.34 [1.14, 1.56] | unresolved | +1.09 | 1.34 [1.14, 1.56] (107 of 107) | unresolved | 1.86 | 0.76 | 0.89 |
| `thigh` | direct | 2.0 | 1.79 [1.49, 2.12] | unresolved | 1.78 [1.48, 2.08] | unresolved | -1.20 | withheld |  | 1.93 | 1.68 | 0.72 |
| `knee` | proxy | 2.0 | 1.68 [1.40, 2.04] | unresolved | 1.67 [1.37, 1.97] | meets | -1.01 | withheld |  | 1.50 | 1.64 | 0.50 |
| `sleeve_length` | direct | 1.5 | 3.86 [3.54, 4.21] | misses | 1.49 [1.26, 1.73] | unresolved | -0.89 | 1.49 [1.26, 1.73] (107 of 107) | unresolved | 1.51 | 1.40 | 0.51 |
| `sleeve_width` | proxy | 2.0 | 1.07 [0.89, 1.24] | meets | 1.09 [0.91, 1.28] | meets | +0.43 | withheld |  | 1.21 | 1.14 | 0.56 |

#### wide stand-ins, typed (reported) height, men (answered 104 of 108; refused {'body_unreadable': 4})

| Measure | Match | Target (cm) | Before: MAE [95% CI] | Before | After: MAE [95% CI] | After | Bias after | With typed weight: MAE [95% CI] (released) | With weight | Height-and-weight guess | Stand-in body against tape | Photo reading against stand-in |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | direct | 1.5 | 1.43 [1.22, 1.65] | unresolved | 1.36 [1.16, 1.58] | unresolved | +0.57 | 1.36 [1.16, 1.58] (104 of 104) | unresolved | 1.06 | 1.09 | 0.70 |
| `chest` | direct | 2.0 | 2.66 [2.19, 3.17] | misses | 2.60 [2.12, 3.11] | misses | -1.47 | 2.33 [1.91, 2.79] (103 of 104) | unresolved | 3.14 | 2.37 | 1.44 |
| `waist` | proxy | 2.0 | 2.78 [2.37, 3.30] | misses | 2.08 [1.69, 2.57] | unresolved | +0.94 | 1.80 [1.50, 2.13] (103 of 104) | unresolved | 3.79 | 1.20 | 1.81 |
| `top_length` | proxy | 1.5 | 3.53 [3.08, 4.02] | misses | 2.62 [2.24, 3.05] | misses | +2.49 | 2.62 [2.24, 3.05] (104 of 104) | misses | 1.70 | 1.42 | 1.53 |
| `thigh` | direct | 2.0 | 2.01 [1.69, 2.35] | unresolved | 1.91 [1.60, 2.26] | unresolved | -1.07 | 1.69 [1.47, 1.91] (102 of 104) | meets | 2.14 | 1.82 | 0.78 |
| `hip` | direct | 2.0 | 3.52 [3.03, 4.05] | misses | 3.42 [2.96, 3.98] | misses | +3.36 | withheld |  | 2.44 | 2.22 | 1.71 |
| `knee` | proxy | 2.0 | 1.52 [1.30, 1.76] | meets | 1.54 [1.29, 1.80] | meets | -1.02 | withheld |  | 1.26 | 1.71 | 0.58 |
| `shin` | proxy | 1.5 | 2.25 [1.91, 2.59] | misses | 2.27 [1.95, 2.63] | misses | +2.15 | 2.27 [1.95, 2.63] (104 of 104) | misses | 1.39 | 1.66 | 0.87 |
| `waist_to_knee` | proxy | 1.5 | 1.64 [1.39, 1.91] | unresolved | 1.62 [1.35, 1.90] | unresolved | +0.03 | 1.62 [1.35, 1.90] (104 of 104) | unresolved | 1.64 | 1.21 | 1.06 |
| `trouser_length` | proxy | 1.5 | 2.43 [2.01, 2.93] | misses | 2.43 [1.99, 2.94] | misses | +2.13 | 2.43 [1.99, 2.94] (104 of 104) | misses | 2.14 | 1.44 | 1.72 |
| `trouser_inseam` | proxy | 1.5 | 2.75 [2.35, 3.22] | misses | 2.60 [2.20, 3.07] | misses | +2.33 | 2.60 [2.20, 3.07] (104 of 104) | misses | 2.07 | 1.67 | 1.39 |
| `biceps` | proxy | 2.0 | 2.13 [1.85, 2.43] | unresolved | 1.90 [1.60, 2.21] | unresolved | +1.21 | withheld |  | 1.45 | 1.77 | 0.91 |
| `sleeve_length` | direct | 1.5 | 2.71 [2.38, 3.07] | misses | 1.76 [1.40, 2.19] | unresolved | +0.85 | 1.76 [1.40, 2.19] (104 of 104) | unresolved | 1.57 | 1.51 | 1.18 |
| `neck` | proxy | 2.0 | 2.96 [2.64, 3.27] | misses | 2.18 [1.89, 2.49] | unresolved | +2.10 | withheld |  | 1.18 | 1.43 | 0.98 |

#### trained stand-ins, measured height, women (answered 108 of 108; refused none)

| Measure | Match | Target (cm) | Before: MAE [95% CI] | Before | After: MAE [95% CI] | After | Bias after | With typed weight: MAE [95% CI] (released) | With weight | Height-and-weight guess | Stand-in body against tape | Photo reading against stand-in |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | direct | 1.5 | 1.23 [1.04, 1.43] | meets | 1.24 [1.05, 1.42] | meets | -0.88 | 1.24 [1.05, 1.42] (108 of 108) | meets | 1.01 | 1.14 | 0.22 |
| `bust` | direct | 2.0 | 1.59 [1.32, 1.88] | meets | 1.44 [1.20, 1.72] | meets | +0.76 | 1.44 [1.20, 1.72] (108 of 108) | meets | 3.23 | 1.27 | 0.92 |
| `waist` | proxy | 2.0 | 2.49 [2.12, 2.86] | misses | 2.48 [2.10, 2.86] | misses | -1.69 | 2.48 [2.10, 2.86] (108 of 108) | misses | 3.53 | 1.79 | 1.05 |
| `hip` | direct | 2.0 | 1.98 [1.62, 2.36] | unresolved | 1.84 [1.49, 2.21] | unresolved | +1.06 | 1.83 [1.51, 2.17] (108 of 108) | unresolved | 2.19 | 2.07 | 0.87 |
| `shoulder_to_bust_point` | proxy | 1.5 | 1.12 [0.89, 1.37] | meets | 1.21 [0.99, 1.44] | meets | -0.43 | 1.21 [0.99, 1.44] (108 of 108) | meets | 1.78 | 1.03 | 0.49 |
| `shoulder_to_waist` | proxy | 1.5 | 1.49 [1.26, 1.75] | unresolved | 1.55 [1.31, 1.80] | unresolved | -0.27 | 1.55 [1.31, 1.80] (108 of 108) | unresolved | 1.73 | 1.26 | 0.55 |
| `half_length` | proxy | 1.5 | 1.24 [1.07, 1.43] | meets | 1.19 [1.03, 1.38] | meets | -0.27 | 1.19 [1.03, 1.38] (108 of 108) | meets | 1.94 | 1.06 | 0.62 |
| `waist_to_knee` | proxy | 1.5 | 1.20 [1.00, 1.42] | meets | 1.22 [1.02, 1.43] | meets | +0.76 | 1.22 [1.02, 1.43] (108 of 108) | meets | 1.33 | 0.99 | 0.41 |
| `gown_length` | proxy | 1.5 | 2.05 [1.85, 2.25] | misses | 2.23 [2.01, 2.45] | misses | -2.21 | 2.23 [2.01, 2.45] (108 of 108) | misses | 0.84 | 1.87 | 0.48 |
| `skirt_length` | proxy | 1.5 | 0.76 [0.63, 0.90] | meets | 0.81 [0.67, 0.96] | meets | -0.00 | 0.81 [0.67, 0.96] (108 of 108) | meets | 1.38 | 0.72 | 0.22 |
| `trouser_length` | proxy | 1.5 | 1.08 [0.93, 1.22] | meets | 1.12 [0.97, 1.27] | meets | +0.85 | 1.12 [0.97, 1.27] (108 of 108) | meets | 1.38 | 1.02 | 0.25 |
| `thigh` | direct | 2.0 | 1.67 [1.43, 1.93] | meets | 1.76 [1.52, 2.04] | unresolved | -1.42 | withheld |  | 1.81 | 1.41 | 0.64 |
| `knee` | proxy | 2.0 | 1.80 [1.49, 2.13] | unresolved | 1.87 [1.57, 2.20] | unresolved | -1.47 | withheld |  | 1.34 | 1.72 | 0.35 |
| `sleeve_length` | direct | 1.5 | 4.17 [3.86, 4.48] | misses | 1.56 [1.30, 1.85] | unresolved | -1.37 | 1.56 [1.30, 1.85] (108 of 108) | unresolved | 1.42 | 1.42 | 0.23 |
| `sleeve_width` | proxy | 2.0 | 1.21 [1.01, 1.44] | meets | 1.22 [1.01, 1.44] | meets | -0.46 | withheld |  | 1.10 | 1.15 | 0.45 |

#### trained stand-ins, measured height, men (answered 104 of 108; refused {'body_unreadable': 3, 'multiple_bodies': 1})

| Measure | Match | Target (cm) | Before: MAE [95% CI] | Before | After: MAE [95% CI] | After | Bias after | With typed weight: MAE [95% CI] (released) | With weight | Height-and-weight guess | Stand-in body against tape | Photo reading against stand-in |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | direct | 1.5 | 1.18 [0.99, 1.38] | meets | 1.15 [0.97, 1.35] | meets | +0.49 | 1.15 [0.97, 1.35] (104 of 104) | meets | 1.08 | 1.06 | 0.26 |
| `chest` | direct | 2.0 | 1.79 [1.45, 2.19] | unresolved | 2.47 [2.01, 2.98] | misses | -2.25 | 2.27 [1.86, 2.71] (104 of 104) | unresolved | 2.57 | 2.36 | 0.60 |
| `waist` | proxy | 2.0 | 2.21 [1.90, 2.56] | unresolved | 1.84 [1.57, 2.12] | unresolved | +0.97 | 1.80 [1.50, 2.09] (104 of 104) | unresolved | 3.41 | 1.54 | 0.75 |
| `top_length` | proxy | 1.5 | 2.43 [2.14, 2.73] | misses | 2.17 [1.90, 2.46] | misses | +2.09 | 2.17 [1.90, 2.46] (104 of 104) | misses | 1.54 | 1.59 | 0.85 |
| `thigh` | direct | 2.0 | 2.76 [2.30, 3.22] | misses | 2.74 [2.29, 3.21] | misses | -2.56 | withheld |  | 1.70 | 2.69 | 0.31 |
| `hip` | direct | 2.0 | 2.63 [2.28, 2.99] | misses | 2.45 [2.14, 2.77] | misses | +1.73 | withheld |  | 2.10 | 1.96 | 0.77 |
| `knee` | proxy | 2.0 | 1.85 [1.58, 2.12] | unresolved | 1.89 [1.61, 2.15] | unresolved | -1.56 | withheld |  | 1.15 | 1.92 | 0.23 |
| `shin` | proxy | 1.5 | 1.67 [1.40, 1.95] | unresolved | 1.70 [1.42, 1.97] | unresolved | +1.42 | 1.70 [1.42, 1.97] (104 of 104) | unresolved | 1.28 | 1.46 | 0.40 |
| `waist_to_knee` | proxy | 1.5 | 1.42 [1.18, 1.68] | unresolved | 1.40 [1.16, 1.66] | unresolved | -0.80 | 1.40 [1.16, 1.66] (104 of 104) | unresolved | 1.48 | 1.26 | 0.35 |
| `trouser_length` | proxy | 1.5 | 1.55 [1.32, 1.78] | unresolved | 1.59 [1.36, 1.81] | unresolved | +0.59 | 1.59 [1.36, 1.81] (104 of 104) | unresolved | 1.79 | 1.49 | 0.26 |
| `trouser_inseam` | proxy | 1.5 | 1.76 [1.51, 2.03] | misses | 1.73 [1.49, 2.00] | unresolved | +1.22 | 1.73 [1.49, 2.00] (104 of 104) | unresolved | 1.82 | 1.67 | 0.28 |
| `biceps` | proxy | 2.0 | 1.67 [1.43, 1.95] | meets | 1.61 [1.33, 1.89] | meets | +0.93 | withheld |  | 1.37 | 1.63 | 0.41 |
| `sleeve_length` | direct | 1.5 | 3.05 [2.68, 3.44] | misses | 1.61 [1.38, 1.87] | unresolved | +0.00 | 1.61 [1.38, 1.87] (104 of 104) | unresolved | 1.48 | 1.58 | 0.18 |
| `neck` | proxy | 2.0 | 2.33 [2.04, 2.63] | misses | 2.27 [1.97, 2.55] | unresolved | +2.21 | withheld |  | 1.13 | 1.98 | 0.42 |

#### trained stand-ins, typed (reported) height, women (answered 108 of 108; refused none)

| Measure | Match | Target (cm) | Before: MAE [95% CI] | Before | After: MAE [95% CI] | After | Bias after | With typed weight: MAE [95% CI] (released) | With weight | Height-and-weight guess | Stand-in body against tape | Photo reading against stand-in |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | direct | 1.5 | 1.18 [1.00, 1.37] | meets | 1.18 [1.01, 1.36] | meets | -0.72 | 1.18 [1.01, 1.36] (108 of 108) | meets | 1.06 | 1.14 | 0.32 |
| `bust` | direct | 2.0 | 2.05 [1.74, 2.37] | unresolved | 1.83 [1.56, 2.11] | unresolved | +1.24 | 1.80 [1.52, 2.10] (107 of 108) | unresolved | 3.51 | 1.27 | 1.07 |
| `waist` | proxy | 2.0 | 2.33 [1.97, 2.71] | unresolved | 2.35 [1.98, 2.71] | unresolved | -1.25 | 2.35 [2.01, 2.69] (107 of 108) | misses | 4.00 | 1.79 | 1.07 |
| `hip` | direct | 2.0 | 2.25 [1.85, 2.64] | unresolved | 2.11 [1.75, 2.48] | unresolved | +1.52 | 2.02 [1.71, 2.34] (105 of 108) | unresolved | 2.51 | 2.07 | 1.05 |
| `shoulder_to_bust_point` | proxy | 1.5 | 1.16 [0.94, 1.40] | meets | 1.18 [0.96, 1.43] | meets | -0.30 | 1.18 [0.96, 1.43] (108 of 108) | meets | 1.81 | 1.03 | 0.51 |
| `shoulder_to_waist` | proxy | 1.5 | 1.48 [1.23, 1.74] | unresolved | 1.51 [1.27, 1.79] | unresolved | -0.04 | 1.51 [1.27, 1.79] (108 of 108) | unresolved | 1.78 | 1.26 | 0.56 |
| `half_length` | proxy | 1.5 | 1.28 [1.09, 1.48] | meets | 1.22 [1.04, 1.43] | meets | +0.04 | 1.22 [1.04, 1.43] (108 of 108) | meets | 1.94 | 1.06 | 0.70 |
| `waist_to_knee` | proxy | 1.5 | 1.47 [1.22, 1.73] | unresolved | 1.49 [1.26, 1.75] | unresolved | +1.15 | 1.49 [1.26, 1.75] (108 of 108) | unresolved | 1.48 | 0.99 | 0.74 |
| `gown_length` | proxy | 1.5 | 1.61 [1.38, 1.85] | unresolved | 1.68 [1.41, 1.95] | unresolved | -1.42 | 1.68 [1.41, 1.95] (108 of 108) | unresolved | 1.63 | 1.87 | 1.10 |
| `skirt_length` | proxy | 1.5 | 1.16 [0.98, 1.33] | meets | 1.20 [1.00, 1.39] | meets | +0.55 | 1.20 [1.00, 1.39] (108 of 108) | meets | 1.86 | 0.72 | 0.89 |
| `trouser_length` | proxy | 1.5 | 1.60 [1.37, 1.83] | unresolved | 1.64 [1.41, 1.87] | unresolved | +1.41 | 1.64 [1.41, 1.87] (108 of 108) | unresolved | 1.86 | 1.02 | 0.92 |
| `thigh` | direct | 2.0 | 1.57 [1.34, 1.81] | meets | 1.66 [1.41, 1.94] | meets | -1.12 | withheld |  | 1.94 | 1.41 | 0.66 |
| `knee` | proxy | 2.0 | 1.73 [1.41, 2.08] | unresolved | 1.79 [1.48, 2.12] | unresolved | -1.32 | withheld |  | 1.49 | 1.72 | 0.41 |
| `sleeve_length` | direct | 1.5 | 3.87 [3.56, 4.17] | misses | 1.41 [1.18, 1.66] | unresolved | -1.04 | 1.41 [1.18, 1.66] (108 of 108) | unresolved | 1.51 | 1.42 | 0.49 |
| `sleeve_width` | proxy | 2.0 | 1.21 [1.01, 1.41] | meets | 1.22 [1.03, 1.44] | meets | -0.28 | withheld |  | 1.22 | 1.15 | 0.43 |

#### trained stand-ins, typed (reported) height, men (answered 106 of 108; refused {'body_unreadable': 1, 'multiple_bodies': 1})

| Measure | Match | Target (cm) | Before: MAE [95% CI] | Before | After: MAE [95% CI] | After | Bias after | With typed weight: MAE [95% CI] (released) | With weight | Height-and-weight guess | Stand-in body against tape | Photo reading against stand-in |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | direct | 1.5 | 1.37 [1.15, 1.60] | unresolved | 1.33 [1.13, 1.56] | unresolved | +0.79 | 1.33 [1.13, 1.56] (106 of 106) | unresolved | 1.07 | 1.06 | 0.56 |
| `chest` | direct | 2.0 | 2.52 [2.09, 2.99] | misses | 2.42 [1.91, 2.96] | unresolved | -1.41 | 2.20 [1.77, 2.68] (105 of 106) | unresolved | 3.15 | 2.37 | 1.43 |
| `waist` | proxy | 2.0 | 2.94 [2.50, 3.42] | misses | 2.68 [2.26, 3.16] | misses | +1.82 | 2.27 [1.93, 2.64] (105 of 106) | unresolved | 3.78 | 1.54 | 1.74 |
| `top_length` | proxy | 1.5 | 3.01 [2.65, 3.38] | misses | 2.92 [2.54, 3.34] | misses | +2.79 | 2.92 [2.54, 3.34] (106 of 106) | misses | 1.67 | 1.58 | 1.73 |
| `thigh` | direct | 2.0 | 2.58 [2.16, 3.01] | misses | 2.61 [2.20, 3.03] | misses | -2.07 | 1.98 [1.72, 2.27] (104 of 106) | unresolved | 2.15 | 2.71 | 0.87 |
| `hip` | direct | 2.0 | 3.26 [2.77, 3.81] | misses | 3.17 [2.72, 3.72] | misses | +2.60 | withheld |  | 2.44 | 1.98 | 1.79 |
| `knee` | proxy | 2.0 | 1.77 [1.51, 2.04] | unresolved | 1.81 [1.55, 2.07] | unresolved | -1.27 | withheld |  | 1.26 | 1.92 | 0.58 |
| `shin` | proxy | 1.5 | 1.98 [1.62, 2.34] | misses | 1.99 [1.66, 2.36] | misses | +1.85 | 1.99 [1.66, 2.36] (106 of 106) | misses | 1.38 | 1.47 | 0.85 |
| `waist_to_knee` | proxy | 1.5 | 1.51 [1.27, 1.78] | unresolved | 1.50 [1.27, 1.75] | unresolved | -0.01 | 1.50 [1.27, 1.75] (106 of 106) | unresolved | 1.65 | 1.28 | 1.06 |
| `trouser_length` | proxy | 1.5 | 2.21 [1.78, 2.69] | misses | 2.20 [1.76, 2.71] | misses | +1.79 | 2.20 [1.76, 2.71] (106 of 106) | misses | 2.14 | 1.49 | 1.78 |
| `trouser_inseam` | proxy | 1.5 | 2.56 [2.14, 3.04] | misses | 2.52 [2.13, 2.98] | misses | +2.21 | 2.52 [2.13, 2.98] (106 of 106) | misses | 2.06 | 1.67 | 1.39 |
| `biceps` | proxy | 2.0 | 1.85 [1.56, 2.15] | unresolved | 1.78 [1.49, 2.08] | unresolved | +1.20 | withheld |  | 1.46 | 1.64 | 0.65 |
| `sleeve_length` | direct | 1.5 | 2.73 [2.37, 3.12] | misses | 1.82 [1.47, 2.25] | unresolved | +0.79 | 1.82 [1.47, 2.25] (106 of 106) | unresolved | 1.57 | 1.58 | 1.21 |
| `neck` | proxy | 2.0 | 2.62 [2.29, 2.94] | misses | 2.61 [2.29, 2.93] | misses | +2.57 | withheld |  | 1.20 | 1.97 | 0.87 |

### What each fix bought

#### wide stand-ins, measured height, women: MAE (cm) and verdict (m meets, u unresolved, x misses)

| Measure | Target (cm) | Before | fix 1: arms down | fix 2: wider training | final, full pipeline | final, typed weight |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | 1.5 | 1.13 | 1.14 m | 1.09 m | 1.09 m | 1.09 m |
| `bust` | 2.0 | 1.64 | 1.87 u | 1.54 m | 1.53 m | 1.53 m |
| `waist` | 2.0 | 2.26 | 2.49 x | 1.61 m | 1.60 m | 1.60 m |
| `hip` | 2.0 | 1.55 | 1.43 m | 1.63 m | 1.63 m | 1.60 m |
| `shoulder_to_bust_point` | 1.5 | 1.46 | 1.47 u | 1.34 u | 1.34 u | 1.34 u |
| `shoulder_to_waist` | 1.5 | 1.75 | 1.76 x | 1.53 u | 1.53 u | 1.53 u |
| `half_length` | 1.5 | 1.25 | 1.23 m | 1.24 m | 1.24 m | 1.24 m |
| `waist_to_knee` | 1.5 | 1.13 | 1.15 m | 1.02 m | 1.03 m | 1.03 m |
| `gown_length` | 1.5 | 2.34 | 2.47 x | 1.95 x | 1.95 x | 1.95 x |
| `skirt_length` | 1.5 | 0.80 | 0.78 m | 0.74 m | 0.75 m | 0.75 m |
| `trouser_length` | 1.5 | 0.90 | 0.91 m | 0.86 m | 0.86 m | 0.86 m |
| `thigh` | 2.0 | 1.93 | 1.97 u | 1.91 u | 1.91 u | withheld |
| `knee` | 2.0 | 1.69 | 1.77 u | 1.69 u | 1.68 u | withheld |
| `sleeve_length` | 1.5 | 4.17 | 1.66 u | 1.58 u | 1.58 u | 1.58 u |
| `sleeve_width` | 2.0 | 1.07 | 1.05 m | 1.01 m | 1.01 m | withheld |
| **counts** |  | 8 / 4 / 3 | 7 / 5 / 3 | 9 / 5 / 1 | 9 / 5 / 1 | 8 / 3 / 1 |

#### wide stand-ins, measured height, men: MAE (cm) and verdict (m meets, u unresolved, x misses)

| Measure | Target (cm) | Before | fix 1: arms down | fix 2: wider training | final, full pipeline | final, typed weight |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | 1.5 | 1.29 | 1.35 u | 1.26 m | 1.26 m | 1.26 m |
| `chest` | 2.0 | 2.03 | 2.60 x | 2.63 x | 2.63 x | 2.30 u |
| `waist` | 2.0 | 2.05 | 1.64 m | 1.47 m | 1.47 m | 1.43 m |
| `top_length` | 1.5 | 2.94 | 2.39 x | 1.91 x | 1.91 x | 1.91 x |
| `thigh` | 2.0 | 2.24 | 2.29 u | 2.04 u | 2.04 u | withheld |
| `hip` | 2.0 | 2.72 | 2.38 x | 2.59 x | 2.59 x | withheld |
| `knee` | 2.0 | 1.59 | 1.71 m | 1.64 m | 1.64 m | withheld |
| `shin` | 1.5 | 1.90 | 1.94 x | 1.95 x | 1.95 x | 1.95 x |
| `waist_to_knee` | 1.5 | 1.49 | 1.47 u | 1.45 u | 1.46 u | 1.46 u |
| `trouser_length` | 1.5 | 1.54 | 1.55 u | 1.52 u | 1.52 u | 1.52 u |
| `trouser_inseam` | 1.5 | 1.91 | 1.92 x | 1.75 x | 1.76 x | 1.76 x |
| `biceps` | 2.0 | 1.90 | 1.81 u | 1.72 u | 1.72 u | withheld |
| `sleeve_length` | 1.5 | 3.05 | 1.54 u | 1.55 u | 1.55 u | 1.55 u |
| `neck` | 2.0 | 2.60 | 2.10 u | 1.78 u | 1.78 u | withheld |
| **counts** |  | 2 / 6 / 6 | 2 / 7 / 5 | 3 / 6 / 5 | 3 / 6 / 5 | 2 / 4 / 3 |

#### wide stand-ins, typed (reported) height, women: MAE (cm) and verdict (m meets, u unresolved, x misses)

| Measure | Target (cm) | Before | fix 1: arms down | fix 2: wider training | final, full pipeline | final, typed weight |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | 1.5 | 1.08 | 1.09 m | 1.06 m | 1.06 m | 1.06 m |
| `bust` | 2.0 | 1.96 | 2.09 u | 1.92 u | 1.91 u | 1.89 u |
| `waist` | 2.0 | 2.07 | 2.34 u | 1.63 m | 1.62 m | 1.62 m |
| `hip` | 2.0 | 1.73 | 1.75 u | 1.85 u | 1.86 u | 1.81 u |
| `shoulder_to_bust_point` | 1.5 | 1.46 | 1.45 u | 1.30 u | 1.31 u | 1.31 u |
| `shoulder_to_waist` | 1.5 | 1.72 | 1.71 u | 1.47 u | 1.46 u | 1.46 u |
| `half_length` | 1.5 | 1.29 | 1.32 u | 1.35 u | 1.35 u | 1.35 u |
| `waist_to_knee` | 1.5 | 1.31 | 1.33 u | 1.18 m | 1.18 m | 1.18 m |
| `gown_length` | 1.5 | 1.84 | 1.95 x | 1.55 u | 1.55 u | 1.55 u |
| `skirt_length` | 1.5 | 1.04 | 1.05 m | 1.05 m | 1.05 m | 1.05 m |
| `trouser_length` | 1.5 | 1.36 | 1.38 u | 1.34 u | 1.34 u | 1.34 u |
| `thigh` | 2.0 | 1.79 | 1.83 u | 1.78 u | 1.78 u | withheld |
| `knee` | 2.0 | 1.68 | 1.74 u | 1.67 m | 1.67 m | withheld |
| `sleeve_length` | 1.5 | 3.86 | 1.50 u | 1.50 u | 1.49 u | 1.49 u |
| `sleeve_width` | 2.0 | 1.07 | 1.06 m | 1.08 m | 1.09 m | withheld |
| **counts** |  | 4 / 9 / 2 | 3 / 11 / 1 | 6 / 9 / 0 | 6 / 9 / 0 | 4 / 8 / 0 |

#### wide stand-ins, typed (reported) height, men: MAE (cm) and verdict (m meets, u unresolved, x misses)

| Measure | Target (cm) | Before | fix 1: arms down | fix 2: wider training | final, full pipeline | final, typed weight |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | 1.5 | 1.43 | 1.48 u | 1.37 u | 1.36 u | 1.36 u |
| `chest` | 2.0 | 2.66 | 2.64 x | 2.60 x | 2.60 x | 2.33 u |
| `waist` | 2.0 | 2.78 | 2.24 u | 2.07 u | 2.08 u | 1.80 u |
| `top_length` | 1.5 | 3.53 | 3.13 x | 2.62 x | 2.62 x | 2.62 x |
| `thigh` | 2.0 | 2.01 | 2.07 u | 1.92 u | 1.91 u | 1.69 m |
| `hip` | 2.0 | 3.52 | 3.25 x | 3.43 x | 3.42 x | withheld |
| `knee` | 2.0 | 1.52 | 1.62 m | 1.54 m | 1.54 m | withheld |
| `shin` | 1.5 | 2.25 | 2.31 x | 2.26 x | 2.27 x | 2.27 x |
| `waist_to_knee` | 1.5 | 1.64 | 1.61 u | 1.62 u | 1.62 u | 1.62 u |
| `trouser_length` | 1.5 | 2.43 | 2.47 x | 2.43 x | 2.43 x | 2.43 x |
| `trouser_inseam` | 1.5 | 2.75 | 2.79 x | 2.61 x | 2.60 x | 2.60 x |
| `biceps` | 2.0 | 2.13 | 2.02 u | 1.91 u | 1.90 u | withheld |
| `sleeve_length` | 1.5 | 2.71 | 1.74 u | 1.76 u | 1.76 u | 1.76 u |
| `neck` | 2.0 | 2.96 | 2.52 x | 2.18 u | 2.18 u | withheld |
| **counts** |  | 1 / 4 / 9 | 1 / 6 / 7 | 1 / 7 / 6 | 1 / 7 / 6 | 1 / 5 / 4 |

#### trained stand-ins, measured height, women: MAE (cm) and verdict (m meets, u unresolved, x misses)

| Measure | Target (cm) | Before | fix 1: arms down | fix 2: wider training | final, full pipeline | final, typed weight |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | 1.5 | 1.23 | 1.25 m | 1.24 m | 1.24 m | 1.24 m |
| `bust` | 2.0 | 1.59 | 1.65 m | 1.45 m | 1.44 m | 1.44 m |
| `waist` | 2.0 | 2.49 | 2.45 x | 2.49 x | 2.48 x | 2.48 x |
| `hip` | 2.0 | 1.98 | 2.00 u | 1.84 u | 1.84 u | 1.83 u |
| `shoulder_to_bust_point` | 1.5 | 1.12 | 1.19 m | 1.21 m | 1.21 m | 1.21 m |
| `shoulder_to_waist` | 1.5 | 1.49 | 1.58 u | 1.55 u | 1.55 u | 1.55 u |
| `half_length` | 1.5 | 1.24 | 1.18 m | 1.19 m | 1.19 m | 1.19 m |
| `waist_to_knee` | 1.5 | 1.20 | 1.21 m | 1.22 m | 1.22 m | 1.22 m |
| `gown_length` | 1.5 | 2.05 | 2.22 x | 2.22 x | 2.23 x | 2.23 x |
| `skirt_length` | 1.5 | 0.76 | 0.76 m | 0.81 m | 0.81 m | 0.81 m |
| `trouser_length` | 1.5 | 1.08 | 1.11 m | 1.12 m | 1.12 m | 1.12 m |
| `thigh` | 2.0 | 1.67 | 1.73 m | 1.76 u | 1.76 u | withheld |
| `knee` | 2.0 | 1.80 | 1.86 u | 1.87 u | 1.87 u | withheld |
| `sleeve_length` | 1.5 | 4.17 | 1.59 u | 1.56 u | 1.56 u | 1.56 u |
| `sleeve_width` | 2.0 | 1.21 | 1.23 m | 1.22 m | 1.22 m | withheld |
| **counts** |  | 9 / 3 / 3 | 9 / 4 / 2 | 8 / 5 / 2 | 8 / 5 / 2 | 7 / 3 / 2 |

#### trained stand-ins, measured height, men: MAE (cm) and verdict (m meets, u unresolved, x misses)

| Measure | Target (cm) | Before | fix 1: arms down | fix 2: wider training | final, full pipeline | final, typed weight |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | 1.5 | 1.18 | 1.23 m | 1.16 m | 1.15 m | 1.15 m |
| `chest` | 2.0 | 1.79 | 2.36 u | 2.47 u | 2.47 x | 2.27 u |
| `waist` | 2.0 | 2.21 | 1.89 u | 1.84 u | 1.84 u | 1.80 u |
| `top_length` | 1.5 | 2.43 | 2.22 x | 2.19 x | 2.17 x | 2.17 x |
| `thigh` | 2.0 | 2.76 | 2.76 x | 2.74 x | 2.74 x | withheld |
| `hip` | 2.0 | 2.63 | 2.40 x | 2.45 x | 2.45 x | withheld |
| `knee` | 2.0 | 1.85 | 1.84 u | 1.89 u | 1.89 u | withheld |
| `shin` | 1.5 | 1.67 | 1.70 u | 1.70 u | 1.70 u | 1.70 u |
| `waist_to_knee` | 1.5 | 1.42 | 1.41 u | 1.39 u | 1.40 u | 1.40 u |
| `trouser_length` | 1.5 | 1.55 | 1.57 u | 1.58 u | 1.59 u | 1.59 u |
| `trouser_inseam` | 1.5 | 1.76 | 1.80 x | 1.75 u | 1.73 u | 1.73 u |
| `biceps` | 2.0 | 1.67 | 1.63 m | 1.60 m | 1.61 m | withheld |
| `sleeve_length` | 1.5 | 3.05 | 1.62 u | 1.62 u | 1.61 u | 1.61 u |
| `neck` | 2.0 | 2.33 | 2.34 x | 2.27 u | 2.27 u | withheld |
| **counts** |  | 2 / 6 / 6 | 2 / 7 / 5 | 2 / 9 / 3 | 2 / 8 / 4 | 1 / 7 / 1 |

#### trained stand-ins, typed (reported) height, women: MAE (cm) and verdict (m meets, u unresolved, x misses)

| Measure | Target (cm) | Before | fix 1: arms down | fix 2: wider training | final, full pipeline | final, typed weight |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | 1.5 | 1.18 | 1.19 m | 1.18 m | 1.18 m | 1.18 m |
| `bust` | 2.0 | 2.05 | 1.96 u | 1.83 u | 1.83 u | 1.80 u |
| `waist` | 2.0 | 2.33 | 2.34 u | 2.36 x | 2.35 u | 2.35 x |
| `hip` | 2.0 | 2.25 | 2.30 u | 2.11 u | 2.11 u | 2.02 u |
| `shoulder_to_bust_point` | 1.5 | 1.16 | 1.19 m | 1.18 m | 1.18 m | 1.18 m |
| `shoulder_to_waist` | 1.5 | 1.48 | 1.58 u | 1.51 u | 1.51 u | 1.51 u |
| `half_length` | 1.5 | 1.28 | 1.20 m | 1.22 m | 1.22 m | 1.22 m |
| `waist_to_knee` | 1.5 | 1.47 | 1.48 u | 1.49 u | 1.49 u | 1.49 u |
| `gown_length` | 1.5 | 1.61 | 1.65 u | 1.67 u | 1.68 u | 1.68 u |
| `skirt_length` | 1.5 | 1.16 | 1.17 m | 1.20 m | 1.20 m | 1.20 m |
| `trouser_length` | 1.5 | 1.60 | 1.63 u | 1.65 u | 1.64 u | 1.64 u |
| `thigh` | 2.0 | 1.57 | 1.62 m | 1.66 m | 1.66 m | withheld |
| `knee` | 2.0 | 1.73 | 1.81 u | 1.79 u | 1.79 u | withheld |
| `sleeve_length` | 1.5 | 3.87 | 1.44 u | 1.41 u | 1.41 u | 1.41 u |
| `sleeve_width` | 2.0 | 1.21 | 1.22 m | 1.22 m | 1.22 m | withheld |
| **counts** |  | 6 / 8 / 1 | 6 / 9 / 0 | 6 / 8 / 1 | 6 / 9 / 0 | 4 / 7 / 1 |

#### trained stand-ins, typed (reported) height, men: MAE (cm) and verdict (m meets, u unresolved, x misses)

| Measure | Target (cm) | Before | fix 1: arms down | fix 2: wider training | final, full pipeline | final, typed weight |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | 1.5 | 1.37 | 1.42 u | 1.34 u | 1.33 u | 1.33 u |
| `chest` | 2.0 | 2.52 | 2.28 u | 2.42 u | 2.42 u | 2.20 u |
| `waist` | 2.0 | 2.94 | 2.70 x | 2.69 x | 2.68 x | 2.27 u |
| `top_length` | 1.5 | 3.01 | 2.95 x | 2.95 x | 2.92 x | 2.92 x |
| `thigh` | 2.0 | 2.58 | 2.58 x | 2.61 x | 2.61 x | 1.98 u |
| `hip` | 2.0 | 3.26 | 3.14 x | 3.18 x | 3.17 x | withheld |
| `knee` | 2.0 | 1.77 | 1.76 u | 1.81 u | 1.81 u | withheld |
| `shin` | 1.5 | 1.98 | 2.02 x | 1.98 x | 1.99 x | 1.99 x |
| `waist_to_knee` | 1.5 | 1.51 | 1.48 u | 1.50 u | 1.50 u | 1.50 u |
| `trouser_length` | 1.5 | 2.21 | 2.21 x | 2.19 x | 2.20 x | 2.20 x |
| `trouser_inseam` | 1.5 | 2.56 | 2.58 x | 2.52 x | 2.52 x | 2.52 x |
| `biceps` | 2.0 | 1.85 | 1.79 u | 1.78 u | 1.78 u | withheld |
| `sleeve_length` | 1.5 | 2.73 | 1.78 u | 1.82 u | 1.82 u | 1.82 u |
| `neck` | 2.0 | 2.62 | 2.68 x | 2.62 x | 2.61 x | withheld |
| **counts** |  | 0 / 4 / 10 | 0 / 6 / 8 | 0 / 6 / 8 | 0 / 6 / 8 | 0 / 6 / 4 |

### Synthetic held-out sets

#### v2-heldout, measured height, women: answered 32 of 32; MAE within target on 18 of 18 (before 18 of 18)

| Measure | Target (cm) | Before, its own truth | After, arms-down truth | After | Change [95% CI] | Change |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | 1.5 | 0.18 [0.12, 0.24] | 0.17 [0.12, 0.21] | meets | -0.01 [-0.05, +0.03] | no clear change |
| `bust` | 2.0 | 0.90 [0.69, 1.10] | 0.70 [0.52, 0.90] | meets | -0.20 [-0.38, -0.03] | better |
| `under_bust` | 2.0 | 1.00 [0.66, 1.40] | 1.09 [0.64, 1.79] | meets | +0.09 [-0.22, +0.53] | no clear change |
| `bust_span` | 1.5 | 0.59 [0.45, 0.75] | 0.57 [0.40, 0.79] | meets | -0.01 [-0.12, +0.10] | no clear change |
| `waist` | 2.0 | 0.82 [0.61, 1.03] | 0.75 [0.53, 1.02] | meets | -0.07 [-0.33, +0.23] | no clear change |
| `hip` | 2.0 | 0.83 [0.58, 1.10] | 0.72 [0.55, 0.90] | meets | -0.11 [-0.31, +0.09] | no clear change |
| `shoulder_to_bust_point` | 1.5 | 0.42 [0.30, 0.53] | 0.32 [0.20, 0.48] | meets | -0.10 [-0.26, +0.09] | no clear change |
| `shoulder_to_under_bust` | 1.5 | 0.72 [0.45, 1.02] | 0.72 [0.35, 1.21] | meets | -0.00 [-0.27, +0.33] | no clear change |
| `shoulder_to_waist` | 1.5 | 0.42 [0.28, 0.58] | 0.40 [0.27, 0.56] | meets | -0.02 [-0.21, +0.18] | no clear change |
| `half_length` | 1.5 | 0.55 [0.40, 0.72] | 0.36 [0.22, 0.54] | meets | -0.19 [-0.42, +0.02] | no clear change |
| `waist_to_knee` | 1.5 | 0.32 [0.22, 0.42] | 0.26 [0.19, 0.34] | meets | -0.06 [-0.13, +0.01] | no clear change |
| `gown_length` | 1.5 | 0.44 [0.34, 0.54] | 0.38 [0.25, 0.54] | meets | -0.07 [-0.22, +0.10] | no clear change |
| `skirt_length` | 1.5 | 0.24 [0.19, 0.29] | 0.22 [0.17, 0.27] | meets | -0.02 [-0.07, +0.04] | no clear change |
| `trouser_length` | 1.5 | 0.25 [0.19, 0.31] | 0.24 [0.18, 0.30] | meets | -0.01 [-0.07, +0.04] | no clear change |
| `thigh` | 2.0 | 0.52 [0.36, 0.68] | 0.55 [0.42, 0.69] | meets | +0.03 [-0.12, +0.19] | no clear change |
| `knee` | 2.0 | 0.30 [0.19, 0.41] | 0.28 [0.19, 0.38] | meets | -0.02 [-0.11, +0.08] | no clear change |
| `sleeve_length` | 1.5 | 0.24 [0.19, 0.31] | 0.22 [0.16, 0.29] | meets | -0.02 [-0.08, +0.05] | no clear change |
| `sleeve_width` | 2.0 | 0.41 [0.27, 0.57] | 0.39 [0.26, 0.54] | meets | -0.02 [-0.12, +0.07] | no clear change |

#### v2-heldout, measured height, men: answered 31 of 32; MAE within target on 14 of 14 (before 14 of 14)

| Measure | Target (cm) | Before, its own truth | After, arms-down truth | After | Change [95% CI] | Change |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | 1.5 | 0.32 [0.24, 0.41] | 0.31 [0.24, 0.39] | meets | -0.01 [-0.07, +0.04] | no clear change |
| `chest` | 2.0 | 0.75 [0.52, 1.04] | 0.68 [0.51, 0.87] | meets | -0.07 [-0.27, +0.11] | no clear change |
| `waist` | 2.0 | 0.84 [0.62, 1.09] | 0.87 [0.67, 1.09] | meets | +0.03 [-0.21, +0.27] | no clear change |
| `top_length` | 1.5 | 1.04 [0.56, 1.75] | 0.68 [0.39, 1.08] | meets | -0.36 [-0.72, -0.10] | better |
| `thigh` | 2.0 | 0.46 [0.33, 0.59] | 0.48 [0.36, 0.61] | meets | +0.02 [-0.11, +0.15] | no clear change |
| `hip` | 2.0 | 0.72 [0.54, 0.90] | 0.61 [0.45, 0.79] | meets | -0.10 [-0.29, +0.07] | no clear change |
| `knee` | 2.0 | 0.35 [0.27, 0.43] | 0.27 [0.20, 0.36] | meets | -0.08 [-0.16, +0.01] | no clear change |
| `shin` | 1.5 | 0.30 [0.21, 0.39] | 0.26 [0.18, 0.34] | meets | -0.04 [-0.08, -0.00] | better |
| `waist_to_knee` | 1.5 | 0.34 [0.24, 0.45] | 0.36 [0.27, 0.47] | meets | +0.02 [-0.04, +0.09] | no clear change |
| `trouser_length` | 1.5 | 0.25 [0.20, 0.30] | 0.25 [0.19, 0.32] | meets | +0.00 [-0.05, +0.06] | no clear change |
| `trouser_inseam` | 1.5 | 0.29 [0.21, 0.38] | 0.25 [0.17, 0.34] | meets | -0.04 [-0.11, +0.02] | no clear change |
| `biceps` | 2.0 | 0.57 [0.42, 0.76] | 0.51 [0.33, 0.73] | meets | -0.06 [-0.20, +0.07] | no clear change |
| `sleeve_length` | 1.5 | 0.28 [0.21, 0.34] | 0.27 [0.21, 0.35] | meets | -0.00 [-0.06, +0.06] | no clear change |
| `neck` | 2.0 | 0.47 [0.34, 0.62] | 0.35 [0.27, 0.46] | meets | -0.12 [-0.24, +0.01] | no clear change |

#### v2-heldout, typed height, women: answered 32 of 32; MAE within target on 18 of 18 (before 18 of 18)

| Measure | Target (cm) | Before, its own truth | After, arms-down truth | After | Change [95% CI] | Change |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | 1.5 | 0.24 [0.18, 0.30] | 0.24 [0.18, 0.30] | meets | +0.00 [-0.04, +0.04] | no clear change |
| `bust` | 2.0 | 0.91 [0.70, 1.14] | 0.86 [0.65, 1.08] | meets | -0.05 [-0.24, +0.13] | no clear change |
| `under_bust` | 2.0 | 1.25 [0.78, 1.96] | 1.13 [0.70, 1.82] | meets | -0.13 [-0.30, +0.05] | no clear change |
| `bust_span` | 1.5 | 0.55 [0.40, 0.74] | 0.57 [0.40, 0.78] | meets | +0.02 [-0.09, +0.12] | no clear change |
| `waist` | 2.0 | 0.90 [0.66, 1.15] | 0.93 [0.69, 1.20] | meets | +0.03 [-0.22, +0.29] | no clear change |
| `hip` | 2.0 | 0.99 [0.74, 1.26] | 0.84 [0.64, 1.04] | meets | -0.14 [-0.33, +0.04] | no clear change |
| `shoulder_to_bust_point` | 1.5 | 0.45 [0.35, 0.54] | 0.42 [0.28, 0.57] | meets | -0.03 [-0.18, +0.15] | no clear change |
| `shoulder_to_under_bust` | 1.5 | 0.85 [0.48, 1.31] | 0.80 [0.43, 1.27] | meets | -0.05 [-0.25, +0.18] | no clear change |
| `shoulder_to_waist` | 1.5 | 0.42 [0.28, 0.60] | 0.51 [0.35, 0.70] | meets | +0.09 [-0.12, +0.31] | no clear change |
| `half_length` | 1.5 | 0.61 [0.45, 0.78] | 0.62 [0.42, 0.84] | meets | +0.00 [-0.26, +0.27] | no clear change |
| `waist_to_knee` | 1.5 | 0.62 [0.49, 0.75] | 0.55 [0.43, 0.68] | meets | -0.07 [-0.14, +0.00] | no clear change |
| `gown_length` | 1.5 | 1.00 [0.79, 1.21] | 1.05 [0.83, 1.28] | meets | +0.05 [-0.15, +0.27] | no clear change |
| `skirt_length` | 1.5 | 0.68 [0.54, 0.83] | 0.65 [0.51, 0.81] | meets | -0.03 [-0.09, +0.04] | no clear change |
| `trouser_length` | 1.5 | 0.68 [0.53, 0.82] | 0.65 [0.49, 0.81] | meets | -0.03 [-0.10, +0.03] | no clear change |
| `thigh` | 2.0 | 0.58 [0.43, 0.74] | 0.58 [0.45, 0.72] | meets | -0.00 [-0.14, +0.14] | no clear change |
| `knee` | 2.0 | 0.30 [0.19, 0.42] | 0.32 [0.23, 0.42] | meets | +0.02 [-0.07, +0.10] | no clear change |
| `sleeve_length` | 1.5 | 0.41 [0.32, 0.49] | 0.47 [0.37, 0.57] | meets | +0.06 [-0.02, +0.14] | no clear change |
| `sleeve_width` | 2.0 | 0.49 [0.36, 0.63] | 0.46 [0.32, 0.62] | meets | -0.02 [-0.11, +0.07] | no clear change |

#### v2-heldout, typed height, men: answered 31 of 32; MAE within target on 14 of 14 (before 14 of 14)

| Measure | Target (cm) | Before, its own truth | After, arms-down truth | After | Change [95% CI] | Change |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | 1.5 | 0.34 [0.25, 0.43] | 0.31 [0.24, 0.39] | meets | -0.02 [-0.08, +0.03] | no clear change |
| `chest` | 2.0 | 0.91 [0.66, 1.18] | 0.80 [0.60, 1.02] | meets | -0.12 [-0.31, +0.09] | no clear change |
| `waist` | 2.0 | 0.90 [0.68, 1.15] | 0.94 [0.71, 1.20] | meets | +0.04 [-0.20, +0.30] | no clear change |
| `top_length` | 1.5 | 1.10 [0.65, 1.74] | 0.77 [0.50, 1.12] | meets | -0.33 [-0.69, -0.08] | better |
| `thigh` | 2.0 | 0.48 [0.36, 0.62] | 0.51 [0.39, 0.65] | meets | +0.03 [-0.09, +0.14] | no clear change |
| `hip` | 2.0 | 0.69 [0.50, 0.89] | 0.75 [0.59, 0.92] | meets | +0.06 [-0.12, +0.24] | no clear change |
| `knee` | 2.0 | 0.36 [0.27, 0.45] | 0.30 [0.22, 0.38] | meets | -0.06 [-0.13, +0.02] | no clear change |
| `shin` | 1.5 | 0.34 [0.26, 0.44] | 0.31 [0.24, 0.38] | meets | -0.03 [-0.08, +0.01] | no clear change |
| `waist_to_knee` | 1.5 | 0.53 [0.39, 0.66] | 0.54 [0.40, 0.68] | meets | +0.01 [-0.05, +0.08] | no clear change |
| `trouser_length` | 1.5 | 0.55 [0.42, 0.67] | 0.59 [0.46, 0.71] | meets | +0.04 [-0.03, +0.12] | no clear change |
| `trouser_inseam` | 1.5 | 0.49 [0.37, 0.60] | 0.48 [0.37, 0.60] | meets | -0.00 [-0.07, +0.07] | no clear change |
| `biceps` | 2.0 | 0.58 [0.43, 0.76] | 0.53 [0.37, 0.72] | meets | -0.05 [-0.19, +0.06] | no clear change |
| `sleeve_length` | 1.5 | 0.38 [0.29, 0.46] | 0.46 [0.35, 0.56] | meets | +0.08 [+0.02, +0.14] | worse |
| `neck` | 2.0 | 0.52 [0.38, 0.68] | 0.41 [0.32, 0.52] | meets | -0.11 [-0.26, +0.04] | no clear change |

#### arms_low, measured height, women: answered 8 of 8; MAE within target on 16 of 18 (before 16 of 18)

| Measure | Target (cm) | Before, its own truth | After, arms-down truth | After | Change [95% CI] | Change |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | 1.5 | 0.25 [0.10, 0.41] | 0.23 [0.09, 0.36] | meets | -0.02 [-0.14, +0.10] | no clear change |
| `bust` | 2.0 | 0.84 [0.48, 1.31] | 0.68 [0.35, 1.10] | meets | -0.15 [-0.77, +0.51] | no clear change |
| `under_bust` | 2.0 | 2.56 [0.86, 5.35] | 2.26 [0.76, 4.74] | unresolved | -0.30 [-0.96, +0.42] | no clear change |
| `bust_span` | 1.5 | 0.32 [0.11, 0.66] | 0.37 [0.15, 0.75] | meets | +0.05 [-0.05, +0.14] | no clear change |
| `waist` | 2.0 | 0.94 [0.58, 1.29] | 0.93 [0.44, 1.57] | meets | -0.02 [-0.56, +0.65] | no clear change |
| `hip` | 2.0 | 1.01 [0.69, 1.29] | 0.69 [0.33, 1.24] | meets | -0.31 [-0.64, +0.10] | no clear change |
| `shoulder_to_bust_point` | 1.5 | 0.25 [0.11, 0.39] | 0.36 [0.23, 0.50] | meets | +0.12 [-0.02, +0.26] | no clear change |
| `shoulder_to_under_bust` | 1.5 | 2.40 [0.41, 5.92] | 2.42 [0.42, 5.89] | unresolved | +0.02 [-0.16, +0.21] | no clear change |
| `shoulder_to_waist` | 1.5 | 0.61 [0.37, 0.91] | 0.53 [0.23, 0.90] | meets | -0.08 [-0.49, +0.39] | no clear change |
| `half_length` | 1.5 | 0.83 [0.50, 1.24] | 0.81 [0.37, 1.29] | meets | -0.03 [-0.44, +0.41] | no clear change |
| `waist_to_knee` | 1.5 | 0.35 [0.23, 0.48] | 0.27 [0.13, 0.41] | meets | -0.08 [-0.18, +0.05] | no clear change |
| `gown_length` | 1.5 | 0.58 [0.34, 0.81] | 0.44 [0.26, 0.63] | meets | -0.14 [-0.41, +0.09] | no clear change |
| `skirt_length` | 1.5 | 0.32 [0.21, 0.43] | 0.38 [0.24, 0.51] | meets | +0.06 [-0.14, +0.26] | no clear change |
| `trouser_length` | 1.5 | 0.26 [0.15, 0.37] | 0.29 [0.18, 0.41] | meets | +0.02 [-0.16, +0.22] | no clear change |
| `thigh` | 2.0 | 0.81 [0.34, 1.35] | 0.50 [0.19, 0.86] | meets | -0.31 [-0.68, +0.10] | no clear change |
| `knee` | 2.0 | 0.21 [0.10, 0.35] | 0.29 [0.19, 0.39] | meets | +0.08 [-0.07, +0.23] | no clear change |
| `sleeve_length` | 1.5 | 0.13 [0.09, 0.19] | 0.16 [0.08, 0.25] | meets | +0.03 [-0.04, +0.12] | no clear change |
| `sleeve_width` | 2.0 | 0.42 [0.20, 0.67] | 0.37 [0.20, 0.60] | meets | -0.05 [-0.38, +0.28] | no clear change |

#### arms_low, measured height, men: answered 8 of 8; MAE within target on 13 of 14 (before 13 of 14)

| Measure | Target (cm) | Before, its own truth | After, arms-down truth | After | Change [95% CI] | Change |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | 1.5 | 0.42 [0.22, 0.63] | 0.29 [0.11, 0.49] | meets | -0.13 [-0.27, +0.01] | no clear change |
| `chest` | 2.0 | 1.21 [0.73, 1.74] | 1.36 [0.68, 2.16] | unresolved | +0.15 [-0.63, +0.76] | no clear change |
| `waist` | 2.0 | 0.64 [0.39, 0.90] | 0.84 [0.47, 1.34] | meets | +0.20 [-0.35, +0.91] | no clear change |
| `top_length` | 1.5 | 1.77 [0.42, 4.20] | 2.01 [0.25, 5.32] | unresolved | +0.24 [-0.46, +1.24] | no clear change |
| `thigh` | 2.0 | 0.43 [0.26, 0.58] | 0.40 [0.24, 0.55] | meets | -0.03 [-0.27, +0.23] | no clear change |
| `hip` | 2.0 | 0.69 [0.41, 0.98] | 0.54 [0.36, 0.75] | meets | -0.16 [-0.41, +0.18] | no clear change |
| `knee` | 2.0 | 0.31 [0.16, 0.46] | 0.29 [0.15, 0.43] | meets | -0.02 [-0.21, +0.17] | no clear change |
| `shin` | 1.5 | 0.27 [0.14, 0.42] | 0.24 [0.15, 0.36] | meets | -0.02 [-0.10, +0.06] | no clear change |
| `waist_to_knee` | 1.5 | 0.31 [0.13, 0.50] | 0.36 [0.15, 0.62] | meets | +0.04 [-0.12, +0.19] | no clear change |
| `trouser_length` | 1.5 | 0.29 [0.18, 0.40] | 0.28 [0.12, 0.48] | meets | -0.01 [-0.15, +0.12] | no clear change |
| `trouser_inseam` | 1.5 | 0.30 [0.13, 0.49] | 0.35 [0.16, 0.60] | meets | +0.05 [-0.05, +0.15] | no clear change |
| `biceps` | 2.0 | 1.18 [0.59, 1.83] | 1.13 [0.64, 1.71] | meets | -0.05 [-0.39, +0.31] | no clear change |
| `sleeve_length` | 1.5 | 0.78 [0.63, 0.94] | 0.33 [0.13, 0.58] | meets | -0.46 [-0.66, -0.27] | better |
| `neck` | 2.0 | 0.62 [0.27, 1.07] | 0.68 [0.31, 1.04] | meets | +0.06 [-0.37, +0.41] | no clear change |

#### arms_low, typed height, women: answered 8 of 8; MAE within target on 16 of 18 (before 16 of 18)

| Measure | Target (cm) | Before, its own truth | After, arms-down truth | After | Change [95% CI] | Change |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | 1.5 | 0.26 [0.11, 0.42] | 0.27 [0.18, 0.36] | meets | +0.01 [-0.10, +0.13] | no clear change |
| `bust` | 2.0 | 1.07 [0.60, 1.65] | 0.59 [0.29, 0.97] | meets | -0.48 [-1.24, +0.26] | no clear change |
| `under_bust` | 2.0 | 2.80 [1.16, 5.44] | 2.18 [0.66, 4.60] | unresolved | -0.62 [-1.37, +0.17] | no clear change |
| `bust_span` | 1.5 | 0.32 [0.10, 0.66] | 0.38 [0.18, 0.73] | meets | +0.06 [-0.02, +0.14] | no clear change |
| `waist` | 2.0 | 1.12 [0.83, 1.37] | 0.89 [0.39, 1.57] | meets | -0.23 [-0.69, +0.36] | no clear change |
| `hip` | 2.0 | 1.25 [0.86, 1.58] | 0.85 [0.50, 1.34] | meets | -0.39 [-0.78, +0.06] | no clear change |
| `shoulder_to_bust_point` | 1.5 | 0.33 [0.14, 0.52] | 0.36 [0.20, 0.51] | meets | +0.03 [-0.22, +0.26] | no clear change |
| `shoulder_to_under_bust` | 1.5 | 2.48 [0.51, 5.95] | 2.42 [0.42, 5.89] | unresolved | -0.06 [-0.30, +0.18] | no clear change |
| `shoulder_to_waist` | 1.5 | 0.63 [0.36, 0.95] | 0.67 [0.43, 0.97] | meets | +0.03 [-0.38, +0.49] | no clear change |
| `half_length` | 1.5 | 0.83 [0.46, 1.38] | 0.89 [0.42, 1.51] | unresolved | +0.06 [-0.28, +0.44] | no clear change |
| `waist_to_knee` | 1.5 | 0.46 [0.28, 0.63] | 0.27 [0.09, 0.47] | meets | -0.19 [-0.29, -0.11] | better |
| `gown_length` | 1.5 | 0.73 [0.30, 1.27] | 0.55 [0.21, 0.91] | meets | -0.18 [-0.54, +0.17] | no clear change |
| `skirt_length` | 1.5 | 0.51 [0.23, 0.81] | 0.43 [0.26, 0.64] | meets | -0.08 [-0.26, +0.12] | no clear change |
| `trouser_length` | 1.5 | 0.48 [0.21, 0.79] | 0.42 [0.25, 0.61] | meets | -0.06 [-0.27, +0.15] | no clear change |
| `thigh` | 2.0 | 0.89 [0.33, 1.55] | 0.47 [0.15, 0.86] | meets | -0.42 [-0.79, -0.04] | better |
| `knee` | 2.0 | 0.23 [0.05, 0.45] | 0.30 [0.21, 0.40] | meets | +0.08 [-0.07, +0.20] | no clear change |
| `sleeve_length` | 1.5 | 0.28 [0.15, 0.41] | 0.27 [0.10, 0.48] | meets | -0.01 [-0.15, +0.13] | no clear change |
| `sleeve_width` | 2.0 | 0.45 [0.20, 0.74] | 0.28 [0.11, 0.51] | meets | -0.18 [-0.57, +0.19] | no clear change |

#### arms_low, typed height, men: answered 8 of 8; MAE within target on 13 of 14 (before 13 of 14)

| Measure | Target (cm) | Before, its own truth | After, arms-down truth | After | Change [95% CI] | Change |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | 1.5 | 0.40 [0.22, 0.59] | 0.29 [0.14, 0.50] | meets | -0.11 [-0.23, +0.01] | no clear change |
| `chest` | 2.0 | 1.24 [0.85, 1.69] | 1.48 [0.97, 2.00] | unresolved | +0.24 [-0.55, +0.88] | no clear change |
| `waist` | 2.0 | 0.86 [0.57, 1.19] | 1.00 [0.48, 1.59] | meets | +0.14 [-0.35, +0.83] | no clear change |
| `top_length` | 1.5 | 1.86 [0.37, 4.43] | 2.05 [0.28, 5.42] | unresolved | +0.18 [-0.50, +1.21] | no clear change |
| `thigh` | 2.0 | 0.42 [0.19, 0.69] | 0.42 [0.19, 0.67] | meets | +0.00 [-0.23, +0.26] | no clear change |
| `hip` | 2.0 | 0.94 [0.53, 1.34] | 0.78 [0.43, 1.12] | meets | -0.15 [-0.47, +0.33] | no clear change |
| `knee` | 2.0 | 0.35 [0.17, 0.56] | 0.36 [0.21, 0.54] | meets | +0.01 [-0.15, +0.17] | no clear change |
| `shin` | 1.5 | 0.40 [0.19, 0.65] | 0.33 [0.12, 0.57] | meets | -0.06 [-0.17, +0.04] | no clear change |
| `waist_to_knee` | 1.5 | 0.42 [0.20, 0.67] | 0.44 [0.23, 0.66] | meets | +0.01 [-0.17, +0.17] | no clear change |
| `trouser_length` | 1.5 | 0.77 [0.52, 0.98] | 0.65 [0.42, 0.89] | meets | -0.12 [-0.23, -0.01] | better |
| `trouser_inseam` | 1.5 | 0.61 [0.35, 0.89] | 0.53 [0.27, 0.85] | meets | -0.08 [-0.17, +0.02] | no clear change |
| `biceps` | 2.0 | 1.20 [0.70, 1.73] | 1.12 [0.69, 1.58] | meets | -0.08 [-0.46, +0.30] | no clear change |
| `sleeve_length` | 1.5 | 0.83 [0.48, 1.15] | 0.56 [0.37, 0.76] | meets | -0.27 [-0.56, +0.07] | no clear change |
| `neck` | 2.0 | 0.79 [0.38, 1.28] | 0.73 [0.31, 1.16] | meets | -0.06 [-0.44, +0.29] | no clear change |

#### arms_high, measured height, women: answered 8 of 8; MAE within target on 18 of 18 (before 18 of 18)

| Measure | Target (cm) | Before, its own truth | After, arms-down truth | After | Change [95% CI] | Change |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | 1.5 | 0.26 [0.17, 0.36] | 0.24 [0.11, 0.38] | meets | -0.02 [-0.10, +0.05] | no clear change |
| `bust` | 2.0 | 1.44 [0.94, 1.98] | 1.08 [0.71, 1.56] | meets | -0.36 [-0.62, -0.12] | better |
| `under_bust` | 2.0 | 1.52 [0.83, 2.37] | 1.79 [0.79, 2.89] | unresolved | +0.26 [-0.42, +1.01] | no clear change |
| `bust_span` | 1.5 | 0.39 [0.23, 0.59] | 0.32 [0.18, 0.47] | meets | -0.07 [-0.19, +0.05] | no clear change |
| `waist` | 2.0 | 1.13 [0.49, 1.93] | 1.26 [0.62, 2.27] | unresolved | +0.13 [-0.45, +0.68] | no clear change |
| `hip` | 2.0 | 0.95 [0.42, 1.53] | 0.98 [0.44, 1.68] | meets | +0.03 [-0.38, +0.37] | no clear change |
| `shoulder_to_bust_point` | 1.5 | 0.45 [0.31, 0.59] | 0.54 [0.40, 0.68] | meets | +0.08 [-0.08, +0.31] | no clear change |
| `shoulder_to_under_bust` | 1.5 | 0.76 [0.34, 1.26] | 1.04 [0.66, 1.56] | unresolved | +0.28 [+0.02, +0.53] | worse |
| `shoulder_to_waist` | 1.5 | 0.58 [0.28, 0.90] | 0.63 [0.41, 0.87] | meets | +0.05 [-0.23, +0.37] | no clear change |
| `half_length` | 1.5 | 0.85 [0.42, 1.29] | 0.85 [0.59, 1.15] | meets | +0.00 [-0.35, +0.38] | no clear change |
| `waist_to_knee` | 1.5 | 0.31 [0.16, 0.50] | 0.27 [0.11, 0.47] | meets | -0.04 [-0.15, +0.08] | no clear change |
| `gown_length` | 1.5 | 0.57 [0.43, 0.70] | 0.59 [0.34, 0.83] | meets | +0.02 [-0.26, +0.33] | no clear change |
| `skirt_length` | 1.5 | 0.38 [0.24, 0.58] | 0.33 [0.19, 0.45] | meets | -0.06 [-0.22, +0.08] | no clear change |
| `trouser_length` | 1.5 | 0.43 [0.26, 0.65] | 0.39 [0.24, 0.55] | meets | -0.04 [-0.17, +0.09] | no clear change |
| `thigh` | 2.0 | 0.81 [0.46, 1.25] | 0.83 [0.53, 1.11] | meets | +0.02 [-0.27, +0.32] | no clear change |
| `knee` | 2.0 | 0.29 [0.18, 0.41] | 0.28 [0.11, 0.50] | meets | -0.01 [-0.16, +0.15] | no clear change |
| `sleeve_length` | 1.5 | 0.72 [0.56, 0.89] | 0.20 [0.12, 0.28] | meets | -0.52 [-0.69, -0.34] | better |
| `sleeve_width` | 2.0 | 0.57 [0.24, 0.90] | 0.51 [0.32, 0.72] | meets | -0.06 [-0.31, +0.20] | no clear change |

#### arms_high, measured height, men: answered 8 of 8; MAE within target on 14 of 14 (before 14 of 14)

| Measure | Target (cm) | Before, its own truth | After, arms-down truth | After | Change [95% CI] | Change |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | 1.5 | 0.36 [0.21, 0.51] | 0.40 [0.27, 0.54] | meets | +0.04 [-0.10, +0.15] | no clear change |
| `chest` | 2.0 | 1.52 [1.02, 1.95] | 1.03 [0.64, 1.42] | meets | -0.49 [-0.84, -0.10] | better |
| `waist` | 2.0 | 0.75 [0.32, 1.22] | 1.05 [0.54, 1.62] | meets | +0.31 [-0.19, +0.83] | no clear change |
| `top_length` | 1.5 | 0.58 [0.23, 0.98] | 0.77 [0.43, 1.22] | meets | +0.19 [-0.22, +0.55] | no clear change |
| `thigh` | 2.0 | 0.39 [0.15, 0.68] | 0.44 [0.24, 0.68] | meets | +0.05 [-0.07, +0.17] | no clear change |
| `hip` | 2.0 | 0.73 [0.24, 1.40] | 0.95 [0.41, 1.71] | meets | +0.23 [+0.09, +0.36] | worse |
| `knee` | 2.0 | 0.29 [0.20, 0.37] | 0.31 [0.21, 0.41] | meets | +0.03 [-0.11, +0.15] | no clear change |
| `shin` | 1.5 | 0.25 [0.15, 0.36] | 0.24 [0.14, 0.37] | meets | -0.01 [-0.11, +0.07] | no clear change |
| `waist_to_knee` | 1.5 | 0.28 [0.16, 0.42] | 0.15 [0.08, 0.23] | meets | -0.13 [-0.26, -0.03] | better |
| `trouser_length` | 1.5 | 0.39 [0.24, 0.54] | 0.31 [0.21, 0.38] | meets | -0.09 [-0.24, +0.07] | no clear change |
| `trouser_inseam` | 1.5 | 0.37 [0.21, 0.55] | 0.32 [0.25, 0.40] | meets | -0.05 [-0.20, +0.08] | no clear change |
| `biceps` | 2.0 | 0.48 [0.27, 0.68] | 0.62 [0.37, 0.91] | meets | +0.14 [-0.14, +0.42] | no clear change |
| `sleeve_length` | 1.5 | 0.68 [0.47, 0.88] | 0.28 [0.13, 0.51] | meets | -0.40 [-0.58, -0.23] | better |
| `neck` | 2.0 | 0.44 [0.24, 0.62] | 0.52 [0.33, 0.75] | meets | +0.09 [-0.16, +0.31] | no clear change |

#### arms_high, typed height, women: answered 8 of 8; MAE within target on 18 of 18 (before 18 of 18)

| Measure | Target (cm) | Before, its own truth | After, arms-down truth | After | Change [95% CI] | Change |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | 1.5 | 0.23 [0.16, 0.31] | 0.19 [0.08, 0.30] | meets | -0.04 [-0.09, +0.03] | no clear change |
| `bust` | 2.0 | 1.40 [0.80, 2.01] | 1.11 [0.66, 1.61] | meets | -0.29 [-0.58, -0.01] | better |
| `under_bust` | 2.0 | 1.11 [0.38, 2.05] | 1.59 [0.80, 2.50] | unresolved | +0.48 [+0.08, +0.94] | worse |
| `bust_span` | 1.5 | 0.34 [0.16, 0.56] | 0.34 [0.21, 0.48] | meets | +0.00 [-0.13, +0.12] | no clear change |
| `waist` | 2.0 | 1.03 [0.55, 1.61] | 1.18 [0.56, 2.02] | unresolved | +0.16 [-0.43, +0.81] | no clear change |
| `hip` | 2.0 | 0.70 [0.31, 1.11] | 0.89 [0.35, 1.51] | meets | +0.19 [-0.42, +0.88] | no clear change |
| `shoulder_to_bust_point` | 1.5 | 0.42 [0.25, 0.60] | 0.50 [0.31, 0.68] | meets | +0.08 [-0.07, +0.23] | no clear change |
| `shoulder_to_under_bust` | 1.5 | 0.75 [0.35, 1.26] | 1.18 [0.75, 1.63] | unresolved | +0.42 [+0.17, +0.68] | worse |
| `shoulder_to_waist` | 1.5 | 0.60 [0.35, 0.82] | 0.82 [0.64, 0.98] | meets | +0.22 [-0.13, +0.60] | no clear change |
| `half_length` | 1.5 | 0.87 [0.46, 1.31] | 1.09 [0.77, 1.40] | meets | +0.22 [-0.22, +0.68] | no clear change |
| `waist_to_knee` | 1.5 | 0.58 [0.34, 0.86] | 0.70 [0.45, 0.95] | meets | +0.12 [-0.01, +0.26] | no clear change |
| `gown_length` | 1.5 | 0.80 [0.46, 1.17] | 0.95 [0.51, 1.43] | meets | +0.15 [-0.19, +0.52] | no clear change |
| `skirt_length` | 1.5 | 0.63 [0.35, 0.93] | 0.72 [0.42, 1.00] | meets | +0.09 [-0.07, +0.26] | no clear change |
| `trouser_length` | 1.5 | 0.64 [0.39, 0.92] | 0.73 [0.47, 1.00] | meets | +0.09 [-0.04, +0.24] | no clear change |
| `thigh` | 2.0 | 0.61 [0.25, 1.01] | 0.79 [0.51, 1.17] | meets | +0.18 [-0.28, +0.77] | no clear change |
| `knee` | 2.0 | 0.23 [0.14, 0.35] | 0.27 [0.13, 0.43] | meets | +0.04 [-0.14, +0.20] | no clear change |
| `sleeve_length` | 1.5 | 0.64 [0.43, 0.91] | 0.28 [0.17, 0.39] | meets | -0.36 [-0.62, -0.11] | better |
| `sleeve_width` | 2.0 | 0.58 [0.35, 0.81] | 0.48 [0.35, 0.63] | meets | -0.10 [-0.33, +0.08] | no clear change |

#### arms_high, typed height, men: answered 8 of 8; MAE within target on 14 of 14 (before 14 of 14)

| Measure | Target (cm) | Before, its own truth | After, arms-down truth | After | Change [95% CI] | Change |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | 1.5 | 0.37 [0.26, 0.48] | 0.32 [0.15, 0.51] | meets | -0.05 [-0.17, +0.06] | no clear change |
| `chest` | 2.0 | 1.45 [1.01, 1.93] | 0.91 [0.60, 1.21] | meets | -0.54 [-0.90, -0.20] | better |
| `waist` | 2.0 | 0.67 [0.34, 1.03] | 1.01 [0.61, 1.49] | meets | +0.34 [-0.10, +0.82] | no clear change |
| `top_length` | 1.5 | 0.44 [0.15, 0.74] | 0.70 [0.34, 1.14] | meets | +0.26 [-0.16, +0.65] | no clear change |
| `thigh` | 2.0 | 0.41 [0.25, 0.60] | 0.37 [0.17, 0.60] | meets | -0.04 [-0.15, +0.09] | no clear change |
| `hip` | 2.0 | 0.72 [0.30, 1.31] | 0.86 [0.40, 1.51] | meets | +0.14 [-0.06, +0.35] | no clear change |
| `knee` | 2.0 | 0.27 [0.19, 0.36] | 0.26 [0.13, 0.41] | meets | -0.01 [-0.13, +0.12] | no clear change |
| `shin` | 1.5 | 0.24 [0.13, 0.34] | 0.25 [0.15, 0.35] | meets | +0.01 [-0.09, +0.10] | no clear change |
| `waist_to_knee` | 1.5 | 0.65 [0.40, 0.91] | 0.54 [0.29, 0.81] | meets | -0.11 [-0.24, +0.01] | no clear change |
| `trouser_length` | 1.5 | 0.71 [0.48, 0.92] | 0.72 [0.45, 0.97] | meets | +0.01 [-0.16, +0.18] | no clear change |
| `trouser_inseam` | 1.5 | 0.64 [0.41, 0.87] | 0.61 [0.42, 0.78] | meets | -0.03 [-0.15, +0.09] | no clear change |
| `biceps` | 2.0 | 0.45 [0.25, 0.65] | 0.55 [0.32, 0.79] | meets | +0.09 [-0.15, +0.34] | no clear change |
| `sleeve_length` | 1.5 | 0.87 [0.54, 1.20] | 0.55 [0.29, 0.87] | meets | -0.32 [-0.56, -0.06] | better |
| `neck` | 2.0 | 0.38 [0.23, 0.55] | 0.46 [0.24, 0.70] | meets | +0.08 [-0.16, +0.30] | no clear change |
<!-- end of written tables -->

## What still misses, and why

On the wide set at measured height (tables above), every miss and every row still unresolved over its target:

| Sex | Measure | After (cm) | Stand-in body against tape | Photo reading against stand-in | Why |
| --- | --- | ---: | ---: | ---: | --- |
| women | gown length | 1.95 | 1.57 | 0.60 | proxy: ANSUR's cervicale-to-ankle drop is not the mesh's gown line; the guess from height alone is 0.84 |
| women | thigh | 1.91 | 1.68 | 0.54 | body model; withheld with a typed weight (guess 1.80) |
| women | sleeve | 1.58 | 1.40 | 0.27 | body model; definition (chord, or a tape over the deltoid) not settled by this data |
| women | shoulder to waist, shoulder to bust point | 1.53, 1.34 | 1.35, 1.04 | 0.47, 0.64 | proxy (ANSUR's back length against the front arc) |
| men | chest | 2.63 | 2.38 | 0.83 | body model: no Anny body holds the chest with the neck, arm and thigh; with a typed weight 2.30 |
| men | hip | 2.59 | 2.22 | 0.87 | body model (bias +2.45, the stand-in's +1.88); withheld with a typed weight |
| men | thigh | 2.04 | 1.81 | 0.50 | body model |
| men | top length, shin, inseam | 1.91, 1.95, 1.76 | 1.42, 1.67, 1.67 | 0.72, 0.43, 0.29 | proxies (vertical drops between landmarks against surface arcs and joint distances) |
| men | neck | 1.78 | 1.43 | 0.59 | proxy (Adam's apple against the narrowest girth); withheld with a typed weight |
| men | sleeve | 1.55 | 1.51 | 0.22 | body model |

- **The photo reading is no longer the problem on these bodies.** At measured height the estimate is within 0.2 to 1.0 cm of the body it was shown, on every measure, both sexes; what is left is the stand-in body's own gap to the tape, which no change to the estimator can close on these photos.
- **That gap is the body model.** The stand-in is the Anny body closest to each soldier's own tape, found with the tape in hand (round 1, C). Where it misses by 1.4 to 2.4 cm the shape space cannot take that person's proportions; round 1 showed the trade on men's chest (fitted alone 0.58 cm, with every measure 2.37). A body model with more freedom (Anny's local shape changes, CC0, not used here) is the next lever; it is untested.
- **On real photos the gap could be smaller or larger.** A real photo shows the real person, not the closest Anny body; whether the estimator reads past its shape space there is not something stand-ins can show. Correcting the estimate by the stand-ins' biases was therefore not done: it would learn the fit's own gaps, not the photos'.
- **Proxies** are measures ANSUR tapes differently from the template. Part of their error is the definition and is not a mistake of the photos; they stay counted, as in round 1.
- **The typed height** costs men most (at typed height men miss 6 of 14 on the wide set): their reported heights are 2.28 cm tall on average.

## What this does not show

- Real photos: clothes, hair, light, cameras, posture. Every photo here is a rendered Anny body in skin-tight clothes on a plain wall.
- The three women's measures no public set tapes (under bust, bust span, shoulder to under bust), except on synthetic bodies.
- The held-out half is 108 people per sex: intervals are about 0.2 to 0.4 cm either side, and a verdict near the target can move with more people.
- The typed weight in the service: no message carries it yet.
- Which sleeve definition matches a tailor's tape (round 1, C3).


## Rerun

All from the repository root; data and models stay outside it (`ACCURACY_OUT`, default `~/work/apparule-measure-accuracy`).

| Step | Command | Where it ran, how long |
| --- | --- | --- |
| Re-tape an old set or feature array arms down | `make measurement-retape KIND=set SRC=... DST=...` (or `KIND=npz`) | homebox, 4 workers: the 12,338 training captures took 3 h 19 min under a load of 15 to 31 |
| Wide training set | `make benchmark-synth OUT=.../train-v4 COUNT=2000 ARGS="--profile train-wide --seed 16180339 --digits 5 --workers 4"`, then `make anny-fit-features` | homebox: 81 min, features 6 min (1,986 of 2,000 kept) |
| Train | `make anny-fit-train SETS="--set train-v1 train-down.npz ... --set train-v4 train-v4.npz ..." OUT=...` | homebox, 4 threads: 2 h 35 min (MLP 52 min, routes on 1,432 held-out captures, refinement of 200 for the residual ceiling) |
| Stand-in photos from the wide fit | `python -m dataset_validation.photos render FIT_DIR --run all_matched_wide ...` | homebox: 29 min |
| Score from cached features | `make measurement-accuracy-predict MODEL=... TAG=...`, then `make measurement-accuracy MODELS="tag=dir ..." OUT=results.json` | Mac: minutes |
| Weight gate into the model | `python -m dataset_validation.accuracy tune results.json --tag TAG --model DIR` | seconds |
| Full pipeline, final | `python -m dataset_validation.photos estimate SET --method anny_fit_v1 ...` (held-out half) and `make benchmark DATA=.../synth-down/SET METHOD=anny_fit_v1` | homebox |
| Tables | `python -m dataset_validation.accuracy tables results.json --tag TAG --final LABEL=TAG ...` | seconds |
