# Measurement model: validation on public datasets of real people

> Ruling C58 (5 Dec 2026): the measurement model is built and validated on public datasets of real people before any of the owner's own photos or tape.
> Branch `feature/measurement/dataset-validation`, from `feature/measurement/anny-fit-v1` at 1ece498. Source level: full data files, full code; nothing here is a photo result, because no public set pairs photos with tape for us yet (BodyM and NOMO wait for permission and were not downloaded).
> The numbers in the tables are written by `make dataset-validation-report` from `make dataset-validation`; the text around them is written by hand.

## Summary

- **Map (A).** Of the 24 template measures (women 18, men 14), 5 per sex match an ANSUR II column directly, 8 per sex match as a stated proxy, and 6 have no public tape and are not validated: women's under bust, bust span, shoulder to under bust, gown length and knee, men's knee.
- **Coverage (B).** The 4,000-body training set covers 98.6% of real women and 98.0% of real men on height, chest and hip (79.2% and 83.5% with the waist added); the 64-body benchmark covers 29.4% and 33.4% (11.7% and 14.6% with the waist), too thin to say whether a score on it holds on real people. Misses are heavy bodies (BMI of 35 or more covered 89.5% of women, 86.1% of men), broad-chested men and pear-shaped women; real arms run longer than any synthetic arm (10.4% of real women above the synthetic 99th percentile) and men's thighs larger (4.8%).
- **Definition check (C).** 432 real subjects (216 per sex, stratified by height and BMI, 1,296 fits in three runs), each fitted to its own tape values and re-measured with the estimator's tape code. Fitted to every matched measure, 12 of 13 women's measures and 8 of 13 men's meet the target error (2.0 cm girths, 1.5 cm lengths). The misses are arm length (`sleeve_length`, mesh short by 3.7 cm for women and 3.0 cm for men), men's thigh (short by 3.3 cm) and three men's proxies: `top_length` (long by 1.6), `trouser_inseam` (long by 1.1) and `shin` (long by 1.2). The fit saw the tape values it is scored on, so these are floors for any estimator that reports mesh measures, not forecasts.
- **Prior baseline (D).** Height and sex alone leave 5.6 to 8.9 cm on bust or chest, waist and hip and 4.2 to 4.4 cm on thigh, but only 1.1 to 1.9 cm on lengths, so the 1.5 cm length target is barely tighter than the guess. A typed weight cuts the girths to 1.8 to 3.8 cm. Real lengths spread twice as much around height as the synthetic ones (height-only error on skirt and trouser length 1.7 to 1.9 cm real, 0.8 synthetic), so the estimator's 0.37 cm length error on the synthetic benchmark is partly an easy benchmark.
- **Mesh against prior.** On `sleeve_length` (women 3.67 against 1.43 cm, men 3.12 against 1.45), men's `shin` (1.55 against 1.12) and `top_length` (1.93 against 1.79) even the fit-to-the-answer mesh is no better than guessing from height; women's and men's `shoulder` tie it.
- **Data.** ANSUR II (US Army, 6,068 people) is the ground truth; Mendeley "Body Measurements" was screened and rejected (whole inches, widths labelled as girths, 92 of 242 "adults" under 130 cm). BodyM and NOMO were not downloaded.
- **Fixes the numbers point to** are listed in the section "What the numbers point to": an arm-length and landmark fix, the thigh level, length variation in training, a larger real-shaped benchmark, length targets stated against the prior, and weight as an input.

## Data used

| Set | What it is | Rows | Licence as stated | Used for |
| --- | --- | ---: | --- | --- |
| ANSUR II male and female public CSVs (US Army, 2012) | 6,068 soldiers aged 17 to 58, 93 body dimensions taped by trained measurers; mm, weight in hectograms; 656 Black women and 642 Black men | 4,082 men, 1,986 women | The page itself states none. The Army documents it links say "reviewed and cleared for unlimited public release" and "Approved for public release; distribution is unlimited". A release statement, not a copyright grant; it names no commercial restriction | A, B, C, D |
| Mendeley "Body Measurements Datasets" (Kiru 2021, doi 10.17632/bjv6c9pmp4.1) | Whole-inch measures of children and adults, no weight | 716 | CC BY 4.0 (credit Kiru, Muhammad (2021), Mendeley Data, V1) | screened, then rejected as ground truth (below) |
| train-v3 (synthetic) | The Anny training set of the estimator, truth taped on the mesh | 4,000 (2,000 per sex) | ours | B, and the start of every fit in C, and D's synthetic comparison |
| v2-heldout (synthetic) | The 64-subject benchmark set of L5 and L6 | 64 (32 per sex) | ours | B, D |

File hashes (sha256): male `0547aea0170e5293de519389981135e75803f02e6d40c77ace740decc0caac64`, female `ed7e800aa97a4d42f8286b988be2fe1883a2e789588169db959864b707d1757a`, Mendeley CSV `679ba7d31f8d40e8f0a5b7d69785ea85e82a2134c90ccaafd98d2c1131241ac6`. The files live in `~/work/apparule-datasets/`, outside every repository, and the code reads them from paths it is given (`python -I`, never committed).

ANSUR II is a US Army sample, fitter than civilians and not Nigerian; it tests whether the mesh tape means what a tape means and whether the estimator beats a population prior, and it is not the population Apparule serves. The Black subgroup (DODRace 2) is reported separately in D.

ANSUR II measurement repeatability, from the survey report (NATICK/TR-15/007 tables 40 to 46, technical error of measurement in mm, men / women): stature 3.0 / 2.8, chest circumference 8.1 / 7.6, waist circumference (omphalion) 6.2 / 6.3, buttock circumference 5.4 / 4.3, thigh circumference 4.7 / 4.0, biacromial breadth 3.3 / 4.5, flexed biceps circumference 3.8 / 5.9, neck circumference 2.8 / 3.5, sleeve outseam 3.6 / 3.4, waist back length 3.0 / 2.9, cervicale height 2.7 / 2.8, chest height 4.7 / 5.7, buttock height 2.6 / 2.1, waist height 3.4 / 3.8, lateral femoral epicondyle height 1.7 / 1.7, lateral malleolus height 1.0 / 1.1, crotch height 5.9 / 5.3. Every one is under 1 cm, so the targets of 2.0 cm (girths) and 1.5 cm (lengths) sit above the dataset's own noise; a derived length (a difference of two heights) carries about 0.5 cm.

### Mendeley is not a ground truth for a tailor's tape

<!-- table:mendeley_screen -->
| Screen | Subjects |
| --- | ---: |
| rows in the file | 716 |
| gender stated | 715 |
| age 18 or over | 242 |
| of those, height below 130 cm | 92 |
| of those, median height (cm) | 142.2 |
| of those, height 147 to 203 cm (kept) | 97 |
<!-- /table:mendeley_screen -->

The file says "adults" yet 92 of its 242 adults are under 130 cm, and the paper's own variable table calls chest, waist and hips widths, not girths; the values are whole inches. After keeping adults of 147 to 203 cm only 97 remain, and their labelled columns still run from a 21 to 26 cm waist to a 158 cm hip (table below), with a spread (SD) of 27 to 39 cm on waist and hip. It cannot test a girth, so it is used for nothing but this screen, and its height-only prior in D.

<!-- table:mendeley_marginals -->
| Sex | Measure | Mendeley adults kept | Mendeley p1 / 5 / 50 / 95 / 99 | train-v3 p1 / 5 / 50 / 95 / 99 |
| --- | --- | ---: | ---: | ---: |
| women | `height` | 36 | 147.3 / 147.3 / 152.4 / 177.2 / 186.2 | 141.9 / 148.5 / 163.5 / 178.3 / 183.7 |
| women | `shoulder` | 36 | 33.0 / 34.9 / 45.7 / 50.8 / 64.0 | 32.1 / 33.1 / 35.6 / 38.2 / 39.0 |
| women | `waist` | 36 | 26.3 / 31.8 / 63.5 / 120.0 / 121.9 | 59.7 / 62.8 / 78.2 / 118.9 / 132.7 |
| women | `hip` | 36 | 33.9 / 39.4 / 68.6 / 158.1 / 160.0 | 78.5 / 82.4 / 98.4 / 127.8 / 137.4 |
| women | `shoulder_to_waist` | 36 | 40.6 / 42.5 / 50.8 / 69.2 / 71.1 | 34.6 / 36.2 / 41.0 / 48.6 / 52.2 |
| women | `waist_to_knee` | 36 | 36.4 / 38.1 / 50.8 / 74.3 / 76.2 | 41.6 / 45.0 / 53.1 / 61.5 / 64.9 |
| women | `trouser_length` | 36 | 41.7 / 48.3 / 83.8 / 109.2 / 116.8 | 78.5 / 83.0 / 92.9 / 103.3 / 106.8 |
| women | `sleeve_length` | 36 | 36.4 / 40.0 / 53.3 / 74.3 / 77.9 | 41.1 / 43.4 / 49.5 / 55.4 / 58.0 |
| men | `height` | 61 | 147.3 / 149.9 / 167.6 / 190.5 / 203.2 | 156.7 / 161.7 / 176.7 / 192.1 / 198.9 |
| men | `shoulder` | 61 | 33.0 / 38.1 / 45.7 / 53.3 / 59.9 | 36.0 / 37.1 / 40.6 / 45.1 / 46.8 |
| men | `waist` | 61 | 21.3 / 30.5 / 66.0 / 111.8 / 114.3 | 67.3 / 72.0 / 87.2 / 122.7 / 132.4 |
| men | `hip` | 61 | 24.4 / 30.5 / 66.0 / 116.8 / 116.8 | 80.5 / 85.1 / 98.6 / 123.3 / 131.6 |
| men | `waist_to_knee` | 61 | 36.6 / 43.2 / 55.9 / 73.7 / 74.7 | 44.9 / 47.8 / 56.6 / 65.3 / 68.6 |
| men | `trouser_length` | 61 | 41.7 / 50.8 / 96.5 / 109.2 / 119.9 | 86.4 / 90.0 / 100.0 / 110.5 / 115.6 |
| men | `sleeve_length` | 61 | 35.1 / 40.6 / 61.0 / 71.1 / 76.2 | 47.2 / 49.2 / 55.4 / 61.7 / 64.6 |
<!-- /table:mendeley_marginals -->

## A. Measure map

How the 24 template measures (women 18, men 14, `docs/flows/vault.md` §2) meet the dataset columns. `direct`: same landmark and path as the mesh tape (`benchmark/body_truth.py`). `proxy`: the same part of the body, but the level, the path or the posture differs, so a bias is expected and stated. `unmatched`: no column measures it, and it is not forced. The map is `api/segmentation/dataset_validation/measure_map.py`; ANSUR landmark definitions are from the survey's measurer's handbook (NATICK/TR-11-017 §6.4).

<!-- table:map_counts -->
| Template | Measures | Direct | Proxy | Unmatched |
| --- | ---: | ---: | ---: | --- |
| women | 18 | 5 | 8 | 5: under_bust, bust_span, shoulder_to_under_bust, gown_length, knee |
| men | 14 | 5 | 8 | 1: knee |
<!-- /table:map_counts -->

Women (18):

<!-- table:map_women -->
| Measure | Match | ANSUR II column | Mendeley | Where the definitions differ |
| --- | --- | --- | --- | --- |
| `shoulder` | direct | `biacromialbreadth` | ShoulderWidth | acromion to acromion, beam caliper, seated; the mesh takes the straight distance between its two acromion points |
| `bust` | direct | `chestcircumference` | none | horizontal girth at the fullest part of the chest, at chest point anterior, quiet breath out; the same tape as the mesh bust girth |
| `under_bust` | unmatched | none | none | ANSUR II has no under-bust girth |
| `bust_span` | unmatched | none | none | ANSUR II has no apex-to-apex distance |
| `waist` | proxy | `waistcircumference` | Waist | taped at the navel (omphalion), not at the natural waist (the narrowest girth between the fold and the hip), so it reads high where the navel lies below the narrowest part |
| `hip` | direct | `buttockcircumference` | Hips | horizontal girth at the maximum protrusion of the buttock, the mesh's own hip definition |
| `shoulder_to_bust_point` | proxy | `cervicaleheight -chestheight` | none | the vertical drop from cervicale (base of the neck, back) to chest point anterior; the mesh measures the surface arc down the front from the neck base, which is longer by the bust's protrusion |
| `shoulder_to_under_bust` | unmatched | none | none | ANSUR II has no under-bust landmark |
| `shoulder_to_waist` | proxy | `waistbacklength` | ShoulderToWaist | the surface length down the back from cervicale to the omphalion level; the mesh measures down the front to the natural waist, and the front adds the bust or belly |
| `half_length` | proxy | `cervicaleheight -buttockheight` | none | the vertical drop from cervicale to the level of the fullest buttock, the mesh's hip level; the mesh measures the front surface arc, longer by the bust and belly |
| `waist_to_knee` | proxy | `waistheightomphalion -lateralfemoralepicondyleheight` | WaistToKnee | the vertical drop from the navel to the knee joint axis (the standing lateral femoral epicondyle); the mesh follows the side outline from the natural waist to the knee joint |
| `gown_length` | unmatched | none | none | the mesh's path runs over the bust apex then plumb to the ankle; no ANSUR II dimension follows it |
| `skirt_length` | proxy | `waistheightomphalion -lateralmalleolusheight` | none | navel height minus lateral malleolus height, plumb as the mesh's skirt line; the mesh starts at the natural waist and ends at the ankle joint |
| `trouser_length` | proxy | `waistheightomphalion -lateralmalleolusheight` | LegLength | navel height minus lateral malleolus height, a vertical drop; the mesh follows the side outline over the hip, longer by about a centimetre or two, from the natural waist to the ankle joint |
| `thigh` | direct | `thighcircumference` | none | girth at the gluteal furrow, square to the thigh, standing with the legs apart; the mesh takes 5 cm below the crotch, square to the thigh |
| `knee` | unmatched | none | none | ANSUR II has no knee girth (only heights and lengths at the knee) |
| `sleeve_length` | direct | `sleeveoutseam` | ArmLength | acromion to stylion straight along the arm, arms straight, palms forward; the mesh sums acromion to elbow joint and elbow to wrist joint, a few millimetres longer |
| `sleeve_width` | proxy | `bicepscircumferenceflexed` | none | girth of the upper arm with the elbow bent and the fist clenched hard (a flexed muscle); the mesh tapes the relaxed arm halfway to the elbow, so the dataset reads high |
<!-- /table:map_women -->

Men (14):

<!-- table:map_men -->
| Measure | Match | ANSUR II column | Mendeley | Where the definitions differ |
| --- | --- | --- | --- | --- |
| `shoulder` | direct | `biacromialbreadth` | ShoulderWidth | acromion to acromion, beam caliper, seated; the mesh takes the straight distance between its two acromion points |
| `chest` | direct | `chestcircumference` | none | horizontal girth at the fullest part of the chest (men's landmark is also chest point anterior since ANSUR II); the same tape as the mesh chest girth |
| `waist` | proxy | `waistcircumference` | Waist | taped at the navel (omphalion), not at the natural waist (the narrowest girth between the fold and the hip), so it reads high where the navel lies below the narrowest part |
| `top_length` | proxy | `cervicaleheight -crotchheight` | none | the vertical drop from cervicale to the crotch; the mesh measures the surface arc down the front from the neck base, longer by the chest and belly |
| `thigh` | direct | `thighcircumference` | none | girth at the gluteal furrow, square to the thigh, standing with the legs apart; the mesh takes 5 cm below the crotch, square to the thigh |
| `hip` | direct | `buttockcircumference` | Hips | horizontal girth at the maximum protrusion of the buttock, the mesh's own hip definition |
| `knee` | unmatched | none | none | ANSUR II has no knee girth (only heights and lengths at the knee) |
| `shin` | proxy | `lateralfemoralepicondyleheight -lateralmalleolusheight` | none | the vertical distance from the knee joint axis to the lateral malleolus; the mesh measures the straight distance between its knee and ankle joint centres |
| `waist_to_knee` | proxy | `waistheightomphalion -lateralfemoralepicondyleheight` | WaistToKnee | the vertical drop from the navel to the knee joint axis (the standing lateral femoral epicondyle); the mesh follows the side outline from the natural waist to the knee joint |
| `trouser_length` | proxy | `waistheightomphalion -lateralmalleolusheight` | LegLength | navel height minus lateral malleolus height, a vertical drop; the mesh follows the side outline over the hip, longer by about a centimetre or two, from the natural waist to the ankle joint |
| `trouser_inseam` | proxy | `crotchheight -lateralmalleolusheight` | none | crotch height minus lateral malleolus height; the mesh follows the inner outline from the crotch to the ankle joint |
| `biceps` | proxy | `bicepscircumferenceflexed` | none | girth of the upper arm flexed as hard as the person can; the mesh tapes the relaxed arm halfway to the elbow, so the dataset reads high |
| `sleeve_length` | direct | `sleeveoutseam` | ArmLength | acromion to stylion straight along the arm, arms straight, palms forward; the mesh sums acromion to elbow joint and elbow to wrist joint, a few millimetres longer |
| `neck` | proxy | `neckcircumference` | none | girth at the Adam's apple (infrathyroid), square to the neck; the mesh takes the narrowest girth between the neck base and the skull base |
<!-- /table:map_men -->

Notes. `skirt_length` and `trouser_length` read the same ANSUR difference (navel height minus lateral malleolus height), so the two cannot be told apart by this data. Under-bust, bust span, shoulder to under bust, gown length and women's knee girth have no public column here and wait for a set that tapes them (NOMO and BodyM, if permission comes; or the owner's own tape, H12). Mendeley carries a label for seven measures, none with a stated landmark, and none can be checked.

## B. Coverage: does the synthetic population span real bodies

Real bodies are ANSUR II. Two synthetic sets are compared: train-v3 (4,000, what the estimator learns from) and v2-heldout (64, what it is scored on). "Covered" means a synthetic body lies within 3 cm of the real one on every axis of the joint. Proxy rows differ in definition as well as in population (the synthetic waist is the natural waist, ANSUR's is at the navel), so a gap on a proxy row is a population gap and a definition gap together.

### Joint coverage

<!-- table:joint_cover -->
| Sex | Joint | Real subjects | Covered by train-v3 (4000) | Not covered | Covered by v2-heldout (64) | Not covered | Median BMI of those train-v3 misses |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| women | height x chest x hip | 1986 | 98.6% | 27 | 29.4% | 1402 | 28.9 |
| women | height x chest x waist x hip | 1986 | 79.2% | 414 | 11.7% | 1753 | 26.7 |
| men | height x chest x hip | 4082 | 98.0% | 83 | 33.4% | 2717 | 32.9 |
| men | height x chest x waist x hip | 4082 | 83.5% | 675 | 14.6% | 3488 | 29.9 |
<!-- /table:joint_cover -->

The 64-subject benchmark set covers 29.4% of real women and 33.4% of real men on height, chest and hip, and 11.7% and 14.6% once the waist is added: it is too thin to say whether a score on it holds on real bodies, whatever the score is. The 4,000-subject training set covers 98.6% of women and 98.0% of men on height, chest and hip. Coverage falls with weight: women with a BMI of 35 or more are covered 89.5% (19 subjects) and men 86.1% (187 subjects), against 99% for a BMI of 18.5 to 25. The bodies it misses are the corners of the chest-by-hip plane: broad-chested men (chest 125 to 140 cm over a hip of 105 to 125 cm; 18 men) and pear-shaped women (a hip of 115 to 120 cm under a chest of 90 to 95 cm; 5 women), 0.4% of each sex. With the waist added the set covers 79.2% of women and 83.5% of men; the real waist differs from the waist of the nearest synthetic body by a median of +2.3 cm (women) and +1.0 cm (men), with a spread from -6 to +11 cm (p10 to p90, women) and -6 to +9 cm (men), so the miss is a mix of the definition (navel against natural waist) and bodies with a larger or smaller waist than any synthetic body of the same chest and hip (the abdomen: C shows which).

The training set also has a different mix of weights from ANSUR II: 21.9% of its women have a BMI under 18.5 against 0.7% of real women, and 20.6% have a BMI of 25 to 30 against 42.6%; for men the 18.5 to 25 band is 48.5% against 26.0%. That is no hole, but it spends most of the training on bodies the survey rarely sees (Anny's BMI is its own mass estimate at a fixed density, ANSUR's is weighed mass, so the comparison is approximate).

<!-- table:joint_bmi -->
| Sex | BMI band | Real subjects | Real share | train-v3 share | Real covered (height x chest x hip, 3 cm) |
| --- | ---: | ---: | ---: | ---: | ---: |
| women | 0 to 18.5 | 13 | 0.7% | 21.9% | 100.0% |
| women | 18.5 to 25 | 936 | 47.1% | 39.2% | 99.7% |
| women | 25 to 30 | 847 | 42.6% | 20.6% | 98.3% |
| women | 30 to 35 | 171 | 8.6% | 12.6% | 95.3% |
| women | 35 to 100 | 19 | 1.0% | 5.7% | 89.5% |
| men | 0 to 18.5 | 9 | 0.2% | 6.8% | 88.9% |
| men | 18.5 to 25 | 1061 | 26.0% | 48.5% | 99.4% |
| men | 25 to 30 | 1904 | 46.6% | 26.5% | 99.5% |
| men | 30 to 35 | 921 | 22.6% | 12.6% | 95.7% |
| men | 35 to 100 | 187 | 4.6% | 5.6% | 86.1% |
<!-- /table:joint_bmi -->

<!-- table:holes -->
| Sex | Grid (5 cm cells) | Real subjects in empty cells | Share | Largest empty cells (real subjects) |
| --- | --- | ---: | ---: | --- |
| women | height x chest | 0 | 0.0% | none |
| women | height x hip | 0 | 0.0% | none |
| women | chest x hip | 7 | 0.4% | chest 90-95 / hip 115-120 (5); chest 85-90 / hip 110-115 (1); chest 80-85 / hip 110-115 (1) |
| men | height x chest | 6 | 0.1% | height 190-195 / chest 80-85 (1); height 185-190 / chest 135-140 (1); height 180-185 / chest 145-150 (1) |
| men | height x hip | 1 | 0.0% | height 145-150 / hip 80-85 (1) |
| men | chest x hip | 18 | 0.4% | chest 125-130 / hip 105-110 (6); chest 135-140 / hip 120-125 (3); chest 130-135 / hip 115-120 (3) |
<!-- /table:holes -->

The waist of the nearest synthetic body by height, chest and hip alone, against the real waist (real minus synthetic):

<!-- table:waist_offset -->
| Sex | Synthetic set | Matched subjects | p10 (cm) | Median (cm) | p90 (cm) |
| --- | --- | ---: | ---: | ---: | ---: |
| women | train | 1959 | -5.9 | 2.3 | 11.3 |
| women | heldout | 584 | -4.1 | 2.9 | 10.2 |
| men | train | 3999 | -6.3 | 1.0 | 8.6 |
| men | heldout | 1365 | -5.6 | 1.2 | 9.0 |
<!-- /table:waist_offset -->

### Per-measure distributions

Percentiles of the real subjects against train-v3 (v2-heldout follows). The ratio rows compare shape: waist over hip and waist over chest.

Women:

<!-- table:marginals_train_women -->
| Measure | Match | Real p1 / 5 / 50 / 95 / 99 | Synthetic p1 / 5 / 50 / 95 / 99 | Real outside synthetic min-max | Real outside synthetic p1-p99 |
| --- | --- | ---: | ---: | ---: | ---: |
| `height` | direct | 148.3 / 152.5 / 162.6 / 174.0 / 177.8 | 141.9 / 148.5 / 163.5 / 178.3 / 183.7 | 0.0% | 0.1% |
| `bmi` | direct | 18.8 / 20.3 / 25.3 / 31.7 / 34.8 | 14.9 / 16.1 / 22.8 / 35.7 / 40.5 | 0.0% | 0.1% |
| `waist_over_hip` | proxy | 0.72 / 0.75 / 0.84 / 0.95 / 0.99 | 0.75 / 0.76 / 0.79 / 0.94 / 0.98 | 2.3% | 5.9% |
| `waist_over_chest` | proxy | 0.79 / 0.82 / 0.91 / 1.00 / 1.05 | 0.65 / 0.70 / 0.86 / 1.04 / 1.12 | 0.0% | 0.1% |
| `shoulder` | direct | 32.2 / 33.5 / 36.5 / 39.6 / 40.6 | 32.1 / 33.1 / 35.6 / 38.2 / 39.0 | 0.5% | 9.4% |
| `bust` | direct | 78.4 / 82.4 / 94.0 / 109.4 / 116.0 | 70.7 / 75.9 / 93.3 / 119.0 / 126.7 | 0.0% | 0.1% |
| `waist` | proxy | 66.5 / 71.0 / 85.2 / 104.0 / 111.5 | 59.7 / 62.8 / 78.2 / 118.9 / 132.7 | 0.0% | 0.1% |
| `hip` | direct | 86.7 / 90.1 / 101.8 / 115.6 / 120.6 | 78.5 / 82.4 / 98.4 / 127.8 / 137.4 | 0.0% | 0.0% |
| `shoulder_to_bust_point` | proxy | 17.0 / 18.6 / 22.4 / 26.4 / 28.4 | 16.2 / 17.4 / 20.8 / 26.1 / 27.9 | 0.1% | 1.9% |
| `shoulder_to_waist` | proxy | 36.5 / 38.4 / 42.5 / 47.0 / 49.4 | 34.6 / 36.2 / 41.0 / 48.6 / 52.2 | 0.0% | 0.2% |
| `half_length` | proxy | 49.5 / 51.1 / 56.1 / 61.1 / 63.5 | 45.4 / 47.8 / 54.3 / 63.7 / 67.4 | 0.0% | 0.0% |
| `waist_to_knee` | proxy | 44.7 / 46.5 / 51.3 / 56.6 / 58.6 | 41.6 / 45.0 / 53.1 / 61.5 / 64.9 | 0.0% | 0.0% |
| `skirt_length` | proxy | 81.0 / 84.1 / 91.5 / 99.9 / 103.2 | 77.5 / 82.0 / 91.8 / 102.0 / 105.8 | 0.0% | 0.6% |
| `trouser_length` | proxy | 81.0 / 84.1 / 91.5 / 99.9 / 103.2 | 78.5 / 83.0 / 92.9 / 103.3 / 106.8 | 0.1% | 0.4% |
| `thigh` | direct | 49.5 / 52.7 / 61.3 / 71.1 / 75.7 | 39.1 / 43.5 / 57.8 / 75.0 / 80.2 | 0.1% | 0.3% |
| `sleeve_length` | direct | 47.8 / 49.7 / 54.2 / 59.4 / 61.1 | 41.1 / 43.4 / 49.5 / 55.4 / 58.0 | 0.9% | 10.4% |
| `sleeve_width` | proxy | 24.4 / 25.9 / 30.4 / 36.0 / 38.8 | 19.7 / 21.9 / 30.5 / 44.8 / 50.7 | 0.0% | 0.0% |
<!-- /table:marginals_train_women -->

Men:

<!-- table:marginals_train_men -->
| Measure | Match | Real p1 / 5 / 50 / 95 / 99 | Synthetic p1 / 5 / 50 / 95 / 99 | Real outside synthetic min-max | Real outside synthetic p1-p99 |
| --- | --- | ---: | ---: | ---: | ---: |
| `height` | direct | 160.2 / 164.8 / 175.5 / 187.0 / 192.7 | 156.7 / 161.7 / 176.7 / 192.1 / 198.9 | 0.0% | 0.1% |
| `bmi` | direct | 19.5 / 21.4 / 27.5 / 34.8 / 38.2 | 16.5 / 18.1 / 24.1 / 35.3 / 39.8 | 0.1% | 0.5% |
| `waist_over_hip` | proxy | 0.80 / 0.83 / 0.92 / 1.02 / 1.06 | 0.80 / 0.83 / 0.89 / 1.00 / 1.02 | 1.1% | 5.5% |
| `waist_over_chest` | proxy | 0.77 / 0.80 / 0.89 / 0.97 / 1.01 | 0.70 / 0.77 / 0.89 / 1.04 / 1.08 | 0.0% | 0.0% |
| `shoulder` | direct | 37.1 / 38.4 / 41.5 / 44.7 / 46.3 | 36.0 / 37.1 / 40.6 / 45.1 / 46.8 | 0.0% | 0.8% |
| `chest` | direct | 87.3 / 92.2 / 105.6 / 120.7 / 127.6 | 80.9 / 84.8 / 99.8 / 122.4 / 130.7 | 0.0% | 0.3% |
| `waist` | proxy | 72.5 / 76.8 / 93.7 / 113.1 / 121.4 | 67.3 / 72.0 / 87.2 / 122.7 / 132.4 | 0.0% | 0.2% |
| `top_length` | proxy | 59.8 / 61.9 / 67.2 / 72.4 / 74.8 | 62.7 / 64.9 / 70.8 / 81.6 / 90.3 | 0.7% | 7.9% |
| `thigh` | direct | 49.7 / 53.2 / 62.4 / 72.3 / 77.4 | 42.6 / 46.5 / 56.9 / 69.2 / 72.5 | 1.5% | 4.8% |
| `hip` | direct | 86.2 / 89.9 / 101.7 / 114.9 / 121.8 | 80.5 / 85.1 / 98.6 / 123.3 / 131.6 | 0.0% | 0.1% |
| `shin` | proxy | 36.6 / 37.9 / 41.8 / 46.0 / 47.9 | 38.4 / 39.7 / 43.4 / 47.8 / 49.4 | 0.6% | 8.3% |
| `waist_to_knee` | proxy | 49.3 / 51.5 / 56.5 / 61.5 / 63.9 | 44.9 / 47.8 / 56.6 / 65.3 / 68.6 | 0.0% | 0.0% |
| `trouser_length` | proxy | 87.5 / 90.2 / 98.2 / 106.7 / 110.9 | 86.4 / 90.0 / 100.0 / 110.5 / 115.6 | 0.0% | 0.7% |
| `trouser_inseam` | proxy | 67.7 / 70.2 / 77.2 / 84.9 / 88.4 | 66.9 / 70.3 / 78.8 / 87.9 / 92.2 | 0.0% | 0.9% |
| `biceps` | proxy | 28.0 / 30.3 / 35.7 / 41.8 / 44.8 | 21.7 / 24.3 / 34.3 / 46.9 / 51.4 | 0.0% | 0.0% |
| `sleeve_length` | direct | 52.3 / 54.5 / 59.2 / 64.5 / 67.0 | 47.2 / 49.2 / 55.4 / 61.7 / 64.6 | 0.1% | 4.8% |
| `neck` | proxy | 34.6 / 36.0 / 39.5 / 44.3 / 46.7 | 31.4 / 34.9 / 40.8 / 50.2 / 52.0 | 0.0% | 0.0% |
<!-- /table:marginals_train_men -->

Where the synthetic population is short of the real one on a measure that matches directly: arm length (`sleeve_length`: real median 54.2 cm against 49.5 cm synthetic for women and 59.2 against 55.4 for men; 10.4% of real women and 4.8% of real men lie above the synthetic 99th percentile), women's shoulder breadth (9.4% of real women outside the synthetic 1st to 99th percentile: the synthetic shoulders are narrower, 39.0 against 40.6 cm at p99), and men's thigh girth (synthetic p99 72.5 cm against 77.4 cm real; 4.8% above). Girths otherwise sit inside the synthetic range with room (bust, waist, hip and the arm girths: 0.0% to 0.3% outside). The proxy rows that miss are definition gaps: men's `top_length` (7.9% of real men outside) and `shin` (8.3%) read shorter on a real tape than on the mesh, by the surface-against-vertical and joint-against-landmark differences named in the map. The arm length gap is the one to chase, because it is a direct match; C tests it.

v2-heldout, women:

<!-- table:marginals_heldout_women -->
| Measure | Match | Real p1 / 5 / 50 / 95 / 99 | Synthetic p1 / 5 / 50 / 95 / 99 | Real outside synthetic min-max | Real outside synthetic p1-p99 |
| --- | --- | ---: | ---: | ---: | ---: |
| `height` | direct | 148.3 / 152.5 / 162.6 / 174.0 / 177.8 | 143.8 / 146.2 / 162.2 / 172.1 / 174.9 | 2.6% | 3.5% |
| `bmi` | direct | 18.8 / 20.3 / 25.3 / 31.7 / 34.8 | 16.2 / 17.7 / 22.9 / 34.3 / 38.6 | 0.1% | 0.2% |
| `waist_over_hip` | proxy | 0.72 / 0.75 / 0.84 / 0.95 / 0.99 | 0.75 / 0.76 / 0.80 / 0.92 / 0.98 | 6.5% | 7.8% |
| `waist_over_chest` | proxy | 0.79 / 0.82 / 0.91 / 1.00 / 1.05 | 0.71 / 0.74 / 0.86 / 1.01 / 1.10 | 0.1% | 0.2% |
| `shoulder` | direct | 32.2 / 33.5 / 36.5 / 39.6 / 40.6 | 32.7 / 33.1 / 35.6 / 37.5 / 37.6 | 28.3% | 30.6% |
| `bust` | direct | 78.4 / 82.4 / 94.0 / 109.4 / 116.0 | 77.8 / 80.4 / 94.1 / 117.1 / 120.6 | 0.7% | 1.0% |
| `waist` | proxy | 66.5 / 71.0 / 85.2 / 104.0 / 111.5 | 64.0 / 66.4 / 78.6 / 110.5 / 124.5 | 0.4% | 0.5% |
| `hip` | direct | 86.7 / 90.1 / 101.8 / 115.6 / 120.6 | 83.0 / 86.0 / 98.8 / 125.6 / 129.2 | 0.3% | 0.4% |
| `shoulder_to_bust_point` | proxy | 17.0 / 18.6 / 22.4 / 26.4 / 28.4 | 18.2 / 18.7 / 20.5 / 26.4 / 28.1 | 3.6% | 4.8% |
| `shoulder_to_waist` | proxy | 36.5 / 38.4 / 42.5 / 47.0 / 49.4 | 36.8 / 37.7 / 40.5 / 48.5 / 53.5 | 1.1% | 1.4% |
| `half_length` | proxy | 49.5 / 51.1 / 56.1 / 61.1 / 63.5 | 42.9 / 49.7 / 54.1 / 65.3 / 68.9 | 0.0% | 0.0% |
| `waist_to_knee` | proxy | 44.7 / 46.5 / 51.3 / 56.6 / 58.6 | 42.6 / 43.9 / 51.2 / 57.9 / 59.9 | 0.2% | 0.4% |
| `skirt_length` | proxy | 81.0 / 84.1 / 91.5 / 99.9 / 103.2 | 77.5 / 79.8 / 90.7 / 97.4 / 100.1 | 2.9% | 4.7% |
| `trouser_length` | proxy | 81.0 / 84.1 / 91.5 / 99.9 / 103.2 | 78.5 / 80.8 / 91.6 / 98.5 / 101.3 | 1.7% | 2.7% |
| `thigh` | direct | 49.5 / 52.7 / 61.3 / 71.1 / 75.7 | 41.8 / 46.6 / 56.9 / 78.3 / 79.2 | 0.3% | 0.4% |
| `sleeve_length` | direct | 47.8 / 49.7 / 54.2 / 59.4 / 61.1 | 42.1 / 44.6 / 49.2 / 53.6 / 55.7 | 22.6% | 30.5% |
| `sleeve_width` | proxy | 24.4 / 25.9 / 30.4 / 36.0 / 38.8 | 21.3 / 23.7 / 31.8 / 41.3 / 42.7 | 0.1% | 0.1% |
<!-- /table:marginals_heldout_women -->

v2-heldout, men:

<!-- table:marginals_heldout_men -->
| Measure | Match | Real p1 / 5 / 50 / 95 / 99 | Synthetic p1 / 5 / 50 / 95 / 99 | Real outside synthetic min-max | Real outside synthetic p1-p99 |
| --- | --- | ---: | ---: | ---: | ---: |
| `height` | direct | 160.2 / 164.8 / 175.5 / 187.0 / 192.7 | 157.1 / 164.8 / 175.5 / 195.1 / 196.6 | 0.2% | 0.5% |
| `bmi` | direct | 19.5 / 21.4 / 27.5 / 34.8 / 38.2 | 17.4 / 18.7 / 24.4 / 33.5 / 38.8 | 0.2% | 0.7% |
| `waist_over_hip` | proxy | 0.80 / 0.83 / 0.92 / 1.02 / 1.06 | 0.81 / 0.82 / 0.89 / 0.97 / 0.99 | 12.8% | 15.4% |
| `waist_over_chest` | proxy | 0.77 / 0.80 / 0.89 / 0.97 / 1.01 | 0.79 / 0.80 / 0.91 / 1.02 / 1.03 | 2.5% | 3.1% |
| `shoulder` | direct | 37.1 / 38.4 / 41.5 / 44.7 / 46.3 | 37.3 / 37.8 / 40.3 / 44.5 / 44.9 | 5.3% | 5.6% |
| `chest` | direct | 87.3 / 92.2 / 105.6 / 120.7 / 127.6 | 84.4 / 87.3 / 99.2 / 115.5 / 129.7 | 0.2% | 0.7% |
| `waist` | proxy | 72.5 / 76.8 / 93.7 / 113.1 / 121.4 | 70.4 / 73.4 / 88.8 / 118.1 / 132.0 | 0.4% | 0.5% |
| `top_length` | proxy | 59.8 / 61.9 / 67.2 / 72.4 / 74.8 | 63.5 / 66.5 / 70.1 / 84.3 / 97.0 | 7.4% | 12.9% |
| `thigh` | direct | 49.7 / 53.2 / 62.4 / 72.3 / 77.4 | 44.8 / 48.6 / 57.4 / 67.5 / 74.8 | 1.0% | 2.7% |
| `hip` | direct | 86.2 / 89.9 / 101.7 / 114.9 / 121.8 | 84.3 / 88.2 / 99.6 / 121.5 / 135.7 | 0.3% | 0.4% |
| `shin` | proxy | 36.6 / 37.9 / 41.8 / 46.0 / 47.9 | 40.8 / 41.1 / 43.8 / 46.8 / 47.3 | 35.1% | 35.1% |
| `waist_to_knee` | proxy | 49.3 / 51.5 / 56.5 / 61.5 / 63.9 | 44.7 / 48.8 / 55.2 / 65.4 / 65.9 | 0.0% | 0.1% |
| `trouser_length` | proxy | 87.5 / 90.2 / 98.2 / 106.7 / 110.9 | 86.3 / 91.9 / 98.5 / 109.4 / 112.3 | 0.5% | 1.0% |
| `trouser_inseam` | proxy | 67.7 / 70.2 / 77.2 / 84.9 / 88.4 | 68.7 / 71.6 / 78.0 / 86.1 / 88.2 | 1.9% | 2.9% |
| `biceps` | proxy | 28.0 / 30.3 / 35.7 / 41.8 / 44.8 | 23.8 / 25.6 / 35.4 / 44.3 / 46.9 | 0.0% | 0.2% |
| `sleeve_length` | direct | 52.3 / 54.5 / 59.2 / 64.5 / 67.0 | 51.0 / 51.8 / 56.3 / 62.5 / 63.1 | 11.0% | 11.5% |
| `neck` | proxy | 34.6 / 36.0 / 39.5 / 44.3 / 46.7 | 33.6 / 36.1 / 41.3 / 49.0 / 51.2 | 0.1% | 0.3% |
<!-- /table:marginals_heldout_men -->

## C. Definition check: an Anny body fitted to real tape values, taped by the estimator's code

**Sample.** 216 women and 216 men drawn from ANSUR II (seed 20261205): three height terciles by six BMI bands (cuts at the 5th, 25th, 50th, 75th and 95th percentile of BMI, so each 5% tail is a band of its own), 12 subjects per cell. The tails are over-sampled on purpose; the "Weighted MAE" column weights each subject by its cell's population share over its share of the sample. Subjects need every matched column, so no value is imputed.

**Fit.** The stature is solved exactly, as the estimator's `BodyBuilder` does. The other shape parameters (gender within its side, age, muscle, weight, proportions, and for women cup size and firmness, plus two ethnicity shares) are then fitted to the subject's matched tape values with a damped Gauss-Newton step (bounded least squares, Huber weights beyond 2.5 sigma, sigma 2.0 cm for a girth and 1.5 cm for a length, a finite-difference Jacobian updated by Broyden's rule, 10 iterations, a weak pull of 0.15 sigma towards the middle of each range to settle directions no measure sees). The mesh is measured by the estimator's own tape (`anny_fit.tape.tape_measure`) in the front-photo pose, arms 45 degrees out. Each subject is fitted from the three bodies of train-v3 nearest to the tape values and the lowest-cost fit is kept (a single start was tried first and stuck in local minima). The final body is measured once more with arms posed on its own, and that value, minus the subject's tape value, is the error. Bias is mesh minus tape: a negative figure means the mesh reads smaller than the tape.

**Three runs.** `all_matched` fits every matched measure of the template in the parameter ranges the estimator is trained on (`benchmark/synth/generate.py` `TRAIN`: gender 0.9 to 1.0 for women and 0.0 to 0.1 for men). Its error is the definition gap plus what the Anny shape space cannot do at those ranges plus ANSUR's own measuring error (under 1 cm, above). `direct_only` fits only the five direct measures and holds the eight proxies out, so a proxy's error there is what a body that matches the five direct measures does to it, and tests the proxy definitions without fitting to them. `all_matched_wide` repeats `all_matched` with the wider ranges `BodyBuilder` allows (gender 0.5 to 1.0 and 0.0 to 0.5, age, muscle and proportions 0 to 1), to see whether the training ranges are what caps the fit.

Summary of the runs (fits at a range limit exclude the ethnicity corners, which are normal fits; "fixed against own arm pose" compares the same body taped in the capture pose and in its own pose, largest gap over the template's measures per subject):

<!-- table:fit_summary -->
| Run | Sex | Subjects fitted | Tape failed | Fits with a shape parameter at its range limit (ethnicity corners excluded) | Most often at a limit (share of fits) | Seconds per fit | Fixed against own arm pose, largest gap per subject: median / max (cm) |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| all_matched | women | 216 | 0 | 93.5% | gender 78%, firmness 58%, proportions 21% | 23.1 | 0.04 / 1.34 |
| all_matched | men | 216 | 0 | 76.9% | gender 75%, proportions 15%, age 3% | 15.0 | 0.05 / 0.30 |
| direct_only | women | 216 | 0 | 84.3% | gender 56%, cupsize 48%, proportions 45% | 5.7 | 0.05 / 1.68 |
| direct_only | men | 216 | 10 | 47.2% | gender 40%, weight 10%, muscle 9% | 5.3 | 0.12 / 0.51 |
| all_matched_wide | women | 216 | 0 | 77.8% | firmness 57%, gender 32%, proportions 14% | 37.2 | 0.05 / 0.94 |
| all_matched_wide | men | 216 | 0 | 43.1% | gender 28%, proportions 17%, muscle 2% | 14.1 | 0.06 / 0.36 |
<!-- /table:fit_summary -->

The 10 men missing from `direct_only` are the heaviest of the sample (BMI 32 to 41): the single start taken from the training set was a body the tape returned no value for (the cost is the same sentinel on every evaluation), so the fit never began. Nothing in `all_matched`, with three starts, failed. The cause is not diagnosed here; it is in the findings below.

**Fitted to every matched measure (`all_matched`).** Women:

<!-- table:fit_all_matched_women -->
| Measure | Match | Fitted to | n | MAE (cm) | p90 (cm) | Bias (cm) | SD (cm) | Weighted MAE | Within target | Tape SD (cm) |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | direct | yes | 216 | 1.20 | 2.38 | -0.58 | 1.37 | 1.19 | 67.1% | 1.9 |
| `bust` | direct | yes | 216 | 1.45 | 3.11 | +0.78 | 1.82 | 1.40 | 75.0% | 10.5 |
| `waist` | proxy | yes | 216 | 1.49 | 2.88 | -0.47 | 1.88 | 1.52 | 71.8% | 12.6 |
| `hip` | direct | yes | 216 | 1.98 | 3.95 | +1.18 | 2.36 | 1.95 | 59.7% | 9.6 |
| `shoulder_to_bust_point` | proxy | yes | 216 | 1.16 | 2.64 | -0.12 | 1.59 | 1.09 | 74.5% | 2.5 |
| `shoulder_to_waist` | proxy | yes | 216 | 1.36 | 2.67 | -0.22 | 1.66 | 1.38 | 59.7% | 2.9 |
| `half_length` | proxy | yes | 216 | 1.31 | 2.54 | -0.54 | 1.60 | 1.16 | 63.9% | 3.1 |
| `waist_to_knee` | proxy | yes | 216 | 1.10 | 2.32 | +0.68 | 1.16 | 1.08 | 77.3% | 3.3 |
| `skirt_length` | proxy | yes | 216 | 0.85 | 1.93 | +0.08 | 1.13 | 0.80 | 82.4% | 5.0 |
| `trouser_length` | proxy | yes | 216 | 1.16 | 2.14 | +0.95 | 1.09 | 1.12 | 72.7% | 5.0 |
| `thigh` | direct | yes | 216 | 1.56 | 3.21 | -1.35 | 1.38 | 1.52 | 72.2% | 7.1 |
| `sleeve_length` | direct | yes | 216 | 3.67 | 5.83 | -3.67 | 1.69 | 3.65 | 9.7% | 3.0 |
| `sleeve_width` | proxy | yes | 216 | 1.14 | 2.49 | -0.08 | 1.45 | 1.10 | 84.3% | 3.8 |
<!-- /table:fit_all_matched_women -->

Men:

<!-- table:fit_all_matched_men -->
| Measure | Match | Fitted to | n | MAE (cm) | p90 (cm) | Bias (cm) | SD (cm) | Weighted MAE | Within target | Tape SD (cm) |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | direct | yes | 216 | 1.19 | 2.34 | -0.00 | 1.45 | 1.15 | 71.3% | 2.1 |
| `chest` | direct | yes | 216 | 1.78 | 4.00 | -1.28 | 2.01 | 1.76 | 68.5% | 11.1 |
| `waist` | proxy | yes | 216 | 1.54 | 3.04 | +0.78 | 1.93 | 1.44 | 74.5% | 13.4 |
| `top_length` | proxy | yes | 216 | 1.93 | 3.80 | +1.63 | 1.94 | 1.80 | 47.7% | 3.4 |
| `thigh` | direct | yes | 216 | 3.49 | 7.46 | -3.28 | 3.13 | 3.28 | 35.6% | 7.7 |
| `hip` | direct | yes | 216 | 1.89 | 3.91 | +0.71 | 2.36 | 1.93 | 62.0% | 9.6 |
| `shin` | proxy | yes | 216 | 1.55 | 2.97 | +1.21 | 1.49 | 1.45 | 54.6% | 2.6 |
| `waist_to_knee` | proxy | yes | 216 | 1.31 | 2.77 | -0.72 | 1.60 | 1.31 | 66.2% | 3.1 |
| `trouser_length` | proxy | yes | 216 | 1.44 | 3.06 | +0.45 | 1.75 | 1.45 | 62.0% | 5.1 |
| `trouser_inseam` | proxy | yes | 216 | 1.72 | 3.63 | +1.12 | 1.83 | 1.70 | 52.3% | 4.6 |
| `biceps` | proxy | yes | 216 | 1.80 | 3.70 | +0.68 | 2.19 | 1.76 | 63.4% | 4.5 |
| `sleeve_length` | direct | yes | 216 | 3.12 | 5.86 | -3.01 | 1.93 | 3.05 | 19.4% | 3.0 |
| `neck` | proxy | yes | 216 | 1.70 | 3.21 | +1.42 | 1.44 | 1.70 | 68.1% | 3.2 |
<!-- /table:fit_all_matched_men -->

"Within target" is the share of subjects whose error is at or under the 2.0 cm (girth) or 1.5 cm (length) target; the table's MAE is the mean absolute error. "Tape SD" is the spread of the real values, to see how much of it the fit removes.

What the numbers say.

- **Most of the template is within reach of the mesh.** Fitted to the tape, 12 of 13 women's measures and 8 of 13 men's have a mean error at or under target. Women miss only the arm (`sleeve_length`, 3.67 cm against 1.5). Men miss five: `sleeve_length` (3.12), `thigh` (3.49 against 2.0), `top_length` (1.93), `trouser_inseam` (1.72) and `shin` (1.55 against 1.5). Where the mean passes, a quarter to 40% of subjects can still be beyond target: women's hip has 59.7% within it and `shoulder_to_waist` 59.7%.
- **The arm is the largest gap, and it is not the landmark.** The mesh's arm reads 3.7 cm (women) and 3.0 cm (men) short of the tape even when fitted to it, and 1.8 and 2.2 cm short when only the five direct measures compete. ANSUR's own segments, acromion to elbow plus elbow to wrist, sum to 55.3 cm (women) and 60.3 cm (men) against a sleeve outseam of 54.4 and 59.3 (the sleeve outseam is the shorter, by 0.9 and 1.0 cm), so the dataset is self-consistent and the landmark path does not explain a 3 to 4 cm gap. The mesh ends at the wrist joint and ANSUR at the stylion, which may account for up to about a centimetre that this data cannot size. The rest is proportion: Anny's arms are short for their stature (B: real median 54.2 cm against 49.5 cm in the training set for women, 59.2 against 55.4 for men), and a length parameter that also moves the legs and trunk cannot lengthen them without breaking the other lengths.
- **Men's thigh is too thin.** Bias -3.28 cm and MAE 3.49 in the trained ranges, 2.71 with the wider ranges, 2.29 when only the direct measures compete; Black men are further off (-6.13 cm, n = 26, below). Women's thigh is 1.35 cm short. The mesh tape takes the girth 5 cm below the crotch, square to the thigh; ANSUR takes it at the gluteal furrow, higher on the thigh where the girth is larger. Part is that definition and part is the shape space (men's thigh girth in train-v3 stops at 72.5 cm at the 99th percentile against 77.4 cm real).
- **The proxy lengths carry biases of about one centimetre, with signs that change with the measure.** Women: `waist_to_knee` +0.68, `trouser_length` +0.95. Men: `top_length` +1.63, `shin` +1.21, `trouser_inseam` +1.12, `waist_to_knee` -0.72. The mesh takes front lengths along the surface and ANSUR takes a vertical drop between two landmark heights, and the mesh knee and ankle are joint centres where ANSUR's are bone landmarks; no single offset removes them, which is why they stay proxies.
- **Fitting all measures at once costs about a centimetre on the girths.** Women's bust is 0.61 cm when only the five direct measures are fitted and 1.45 when every measure competes, hip 0.78 against 1.98 and thigh 0.67 against 1.56. The shape space cannot give a real body's lengths and girths together; real bodies are off the manifold the training set samples, and the training truth, being read off the mesh itself, never shows the conflict.
- **The mesh pose is not the problem.** The same body taped in the capture pose and in its own pose differs by a median 0.04 to 0.12 cm (largest 1.7 cm, women's `direct_only`).

Against the guess from height, for the measures the fit was told:

<!-- table:fit_vs_prior -->
| Sex | Measure | Fitted to every matched measure, MAE | Height only, MAE | Height and weight, MAE | Fitted minus height only |
| --- | --- | ---: | ---: | ---: | ---: |
| women | `shoulder` | 1.20 | 1.18 | 1.15 | +0.02 |
| women | `bust` | 1.45 | 6.42 | 3.39 | -4.97 |
| women | `waist` | 1.49 | 7.79 | 3.84 | -6.29 |
| women | `hip` | 1.98 | 5.60 | 2.33 | -3.62 |
| women | `shoulder_to_bust_point` | 1.16 | 1.80 | 1.76 | -0.64 |
| women | `shoulder_to_waist` | 1.36 | 1.80 | 1.65 | -0.44 |
| women | `half_length` | 1.31 | 1.82 | 1.81 | -0.50 |
| women | `waist_to_knee` | 1.10 | 1.56 | 1.46 | -0.46 |
| women | `skirt_length` | 0.85 | 1.72 | 1.66 | -0.87 |
| women | `trouser_length` | 1.16 | 1.72 | 1.66 | -0.56 |
| women | `thigh` | 1.56 | 4.21 | 1.79 | -2.65 |
| women | `sleeve_length` | 3.67 | 1.43 | 1.42 | +2.24 |
| women | `sleeve_width` | 1.14 | 2.35 | 1.12 | -1.21 |
| men | `shoulder` | 1.19 | 1.27 | 1.14 | -0.08 |
| men | `chest` | 1.78 | 6.83 | 2.56 | -5.05 |
| men | `waist` | 1.54 | 8.90 | 3.52 | -7.37 |
| men | `top_length` | 1.93 | 1.79 | 1.67 | +0.14 |
| men | `thigh` | 3.49 | 4.44 | 1.77 | -0.95 |
| men | `hip` | 1.89 | 5.74 | 2.06 | -3.85 |
| men | `shin` | 1.55 | 1.12 | 1.11 | +0.44 |
| men | `waist_to_knee` | 1.31 | 1.47 | 1.39 | -0.16 |
| men | `trouser_length` | 1.44 | 1.79 | 1.69 | -0.34 |
| men | `trouser_inseam` | 1.72 | 1.94 | 1.89 | -0.22 |
| men | `biceps` | 1.80 | 2.68 | 1.46 | -0.88 |
| men | `sleeve_length` | 3.12 | 1.45 | 1.45 | +1.67 |
| men | `neck` | 1.70 | 2.00 | 1.17 | -0.31 |
<!-- /table:fit_vs_prior -->

A fit that has been given the answer should beat a guess from height. It does on every girth (by 3.6 to 7.4 cm on bust or chest, waist and hip), but not on `sleeve_length` (worse by 2.2 cm women, 1.7 men), men's `shin` (+0.44), `top_length` (+0.14) or either `shoulder` (tie); on those the mesh is no better than height alone, whatever the photo shows. For the girths the typed-weight guess of D (1.8 to 3.8 cm) is the number to beat.

**Held out: the proxy definitions without fitting to them (`direct_only`).** The five direct measures are fitted and the eight proxies read off the resulting body:

<!-- table:fit_heldout -->
| Sex | Measure | Match | Bias (cm) | SD (cm) | MAE (cm) | p90 (cm) | MAE when fitted to every matched measure |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: |
| women | `waist` | proxy | -4.17 | 7.12 | 6.33 | 14.02 | 1.49 |
| women | `shoulder_to_bust_point` | proxy | -2.71 | 3.04 | 3.44 | 6.55 | 1.16 |
| women | `shoulder_to_waist` | proxy | -3.18 | 3.47 | 4.12 | 7.28 | 1.36 |
| women | `half_length` | proxy | -3.08 | 5.09 | 5.09 | 8.93 | 1.31 |
| women | `waist_to_knee` | proxy | +2.51 | 2.80 | 3.12 | 6.21 | 1.10 |
| women | `skirt_length` | proxy | +1.13 | 2.04 | 1.92 | 3.79 | 0.85 |
| women | `trouser_length` | proxy | +2.39 | 2.02 | 2.67 | 4.83 | 1.16 |
| women | `sleeve_width` | proxy | +4.75 | 4.68 | 5.17 | 11.88 | 1.14 |
| men | `waist` | proxy | -2.17 | 6.00 | 5.00 | 10.50 | 1.54 |
| men | `top_length` | proxy | +3.34 | 3.64 | 3.96 | 7.83 | 1.93 |
| men | `shin` | proxy | +2.72 | 2.53 | 3.09 | 5.72 | 1.55 |
| men | `waist_to_knee` | proxy | -2.35 | 3.23 | 3.28 | 6.50 | 1.31 |
| men | `trouser_length` | proxy | +0.54 | 2.44 | 1.96 | 3.77 | 1.44 |
| men | `trouser_inseam` | proxy | +1.36 | 2.94 | 2.59 | 5.34 | 1.72 |
| men | `biceps` | proxy | +5.03 | 5.11 | 5.91 | 11.89 | 1.80 |
| men | `neck` | proxy | +5.13 | 3.40 | 5.24 | 9.67 | 1.70 |
<!-- /table:fit_heldout -->

The held-out errors are large (5.0 to 6.3 cm) on every girth that the five direct measures do not fix: waist (6.33 cm women, 5.00 men), arm girth (5.17 `sleeve_width`, 5.91 `biceps`) and men's neck (5.24), with SDs near the bias. A body that matches chest, hip, thigh, shoulder and arm does not predict its waist or arm to within 5 cm, as people do not; a photo has to see them. The signs are not read as definition gaps, since they mix the definition with what the other measures force; the definition gaps are the all-matched biases above. The lengths held out are 1.9 to 5.1 cm off, against 0.85 to 1.9 once fitted: the mesh does not get its trunk and leg lengths from height alone, so the photo estimator must read them too.

**Wider parameter ranges.**

<!-- table:fit_wide -->
| Sex | Measure | MAE, trained ranges | MAE, wide ranges | p90, trained | p90, wide |
| --- | --- | ---: | ---: | ---: | ---: |
| women | `shoulder` | 1.20 | 1.18 | 2.38 | 2.36 |
| women | `bust` | 1.45 | 1.40 | 3.11 | 3.05 |
| women | `waist` | 1.49 | 1.20 | 2.88 | 2.33 |
| women | `hip` | 1.98 | 1.40 | 3.95 | 2.78 |
| women | `shoulder_to_bust_point` | 1.16 | 1.11 | 2.64 | 2.65 |
| women | `shoulder_to_waist` | 1.36 | 1.47 | 2.67 | 3.06 |
| women | `half_length` | 1.31 | 1.28 | 2.54 | 2.68 |
| women | `waist_to_knee` | 1.10 | 0.95 | 2.32 | 1.98 |
| women | `skirt_length` | 0.85 | 0.84 | 1.93 | 1.90 |
| women | `trouser_length` | 1.16 | 1.00 | 2.14 | 1.92 |
| women | `thigh` | 1.56 | 1.79 | 3.21 | 3.61 |
| women | `sleeve_length` | 3.67 | 3.35 | 5.83 | 5.57 |
| women | `sleeve_width` | 1.14 | 1.19 | 2.49 | 2.53 |
| men | `shoulder` | 1.19 | 1.13 | 2.34 | 2.29 |
| men | `chest` | 1.78 | 1.78 | 4.00 | 4.00 |
| men | `waist` | 1.54 | 1.29 | 3.04 | 2.56 |
| men | `top_length` | 1.93 | 1.75 | 3.80 | 3.44 |
| men | `thigh` | 3.49 | 2.71 | 7.46 | 6.06 |
| men | `hip` | 1.89 | 2.00 | 3.91 | 4.12 |
| men | `shin` | 1.55 | 1.68 | 2.97 | 3.31 |
| men | `waist_to_knee` | 1.31 | 1.21 | 2.77 | 2.55 |
| men | `trouser_length` | 1.44 | 1.43 | 3.06 | 3.22 |
| men | `trouser_inseam` | 1.72 | 1.74 | 3.63 | 3.51 |
| men | `biceps` | 1.80 | 1.68 | 3.70 | 3.40 |
| men | `sleeve_length` | 3.12 | 3.20 | 5.86 | 5.47 |
| men | `neck` | 1.70 | 1.40 | 3.21 | 2.95 |
<!-- /table:fit_wide -->

Widening the ranges (the weight range is already full in training) gives hip 1.98 to 1.40 cm (p90 3.95 to 2.78), waist 1.49 to 1.20, men's thigh 3.49 to 2.71 and men's neck 1.70 to 1.40, and moves no other measure by more than 0.35 cm; the sleeve stays at 3.35 and 3.20 cm. The trained gender range limits 78% of women's fits and 75% of men's (it is the parameter most often at a limit; 32% and 28% with the wide range). So the training ranges are part of the cap on hip, waist and men's thigh, and have nothing to do with the arm.

**Black subjects (DODRace 2).** Women n = 73 (others 143), men n = 26 (others 190); bias is mesh minus tape:

<!-- table:fit_race -->
| Sex | Measure | Black subjects | Bias (cm) | MAE (cm) | Other subjects | Bias (cm) | MAE (cm) |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| women | `shoulder` | 73 | -0.81 | 1.29 | 143 | -0.46 | 1.16 |
| women | `bust` | 73 | +0.81 | 1.65 | 143 | +0.76 | 1.34 |
| women | `waist` | 73 | -0.51 | 1.63 | 143 | -0.45 | 1.43 |
| women | `hip` | 73 | +1.30 | 2.28 | 143 | +1.13 | 1.83 |
| women | `shoulder_to_bust_point` | 73 | -0.17 | 1.11 | 143 | -0.09 | 1.18 |
| women | `shoulder_to_waist` | 73 | -0.53 | 1.41 | 143 | -0.07 | 1.33 |
| women | `half_length` | 73 | -0.16 | 1.24 | 143 | -0.74 | 1.35 |
| women | `waist_to_knee` | 73 | +1.03 | 1.22 | 143 | +0.51 | 1.04 |
| women | `skirt_length` | 73 | -0.27 | 1.00 | 143 | +0.25 | 0.78 |
| women | `trouser_length` | 73 | +0.65 | 1.08 | 143 | +1.11 | 1.21 |
| women | `thigh` | 73 | -1.24 | 1.46 | 143 | -1.41 | 1.60 |
| women | `sleeve_length` | 73 | -4.12 | 4.12 | 143 | -3.43 | 3.43 |
| women | `sleeve_width` | 73 | -0.20 | 1.31 | 143 | -0.02 | 1.05 |
| men | `shoulder` | 26 | -0.15 | 1.52 | 190 | +0.02 | 1.14 |
| men | `chest` | 26 | -0.39 | 1.30 | 190 | -1.40 | 1.85 |
| men | `waist` | 26 | +2.08 | 2.26 | 190 | +0.61 | 1.44 |
| men | `top_length` | 26 | +2.83 | 2.84 | 190 | +1.46 | 1.81 |
| men | `thigh` | 26 | -6.13 | 6.13 | 190 | -2.90 | 3.13 |
| men | `hip` | 26 | -1.78 | 2.08 | 190 | +1.06 | 1.86 |
| men | `shin` | 26 | +0.34 | 1.54 | 190 | +1.33 | 1.56 |
| men | `waist_to_knee` | 26 | -1.07 | 1.61 | 190 | -0.67 | 1.27 |
| men | `trouser_length` | 26 | -0.82 | 1.54 | 190 | +0.63 | 1.43 |
| men | `trouser_inseam` | 26 | -0.54 | 1.72 | 190 | +1.35 | 1.72 |
| men | `biceps` | 26 | +0.79 | 1.96 | 190 | +0.67 | 1.78 |
| men | `sleeve_length` | 26 | -4.04 | 4.04 | 190 | -2.87 | 2.99 |
| men | `neck` | 26 | +1.54 | 1.81 | 190 | +1.40 | 1.68 |
<!-- /table:fit_race -->

Women are fitted about as well as the rest (hip +1.30 against +1.13, sleeve -4.12 against -3.43, MAE within 0.7 cm everywhere). Black men are not: thigh -6.13 cm against -2.90, waist +2.08 against +0.61, `top_length` +2.83 against +1.46, hip -1.78 against +1.06. Larger thighs, a shorter trunk and a smaller waist are what the height-only prior found in D, so the fit does not carry the African share far enough to reproduce them. With 26 men the figures are indicative, not settled.

<details>
<summary>Tables of the other two runs</summary>

`direct_only`, women:

<!-- table:fit_direct_only_women -->
| Measure | Match | Fitted to | n | MAE (cm) | p90 (cm) | Bias (cm) | SD (cm) | Weighted MAE | Within target | Tape SD (cm) |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | direct | yes | 216 | 1.26 | 2.66 | -1.05 | 1.22 | 1.32 | 63.0% | 1.9 |
| `bust` | direct | yes | 216 | 0.61 | 1.60 | +0.40 | 0.88 | 0.54 | 93.1% | 10.5 |
| `waist` | proxy | no | 216 | 6.33 | 14.02 | -4.17 | 7.12 | 6.10 | 22.2% | 12.6 |
| `hip` | direct | yes | 216 | 0.78 | 1.82 | -0.51 | 0.97 | 0.81 | 92.6% | 9.6 |
| `shoulder_to_bust_point` | proxy | no | 216 | 3.44 | 6.55 | -2.71 | 3.04 | 3.43 | 19.9% | 2.5 |
| `shoulder_to_waist` | proxy | no | 216 | 4.12 | 7.28 | -3.18 | 3.47 | 4.15 | 13.4% | 2.9 |
| `half_length` | proxy | no | 216 | 5.09 | 8.93 | -3.08 | 5.09 | 4.77 | 12.5% | 3.1 |
| `waist_to_knee` | proxy | no | 216 | 3.12 | 6.21 | +2.51 | 2.80 | 3.25 | 27.8% | 3.3 |
| `skirt_length` | proxy | no | 216 | 1.92 | 3.79 | +1.13 | 2.04 | 1.95 | 42.6% | 5.0 |
| `trouser_length` | proxy | no | 216 | 2.67 | 4.83 | +2.39 | 2.02 | 2.74 | 27.3% | 5.0 |
| `thigh` | direct | yes | 216 | 0.67 | 1.48 | +0.15 | 0.88 | 0.67 | 98.1% | 7.1 |
| `sleeve_length` | direct | yes | 216 | 1.78 | 3.98 | -1.76 | 1.63 | 1.60 | 55.6% | 3.0 |
| `sleeve_width` | proxy | no | 216 | 5.17 | 11.88 | +4.75 | 4.68 | 5.38 | 31.0% | 3.8 |
<!-- /table:fit_direct_only_women -->

`direct_only`, men:

<!-- table:fit_direct_only_men -->
| Measure | Match | Fitted to | n | MAE (cm) | p90 (cm) | Bias (cm) | SD (cm) | Weighted MAE | Within target | Tape SD (cm) |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | direct | yes | 206 | 0.80 | 1.76 | -0.30 | 1.07 | 0.74 | 86.4% | 2.1 |
| `chest` | direct | yes | 206 | 1.43 | 3.77 | +0.10 | 2.29 | 1.26 | 78.6% | 11.1 |
| `waist` | proxy | no | 206 | 5.00 | 10.50 | -2.17 | 6.00 | 4.85 | 26.7% | 13.4 |
| `top_length` | proxy | no | 206 | 3.96 | 7.83 | +3.34 | 3.64 | 3.74 | 23.8% | 3.4 |
| `thigh` | direct | yes | 206 | 2.29 | 5.38 | -1.38 | 3.05 | 1.92 | 63.6% | 7.7 |
| `hip` | direct | yes | 206 | 1.01 | 2.75 | +0.04 | 1.56 | 0.82 | 83.0% | 9.6 |
| `shin` | proxy | no | 206 | 3.09 | 5.72 | +2.72 | 2.53 | 3.09 | 26.2% | 2.6 |
| `waist_to_knee` | proxy | no | 206 | 3.28 | 6.50 | -2.35 | 3.23 | 3.32 | 26.7% | 3.1 |
| `trouser_length` | proxy | no | 206 | 1.96 | 3.77 | +0.54 | 2.44 | 1.85 | 47.1% | 5.1 |
| `trouser_inseam` | proxy | no | 206 | 2.59 | 5.34 | +1.36 | 2.94 | 2.55 | 31.1% | 4.6 |
| `biceps` | proxy | no | 206 | 5.91 | 11.89 | +5.03 | 5.11 | 6.36 | 21.8% | 4.5 |
| `sleeve_length` | direct | yes | 206 | 2.37 | 4.74 | -2.19 | 1.96 | 2.19 | 37.9% | 3.0 |
| `neck` | proxy | no | 206 | 5.24 | 9.67 | +5.13 | 3.40 | 5.98 | 18.4% | 3.2 |
<!-- /table:fit_direct_only_men -->

`all_matched_wide`, women:

<!-- table:fit_all_matched_wide_women -->
| Measure | Match | Fitted to | n | MAE (cm) | p90 (cm) | Bias (cm) | SD (cm) | Weighted MAE | Within target | Tape SD (cm) |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | direct | yes | 216 | 1.18 | 2.36 | -0.25 | 1.43 | 1.19 | 68.1% | 1.9 |
| `bust` | direct | yes | 216 | 1.40 | 3.05 | +0.61 | 1.87 | 1.37 | 77.3% | 10.5 |
| `waist` | proxy | yes | 216 | 1.20 | 2.33 | -0.01 | 1.54 | 1.17 | 82.4% | 12.6 |
| `hip` | direct | yes | 216 | 1.40 | 2.78 | +0.43 | 1.88 | 1.37 | 77.8% | 9.6 |
| `shoulder_to_bust_point` | proxy | yes | 216 | 1.11 | 2.65 | +0.02 | 1.51 | 1.05 | 74.5% | 2.5 |
| `shoulder_to_waist` | proxy | yes | 216 | 1.47 | 3.06 | -0.35 | 1.80 | 1.49 | 59.3% | 2.9 |
| `half_length` | proxy | yes | 216 | 1.28 | 2.68 | -0.41 | 1.59 | 1.10 | 69.9% | 3.1 |
| `waist_to_knee` | proxy | yes | 216 | 0.95 | 1.98 | +0.49 | 1.14 | 0.95 | 80.1% | 3.3 |
| `skirt_length` | proxy | yes | 216 | 0.84 | 1.90 | -0.11 | 1.13 | 0.74 | 84.3% | 5.0 |
| `trouser_length` | proxy | yes | 216 | 1.00 | 1.92 | +0.71 | 1.09 | 0.93 | 83.3% | 5.0 |
| `thigh` | direct | yes | 216 | 1.79 | 3.61 | -1.62 | 1.52 | 1.76 | 63.9% | 7.1 |
| `sleeve_length` | direct | yes | 216 | 3.35 | 5.57 | -3.33 | 1.61 | 3.36 | 9.7% | 3.0 |
| `sleeve_width` | proxy | yes | 216 | 1.19 | 2.53 | +0.62 | 1.35 | 1.21 | 81.9% | 3.8 |
<!-- /table:fit_all_matched_wide_women -->

`all_matched_wide`, men:

<!-- table:fit_all_matched_wide_men -->
| Measure | Match | Fitted to | n | MAE (cm) | p90 (cm) | Bias (cm) | SD (cm) | Weighted MAE | Within target | Tape SD (cm) |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | direct | yes | 216 | 1.13 | 2.29 | -0.32 | 1.38 | 1.08 | 72.7% | 2.1 |
| `chest` | direct | yes | 216 | 1.78 | 4.00 | -1.32 | 2.00 | 1.74 | 65.3% | 11.1 |
| `waist` | proxy | yes | 216 | 1.29 | 2.56 | +0.23 | 1.75 | 1.19 | 80.1% | 13.4 |
| `top_length` | proxy | yes | 216 | 1.75 | 3.44 | +1.38 | 2.00 | 1.60 | 50.9% | 3.4 |
| `thigh` | direct | yes | 216 | 2.71 | 6.06 | -2.29 | 2.93 | 2.48 | 50.9% | 7.7 |
| `hip` | direct | yes | 216 | 2.00 | 4.12 | +1.42 | 2.07 | 1.98 | 62.0% | 9.6 |
| `shin` | proxy | yes | 216 | 1.68 | 3.31 | +1.47 | 1.44 | 1.58 | 51.4% | 2.6 |
| `waist_to_knee` | proxy | yes | 216 | 1.21 | 2.55 | -0.53 | 1.54 | 1.16 | 72.2% | 3.1 |
| `trouser_length` | proxy | yes | 216 | 1.43 | 3.22 | +0.88 | 1.62 | 1.38 | 62.0% | 5.1 |
| `trouser_inseam` | proxy | yes | 216 | 1.74 | 3.51 | +1.31 | 1.73 | 1.73 | 49.1% | 4.6 |
| `biceps` | proxy | yes | 216 | 1.68 | 3.40 | +0.60 | 2.06 | 1.65 | 70.4% | 4.5 |
| `sleeve_length` | direct | yes | 216 | 3.20 | 5.47 | -3.13 | 1.87 | 3.17 | 19.9% | 3.0 |
| `neck` | proxy | yes | 216 | 1.40 | 2.95 | +0.95 | 1.45 | 1.37 | 77.3% | 3.2 |
<!-- /table:fit_all_matched_wide_men -->

</details>

## D. Prior baseline: what height and sex alone predict

Each matched measure is predicted by least squares per sex from height (and from height and weight, and from height and weight with squares), and every subject is predicted by a model fitted on the other four folds of a 5-fold split (seed 20261205), so the error is on people the model never saw. The estimator is given a typed height and no weight. The same models fitted on train-v3 and scored on the 64 v2-heldout subjects give the "same prior on synthetic" column, which shows how much easier or harder the synthetic bodies are to guess than real ones. The estimator's synthetic errors are the 4 Dec round 3 pass of `anny_fit_v1` on v2-heldout (`results_r3_heldout_exact` and `results_r3_heldout_typed`, 63 of 64 subjects scored): median 0.66 cm on circumferences and 0.37 cm on lengths at exact height, 0.71 and 0.56 typed (the L6 ledger row quotes 0.66 and 0.37 exact and 0.70 and 0.52 typed, from the pass before; round 7 is being edited as this is written and is not in these numbers). "MAE" is the mean absolute error in cm, "p90" the 90th percentile of the absolute error.

<!-- table:prior_n -->
| Sex | Subjects with every column | Of them Black (DODRace 2) |
| --- | ---: | ---: |
| women | 1986 | 656 |
| men | 4082 | 642 |
<!-- /table:prior_n -->

Women:

<!-- table:prior_women -->
| Measure | Match | Tape SD (cm) | Sex only MAE | Height MAE | Height p90 | Height and weight MAE | Height and weight p90 | Same prior on synthetic MAE | Estimator, synthetic, exact height MAE | Estimator, synthetic, typed height MAE | Target MAE |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | direct | 1.8 | 1.45 | 1.18 | 2.47 | 1.15 | 2.44 | 0.67 | 0.25 | 0.28 | 1.5 |
| `bust` | direct | 8.3 | 6.61 | 6.42 | 12.95 | 3.39 | 7.00 | 9.55 | 0.90 | 0.91 | 2.0 |
| `waist` | proxy | 10.0 | 7.99 | 7.79 | 15.92 | 3.84 | 7.91 | 13.38 | 0.83 | 0.90 | 2.0 |
| `hip` | direct | 7.6 | 6.03 | 5.60 | 11.46 | 2.33 | 4.73 | 10.65 | 0.78 | 0.84 | 2.0 |
| `shoulder_to_bust_point` | proxy | 2.4 | 1.91 | 1.80 | 3.69 | 1.76 | 3.58 | 1.83 | 0.42 | 0.45 | 1.5 |
| `shoulder_to_waist` | proxy | 2.6 | 2.09 | 1.80 | 3.68 | 1.65 | 3.45 | 2.81 | 0.42 | 0.42 | 1.5 |
| `half_length` | proxy | 3.1 | 2.46 | 1.82 | 3.81 | 1.81 | 3.79 | 3.39 | 0.55 | 0.62 | 1.5 |
| `waist_to_knee` | proxy | 3.1 | 2.46 | 1.56 | 3.20 | 1.46 | 2.99 | 1.84 | 0.33 | 0.57 | 1.5 |
| `skirt_length` | proxy | 4.8 | 3.85 | 1.72 | 3.56 | 1.66 | 3.42 | 0.84 | 0.24 | 0.68 | 1.5 |
| `trouser_length` | proxy | 4.8 | 3.85 | 1.72 | 3.56 | 1.66 | 3.42 | 0.77 | 0.25 | 0.61 | 1.5 |
| `thigh` | direct | 5.6 | 4.42 | 4.21 | 8.61 | 1.79 | 3.77 | 7.27 | 0.49 | 0.53 | 2.0 |
| `sleeve_length` | direct | 2.9 | 2.32 | 1.43 | 2.90 | 1.42 | 2.89 | 0.95 | 0.26 | 0.39 | 1.5 |
| `sleeve_width` | proxy | 3.1 | 2.42 | 2.35 | 4.88 | 1.12 | 2.25 | 5.08 | 0.41 | 0.49 | 2.0 |
<!-- /table:prior_women -->

Men:

<!-- table:prior_men -->
| Measure | Match | Tape SD (cm) | Sex only MAE | Height MAE | Height p90 | Height and weight MAE | Height and weight p90 | Same prior on synthetic MAE | Estimator, synthetic, exact height MAE | Estimator, synthetic, typed height MAE | Target MAE |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | direct | 1.9 | 1.50 | 1.27 | 2.67 | 1.14 | 2.39 | 1.36 | 0.25 | 0.28 | 1.5 |
| `chest` | direct | 8.7 | 7.03 | 6.83 | 13.95 | 2.56 | 5.30 | 8.84 | 0.74 | 0.91 | 2.0 |
| `waist` | proxy | 11.2 | 9.07 | 8.90 | 17.52 | 3.52 | 7.26 | 11.08 | 0.83 | 0.90 | 2.0 |
| `top_length` | proxy | 3.2 | 2.54 | 1.79 | 3.77 | 1.67 | 3.53 | 2.54 | 1.04 | 1.10 | 1.5 |
| `thigh` | direct | 5.8 | 4.60 | 4.44 | 9.35 | 1.77 | 3.69 | 5.42 | 0.49 | 0.53 | 2.0 |
| `hip` | direct | 7.7 | 6.09 | 5.74 | 11.80 | 2.06 | 4.37 | 7.80 | 0.78 | 0.84 | 2.0 |
| `shin` | proxy | 2.5 | 1.95 | 1.12 | 2.29 | 1.11 | 2.28 | 1.09 | 0.30 | 0.34 | 1.5 |
| `waist_to_knee` | proxy | 3.1 | 2.47 | 1.47 | 3.07 | 1.39 | 2.93 | 1.53 | 0.33 | 0.57 | 1.5 |
| `trouser_length` | proxy | 5.0 | 4.00 | 1.79 | 3.71 | 1.69 | 3.53 | 0.75 | 0.25 | 0.61 | 1.5 |
| `trouser_inseam` | proxy | 4.5 | 3.56 | 1.94 | 4.05 | 1.89 | 3.92 | 1.00 | 0.29 | 0.49 | 1.5 |
| `biceps` | proxy | 3.5 | 2.74 | 2.68 | 5.62 | 1.46 | 3.04 | 5.89 | 0.57 | 0.57 | 2.0 |
| `sleeve_length` | direct | 3.1 | 2.44 | 1.45 | 3.05 | 1.45 | 3.04 | 1.21 | 0.26 | 0.39 | 1.5 |
| `neck` | proxy | 2.6 | 2.04 | 2.00 | 4.07 | 1.17 | 2.42 | 3.99 | 0.47 | 0.52 | 2.0 |
<!-- /table:prior_men -->

What the numbers say.

- **Girths are where a photo must earn its keep.** Height alone leaves a mean error of 5.6 to 6.8 cm on bust or chest and hip, 7.8 to 8.9 cm on waist and 4.2 to 4.4 cm on thigh, against a 2.0 cm target; no matched girth meets the target from height alone. The photo estimator has to be far better than that on real people to be worth anything, and on synthetic people it is (0.4 to 0.9 cm), but the synthetic bodies are a harder guess than real ones on girths (height-only error on bust 9.6 cm synthetic against 6.4 real, on hip 10.7 against 5.6), so the synthetic margin overstates the real one.
- **A typed weight is a strong competitor.** Height and weight together bring the girths to 3.4 (bust), 2.6 (chest), 3.5 to 3.8 (waist), 2.1 to 2.3 (hip) and 1.8 (thigh) cm, and the arm girths and neck to 1.1 to 1.5 cm. The estimator takes no weight. A photo estimator that cannot beat about 2 to 3.5 cm on bust, chest, waist and hip adds nothing over asking the customer for one more number.
- **Lengths are nearly free from height.** Height alone gives 1.1 to 1.9 cm on the matched lengths, so the 1.5 cm length target is barely tighter than the guess: height alone already meets it on 2 of the 8 women's matched lengths (shoulder, sleeve) and 4 of the 7 men's (shoulder, shin, waist to knee, sleeve). The p90 of the guess is 2.3 to 4.1 cm. A length target that means "better than the prior" is nearer 1.0 cm than 1.5 cm.
- **The synthetic bodies' lengths are too easy.** Fitted to the synthetic set, the same height-only guess is off by 0.8 cm on skirt and trouser length and 1.0 cm on men's inseam; on real soldiers it is off by 1.7 to 1.9 cm, twice as much (real over synthetic: skirt 2.1, trouser 2.2 and 2.4, inseam 1.9, sleeve 1.2 to 1.5). Anny's leg and arm lengths follow height more tightly than real bodies' do, so the estimator's 0.2 to 0.4 cm on lengths in the synthetic benchmark is partly the benchmark being easy, and real lengths will spread about twice as much around height.
- **Black soldiers differ in proportion.** The height-only guess is biased on Black subjects (prediction minus tape, so a negative figure means the tape is larger than predicted): legs and arms run longer than height predicts (men: inseam by 2.5 cm, trouser length 1.7, sleeve 1.3, shin 1.1; women: skirt and trouser length 1.1, sleeve 1.1), thighs are larger (1.4 cm, both sexes), and the trunk is shorter (men's `top_length` 1.9 cm shorter than predicted, women's `half_length` 1.6) with a smaller waist for men (2.3 cm). The estimator's shape space has an African share, and C reports the subgroup's fit error.

<!-- table:prior_black -->
| Sex | Measure | Height MAE, all subjects | Height MAE, Black subjects | Mean error, Black subjects (prediction minus tape) |
| --- | --- | ---: | ---: | ---: |
| women | `shoulder` | 1.18 | 1.25 | -0.34 |
| women | `bust` | 6.42 | 6.90 | +0.08 |
| women | `waist` | 7.79 | 8.32 | -0.01 |
| women | `hip` | 5.60 | 6.12 | -0.66 |
| women | `shoulder_to_bust_point` | 1.80 | 1.92 | +0.17 |
| women | `shoulder_to_waist` | 1.80 | 2.00 | +0.45 |
| women | `half_length` | 1.82 | 2.08 | +1.61 |
| women | `waist_to_knee` | 1.56 | 1.60 | +0.01 |
| women | `skirt_length` | 1.72 | 1.92 | -1.11 |
| women | `trouser_length` | 1.72 | 1.92 | -1.11 |
| women | `thigh` | 4.21 | 4.58 | -1.39 |
| women | `sleeve_length` | 1.43 | 1.63 | -1.07 |
| women | `sleeve_width` | 2.35 | 2.56 | -0.73 |
| men | `shoulder` | 1.27 | 1.37 | -0.51 |
| men | `chest` | 6.83 | 7.00 | +0.68 |
| men | `waist` | 8.90 | 9.83 | +2.26 |
| men | `top_length` | 1.79 | 2.44 | +1.86 |
| men | `thigh` | 4.44 | 5.10 | -1.36 |
| men | `hip` | 5.74 | 6.50 | -0.03 |
| men | `shin` | 1.12 | 1.45 | -1.11 |
| men | `waist_to_knee` | 1.47 | 1.49 | -0.54 |
| men | `trouser_length` | 1.79 | 2.22 | -1.65 |
| men | `trouser_inseam` | 1.94 | 2.86 | -2.46 |
| men | `biceps` | 2.68 | 3.18 | -1.40 |
| men | `sleeve_length` | 1.45 | 1.86 | -1.29 |
| men | `neck` | 2.00 | 2.08 | -0.41 |
<!-- /table:prior_black -->

Mendeley's height-only guess, for completeness (screened adults only; the spread is the noise of the file, not of people):

<!-- table:prior_mendeley -->
| Sex | Measure | Subjects | SD (cm) | Sex only MAE | Height MAE |
| --- | --- | ---: | ---: | ---: | ---: |
| women | `shoulder` | 36 | 6.4 | 4.42 | 4.75 |
| women | `waist` | 36 | 29.9 | 25.89 | 26.11 |
| women | `hip` | 36 | 38.9 | 32.70 | 32.50 |
| women | `shoulder_to_waist` | 36 | 9.5 | 8.63 | 6.20 |
| women | `waist_to_knee` | 36 | 11.5 | 9.57 | 7.82 |
| women | `trouser_length` | 36 | 19.5 | 15.77 | 14.16 |
| women | `sleeve_length` | 36 | 10.7 | 8.88 | 8.29 |
| men | `shoulder` | 61 | 5.2 | 3.72 | 3.72 |
| men | `waist` | 61 | 27.2 | 24.14 | 23.60 |
| men | `hip` | 61 | 29.2 | 25.50 | 24.68 |
| men | `waist_to_knee` | 61 | 9.6 | 7.75 | 6.69 |
| men | `trouser_length` | 61 | 19.8 | 15.22 | 14.31 |
| men | `sleeve_length` | 61 | 9.3 | 7.04 | 6.49 |
<!-- /table:prior_mendeley -->


## What the numbers point to

Each line cites the numbers it rests on; none is made here (the estimator is being edited on another branch and these numbers describe `anny-fit-v1` at 1ece498 and the 4 Dec round 3 results).

| # | Fix | Evidence | Where |
| ---: | --- | --- | --- |
| 1 | Lengthen Anny's arm for a given stature, or tape the sleeve to the stylion; widen arm-length variation in training | Mesh arm 3.0 to 3.7 cm short when fitted to the tape, 1.8 to 2.2 cm when only direct measures compete; synthetic median 3.8 to 4.7 cm below real; mesh no better than height alone (3.67 against 1.43 cm). The target of 1.5 cm cannot be met until this is done | `benchmark/body_truth.py` sleeve, `anny_fit/body.py` proportions |
| 2 | Set the thigh tape's level by the template's definition (fullest, or the gluteal furrow) and widen men's thigh range | Men's thigh bias -3.28 cm, MAE 3.49, 35.6% within target; 2.71 with wide ranges; synthetic p99 72.5 against 77.4 cm; women -1.35 | `benchmark/body_truth.py` thigh (5 cm below the crotch), training muscle and weight range for men |
| 3 | Vary leg, arm and trunk lengths independently of height in the training generator | Height-only error on skirt, trouser length and inseam is 0.8 to 1.0 cm on synthetic bodies and 1.7 to 1.9 cm on real; real lengths spread twice as much | `benchmark/synth/generate.py` `sample_params` |
| 4 | Replace the 64-body benchmark with a real-shaped one: the 432 bodies fitted here (truth taped on the mesh, as the training truth is) plus a draw matched to ANSUR's height, chest, waist and hip, with coverage reported beside the score | The benchmark covers 29.4% and 33.4% of real bodies on height, chest and hip, 11.7% and 14.6% with the waist | `benchmark/` |
| 5 | State each length target against the guess from height, and report the gain over it next to every error | Height alone is within 1.5 cm on 2 of 8 women's and 4 of 7 men's matched lengths; a length target meaning "better than the prior" is nearer 1.0 cm | `docs/` targets (C21) |
| 6 | Take a typed weight as an optional input and gate a measure's release on beating the height-and-weight guess | Height and weight give 3.4 (bust), 2.6 (chest), 3.5 to 3.8 (waist), 2.1 to 2.3 (hip) and 1.8 (thigh) cm, a cost of one question | `anny_fit/` inputs |
| 7 | Cover the heavy end and the corners of chest by hip in the training mix, and fix the BMI mix to the population Apparule serves | BMI of 35 or more covered 89.5% (women) and 86.1% (men); broad-chested men and pear-shaped women are the holes; train-v3 has 21.9% of women under BMI 18.5 against 0.7% real | `benchmark/synth/generate.py` TRAIN |
| 8 | Decide which waist the template means (natural or navel) and say so in the vault; add the other as a second measure if both are wanted | Real navel waist differs from the nearest synthetic natural waist by +2.3 cm (women) and +1.0 (men), p10 to p90 -6 to +11 | `docs/flows/vault.md` §2; an owner decision |
| 9 | Check the African share and proportions parameters on a larger sample of Black men | Fitted to the tape, Black men's thigh -6.13 cm, waist +2.08, `top_length` +2.83, hip -1.78 (n = 26 only) | rerun with a Black-men stratum |
| 10 | Find why the tape returns no value for the heavy start bodies | 10 of 216 men (BMI 32 to 41) in `direct_only` began from a body the tape could not measure | `anny_fit/tape.py`, start bodies of weight 1.8 to 2.5 |
| 11 | Treat the proxy lengths' biases of about 1 cm as a calibration to learn on real data, not a mesh error | `top_length` +1.63, `shin` +1.21, `trouser_inseam` +1.12, women's `trouser_length` +0.95 (all-matched bias) | an offset table fitted on the 432 subjects, cross-validated; untested on photos |
| 12 | Tape the five unmatched women's measures and men's knee on real people | No public set here has them | NOMO and BodyM if permission comes, or the owner's own tape (H12) |

Not a fix: the girth targets. Fitted to the tape, girths are within 2.0 cm for most subjects (bust 75% within, waist 72%, hip 60%), so the mesh can carry them; the gap to close is the photo estimator's, and D gives the number to beat.

## Rerun

All commands run from the repository root; they read the dataset folders (never copied into git) and write every number to `VALIDATION_OUT`, outside the repository.

| Target | What it does | Time |
| --- | --- | --- |
| `make dataset-validation-fast` | measure map, coverage, prior baseline (numpy only) | about a minute |
| `make dataset-validation` | the same plus the definition check (`WORKERS=5 PER_STRATUM=12`) | about 73 minutes on 5 workers (1,296 fits, niced, on a loaded machine) |
| `make dataset-validation-report` | writes the tables of this document from the numbers | seconds |
| `make benchmark-test` | the module's tests (`tests_anny/test_dataset_validation.py`) with the rest of the Anny tests | seconds |

Paths default to `~/work/apparule-datasets/{ansur2,mendeley-bjv6c9pmp4}`, `~/work/apparule-ml/synth/{train-v3,v2-heldout}` and the L6 results in `~/work/apparule-ml/synth/results_r3_heldout_{exact,typed}`; override `ANSUR`, `MENDELEY`, `SYNTH_TRAIN`, `SYNTH_HELDOUT`, `BENCH_EXACT`, `BENCH_TYPED`. The fit needs the benchmark virtual environment (`~/work/venvs/apparule-ml`, `requirements-benchmark.txt`).

## What this does not show

- No photo was involved: nothing here says how well the photos are read, only whether the mesh's measures mean what a tape means and how good a no-photo guess is.
- ANSUR II is a US Army sample of 17 to 58 year olds. Its Black subgroup is large but is not a Nigerian customer base.
- Proxy rows stand for the landmark gaps stated in the map; an error on one is a definition gap, a shape-space gap and ANSUR's own repeatability error together, and the held-out fit in C separates the first from the others only in part.
- Five women's measures and one men's measure have no public tape and were not validated.
