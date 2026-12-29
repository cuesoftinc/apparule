# Measurement model, round 2: fixes scored on held-out real people

> **Void since 29 Dec 2026.** The accuracy figures here for shoulder, trouser, skirt and gown length and inside leg were scored against a
> tape that did not follow the tailor's definition: trouser, skirt, gown and inside leg stopped at the ankle, shoulder was a straight line
> beside the joints. Do not quote any figure from this page. New ones follow once the reference tape is corrected and real people are measured.

> Rulings C58 and C71: the model is built and validated on public datasets of real people; the owner's own photos and tape are the owner's held-out test and are never used here. Ruling C20: every score below is on **SYNTHETIC photos** (Anny bodies fitted to real people's tape, then rendered), never on photos of people.
> Branch `feature/measurement/real-people-accuracy`, from `feature/measurement/dataset-validation` (round 1: [dataset-validation.md](dataset-validation.md)). Source level: full code and data files, the runs named in [Rerun](#rerun). Tables between the `written by` markers come from `python -m dataset_validation.accuracy tables` on `compare-r3-final.json`; the text around them is by hand.
> Second attempt of this round (8 Dec 2026). The first attempt's report was failed by review; what it got wrong is corrected here: its claim that the photo reading could not be improved on these tests (a learnt correction can, at a cost on synthetic bodies, fix 6), a typed weight that moved numbers by shares fitted on the stand-ins (it no longer changes a number, fix 3), a gate and routes judged against proxy definitions (now only on measures ANSUR tapes the same way), a gate in the tables that was not the shipped one, a thigh and a sleeve called ANSUR's that were not (fix 1), a synthetic comparison against two truths, and decisions read off the scored half and off v2-heldout (What is scored).

## Summary

- **Made.** (1) The thigh and the sleeve are now taped as ANSUR II defines them, the thigh at the gluteal furrow and the sleeve as the outseam over the shoulder, on the body with its arms hanging; every synthetic set and the 14,324 training captures were re-taped, the stand-ins were refitted under the new tape, and the model was retrained (`anny_fit_v1_r3`, now the default). (2) The training ranges cover what the body builder allows (from the first attempt). (3) A typed weight never changes a number: it withholds men's hip, and any of the six direct girths whose reading is implausible for that height and weight. (4) The arms-low misses are single bodies: one is a fault in the synthetic truth, not fixed. (5) Tests pin the 15 degree tilt cutoff. (6) On the tune half: two routes kept, the typed-height correction not kept, and a learnt bias correction measured and not shipped because it makes every synthetic set worse.
- **Held-out stand-ins (108 per sex), meets / unresolved / misses, before to after.** Measured height: women 9/3/3 to **12/2/1**, men 1/7/6 to **5/3/6**. Typed height: women 6/7/2 to **8/7/0**, men 1/4/9 to **1/6/7**. With a typed weight (the shipped gate): women 12/2/1 and 8/7/0 with all 6 girths given; men 5/3/5 and 2/6/5 with 6 of 7 (hip withheld).
- **Fix 1 bought the thigh and the women's sleeve** (measured height): women's thigh 2.06 to 1.42 cm and men's 2.25 to 1.57 (both now meet), women's sleeve 4.19 to 1.17 (meets). **Men's sleeve is 3.07 before and 2.10 after, a miss**: under ANSUR's outseam the stand-in body itself is 2.01 cm off the tape (bias +1.52); with the old chord through the joints the same bodies read 1.56. Which is nearer a tailor's tape on a man is not settled by these data.
- **Men's chest got worse and still misses**: 1.98 to 2.60 cm. It is taped as ANSUR tapes it, arms hanging, and the stand-in body's own chest is 2.40 cm off the tape (bias -2.22); the old raised-arm tape read the same bodies about 2 cm larger, which hid that. Men's hip 2.65 to 2.40 (misses; the stand-in is +1.98).
- **At measured height, most of every remaining miss is the stand-in body, not the reading**: on each miss the stand-in body is 1.4 to 2.4 cm off the tape while the estimate is 0.3 to 0.9 cm (MAE) from the body it was shown. At typed height the reading carries more: on men's misses the estimate is 0.90 to 1.76 cm from the body (chest 1.47, hip 1.75, trouser length 1.76), and the stand-in carries +0.92 of trouser length's +2.17 cm bias and +1.24 of top length's +2.48. Learnt on the tune half and taken off, a constant per measure would bring measured height to women 13/2/0 and men 7/7/0, but it makes every synthetic set worse (v2-heldout men 0.43 to 1.19 cm mean MAE), so by the rule it is not shipped: it learns how the stand-ins were made, which a real photo need not share.
- **Synthetic held-out sets**: after, every set has at least as many measures within target as before, with before scored on the truth its model learnt or on today's (measured height, women then men: v2-heldout 18 of 18 and 14 of 14 after, before 18 and 14 on its own truth, 16 and 12 on today's; arms_low 16 and 13 after, before 16 and 13, or 15 and 11; arms_high 18 and 14 after, before 18 and 14, or 16 and 12, at typed height 17 and 11; arms_t refused 16 of 16 as before). Scored on one truth, of 120 comparisons on measures whose definition did not change 7 are better, 110 show no clear change and **3 are worse**, all on arms_low's 8 bodies per sex: women's knee +0.19 and +0.22 cm, men's inseam +0.15 (to 0.40 to 0.45 cm, inside the 2.0 and 1.5 cm targets). Every other like-for-like row that rose by 0.2 cm or more, none clear on 8 bodies per sex: the waist on both arm sets at every height and sex (+0.23 to +0.36 cm), arms_high's hip (men +0.31 and +0.32, women +0.45 at typed height) and women's under bust (+0.32, +0.27), and on arms_low men's top length (+0.32 measured, 1.77 to 2.08, and +0.27 typed), men's biceps (+0.21 measured) and men's hip (+0.20 typed). That breaks "nothing gets worse" on arms_low, and it is not fixed: fixing it from arms_low would be tuning on a held-out set.
- **Stopped** with these misses: at measured height women's gown length (a proxy), men's chest, hip, sleeve, top length, shin and inseam. What limits them: the **stand-ins' construction** (each is fitted to all of a soldier's matched tapes at once, proxies included; fitted to the five direct tapes only, round 1's `direct_only` read men's chest at 0.58 cm and hip at 0.38, so the chest and hip misses are a trade the fit makes, not a limit of the body model shown here; whether the shape space can hold a man's outseam with his trunk is not settled), the **proxy definitions** (ANSUR's straight drops between bony points against the mesh's surface arcs and joint distances), the **typed height** (at typed height men miss 7 of 14 against 6 at measured height: the soldiers report themselves 2.3 cm taller than they are) and, untested, **real photos**. The rule forbids learning the stand-ins' gaps; the next levers are stand-ins refitted on the direct tapes only, a richer body model (Anny's local shape changes) and photos of real people with tape.

## What is scored

**Real people, as stand-ins.** No public set pairs photos of people with their tape. Round 1 (section E) fitted an Anny body to each of 432 ANSUR II soldiers' own tape (216 women, 216 men, stratified by height and BMI and weighted back to the survey) and rendered it as the capture guide's front and side photos. Here the bodies of round 1's wide fit (`all_matched_wide`: gender over its whole side, age and proportions over 0 to 1) were fitted again under today's tape (`make measurement-refit`: the same targets and objective, with the thigh and sleeve taped as ANSUR tapes them, one start per subject from its round-1 body, the earlier cost kept as `previous_cost`) and rendered again with the same seeds, so every photo's arm angles, camera and clothes are round 1's and only the body moved (`ansur432-r3`). Round 1's trained-range fit (`all_matched`) was not refitted and is not scored: it was fitted under the old thigh and sleeve.

Each score is the estimate against the soldier's ANSUR II tape. Beside it: the height-and-weight guess (least squares on every ANSUR subject outside the 432), the **stand-in body against the tape** (the fitted body's own arms-down tape) and the **photo reading against the stand-in** (the estimate against that body). A stand-in is the Anny body closest to the soldier by tape, found with the tape in hand; a real photo shows the soldier.

**A fixed held-out half.** Each stratum of the 432 (height tercile by BMI band, 12 subjects) is split in two by a fixed seed (`accuracy.SPLIT_SEED`, 20261208): 108 women and 108 men are **scored**, the other 108 and 108 are the **tune** half. **The rule**: anything fitted to the stand-ins is fitted on the tune half and kept only when it gains there by `MARGIN_CM` (0.05 cm) and makes no synthetic number worse; the scored half decides nothing. What was decided, and on what:

| Decision | Decided on | Synthetic check |
| --- | --- | --- |
| A measure's route (direct, tape or their mean), on the six measures ANSUR tapes the mesh's way | tune half, both heights and sexes pooled (`accuracy.tune_routes`) | the model's own held-out training captures: no more than 0.05 cm worse |
| Which girths a typed weight releases, of the six direct girths | tune half, reported height and weight (`accuracy.fit_gate`) | none: the gate changes no number |
| The typed-height correction | tune half (`accuracy.height_correction`) | reported beside it, decides nothing |
| A bias correction learnt from the stand-ins | tune half (`accuracy.fit_offsets`) | the synthetic held-out sets: it fails there, so it is reported and not shipped |
| The thigh's level under the crotch | where the buttock-thigh bend lies on 100 training bodies | |
| Training ranges, routes at training time, refusal limits | synthetic training captures only (`anny_fit/train.py`) | |

Nothing was chosen on v2-heldout, arms_low, arms_high or arms_t (the first attempt rejected one alternative on v2-heldout; nothing here was), on the scored half, or on the owner's own photos.

**Synthetic held-out sets.** v2-heldout (64), arms_low (16, front arms 15 to 24 degrees), arms_high (16, 66 to 74) and arms_t (16, 88 to 98), re-taped from their recorded phenotypes under today's tape (`benchmark/synth/retape.py`, `synth-r3`); each truth file keeps the original front-pose truth as `meta.measures_front`. Before and after are scored against **one truth**, today's. A measure whose truth moved by more than 0.1 cm on average between the original truth and today's (`accuracy.changed_truth`: on every set the sleeve, the thigh, men's chest and the women's front lengths through the bust apex, 0.24 to 1.22 cm on average; on v2-heldout, arms_high and arms_t also the bust, the upper arm and the neck) changed definition: it gets no better-or-worse verdict, and the table shows the estimator before against the truth it was built for beside today's. On every other measure the change is a paired bootstrap over subjects on today's truth, "worse" only when the whole 95% interval of the change is above zero.

**Intervals and verdicts** are round 1's: weighted MAE with a 95% bootstrap interval over subjects (2,000 draws); **meets** when the whole interval is at or under the target (2.0 cm girths, 1.5 cm lengths), **misses** when it is wholly above, **unresolved** otherwise.

**Before** is the estimator on main (`anny_fit_v1`, its 4 Dec model, main's code) through the full service pipeline on the refitted stand-ins. **After** is this round's model (`anny_fit_v1_r3` with the kept routes and gate) through the same full pipeline (QC, detection, refinement, refusals). The steps between are scored from cached photo features (`accuracy.py predict`: the learned part and the arms-down tape, no refinement); fixes 1 and 2 with the first attempt's code, whose tape is the old thigh and sleeve.

## The fixes

### 1. Tape with the arms hanging, the way ANSUR II defines each measure

ANSUR II tapes standing, arms straight and hanging, elbows lightly touching the sides (handbook 6.4), and so does a tailor. The truth and the estimator taped each body in the front photo's pose (arms 15 to 85 degrees out), so the sleeve read 2.8 to 4.6 cm shorter and men's chest 1.3 to 2.1 cm larger than a tape on the same body hanging (round 1, C3).

- `anny_fit/body.py` hangs both arms 5 degrees from the sides (`DOWN_DEG`, the oracle fit's posture) with a solver on the bone poses alone, run to convergence; `anny_fit/tape.py` tapes that body. `benchmark/body_truth.py` cuts the arm girth on the arm's own vertices, because a hanging arm can meet the trunk. Men's chest is ANSUR's chest circumference, the maximum horizontal girth at the level of chest point anterior (TR15-007, 24), now on the hanging body.
- **Two tapes now follow ANSUR's written definitions**; the first attempt called both "the same" when they were not:
  - **Sleeve.** ANSUR's sleeve outseam: "use a tape to measure the straight-line distance between the acromion landmark and the stylion landmark. The tape follows the surface of the shoulder and deltoid muscle, but will span body hollows as it moves down the arm" (handbook 6.4.74). The tape took acromion to elbow joint to wrist joint, straight segments through the joints. It now lays a taut tape from the acromion point over the shoulder and down the outside of the arm to the wrist joint (the stylion's level), in three planes about that line, averaged (`BodyTape.sleeve_outseam`: round 1's `landmarks.sleeve_outseam` moved into the tape, with the outside of the arm taken away from the body and up so a raised arm is taped too).
  - **Thigh.** ANSUR tapes "the circumference of the thigh at its juncture with the buttock (gluteal furrow point) ... perpendicular to the long axis of the thigh" (6.4.79); the tape took 5 cm under the crotch. On Anny meshes the bend between buttock and thigh on the back profile lies at the crotch (100 training bodies: median 0.8 cm under it for women and 0.0 cm for men, 10th to 90th percentile -1.6 to +2.8 cm), so the tape now cuts the thigh square to the leg 1 cm under the crotch, where the leg section is clean (`FURROW_BELOW_CROTCH`). On those bodies that reads 1.5 to 1.6 cm more than 5 cm down.
- **Proxies stay proxies.** Knee (ANSUR's lower thigh above the kneecap), the upper arm (ANSUR's flexed biceps), neck (ANSUR's at the Adam's apple), waist (at the navel) and the trunk and leg lengths (ANSUR's straight drops between bony points) are not the mesh's definitions; `measure_map.py` marks them `proxy` and says how each differs. Only the six `direct` measures (shoulder, bust or chest, hip, thigh, sleeve) are used to decide anything on the stand-ins.
- Every set was re-taped under the new tape (`benchmark/synth/retape.py`): the four synthetic held-out sets and the training sets (14,324 captures; 1 of train-v3's 3,972 could not be taped and was dropped). A model now records the truth it learnt (`truth_definitions` in `meta.json`, `body_truth.TRUTH_DEFINITIONS`) and `anny_fit/estimate.py` refuses a model of another, so a network that learnt the old thigh cannot be paired with the new tape (`test_a_model_trained_on_an_earlier_definition_of_the_truth_is_not_loaded`, which fails with the check removed). The first attempt's model (`anny_fit_v1_r2`) is refused for that reason; the default is `anny_fit_v1_r3`. The service image fetches it from the release `anny-fit-v1-r3`, its three files pinned by SHA-256 in `anny_fit/weights.py` (`tests/test_anny_fit_weights.py` fails when the pinned model, the default folder, the truth it learnt and the Dockerfile's and compose's model folder disagree); that release must exist before an image is built with `WITH_ANNY=true`.
- **The stand-ins were refitted under the new tape.** Their own gap to the tape, weighted over all 432 (`run5` against round 1's `run4`): women's thigh 1.87 to 1.11 cm (bias -1.70 to -0.29), men's thigh 1.91 to 1.51 (-1.36 to -0.01), women's sleeve 1.37 to 1.11 (-1.04 to +0.04); **men's sleeve 1.40 to 1.85 (bias -0.12 to +1.34)**; every other measure moved by 0.11 cm or less (men's biceps 1.68 to 1.57 the most). On Anny's men the tape over the deltoid runs 1.46 cm longer than the chord (round 1, C3), and the refit did not shorten the arm to the soldiers' outseam. A check on 6 men (its output was not kept, so its figures are not reproducible from files) cut the sleeve's tolerance from 1.5 to 0.3 cm, brought 4 of them within 0.3 cm of their tape and cost the chest 0.9 to 1.8 cm and the hip up to 1.5 cm, and found 80 further iterations moved none of the six. The refit's own records mark none of the 432 as converged and 356 stopped after 10 to 19 evaluations (`run5/fit_all_matched_wide_*.jsonl`), so whether the shape space can hold the outseam with the trunk is not settled, nor whether Anny's male shoulder or this tape's line over it is what differs from a real man.

### 2. Train over the ranges the body builder allows

The estimator was trained with gender 0.9 to 1.0 (women) and 0 to 0.1 (men), age 0.3 to 0.85 and proportions 0.05 to 0.95, while real people fitted with the wider ranges sit at those limits (round 1, C1, C6). Profile `train-wide` (`benchmark/synth/generate.py`) draws gender over each sex's whole side (0.5 to 1.0, 0 to 0.5), proportions 0 to 1, age 0.3 to 1.0 and front arms 12 to 80 degrees; 2,000 captures were drawn (seed 16180339) and 1,986 kept. These ranges come from the body builder; nothing in them was fitted to the soldiers.

### 3. An optional typed weight

`AnnyFit.fit(..., weight_kg=...)` and the pipeline's `weight_kg` on a capture message (`anny_fit/estimate.py` `gated`). **A typed weight never changes a number.** It decides which girths are given:

- Only the girths ANSUR tapes the mesh's way are gated: women's bust, hip and thigh, men's chest, hip and thigh (`accuracy.gated_names`). The guess from height and weight is fitted on ANSUR's own definitions, so against a proxy (knee, upper arm, neck, waist) it would win by definition; proxies pass through untouched.
- A gated girth is released only where, on the tune half at the reported height and weight (what a customer types), the photo reading's weighted MAE beats the guess's by 0.05 cm. Released: women's bust (tune half 1.93 against the guess's 4.02 cm), hip (1.87 against 2.49) and thigh (1.34 against 1.83), men's chest (2.02 against 2.68) and thigh (1.63 against 2.22). Withheld: men's hip (2.82 against 2.47).
- A released girth is still withheld for one person when the photo reading lies more than 3 of the guess's own spreads from that person's guess (a fixed constant, not fitted).
- One gate is fitted (reported inputs) and written to the model; the tables use that gate at both heights, fed the measured stature and weight with the measured height and the reported ones with the reported height.
- On the synthetic sets, each body given its own weight (its BMI times its height squared), the gate withholds men's hip on every body and, of the released girths, 1 of 32 men's chests and 1 of 32 women's hips on v2-heldout and 1 of 8 women's busts on arms_high; it changes no number.

The capture message's schema (`api/common/contract/capture.ready.schema.json`, `additionalProperties: false`) has no `weight_kg`, and neither the API nor the apps ask for one; until they do this code is not reached in the service.

### 4. Arms held low

train-wide draws front arms from 12 degrees (fix 2). The arms-low misses are not the arm angle: each is one body of the eight per sex. With the first attempt's model (`fix2`, cached features) the 16 arms_low captures (8 bodies at two heights) read under bust, shoulder to under bust and men's top length within 2.4 cm on every body but these:

- `arms_low/subject_001_women` (22 degrees): under bust +10.0 and +10.3 cm, shoulder to under bust -13.8 cm. **The truth is wrong**: its fold is found 17.7 cm under the bust apex and 2 cm over the waist (truth under bust 64.6 cm, under that body's waist of 66.7 cm; shoulder to under bust 38.5 cm). The fold search runs from 1 cm to 14% of stature under the apex (`FOLD_MAX_DROP`); on a flat chest (cup 0.03, weight 0.22) the sharpest bend in that band is the rib cage turning into the belly. The same defect sits in the training truth: 68 of 3,000 train-v1 women (2.3%) have the fold more than 7% of stature under the apex, and the ten deepest all have an under bust smaller than their waist. A narrower band is not a fix: on 11 bodies (8 of those training women, 3 held-out bodies), bands of 6, 7 and 8% of stature put the fold in different places and leave 1 to 3 of them with no fold at all, which on a fitted body would refuse the capture (`body_unreadable`) of a real slim woman.
- `arms_low/subject_008_men` (18 degrees): top length -13.7 cm. A heavy body (weight 1.82); the truth's arc down the front over the belly is 86.8 cm against a neck-to-crotch drop of 73.4 cm, and the estimate reads 71.7 to 74.8.

A fold landmark that holds on flat chests fixes the first; it redefines the under bust, which no public set tapes, and was not done. With this round's model arms_low's under bust is 2.54 cm and shoulder to under bust 2.48 (women, measured height), still these bodies.

### 5. The 15 degree tilt cutoff

`tests/test_qc.py`: a figure 32% of the frame long is a person 0.3 degrees under `QC.max_tilt_degrees` and nobody found 0.3 degrees over it (`qc/person.py`), and the pose check says `camera_tilt` only past the cutoff on its own axis (`qc/pose.py`), front and side. Each guard was broken by a degree and its test failed (2 failures each), then restored.

### 6. From the error analysis

- **Routes on every held-out capture** (from the first attempt): the route of each measure is chosen at training time on every held-out training capture's arms-down tape (`evaluate.hanging_measures`), not on 200; the refinement still runs on 200 for the residual ceiling.
- **Routes tuned on the stand-ins** (`accuracy.tune_routes`): chosen per measure on the tune half among direct, tape and their mean, kept only where one beats the trained route there by 0.05 cm and costs the model's own held-out training captures no more than 0.05 cm, and only on the six direct measures (tuning a proxy's route to ANSUR's tape would learn the definition gap). Kept: **chest** mean to direct (tune half 2.25 to 2.11 cm) and **hip** direct to mean (2.15 to 2.06). On the scored half they moved men's chest 2.67 to 2.60 and hip 2.54 to 2.40 at measured height and no verdict (cached features).
- **The typed height.** ANSUR's soldiers report a height 1.24 cm (women) and 2.28 cm (men) above their stature (5,636 subjects outside the 432). Taking that mean off a reported height before measuring (`self_corrected`), on the tune half (mean MAE over the matched measures): men 1.990 to 1.766 cm, women 1.468 to 1.456. It does not lower women's by the margin, so by the rule it is not kept. For men it helps these soldiers, but it assumes a customer over-reports a typed height the way a soldier does, which nothing here shows; on the synthetic sets, whose typed heights carry no over-report, the same correction raises men's mean MAE by 0.22 to 0.44 cm (v2-heldout 0.547 to 0.902). Not shipped; whether to take a population's over-report off a typed height is an owner's decision, with these numbers.
- **The stand-ins' own biases, learnt and taken off (measured, not shipped).** The first attempt said this round "cannot get further on these tests"; that was wrong. A constant per measure, sex and height mode, the weighted mean error of this round's estimate on the tune half (`accuracy.fit_offsets`), taken off the scored half's full-pipeline estimates: measured height women 12/2/1 to 13/2/0 and men 5/3/6 to 7/7/0; typed height women 8/7/0 to 12/3/0 and men 1/6/7 to 4/10/0 (tables below). The same offsets on the synthetic held-out sets make every set worse: v2-heldout men's mean MAE 0.43 to 1.19 cm at measured height (14 to 11 of 14 within target) and 0.56 to 1.54 at typed height (14 to 8 of 14), women's 0.48 to 0.75 and 0.65 to 0.86. So by the rule they are not shipped. They are mostly the stand-in body's own gap (men's chest offset -1.97 cm against the stand-in's bias of -2.22, hip +1.74 against +1.98, sleeve +1.22 against +1.52): they learn how these stand-ins were made, which a real photo of the soldier, showing his own chest rather than the closest Anny chest, need not share. That is a choice made on that evidence, not a limit of the photo reading: on these stand-ins a learnt correction does remove most of the remaining error.

## Before and after

Before: `anny_fit_v1` on main with its 4 Dec model. After: `anny_fit_v1_r3` with the routes and gate the tune half kept, both through the full pipeline on the scored half. "With typed weight" is the after estimates through the shipped gate. The steps between, the decisions, the bias correction and the synthetic sets follow.

<!-- written by `python -m dataset_validation.accuracy tables --final` from a `compare` result -->

Meets / unresolved / misses:

| Height | Sex | Before | After | After, with typed weight (girths given) |
| --- | ---: | ---: | ---: | ---: |
| measured height | women | 9 / 3 / 3 | 12 / 2 / 1 | 12 / 2 / 1 (6 of 6) |
| measured height | men | 1 / 7 / 6 | 5 / 3 / 6 | 5 / 3 / 5 (6 of 7) |
| typed (reported) height | women | 6 / 7 / 2 | 8 / 7 / 0 | 8 / 7 / 0 (6 of 6) |
| typed (reported) height | men | 1 / 4 / 9 | 1 / 6 / 7 | 2 / 6 / 5 (6 of 7) |

#### measured height, women (answered 106 of 108; refused {'multiple_bodies': 1, 'low_confidence': 1})

| Measure | Match | Target (cm) | Before: MAE [95% CI] | Before | After: MAE [95% CI] | After | Bias after | With typed weight | Height-and-weight guess | Stand-in body against tape | Photo reading against stand-in |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | direct | 1.5 | 1.10 [0.94, 1.28] | meets | 1.05 [0.90, 1.21] | meets | -0.41 | 1.05 [0.90, 1.21] (106 given) | 1.01 | 0.97 (-0.22) | 0.33 (-0.19) |
| `bust` | direct | 2.0 | 1.63 [1.38, 1.90] | meets | 1.46 [1.23, 1.70] | meets | +0.64 | 1.46 [1.23, 1.70] (106 given) | 3.22 | 1.06 (+0.66) | 0.94 (-0.02) |
| `waist` | proxy | 2.0 | 2.32 [1.99, 2.68] | unresolved | 1.70 [1.42, 1.99] | meets | -0.81 | 1.70 [1.42, 1.99] (106 given) | 3.53 | 1.09 (-0.37) | 1.04 (-0.44) |
| `hip` | direct | 2.0 | 1.45 [1.19, 1.73] | meets | 1.56 [1.28, 1.85] | meets | +0.79 | 1.56 [1.28, 1.85] (106 given) | 2.19 | 1.36 (+0.74) | 0.83 (+0.06) |
| `shoulder_to_bust_point` | proxy | 1.5 | 1.44 [1.21, 1.70] | unresolved | 1.35 [1.12, 1.57] | unresolved | -0.43 | 1.35 [1.12, 1.57] (106 given) | 1.78 | 1.04 (-0.01) | 0.63 (-0.41) |
| `shoulder_to_waist` | proxy | 1.5 | 1.77 [1.53, 2.01] | misses | 1.54 [1.33, 1.76] | unresolved | -0.40 | 1.54 [1.33, 1.76] (106 given) | 1.72 | 1.35 (-0.17) | 0.48 (-0.23) |
| `half_length` | proxy | 1.5 | 1.23 [1.06, 1.43] | meets | 1.19 [1.02, 1.39] | meets | -0.06 | 1.19 [1.02, 1.39] (106 given) | 1.94 | 1.06 (+0.13) | 0.61 (-0.19) |
| `waist_to_knee` | proxy | 1.5 | 1.15 [0.97, 1.33] | meets | 1.03 [0.87, 1.19] | meets | +0.41 | 1.03 [0.87, 1.19] (106 given) | 1.33 | 0.84 (+0.17) | 0.40 (+0.24) |
| `gown_length` | proxy | 1.5 | 2.36 [2.13, 2.59] | misses | 1.98 [1.73, 2.22] | misses | -1.96 | 1.98 [1.73, 2.22] (106 given) | 0.84 | 1.58 (-1.57) | 0.59 (-0.40) |
| `skirt_length` | proxy | 1.5 | 0.81 [0.66, 0.95] | meets | 0.78 [0.65, 0.92] | meets | -0.35 | 0.78 [0.65, 0.92] (106 given) | 1.38 | 0.71 (-0.32) | 0.22 (-0.03) |
| `trouser_length` | proxy | 1.5 | 0.88 [0.77, 1.01] | meets | 0.86 [0.73, 0.99] | meets | +0.51 | 0.86 [0.73, 0.99] (106 given) | 1.38 | 0.75 (+0.42) | 0.24 (+0.08) |
| `thigh` | direct | 2.0 | 2.06 [1.72, 2.42] | unresolved | 1.42 [1.20, 1.65] | meets | -0.06 | 1.42 [1.20, 1.64] (105 given) | 1.79 | 1.08 (-0.04) | 0.59 (-0.01) |
| `knee` | proxy | 2.0 | 1.64 [1.34, 1.99] | meets | 1.61 [1.31, 1.94] | meets | -1.12 | 1.61 [1.31, 1.94] (106 given) | 1.35 | 1.61 (-1.20) | 0.38 (+0.08) |
| `sleeve_length` | direct | 1.5 | 4.19 [3.87, 4.53] | misses | 1.17 [0.96, 1.40] | meets | -0.09 | 1.17 [0.96, 1.40] (106 given) | 1.43 | 1.13 (+0.08) | 0.29 (-0.18) |
| `sleeve_width` | proxy | 2.0 | 1.11 [0.95, 1.29] | meets | 1.05 [0.89, 1.23] | meets | +0.22 | 1.05 [0.89, 1.23] (106 given) | 1.10 | 1.14 (+0.58) | 0.49 (-0.36) |

#### measured height, men (answered 107 of 108; refused {'body_unreadable': 1})

| Measure | Match | Target (cm) | Before: MAE [95% CI] | Before | After: MAE [95% CI] | After | Bias after | With typed weight | Height-and-weight guess | Stand-in body against tape | Photo reading against stand-in |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | direct | 1.5 | 1.30 [1.11, 1.50] | unresolved | 1.31 [1.12, 1.51] | unresolved | +0.30 | 1.31 [1.12, 1.51] (107 given) | 1.09 | 1.10 (+0.10) | 0.41 (+0.20) |
| `chest` | direct | 2.0 | 1.98 [1.62, 2.41] | unresolved | 2.60 [2.16, 3.07] | misses | -2.30 | 2.60 [2.16, 3.07] (107 given) | 2.58 | 2.40 (-2.22) | 0.92 (-0.08) |
| `waist` | proxy | 2.0 | 2.07 [1.74, 2.42] | unresolved | 1.48 [1.24, 1.73] | meets | +0.02 | 1.48 [1.24, 1.73] (107 given) | 3.42 | 1.23 (-0.29) | 1.06 (+0.32) |
| `top_length` | proxy | 1.5 | 2.89 [2.50, 3.28] | misses | 1.90 [1.60, 2.20] | misses | +1.79 | 1.90 [1.60, 2.20] (107 given) | 1.55 | 1.40 (+1.27) | 0.73 (+0.53) |
| `thigh` | direct | 2.0 | 2.25 [1.91, 2.65] | unresolved | 1.57 [1.35, 1.79] | meets | -0.20 | 1.57 [1.35, 1.79] (106 given) | 1.74 | 1.49 (-0.01) | 0.40 (-0.19) |
| `hip` | direct | 2.0 | 2.65 [2.30, 3.02] | misses | 2.40 [2.10, 2.73] | misses | +2.21 | withheld | 2.13 | 2.14 (+1.98) | 0.72 (+0.23) |
| `knee` | proxy | 2.0 | 1.63 [1.36, 1.89] | meets | 1.71 [1.46, 1.99] | meets | -1.36 | 1.71 [1.46, 1.99] (107 given) | 1.15 | 1.75 (-1.50) | 0.35 (+0.14) |
| `shin` | proxy | 1.5 | 1.88 [1.62, 2.15] | misses | 1.97 [1.69, 2.27] | misses | +1.75 | 1.97 [1.69, 2.27] (107 given) | 1.28 | 1.66 (+1.44) | 0.47 (+0.31) |
| `waist_to_knee` | proxy | 1.5 | 1.46 [1.22, 1.71] | unresolved | 1.42 [1.19, 1.65] | unresolved | -0.79 | 1.42 [1.19, 1.65] (107 given) | 1.48 | 1.22 (-0.46) | 0.46 (-0.33) |
| `trouser_length` | proxy | 1.5 | 1.53 [1.27, 1.79] | unresolved | 1.53 [1.30, 1.79] | unresolved | +0.93 | 1.53 [1.30, 1.79] (107 given) | 1.79 | 1.45 (+0.93) | 0.26 (-0.00) |
| `trouser_inseam` | proxy | 1.5 | 1.89 [1.63, 2.16] | misses | 1.77 [1.52, 2.04] | misses | +1.35 | 1.77 [1.52, 2.04] (107 given) | 1.83 | 1.68 (+1.38) | 0.30 (-0.03) |
| `biceps` | proxy | 2.0 | 1.88 [1.62, 2.16] | unresolved | 1.67 [1.42, 1.95] | meets | +0.79 | 1.67 [1.42, 1.95] (107 given) | 1.36 | 1.59 (+0.79) | 0.53 (+0.00) |
| `sleeve_length` | direct | 1.5 | 3.07 [2.71, 3.42] | misses | 2.10 [1.80, 2.43] | misses | +1.61 | 2.10 [1.80, 2.43] (107 given) | 1.47 | 2.01 (+1.52) | 0.34 (+0.08) |
| `neck` | proxy | 2.0 | 2.61 [2.31, 2.92] | misses | 1.71 [1.44, 1.99] | meets | +1.58 | 1.71 [1.44, 1.99] (107 given) | 1.14 | 1.45 (+1.26) | 0.52 (+0.33) |

#### typed (reported) height, women (answered 106 of 108; refused {'multiple_bodies': 1, 'low_confidence': 1})

| Measure | Match | Target (cm) | Before: MAE [95% CI] | Before | After: MAE [95% CI] | After | Bias after | With typed weight | Height-and-weight guess | Stand-in body against tape | Photo reading against stand-in |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | direct | 1.5 | 1.05 [0.88, 1.21] | meets | 1.03 [0.87, 1.19] | meets | -0.25 | 1.03 [0.87, 1.19] (106 given) | 1.06 | 0.97 (-0.22) | 0.37 (-0.03) |
| `bust` | direct | 2.0 | 1.94 [1.62, 2.27] | unresolved | 1.85 [1.55, 2.14] | unresolved | +1.13 | 1.85 [1.56, 2.17] (105 given) | 3.50 | 1.06 (+0.66) | 1.22 (+0.48) |
| `waist` | proxy | 2.0 | 2.12 [1.79, 2.44] | unresolved | 1.69 [1.44, 1.99] | meets | -0.34 | 1.69 [1.44, 1.99] (106 given) | 4.00 | 1.09 (-0.37) | 1.18 (+0.03) |
| `hip` | direct | 2.0 | 1.63 [1.32, 1.91] | meets | 1.83 [1.50, 2.19] | unresolved | +1.34 | 1.83 [1.48, 2.18] (104 given) | 2.52 | 1.36 (+0.74) | 1.21 (+0.60) |
| `shoulder_to_bust_point` | proxy | 1.5 | 1.43 [1.20, 1.68] | unresolved | 1.31 [1.08, 1.55] | unresolved | -0.28 | 1.31 [1.08, 1.55] (106 given) | 1.81 | 1.04 (-0.01) | 0.58 (-0.26) |
| `shoulder_to_waist` | proxy | 1.5 | 1.73 [1.49, 1.98] | unresolved | 1.51 [1.30, 1.74] | unresolved | -0.14 | 1.51 [1.30, 1.74] (106 given) | 1.77 | 1.35 (-0.17) | 0.57 (+0.03) |
| `half_length` | proxy | 1.5 | 1.27 [1.09, 1.46] | meets | 1.33 [1.16, 1.52] | unresolved | +0.28 | 1.33 [1.16, 1.52] (106 given) | 1.95 | 1.06 (+0.13) | 0.78 (+0.15) |
| `waist_to_knee` | proxy | 1.5 | 1.32 [1.13, 1.53] | unresolved | 1.22 [1.04, 1.42] | meets | +0.78 | 1.22 [1.04, 1.42] (106 given) | 1.48 | 0.84 (+0.17) | 0.74 (+0.61) |
| `gown_length` | proxy | 1.5 | 1.84 [1.58, 2.11] | misses | 1.61 [1.36, 1.86] | unresolved | -1.16 | 1.61 [1.36, 1.86] (106 given) | 1.64 | 1.58 (-1.57) | 1.14 (+0.40) |
| `skirt_length` | proxy | 1.5 | 1.03 [0.90, 1.19] | meets | 1.08 [0.94, 1.23] | meets | +0.21 | 1.08 [0.94, 1.23] (106 given) | 1.86 | 0.71 (-0.32) | 0.84 (+0.53) |
| `trouser_length` | proxy | 1.5 | 1.35 [1.15, 1.56] | unresolved | 1.36 [1.16, 1.56] | unresolved | +1.07 | 1.36 [1.16, 1.56] (106 given) | 1.86 | 0.75 (+0.42) | 0.91 (+0.65) |
| `thigh` | direct | 2.0 | 1.90 [1.58, 2.25] | unresolved | 1.53 [1.29, 1.78] | meets | +0.26 | 1.53 [1.29, 1.79] (105 given) | 1.93 | 1.08 (-0.04) | 0.75 (+0.30) |
| `knee` | proxy | 2.0 | 1.63 [1.35, 1.95] | meets | 1.62 [1.32, 1.96] | meets | -0.97 | 1.62 [1.32, 1.96] (106 given) | 1.50 | 1.61 (-1.20) | 0.47 (+0.23) |
| `sleeve_length` | direct | 1.5 | 3.88 [3.56, 4.19] | misses | 1.28 [1.07, 1.49] | meets | +0.23 | 1.28 [1.07, 1.49] (106 given) | 1.51 | 1.13 (+0.08) | 0.46 (+0.15) |
| `sleeve_width` | proxy | 2.0 | 1.11 [0.93, 1.30] | meets | 1.12 [0.95, 1.31] | meets | +0.40 | 1.12 [0.95, 1.31] (106 given) | 1.22 | 1.14 (+0.58) | 0.50 (-0.18) |

#### typed (reported) height, men (answered 106 of 108; refused {'body_unreadable': 2})

| Measure | Match | Target (cm) | Before: MAE [95% CI] | Before | After: MAE [95% CI] | After | Bias after | With typed weight | Height-and-weight guess | Stand-in body against tape | Photo reading against stand-in |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | direct | 1.5 | 1.43 [1.22, 1.66] | unresolved | 1.39 [1.18, 1.62] | unresolved | +0.62 | 1.39 [1.18, 1.62] (106 given) | 1.06 | 1.10 (+0.10) | 0.73 (+0.52) |
| `chest` | direct | 2.0 | 2.59 [2.14, 3.08] | misses | 2.47 [2.03, 2.95] | misses | -1.47 | 2.41 [1.98, 2.89] (105 given) | 3.13 | 2.40 (-2.21) | 1.47 (+0.75) |
| `waist` | proxy | 2.0 | 2.81 [2.36, 3.30] | misses | 2.15 [1.72, 2.64] | unresolved | +0.92 | 2.15 [1.72, 2.64] (106 given) | 3.78 | 1.23 (-0.30) | 1.94 (+1.22) |
| `top_length` | proxy | 1.5 | 3.52 [3.07, 4.03] | misses | 2.61 [2.24, 3.04] | misses | +2.48 | 2.61 [2.24, 3.04] (106 given) | 1.69 | 1.38 (+1.24) | 1.60 (+1.24) |
| `thigh` | direct | 2.0 | 2.06 [1.73, 2.45] | unresolved | 1.71 [1.45, 2.00] | unresolved | +0.40 | 1.65 [1.42, 1.91] (105 given) | 2.17 | 1.48 (+0.00) | 0.82 (+0.40) |
| `hip` | direct | 2.0 | 3.48 [3.00, 4.00] | misses | 3.38 [2.88, 3.98] | misses | +3.24 | withheld | 2.45 | 2.14 (+1.98) | 1.75 (+1.27) |
| `knee` | proxy | 2.0 | 1.57 [1.33, 1.83] | meets | 1.60 [1.35, 1.84] | meets | -1.04 | 1.60 [1.35, 1.84] (106 given) | 1.26 | 1.74 (-1.49) | 0.62 (+0.45) |
| `shin` | proxy | 1.5 | 2.24 [1.92, 2.56] | misses | 2.29 [1.95, 2.64] | misses | +2.18 | 2.29 [1.95, 2.64] (106 given) | 1.39 | 1.66 (+1.43) | 0.90 (+0.75) |
| `waist_to_knee` | proxy | 1.5 | 1.63 [1.38, 1.90] | unresolved | 1.61 [1.36, 1.86] | unresolved | +0.03 | 1.61 [1.36, 1.86] (106 given) | 1.63 | 1.22 (-0.46) | 1.08 (+0.49) |
| `trouser_length` | proxy | 1.5 | 2.44 [2.01, 2.94] | misses | 2.47 [2.01, 2.98] | misses | +2.17 | 2.47 [2.01, 2.98] (106 given) | 2.14 | 1.44 (+0.92) | 1.76 (+1.24) |
| `trouser_inseam` | proxy | 1.5 | 2.73 [2.34, 3.19] | misses | 2.63 [2.22, 3.11] | misses | +2.38 | 2.63 [2.22, 3.11] (106 given) | 2.07 | 1.68 (+1.38) | 1.42 (+1.00) |
| `biceps` | proxy | 2.0 | 2.12 [1.84, 2.40] | unresolved | 1.85 [1.55, 2.15] | unresolved | +1.11 | 1.85 [1.55, 2.15] (106 given) | 1.45 | 1.59 (+0.79) | 0.74 (+0.32) |
| `sleeve_length` | direct | 1.5 | 2.72 [2.38, 3.08] | misses | 2.68 [2.30, 3.15] | misses | +2.34 | 2.68 [2.30, 3.15] (106 given) | 1.57 | 2.01 (+1.52) | 1.18 (+0.82) |
| `neck` | proxy | 2.0 | 2.96 [2.64, 3.29] | misses | 2.10 [1.81, 2.40] | unresolved | +1.99 | 2.10 [1.81, 2.40] (106 given) | 1.19 | 1.45 (+1.27) | 0.93 (+0.72) |

### What each fix bought

Each column adds one change to the column before it; all on the same scored half and the same tape.

#### measured height, women: MAE (cm) and verdict (m meets, u unresolved, x misses)

| Measure | Target (cm) | Before | fix 1: arms down | fix 2: wider training | fix 3: ANSUR's thigh and sleeve | routes chosen on the tune half | final, full pipeline | final, typed weight |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | 1.5 | 1.10 m | 1.12 m | 1.06 m | 1.06 m | 1.06 m | 1.05 m | 1.05 m |
| `bust` | 2.0 | 1.63 m | 1.82 u | 1.50 m | 1.47 m | 1.47 m | 1.46 m | 1.46 m |
| `waist` | 2.0 | 2.32 u | 2.49 x | 1.63 m | 1.70 m | 1.70 m | 1.70 m | 1.70 m |
| `hip` | 2.0 | 1.45 m | 1.39 m | 1.55 m | 1.56 m | 1.56 m | 1.56 m | 1.56 m |
| `shoulder_to_bust_point` | 1.5 | 1.44 u | 1.51 u | 1.36 u | 1.35 u | 1.35 u | 1.35 u | 1.35 u |
| `shoulder_to_waist` | 1.5 | 1.77 x | 1.79 x | 1.55 u | 1.54 u | 1.54 u | 1.54 u | 1.54 u |
| `half_length` | 1.5 | 1.23 m | 1.23 m | 1.22 m | 1.19 m | 1.19 m | 1.19 m | 1.19 m |
| `waist_to_knee` | 1.5 | 1.15 m | 1.16 m | 1.03 m | 1.03 m | 1.03 m | 1.03 m | 1.03 m |
| `gown_length` | 1.5 | 2.36 x | 2.53 x | 1.98 x | 1.98 x | 1.98 x | 1.98 x | 1.98 x |
| `skirt_length` | 1.5 | 0.81 m | 0.79 m | 0.76 m | 0.77 m | 0.77 m | 0.78 m | 0.78 m |
| `trouser_length` | 1.5 | 0.88 m | 0.89 m | 0.85 m | 0.86 m | 0.86 m | 0.86 m | 0.86 m |
| `thigh` | 2.0 | 2.06 u | 2.11 u | 2.04 u | 1.42 m | 1.42 m | 1.42 m | 1.42 m |
| `knee` | 2.0 | 1.64 m | 1.73 u | 1.64 m | 1.61 m | 1.61 m | 1.61 m | 1.61 m |
| `sleeve_length` | 1.5 | 4.19 x | 1.67 u | 1.57 u | 1.17 m | 1.17 m | 1.17 m | 1.17 m |
| `sleeve_width` | 2.0 | 1.11 m | 1.08 m | 1.07 m | 1.05 m | 1.05 m | 1.05 m | 1.05 m |
| **counts** |  | 9 / 3 / 3 | 7 / 5 / 3 | 10 / 4 / 1 | 12 / 2 / 1 | 12 / 2 / 1 | 12 / 2 / 1 | 12 / 2 / 1 |

#### measured height, men: MAE (cm) and verdict (m meets, u unresolved, x misses)

| Measure | Target (cm) | Before | fix 1: arms down | fix 2: wider training | fix 3: ANSUR's thigh and sleeve | routes chosen on the tune half | final, full pipeline | final, typed weight |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | 1.5 | 1.30 u | 1.35 u | 1.30 m | 1.31 u | 1.31 u | 1.31 u | 1.31 u |
| `chest` | 2.0 | 1.98 u | 2.62 x | 2.64 x | 2.67 x | 2.60 x | 2.60 x | 2.60 x |
| `waist` | 2.0 | 2.07 u | 1.94 u | 1.45 m | 1.48 m | 1.48 m | 1.48 m | 1.48 m |
| `top_length` | 1.5 | 2.89 x | 2.35 x | 1.91 x | 1.90 x | 1.90 x | 1.90 x | 1.90 x |
| `thigh` | 2.0 | 2.25 u | 2.31 u | 2.10 u | 1.57 m | 1.57 m | 1.57 m | 1.57 m |
| `hip` | 2.0 | 2.65 x | 2.57 x | 2.50 x | 2.54 x | 2.40 x | 2.40 x | withheld |
| `knee` | 2.0 | 1.63 m | 1.75 u | 1.68 m | 1.71 m | 1.71 m | 1.71 m | 1.71 m |
| `shin` | 1.5 | 1.88 x | 2.03 x | 1.93 x | 1.97 x | 1.97 x | 1.97 x | 1.97 x |
| `waist_to_knee` | 1.5 | 1.46 u | 1.43 u | 1.43 u | 1.42 u | 1.42 u | 1.42 u | 1.42 u |
| `trouser_length` | 1.5 | 1.53 u | 1.54 u | 1.51 u | 1.53 u | 1.53 u | 1.53 u | 1.53 u |
| `trouser_inseam` | 1.5 | 1.89 x | 1.91 x | 1.75 x | 1.77 x | 1.77 x | 1.77 x | 1.77 x |
| `biceps` | 2.0 | 1.88 u | 1.78 u | 1.71 m | 1.67 m | 1.67 m | 1.67 m | 1.67 m |
| `sleeve_length` | 1.5 | 3.07 x | 1.54 u | 1.56 u | 2.10 x | 2.10 x | 2.10 x | 2.10 x |
| `neck` | 2.0 | 2.61 x | 2.72 x | 1.80 u | 1.71 u | 1.71 u | 1.71 m | 1.71 m |
| **counts** |  | 1 / 7 / 6 | 0 / 8 / 6 | 4 / 5 / 5 | 4 / 4 / 6 | 4 / 4 / 6 | 5 / 3 / 6 | 5 / 3 / 5 |

#### typed (reported) height, women: MAE (cm) and verdict (m meets, u unresolved, x misses)

| Measure | Target (cm) | Before | fix 1: arms down | fix 2: wider training | fix 3: ANSUR's thigh and sleeve | routes chosen on the tune half | final, full pipeline | final, typed weight |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | 1.5 | 1.05 m | 1.07 m | 1.03 m | 1.03 m | 1.03 m | 1.03 m | 1.03 m |
| `bust` | 2.0 | 1.94 u | 2.03 u | 1.87 u | 1.85 u | 1.85 u | 1.85 u | 1.85 u |
| `waist` | 2.0 | 2.12 u | 2.36 x | 1.63 m | 1.69 m | 1.69 m | 1.69 m | 1.69 m |
| `hip` | 2.0 | 1.63 m | 1.62 m | 1.76 u | 1.79 u | 1.83 u | 1.83 u | 1.83 u |
| `shoulder_to_bust_point` | 1.5 | 1.43 u | 1.47 u | 1.31 u | 1.31 u | 1.31 u | 1.31 u | 1.31 u |
| `shoulder_to_waist` | 1.5 | 1.73 u | 1.74 u | 1.49 u | 1.51 u | 1.51 u | 1.51 u | 1.51 u |
| `half_length` | 1.5 | 1.27 m | 1.32 u | 1.35 u | 1.33 u | 1.33 u | 1.33 u | 1.33 u |
| `waist_to_knee` | 1.5 | 1.32 u | 1.34 u | 1.19 m | 1.21 m | 1.21 m | 1.22 m | 1.22 m |
| `gown_length` | 1.5 | 1.84 x | 1.98 x | 1.60 u | 1.60 u | 1.60 u | 1.61 u | 1.61 u |
| `skirt_length` | 1.5 | 1.03 m | 1.04 m | 1.06 m | 1.07 m | 1.07 m | 1.08 m | 1.08 m |
| `trouser_length` | 1.5 | 1.35 u | 1.37 u | 1.34 u | 1.36 u | 1.36 u | 1.36 u | 1.36 u |
| `thigh` | 2.0 | 1.90 u | 1.95 u | 1.91 u | 1.53 m | 1.53 m | 1.53 m | 1.53 m |
| `knee` | 2.0 | 1.63 m | 1.70 u | 1.62 m | 1.61 m | 1.61 m | 1.62 m | 1.62 m |
| `sleeve_length` | 1.5 | 3.88 x | 1.52 u | 1.49 u | 1.27 m | 1.27 m | 1.28 m | 1.28 m |
| `sleeve_width` | 2.0 | 1.11 m | 1.09 m | 1.11 m | 1.11 m | 1.11 m | 1.12 m | 1.12 m |
| **counts** |  | 6 / 7 / 2 | 4 / 9 / 2 | 6 / 9 / 0 | 8 / 7 / 0 | 8 / 7 / 0 | 8 / 7 / 0 | 8 / 7 / 0 |

#### typed (reported) height, men: MAE (cm) and verdict (m meets, u unresolved, x misses)

| Measure | Target (cm) | Before | fix 1: arms down | fix 2: wider training | fix 3: ANSUR's thigh and sleeve | routes chosen on the tune half | final, full pipeline | final, typed weight |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | 1.5 | 1.43 u | 1.47 u | 1.38 u | 1.40 u | 1.40 u | 1.39 u | 1.39 u |
| `chest` | 2.0 | 2.59 x | 2.63 x | 2.57 x | 2.61 x | 2.47 x | 2.47 x | 2.41 u |
| `waist` | 2.0 | 2.81 x | 2.53 x | 2.05 u | 2.15 u | 2.15 u | 2.15 u | 2.15 u |
| `top_length` | 1.5 | 3.52 x | 3.09 x | 2.65 x | 2.61 x | 2.61 x | 2.61 x | 2.61 x |
| `thigh` | 2.0 | 2.06 u | 2.11 u | 1.97 u | 1.72 m | 1.72 m | 1.71 u | 1.65 m |
| `hip` | 2.0 | 3.48 x | 3.38 x | 3.37 x | 3.41 x | 3.38 x | 3.38 x | withheld |
| `knee` | 2.0 | 1.57 m | 1.66 m | 1.58 m | 1.61 m | 1.61 m | 1.60 m | 1.60 m |
| `shin` | 1.5 | 2.24 x | 2.37 x | 2.25 x | 2.29 x | 2.29 x | 2.29 x | 2.29 x |
| `waist_to_knee` | 1.5 | 1.63 u | 1.59 u | 1.61 u | 1.60 u | 1.60 u | 1.61 u | 1.61 u |
| `trouser_length` | 1.5 | 2.44 x | 2.48 x | 2.44 x | 2.47 x | 2.47 x | 2.47 x | 2.47 x |
| `trouser_inseam` | 1.5 | 2.73 x | 2.79 x | 2.61 x | 2.63 x | 2.63 x | 2.63 x | 2.63 x |
| `biceps` | 2.0 | 2.12 u | 1.99 u | 1.89 u | 1.85 u | 1.85 u | 1.85 u | 1.85 u |
| `sleeve_length` | 1.5 | 2.72 x | 1.74 u | 1.75 u | 2.68 x | 2.68 x | 2.68 x | 2.68 x |
| `neck` | 2.0 | 2.96 x | 3.07 x | 2.18 u | 2.10 u | 2.10 u | 2.10 u | 2.10 u |
| **counts** |  | 1 / 4 / 9 | 1 / 5 / 8 | 1 / 7 / 6 | 2 / 5 / 7 | 2 / 5 / 7 | 1 / 6 / 7 | 2 / 6 / 5 |

### Decided on the tune half

Routes (weighted MAE against the tape on the tune half, both heights and sexes pooled; synthetic: the model's own held-out captures):

| Measure | Trained route | Kept route | Tune: direct | Tune: mesh | Tune: mean | Synthetic: direct | Synthetic: mesh | Synthetic: mean |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `bust` | mean | mean | 1.85 | 1.85 | 1.77 | 1.22 | 1.34 | 1.17 |
| `chest` | mean | direct | 2.11 | 2.49 | 2.25 | 1.15 | 1.35 | 1.14 |
| `hip` | direct | mean | 2.15 | 2.00 | 2.06 | 1.13 | 1.29 | 1.14 |
| `shoulder` | mesh | mesh | 1.14 | 1.15 | 1.15 | 0.41 | 0.37 | 0.38 |
| `sleeve_length` | mean | mean | 1.57 | 1.58 | 1.57 | 0.56 | 0.48 | 0.48 |
| `thigh` | direct | direct | 1.48 | 1.53 | 1.49 | 0.72 | 0.87 | 0.75 |

Typed weight's gate (reported height and weight; direct-definition girths only):

| Sex | Girth | Tune: photos | Tune: guess | With a typed weight |
| --- | ---: | ---: | ---: | ---: |
| women | `bust` | 1.93 | 4.02 | released |
| women | `hip` | 1.87 | 2.49 | released |
| women | `thigh` | 1.34 | 1.83 | released |
| men | `chest` | 2.02 | 2.68 | released |
| men | `thigh` | 1.63 | 2.22 | released |
| men | `hip` | 2.82 | 2.47 | withheld |

Typed-height correction (mean MAE over measures; kept: False):

| Where | Typed height | Less the mean over-report | Change | Decides |
| --- | ---: | ---: | ---: | ---: |
| tune half, women | 1.468 | 1.456 | -0.012 | yes |
| tune half, men | 1.990 | 1.766 | -0.224 | yes |
| v2-heldout, women | 0.640 | 0.701 | +0.061 | no |
| v2-heldout, men | 0.547 | 0.902 | +0.356 | no |
| arms_low, women | 0.840 | 0.844 | +0.003 | no |
| arms_low, men | 0.839 | 1.281 | +0.442 | no |
| arms_high, women | 0.778 | 0.895 | +0.118 | no |
| arms_high, men | 0.546 | 0.764 | +0.219 | no |
| arms_t, women | nan | nan | +nan | no |
| arms_t, men | nan | nan | +nan | no |

### The stand-ins' own biases taken off (measured, not shipped)

| Height | Sex | After | Offsets learnt on the tune half, taken off |
| --- | ---: | ---: | ---: |
| measured height | women | 12 / 2 / 1 | 13 / 2 / 0 |
| measured height | men | 5 / 3 / 6 | 7 / 7 / 0 |
| typed (reported) height | women | 8 / 7 / 0 | 12 / 3 / 0 |
| typed (reported) height | men | 1 / 6 / 7 | 4 / 10 / 0 |

#### measured height, women

| Measure | Offset (tune half) | After | Offset taken off |
| --- | ---: | ---: | ---: |
| `shoulder` | -0.16 | 1.05 [0.90, 1.21] meets | 1.01 [0.87, 1.17] meets |
| `bust` | +0.60 | 1.46 [1.23, 1.70] meets | 1.37 [1.15, 1.59] meets |
| `waist` | -0.43 | 1.70 [1.42, 1.99] meets | 1.59 [1.32, 1.87] meets |
| `hip` | +0.44 | 1.56 [1.28, 1.85] meets | 1.42 [1.15, 1.70] meets |
| `shoulder_to_bust_point` | -0.30 | 1.35 [1.12, 1.57] unresolved | 1.29 [1.05, 1.51] unresolved |
| `shoulder_to_waist` | -0.57 | 1.54 [1.33, 1.76] unresolved | 1.48 [1.26, 1.71] unresolved |
| `half_length` | -0.26 | 1.19 [1.02, 1.39] meets | 1.20 [1.03, 1.40] meets |
| `waist_to_knee` | +0.45 | 1.03 [0.87, 1.19] meets | 0.93 [0.78, 1.10] meets |
| `gown_length` | -2.06 | 1.98 [1.73, 2.22] misses | 0.96 [0.82, 1.12] meets |
| `skirt_length` | -0.24 | 0.78 [0.65, 0.92] meets | 0.73 [0.60, 0.87] meets |
| `trouser_length` | +0.65 | 0.86 [0.73, 0.99] meets | 0.70 [0.58, 0.83] meets |
| `thigh` | -0.59 | 1.42 [1.20, 1.65] meets | 1.48 [1.25, 1.72] meets |
| `knee` | -1.64 | 1.61 [1.31, 1.94] meets | 1.56 [1.33, 1.83] meets |
| `sleeve_length` | -0.21 | 1.17 [0.96, 1.40] meets | 1.17 [0.95, 1.39] meets |
| `sleeve_width` | +0.36 | 1.05 [0.89, 1.23] meets | 1.05 [0.89, 1.22] meets |

#### measured height, men

| Measure | Offset (tune half) | After | Offset taken off |
| --- | ---: | ---: | ---: |
| `shoulder` | +0.17 | 1.31 [1.12, 1.51] unresolved | 1.28 [1.09, 1.48] meets |
| `chest` | -1.97 | 2.60 [2.16, 3.07] misses | 1.92 [1.61, 2.28] unresolved |
| `waist` | +0.24 | 1.48 [1.24, 1.73] meets | 1.46 [1.22, 1.72] meets |
| `top_length` | +1.43 | 1.90 [1.60, 2.20] misses | 1.32 [1.12, 1.54] unresolved |
| `thigh` | -0.15 | 1.57 [1.35, 1.79] meets | 1.56 [1.35, 1.79] meets |
| `hip` | +1.74 | 2.40 [2.10, 2.73] misses | 1.45 [1.23, 1.70] meets |
| `knee` | -1.45 | 1.71 [1.46, 1.99] meets | 1.28 [1.08, 1.52] meets |
| `shin` | +1.58 | 1.97 [1.69, 2.27] misses | 1.36 [1.17, 1.54] unresolved |
| `waist_to_knee` | -0.77 | 1.42 [1.19, 1.65] unresolved | 1.36 [1.18, 1.53] unresolved |
| `trouser_length` | +0.76 | 1.53 [1.30, 1.79] unresolved | 1.39 [1.21, 1.60] unresolved |
| `trouser_inseam` | +1.48 | 1.77 [1.52, 2.04] misses | 1.31 [1.10, 1.54] unresolved |
| `biceps` | +0.91 | 1.67 [1.42, 1.95] meets | 1.44 [1.17, 1.72] meets |
| `sleeve_length` | +1.22 | 2.10 [1.80, 2.43] misses | 1.65 [1.39, 1.93] unresolved |
| `neck` | +1.32 | 1.71 [1.44, 1.99] meets | 1.10 [0.91, 1.30] meets |

#### typed (reported) height, women

| Measure | Offset (tune half) | After | Offset taken off |
| --- | ---: | ---: | ---: |
| `shoulder` | +0.05 | 1.03 [0.87, 1.19] meets | 1.04 [0.88, 1.20] meets |
| `bust` | +1.19 | 1.85 [1.55, 2.14] unresolved | 1.66 [1.41, 1.92] meets |
| `waist` | +0.17 | 1.69 [1.44, 1.99] meets | 1.73 [1.48, 2.03] unresolved |
| `hip` | +1.12 | 1.83 [1.50, 2.19] unresolved | 1.49 [1.20, 1.81] meets |
| `shoulder_to_bust_point` | -0.07 | 1.31 [1.08, 1.55] unresolved | 1.29 [1.06, 1.52] unresolved |
| `shoulder_to_waist` | -0.24 | 1.51 [1.30, 1.74] unresolved | 1.50 [1.29, 1.72] unresolved |
| `half_length` | +0.17 | 1.33 [1.16, 1.52] unresolved | 1.31 [1.14, 1.50] meets |
| `waist_to_knee` | +0.91 | 1.22 [1.04, 1.42] meets | 0.99 [0.82, 1.18] meets |
| `gown_length` | -1.05 | 1.61 [1.36, 1.86] unresolved | 1.30 [1.09, 1.50] meets |
| `skirt_length` | +0.45 | 1.08 [0.94, 1.23] meets | 1.06 [0.91, 1.23] meets |
| `trouser_length` | +1.36 | 1.36 [1.16, 1.56] unresolved | 1.07 [0.92, 1.24] meets |
| `thigh` | -0.19 | 1.53 [1.29, 1.78] meets | 1.55 [1.30, 1.81] meets |
| `knee` | -1.44 | 1.62 [1.32, 1.96] meets | 1.57 [1.33, 1.86] meets |
| `sleeve_length` | +0.21 | 1.28 [1.07, 1.49] meets | 1.28 [1.09, 1.49] meets |
| `sleeve_width` | +0.62 | 1.12 [0.95, 1.31] meets | 1.08 [0.91, 1.27] meets |

#### typed (reported) height, men

| Measure | Offset (tune half) | After | Offset taken off |
| --- | ---: | ---: | ---: |
| `shoulder` | +0.45 | 1.39 [1.18, 1.62] unresolved | 1.30 [1.10, 1.51] unresolved |
| `chest` | -1.26 | 2.47 [2.03, 2.95] misses | 2.28 [1.92, 2.68] unresolved |
| `waist` | +1.04 | 2.15 [1.72, 2.64] unresolved | 1.97 [1.56, 2.46] unresolved |
| `top_length` | +1.95 | 2.61 [2.24, 3.04] misses | 1.60 [1.32, 1.92] unresolved |
| `thigh` | +0.34 | 1.71 [1.45, 2.00] unresolved | 1.69 [1.43, 1.97] meets |
| `hip` | +2.65 | 3.38 [2.88, 3.98] misses | 1.90 [1.55, 2.37] unresolved |
| `knee` | -1.20 | 1.60 [1.35, 1.84] meets | 1.35 [1.14, 1.59] meets |
| `shin` | +1.96 | 2.29 [1.95, 2.64] misses | 1.39 [1.18, 1.63] unresolved |
| `waist_to_knee` | -0.07 | 1.61 [1.36, 1.86] unresolved | 1.61 [1.36, 1.87] unresolved |
| `trouser_length` | +1.83 | 2.47 [2.01, 2.98] misses | 1.73 [1.37, 2.17] unresolved |
| `trouser_inseam` | +2.36 | 2.63 [2.22, 3.11] misses | 1.59 [1.28, 2.01] unresolved |
| `biceps` | +1.20 | 1.85 [1.55, 2.15] unresolved | 1.51 [1.23, 1.82] meets |
| `sleeve_length` | +1.85 | 2.68 [2.30, 3.15] misses | 1.67 [1.33, 2.08] unresolved |
| `neck` | +1.68 | 2.10 [1.81, 2.40] unresolved | 1.21 [1.00, 1.44] meets |

The same offsets on the synthetic held-out sets:

| Set | Height/sex | Mean MAE | Mean MAE, offsets off | Within target | Within target, offsets off | Measures worse |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| v2-heldout | exact/women | 0.48 | 0.75 | 18 of 18 | 17 of 18 | 10 |
| v2-heldout | exact/men | 0.43 | 1.19 | 14 of 14 | 11 of 14 | 12 |
| v2-heldout | typed/women | 0.65 | 0.86 | 18 of 18 | 18 of 18 | 7 |
| v2-heldout | typed/men | 0.56 | 1.54 | 14 of 14 | 8 of 14 | 13 |
| arms_low | exact/women | 0.72 | 0.99 | 16 of 18 | 15 of 18 | 5 |
| arms_low | exact/men | 0.74 | 1.42 | 13 of 14 | 9 of 14 | 12 |
| arms_low | typed/women | 0.84 | 1.03 | 16 of 18 | 15 of 18 | 4 |
| arms_low | typed/men | 0.85 | 1.80 | 13 of 14 | 7 of 14 | 10 |
| arms_high | exact/women | 0.70 | 0.93 | 18 of 18 | 17 of 18 | 4 |
| arms_high | exact/men | 0.49 | 1.25 | 14 of 14 | 11 of 14 | 10 |
| arms_high | typed/women | 0.78 | 1.00 | 18 of 18 | 17 of 18 | 4 |
| arms_high | typed/men | 0.55 | 1.46 | 14 of 14 | 8 of 14 | 10 |

### Synthetic held-out sets

#### v2-heldout, measured height, women: answered 32 of 32; MAE within target on 18 of 18 (before 18 of 18); same truth: 0 better, 9 no clear change, 0 worse; 9 redefined

| Measure | Target (cm) | Before, its own truth | Before, today's truth | After, today's truth | After | Change, same truth [95% CI] | Change |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | 1.5 | 0.18 [0.12, 0.24] | 0.18 [0.12, 0.23] | 0.16 [0.12, 0.21] | meets | -0.01 [-0.05, +0.02] | no clear change |
| `bust` | 2.0 | 0.90 [0.69, 1.10] | 1.20 [0.91, 1.49] | 0.69 [0.52, 0.86] | meets |  | definition changed |
| `under_bust` | 2.0 | 1.00 [0.66, 1.40] | 0.98 [0.65, 1.38] | 1.08 [0.64, 1.78] | meets | +0.10 [-0.22, +0.55] | no clear change |
| `bust_span` | 1.5 | 0.59 [0.45, 0.75] | 0.59 [0.45, 0.75] | 0.55 [0.38, 0.77] | meets | -0.03 [-0.14, +0.09] | no clear change |
| `waist` | 2.0 | 0.82 [0.61, 1.03] | 0.82 [0.61, 1.04] | 0.73 [0.50, 1.02] | meets | -0.08 [-0.40, +0.25] | no clear change |
| `hip` | 2.0 | 0.83 [0.58, 1.10] | 0.84 [0.59, 1.10] | 0.76 [0.53, 1.04] | meets | -0.07 [-0.36, +0.24] | no clear change |
| `shoulder_to_bust_point` | 1.5 | 0.42 [0.30, 0.53] | 0.66 [0.47, 0.86] | 0.33 [0.21, 0.49] | meets |  | definition changed |
| `shoulder_to_under_bust` | 1.5 | 0.72 [0.45, 1.02] | 0.94 [0.64, 1.29] | 0.73 [0.40, 1.18] | meets |  | definition changed |
| `shoulder_to_waist` | 1.5 | 0.42 [0.28, 0.58] | 0.79 [0.53, 1.07] | 0.46 [0.34, 0.60] | meets |  | definition changed |
| `half_length` | 1.5 | 0.55 [0.40, 0.72] | 0.78 [0.51, 1.07] | 0.36 [0.23, 0.51] | meets |  | definition changed |
| `waist_to_knee` | 1.5 | 0.32 [0.22, 0.42] | 0.32 [0.22, 0.42] | 0.28 [0.20, 0.37] | meets | -0.04 [-0.10, +0.03] | no clear change |
| `gown_length` | 1.5 | 0.44 [0.34, 0.54] | 0.69 [0.48, 0.91] | 0.39 [0.28, 0.53] | meets |  | definition changed |
| `skirt_length` | 1.5 | 0.24 [0.19, 0.29] | 0.24 [0.19, 0.29] | 0.22 [0.18, 0.27] | meets | -0.02 [-0.08, +0.03] | no clear change |
| `trouser_length` | 1.5 | 0.25 [0.19, 0.31] | 0.25 [0.19, 0.31] | 0.22 [0.17, 0.28] | meets | -0.03 [-0.09, +0.03] | no clear change |
| `thigh` | 2.0 | 0.52 [0.36, 0.68] | 2.10 [1.37, 3.04] | 0.65 [0.46, 0.90] | meets |  | definition changed |
| `knee` | 2.0 | 0.30 [0.19, 0.41] | 0.30 [0.19, 0.41] | 0.30 [0.22, 0.38] | meets | +0.00 [-0.10, +0.09] | no clear change |
| `sleeve_length` | 1.5 | 0.24 [0.19, 0.31] | 4.08 [3.82, 4.32] | 0.27 [0.19, 0.34] | meets |  | definition changed |
| `sleeve_width` | 2.0 | 0.41 [0.27, 0.57] | 0.50 [0.34, 0.67] | 0.39 [0.27, 0.54] | meets |  | definition changed |

#### v2-heldout, measured height, men: answered 32 of 32; MAE within target on 14 of 14 (before 14 of 14); same truth: 3 better, 7 no clear change, 0 worse; 4 redefined

| Measure | Target (cm) | Before, its own truth | Before, today's truth | After, today's truth | After | Change, same truth [95% CI] | Change |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | 1.5 | 0.32 [0.24, 0.41] | 0.33 [0.24, 0.41] | 0.28 [0.22, 0.36] | meets | -0.04 [-0.10, +0.01] | no clear change |
| `chest` | 2.0 | 0.75 [0.52, 1.04] | 1.56 [1.21, 1.93] | 0.77 [0.57, 1.01] | meets |  | definition changed |
| `waist` | 2.0 | 0.84 [0.62, 1.09] | 0.84 [0.62, 1.09] | 0.76 [0.56, 1.01] | meets | -0.13 [-0.37, +0.11] | no clear change |
| `top_length` | 1.5 | 1.04 [0.56, 1.75] | 1.04 [0.56, 1.75] | 0.66 [0.34, 1.06] | meets | -0.38 [-0.72, -0.15] | better |
| `thigh` | 2.0 | 0.46 [0.33, 0.59] | 2.45 [2.01, 2.91] | 0.39 [0.30, 0.49] | meets |  | definition changed |
| `hip` | 2.0 | 0.72 [0.54, 0.90] | 0.72 [0.54, 0.90] | 0.52 [0.37, 0.67] | meets | -0.22 [-0.40, -0.04] | better |
| `knee` | 2.0 | 0.35 [0.27, 0.43] | 0.35 [0.27, 0.43] | 0.30 [0.23, 0.39] | meets | -0.05 [-0.10, +0.01] | no clear change |
| `shin` | 1.5 | 0.30 [0.21, 0.39] | 0.30 [0.21, 0.39] | 0.27 [0.19, 0.36] | meets | -0.05 [-0.09, -0.01] | better |
| `waist_to_knee` | 1.5 | 0.34 [0.24, 0.45] | 0.34 [0.24, 0.45] | 0.38 [0.27, 0.51] | meets | +0.00 [-0.07, +0.07] | no clear change |
| `trouser_length` | 1.5 | 0.25 [0.20, 0.30] | 0.25 [0.20, 0.31] | 0.23 [0.17, 0.29] | meets | -0.03 [-0.09, +0.02] | no clear change |
| `trouser_inseam` | 1.5 | 0.29 [0.21, 0.38] | 0.29 [0.21, 0.38] | 0.25 [0.18, 0.33] | meets | -0.05 [-0.12, +0.01] | no clear change |
| `biceps` | 2.0 | 0.57 [0.42, 0.76] | 0.57 [0.42, 0.76] | 0.52 [0.36, 0.73] | meets | -0.05 [-0.16, +0.07] | no clear change |
| `sleeve_length` | 1.5 | 0.28 [0.21, 0.34] | 4.50 [4.03, 5.00] | 0.32 [0.23, 0.41] | meets |  | definition changed |
| `neck` | 2.0 | 0.47 [0.34, 0.62] | 0.45 [0.33, 0.59] | 0.34 [0.25, 0.44] | meets |  | definition changed |

#### v2-heldout, typed height, women: answered 32 of 32; MAE within target on 18 of 18 (before 18 of 18); same truth: 0 better, 9 no clear change, 0 worse; 9 redefined

| Measure | Target (cm) | Before, its own truth | Before, today's truth | After, today's truth | After | Change, same truth [95% CI] | Change |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | 1.5 | 0.24 [0.18, 0.30] | 0.24 [0.18, 0.30] | 0.23 [0.18, 0.29] | meets | -0.01 [-0.04, +0.03] | no clear change |
| `bust` | 2.0 | 0.91 [0.70, 1.14] | 1.18 [0.87, 1.51] | 0.78 [0.57, 1.00] | meets |  | definition changed |
| `under_bust` | 2.0 | 1.25 [0.78, 1.96] | 1.24 [0.77, 1.94] | 1.10 [0.66, 1.77] | meets | -0.14 [-0.34, +0.06] | no clear change |
| `bust_span` | 1.5 | 0.55 [0.40, 0.74] | 0.56 [0.40, 0.74] | 0.56 [0.40, 0.77] | meets | +0.01 [-0.11, +0.13] | no clear change |
| `waist` | 2.0 | 0.90 [0.66, 1.15] | 0.89 [0.66, 1.15] | 0.84 [0.59, 1.11] | meets | -0.05 [-0.36, +0.29] | no clear change |
| `hip` | 2.0 | 0.99 [0.74, 1.26] | 0.99 [0.74, 1.26] | 0.96 [0.70, 1.25] | meets | -0.03 [-0.34, +0.31] | no clear change |
| `shoulder_to_bust_point` | 1.5 | 0.45 [0.35, 0.54] | 0.67 [0.49, 0.88] | 0.44 [0.33, 0.59] | meets |  | definition changed |
| `shoulder_to_under_bust` | 1.5 | 0.85 [0.48, 1.31] | 1.12 [0.74, 1.58] | 0.82 [0.46, 1.27] | meets |  | definition changed |
| `shoulder_to_waist` | 1.5 | 0.42 [0.28, 0.60] | 0.77 [0.49, 1.06] | 0.52 [0.37, 0.67] | meets |  | definition changed |
| `half_length` | 1.5 | 0.61 [0.45, 0.78] | 0.82 [0.54, 1.14] | 0.58 [0.41, 0.78] | meets |  | definition changed |
| `waist_to_knee` | 1.5 | 0.62 [0.49, 0.75] | 0.62 [0.49, 0.76] | 0.58 [0.45, 0.72] | meets | -0.04 [-0.12, +0.03] | no clear change |
| `gown_length` | 1.5 | 1.00 [0.79, 1.21] | 1.23 [0.97, 1.50] | 1.04 [0.83, 1.27] | meets |  | definition changed |
| `skirt_length` | 1.5 | 0.68 [0.54, 0.83] | 0.68 [0.54, 0.83] | 0.67 [0.53, 0.82] | meets | -0.01 [-0.07, +0.05] | no clear change |
| `trouser_length` | 1.5 | 0.68 [0.53, 0.82] | 0.68 [0.54, 0.83] | 0.67 [0.51, 0.82] | meets | -0.02 [-0.08, +0.05] | no clear change |
| `thigh` | 2.0 | 0.58 [0.43, 0.74] | 2.19 [1.46, 3.12] | 0.68 [0.48, 0.93] | meets |  | definition changed |
| `knee` | 2.0 | 0.30 [0.19, 0.42] | 0.30 [0.19, 0.42] | 0.29 [0.20, 0.38] | meets | -0.01 [-0.11, +0.08] | no clear change |
| `sleeve_length` | 1.5 | 0.41 [0.32, 0.49] | 4.04 [3.74, 4.29] | 0.46 [0.34, 0.57] | meets |  | definition changed |
| `sleeve_width` | 2.0 | 0.49 [0.36, 0.63] | 0.58 [0.43, 0.74] | 0.43 [0.30, 0.58] | meets |  | definition changed |

#### v2-heldout, typed height, men: answered 32 of 32; MAE within target on 14 of 14 (before 14 of 14); same truth: 2 better, 8 no clear change, 0 worse; 4 redefined

| Measure | Target (cm) | Before, its own truth | Before, today's truth | After, today's truth | After | Change, same truth [95% CI] | Change |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | 1.5 | 0.34 [0.25, 0.43] | 0.34 [0.25, 0.43] | 0.29 [0.21, 0.36] | meets | -0.04 [-0.10, +0.01] | no clear change |
| `chest` | 2.0 | 0.91 [0.66, 1.18] | 1.55 [1.13, 2.01] | 0.88 [0.67, 1.12] | meets |  | definition changed |
| `waist` | 2.0 | 0.90 [0.68, 1.15] | 0.90 [0.68, 1.15] | 0.86 [0.65, 1.10] | meets | -0.03 [-0.27, +0.22] | no clear change |
| `top_length` | 1.5 | 1.10 [0.65, 1.74] | 1.10 [0.65, 1.74] | 0.97 [0.51, 1.58] | unresolved | -0.16 [-0.30, -0.04] | better |
| `thigh` | 2.0 | 0.48 [0.36, 0.62] | 2.43 [1.99, 2.89] | 0.42 [0.31, 0.53] | meets |  | definition changed |
| `hip` | 2.0 | 0.69 [0.50, 0.89] | 0.69 [0.50, 0.89] | 0.69 [0.53, 0.86] | meets | -0.01 [-0.17, +0.16] | no clear change |
| `knee` | 2.0 | 0.36 [0.27, 0.45] | 0.36 [0.27, 0.45] | 0.33 [0.25, 0.42] | meets | -0.04 [-0.09, +0.02] | no clear change |
| `shin` | 1.5 | 0.34 [0.26, 0.44] | 0.34 [0.26, 0.44] | 0.29 [0.22, 0.36] | meets | -0.06 [-0.11, -0.01] | better |
| `waist_to_knee` | 1.5 | 0.53 [0.39, 0.66] | 0.53 [0.39, 0.66] | 0.59 [0.43, 0.78] | meets | +0.00 [-0.07, +0.08] | no clear change |
| `trouser_length` | 1.5 | 0.55 [0.42, 0.67] | 0.54 [0.41, 0.67] | 0.63 [0.48, 0.79] | meets | +0.04 [-0.04, +0.12] | no clear change |
| `trouser_inseam` | 1.5 | 0.49 [0.37, 0.60] | 0.48 [0.36, 0.60] | 0.50 [0.38, 0.65] | meets | -0.02 [-0.09, +0.07] | no clear change |
| `biceps` | 2.0 | 0.58 [0.43, 0.76] | 0.58 [0.42, 0.76] | 0.49 [0.34, 0.68] | meets | -0.07 [-0.19, +0.04] | no clear change |
| `sleeve_length` | 1.5 | 0.38 [0.29, 0.46] | 4.48 [4.01, 4.97] | 0.45 [0.36, 0.54] | meets |  | definition changed |
| `neck` | 2.0 | 0.52 [0.38, 0.68] | 0.48 [0.35, 0.63] | 0.42 [0.32, 0.52] | meets |  | definition changed |

#### arms_low, measured height, women: answered 8 of 8; MAE within target on 16 of 18 (before 16 of 18); same truth: 0 better, 10 no clear change, 1 worse; 7 redefined

| Measure | Target (cm) | Before, its own truth | Before, today's truth | After, today's truth | After | Change, same truth [95% CI] | Change |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | 1.5 | 0.25 [0.10, 0.41] | 0.25 [0.10, 0.41] | 0.21 [0.11, 0.32] | meets | -0.04 [-0.13, +0.06] | no clear change |
| `bust` | 2.0 | 0.84 [0.48, 1.31] | 0.82 [0.44, 1.29] | 0.69 [0.35, 1.02] | meets | -0.13 [-0.86, +0.50] | no clear change |
| `under_bust` | 2.0 | 2.56 [0.86, 5.35] | 2.55 [0.85, 5.34] | 2.54 [0.75, 5.11] | unresolved | -0.00 [-0.77, +0.75] | no clear change |
| `bust_span` | 1.5 | 0.32 [0.11, 0.66] | 0.32 [0.11, 0.66] | 0.31 [0.07, 0.69] | meets | -0.01 [-0.14, +0.11] | no clear change |
| `waist` | 2.0 | 0.94 [0.58, 1.29] | 0.94 [0.58, 1.29] | 1.26 [0.70, 1.93] | meets | +0.31 [-0.23, +0.90] | no clear change |
| `hip` | 2.0 | 1.01 [0.69, 1.29] | 1.01 [0.69, 1.28] | 0.89 [0.40, 1.50] | meets | -0.11 [-0.59, +0.40] | no clear change |
| `shoulder_to_bust_point` | 1.5 | 0.25 [0.11, 0.39] | 0.27 [0.17, 0.36] | 0.35 [0.20, 0.52] | meets |  | definition changed |
| `shoulder_to_under_bust` | 1.5 | 2.40 [0.41, 5.92] | 2.42 [0.31, 6.08] | 2.48 [0.42, 5.95] | unresolved |  | definition changed |
| `shoulder_to_waist` | 1.5 | 0.61 [0.37, 0.91] | 0.53 [0.29, 0.80] | 0.57 [0.22, 1.01] | meets |  | definition changed |
| `half_length` | 1.5 | 0.83 [0.50, 1.24] | 0.68 [0.38, 1.03] | 0.67 [0.35, 1.01] | meets |  | definition changed |
| `waist_to_knee` | 1.5 | 0.35 [0.23, 0.48] | 0.34 [0.23, 0.47] | 0.25 [0.12, 0.40] | meets | -0.09 [-0.21, +0.03] | no clear change |
| `gown_length` | 1.5 | 0.58 [0.34, 0.81] | 0.47 [0.32, 0.63] | 0.36 [0.18, 0.55] | meets |  | definition changed |
| `skirt_length` | 1.5 | 0.32 [0.21, 0.43] | 0.31 [0.21, 0.43] | 0.36 [0.26, 0.46] | meets | +0.04 [-0.11, +0.19] | no clear change |
| `trouser_length` | 1.5 | 0.26 [0.15, 0.37] | 0.26 [0.16, 0.37] | 0.28 [0.18, 0.42] | meets | +0.01 [-0.12, +0.16] | no clear change |
| `thigh` | 2.0 | 0.81 [0.34, 1.35] | 1.92 [0.99, 2.98] | 0.74 [0.27, 1.26] | meets |  | definition changed |
| `knee` | 2.0 | 0.21 [0.10, 0.35] | 0.22 [0.10, 0.36] | 0.40 [0.19, 0.68] | meets | +0.19 [+0.03, +0.35] | worse |
| `sleeve_length` | 1.5 | 0.13 [0.09, 0.19] | 2.36 [1.89, 2.89] | 0.30 [0.15, 0.51] | meets |  | definition changed |
| `sleeve_width` | 2.0 | 0.42 [0.20, 0.67] | 0.43 [0.20, 0.67] | 0.32 [0.19, 0.44] | meets | -0.11 [-0.39, +0.13] | no clear change |

#### arms_low, measured height, men: answered 8 of 8; MAE within target on 13 of 14 (before 13 of 14); same truth: 0 better, 10 no clear change, 1 worse; 3 redefined

| Measure | Target (cm) | Before, its own truth | Before, today's truth | After, today's truth | After | Change, same truth [95% CI] | Change |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | 1.5 | 0.42 [0.22, 0.63] | 0.42 [0.22, 0.63] | 0.36 [0.19, 0.54] | meets | -0.06 [-0.23, +0.11] | no clear change |
| `chest` | 2.0 | 1.21 [0.73, 1.74] | 1.26 [0.76, 1.80] | 1.53 [0.87, 2.24] | unresolved |  | definition changed |
| `waist` | 2.0 | 0.64 [0.39, 0.90] | 0.64 [0.39, 0.90] | 1.00 [0.45, 1.85] | meets | +0.36 [-0.35, +1.39] | no clear change |
| `top_length` | 1.5 | 1.77 [0.42, 4.20] | 1.77 [0.42, 4.20] | 2.08 [0.31, 5.46] | unresolved | +0.32 [-0.40, +1.37] | no clear change |
| `thigh` | 2.0 | 0.43 [0.26, 0.58] | 2.22 [1.63, 2.78] | 0.36 [0.17, 0.56] | meets |  | definition changed |
| `hip` | 2.0 | 0.69 [0.41, 0.98] | 0.69 [0.42, 0.97] | 0.66 [0.30, 1.13] | meets | -0.03 [-0.52, +0.60] | no clear change |
| `knee` | 2.0 | 0.31 [0.16, 0.46] | 0.31 [0.16, 0.46] | 0.41 [0.23, 0.60] | meets | +0.10 [-0.11, +0.30] | no clear change |
| `shin` | 1.5 | 0.27 [0.14, 0.42] | 0.26 [0.14, 0.41] | 0.29 [0.17, 0.42] | meets | +0.03 [-0.06, +0.11] | no clear change |
| `waist_to_knee` | 1.5 | 0.31 [0.13, 0.50] | 0.31 [0.13, 0.49] | 0.36 [0.15, 0.64] | meets | +0.05 [-0.08, +0.20] | no clear change |
| `trouser_length` | 1.5 | 0.29 [0.18, 0.40] | 0.27 [0.17, 0.39] | 0.35 [0.19, 0.54] | meets | +0.08 [-0.07, +0.23] | no clear change |
| `trouser_inseam` | 1.5 | 0.30 [0.13, 0.49] | 0.30 [0.13, 0.49] | 0.44 [0.24, 0.68] | meets | +0.15 [+0.03, +0.27] | worse |
| `biceps` | 2.0 | 1.18 [0.59, 1.83] | 1.17 [0.58, 1.82] | 1.38 [0.89, 1.97] | meets | +0.21 [-0.13, +0.49] | no clear change |
| `sleeve_length` | 1.5 | 0.78 [0.63, 0.94] | 3.35 [2.76, 4.02] | 0.44 [0.33, 0.55] | meets |  | definition changed |
| `neck` | 2.0 | 0.62 [0.27, 1.07] | 0.63 [0.28, 1.08] | 0.69 [0.27, 1.15] | meets | +0.05 [-0.32, +0.43] | no clear change |

#### arms_low, typed height, women: answered 8 of 8; MAE within target on 16 of 18 (before 16 of 18); same truth: 1 better, 9 no clear change, 1 worse; 7 redefined

| Measure | Target (cm) | Before, its own truth | Before, today's truth | After, today's truth | After | Change, same truth [95% CI] | Change |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | 1.5 | 0.26 [0.11, 0.42] | 0.26 [0.11, 0.42] | 0.28 [0.19, 0.38] | meets | +0.02 [-0.06, +0.10] | no clear change |
| `bust` | 2.0 | 1.07 [0.60, 1.65] | 1.05 [0.56, 1.64] | 0.87 [0.54, 1.22] | meets | -0.18 [-0.95, +0.44] | no clear change |
| `under_bust` | 2.0 | 2.80 [1.16, 5.44] | 2.79 [1.17, 5.42] | 2.67 [0.98, 5.14] | unresolved | -0.12 [-1.01, +0.68] | no clear change |
| `bust_span` | 1.5 | 0.32 [0.10, 0.66] | 0.32 [0.10, 0.66] | 0.35 [0.12, 0.72] | meets | +0.03 [-0.09, +0.14] | no clear change |
| `waist` | 2.0 | 1.12 [0.83, 1.37] | 1.12 [0.84, 1.37] | 1.41 [0.89, 2.03] | unresolved | +0.29 [-0.24, +0.88] | no clear change |
| `hip` | 2.0 | 1.25 [0.86, 1.58] | 1.24 [0.86, 1.59] | 1.09 [0.56, 1.69] | meets | -0.15 [-0.61, +0.35] | no clear change |
| `shoulder_to_bust_point` | 1.5 | 0.33 [0.14, 0.52] | 0.32 [0.22, 0.42] | 0.45 [0.27, 0.62] | meets |  | definition changed |
| `shoulder_to_under_bust` | 1.5 | 2.48 [0.51, 5.95] | 2.49 [0.42, 6.11] | 2.59 [0.57, 6.08] | unresolved |  | definition changed |
| `shoulder_to_waist` | 1.5 | 0.63 [0.36, 0.95] | 0.57 [0.30, 0.84] | 0.67 [0.33, 1.09] | meets |  | definition changed |
| `half_length` | 1.5 | 0.83 [0.46, 1.38] | 0.68 [0.31, 1.20] | 0.80 [0.45, 1.16] | meets |  | definition changed |
| `waist_to_knee` | 1.5 | 0.46 [0.28, 0.63] | 0.45 [0.28, 0.63] | 0.32 [0.17, 0.47] | meets | -0.14 [-0.25, -0.01] | better |
| `gown_length` | 1.5 | 0.73 [0.30, 1.27] | 0.63 [0.23, 1.12] | 0.58 [0.23, 0.97] | meets |  | definition changed |
| `skirt_length` | 1.5 | 0.51 [0.23, 0.81] | 0.51 [0.24, 0.81] | 0.49 [0.31, 0.69] | meets | -0.02 [-0.17, +0.15] | no clear change |
| `trouser_length` | 1.5 | 0.48 [0.21, 0.79] | 0.48 [0.21, 0.79] | 0.49 [0.32, 0.70] | meets | +0.01 [-0.15, +0.20] | no clear change |
| `thigh` | 2.0 | 0.89 [0.33, 1.55] | 1.84 [0.98, 2.85] | 0.69 [0.19, 1.28] | meets |  | definition changed |
| `knee` | 2.0 | 0.23 [0.05, 0.45] | 0.23 [0.05, 0.45] | 0.45 [0.21, 0.76] | meets | +0.22 [+0.12, +0.36] | worse |
| `sleeve_length` | 1.5 | 0.28 [0.15, 0.41] | 2.32 [1.79, 2.95] | 0.41 [0.21, 0.63] | meets |  | definition changed |
| `sleeve_width` | 2.0 | 0.45 [0.20, 0.74] | 0.46 [0.22, 0.74] | 0.42 [0.33, 0.53] | meets | -0.04 [-0.34, +0.19] | no clear change |

#### arms_low, typed height, men: answered 8 of 8; MAE within target on 13 of 14 (before 13 of 14); same truth: 1 better, 10 no clear change, 0 worse; 3 redefined

| Measure | Target (cm) | Before, its own truth | Before, today's truth | After, today's truth | After | Change, same truth [95% CI] | Change |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | 1.5 | 0.40 [0.22, 0.59] | 0.40 [0.22, 0.59] | 0.35 [0.15, 0.59] | meets | -0.05 [-0.22, +0.13] | no clear change |
| `chest` | 2.0 | 1.24 [0.85, 1.69] | 1.29 [0.86, 1.74] | 1.59 [1.10, 2.04] | unresolved |  | definition changed |
| `waist` | 2.0 | 0.86 [0.57, 1.19] | 0.87 [0.58, 1.19] | 1.19 [0.54, 2.11] | unresolved | +0.32 [-0.41, +1.37] | no clear change |
| `top_length` | 1.5 | 1.86 [0.37, 4.43] | 1.86 [0.38, 4.42] | 2.14 [0.31, 5.59] | unresolved | +0.27 [-0.44, +1.36] | no clear change |
| `thigh` | 2.0 | 0.42 [0.19, 0.69] | 2.40 [1.76, 3.00] | 0.52 [0.30, 0.76] | meets |  | definition changed |
| `hip` | 2.0 | 0.94 [0.53, 1.34] | 0.94 [0.54, 1.33] | 1.14 [0.70, 1.61] | meets | +0.20 [-0.28, +0.87] | no clear change |
| `knee` | 2.0 | 0.35 [0.17, 0.56] | 0.35 [0.17, 0.56] | 0.50 [0.35, 0.68] | meets | +0.15 [-0.04, +0.32] | no clear change |
| `shin` | 1.5 | 0.40 [0.19, 0.65] | 0.40 [0.19, 0.64] | 0.35 [0.12, 0.61] | meets | -0.05 [-0.17, +0.08] | no clear change |
| `waist_to_knee` | 1.5 | 0.42 [0.20, 0.67] | 0.43 [0.21, 0.67] | 0.34 [0.16, 0.55] | meets | -0.09 [-0.27, +0.07] | no clear change |
| `trouser_length` | 1.5 | 0.77 [0.52, 0.98] | 0.77 [0.52, 0.97] | 0.64 [0.46, 0.87] | meets | -0.13 [-0.25, +0.01] | no clear change |
| `trouser_inseam` | 1.5 | 0.61 [0.35, 0.89] | 0.62 [0.35, 0.90] | 0.49 [0.17, 0.83] | meets | -0.13 [-0.25, -0.01] | better |
| `biceps` | 2.0 | 1.20 [0.70, 1.73] | 1.20 [0.70, 1.72] | 1.37 [0.99, 1.80] | meets | +0.18 [-0.14, +0.45] | no clear change |
| `sleeve_length` | 1.5 | 0.83 [0.48, 1.15] | 3.40 [2.75, 3.97] | 0.51 [0.30, 0.76] | meets |  | definition changed |
| `neck` | 2.0 | 0.79 [0.38, 1.28] | 0.80 [0.38, 1.28] | 0.83 [0.41, 1.32] | meets | +0.03 [-0.35, +0.43] | no clear change |

#### arms_high, measured height, women: answered 8 of 8; MAE within target on 18 of 18 (before 18 of 18); same truth: 0 better, 9 no clear change, 0 worse; 9 redefined

| Measure | Target (cm) | Before, its own truth | Before, today's truth | After, today's truth | After | Change, same truth [95% CI] | Change |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | 1.5 | 0.26 [0.17, 0.36] | 0.26 [0.16, 0.36] | 0.27 [0.16, 0.39] | meets | +0.01 [-0.04, +0.06] | no clear change |
| `bust` | 2.0 | 1.44 [0.94, 1.98] | 1.51 [0.88, 2.33] | 1.28 [1.00, 1.57] | meets |  | definition changed |
| `under_bust` | 2.0 | 1.52 [0.83, 2.37] | 1.51 [0.85, 2.34] | 1.83 [1.01, 2.79] | unresolved | +0.32 [-0.20, +0.87] | no clear change |
| `bust_span` | 1.5 | 0.39 [0.23, 0.59] | 0.39 [0.23, 0.60] | 0.41 [0.22, 0.58] | meets | +0.01 [-0.14, +0.18] | no clear change |
| `waist` | 2.0 | 1.13 [0.49, 1.93] | 1.15 [0.49, 1.96] | 1.41 [0.78, 2.22] | unresolved | +0.26 [-0.02, +0.59] | no clear change |
| `hip` | 2.0 | 0.95 [0.42, 1.53] | 0.96 [0.42, 1.55] | 1.08 [0.52, 1.68] | meets | +0.12 [-0.05, +0.32] | no clear change |
| `shoulder_to_bust_point` | 1.5 | 0.45 [0.31, 0.59] | 0.67 [0.40, 0.96] | 0.54 [0.32, 0.77] | meets |  | definition changed |
| `shoulder_to_under_bust` | 1.5 | 0.76 [0.34, 1.26] | 1.03 [0.61, 1.45] | 1.10 [0.65, 1.61] | unresolved |  | definition changed |
| `shoulder_to_waist` | 1.5 | 0.58 [0.28, 0.90] | 1.13 [0.78, 1.55] | 0.73 [0.56, 0.89] | meets |  | definition changed |
| `half_length` | 1.5 | 0.85 [0.42, 1.29] | 1.26 [0.78, 1.83] | 0.93 [0.72, 1.10] | meets |  | definition changed |
| `waist_to_knee` | 1.5 | 0.31 [0.16, 0.50] | 0.31 [0.16, 0.50] | 0.33 [0.16, 0.53] | meets | +0.01 [-0.09, +0.12] | no clear change |
| `gown_length` | 1.5 | 0.57 [0.43, 0.70] | 0.87 [0.63, 1.15] | 0.59 [0.37, 0.79] | meets |  | definition changed |
| `skirt_length` | 1.5 | 0.38 [0.24, 0.58] | 0.39 [0.24, 0.59] | 0.23 [0.14, 0.33] | meets | -0.16 [-0.40, +0.02] | no clear change |
| `trouser_length` | 1.5 | 0.43 [0.26, 0.65] | 0.44 [0.26, 0.66] | 0.26 [0.15, 0.39] | meets | -0.19 [-0.40, +0.00] | no clear change |
| `thigh` | 2.0 | 0.81 [0.46, 1.25] | 2.07 [1.38, 2.88] | 0.58 [0.33, 0.87] | meets |  | definition changed |
| `knee` | 2.0 | 0.29 [0.18, 0.41] | 0.30 [0.18, 0.42] | 0.21 [0.10, 0.34] | meets | -0.08 [-0.17, +0.00] | no clear change |
| `sleeve_length` | 1.5 | 0.72 [0.56, 0.89] | 5.60 [4.75, 6.60] | 0.29 [0.18, 0.45] | meets |  | definition changed |
| `sleeve_width` | 2.0 | 0.57 [0.24, 0.90] | 0.75 [0.42, 1.08] | 0.53 [0.28, 0.81] | meets |  | definition changed |

#### arms_high, measured height, men: answered 8 of 8; MAE within target on 14 of 14 (before 14 of 14); same truth: 0 better, 10 no clear change, 0 worse; 4 redefined

| Measure | Target (cm) | Before, its own truth | Before, today's truth | After, today's truth | After | Change, same truth [95% CI] | Change |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | 1.5 | 0.36 [0.21, 0.51] | 0.36 [0.21, 0.52] | 0.35 [0.27, 0.42] | meets | -0.01 [-0.15, +0.11] | no clear change |
| `chest` | 2.0 | 1.52 [1.02, 1.95] | 2.00 [1.25, 2.92] | 0.67 [0.27, 1.19] | meets |  | definition changed |
| `waist` | 2.0 | 0.75 [0.32, 1.22] | 0.75 [0.32, 1.23] | 0.98 [0.48, 1.57] | meets | +0.23 [-0.21, +0.69] | no clear change |
| `top_length` | 1.5 | 0.58 [0.23, 0.98] | 0.58 [0.24, 0.98] | 0.72 [0.43, 1.07] | meets | +0.14 [-0.27, +0.48] | no clear change |
| `thigh` | 2.0 | 0.39 [0.15, 0.68] | 2.69 [1.96, 3.55] | 0.51 [0.24, 0.80] | meets |  | definition changed |
| `hip` | 2.0 | 0.73 [0.24, 1.40] | 0.73 [0.25, 1.40] | 1.04 [0.71, 1.42] | meets | +0.30 [-0.05, +0.61] | no clear change |
| `knee` | 2.0 | 0.29 [0.20, 0.37] | 0.29 [0.20, 0.37] | 0.25 [0.12, 0.40] | meets | -0.04 [-0.15, +0.08] | no clear change |
| `shin` | 1.5 | 0.25 [0.15, 0.36] | 0.25 [0.15, 0.37] | 0.29 [0.16, 0.44] | meets | +0.03 [-0.05, +0.12] | no clear change |
| `waist_to_knee` | 1.5 | 0.28 [0.16, 0.42] | 0.28 [0.16, 0.42] | 0.19 [0.10, 0.30] | meets | -0.09 [-0.28, +0.08] | no clear change |
| `trouser_length` | 1.5 | 0.39 [0.24, 0.54] | 0.39 [0.24, 0.54] | 0.27 [0.17, 0.35] | meets | -0.12 [-0.32, +0.08] | no clear change |
| `trouser_inseam` | 1.5 | 0.37 [0.21, 0.55] | 0.37 [0.21, 0.55] | 0.29 [0.21, 0.36] | meets | -0.08 [-0.27, +0.09] | no clear change |
| `biceps` | 2.0 | 0.48 [0.27, 0.68] | 0.45 [0.25, 0.65] | 0.53 [0.26, 0.84] | meets | +0.07 [-0.21, +0.37] | no clear change |
| `sleeve_length` | 1.5 | 0.68 [0.47, 0.88] | 5.86 [5.03, 6.83] | 0.29 [0.16, 0.43] | meets |  | definition changed |
| `neck` | 2.0 | 0.44 [0.24, 0.62] | 0.53 [0.33, 0.72] | 0.47 [0.32, 0.66] | meets |  | definition changed |

#### arms_high, typed height, women: answered 8 of 8; MAE within target on 18 of 18 (before 18 of 18); same truth: 0 better, 9 no clear change, 0 worse; 9 redefined

| Measure | Target (cm) | Before, its own truth | Before, today's truth | After, today's truth | After | Change, same truth [95% CI] | Change |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | 1.5 | 0.23 [0.16, 0.31] | 0.23 [0.15, 0.30] | 0.19 [0.10, 0.28] | meets | -0.04 [-0.09, +0.01] | no clear change |
| `bust` | 2.0 | 1.40 [0.80, 2.01] | 1.26 [0.69, 1.94] | 1.23 [0.68, 1.91] | meets |  | definition changed |
| `under_bust` | 2.0 | 1.11 [0.38, 2.05] | 1.10 [0.41, 2.03] | 1.37 [0.92, 1.86] | meets | +0.27 [-0.49, +0.88] | no clear change |
| `bust_span` | 1.5 | 0.34 [0.16, 0.56] | 0.34 [0.15, 0.56] | 0.47 [0.29, 0.64] | meets | +0.13 [-0.04, +0.32] | no clear change |
| `waist` | 2.0 | 1.03 [0.55, 1.61] | 1.04 [0.55, 1.62] | 1.31 [0.60, 2.12] | unresolved | +0.27 [-0.29, +1.11] | no clear change |
| `hip` | 2.0 | 0.70 [0.31, 1.11] | 0.70 [0.31, 1.12] | 1.14 [0.65, 1.86] | meets | +0.44 [-0.09, +1.28] | no clear change |
| `shoulder_to_bust_point` | 1.5 | 0.42 [0.25, 0.60] | 0.84 [0.58, 1.13] | 0.61 [0.36, 0.88] | meets |  | definition changed |
| `shoulder_to_under_bust` | 1.5 | 0.75 [0.35, 1.26] | 1.18 [0.79, 1.59] | 1.08 [0.74, 1.37] | meets |  | definition changed |
| `shoulder_to_waist` | 1.5 | 0.60 [0.35, 0.82] | 1.05 [0.69, 1.43] | 0.86 [0.64, 1.09] | meets |  | definition changed |
| `half_length` | 1.5 | 0.87 [0.46, 1.31] | 1.14 [0.59, 1.71] | 1.08 [0.75, 1.40] | meets |  | definition changed |
| `waist_to_knee` | 1.5 | 0.58 [0.34, 0.86] | 0.57 [0.33, 0.85] | 0.67 [0.41, 0.95] | meets | +0.10 [-0.08, +0.34] | no clear change |
| `gown_length` | 1.5 | 0.80 [0.46, 1.17] | 0.93 [0.51, 1.36] | 1.08 [0.56, 1.63] | unresolved |  | definition changed |
| `skirt_length` | 1.5 | 0.63 [0.35, 0.93] | 0.63 [0.35, 0.93] | 0.69 [0.36, 1.02] | meets | +0.06 [-0.16, +0.36] | no clear change |
| `trouser_length` | 1.5 | 0.64 [0.39, 0.92] | 0.64 [0.39, 0.92] | 0.68 [0.40, 0.96] | meets | +0.04 [-0.17, +0.31] | no clear change |
| `thigh` | 2.0 | 0.61 [0.25, 1.01] | 1.92 [1.15, 2.72] | 0.57 [0.29, 0.93] | meets |  | definition changed |
| `knee` | 2.0 | 0.23 [0.14, 0.35] | 0.23 [0.13, 0.35] | 0.24 [0.09, 0.41] | meets | +0.01 [-0.09, +0.11] | no clear change |
| `sleeve_length` | 1.5 | 0.64 [0.43, 0.91] | 5.68 [4.87, 6.67] | 0.33 [0.23, 0.45] | meets |  | definition changed |
| `sleeve_width` | 2.0 | 0.58 [0.35, 0.81] | 0.67 [0.44, 0.89] | 0.52 [0.31, 0.72] | meets |  | definition changed |

#### arms_high, typed height, men: answered 8 of 8; MAE within target on 14 of 14 (before 14 of 14); same truth: 0 better, 10 no clear change, 0 worse; 4 redefined

| Measure | Target (cm) | Before, its own truth | Before, today's truth | After, today's truth | After | Change, same truth [95% CI] | Change |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | 1.5 | 0.37 [0.26, 0.48] | 0.37 [0.26, 0.48] | 0.29 [0.13, 0.46] | meets | -0.08 [-0.21, +0.05] | no clear change |
| `chest` | 2.0 | 1.45 [1.01, 1.93] | 2.19 [1.30, 3.17] | 0.61 [0.28, 1.03] | meets |  | definition changed |
| `waist` | 2.0 | 0.67 [0.34, 1.03] | 0.67 [0.34, 1.02] | 0.90 [0.41, 1.47] | meets | +0.23 [-0.21, +0.71] | no clear change |
| `top_length` | 1.5 | 0.44 [0.15, 0.74] | 0.44 [0.15, 0.74] | 0.63 [0.34, 0.97] | meets | +0.19 [-0.19, +0.52] | no clear change |
| `thigh` | 2.0 | 0.41 [0.25, 0.60] | 2.53 [1.80, 3.38] | 0.57 [0.35, 0.81] | meets |  | definition changed |
| `hip` | 2.0 | 0.72 [0.30, 1.31] | 0.72 [0.30, 1.31] | 1.04 [0.70, 1.42] | meets | +0.32 [-0.18, +0.83] | no clear change |
| `knee` | 2.0 | 0.27 [0.19, 0.36] | 0.27 [0.19, 0.36] | 0.28 [0.17, 0.43] | meets | +0.01 [-0.06, +0.09] | no clear change |
| `shin` | 1.5 | 0.24 [0.13, 0.34] | 0.24 [0.13, 0.34] | 0.25 [0.14, 0.35] | meets | +0.01 [-0.09, +0.11] | no clear change |
| `waist_to_knee` | 1.5 | 0.65 [0.40, 0.91] | 0.65 [0.41, 0.91] | 0.57 [0.27, 0.87] | meets | -0.08 [-0.27, +0.09] | no clear change |
| `trouser_length` | 1.5 | 0.71 [0.48, 0.92] | 0.71 [0.47, 0.92] | 0.68 [0.42, 0.93] | meets | -0.03 [-0.23, +0.16] | no clear change |
| `trouser_inseam` | 1.5 | 0.64 [0.41, 0.87] | 0.64 [0.40, 0.86] | 0.57 [0.32, 0.79] | meets | -0.07 [-0.28, +0.14] | no clear change |
| `biceps` | 2.0 | 0.45 [0.25, 0.65] | 0.44 [0.27, 0.62] | 0.50 [0.29, 0.76] | meets | +0.06 [-0.19, +0.34] | no clear change |
| `sleeve_length` | 1.5 | 0.87 [0.54, 1.20] | 5.67 [4.81, 6.65] | 0.41 [0.20, 0.64] | meets |  | definition changed |
| `neck` | 2.0 | 0.38 [0.23, 0.55] | 0.42 [0.24, 0.60] | 0.40 [0.22, 0.59] | meets |  | definition changed |


## What still misses, and why

At measured height, every miss and every row still unresolved (tables above):

| Sex | Measure | After (cm) | Stand-in body against tape (bias) | Photo reading against stand-in | Why |
| --- | --- | ---: | ---: | ---: | --- |
| women | gown length | 1.98 | 1.58 (-1.57) | 0.59 | proxy: ANSUR's cervicale-to-malleolus drop is not the mesh's gown line over the bust; the guess from height and weight alone is 0.84 |
| women | shoulder to waist, shoulder to bust point | 1.54, 1.35 | 1.35, 1.04 | 0.48, 0.63 | proxy: ANSUR's back length and a vertical drop against the mesh's front arc |
| men | chest | 2.60 | 2.40 (-2.22) | 0.92 | the stand-ins' construction: fitted to all 14 matched tapes at once, proxies included; round 1's five-direct-tape fit (`run4/fit_direct_only_men.jsonl`: shoulder, chest and hip, the old thigh and sleeve, trained ranges, all 216 men) reads the chest at 0.58 cm |
| men | hip | 2.40 | 2.14 (+1.98) | 0.72 | the same construction (0.38 cm in that five-direct-tape fit); withheld with a typed weight |
| men | sleeve | 2.10 | 2.01 (+1.52) | 0.34 | ANSUR's outseam on Anny's men: the refit did not shorten the arm to it, and whether the shape space can while holding the trunk is not settled (fix 1); the chord read 1.56 on the same bodies |
| men | top length, shin, inseam | 1.90, 1.97, 1.77 | 1.40, 1.66, 1.68 (+1.27, +1.44, +1.38) | 0.73, 0.47, 0.30 | proxies: ANSUR's straight drops between bony points against the mesh's surface arc and joint distances |
| men | shoulder, waist to knee, trouser length | 1.31, 1.42, 1.53 | 1.10, 1.22, 1.45 | 0.41, 0.46, 0.26 | unresolved over their 1.5 cm target; the last two are proxies |

- **At measured height, on every miss most of the error is the stand-in body.** The estimate is 0.3 to 0.9 cm from the body it was shown, the body 1.4 to 2.4 cm from the tape, and the bias of the error is the body's bias. At typed height the reading is 0.90 to 1.76 cm from the body on men's misses and carries about half of the top length's and more than half of the trouser length's bias. The stand-in's own error is not a floor: men's knee (1.71 against the body's 1.75) and women's upper arm (1.05 against 1.14) read closer to the tape than the body is. A correction learnt on the tune half removes most of it on these stand-ins (fix 6) and is not shipped, because it makes every synthetic set worse and it learns the stand-ins' construction.
- **The stand-ins' construction, not shown to be the body model.** A stand-in is the Anny body closest to all of the soldier's matched tapes at once, the proxies included, found with the tape in hand. Fitted to the five direct tapes only (round 1's `direct_only`, `run4/fit.json` and `run4/fit_direct_only_men.jsonl`: shoulder, chest and hip under today's definitions, the thigh 5 cm under the crotch and the sleeve as the joint chord, in the narrower trained ranges, all 216 men), the same shape space reads men's chest at 0.58 cm and hip at 0.38, against 2.40 and 2.14 for this round's stand-ins: the chest and hip misses are the fit trading them for the proxies, not a limit of the body model. Stand-ins refitted on the direct tapes only, under today's thigh and sleeve, are the next check; a body model with more freedom (Anny's local shape changes, under the default topology) is untested.
- **On real photos the gap could be smaller or larger.** A real photo shows the real person, not the closest Anny body; whether the estimator reads past its shape space there is something only real photos with tape can show (BodyM or NOMO if permission comes, or the owner's held-out test).
- **Proxies** are measures ANSUR tapes differently from the template. Part of their error is the definition, not the photos; they stay counted, as in round 1.
- **The typed height** costs men most (7 misses of 14 at typed height): their reported heights are 2.28 cm tall on average; taking that off is an owner's decision (fix 6).

## What this does not show

- Real photos: clothes, hair, light, cameras, posture. Every photo here is a rendered Anny body in skin-tight clothes on a plain wall.
- Whether an error on these stand-ins would be the same on a real photo. The photos show the stand-in body, and the stand-in body's own gap to the tape (beside every score) is a property of how the stand-ins were made.
- The three women's measures no public set tapes (under bust, bust span, shoulder to under bust), except on synthetic bodies.
- The held-out half is 108 people per sex: intervals are about 0.2 to 0.6 cm either side, and a verdict near the target can move with more people. Under 40 other bootstrap seeds (`edge-seeds.txt` in `ACCURACY_OUT`), the counted verdicts that move are men's shoulder at measured height (before and after), and at typed height women's sleeve, men's thigh and men's chest.
- The typed weight in the service: no message carries it yet.
- Which mesh line matches ANSUR's outseam over a man's shoulder (fix 1).
- The 3D avatar's measurement rings (`body3d/rings.py`) keep their own definitions (the thigh ring 5 cm under the crotch); they were not changed here.

## Rerun

All from the repository root; data and models stay outside it (`ACCURACY_OUT`, default `~/work/apparule-measure-accuracy`; the refit in `REFIT_OUT`, default `~/work/apparule-datasets-out/run5`). On homebox the queues are `acc/queue-r3a.sh` (re-tape the synthetic held-out sets, refit, render, features), `acc/queue-r3d.sh` (before, fixes 1 and 2, re-tape the training sets, train, predict) and `acc/queue-r3c.sh` (the final model through the full pipeline, once `tune` has written its meta). Homebox ran other sessions' work at the same time (load 17 to 50, I/O wait up to 89%), so the times are long.

| Step | Command | Where it ran, how long |
| --- | --- | --- |
| Re-tape a synthetic set or feature array under today's tape | `make measurement-retape KIND=set SRC=... DST=...` (or `KIND=npz`) | homebox, 6 workers: the four held-out sets 11 min, the 14,324 training captures 2 h 11 min |
| Refit the stand-ins | `make measurement-refit` | homebox, 6 workers: 45 min |
| Render them, take their features | `python -m dataset_validation.photos render REFIT_OUT --run all_matched_wide --ansur ... --out .../ansur432-r3`, then `python -m anny_fit.dataset` | homebox: 25 min and 1 min |
| Train | `make anny-fit-train SETS="--set train-v1 train-r3.npz ... --set train-v4 train-v4-r3.npz ..." OUT=...` | homebox, 4 threads: 64 min (the network 36 min) |
| Score from cached features | `make measurement-accuracy-predict MODEL=... TAG=...` | homebox: 13 min for the stand-ins, 4 min for the synthetic sets |
| Decide on the tune half | `make measurement-accuracy MODELS="fix1b=... fix2=... r3=..." OUT=compare.json`, then `python -m dataset_validation.accuracy tune compare.json --tag r3 --model DIR` | Mac, seconds |
| Full pipeline, before and after | `python -m dataset_validation.photos estimate .../r3-score --method anny_fit_v1 --heights exact self ...` and `make benchmark DATA=.../synth-r3/SET METHOD=anny_fit_v1` | homebox: before 17 min; after 29 min on the stand-ins, 25 min on v2-heldout, 4 min each arm set |
| Tables | `make measurement-accuracy ... FULL_TAG=r3`, then `python -m dataset_validation.accuracy tables compare-r3-final.json --steps "fix 1: arms down=fix1b:training routes" "fix 2: wider training=fix2:training routes" "fix 3: ANSUR's thigh and sleeve=r3:training routes" "routes chosen on the tune half=r3:tuned routes" --out tables.md` | Mac, seconds |

The final `compare` reads r3's training meta (`r3-trained`: its routes as trained), so fix 3 and the tuned routes are separate columns; it fits the same routes and gate again from it as the shipped meta holds (checked equal).
