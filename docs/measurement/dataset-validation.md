# Measurement model: validation on public datasets of real people

> **Void since 29 Dec 2026.** The accuracy figures here for shoulder, trouser, skirt and gown length and inside leg were scored against a
> tape that did not follow the tailor's definition: trouser, skirt, gown and inside leg stopped at the ankle, shoulder was a straight line
> beside the joints. Do not quote any figure from this page. New ones follow once the reference tape is corrected and real people are measured.

> Ruling C58 (5 Dec 2026): the measurement model is built and validated on public datasets of real people before any of the owner's own photos or tape.
> Branch `feature/measurement/dataset-validation`, from `feature/measurement/anny-fit-v1` at 1ece498. Source level: full data files, full code; nothing here is a photo result, because no public set pairs photos with tape for us yet (BodyM and NOMO wait for permission and were not downloaded).
> The numbers in the tables are written by `make dataset-validation-report` from `make dataset-validation`; the text around them is written by hand.
> Taped with the definitions of 7 Dec 2026 (run4): the thigh 5 cm under the crotch and the sleeve the chord through the elbow and wrist joints. Since round 2 ([real-people-accuracy.md](real-people-accuracy.md)) the tape takes ANSUR's thigh at the gluteal furrow and ANSUR's sleeve outseam, so a fresh run of this code reads those two measures differently from the tables here.

## Summary

Every figure carries its source in the section it comes from. The fitted errors of C are those of the best body the search found for each subject; a better search lowers each subject's total cost, not necessarily every measure's error, so they are not strict bounds (C1). A measure is called a miss only when the 95% interval over subjects sits wholly above its target.

- **Map (A).** Of the 24 template measures (women 18, men 14), 5 per sex match an ANSUR II column directly, 10 women's and 9 men's match as a stated proxy, and 3 have no public tape and are not validated: women's under bust, bust span and shoulder to under bust. Gown length (cervicale height minus malleolus height) and knee (suprapatella girth, `lowerthighcircumference`) are proxies with their level or path differences stated.
- **Coverage (B).** The 4,000-body training set covers 98.6% of real women and 98.0% of real men on height, chest and hip (81.1% and 83.0% with the girth at the navel added, taped on the synthetic bodies the way ANSUR tapes it); the 64-body benchmark covers 29.4% and 33.4% (11.0% and 14.4% with the navel girth), too thin to say whether a score on it holds on real people. Misses are heavy bodies (BMI of 35 or more covered 89.5% of women, 86.1% of men), broad-chested men and pear-shaped women.
- **Definition check (C).** 432 real subjects (216 per sex, stratified by height and BMI, all 1,296 fits read), each fitted to its own tape values and re-taped by the estimator's code (the search stops on a 3% tolerance but the best two starts agree within 3% for only 33% to 67% of subjects). In ANSUR's posture (arms hanging), counting only the rows the fit was not told in their own proxy form, women have no miss: 6 of 9 counted rows meet the target and 3 are unresolved (hip 1.85, chord sleeve 1.51, girth above the knee 1.86 cm), and men have three: chest (2.37 cm), thigh (2.97) and the surface-tape sleeve (1.93). Applied to every row, the same rule adds one miss each: women's `gown_length` (1.88 [1.75, 2.02]) and men's `trouser_inseam` (1.70 [1.52, 1.90]), both fitted to their own proxy tape and still wholly above 1.5 cm. Widening the gender, age and proportions ranges moves men's thigh to 1.91 [1.69, 2.14] (unresolved) and women's hip to 1.28 and leaves the chest.
- **The arm gap was pose.** The first pass's 3.0 to 3.7 cm short sleeve is 2.8 (women) and 3.1 cm (men) of arm raise: the estimator tapes its mesh with the arms 45 degrees out, and the same fitted bodies read the chord sleeve -1.31 [-1.53, -1.10] (women) and -0.08 [-0.35, +0.19] cm (men) from ANSUR with the arms hanging (the chord was a fitted target, so its arms-down bias is small by construction), against -4.11 and -3.16 at 45 degrees. A surface tape on the mesh reads +1.10 (women) and +1.46 cm (men) longer than the chord; which of the two ANSUR's tape follows this design cannot say. Men's chest girth also grows 2.07 cm between the two poses. The synthetic truth the estimator learns from is taped the same way, on the front-pose mesh at 15 to 85 degrees (median 49.9), so the synthetic benchmark cannot show this gap; E measures it on photos.
- **Prior baseline (D).** From the measured stature, height alone leaves 5.6 to 8.9 cm on bust or chest, waist and hip, 4.2 to 4.4 on thigh and 2.0 to 2.7 on the knee, arm and neck girths (every girth 2.0 to 8.9 cm against a 2.0 cm target), and 0.9 to 1.9 cm on lengths. A customer types a height, and the height ANSUR's soldiers reported (`Heightin`) is a mean absolute 1.85 cm (women) and 2.51 cm (men) off their stature; a guess fitted on the reported heights leaves 1.2 to 2.0 (women) and 1.2 to 2.1 cm (men) on lengths. The measured weight cuts the girths to 1.1 to 3.8 cm (women) and 1.2 to 3.5 (men); the weight people report, to 1.2 to 4.2 and 1.2 to 4.0.
- **Mesh against prior (C4).** With the weights and population of the fit's own 216 subjects per sex, the oracle mesh beats the guess from height on every girth but men's neck (1.95 [1.77, 2.15] against 1.88 [1.68, 2.09], a tie) and on most proxy lengths, and ties or loses on the shoulder, the sleeve, men's shin and women's gown length (1.88 against 0.84).
- **Navel against natural waist (C2).** On the same fitted mesh the girth at the navel exceeds the natural waist's by +0.62 [+0.53, +0.72] cm (women) and +0.04 [+0.02, +0.07] (men); the natural waist read off the fitted bodies meets the target (1.73 and 1.56). The +1.3 and +1.0 cm gap between real navel waists and the nearest synthetic body's is the population.
- **Not shown here.** Whether synthetic lengths vary less than real ones is not settled: the one direct length, the sleeve, is less spread on the synthetic bodies than on the real ones once the synthetic arm angle is held fixed (D). Group effects on the mesh rest on 26 Black men and 73 Black women (C7).
- **Data.** ANSUR II (US Army, 6,068 people) is the ground truth; Mendeley "Body Measurements" was screened and rejected (whole inches, widths labelled as girths, 92 of 242 "adults" under 130 cm). BodyM and NOMO were not downloaded.
- **Photos (E).** On front and side photos rendered from the 432 fitted bodies (synthetic photos of real-shaped bodies, not photos of people), `anny_fit_v1` with the measured height meets the target on 9 of 15 women's measures and 2 of 14 men's, and misses on 3 and 7. It beats the height-and-weight guess clearly on women's bust (1.65 against 3.40 cm) and waist and on men's chest (1.76 against 2.49) and waist; the guess is clearly better on the sleeve, which the estimator reads 3 to 4 cm short because it tapes the raised-arm mesh, and on men's thigh, neck, knee, shin and trunk length. The photo reading itself adds 0.2 to 1.0 cm to the fitted body's own error. A typed height makes it worse, most for men. The old estimator is far behind on almost every measure.
- **Fixes the numbers support** are ranked at the end, in "What the numbers point to".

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
| women | 18 | 5 | 10 | 3: under_bust, bust_span, shoulder_to_under_bust |
| men | 14 | 5 | 9 | 0:  |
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
| `gown_length` | proxy | `cervicaleheight -lateralmalleolusheight` | none | the vertical drop from cervicale to the lateral malleolus; the mesh's gown runs down the front over the bust apex then plumb to the ankle joint, longer by the bust's arc (the same proxy construction as `top_length` and `half_length`) |
| `skirt_length` | proxy | `waistheightomphalion -lateralmalleolusheight` | none | navel height minus lateral malleolus height, plumb as the mesh's skirt line; the mesh starts at the natural waist and ends at the ankle joint |
| `trouser_length` | proxy | `waistheightomphalion -lateralmalleolusheight` | LegLength | navel height minus lateral malleolus height, a vertical drop; the mesh follows the side outline over the hip, longer by about a centimetre or two, from the natural waist to the ankle joint |
| `thigh` | direct | `thighcircumference` | none | girth at the gluteal furrow, square to the thigh, standing with the legs apart; the mesh takes 5 cm below the crotch, square to the thigh |
| `knee` | proxy | `lowerthighcircumference` | none | girth of the thigh at the suprapatella (the top of the kneecap), horizontal, standing; the mesh tapes the girth at the knee joint, square to the leg, a few centimetres lower where the leg is narrower (the level gap is measured on the fitted meshes in C) |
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
| `knee` | proxy | `lowerthighcircumference` | none | girth of the thigh at the suprapatella (the top of the kneecap), horizontal, standing; the mesh tapes the girth at the knee joint, square to the leg, a few centimetres lower where the leg is narrower (the level gap is measured on the fitted meshes in C) |
| `shin` | proxy | `lateralfemoralepicondyleheight -lateralmalleolusheight` | none | the vertical distance from the knee joint axis to the lateral malleolus; the mesh measures the straight distance between its knee and ankle joint centres |
| `waist_to_knee` | proxy | `waistheightomphalion -lateralfemoralepicondyleheight` | WaistToKnee | the vertical drop from the navel to the knee joint axis (the standing lateral femoral epicondyle); the mesh follows the side outline from the natural waist to the knee joint |
| `trouser_length` | proxy | `waistheightomphalion -lateralmalleolusheight` | LegLength | navel height minus lateral malleolus height, a vertical drop; the mesh follows the side outline over the hip, longer by about a centimetre or two, from the natural waist to the ankle joint |
| `trouser_inseam` | proxy | `crotchheight -lateralmalleolusheight` | none | crotch height minus lateral malleolus height; the mesh follows the inner outline from the crotch to the ankle joint |
| `biceps` | proxy | `bicepscircumferenceflexed` | none | girth of the upper arm flexed as hard as the person can; the mesh tapes the relaxed arm halfway to the elbow, so the dataset reads high |
| `sleeve_length` | direct | `sleeveoutseam` | ArmLength | acromion to stylion straight along the arm, arms straight, palms forward; the mesh sums acromion to elbow joint and elbow to wrist joint, a few millimetres longer |
| `neck` | proxy | `neckcircumference` | none | girth at the Adam's apple (infrathyroid), square to the neck; the mesh takes the narrowest girth between the neck base and the skull base |
<!-- /table:map_men -->

Mesh measure that is not a template measure but has its own ANSUR column; it is fitted and scored beside the template's (the natural waist of the template is then read off the fitted body):

<!-- table:map_extra -->
| Mesh measure | Match | ANSUR II column | Definition |
| --- | --- | --- | --- |
| `waist_navel` | direct | `waistcircumference` | the girth at the navel (omphalion) on both sides; the mesh's navel is its ring of finely meshed vertices on the front midline (`landmarks.NAVEL_VERTICES`) |
<!-- /table:map_extra -->

Notes. `skirt_length` and `trouser_length` read the same ANSUR difference (navel height minus lateral malleolus height), so the two cannot be told apart by this data. `gown_length` uses the construction `top_length` and `half_length` use (cervicale height minus a lower landmark's height, here the lateral malleolus), and `knee` the girth of the thigh at the suprapatella (`lowerthighcircumference`, handbook 6.4.61); both are proxies whose level or path differs from the mesh's, stated in the rows. Only under bust, bust span and shoulder to under bust (women) have no column in this data and wait for a set that tapes them (NOMO and BodyM, if permission comes; or the owner's own tape, H12). Mendeley carries a label for seven measures, none with a stated landmark, and none can be checked.

## B. Coverage: does the synthetic population span real bodies

Real bodies are ANSUR II. Two synthetic sets are compared: train-v3 (4,000, what the estimator learns from) and v2-heldout (64, what it is scored on). "Covered" means a synthetic body lies within 3 cm of the real one on every axis of the joint. Proxy rows differ in definition as well as in population, so a gap on a proxy row is a population gap and a definition gap together. ANSUR's waist is taped at the navel and the training truth's waist is the natural waist; so that the joint with the waist compares like with like, the girth at the navel is measured on every synthetic body (rebuilt from its recorded phenotype; `levels.py`) and the joint uses that.

### Joint coverage

<!-- table:joint_cover -->
| Sex | Joint | Real subjects | Covered by train-v3 (4000) | Not covered | Covered by v2-heldout (64) | Not covered | Median BMI of those train-v3 misses |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| women | height x chest x hip | 1986 | 98.6% | 27 | 29.4% | 1402 | 28.9 |
| women | height x chest x waist at the navel x hip | 1986 | 81.1% | 375 | 11.0% | 1767 | 27.4 |
| men | height x chest x hip | 4082 | 98.0% | 83 | 33.4% | 2717 | 32.9 |
| men | height x chest x waist at the navel x hip | 4082 | 83.0% | 693 | 14.4% | 3496 | 29.8 |
<!-- /table:joint_cover -->

The 64-subject benchmark set covers 29.4% of real women and 33.4% of real men on height, chest and hip, and 11.0% and 14.4% once the waist at the navel is added: it is too thin to say whether a score on it holds on real bodies, whatever the score is. The 4,000-subject training set covers 98.6% of women and 98.0% of men on height, chest and hip. Coverage falls with weight: women with a BMI of 35 or more are covered 89.5% (19 subjects) and men 86.1% (187 subjects), against 99% for a BMI of 18.5 to 25. The bodies it misses are the corners of the chest-by-hip plane: broad-chested men (chest 125 to 140 cm over a hip of 105 to 125 cm; 18 men) and pear-shaped women (a hip of 115 to 120 cm under a chest of 90 to 95 cm; 5 women), 0.4% of each sex. With the waist at the navel added the set covers 81.1% of women and 83.0% of men. The synthetic chest and bust are taped on the front-pose mesh, arms raised 15 to 85 degrees, and ANSUR's with the arms hanging; on one fitted body raising the arms to 45 degrees adds 2.07 cm to a man's chest and 0.42 cm to a woman's bust (C3), so the chest axis compares slightly larger synthetic chests with real ones, most for men. Coverage corrected for that was not recomputed here.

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

The navel girth of the nearest synthetic body by height, chest and hip alone, against the real waist (real minus synthetic); this mixes the population (real abdomens against synthetic ones of the same chest and hip) with nothing else, because both sides are taped at the navel:

<!-- table:waist_offset -->
| Sex | Synthetic set | Matched subjects | p10 (cm) | Median (cm) | p90 (cm) |
| --- | --- | ---: | ---: | ---: | ---: |
| women | train | 1959 | -7.2 | 1.3 | 10.9 |
| women | heldout | 584 | -4.7 | 2.6 | 10.0 |
| men | train | 3999 | -6.3 | 1.0 | 8.5 |
| men | heldout | 1365 | -5.8 | 1.2 | 9.0 |
<!-- /table:waist_offset -->

The definition effect on its own is measured on one mesh at a time: each synthetic body's girth at the navel minus its girth at the natural waist, and the navel's height minus the natural waist ring's:

<!-- table:navel_offset -->
| Sex | Synthetic set | Bodies | Navel girth minus natural waist girth, same body (cm): p10 / median / p90 | Navel height minus waist ring height (cm): p10 / median / p90 |
| --- | --- | ---: | ---: | ---: |
| women | train | 2000 | -0.35 / +0.65 / +1.84 | -1.24 / -0.44 / +0.27 |
| women | heldout | 32 | -0.29 / +0.35 / +1.44 | -1.00 / -0.30 / +0.24 |
| men | train | 2000 | -0.26 / +0.13 / +0.56 | -1.69 / -0.70 / +0.10 |
| men | heldout | 32 | -0.08 / +0.13 / +0.57 | -1.61 / -0.55 / +0.12 |
<!-- /table:navel_offset -->

The navel is 0.65 cm (women) and 0.13 cm (men) wider than the natural waist on the same mesh at the median (0.35 and 0.13 on the 64 benchmark bodies), and 0.44 and 0.70 cm lower on the body, so the definition difference is under a centimetre on the synthetic bodies and the +1.3 cm (women) and +1.0 cm (men) of the table above, with a spread of -7 to +11 cm, is the population: real abdomens against synthetic ones of the same chest and hip. C repeats the measurement on the 432 fitted real bodies.

### Per-measure distributions

Percentiles of the real subjects against train-v3 (v2-heldout follows). The ratio rows compare shape: waist over hip and waist over chest.

Women:

<!-- table:marginals_train_women -->
| Measure | Match | Real p1 / 5 / 50 / 95 / 99 | Synthetic p1 / 5 / 50 / 95 / 99 | Real outside synthetic min-max | Real outside synthetic p1-p99 |
| --- | --- | ---: | ---: | ---: | ---: |
| `height` | direct | 148.3 / 152.5 / 162.6 / 174.0 / 177.8 | 141.9 / 148.5 / 163.5 / 178.3 / 183.7 | 0.0% | 0.1% |
| `bmi` | direct | 18.8 / 20.3 / 25.3 / 31.7 / 34.8 | 14.9 / 16.1 / 22.8 / 35.7 / 40.5 | 0.0% | 0.1% |
| `waist_over_hip` | proxy | 0.72 / 0.75 / 0.84 / 0.95 / 0.99 | 0.74 / 0.75 / 0.80 / 0.96 / 0.99 | 1.4% | 4.5% |
| `waist_over_chest` | proxy | 0.79 / 0.82 / 0.91 / 1.00 / 1.05 | 0.65 / 0.70 / 0.88 / 1.05 / 1.14 | 0.0% | 0.1% |
| `shoulder` | direct | 32.2 / 33.5 / 36.5 / 39.6 / 40.6 | 32.1 / 33.1 / 35.6 / 38.2 / 39.0 | 0.5% | 9.4% |
| `bust` | direct | 78.4 / 82.4 / 94.0 / 109.4 / 116.0 | 70.7 / 75.9 / 93.3 / 119.0 / 126.7 | 0.0% | 0.1% |
| `waist` | proxy | 66.5 / 71.0 / 85.2 / 104.0 / 111.5 | 59.7 / 62.8 / 78.2 / 118.9 / 132.7 | 0.0% | 0.1% |
| `hip` | direct | 86.7 / 90.1 / 101.8 / 115.6 / 120.6 | 78.5 / 82.4 / 98.4 / 127.8 / 137.4 | 0.0% | 0.0% |
| `shoulder_to_bust_point` | proxy | 17.0 / 18.6 / 22.4 / 26.4 / 28.4 | 16.2 / 17.4 / 20.8 / 26.1 / 27.9 | 0.1% | 1.9% |
| `shoulder_to_waist` | proxy | 36.5 / 38.4 / 42.5 / 47.0 / 49.4 | 34.6 / 36.2 / 41.0 / 48.6 / 52.2 | 0.0% | 0.2% |
| `half_length` | proxy | 49.5 / 51.1 / 56.1 / 61.1 / 63.5 | 45.4 / 47.8 / 54.3 / 63.7 / 67.4 | 0.0% | 0.0% |
| `waist_to_knee` | proxy | 44.7 / 46.5 / 51.3 / 56.6 / 58.6 | 41.6 / 45.0 / 53.1 / 61.5 / 64.9 | 0.0% | 0.0% |
| `gown_length` | proxy | 120.4 / 124.1 / 133.1 / 143.3 / 146.7 | 112.7 / 118.3 / 131.1 / 144.3 / 149.9 | 0.0% | 0.3% |
| `skirt_length` | proxy | 81.0 / 84.1 / 91.5 / 99.9 / 103.2 | 77.5 / 82.0 / 91.8 / 102.0 / 105.8 | 0.0% | 0.6% |
| `trouser_length` | proxy | 81.0 / 84.1 / 91.5 / 99.9 / 103.2 | 78.5 / 83.0 / 92.9 / 103.3 / 106.8 | 0.1% | 0.4% |
| `thigh` | direct | 49.5 / 52.7 / 61.3 / 71.1 / 75.7 | 39.1 / 43.5 / 57.8 / 75.0 / 80.2 | 0.1% | 0.3% |
| `knee` | proxy | 32.9 / 34.7 / 39.8 / 46.5 / 50.1 | 30.2 / 31.7 / 37.8 / 47.8 / 52.2 | 0.1% | 0.4% |
| `sleeve_length` | direct | 47.8 / 49.7 / 54.2 / 59.4 / 61.1 | 41.1 / 43.4 / 49.5 / 55.4 / 58.0 | 0.9% | 10.4% |
| `sleeve_width` | proxy | 24.4 / 25.9 / 30.4 / 36.0 / 38.8 | 19.7 / 21.9 / 30.5 / 44.8 / 50.7 | 0.0% | 0.0% |
| `waist_navel` | direct | 66.5 / 71.0 / 85.2 / 104.0 / 111.5 | 60.1 / 63.3 / 78.8 / 120.7 / 134.7 | 0.0% | 0.0% |
<!-- /table:marginals_train_women -->

Men:

<!-- table:marginals_train_men -->
| Measure | Match | Real p1 / 5 / 50 / 95 / 99 | Synthetic p1 / 5 / 50 / 95 / 99 | Real outside synthetic min-max | Real outside synthetic p1-p99 |
| --- | --- | ---: | ---: | ---: | ---: |
| `height` | direct | 160.2 / 164.8 / 175.5 / 187.0 / 192.7 | 156.7 / 161.7 / 176.7 / 192.1 / 198.9 | 0.0% | 0.1% |
| `bmi` | direct | 19.5 / 21.4 / 27.5 / 34.8 / 38.2 | 16.5 / 18.1 / 24.1 / 35.3 / 39.8 | 0.1% | 0.5% |
| `waist_over_hip` | proxy | 0.80 / 0.83 / 0.92 / 1.02 / 1.06 | 0.80 / 0.83 / 0.89 / 0.99 / 1.01 | 1.0% | 7.8% |
| `waist_over_chest` | proxy | 0.77 / 0.80 / 0.89 / 0.97 / 1.01 | 0.70 / 0.77 / 0.90 / 1.03 / 1.07 | 0.0% | 0.1% |
| `shoulder` | direct | 37.1 / 38.4 / 41.5 / 44.7 / 46.3 | 36.0 / 37.1 / 40.6 / 45.1 / 46.8 | 0.0% | 0.8% |
| `chest` | direct | 87.3 / 92.2 / 105.6 / 120.7 / 127.6 | 80.9 / 84.8 / 99.8 / 122.4 / 130.7 | 0.0% | 0.3% |
| `waist` | proxy | 72.5 / 76.8 / 93.7 / 113.1 / 121.4 | 67.3 / 72.0 / 87.2 / 122.7 / 132.4 | 0.0% | 0.2% |
| `top_length` | proxy | 59.8 / 61.9 / 67.2 / 72.4 / 74.8 | 62.7 / 64.9 / 70.8 / 81.6 / 90.3 | 0.7% | 7.9% |
| `thigh` | direct | 49.7 / 53.2 / 62.4 / 72.3 / 77.4 | 42.6 / 46.5 / 56.9 / 69.2 / 72.5 | 1.5% | 4.8% |
| `hip` | direct | 86.2 / 89.9 / 101.7 / 114.9 / 121.8 | 80.5 / 85.1 / 98.6 / 123.3 / 131.6 | 0.0% | 0.1% |
| `knee` | proxy | 34.3 / 35.9 / 40.8 / 46.3 / 49.1 | 31.4 / 32.7 / 37.7 / 45.2 / 47.5 | 0.4% | 3.0% |
| `shin` | proxy | 36.6 / 37.9 / 41.8 / 46.0 / 47.9 | 38.4 / 39.7 / 43.4 / 47.8 / 49.4 | 0.6% | 8.3% |
| `waist_to_knee` | proxy | 49.3 / 51.5 / 56.5 / 61.5 / 63.9 | 44.9 / 47.8 / 56.6 / 65.3 / 68.6 | 0.0% | 0.0% |
| `trouser_length` | proxy | 87.5 / 90.2 / 98.2 / 106.7 / 110.9 | 86.4 / 90.0 / 100.0 / 110.5 / 115.6 | 0.0% | 0.7% |
| `trouser_inseam` | proxy | 67.7 / 70.2 / 77.2 / 84.9 / 88.4 | 66.9 / 70.3 / 78.8 / 87.9 / 92.2 | 0.0% | 0.9% |
| `biceps` | proxy | 28.0 / 30.3 / 35.7 / 41.8 / 44.8 | 21.7 / 24.3 / 34.3 / 46.9 / 51.4 | 0.0% | 0.0% |
| `sleeve_length` | direct | 52.3 / 54.5 / 59.2 / 64.5 / 67.0 | 47.2 / 49.2 / 55.4 / 61.7 / 64.6 | 0.1% | 4.8% |
| `neck` | proxy | 34.6 / 36.0 / 39.5 / 44.3 / 46.7 | 31.4 / 34.9 / 40.8 / 50.2 / 52.0 | 0.0% | 0.0% |
| `waist_navel` | direct | 72.5 / 76.8 / 93.7 / 113.1 / 121.4 | 67.3 / 72.2 / 87.3 / 122.0 / 130.8 | 0.0% | 0.3% |
<!-- /table:marginals_train_men -->

Where the synthetic population is short of the real one on a measure that matches directly: arm length (`sleeve_length`: real median 54.2 cm against 49.5 cm synthetic for women and 59.2 against 55.4 for men; 10.4% of real women and 4.8% of real men lie above the synthetic 99th percentile), women's shoulder breadth (9.4% of real women outside the synthetic 1st to 99th percentile: the synthetic shoulders are narrower, 39.0 against 40.6 cm at p99), and men's thigh girth (synthetic p99 72.5 cm against 77.4 cm real; 4.8% above). The arm-length row compares ANSUR's arms-hanging tape with the mesh's chord in the training set's pose, and C3 shows that pose alone moves the chord by 2.8 to 3.1 cm, so this row is not evidence that Anny's arms are short. Girths otherwise sit inside the synthetic range with room (bust, waist, hip and the arm girths: 0.0% to 0.3% outside). The proxy rows that miss are definition gaps: men's `top_length` (7.9% of real men outside) and `shin` (8.3%) read shorter on a real tape than on the mesh, by the surface-against-vertical and joint-against-landmark differences named in the map.

v2-heldout, women:

<!-- table:marginals_heldout_women -->
| Measure | Match | Real p1 / 5 / 50 / 95 / 99 | Synthetic p1 / 5 / 50 / 95 / 99 | Real outside synthetic min-max | Real outside synthetic p1-p99 |
| --- | --- | ---: | ---: | ---: | ---: |
| `height` | direct | 148.3 / 152.5 / 162.6 / 174.0 / 177.8 | 143.8 / 146.2 / 162.2 / 172.1 / 174.9 | 2.6% | 3.5% |
| `bmi` | direct | 18.8 / 20.3 / 25.3 / 31.7 / 34.8 | 16.2 / 17.7 / 22.9 / 34.3 / 38.6 | 0.1% | 0.2% |
| `waist_over_hip` | proxy | 0.72 / 0.75 / 0.84 / 0.95 / 0.99 | 0.75 / 0.76 / 0.80 / 0.93 / 0.98 | 5.2% | 6.4% |
| `waist_over_chest` | proxy | 0.79 / 0.82 / 0.91 / 1.00 / 1.05 | 0.71 / 0.74 / 0.87 / 1.02 / 1.11 | 0.0% | 0.2% |
| `shoulder` | direct | 32.2 / 33.5 / 36.5 / 39.6 / 40.6 | 32.7 / 33.1 / 35.6 / 37.5 / 37.6 | 28.3% | 30.6% |
| `bust` | direct | 78.4 / 82.4 / 94.0 / 109.4 / 116.0 | 77.8 / 80.4 / 94.1 / 117.1 / 120.6 | 0.7% | 1.0% |
| `waist` | proxy | 66.5 / 71.0 / 85.2 / 104.0 / 111.5 | 64.0 / 66.4 / 78.6 / 110.5 / 124.5 | 0.4% | 0.5% |
| `hip` | direct | 86.7 / 90.1 / 101.8 / 115.6 / 120.6 | 83.0 / 86.0 / 98.8 / 125.6 / 129.2 | 0.3% | 0.4% |
| `shoulder_to_bust_point` | proxy | 17.0 / 18.6 / 22.4 / 26.4 / 28.4 | 18.2 / 18.7 / 20.5 / 26.4 / 28.1 | 3.6% | 4.8% |
| `shoulder_to_waist` | proxy | 36.5 / 38.4 / 42.5 / 47.0 / 49.4 | 36.8 / 37.7 / 40.5 / 48.5 / 53.5 | 1.1% | 1.4% |
| `half_length` | proxy | 49.5 / 51.1 / 56.1 / 61.1 / 63.5 | 42.9 / 49.7 / 54.1 / 65.3 / 68.9 | 0.0% | 0.0% |
| `waist_to_knee` | proxy | 44.7 / 46.5 / 51.3 / 56.6 / 58.6 | 42.6 / 43.9 / 51.2 / 57.9 / 59.9 | 0.2% | 0.4% |
| `gown_length` | proxy | 120.4 / 124.1 / 133.1 / 143.3 / 146.7 | 114.5 / 116.3 / 130.8 / 139.3 / 141.5 | 7.3% | 8.8% |
| `skirt_length` | proxy | 81.0 / 84.1 / 91.5 / 99.9 / 103.2 | 77.5 / 79.8 / 90.7 / 97.4 / 100.1 | 2.9% | 4.7% |
| `trouser_length` | proxy | 81.0 / 84.1 / 91.5 / 99.9 / 103.2 | 78.5 / 80.8 / 91.6 / 98.5 / 101.3 | 1.7% | 2.7% |
| `thigh` | direct | 49.5 / 52.7 / 61.3 / 71.1 / 75.7 | 41.8 / 46.6 / 56.9 / 78.3 / 79.2 | 0.3% | 0.4% |
| `knee` | proxy | 32.9 / 34.7 / 39.8 / 46.5 / 50.1 | 32.9 / 33.5 / 38.3 / 45.1 / 46.8 | 3.9% | 5.0% |
| `sleeve_length` | direct | 47.8 / 49.7 / 54.2 / 59.4 / 61.1 | 42.1 / 44.6 / 49.2 / 53.6 / 55.7 | 22.6% | 30.5% |
| `sleeve_width` | proxy | 24.4 / 25.9 / 30.4 / 36.0 / 38.8 | 21.3 / 23.7 / 31.8 / 41.3 / 42.7 | 0.1% | 0.1% |
| `waist_navel` | direct | 66.5 / 71.0 / 85.2 / 104.0 / 111.5 | 63.8 / 66.2 / 79.1 / 111.3 / 125.4 | 0.4% | 0.5% |
<!-- /table:marginals_heldout_women -->

v2-heldout, men:

<!-- table:marginals_heldout_men -->
| Measure | Match | Real p1 / 5 / 50 / 95 / 99 | Synthetic p1 / 5 / 50 / 95 / 99 | Real outside synthetic min-max | Real outside synthetic p1-p99 |
| --- | --- | ---: | ---: | ---: | ---: |
| `height` | direct | 160.2 / 164.8 / 175.5 / 187.0 / 192.7 | 157.1 / 164.8 / 175.5 / 195.1 / 196.6 | 0.2% | 0.5% |
| `bmi` | direct | 19.5 / 21.4 / 27.5 / 34.8 / 38.2 | 17.4 / 18.7 / 24.4 / 33.5 / 38.8 | 0.2% | 0.7% |
| `waist_over_hip` | proxy | 0.80 / 0.83 / 0.92 / 1.02 / 1.06 | 0.81 / 0.83 / 0.89 / 0.98 / 0.99 | 13.1% | 14.9% |
| `waist_over_chest` | proxy | 0.77 / 0.80 / 0.89 / 0.97 / 1.01 | 0.79 / 0.80 / 0.91 / 1.02 / 1.03 | 2.7% | 3.2% |
| `shoulder` | direct | 37.1 / 38.4 / 41.5 / 44.7 / 46.3 | 37.3 / 37.8 / 40.3 / 44.5 / 44.9 | 5.3% | 5.6% |
| `chest` | direct | 87.3 / 92.2 / 105.6 / 120.7 / 127.6 | 84.4 / 87.3 / 99.2 / 115.5 / 129.7 | 0.2% | 0.7% |
| `waist` | proxy | 72.5 / 76.8 / 93.7 / 113.1 / 121.4 | 70.4 / 73.4 / 88.8 / 118.1 / 132.0 | 0.4% | 0.5% |
| `top_length` | proxy | 59.8 / 61.9 / 67.2 / 72.4 / 74.8 | 63.5 / 66.5 / 70.1 / 84.3 / 97.0 | 7.4% | 12.9% |
| `thigh` | direct | 49.7 / 53.2 / 62.4 / 72.3 / 77.4 | 44.8 / 48.6 / 57.4 / 67.5 / 74.8 | 1.0% | 2.7% |
| `hip` | direct | 86.2 / 89.9 / 101.7 / 114.9 / 121.8 | 84.3 / 88.2 / 99.6 / 121.5 / 135.7 | 0.3% | 0.4% |
| `knee` | proxy | 34.3 / 35.9 / 40.8 / 46.3 / 49.1 | 32.7 / 33.8 / 38.7 / 44.7 / 48.5 | 0.7% | 1.5% |
| `shin` | proxy | 36.6 / 37.9 / 41.8 / 46.0 / 47.9 | 40.8 / 41.1 / 43.8 / 46.8 / 47.3 | 35.1% | 35.1% |
| `waist_to_knee` | proxy | 49.3 / 51.5 / 56.5 / 61.5 / 63.9 | 44.7 / 48.8 / 55.2 / 65.4 / 65.9 | 0.0% | 0.1% |
| `trouser_length` | proxy | 87.5 / 90.2 / 98.2 / 106.7 / 110.9 | 86.3 / 91.9 / 98.5 / 109.4 / 112.3 | 0.5% | 1.0% |
| `trouser_inseam` | proxy | 67.7 / 70.2 / 77.2 / 84.9 / 88.4 | 68.7 / 71.6 / 78.0 / 86.1 / 88.2 | 1.9% | 2.9% |
| `biceps` | proxy | 28.0 / 30.3 / 35.7 / 41.8 / 44.8 | 23.8 / 25.6 / 35.4 / 44.3 / 46.9 | 0.0% | 0.2% |
| `sleeve_length` | direct | 52.3 / 54.5 / 59.2 / 64.5 / 67.0 | 51.0 / 51.8 / 56.3 / 62.5 / 63.1 | 11.0% | 11.5% |
| `neck` | proxy | 34.6 / 36.0 / 39.5 / 44.3 / 46.7 | 33.6 / 36.1 / 41.3 / 49.0 / 51.2 | 0.1% | 0.3% |
| `waist_navel` | direct | 72.5 / 76.8 / 93.7 / 113.1 / 121.4 | 70.7 / 73.8 / 88.8 / 118.4 / 133.1 | 0.4% | 0.5% |
<!-- /table:marginals_heldout_men -->

## C. Definition check: an Anny body fitted to real tape values, taped by the estimator's code

**What this measures.** For each real subject an Anny body is fitted to the subject's own tape values (the "oracle": it is given the answers), then the fitted mesh is taped again by the estimator's tape code (`benchmark/body_truth.py` `BodyTape`, the code `anny_fit.tape.tape_measure` calls) and compared with the subject's tape. The error left is the definition gap (the mesh's tape against the dataset's), plus what the Anny shape space cannot do, plus what the search did not find, plus ANSUR's own repeatability (under 1 cm, above). A better search can only lower a subject's total cost; it can move a single measure's error either way (one measure can be traded for others), so a measure's error here is the error of the body this search found, not a strict bound on what an oracle fit could reach. A photo estimator is not bounded by it in either direction (it can be worse, and it can read measures the oracle was not told).

**Sample.** 216 women and 216 men drawn from ANSUR II (seed 20261205): three height terciles by six BMI bands (cuts at the 5th, 25th, 50th, 75th and 95th percentile of BMI, so each 5% tail is a band of its own), 12 subjects per cell. All 1,986 women and 4,082 men have every column used, so no subject is excluded from the frame and no value is imputed. The tails are over-sampled on purpose; every figure below is weighted, each subject by its cell's population share over its share of the sample, so it estimates the population's value and the tails count only their share. The same 432 subjects are fitted under every run.

**Intervals and results.** Every MAE and bias carries a 95% interval from a bootstrap over subjects (2,000 resamples of the subjects, the weights carried with them). A measure **meets** the target when its whole MAE interval is at or under the target (2.0 cm for a girth, 1.5 cm for a length), **misses** it only when the whole interval is above, and is **unresolved** when the interval spans it. A measure the fit was told in its proxy form (for example the flexed biceps tape for the relaxed arm girth) is scored but not counted as a pass or a miss, because the fit absorbed that definition gap; it counts only where it was held out (`direct_only`).

**Fit.** The stature is solved exactly, as the estimator's `BodyBuilder` does. The other shape parameters (gender within its side, age, muscle, weight, proportions, and for women cup size and firmness, plus two ethnicity shares) are fitted to the subject's tape values with a damped Gauss-Newton step (bounded least squares, Huber weights beyond 2.5 sigma, sigma 2.0 cm for a girth and 1.5 cm for a length, a finite-difference Jacobian updated by Broyden's rule and measured afresh after two refused steps, at most 40 iterations, a weak pull of 0.15 sigma towards the middle of each range to settle directions no measure sees). The mesh is taped with the arms hanging 5 degrees from the sides, ANSUR's posture (the arms are kept off the hips of heavy bodies), and also, for the pose check, with the arms 45 degrees out, the capture guide's front pose. The waist is fitted as the girth at the navel, which is ANSUR's waist, so the template's natural waist is read off the fitted body rather than fitted to a navel tape.

**Starts and convergence.** The search starts from the bodies of train-v3 nearest to the tape values (heights scaled), three at a time. After each batch of three the best cost so far is compared with the one before; the search stops when a batch lowers it by 3% or less (at least two batches; the cap of twelve fitted starts is checked before each batch of three, so a subject can use up to 14, and the most any used was 13). The cost is the sum of the Huber squared standardised residuals and the weak pull. The convergence table gives, per run, how many subjects stopped on the tolerance, how many starts were used, how often the best two starts agree within 3%, and how far the best start is from the second best. The error of a measure is the best-cost fit's.

**Three runs.** `all_matched` fits every matched measure of the template in the parameter ranges the estimator is trained on (`benchmark/synth/generate.py` `TRAIN`: gender 0.9 to 1.0 for women and 0.0 to 0.1 for men). `direct_only` fits only the five direct measures and holds the proxies out, so a proxy's error there is what a body that matches the direct measures does to it, and it tests the proxy definitions without fitting to them. `all_matched_wide` repeats `all_matched` with the wider ranges `BodyBuilder` allows, to see whether the training ranges cap the fit. Only three ranges differ (`fit.py` `SPACES`): gender 0.5 to 1.0 and 0.0 to 0.5 (trained 0.9 to 1.0 and 0.0 to 0.1), age 0 to 1 (trained 0.3 to 0.85) and proportions 0 to 1 (trained 0.05 to 0.95); muscle (0 to 1) and weight (0 to 3) are the same in both.

### C1. Did the search converge

<!-- table:fit_conv -->
| Run | Sex | Subjects read | Search stopped on the tolerance | Starts: median / most | Best two starts within 3% of each other | Gap from best to second best start: median / p90 | Lower cost than the first three starts: median / p90 | Fits with a parameter at its range limit (ethnicity corners excluded) | Most often at a limit | Seconds per subject |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| all_matched | women | 216 of 216 | 98.6% | 6 / 12 | 53.2% | 2.8% / 13.3% | 0.8% / 19.9% | 92.1% | gender 81%, firmness 55%, proportions 21% | 177 |
| all_matched | men | 216 of 216 | 99.1% | 6 / 12 | 66.7% | 1.4% / 13.4% | 0.0% / 12.1% | 77.8% | gender 72%, proportions 18%, weight 2% | 98 |
| direct_only | women | 216 of 216 | 99.1% | 6 / 12 | 32.9% | 7.6% / 114.0% | 0.2% / 58.8% | 64.8% | gender 44%, proportions 38%, cupsize 37% | 270 |
| direct_only | men | 216 of 216 | 100.0% | 6 / 13 | 41.2% | 4.7% / 70.8% | 0.0% / 37.9% | 74.5% | gender 56%, age 21%, proportions 19% | 174 |
| all_matched_wide | women | 216 of 216 | 99.1% | 6 / 12 | 40.3% | 4.2% / 17.5% | 0.0% / 22.8% | 69.0% | firmness 52%, gender 27%, proportions 10% | 217 |
| all_matched_wide | men | 216 of 216 | 100.0% | 6 / 12 | 63.0% | 1.8% / 13.9% | 0.0% / 11.3% | 42.6% | gender 24%, proportions 21%, muscle 1% | 160 |
<!-- /table:fit_conv -->

The search stops on its tolerance (a batch of three more starts lowered the best cost by 3% or less) for 98.6% to 100% of subjects in every run, a median of 6 starts, never more than 13. All 1,296 fits were read: every subject of every run has a fitted body that the tape could read in both poses, so no subject is dropped from any table (the first pass lost the ten heaviest men in `direct_only` to a single unreadable start body; with the best of several starts none is lost, and no table here is renormalised over survivors).

The starts do not all land in one place, so the fit is a good fit and not a proven best one. In `all_matched` the two best starts of a subject agree within 3% of each other for 53% of women and 67% of men; the second best is a median 2.8% (women) and 1.4% (men) of the cost behind the best, and 13% behind or more for one subject in ten. In `direct_only`, where only five measures constrain nine parameters, the two best starts agree within 3% for 33% (women) and 41% (men), and the second best is a median 7.6% and 4.7% behind and more than 114% and 71% behind for one subject in ten: many bodies fit the five direct measures about equally and the weak pull towards the middle of each range decides between them, so the held-out proxy errors of `direct_only` are the errors of the bodies this search settles on, not of every body that matches those five measures. The first three starts alone leave a median 0.8% (women) and 0.0% (men) of the final cost on the table in `all_matched`, up to 19.9% and 12.1% at the 90th percentile, which is what further starts bought. A better search lowers a subject's total cost by an amount this run cannot size beyond that spread, and it can move one measure's error either way. How far a single measure's error moves with the search is not measured here: a cross-run difference is not search noise, because the runs differ in their ranges (women's thigh reads 1.50 [1.33, 1.68] in the trained ranges and 1.87 [1.66, 2.11] in the wide ranges, which contain the trained ones, while hip and waist improve: a trade between measures).

About nine women in ten sit at a range limit on some shape parameter in the trained ranges (gender 81%, firmness 55%, proportions 21% of fits) against 69% in the wide ranges: at the trained ranges the shape space, not the search, is binding for them.

### C2. Fitted to every matched measure

Counts of measures meeting, missing or unresolved against the target, decided by the interval only. The rows counted in `all_matched` are those not fitted in their proxy form: the five direct measures, the navel waist, the natural waist read off the fitted body (never fitted), and the two unfitted mesh measures (the sleeve's surface tape and the girth above the knee). `waist` and `waist_navel` read one ANSUR column and `sleeve_length` and `sleeve_outseam` read one column on two mesh definitions, so the nine counted rows are seven distinct measures. In `direct_only` every measure but the five direct ones is held out, so all of them count.

<!-- table:fit_counts -->
| Run | Sex | Measures counted | Meet the target | Interval spans the target | Miss the target |
| --- | --- | ---: | ---: | ---: | ---: |
| all_matched | women | 9 | 6 | 3 | 0 |
| all_matched | men | 9 | 4 | 2 | 3 |
| direct_only | women | 18 | 6 | 1 | 11 |
| direct_only | men | 17 | 5 | 1 | 11 |
| all_matched_wide | women | 9 | 6 | 3 | 0 |
| all_matched_wide | men | 9 | 4 | 4 | 1 |
<!-- /table:fit_counts -->

Women (arms hanging is ANSUR's posture and decides the result; the 45 degree columns are the capture guide's pose, taped on the same fitted bodies):

<!-- table:fit_all_matched_women -->
| Measure | Match | Fitted to | MAE, arms down (cm) [95% CI] | Bias, arms down (cm) [95% CI] | Within target | MAE, arms at 45 degrees [95% CI] | Bias, arms at 45 degrees [95% CI] | Target MAE | Result, arms down | Result, 45 degrees |
| --- | --- | --- | --- | --- | ---: | --- | --- | ---: | --- | --- |
| `shoulder` | direct | yes | 1.17 [1.04, 1.30] | -0.58 [-0.78, -0.37] | 66.9% | 1.17 [1.04, 1.30] | -0.58 [-0.78, -0.37] | 1.5 | meets | meets |
| `bust` | direct | yes | 1.30 [1.12, 1.51] | +0.95 [+0.73, +1.19] | 78.9% | 1.55 [1.36, 1.76] | +1.37 [+1.14, +1.60] | 2.0 | meets | meets |
| `waist` | proxy | no | 1.73 [1.56, 1.92] | -0.82 [-1.09, -0.53] | 65.3% | 1.73 [1.56, 1.92] | -0.82 [-1.09, -0.53] | 2.0 | meets | meets |
| `hip` | direct | yes | 1.85 [1.63, 2.09] | +1.30 [+1.01, +1.60] | 63.2% | 1.85 [1.63, 2.09] | +1.30 [+1.01, +1.60] | 2.0 | unresolved | unresolved |
| `shoulder_to_bust_point` | proxy | yes | 0.93 [0.80, 1.08] | -0.02 [-0.22, +0.18] | 80.3% | 1.01 [0.87, 1.15] | +0.08 [-0.14, +0.28] | 1.5 | not counted (fitted to its own proxy tape) | not counted (fitted to its own proxy tape) |
| `shoulder_to_waist` | proxy | yes | 1.30 [1.16, 1.45] | +0.02 [-0.22, +0.28] | 63.2% | 1.38 [1.22, 1.55] | +0.11 [-0.15, +0.39] | 1.5 | not counted (fitted to its own proxy tape) | not counted (fitted to its own proxy tape) |
| `half_length` | proxy | yes | 1.00 [0.90, 1.11] | -0.05 [-0.23, +0.13] | 76.7% | 1.05 [0.94, 1.17] | +0.04 [-0.14, +0.23] | 1.5 | not counted (fitted to its own proxy tape) | not counted (fitted to its own proxy tape) |
| `waist_to_knee` | proxy | yes | 1.04 [0.91, 1.16] | +0.55 [+0.37, +0.72] | 74.0% | 1.04 [0.91, 1.16] | +0.55 [+0.37, +0.72] | 1.5 | not counted (fitted to its own proxy tape) | not counted (fitted to its own proxy tape) |
| `gown_length` | proxy | yes | 1.88 [1.75, 2.02] | -1.86 [-2.00, -1.72] | 37.9% | 1.83 [1.69, 1.97] | -1.77 [-1.93, -1.61] | 1.5 | not counted (fitted to its own proxy tape) | not counted (fitted to its own proxy tape) |
| `skirt_length` | proxy | yes | 0.74 [0.65, 0.84] | -0.01 [-0.15, +0.13] | 86.8% | 0.74 [0.65, 0.84] | -0.01 [-0.15, +0.13] | 1.5 | not counted (fitted to its own proxy tape) | not counted (fitted to its own proxy tape) |
| `trouser_length` | proxy | yes | 1.02 [0.91, 1.12] | +0.82 [+0.68, +0.96] | 80.6% | 1.02 [0.91, 1.12] | +0.82 [+0.68, +0.96] | 1.5 | not counted (fitted to its own proxy tape) | not counted (fitted to its own proxy tape) |
| `thigh` | direct | yes | 1.50 [1.33, 1.68] | -1.26 [-1.47, -1.05] | 74.5% | 1.50 [1.33, 1.68] | -1.26 [-1.47, -1.05] | 2.0 | meets | meets |
| `knee` | proxy | yes | 1.89 [1.67, 2.14] | -1.53 [-1.81, -1.25] | 62.5% | 1.89 [1.67, 2.14] | -1.53 [-1.81, -1.25] | 2.0 | not counted (fitted to its own proxy tape) | not counted (fitted to its own proxy tape) |
| `sleeve_length` | direct | yes | 1.51 [1.34, 1.71] | -1.31 [-1.53, -1.10] | 57.4% | 4.11 [3.90, 4.33] | -4.11 [-4.33, -3.90] | 1.5 | unresolved | misses |
| `sleeve_width` | proxy | yes | 1.12 [0.99, 1.26] | +0.02 [-0.18, +0.25] | 83.6% | 1.13 [1.01, 1.27] | +0.09 [-0.12, +0.31] | 2.0 | not counted (fitted to its own proxy tape) | not counted (fitted to its own proxy tape) |
| `waist_navel` | direct | yes | 1.38 [1.23, 1.55] | -0.19 [-0.44, +0.07] | 77.4% | 1.38 [1.23, 1.55] | -0.19 [-0.44, +0.07] | 2.0 | meets | meets |
| `sleeve_outseam` | output | no | 1.10 [0.97, 1.24] | -0.21 [-0.43, -0.00] | 74.3% | 4.11 [3.90, 4.33] | -4.11 [-4.33, -3.90] | 1.5 | meets | misses |
| `knee_above` | output | no | 1.86 [1.64, 2.08] | +0.55 [+0.22, +0.88] | 59.7% | 1.86 [1.64, 2.08] | +0.55 [+0.22, +0.88] | 2.0 | unresolved | unresolved |
<!-- /table:fit_all_matched_women -->

Men:

<!-- table:fit_all_matched_men -->
| Measure | Match | Fitted to | MAE, arms down (cm) [95% CI] | Bias, arms down (cm) [95% CI] | Within target | MAE, arms at 45 degrees [95% CI] | Bias, arms at 45 degrees [95% CI] | Target MAE | Result, arms down | Result, 45 degrees |
| --- | --- | --- | --- | --- | ---: | --- | --- | ---: | --- | --- |
| `shoulder` | direct | yes | 1.09 [0.98, 1.22] | +0.47 [+0.28, +0.66] | 72.4% | 1.09 [0.98, 1.22] | +0.47 [+0.28, +0.66] | 1.5 | meets | meets |
| `chest` | direct | yes | 2.37 [2.08, 2.67] | -2.19 [-2.52, -1.85] | 52.0% | 1.68 [1.47, 1.89] | -0.12 [-0.45, +0.22] | 2.0 | misses | meets |
| `waist` | proxy | no | 1.56 [1.40, 1.75] | +0.85 [+0.59, +1.11] | 71.2% | 1.56 [1.40, 1.75] | +0.85 [+0.59, +1.11] | 2.0 | meets | meets |
| `top_length` | proxy | yes | 1.60 [1.41, 1.80] | +1.37 [+1.14, +1.60] | 58.5% | 1.60 [1.41, 1.80] | +1.37 [+1.14, +1.60] | 1.5 | not counted (fitted to its own proxy tape) | not counted (fitted to its own proxy tape) |
| `thigh` | direct | yes | 2.97 [2.66, 3.29] | -2.74 [-3.11, -2.38] | 39.6% | 2.97 [2.66, 3.29] | -2.74 [-3.11, -2.38] | 2.0 | misses | misses |
| `hip` | direct | yes | 1.88 [1.67, 2.09] | +1.03 [+0.72, +1.33] | 62.9% | 1.88 [1.67, 2.09] | +1.03 [+0.72, +1.33] | 2.0 | unresolved | unresolved |
| `knee` | proxy | yes | 1.90 [1.71, 2.09] | -1.64 [-1.88, -1.40] | 57.7% | 1.90 [1.71, 2.09] | -1.64 [-1.88, -1.40] | 2.0 | not counted (fitted to its own proxy tape) | not counted (fitted to its own proxy tape) |
| `shin` | proxy | yes | 1.41 [1.25, 1.57] | +1.15 [+0.95, +1.35] | 60.4% | 1.41 [1.25, 1.57] | +1.15 [+0.95, +1.35] | 1.5 | not counted (fitted to its own proxy tape) | not counted (fitted to its own proxy tape) |
| `waist_to_knee` | proxy | yes | 1.33 [1.18, 1.49] | -0.75 [-0.98, -0.52] | 64.6% | 1.33 [1.18, 1.49] | -0.75 [-0.98, -0.52] | 1.5 | not counted (fitted to its own proxy tape) | not counted (fitted to its own proxy tape) |
| `trouser_length` | proxy | yes | 1.43 [1.27, 1.60] | +0.37 [+0.11, +0.63] | 63.5% | 1.43 [1.27, 1.60] | +0.37 [+0.11, +0.63] | 1.5 | not counted (fitted to its own proxy tape) | not counted (fitted to its own proxy tape) |
| `trouser_inseam` | proxy | yes | 1.70 [1.52, 1.90] | +1.24 [+0.98, +1.49] | 50.6% | 1.70 [1.52, 1.90] | +1.24 [+0.98, +1.49] | 1.5 | not counted (fitted to its own proxy tape) | not counted (fitted to its own proxy tape) |
| `biceps` | proxy | yes | 1.64 [1.46, 1.83] | +0.87 [+0.60, +1.14] | 67.1% | 1.65 [1.47, 1.84] | +0.91 [+0.64, +1.18] | 2.0 | not counted (fitted to its own proxy tape) | not counted (fitted to its own proxy tape) |
| `sleeve_length` | direct | yes | 1.45 [1.27, 1.62] | -0.08 [-0.35, +0.19] | 60.3% | 3.23 [2.98, 3.47] | -3.16 [-3.42, -2.90] | 1.5 | unresolved | misses |
| `neck` | proxy | yes | 1.95 [1.77, 2.15] | +1.84 [+1.65, +2.06] | 59.8% | 1.83 [1.65, 2.02] | +1.68 [+1.49, +1.90] | 2.0 | not counted (fitted to its own proxy tape) | not counted (fitted to its own proxy tape) |
| `waist_navel` | direct | yes | 1.59 [1.42, 1.78] | +0.90 [+0.63, +1.16] | 71.0% | 1.59 [1.42, 1.78] | +0.90 [+0.63, +1.16] | 2.0 | meets | meets |
| `sleeve_outseam` | output | no | 1.93 [1.73, 2.14] | +1.38 [+1.11, +1.66] | 46.5% | 3.30 [3.06, 3.55] | -3.24 [-3.50, -2.98] | 1.5 | misses | misses |
| `knee_above` | output | no | 1.48 [1.31, 1.65] | -0.35 [-0.63, -0.08] | 73.5% | 1.48 [1.31, 1.65] | -0.35 [-0.63, -0.08] | 2.0 | meets | meets |
<!-- /table:fit_all_matched_men -->

- **Women: nothing counted misses.** The counted rows exclude those fitted to their own proxy tape; applied to every row, the rule adds `gown_length` as a miss (below). Of nine counted rows six meet the target (shoulder, bust, natural waist, navel waist, thigh, and the surface-tape sleeve) and three are unresolved: hip (1.85 cm [1.63, 2.09]), the chord sleeve (1.51 [1.34, 1.71]) and the girth above the knee (1.86 [1.64, 2.08]). The fit reproduces every proxy length it was told but `gown_length`, which stays 1.9 cm short (bias -1.86 [-2.00, -1.72]; MAE 1.88, worse than the height-only guess of 0.84): the gown proxy (cervicale height minus malleolus height) does not describe the mesh's gown line, and the cause is not isolated here.
- **Men: three counted misses, in the arms-down pose (four with `trouser_inseam`, fitted to its own proxy and still 1.70 [1.52, 1.90]).** Chest (2.37 [2.08, 2.67], bias -2.19 [-2.52, -1.85]), thigh (2.97 [2.66, 3.29], bias -2.74 [-3.11, -2.38]) and the surface-tape sleeve (1.93 [1.73, 2.14], bias +1.38 [+1.11, +1.66]) miss; hip and the chord sleeve are unresolved. The chest is a trade, not a limit: when only the five direct measures compete (`direct_only`) the same shape space reads men's chest at 0.58 [0.49, 0.67], and it gives up 2 cm of it to hold neck, arm and thigh girths together. The same bodies' chest girth also changes with the pose (C3).
- **Proxy lengths, fitted to their own tape, are not counted and come within 0.7 to 1.9 cm of it.** Two lie wholly above the 1.5 cm target even so: women's `gown_length` 1.88 [1.75, 2.02] and men's `trouser_inseam` 1.70 [1.52, 1.90]; men's `top_length` 1.60 [1.41, 1.80] spans it. The rest show the shape space can carry these lengths; none says how well a photo reads them.
- **The mesh knee is a level difference.** The girth at the knee joint reads 1.5 to 1.6 cm under ANSUR's suprapatella girth (bias -1.53 women, -1.64 men); the girth 3 cm above the joint reads +0.55 [+0.22, +0.88] (women, unresolved) and -0.35 [-0.63, -0.08] (men, meets). On the same fitted mesh the girth above the knee exceeds the joint's by +2.08 [+1.95, +2.21] (women) and +1.29 [+1.16, +1.41] cm (men), so the level accounts for the gap at that offset. The 3 cm is a constant chosen in code (`landmarks.py`), not derived: ANSUR's own columns put the mid-patella 1.69 cm (women) and 0.33 cm (men) below the lateral femoral epicondyle height on average, so the right offset may differ by sex (women's +0.55 against men's -0.35 is consistent with a smaller one for women).
- **The navel against the natural waist, on one mesh, is small.** Girth at the navel minus girth at the natural waist on the same fitted body is +0.62 [+0.53, +0.72] cm (women) and +0.04 [+0.02, +0.07] (men), and the navel lies 0.40 and 0.53 cm below the waist ring, so the definition moves the waist by under 0.7 cm. The natural waist read off the fitted bodies, which the fit was never told, meets the target for both sexes (1.73 [1.56, 1.92] women, 1.56 [1.40, 1.75] men). The gap between real navel waists and the nearest synthetic body's in B (median +1.3 cm women, +1.0 men, both sides taped at the navel) is therefore the population, not the definition.

<!-- table:fit_offsets -->
| Sex | Same fitted mesh, arms down (cm) | Mean [95% CI] | p10 / p90 | Bodies |
| --- | --- | --- | ---: | ---: |
| women | navel minus natural waist girth | +0.62 [+0.53, +0.72] | -0.17 / +1.38 | 216 |
| women | navel minus waist level | -0.40 [-0.46, -0.34] | -0.84 / +0.14 | 216 |
| women | knee above minus knee girth | +2.08 [+1.95, +2.21] | +0.72 / +3.97 | 216 |
| women | sleeve surface minus chord | +1.10 [+1.07, +1.13] | +0.79 / +1.64 | 216 |
| men | navel minus natural waist girth | +0.04 [+0.02, +0.07] | -0.07 / +0.32 | 216 |
| men | navel minus waist level | -0.53 [-0.60, -0.46] | -1.00 / -0.00 | 216 |
| men | knee above minus knee girth | +1.29 [+1.16, +1.41] | +0.27 / +2.46 | 216 |
| men | sleeve surface minus chord | +1.46 [+1.40, +1.51] | +1.05 / +1.94 | 216 |
<!-- /table:fit_offsets -->

### C3. The arm, and the pose

ANSUR II's own arm segments (acromion to radiale plus radiale to stylion) against its own sleeve outseam, over all 6,068 subjects:

<!-- table:segments -->
| Sex | Subjects | Acromion to radiale (cm, median) | Radiale to stylion | Sum | Sleeve outseam | Sum minus outseam, mean [95% CI] |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| women | 1986 | 31.1 | 24.1 | 55.1 | 54.2 | +0.90 [+0.86, +0.93] |
| men | 4082 | 33.5 | 26.7 | 60.2 | 59.2 | +1.00 [+0.97, +1.03] |
<!-- /table:segments -->

The outseam is the shorter by 0.9 cm (women) and 1.0 cm (men), so the dataset is self-consistent to about a centimetre; that cannot explain a larger gap and does not test the mesh's definition. ANSUR takes the outseam with the arms straight and hanging, palms forward, elbows lightly touching the sides: a tape from the acromion to the stylion that follows the surface of the shoulder and deltoid and spans the hollows down the arm (handbook 6.4.74); the mesh's `sleeve_length` is a chord, straight segments from an acromion point 2 cm outboard of the joint to the elbow and wrist joint centres (`benchmark/body_truth.py`). `landmarks.sleeve_outseam` takes ANSUR's definition on the mesh: a taut tape pulled over the outside of the arm in planes through the acromion and the wrist (-30, 0 and +30 degrees about that line, averaged), spanning the hollows (its behaviour is tested on a cylinder and dome in `tests_anny/test_dataset_validation.py`). Both definitions on the same fitted bodies, in both poses, against ANSUR:

<!-- table:fit_sleeve -->
| Sex | Mesh definition | Pose | Bias against ANSUR (cm) [95% CI] | MAE (cm) [95% CI] |
| --- | --- | --- | --- | --- |
| women | joint chord (acromion, elbow, wrist) | arms down | -1.31 [-1.53, -1.10] | 1.51 [1.34, 1.71] |
| women | joint chord (acromion, elbow, wrist) | 45 degrees | -4.11 [-4.33, -3.90] | 4.11 [3.90, 4.33] |
| women | surface tape (over the deltoid, spanning the elbow) | arms down | -0.21 [-0.43, -0.00] | 1.10 [0.97, 1.24] |
| women | surface tape (over the deltoid, spanning the elbow) | 45 degrees | -4.11 [-4.33, -3.90] | 4.11 [3.90, 4.33] |
| men | joint chord (acromion, elbow, wrist) | arms down | -0.08 [-0.35, +0.19] | 1.45 [1.27, 1.62] |
| men | joint chord (acromion, elbow, wrist) | 45 degrees | -3.16 [-3.42, -2.90] | 3.23 [2.98, 3.47] |
| men | surface tape (over the deltoid, spanning the elbow) | arms down | +1.38 [+1.11, +1.66] | 1.93 [1.73, 2.14] |
| men | surface tape (over the deltoid, spanning the elbow) | 45 degrees | -3.24 [-3.50, -2.98] | 3.30 [3.06, 3.55] |
<!-- /table:fit_sleeve -->

Pose against pose on the same fitted bodies, for the measures that could change with it (the ANSUR value cancels in the first column):

<!-- table:fit_pose -->
| Sex | Measure | Same body: 45 degrees minus arms down (cm) [95% CI] | Against ANSUR, arms down: bias [95% CI] | Against ANSUR, 45 degrees: bias [95% CI] |
| --- | --- | --- | --- | --- |
| women | `bust` | +0.42 [+0.35, +0.49] | +0.95 [+0.73, +1.19] | +1.37 [+1.14, +1.60] |
| women | `shoulder` | +0.00 [+0.00, +0.00] | -0.58 [-0.78, -0.37] | -0.58 [-0.78, -0.37] |
| women | `sleeve_length` | -2.80 [-2.83, -2.77] | -1.31 [-1.53, -1.10] | -4.11 [-4.33, -3.90] |
| women | `sleeve_outseam` | -3.90 [-3.95, -3.85] | -0.21 [-0.43, -0.00] | -4.11 [-4.33, -3.90] |
| women | `sleeve_width` | +0.07 [+0.06, +0.08] | +0.02 [-0.18, +0.25] | +0.09 [-0.12, +0.31] |
| women | `waist_navel` | +0.00 [+0.00, +0.00] | -0.19 [-0.44, +0.07] | -0.19 [-0.44, +0.07] |
| men | `chest` | +2.07 [+1.98, +2.16] | -2.19 [-2.52, -1.85] | -0.12 [-0.45, +0.22] |
| men | `shoulder` | -0.00 [-0.00, +0.00] | +0.47 [+0.28, +0.66] | +0.47 [+0.28, +0.66] |
| men | `sleeve_length` | -3.08 [-3.15, -3.01] | -0.08 [-0.35, +0.19] | -3.16 [-3.42, -2.90] |
| men | `sleeve_outseam` | -4.61 [-4.71, -4.52] | +1.38 [+1.11, +1.66] | -3.24 [-3.50, -2.98] |
| men | `biceps` | +0.04 [+0.04, +0.04] | +0.87 [+0.60, +1.14] | +0.91 [+0.64, +1.18] |
| men | `waist_navel` | +0.00 [+0.00, +0.00] | +0.90 [+0.63, +1.16] | +0.90 [+0.63, +1.16] |
<!-- /table:fit_pose -->

- **The 3 to 4 cm arm gap of the first pass was pose, not the arm.** Taped with the arms hanging, as ANSUR's tape is, the chord sleeve of the bodies fitted to the tape is -1.31 [-1.53, -1.10] cm (women, unresolved) and -0.08 [-0.35, +0.19] cm (men, unresolved) from it. Raised to 45 degrees the same bodies' chord is 2.80 [2.77, 2.83] cm (women) and 3.08 [3.01, 3.15] cm (men) shorter, which puts it 3.2 to 4.1 cm under ANSUR: raising the arm moves the elbow towards the acromion point on the shoulder cap. A body fitted to a real arm length reproduces it, so Anny's arm is not too short for the stature. The first pass's "Anny's arms are short" (B, real median 54.2 cm against 49.5 cm) read the same pose effect as a proportion: the synthetic truth is taped on the front-pose mesh (`benchmark/synth/generate.py`), whose arms train-v3 draws at 15 to 85 degrees (median 49.9).
- **Definition is a smaller part.** The surface tape reads 1.10 [1.07, 1.13] cm (women) and 1.46 [1.40, 1.51] cm (men) longer than the chord on the same fitted mesh. Against ANSUR it is unbiased for women (-0.21 [-0.43, 0.00], meets) and overshoots for men (+1.38 [+1.11, +1.66], misses). That does not show the chord is the better definition: the chord was a fitted target (Fitted to = yes), so its arms-down bias is near zero by construction and the surface tape inherits the 1.10 and 1.46 cm on top. The handbook's "straight-line distance" and ANSUR's own segments (their sum is 0.9 and 1.0 cm longer than the outseam) point to a tape shorter than an arc over the deltoid, but which mesh definition matches ANSUR's tape is not settled here.
- **Proportion is the remainder, and it is small.** When only the five direct measures compete the chord sleeve is fitted to -0.23 [-0.33, -0.13] (women) and +0.61 [+0.41, +0.82] cm (men), so what is left in `all_matched` (women -1.31) is the trade with the other measures the shape space cannot hold together.
- **Men's chest depends on pose; shoulder and arm girth do not.** The same body's chest girth is 2.07 [1.98, 2.16] cm larger with the arms at 45 degrees than hanging (women's bust 0.42 [0.35, 0.49]); shoulder breadth does not change (0.00) and the arm girths change by 0.04 to 0.07 cm. The estimator tapes its fitted mesh in the 45 degree pose, so its sleeve is read 2.8 to 3.9 cm shorter, and its men's chest about 2 cm larger, than the same body taped as ANSUR tapes it.

<!-- table:fit_sleeve_runs -->
| Sex | Run | Measure | Fitted to | Bias against ANSUR, arms down (cm) [95% CI] |
| --- | --- | --- | --- | --- |
| women | all_matched | `sleeve_length` | yes | -1.31 [-1.53, -1.10] |
| women | all_matched | `sleeve_outseam` | no | -0.21 [-0.43, -0.00] |
| women | direct_only | `sleeve_length` | yes | -0.23 [-0.33, -0.13] |
| women | direct_only | `sleeve_outseam` | no | +1.20 [+1.08, +1.32] |
| men | all_matched | `sleeve_length` | yes | -0.08 [-0.35, +0.19] |
| men | all_matched | `sleeve_outseam` | no | +1.38 [+1.11, +1.66] |
| men | direct_only | `sleeve_length` | yes | +0.61 [+0.41, +0.82] |
| men | direct_only | `sleeve_outseam` | no | +2.83 [+2.57, +3.09] |
<!-- /table:fit_sleeve_runs -->

### C4. Against the guess from height

The prior is computed on the same 216 subjects per sex the fit was scored on, with the same weights (it is the cross-validated prediction of D, read off these subjects), so fit and guess are on one population; every figure is a weighted MAE with a 95% interval from the same bootstrap, and the pass or miss above uses the weighted MAE.

<!-- table:fit_vs_prior -->
| Sex | Measure | Fitted to every matched measure, MAE [95% CI] | Height only [95% CI] | Height and measured weight [95% CI] | Height and reported weight [95% CI] | Fitted to its own tape |
| --- | --- | --- | --- | --- | --- | --- |
| women | `shoulder` | 1.17 [1.04, 1.30] | 1.15 [1.02, 1.29] | 1.14 [1.01, 1.26] | 1.13 [1.01, 1.26] | yes |
| women | `bust` | 1.30 [1.12, 1.51] | 6.37 [5.79, 6.96] | 3.40 [3.01, 3.77] | 3.77 [3.35, 4.16] | yes |
| women | `waist` | 1.73 [1.56, 1.92] | 7.62 [6.90, 8.37] | 3.87 [3.48, 4.29] | 4.38 [3.89, 4.91] | no |
| women | `hip` | 1.85 [1.63, 2.09] | 5.47 [4.95, 6.02] | 2.13 [1.90, 2.38] | 2.46 [2.19, 2.77] | yes |
| women | `shoulder_to_bust_point` | 0.93 [0.80, 1.08] | 1.73 [1.52, 1.96] | 1.71 [1.49, 1.93] | 1.71 [1.49, 1.93] | yes |
| women | `shoulder_to_waist` | 1.30 [1.16, 1.45] | 1.83 [1.65, 2.04] | 1.67 [1.49, 1.87] | 1.71 [1.53, 1.92] | yes |
| women | `half_length` | 1.00 [0.90, 1.11] | 1.85 [1.64, 2.09] | 1.85 [1.63, 2.07] | 1.85 [1.63, 2.07] | yes |
| women | `waist_to_knee` | 1.04 [0.91, 1.16] | 1.52 [1.37, 1.68] | 1.43 [1.29, 1.59] | 1.46 [1.32, 1.62] | yes |
| women | `gown_length` | 1.88 [1.75, 2.02] | 0.84 [0.75, 0.95] | 0.85 [0.76, 0.95] | 0.85 [0.76, 0.95] | yes |
| women | `skirt_length` | 0.74 [0.65, 0.84] | 1.47 [1.31, 1.64] | 1.40 [1.24, 1.57] | 1.41 [1.25, 1.58] | yes |
| women | `trouser_length` | 1.02 [0.91, 1.12] | 1.47 [1.31, 1.64] | 1.40 [1.24, 1.57] | 1.41 [1.25, 1.58] | yes |
| women | `thigh` | 1.50 [1.33, 1.68] | 4.08 [3.74, 4.46] | 1.69 [1.50, 1.87] | 1.88 [1.67, 2.11] | yes |
| women | `knee` | 1.89 [1.67, 2.14] | 2.57 [2.32, 2.85] | 1.39 [1.24, 1.55] | 1.50 [1.34, 1.67] | yes |
| women | `sleeve_length` | 1.51 [1.34, 1.71] | 1.39 [1.23, 1.57] | 1.38 [1.22, 1.57] | 1.38 [1.21, 1.56] | yes |
| women | `sleeve_width` | 1.12 [0.99, 1.26] | 2.18 [1.96, 2.40] | 1.01 [0.89, 1.13] | 1.16 [1.03, 1.30] | yes |
| women | `waist_navel` | 1.38 [1.23, 1.55] | 7.62 [6.90, 8.37] | 3.87 [3.48, 4.29] | 4.38 [3.89, 4.91] | yes |
| men | `shoulder` | 1.09 [0.98, 1.22] | 1.19 [1.05, 1.33] | 1.08 [0.95, 1.20] | 1.07 [0.95, 1.20] | yes |
| men | `chest` | 2.37 [2.08, 2.67] | 6.77 [6.19, 7.40] | 2.49 [2.20, 2.77] | 2.82 [2.48, 3.13] | yes |
| men | `waist` | 1.56 [1.40, 1.75] | 8.43 [7.71, 9.15] | 3.18 [2.80, 3.55] | 3.57 [3.14, 4.04] | no |
| men | `top_length` | 1.60 [1.41, 1.80] | 1.99 [1.78, 2.20] | 1.82 [1.63, 2.03] | 1.80 [1.61, 2.02] | yes |
| men | `thigh` | 2.97 [2.66, 3.29] | 4.51 [4.05, 5.00] | 1.84 [1.67, 2.04] | 2.16 [1.97, 2.36] | yes |
| men | `hip` | 1.88 [1.67, 2.09] | 5.63 [5.11, 6.22] | 2.07 [1.85, 2.31] | 2.40 [2.13, 2.69] | yes |
| men | `knee` | 1.90 [1.71, 2.09] | 2.54 [2.29, 2.81] | 1.21 [1.08, 1.35] | 1.30 [1.17, 1.45] | yes |
| men | `shin` | 1.41 [1.25, 1.57] | 1.21 [1.10, 1.34] | 1.19 [1.08, 1.32] | 1.19 [1.08, 1.32] | yes |
| men | `waist_to_knee` | 1.33 [1.18, 1.49] | 1.51 [1.35, 1.67] | 1.50 [1.35, 1.67] | 1.49 [1.34, 1.65] | yes |
| men | `trouser_length` | 1.43 [1.27, 1.60] | 1.83 [1.63, 2.05] | 1.78 [1.58, 1.98] | 1.77 [1.58, 1.97] | yes |
| men | `trouser_inseam` | 1.70 [1.52, 1.90] | 1.97 [1.74, 2.21] | 1.91 [1.68, 2.14] | 1.90 [1.68, 2.13] | yes |
| men | `biceps` | 1.64 [1.46, 1.83] | 2.73 [2.42, 3.04] | 1.47 [1.28, 1.67] | 1.51 [1.32, 1.71] | yes |
| men | `sleeve_length` | 1.45 [1.27, 1.62] | 1.40 [1.25, 1.56] | 1.40 [1.25, 1.56] | 1.40 [1.25, 1.56] | yes |
| men | `neck` | 1.95 [1.77, 2.15] | 1.88 [1.68, 2.09] | 1.13 [1.00, 1.28] | 1.19 [1.04, 1.34] | yes |
| men | `waist_navel` | 1.59 [1.42, 1.78] | 8.43 [7.71, 9.15] | 3.18 [2.80, 3.55] | 3.57 [3.14, 4.04] | yes |
<!-- /table:fit_vs_prior -->

- **On girths the fitted body beats the guess from height by 3 to 6 cm, and the guess from height and a reported weight by 1 to 3 cm in most places.** Bust 1.30 against 6.37 and 3.77, waist 1.73 against 7.62 and 4.38, hip 1.85 against 5.47 and 2.46 (women); men's chest 2.37 against 6.77 and 2.82, hip 1.88 against 5.63 and 2.40. Where the two meet the fit does not win: men's thigh (2.97 against 2.16 with a reported weight) and women's thigh (1.50 against 1.88, intervals overlapping). Men's neck, a girth, ties the guess from height (1.95 [1.77, 2.15] against 1.88 [1.68, 2.09]).
- **On lengths the oracle mesh is no better than the guess for the direct ones.** Shoulder (1.17 against 1.15 women, 1.09 against 1.19 men), sleeve (1.51 against 1.39, 1.45 against 1.40) and men's shin, a proxy (1.41 against 1.21, intervals overlapping), tie it or fall behind. The guess here is from the measured stature; from a typed height it is worse (D). It is clearly better on women's `shoulder_to_bust_point`, `half_length`, `skirt_length`, `trouser_length`, `waist_to_knee` and men's `trouser_length`, and clearly worse on women's `gown_length` (1.88 against 0.84), whose proxy the mesh does not follow.

### C5. Held out: the proxy definitions without fitting to them (`direct_only`)

The five direct measures (shoulder, chest or bust, hip, thigh, sleeve) are fitted and every other measure is read off the resulting body. The navel waist is also held out here (its definition is direct, but it is not among the five).

<!-- table:fit_heldout -->
| Sex | Measure | Match | Bias (cm) [95% CI] | MAE (cm) | p90 (cm) | MAE when fitted to every matched measure [95% CI] |
| --- | --- | --- | --- | ---: | ---: | --- |
| women | `waist` | proxy | -4.46 [-5.33, -3.61] | 6.03 | 14.59 | 1.73 [1.56, 1.92] |
| women | `shoulder_to_bust_point` | proxy | -2.45 [-2.84, -2.06] | 2.99 | 5.96 | 0.93 [0.80, 1.08] |
| women | `shoulder_to_waist` | proxy | -2.72 [-3.24, -2.16] | 3.85 | 6.92 | 1.30 [1.16, 1.45] |
| women | `half_length` | proxy | -2.61 [-3.24, -1.96] | 4.33 | 8.79 | 1.00 [0.90, 1.11] |
| women | `waist_to_knee` | proxy | +0.90 [+0.46, +1.35] | 2.41 | 5.32 | 1.04 [0.91, 1.16] |
| women | `gown_length` | proxy | -3.26 [-3.50, -3.02] | 3.32 | 5.32 | 1.88 [1.75, 2.02] |
| women | `skirt_length` | proxy | +0.35 [+0.09, +0.61] | 1.46 | 3.10 | 0.74 [0.65, 0.84] |
| women | `trouser_length` | proxy | +1.44 [+1.19, +1.69] | 1.85 | 3.74 | 1.02 [0.91, 1.12] |
| women | `knee` | proxy | -1.24 [-1.69, -0.78] | 2.72 | 6.83 | 1.89 [1.67, 2.14] |
| women | `sleeve_width` | proxy | +4.15 [+3.26, +5.39] | 4.58 | 9.79 | 1.12 [0.99, 1.26] |
| women | `waist_navel` | direct | -3.62 [-4.58, -2.69] | 5.94 | 14.90 | 1.38 [1.23, 1.55] |
| men | `waist` | proxy | -1.76 [-2.51, -0.95] | 4.54 | 9.67 | 1.56 [1.40, 1.75] |
| men | `top_length` | proxy | +2.48 [+1.93, +3.05] | 3.58 | 8.82 | 1.60 [1.41, 1.80] |
| men | `knee` | proxy | +0.11 [-0.24, +0.47] | 1.87 | 4.25 | 1.90 [1.71, 2.09] |
| men | `shin` | proxy | +2.44 [+2.08, +2.79] | 2.84 | 5.76 | 1.41 [1.25, 1.57] |
| men | `waist_to_knee` | proxy | -1.50 [-2.01, -0.96] | 3.04 | 6.13 | 1.33 [1.18, 1.49] |
| men | `trouser_length` | proxy | +1.11 [+0.73, +1.50] | 2.21 | 4.44 | 1.43 [1.27, 1.60] |
| men | `trouser_inseam` | proxy | +2.35 [+1.88, +2.81] | 3.25 | 6.15 | 1.70 [1.52, 1.90] |
| men | `biceps` | proxy | +10.82 [+8.56, +13.38] | 11.05 | 14.32 | 1.64 [1.46, 1.83] |
| men | `neck` | proxy | +6.26 [+5.79, +6.70] | 6.32 | 9.75 | 1.95 [1.77, 2.15] |
| men | `waist_navel` | direct | -1.82 [-2.55, -1.07] | 4.31 | 8.85 | 1.59 [1.42, 1.78] |
<!-- /table:fit_heldout -->

The held-out errors are large for everything the five measures do not fix: waist (navel) 5.94 (women) and 4.31 (men), natural waist 6.03 and 4.54, women's `half_length` 4.33 and `shoulder_to_waist` 3.85, men's `shin` 2.84, `trouser_inseam` 3.25, `top_length` 3.58 and `waist_to_knee` 3.04. For the girths the sign says it is the shape space, not the definition: men's neck is +6.26 [+5.79, +6.70] and flexed biceps +10.82 [+8.56, +13.38] cm larger on the mesh than on the man, although a relaxed arm taped on the mesh is smaller than a flexed one on a man by definition, so a body that matches the five direct measures carries far too much arm and neck. A chest, hip and thigh do not determine a waist or arm girth in this shape space, which is the case for taking a waist measurement from the photo (or a typed weight) and not from the other girths. With every measure told (`all_matched`) the same measures are fitted to 1 to 2 cm, so the information is in the tape values, not in the mesh's shape space.

### C6. Wider parameter ranges

`all_matched_wide` repeats `all_matched` with the ranges `BodyBuilder` allows; only gender (0.5 to 1.0 and 0.0 to 0.5), age (0 to 1) and proportions (0 to 1) are wider than the trained ranges, and muscle and weight are the same.

<!-- table:fit_wide -->
| Sex | Measure | MAE (cm), trained ranges [95% CI] | MAE (cm), wide ranges [95% CI] |
| --- | --- | --- | --- |
| women | `shoulder` | 1.17 [1.04, 1.30] | 1.07 [0.95, 1.20] |
| women | `bust` | 1.30 [1.12, 1.51] | 1.21 [1.05, 1.37] |
| women | `waist` | 1.73 [1.56, 1.92] | 1.08 [0.95, 1.22] |
| women | `hip` | 1.85 [1.63, 2.09] | 1.28 [1.13, 1.44] |
| women | `shoulder_to_bust_point` | 0.93 [0.80, 1.08] | 0.95 [0.83, 1.08] |
| women | `shoulder_to_waist` | 1.30 [1.16, 1.45] | 1.35 [1.21, 1.49] |
| women | `half_length` | 1.00 [0.90, 1.11] | 1.00 [0.88, 1.13] |
| women | `waist_to_knee` | 1.04 [0.91, 1.16] | 0.88 [0.79, 0.99] |
| women | `gown_length` | 1.88 [1.75, 2.02] | 1.62 [1.48, 1.76] |
| women | `skirt_length` | 0.74 [0.65, 0.84] | 0.71 [0.62, 0.79] |
| women | `trouser_length` | 1.02 [0.91, 1.12] | 0.80 [0.72, 0.88] |
| women | `thigh` | 1.50 [1.33, 1.68] | 1.87 [1.66, 2.11] |
| women | `knee` | 1.89 [1.67, 2.14] | 1.81 [1.59, 2.03] |
| women | `sleeve_length` | 1.51 [1.34, 1.71] | 1.37 [1.21, 1.55] |
| women | `sleeve_width` | 1.12 [0.99, 1.26] | 1.15 [1.03, 1.29] |
| women | `waist_navel` | 1.38 [1.23, 1.55] | 0.97 [0.86, 1.10] |
| men | `shoulder` | 1.09 [0.98, 1.22] | 1.05 [0.93, 1.18] |
| men | `chest` | 2.37 [2.08, 2.67] | 2.28 [1.98, 2.58] |
| men | `waist` | 1.56 [1.40, 1.75] | 1.25 [1.11, 1.41] |
| men | `top_length` | 1.60 [1.41, 1.80] | 1.38 [1.21, 1.56] |
| men | `thigh` | 2.97 [2.66, 3.29] | 1.91 [1.69, 2.14] |
| men | `hip` | 1.88 [1.67, 2.09] | 2.12 [1.93, 2.31] |
| men | `knee` | 1.90 [1.71, 2.09] | 1.77 [1.58, 1.96] |
| men | `shin` | 1.41 [1.25, 1.57] | 1.59 [1.43, 1.75] |
| men | `waist_to_knee` | 1.33 [1.18, 1.49] | 1.19 [1.06, 1.33] |
| men | `trouser_length` | 1.43 [1.27, 1.60] | 1.39 [1.22, 1.57] |
| men | `trouser_inseam` | 1.70 [1.52, 1.90] | 1.72 [1.55, 1.90] |
| men | `biceps` | 1.64 [1.46, 1.83] | 1.68 [1.45, 1.93] |
| men | `sleeve_length` | 1.45 [1.27, 1.62] | 1.40 [1.23, 1.58] |
| men | `neck` | 1.95 [1.77, 2.15] | 1.39 [1.23, 1.57] |
| men | `waist_navel` | 1.59 [1.42, 1.78] | 1.21 [1.07, 1.37] |
<!-- /table:fit_wide -->

Widening gender, age and proportions lowers women's hip from 1.85 to 1.28 and waist from 1.73 to 1.08, men's thigh from 2.97 [2.66, 3.29] to 1.91 [1.69, 2.14] (from a miss to unresolved: the interval spans 2.0), neck 1.95 to 1.39 and waist 1.56 to 1.25, and leaves chest and sleeves about where they were; women's thigh and men's hip and shin get worse, by up to 0.4 cm, a trade between measures rather than search noise. The counts become women 6 meet and 3 unresolved, men 4 meet, 4 unresolved and 1 miss (chest). Which of the three ranges does the work is not separated here.

### C7. Black subjects (DODRace 2)

Women n = 73 (others 143), men n = 26 (others 190); the fit's bias on the arms-down pose, Black minus other subjects, with height and weight held fixed, kept only where that interval excludes zero and the difference is at least 0.5 cm:

<!-- table:fit_race -->
| Sex | Measure | Black subjects | Other subjects | Black minus other (cm), raw [95% CI] | Black minus other (cm), height and weight held fixed [95% CI] |
| --- | --- | ---: | ---: | --- | --- |
| women | `gown_length` | 73 | 143 | -0.48 [-0.76, -0.18] | -0.53 [-0.80, -0.24] |
| women | `skirt_length` | 73 | 143 | -0.52 [-0.84, -0.17] | -0.54 [-0.86, -0.20] |
| women | `knee` | 73 | 143 | -1.56 [-2.19, -0.97] | -1.32 [-1.90, -0.79] |
| women | `knee_above` | 73 | 143 | -1.76 [-2.43, -1.10] | -1.65 [-2.30, -1.01] |
| men | `chest` | 26 | 190 | +1.09 [+0.40, +1.74] | +1.33 [+0.65, +2.03] |
| men | `waist` | 26 | 190 | +1.21 [+0.48, +2.01] | +1.11 [+0.41, +1.88] |
| men | `top_length` | 26 | 190 | +1.38 [+0.30, +2.34] | +1.50 [+0.63, +2.36] |
| men | `thigh` | 26 | 190 | -3.07 [-4.72, -1.64] | -2.60 [-3.74, -1.60] |
| men | `hip` | 26 | 190 | -2.44 [-3.53, -1.54] | -2.55 [-3.71, -1.57] |
| men | `shin` | 26 | 190 | -0.77 [-1.54, +0.05] | -0.92 [-1.46, -0.30] |
| men | `trouser_length` | 26 | 190 | -1.44 [-2.17, -0.75] | -1.47 [-2.23, -0.77] |
| men | `trouser_inseam` | 26 | 190 | -1.90 [-2.70, -1.00] | -2.00 [-2.76, -1.09] |
| men | `sleeve_length` | 26 | 190 | -0.87 [-1.85, +0.18] | -1.14 [-1.82, -0.32] |
| men | `waist_navel` | 26 | 190 | +1.34 [+0.67, +2.10] | +1.25 [+0.60, +1.99] |
<!-- /table:fit_race -->

The table is of signed bias (the mesh reads high or low for one group more than the other), not of error size, and it keeps a measure only where an interval excludes zero, out of about 18 measures per sex, so a kept row is partly selected for being large. The error size, weighted MAE on the same fits, Black against other subjects: women's hip 2.10 against 1.72 cm, knee 2.74 against 1.45, bust 1.42 against 1.24, gown 2.20 against 1.72, thigh 1.37 against 1.56; men's thigh 5.14 against 2.70, waist 2.08 against 1.50, `top_length` 2.48 against 1.49, sleeve 1.83 against 1.40, chest 1.67 against 2.46 (better), hip 1.47 against 1.93, `trouser_inseam` 1.61 against 1.72 and shin 1.29 against 1.42 (no worse). So for Black men the mesh is off more on thigh, waist, trunk length and sleeve, and not on chest, hip, inseam or shin; for Black women it is off more on hip and knee. These rest on 26 men and 73 women, with no interval on the MAE differences, so they are indicative. The D comparison of the prior (people's tape) is the better evidence on how Black and other soldiers differ.

### C8. Full tables of the other two runs

`direct_only`, women:

<!-- table:fit_direct_only_women -->
| Measure | Match | Fitted to | MAE, arms down (cm) [95% CI] | Bias, arms down (cm) [95% CI] | Within target | MAE, arms at 45 degrees [95% CI] | Bias, arms at 45 degrees [95% CI] | Target MAE | Result, arms down | Result, 45 degrees |
| --- | --- | --- | --- | --- | ---: | --- | --- | ---: | --- | --- |
| `shoulder` | direct | yes | 0.56 [0.45, 0.66] | -0.45 [-0.57, -0.33] | 86.4% | 0.56 [0.45, 0.66] | -0.45 [-0.57, -0.33] | 1.5 | meets | meets |
| `bust` | direct | yes | 0.18 [0.14, 0.23] | +0.16 [+0.11, +0.21] | 100.0% | 1.24 [1.10, 1.39] | +1.24 [+1.10, +1.39] | 2.0 | meets | meets |
| `waist` | proxy | no | 6.03 [5.34, 6.72] | -4.46 [-5.33, -3.61] | 20.9% | 6.03 [5.34, 6.72] | -4.46 [-5.33, -3.61] | 2.0 | misses | misses |
| `hip` | direct | yes | 0.24 [0.20, 0.29] | -0.08 [-0.14, -0.02] | 99.8% | 0.24 [0.20, 0.29] | -0.08 [-0.14, -0.02] | 2.0 | meets | meets |
| `shoulder_to_bust_point` | proxy | no | 2.99 [2.67, 3.30] | -2.45 [-2.84, -2.06] | 26.8% | 2.70 [2.39, 3.00] | -2.05 [-2.44, -1.66] | 1.5 | misses | misses |
| `shoulder_to_waist` | proxy | no | 3.85 [3.50, 4.18] | -2.72 [-3.24, -2.16] | 18.8% | 3.57 [3.22, 3.92] | -2.31 [-2.84, -1.76] | 1.5 | misses | misses |
| `half_length` | proxy | no | 4.33 [3.94, 4.73] | -2.61 [-3.24, -1.96] | 18.1% | 4.14 [3.76, 4.53] | -2.20 [-2.82, -1.56] | 1.5 | misses | misses |
| `waist_to_knee` | proxy | no | 2.41 [2.14, 2.71] | +0.90 [+0.46, +1.35] | 43.1% | 2.41 [2.14, 2.71] | +0.90 [+0.46, +1.35] | 1.5 | misses | misses |
| `gown_length` | proxy | no | 3.32 [3.10, 3.54] | -3.26 [-3.50, -3.02] | 12.4% | 2.95 [2.73, 3.18] | -2.85 [-3.11, -2.61] | 1.5 | misses | misses |
| `skirt_length` | proxy | no | 1.46 [1.30, 1.62] | +0.35 [+0.09, +0.61] | 60.1% | 1.46 [1.30, 1.62] | +0.35 [+0.09, +0.61] | 1.5 | unresolved | unresolved |
| `trouser_length` | proxy | no | 1.85 [1.66, 2.03] | +1.44 [+1.19, +1.69] | 46.6% | 1.85 [1.66, 2.03] | +1.44 [+1.19, +1.69] | 1.5 | misses | misses |
| `thigh` | direct | yes | 0.27 [0.21, 0.33] | -0.02 [-0.09, +0.05] | 99.3% | 0.27 [0.21, 0.33] | -0.02 [-0.09, +0.05] | 2.0 | meets | meets |
| `knee` | proxy | no | 2.72 [2.43, 3.00] | -1.24 [-1.69, -0.78] | 45.9% | 2.72 [2.43, 3.00] | -1.24 [-1.69, -0.78] | 2.0 | misses | misses |
| `sleeve_length` | direct | yes | 0.42 [0.34, 0.51] | -0.23 [-0.33, -0.13] | 94.0% | 3.16 [3.04, 3.28] | -3.16 [-3.28, -3.04] | 1.5 | meets | misses |
| `sleeve_width` | proxy | no | 4.58 [3.74, 5.80] | +4.15 [+3.26, +5.39] | 40.8% | 4.23 [3.71, 4.83] | +3.82 [+3.22, +4.47] | 2.0 | misses | misses |
| `waist_navel` | direct | no | 5.94 [5.25, 6.64] | -3.62 [-4.58, -2.69] | 19.2% | 5.94 [5.25, 6.64] | -3.62 [-4.58, -2.69] | 2.0 | misses | misses |
| `sleeve_outseam` | output | no | 1.29 [1.19, 1.39] | +1.20 [+1.08, +1.32] | 65.1% | 3.11 [2.99, 3.23] | -3.11 [-3.23, -2.99] | 1.5 | meets | misses |
| `knee_above` | output | no | 3.22 [2.85, 3.61] | +1.05 [+0.46, +1.64] | 37.9% | 3.22 [2.85, 3.61] | +1.05 [+0.46, +1.64] | 2.0 | misses | misses |
<!-- /table:fit_direct_only_women -->

`direct_only`, men:

<!-- table:fit_direct_only_men -->
| Measure | Match | Fitted to | MAE, arms down (cm) [95% CI] | Bias, arms down (cm) [95% CI] | Within target | MAE, arms at 45 degrees [95% CI] | Bias, arms at 45 degrees [95% CI] | Target MAE | Result, arms down | Result, 45 degrees |
| --- | --- | --- | --- | --- | ---: | --- | --- | ---: | --- | --- |
| `shoulder` | direct | yes | 0.31 [0.27, 0.36] | -0.04 [-0.11, +0.02] | 98.5% | 0.31 [0.27, 0.36] | -0.04 [-0.11, +0.02] | 1.5 | meets | meets |
| `chest` | direct | yes | 0.58 [0.49, 0.67] | -0.03 [-0.15, +0.10] | 96.6% | 1.83 [1.71, 1.96] | +1.76 [+1.62, +1.90] | 2.0 | meets | meets |
| `waist` | proxy | no | 4.54 [4.03, 5.11] | -1.76 [-2.51, -0.95] | 30.0% | 4.54 [4.03, 5.11] | -1.76 [-2.51, -0.95] | 2.0 | misses | misses |
| `top_length` | proxy | no | 3.58 [3.19, 4.01] | +2.48 [+1.93, +3.05] | 24.3% | 3.58 [3.19, 4.01] | +2.47 [+1.93, +3.04] | 1.5 | misses | misses |
| `thigh` | direct | yes | 1.41 [1.20, 1.63] | -0.68 [-0.99, -0.43] | 74.9% | 1.41 [1.20, 1.63] | -0.68 [-0.99, -0.43] | 2.0 | meets | meets |
| `hip` | direct | yes | 0.38 [0.31, 0.47] | +0.16 [+0.07, +0.26] | 97.2% | 0.38 [0.31, 0.47] | +0.16 [+0.07, +0.26] | 2.0 | meets | meets |
| `knee` | proxy | no | 1.87 [1.65, 2.09] | +0.11 [-0.24, +0.47] | 63.4% | 1.87 [1.65, 2.09] | +0.11 [-0.24, +0.47] | 2.0 | unresolved | unresolved |
| `shin` | proxy | no | 2.84 [2.55, 3.13] | +2.44 [+2.08, +2.79] | 31.7% | 2.84 [2.55, 3.13] | +2.44 [+2.08, +2.79] | 1.5 | misses | misses |
| `waist_to_knee` | proxy | no | 3.04 [2.72, 3.36] | -1.50 [-2.01, -0.96] | 28.9% | 3.04 [2.72, 3.36] | -1.50 [-2.01, -0.96] | 1.5 | misses | misses |
| `trouser_length` | proxy | no | 2.21 [1.97, 2.48] | +1.11 [+0.73, +1.50] | 44.5% | 2.21 [1.97, 2.48] | +1.11 [+0.73, +1.50] | 1.5 | misses | misses |
| `trouser_inseam` | proxy | no | 3.25 [2.93, 3.59] | +2.35 [+1.88, +2.81] | 26.1% | 3.25 [2.93, 3.59] | +2.35 [+1.88, +2.81] | 1.5 | misses | misses |
| `biceps` | proxy | no | 11.05 [8.80, 13.60] | +10.82 [+8.56, +13.38] | 15.1% | 7.77 [7.05, 8.48] | +7.55 [+6.80, +8.28] | 2.0 | misses | misses |
| `sleeve_length` | direct | yes | 1.09 [0.92, 1.27] | +0.61 [+0.41, +0.82] | 74.0% | 2.86 [2.68, 3.04] | -2.76 [-2.96, -2.53] | 1.5 | meets | misses |
| `neck` | proxy | no | 6.32 [5.87, 6.76] | +6.26 [+5.79, +6.70] | 10.9% | 6.21 [5.75, 6.64] | +6.14 [+5.67, +6.59] | 2.0 | misses | misses |
| `waist_navel` | direct | no | 4.31 [3.83, 4.83] | -1.82 [-2.55, -1.07] | 31.8% | 4.31 [3.83, 4.83] | -1.82 [-2.55, -1.07] | 2.0 | misses | misses |
| `sleeve_outseam` | output | no | 2.96 [2.72, 3.21] | +2.83 [+2.57, +3.09] | 19.1% | 2.83 [2.64, 3.01] | -2.71 [-2.92, -2.48] | 1.5 | misses | misses |
| `knee_above` | output | no | 3.48 [3.10, 3.89] | +2.40 [+1.87, +2.93] | 35.9% | 3.48 [3.10, 3.89] | +2.40 [+1.87, +2.93] | 2.0 | misses | misses |
<!-- /table:fit_direct_only_men -->

`all_matched_wide`, women:

<!-- table:fit_all_matched_wide_women -->
| Measure | Match | Fitted to | MAE, arms down (cm) [95% CI] | Bias, arms down (cm) [95% CI] | Within target | MAE, arms at 45 degrees [95% CI] | Bias, arms at 45 degrees [95% CI] | Target MAE | Result, arms down | Result, 45 degrees |
| --- | --- | --- | --- | --- | ---: | --- | --- | ---: | --- | --- |
| `shoulder` | direct | yes | 1.07 [0.95, 1.20] | -0.13 [-0.32, +0.07] | 71.8% | 1.07 [0.95, 1.20] | -0.13 [-0.32, +0.07] | 1.5 | meets | meets |
| `bust` | direct | yes | 1.21 [1.05, 1.37] | +0.81 [+0.60, +1.03] | 75.7% | 1.54 [1.38, 1.71] | +1.38 [+1.18, +1.58] | 2.0 | meets | meets |
| `waist` | proxy | no | 1.08 [0.95, 1.22] | -0.10 [-0.29, +0.10] | 86.1% | 1.08 [0.95, 1.22] | -0.10 [-0.29, +0.10] | 2.0 | meets | meets |
| `hip` | direct | yes | 1.28 [1.13, 1.44] | +0.70 [+0.48, +0.91] | 82.9% | 1.28 [1.13, 1.44] | +0.70 [+0.48, +0.91] | 2.0 | meets | meets |
| `shoulder_to_bust_point` | proxy | yes | 0.95 [0.83, 1.08] | +0.06 [-0.13, +0.26] | 82.2% | 1.07 [0.93, 1.21] | +0.20 [-0.01, +0.41] | 1.5 | not counted (fitted to its own proxy tape) | not counted (fitted to its own proxy tape) |
| `shoulder_to_waist` | proxy | yes | 1.35 [1.21, 1.49] | -0.19 [-0.44, +0.07] | 61.5% | 1.46 [1.31, 1.63] | -0.06 [-0.33, +0.22] | 1.5 | not counted (fitted to its own proxy tape) | not counted (fitted to its own proxy tape) |
| `half_length` | proxy | yes | 1.00 [0.88, 1.13] | +0.09 [-0.09, +0.28] | 76.2% | 1.13 [1.01, 1.26] | +0.23 [+0.02, +0.42] | 1.5 | not counted (fitted to its own proxy tape) | not counted (fitted to its own proxy tape) |
| `waist_to_knee` | proxy | yes | 0.88 [0.79, 0.99] | +0.18 [+0.02, +0.35] | 82.5% | 0.88 [0.79, 0.99] | +0.18 [+0.02, +0.35] | 1.5 | not counted (fitted to its own proxy tape) | not counted (fitted to its own proxy tape) |
| `gown_length` | proxy | yes | 1.62 [1.48, 1.76] | -1.58 [-1.73, -1.43] | 47.6% | 1.53 [1.38, 1.67] | -1.45 [-1.61, -1.29] | 1.5 | not counted (fitted to its own proxy tape) | not counted (fitted to its own proxy tape) |
| `skirt_length` | proxy | yes | 0.71 [0.62, 0.79] | -0.26 [-0.38, -0.14] | 88.8% | 0.71 [0.62, 0.79] | -0.26 [-0.38, -0.14] | 1.5 | not counted (fitted to its own proxy tape) | not counted (fitted to its own proxy tape) |
| `trouser_length` | proxy | yes | 0.80 [0.72, 0.88] | +0.50 [+0.38, +0.62] | 87.8% | 0.80 [0.72, 0.88] | +0.50 [+0.38, +0.62] | 1.5 | not counted (fitted to its own proxy tape) | not counted (fitted to its own proxy tape) |
| `thigh` | direct | yes | 1.87 [1.66, 2.11] | -1.70 [-1.96, -1.45] | 61.9% | 1.87 [1.66, 2.11] | -1.70 [-1.96, -1.45] | 2.0 | unresolved | unresolved |
| `knee` | proxy | yes | 1.81 [1.59, 2.03] | -1.40 [-1.67, -1.12] | 65.7% | 1.81 [1.59, 2.03] | -1.40 [-1.67, -1.12] | 2.0 | not counted (fitted to its own proxy tape) | not counted (fitted to its own proxy tape) |
| `sleeve_length` | direct | yes | 1.37 [1.21, 1.55] | -1.04 [-1.26, -0.83] | 61.7% | 3.92 [3.71, 4.13] | -3.92 [-4.13, -3.70] | 1.5 | unresolved | misses |
| `sleeve_width` | proxy | yes | 1.15 [1.03, 1.29] | +0.77 [+0.59, +0.94] | 81.6% | 1.20 [1.07, 1.35] | +0.85 [+0.66, +1.02] | 2.0 | not counted (fitted to its own proxy tape) | not counted (fitted to its own proxy tape) |
| `waist_navel` | direct | yes | 0.97 [0.86, 1.10] | +0.23 [+0.06, +0.43] | 90.0% | 0.97 [0.86, 1.10] | +0.23 [+0.06, +0.43] | 2.0 | meets | meets |
| `sleeve_outseam` | output | no | 1.11 [0.99, 1.24] | +0.06 [-0.15, +0.27] | 74.0% | 3.95 [3.74, 4.16] | -3.95 [-4.16, -3.74] | 1.5 | meets | misses |
| `knee_above` | output | no | 1.95 [1.73, 2.17] | +0.86 [+0.53, +1.20] | 57.9% | 1.95 [1.73, 2.17] | +0.86 [+0.53, +1.20] | 2.0 | unresolved | unresolved |
<!-- /table:fit_all_matched_wide_women -->

`all_matched_wide`, men:

<!-- table:fit_all_matched_wide_men -->
| Measure | Match | Fitted to | MAE, arms down (cm) [95% CI] | Bias, arms down (cm) [95% CI] | Within target | MAE, arms at 45 degrees [95% CI] | Bias, arms at 45 degrees [95% CI] | Target MAE | Result, arms down | Result, 45 degrees |
| --- | --- | --- | --- | --- | ---: | --- | --- | ---: | --- | --- |
| `shoulder` | direct | yes | 1.05 [0.93, 1.18] | +0.03 [-0.17, +0.22] | 77.3% | 1.05 [0.93, 1.18] | +0.03 [-0.17, +0.22] | 1.5 | meets | meets |
| `chest` | direct | yes | 2.28 [1.98, 2.58] | -2.10 [-2.43, -1.77] | 56.3% | 1.63 [1.43, 1.85] | -0.02 [-0.36, +0.30] | 2.0 | unresolved | meets |
| `waist` | proxy | no | 1.25 [1.11, 1.41] | -0.12 [-0.35, +0.10] | 79.3% | 1.25 [1.11, 1.41] | -0.12 [-0.35, +0.10] | 2.0 | meets | meets |
| `top_length` | proxy | yes | 1.38 [1.21, 1.56] | +1.13 [+0.93, +1.34] | 63.2% | 1.38 [1.21, 1.56] | +1.13 [+0.93, +1.34] | 1.5 | not counted (fitted to its own proxy tape) | not counted (fitted to its own proxy tape) |
| `thigh` | direct | yes | 1.91 [1.69, 2.14] | -1.36 [-1.67, -1.07] | 61.6% | 1.91 [1.69, 2.14] | -1.36 [-1.67, -1.07] | 2.0 | unresolved | unresolved |
| `hip` | direct | yes | 2.12 [1.93, 2.31] | +1.88 [+1.64, +2.13] | 53.6% | 2.12 [1.93, 2.31] | +1.88 [+1.64, +2.13] | 2.0 | unresolved | unresolved |
| `knee` | proxy | yes | 1.77 [1.58, 1.96] | -1.51 [-1.75, -1.27] | 61.3% | 1.77 [1.58, 1.96] | -1.51 [-1.75, -1.27] | 2.0 | not counted (fitted to its own proxy tape) | not counted (fitted to its own proxy tape) |
| `shin` | proxy | yes | 1.59 [1.43, 1.75] | +1.42 [+1.21, +1.61] | 56.3% | 1.59 [1.43, 1.75] | +1.42 [+1.21, +1.61] | 1.5 | not counted (fitted to its own proxy tape) | not counted (fitted to its own proxy tape) |
| `waist_to_knee` | proxy | yes | 1.19 [1.06, 1.33] | -0.54 [-0.74, -0.33] | 69.1% | 1.19 [1.06, 1.33] | -0.54 [-0.74, -0.33] | 1.5 | not counted (fitted to its own proxy tape) | not counted (fitted to its own proxy tape) |
| `trouser_length` | proxy | yes | 1.39 [1.22, 1.57] | +0.83 [+0.59, +1.07] | 65.5% | 1.39 [1.22, 1.57] | +0.83 [+0.59, +1.07] | 1.5 | not counted (fitted to its own proxy tape) | not counted (fitted to its own proxy tape) |
| `trouser_inseam` | proxy | yes | 1.72 [1.55, 1.90] | +1.41 [+1.18, +1.64] | 48.5% | 1.72 [1.55, 1.90] | +1.41 [+1.18, +1.64] | 1.5 | not counted (fitted to its own proxy tape) | not counted (fitted to its own proxy tape) |
| `biceps` | proxy | yes | 1.68 [1.45, 1.93] | +1.01 [+0.72, +1.32] | 69.2% | 1.61 [1.44, 1.78] | +0.98 [+0.72, +1.23] | 2.0 | not counted (fitted to its own proxy tape) | not counted (fitted to its own proxy tape) |
| `sleeve_length` | direct | yes | 1.40 [1.23, 1.58] | -0.12 [-0.39, +0.14] | 62.0% | 3.33 [3.09, 3.57] | -3.28 [-3.53, -3.03] | 1.5 | unresolved | misses |
| `neck` | proxy | yes | 1.39 [1.23, 1.57] | +1.15 [+0.96, +1.36] | 75.6% | 1.30 [1.14, 1.47] | +0.99 [+0.80, +1.21] | 2.0 | not counted (fitted to its own proxy tape) | not counted (fitted to its own proxy tape) |
| `waist_navel` | direct | yes | 1.21 [1.07, 1.37] | -0.01 [-0.24, +0.21] | 80.7% | 1.21 [1.07, 1.37] | -0.01 [-0.24, +0.21] | 2.0 | meets | meets |
| `sleeve_outseam` | output | no | 1.86 [1.65, 2.07] | +1.37 [+1.09, +1.64] | 49.1% | 3.38 [3.15, 3.62] | -3.33 [-3.59, -3.09] | 1.5 | misses | misses |
| `knee_above` | output | no | 1.42 [1.26, 1.58] | -0.02 [-0.30, +0.26] | 76.4% | 1.42 [1.26, 1.58] | -0.02 [-0.30, +0.26] | 2.0 | meets | meets |
<!-- /table:fit_all_matched_wide_men -->

## D. Prior baseline: what height and sex alone predict

Each matched measure is predicted by least squares per sex from height alone, from height and the measured weight (`weightkg`), from height and the weight the person reported (`Weightlbs`, which is what a customer would type; it differs from the measured weight by a mean absolute 1.8 kg for women and 2.0 kg for men, 0.9 kg low for women on average), and from height and weight with squares. Every subject is predicted by a model fitted on the other four folds of a 5-fold split (seed 20261205), so the error is on people the model never saw. The models use the measured stature; the estimator is given a typed height and no weight. ANSUR's self-reported height (`Heightin`, whole inches) is a mean absolute 1.85 cm (women) and 2.51 cm (men) off the stature, high by 1.24 and 2.27 cm on average; the "Reported height" columns fit and score the same models on the reported height (and the reported weight), as a guess built for typed inputs would be. The same models fitted on train-v3 and scored on the 64 v2-heldout subjects give the "Same prior on synthetic" column. The estimator's synthetic columns are per sex, from the per-subject files of the 4 Dec round 3 pass of `anny_fit_v1` on v2-heldout (`results_r3_heldout_exact` and `results_r3_heldout_typed`; 32 women and 31 men scored, one man refused as unreadable); the pass's own summary, pooled over both sexes' subjects by measure name, is median 0.66 cm on circumferences and 0.37 cm on lengths at exact height and 0.71 and 0.56 typed (the L6 ledger row quotes 0.66 and 0.37 exact and 0.70 and 0.52 typed, from the pass before; round 7 is being edited as this is written and is not in these numbers). "MAE" is the mean absolute error in cm.

<!-- table:prior_n -->
| Sex | Subjects with every column | Of them Black (DODRace 2) |
| --- | ---: | ---: |
| women | 1986 | 656 |
| men | 4082 | 642 |
<!-- /table:prior_n -->

Women:

<!-- table:prior_women -->
| Measure | Match | Tape SD (cm) | Sex only MAE | Height MAE | Height and measured weight MAE | Height and reported weight MAE | Reported height MAE | Reported height and weight MAE | Same prior on synthetic MAE | Estimator, synthetic women only, exact height MAE | Estimator, synthetic women only, typed height MAE | Target MAE |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- | --- | ---: |
| `shoulder` | direct | 1.8 | 1.45 | 1.18 | 1.15 | 1.16 | 1.22 | 1.19 | 0.67 | 0.18 (n 32) | 0.24 (n 32) | 1.5 |
| `bust` | direct | 8.3 | 6.61 | 6.42 | 3.39 | 3.70 | 6.44 | 3.74 | 9.55 | 0.90 (n 32) | 0.91 (n 32) | 2.0 |
| `waist` | proxy | 10.0 | 7.99 | 7.79 | 3.84 | 4.19 | 7.81 | 4.27 | 13.38 | 0.82 (n 32) | 0.90 (n 32) | 2.0 |
| `hip` | direct | 7.6 | 6.03 | 5.60 | 2.33 | 2.72 | 5.63 | 2.74 | 10.65 | 0.83 (n 32) | 0.99 (n 32) | 2.0 |
| `shoulder_to_bust_point` | proxy | 2.4 | 1.91 | 1.80 | 1.76 | 1.76 | 1.82 | 1.77 | 1.83 | 0.42 (n 32) | 0.45 (n 32) | 1.5 |
| `shoulder_to_waist` | proxy | 2.6 | 2.09 | 1.80 | 1.65 | 1.66 | 1.83 | 1.68 | 2.81 | 0.42 (n 32) | 0.42 (n 32) | 1.5 |
| `half_length` | proxy | 3.1 | 2.46 | 1.82 | 1.81 | 1.81 | 1.89 | 1.89 | 3.39 | 0.55 (n 32) | 0.62 (n 32) | 1.5 |
| `waist_to_knee` | proxy | 3.1 | 2.46 | 1.56 | 1.46 | 1.46 | 1.68 | 1.61 | 1.84 | 0.32 (n 32) | 0.62 (n 32) | 1.5 |
| `gown_length` | proxy | 5.8 | 4.58 | 0.94 | 0.94 | 0.94 | 1.60 | 1.61 | 1.45 | 0.44 (n 32) | 1.00 (n 32) | 1.5 |
| `skirt_length` | proxy | 4.8 | 3.85 | 1.72 | 1.66 | 1.67 | 2.00 | 1.98 | 0.84 | 0.24 (n 32) | 0.68 (n 32) | 1.5 |
| `trouser_length` | proxy | 4.8 | 3.85 | 1.72 | 1.66 | 1.67 | 2.00 | 1.98 | 0.77 | 0.25 (n 32) | 0.68 (n 32) | 1.5 |
| `thigh` | direct | 5.6 | 4.42 | 4.21 | 1.79 | 2.07 | 4.24 | 2.10 | 7.27 | 0.52 (n 32) | 0.58 (n 32) | 2.0 |
| `knee` | proxy | 3.5 | 2.74 | 2.57 | 1.50 | 1.61 | 2.59 | 1.61 | 3.23 | 0.30 (n 32) | 0.30 (n 32) | 2.0 |
| `sleeve_length` | direct | 2.9 | 2.32 | 1.43 | 1.42 | 1.42 | 1.53 | 1.51 | 0.95 | 0.24 (n 32) | 0.41 (n 32) | 1.5 |
| `sleeve_width` | proxy | 3.1 | 2.42 | 2.35 | 1.12 | 1.21 | 2.35 | 1.24 | 5.08 | 0.41 (n 32) | 0.49 (n 32) | 2.0 |
<!-- /table:prior_women -->

Men:

<!-- table:prior_men -->
| Measure | Match | Tape SD (cm) | Sex only MAE | Height MAE | Height and measured weight MAE | Height and reported weight MAE | Reported height MAE | Reported height and weight MAE | Same prior on synthetic MAE | Estimator, synthetic men only, exact height MAE | Estimator, synthetic men only, typed height MAE | Target MAE |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- | --- | ---: |
| `shoulder` | direct | 1.9 | 1.50 | 1.27 | 1.14 | 1.14 | 1.29 | 1.15 | 1.36 | 0.33 (n 31) | 0.33 (n 31) | 1.5 |
| `chest` | direct | 8.7 | 7.03 | 6.83 | 2.56 | 2.88 | 6.87 | 2.94 | 8.84 | 0.75 (n 31) | 0.91 (n 31) | 2.0 |
| `waist` | proxy | 11.2 | 9.07 | 8.90 | 3.52 | 3.99 | 8.97 | 4.01 | 11.08 | 0.84 (n 31) | 0.89 (n 31) | 2.0 |
| `top_length` | proxy | 3.2 | 2.54 | 1.79 | 1.67 | 1.68 | 1.91 | 1.76 | 2.54 | 1.04 (n 31) | 1.10 (n 31) | 1.5 |
| `thigh` | direct | 5.8 | 4.60 | 4.44 | 1.77 | 2.04 | 4.48 | 2.07 | 5.42 | 0.46 (n 31) | 0.48 (n 31) | 2.0 |
| `hip` | direct | 7.7 | 6.09 | 5.74 | 2.06 | 2.43 | 5.81 | 2.44 | 7.80 | 0.71 (n 31) | 0.70 (n 31) | 2.0 |
| `knee` | proxy | 3.2 | 2.52 | 2.41 | 1.18 | 1.29 | 2.43 | 1.30 | 3.38 | 0.35 (n 31) | 0.36 (n 31) | 2.0 |
| `shin` | proxy | 2.5 | 1.95 | 1.12 | 1.11 | 1.11 | 1.17 | 1.17 | 1.09 | 0.30 (n 31) | 0.34 (n 31) | 1.5 |
| `waist_to_knee` | proxy | 3.1 | 2.47 | 1.47 | 1.39 | 1.39 | 1.56 | 1.52 | 1.53 | 0.34 (n 31) | 0.52 (n 31) | 1.5 |
| `trouser_length` | proxy | 5.0 | 4.00 | 1.79 | 1.69 | 1.70 | 1.96 | 1.91 | 0.75 | 0.25 (n 31) | 0.55 (n 31) | 1.5 |
| `trouser_inseam` | proxy | 4.5 | 3.56 | 1.94 | 1.89 | 1.89 | 2.05 | 2.03 | 1.00 | 0.29 (n 31) | 0.49 (n 31) | 1.5 |
| `biceps` | proxy | 3.5 | 2.74 | 2.68 | 1.46 | 1.52 | 2.69 | 1.54 | 5.89 | 0.57 (n 31) | 0.57 (n 31) | 2.0 |
| `sleeve_length` | direct | 3.1 | 2.44 | 1.45 | 1.45 | 1.45 | 1.52 | 1.52 | 1.21 | 0.27 (n 31) | 0.37 (n 31) | 1.5 |
| `neck` | proxy | 2.6 | 2.04 | 2.00 | 1.17 | 1.21 | 2.01 | 1.23 | 3.99 | 0.47 (n 31) | 0.52 (n 31) | 2.0 |
<!-- /table:prior_men -->

The full range of each model's error, over every girth and every length scored (the ends named):

<!-- table:prior_ranges -->
| Sex | Model | Measures | Lowest MAE (cm) | Highest MAE (cm) |
| --- | --- | --- | --- | --- |
| women | height | girths | 2.35 (`sleeve_width`) | 7.79 (`waist`) |
| women | height | lengths | 0.94 (`gown_length`) | 1.82 (`half_length`) |
| women | height weight | girths | 1.12 (`sleeve_width`) | 3.84 (`waist`) |
| women | height weight | lengths | 0.94 (`gown_length`) | 1.81 (`half_length`) |
| women | height weight self | girths | 1.21 (`sleeve_width`) | 4.19 (`waist`) |
| women | height weight self | lengths | 0.94 (`gown_length`) | 1.81 (`half_length`) |
| women | height typed | girths | 2.35 (`sleeve_width`) | 7.81 (`waist`) |
| women | height typed | lengths | 1.53 (`sleeve_length`) | 2.00 (`skirt_length`) |
| women | height weight typed | girths | 1.24 (`sleeve_width`) | 4.27 (`waist`) |
| women | height weight typed | lengths | 1.51 (`sleeve_length`) | 1.98 (`skirt_length`) |
| men | height | girths | 2.00 (`neck`) | 8.90 (`waist`) |
| men | height | lengths | 1.12 (`shin`) | 1.94 (`trouser_inseam`) |
| men | height weight | girths | 1.17 (`neck`) | 3.52 (`waist`) |
| men | height weight | lengths | 1.11 (`shin`) | 1.89 (`trouser_inseam`) |
| men | height weight self | girths | 1.21 (`neck`) | 3.99 (`waist`) |
| men | height weight self | lengths | 1.11 (`shin`) | 1.89 (`trouser_inseam`) |
| men | height typed | girths | 2.01 (`neck`) | 8.97 (`waist`) |
| men | height typed | lengths | 1.17 (`shin`) | 2.05 (`trouser_inseam`) |
| men | height weight typed | girths | 1.23 (`neck`) | 4.01 (`waist`) |
| men | height weight typed | lengths | 1.17 (`shin`) | 2.03 (`trouser_inseam`) |
<!-- /table:prior_ranges -->

What the numbers say.

- **Girths are where a photo must earn its keep.** Height alone leaves 5.6 to 6.8 cm on bust or chest and hip, 7.8 cm (women) and 8.9 cm (men) on waist, 4.2 and 4.4 cm on thigh, 2.4 to 2.6 cm on knee, 2.4 and 2.7 cm on the arm girth and 2.0 cm on men's neck: the whole range is 2.0 to 8.9 cm against a target of 2.0 cm, so no girth is under it from height alone (men's neck sits on it at 2.00). The photo estimator has to be far better than that on real people to be worth anything. On synthetic people it is (0.2 to 1.1 cm), but the synthetic bodies are a harder guess than real ones on girths (height-only error on bust 9.6 cm synthetic against 6.4 real, on hip 10.7 against 5.6), so the synthetic margin overstates the real one.
- **A typed weight is a strong competitor, and a reported one a little weaker.** With the measured weight the girths fall to 1.1 to 3.8 cm (women; bust 3.4, waist 3.8, hip 2.3, thigh 1.8, knee 1.5, arm 1.1) and 1.2 to 3.5 cm (men; chest 2.6, waist 3.5, hip 2.1, thigh 1.8, knee 1.2, biceps 1.5, neck 1.2). With the weight people report (a pound figure that is 1.8 to 2.0 kg off on average) they are 1.2 to 4.2 cm (women: bust 3.7, waist 4.2, hip 2.7, thigh 2.1) and 1.2 to 4.0 cm (men: chest 2.9, waist 4.0, hip 2.4, thigh 2.0). The estimator takes no weight. A photo estimator that cannot beat about 2 to 4 cm on bust, chest, waist and hip adds nothing over asking the customer for one more number.
- **Lengths come cheaply from a measured height, less so from a typed one.** From the measured stature, height alone gives 0.9 to 1.8 cm on the matched lengths (women) and 1.1 to 1.9 cm (men), and weight adds almost nothing to a length; it meets 1.5 cm on 3 of the 9 women's matched lengths (shoulder, gown length, sleeve) and 4 of the 7 men's (shoulder, shin, waist to knee, sleeve). Fitted and scored on the height the person reported (the "Reported height" columns, same 5-fold split) the errors rise: women's gown 0.94 to 1.60, skirt and trouser 1.72 to 2.00, sleeve 1.43 to 1.53, waist to knee 1.56 to 1.68; men's top length 1.79 to 1.91, shin 1.12 to 1.17, trouser length 1.79 to 1.96, inseam 1.94 to 2.05, sleeve 1.45 to 1.52. With a typed height the guess meets 1.5 cm on 1 of 9 women's lengths (shoulder, 1.22) and 2 of 7 men's (shoulder 1.29, shin 1.17). The bar a photo estimate must beat on lengths is the typed-height one.
- **Whether the synthetic lengths are too easy is not settled by this data.** The table below takes the height-only error of vertical drops between landmark heights on the real soldiers and on the synthetic bodies, both between the same landmarks (the synthetic landmark heights are measured on the mesh: `levels.py`). Leg and trunk drops are 1.1 to 2.1 times as spread on real bodies for navel to ankle, crotch to ankle and neck to crotch (knee to ankle is not: 0.96 and 0.74 times), but a drop between two real landmark heights carries the survey's own placement error (a difference of two heights, 0.5 cm or more, above), and the synthetic landmarks are vertices of a model, so the gap is a variation in leg proportion and a definition effect together and they cannot be pulled apart with proxies. The direct lengths do not settle it either. The sleeve's height-only error is 1.84 (women) and 1.91 cm (men) on train-v3 against 1.43 and 1.45 on the real soldiers, but the synthetic spread is arm pose: train-v3's truth is taped on the front-pose mesh with the arms drawn at 15 to 85 degrees (median 49.9), and the sleeve shortens 0.91 (women) and 0.97 cm (men) per 10 degrees of raise. Held to the 40 to 50 degree subjects (310 women, 299 men) the synthetic height-only sleeve error is 1.03 and 1.18 cm, and with the arm angle as a second predictor 1.02 and 1.01, so at a fixed pose the synthetic sleeve is less spread than the real one (1.43, 1.45). The shoulder breadth is more spread on the real women (1.18 against 0.75 cm) and less on the real men (1.27 against 1.77). So the one direct length that can show it points to synthetic arm lengths that vary less than real ones, and widening the generator's length variation stays an open fix rather than a dropped one.

<!-- table:length_spread -->
| Sex | Drop between landmarks | Real, height-only MAE (cm) | Synthetic, same landmarks | Real over synthetic | Synthetic, the mesh's own definition | Real over synthetic |
| --- | --- | ---: | --- | --- | --- | --- |
| women | `navel_to_ankle` | 1.72 | 0.98 | 1.77 | 1.07 | 1.61 |
| women | `crotch_to_ankle` | 1.95 | 1.74 | 1.12 | none | none |
| women | `neck_to_crotch` | 1.73 | 1.31 | 1.32 | none | none |
| women | `knee_to_ankle` | 1.37 | 1.42 | 0.96 | none | none |
| women | `shoulder` | 1.18 | none | none | 0.75 | 1.57 |
| women | `sleeve_length` | 1.43 | none | none | 1.84 | 0.78 |
| men | `navel_to_ankle` | 1.79 | 0.87 | 2.05 | none | none |
| men | `crotch_to_ankle` | 1.94 | 1.10 | 1.77 | 1.08 | 1.80 |
| men | `neck_to_crotch` | 1.79 | 1.07 | 1.68 | 2.43 | 0.74 |
| men | `knee_to_ankle` | 1.12 | 1.51 | 0.74 | 1.53 | 0.73 |
| men | `shoulder` | 1.27 | none | none | 1.77 | 0.72 |
| men | `sleeve_length` | 1.45 | none | none | 1.91 | 0.76 |
<!-- /table:length_spread -->

- **Group differences are reported only where they survive weight.** The table gives the Black subjects' mean tape value minus the others' on every measure scored, raw and with height and weight held fixed (least squares, 95% interval from a bootstrap over subjects), and keeps a measure only where the interval with height and weight held fixed excludes zero and the difference is at least 0.5 cm (ANSUR's own repeatability for a derived length). Raw differences on the girths are mostly body composition: women's thigh +2.3 cm raw is +0.7 at the same height and weight, men's +1.8 is +0.9. What survives is mostly length: with height and weight held fixed Black women's legs (skirt and trouser length) are +1.9 cm longer and arms +1.6, Black men's inseam +3.0, trouser length +2.1, shin +1.3 and arms +1.5, and the trunk is shorter (women's `half_length` -2.4, men's `top_length` -2.3). At the same weight Black women have a smaller bust (-2.1) and waist (-2.5) and men a smaller chest (-1.9) and waist (-4.1), a larger flexed biceps (+1.3) and thigh (+0.7 women, +0.9 men). Each is a difference in the people's tape, not a mesh error; C reports the subgroup's fit error where it has enough subjects to say.

<!-- table:prior_race -->
| Sex | Measure | Black subjects | Other subjects | Black minus other (cm), raw [95% CI] | Black minus other (cm), height and weight held fixed [95% CI] |
| --- | --- | ---: | ---: | --- | --- |
| women | `bust` | 656 | 1330 | +0.11 [-0.71, +0.85] | -2.13 [-2.50, -1.74] |
| women | `waist` | 656 | 1330 | +0.27 [-0.70, +1.18] | -2.48 [-2.88, -2.04] |
| women | `hip` | 656 | 1330 | +1.32 [+0.57, +1.99] | -0.87 [-1.16, -0.59] |
| women | `shoulder_to_waist` | 656 | 1330 | -0.51 [-0.73, -0.24] | -0.96 [-1.15, -0.75] |
| women | `half_length` | 656 | 1330 | -2.16 [-2.42, -1.88] | -2.39 [-2.59, -2.18] |
| women | `gown_length` | 656 | 1330 | +1.28 [+0.75, +1.80] | +0.63 [+0.52, +0.74] |
| women | `skirt_length` | 656 | 1330 | +2.15 [+1.70, +2.57] | +1.86 [+1.66, +2.04] |
| women | `trouser_length` | 656 | 1330 | +2.15 [+1.70, +2.57] | +1.86 [+1.66, +2.04] |
| women | `thigh` | 656 | 1330 | +2.28 [+1.75, +2.73] | +0.71 [+0.51, +0.92] |
| women | `sleeve_length` | 656 | 1330 | +1.86 [+1.59, +2.13] | +1.57 [+1.41, +1.74] |
| men | `shoulder` | 642 | 3440 | +0.71 [+0.56, +0.87] | +0.51 [+0.39, +0.62] |
| men | `chest` | 642 | 3440 | -0.59 [-1.31, +0.10] | -1.88 [-2.14, -1.61] |
| men | `waist` | 642 | 3440 | -2.44 [-3.45, -1.59] | -4.05 [-4.40, -3.70] |
| men | `top_length` | 642 | 3440 | -1.98 [-2.25, -1.70] | -2.32 [-2.48, -2.16] |
| men | `thigh` | 642 | 3440 | +1.77 [+1.24, +2.24] | +0.92 [+0.73, +1.08] |
| men | `hip` | 642 | 3440 | +0.30 [-0.42, +0.93] | -0.88 [-1.12, -0.69] |
| men | `shin` | 642 | 3440 | +1.52 [+1.32, +1.70] | +1.34 [+1.23, +1.44] |
| men | `waist_to_knee` | 642 | 3440 | +0.89 [+0.63, +1.13] | +0.73 [+0.58, +0.88] |
| men | `trouser_length` | 642 | 3440 | +2.41 [+1.97, +2.78] | +2.07 [+1.90, +2.24] |
| men | `trouser_inseam` | 642 | 3440 | +3.28 [+2.92, +3.62] | +3.00 [+2.81, +3.19] |
| men | `biceps` | 642 | 3440 | +1.73 [+1.43, +2.02] | +1.28 [+1.13, +1.45] |
| men | `sleeve_length` | 642 | 3440 | +1.77 [+1.51, +2.02] | +1.53 [+1.39, +1.69] |
<!-- /table:prior_race -->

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


## E. The photo estimators on real-shaped bodies, against the real tape

**What this measures.** No public set pairs photos of people with their tape, so the 432 bodies of C (`all_matched`, each an Anny body fitted to one soldier's own ANSUR II tape, at the soldier's stature) are posed as the capture guide asks (front: arms 40 to 50 degrees out; side: 5 to 12) and rendered as 960 x 1280 front and side photos with the benchmark's renderer and the held-out profile's clothes, light and framing (`dataset_validation/photos.py`). Each estimator reads the two photos exactly as the service calls it (`benchmark.run.measure_subject`) with a height: the measured stature, or the height the soldier reported (`Heightin`, whole inches, as a customer types it). Its answer is compared with the soldier's ANSUR tape. Beside it: the guess from height and weight (least squares per sex and measure, fitted on every ANSUR subject outside the 432, on the measured stature and weight for the measured-height rows and on the reported height and weight for the typed rows), the old estimator `mediapipe_2d_v2` on the same photos, and the estimator's error split in two: the fitted body's own tape against ANSUR (taped on the front-pose mesh the photo shows, so its arms are raised) and the estimate against that fitted body (the photo reading alone). Weights, intervals and the meets, unresolved and misses rule are those of C (2,000 bootstrap draws over subjects, seed 20261207). The photos are **SYNTHETIC**: a mannequin of a real person's shape in skin-tight clothes on a plain wall, never a photo of a person, and the bodies are the ones the Anny shape space could fit, so an error here is a floor-like reading of what real photos would add to, not a forecast.

**Coverage.** `anny_fit_v1` answered every woman at both heights and 211 of 216 men at the measured height (refused: 4 `body_unreadable`, 1 `multiple_bodies`) and 210 at the typed height (5 and 1). `mediapipe_2d_v2` answered 431 of 432 at each height (1 `multiple_bodies`). Run on homebox with four workers, 7 Dec 2026, at commit 9dfcbc60; median time per capture 15 to 27 s on a machine at a load of 20 to 48.

Women, measured height:

| Measure | Match | Target (cm) | anny_fit_v1 MAE (cm) [95% CI] | Within target | Result | Height-and-weight guess MAE [95% CI] | Guess within target | mediapipe_2d_v2 MAE [95% CI] | Fitted body against tape (cm) | Photo reading against fitted body (cm) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | direct | 1.5 | 1.23 [1.10, 1.38] | 66% | meets | 1.13 [1.00, 1.27] | 70% | 2.79 [2.55, 3.02] | 1.17 | 0.25 |
| `bust` | direct | 2.0 | 1.65 [1.43, 1.91] | 67% | meets | 3.40 [3.04, 3.78] | 34% | 5.55 [4.96, 6.22] | 1.54 | 0.91 |
| `waist` | proxy | 2.0 | 2.38 [2.13, 2.65] | 47% | misses | 3.87 [3.45, 4.29] | 31% | 8.81 [8.35, 9.26] | 1.73 | 1.04 |
| `hip` | direct | 2.0 | 1.82 [1.59, 2.06] | 65% | unresolved | 2.13 [1.90, 2.37] | 56% | 3.38 [3.09, 3.71] | 1.85 | 0.88 |
| `shoulder_to_bust_point` | proxy | 1.5 | 1.07 [0.92, 1.24] | 77% | meets | 1.71 [1.49, 1.94] | 54% | 1.74 [1.52, 1.99] | 1.02 | 0.50 |
| `shoulder_to_waist` | proxy | 1.5 | 1.52 [1.34, 1.69] | 60% | unresolved | 1.67 [1.47, 1.86] | 56% | 1.96 [1.73, 2.20] | 1.38 | 0.58 |
| `half_length` | proxy | 1.5 | 1.21 [1.09, 1.35] | 70% | meets | 1.85 [1.65, 2.08] | 47% | 3.18 [2.85, 3.53] | 1.06 | 0.71 |
| `waist_to_knee` | proxy | 1.5 | 1.22 [1.08, 1.37] | 70% | meets | 1.43 [1.27, 1.58] | 59% | 2.42 [2.19, 2.67] | 1.04 | 0.39 |
| `gown_length` | proxy | 1.5 | 2.12 [1.96, 2.27] | 30% | misses | 0.85 [0.76, 0.96] | 84% | 1.42 [1.27, 1.56] | 1.84 | 0.56 |
| `skirt_length` | proxy | 1.5 | 0.79 [0.70, 0.89] | 86% | meets | 1.40 [1.24, 1.57] | 63% | 1.65 [1.47, 1.83] | 0.74 | 0.22 |
| `trouser_length` | proxy | 1.5 | 1.06 [0.95, 1.17] | 78% | meets | 1.40 [1.24, 1.57] | 63% | 1.65 [1.47, 1.83] | 1.02 | 0.24 |
| `thigh` | direct | 2.0 | 1.79 [1.60, 1.98] | 64% | meets | 1.69 [1.51, 1.88] | 68% | 28.46 [25.80, 31.06] | 1.50 | 0.57 |
| `knee` | proxy | 2.0 | 1.97 [1.74, 2.24] | 61% | unresolved | 1.39 [1.23, 1.57] | 78% | 3.57 [3.32, 3.81] | 1.89 | 0.36 |
| `sleeve_length` | direct | 1.5 | 4.35 [4.13, 4.58] | 1% | misses | 1.38 [1.22, 1.55] | 61% | 2.04 [1.81, 2.26] | 4.11 | 0.31 |
| `sleeve_width` | proxy | 2.0 | 1.19 [1.04, 1.34] | 83% | meets | 1.00 [0.89, 1.13] | 89% | 144.08 [137.56, 150.20] | 1.13 | 0.53 |

Men, measured height:

| Measure | Match | Target (cm) | anny_fit_v1 MAE (cm) [95% CI] | Within target | Result | Height-and-weight guess MAE [95% CI] | Guess within target | mediapipe_2d_v2 MAE [95% CI] | Fitted body against tape (cm) | Photo reading against fitted body (cm) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | direct | 1.5 | 1.21 [1.08, 1.34] | 68% | meets | 1.07 [0.94, 1.20] | 75% | 2.78 [2.60, 2.96] | 1.09 | 0.30 |
| `chest` | direct | 2.0 | 1.76 [1.53, 2.02] | 68% | unresolved | 2.49 [2.20, 2.78] | 48% | 7.84 [7.01, 8.90] | 1.69 | 0.67 |
| `waist` | proxy | 2.0 | 2.23 [2.01, 2.45] | 52% | misses | 3.17 [2.78, 3.55] | 41% | 4.06 [3.77, 4.35] | 1.56 | 1.01 |
| `top_length` | proxy | 1.5 | 2.35 [2.12, 2.60] | 38% | misses | 1.82 [1.61, 2.03] | 49% | 11.67 [11.25, 12.09] | 1.60 | 1.01 |
| `thigh` | direct | 2.0 | 3.06 [2.73, 3.42] | 39% | misses | 1.82 [1.64, 2.01] | 60% | 15.88 [13.27, 18.50] | 2.98 | 0.39 |
| `hip` | direct | 2.0 | 2.46 [2.21, 2.71] | 48% | misses | 2.06 [1.83, 2.29] | 57% | 2.20 [1.95, 2.45] | 1.86 | 0.86 |
| `knee` | proxy | 2.0 | 1.82 [1.64, 2.02] | 61% | unresolved | 1.20 [1.06, 1.35] | 82% | 3.22 [2.99, 3.48] | 1.90 | 0.29 |
| `shin` | proxy | 1.5 | 1.59 [1.42, 1.78] | 56% | unresolved | 1.20 [1.06, 1.32] | 68% | 1.33 [1.19, 1.49] | 1.40 | 0.34 |
| `waist_to_knee` | proxy | 1.5 | 1.51 [1.33, 1.69] | 59% | unresolved | 1.50 [1.33, 1.66] | 53% | 1.71 [1.54, 1.90] | 1.32 | 0.38 |
| `trouser_length` | proxy | 1.5 | 1.48 [1.31, 1.66] | 62% | unresolved | 1.78 [1.58, 1.99] | 49% | 2.11 [1.89, 2.33] | 1.42 | 0.23 |
| `trouser_inseam` | proxy | 1.5 | 1.79 [1.60, 1.98] | 47% | misses | 1.90 [1.68, 2.13] | 48% | 3.54 [3.15, 3.93] | 1.70 | 0.27 |
| `biceps` | proxy | 2.0 | 1.69 [1.50, 1.88] | 70% | meets | 1.47 [1.28, 1.68] | 73% | 182.55 [177.57, 186.62] | 1.64 | 0.41 |
| `sleeve_length` | direct | 1.5 | 3.07 [2.83, 3.33] | 20% | misses | 1.40 [1.25, 1.55] | 61% | 1.85 [1.65, 2.06] | 3.26 | 0.32 |
| `neck` | proxy | 2.0 | 2.26 [2.06, 2.48] | 48% | misses | 1.13 [0.99, 1.27] | 83% | 37.34 [35.37, 39.20] | 1.83 | 0.55 |

Women, typed (self-reported) height:

| Measure | Match | Target (cm) | anny_fit_v1 MAE (cm) [95% CI] | Within target | Result | Height-and-weight guess MAE [95% CI] | Guess within target | mediapipe_2d_v2 MAE [95% CI] | Fitted body against tape (cm) | Photo reading against fitted body (cm) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | direct | 1.5 | 1.21 [1.08, 1.35] | 70% | meets | 1.16 [1.03, 1.30] | 66% | 2.61 [2.38, 2.84] | 1.17 | 0.33 |
| `bust` | direct | 2.0 | 2.10 [1.86, 2.36] | 59% | unresolved | 3.77 [3.34, 4.22] | 34% | 5.10 [4.53, 5.78] | 1.54 | 1.15 |
| `waist` | proxy | 2.0 | 2.27 [2.04, 2.53] | 47% | misses | 4.36 [3.88, 4.87] | 30% | 9.46 [8.97, 9.96] | 1.73 | 1.01 |
| `hip` | direct | 2.0 | 2.14 [1.91, 2.40] | 59% | unresolved | 2.50 [2.22, 2.80] | 47% | 4.03 [3.68, 4.39] | 1.85 | 1.04 |
| `shoulder_to_bust_point` | proxy | 1.5 | 1.10 [0.95, 1.27] | 77% | meets | 1.73 [1.52, 1.96] | 54% | 1.76 [1.54, 2.00] | 1.02 | 0.51 |
| `shoulder_to_waist` | proxy | 1.5 | 1.53 [1.35, 1.72] | 57% | unresolved | 1.73 [1.54, 1.93] | 51% | 1.88 [1.64, 2.11] | 1.38 | 0.58 |
| `half_length` | proxy | 1.5 | 1.22 [1.07, 1.35] | 67% | meets | 1.86 [1.64, 2.08] | 52% | 2.94 [2.64, 3.28] | 1.06 | 0.75 |
| `waist_to_knee` | proxy | 1.5 | 1.54 [1.37, 1.71] | 59% | unresolved | 1.60 [1.43, 1.77] | 51% | 2.72 [2.47, 2.97] | 1.04 | 0.80 |
| `gown_length` | proxy | 1.5 | 1.73 [1.54, 1.92] | 57% | misses | 1.59 [1.42, 1.77] | 56% | 2.25 [2.02, 2.50] | 1.84 | 1.26 |
| `skirt_length` | proxy | 1.5 | 1.23 [1.11, 1.36] | 71% | meets | 1.84 [1.63, 2.06] | 52% | 2.16 [1.94, 2.39] | 0.74 | 0.96 |
| `trouser_length` | proxy | 1.5 | 1.68 [1.53, 1.84] | 50% | misses | 1.84 [1.63, 2.06] | 52% | 2.16 [1.94, 2.39] | 1.02 | 0.99 |
| `thigh` | direct | 2.0 | 1.65 [1.47, 1.83] | 67% | meets | 1.89 [1.67, 2.11] | 63% | 29.11 [26.43, 31.70] | 1.50 | 0.67 |
| `knee` | proxy | 2.0 | 1.89 [1.64, 2.14] | 61% | unresolved | 1.50 [1.33, 1.67] | 77% | 3.87 [3.61, 4.13] | 1.89 | 0.42 |
| `sleeve_length` | direct | 1.5 | 4.03 [3.81, 4.26] | 4% | misses | 1.48 [1.32, 1.65] | 58% | 1.82 [1.61, 2.04] | 4.11 | 0.49 |
| `sleeve_width` | proxy | 2.0 | 1.20 [1.04, 1.35] | 80% | meets | 1.19 [1.06, 1.33] | 84% | 145.36 [138.58, 151.43] | 1.13 | 0.48 |

Men, typed (self-reported) height:

| Measure | Match | Target (cm) | anny_fit_v1 MAE (cm) [95% CI] | Within target | Result | Height-and-weight guess MAE [95% CI] | Guess within target | mediapipe_2d_v2 MAE [95% CI] | Fitted body against tape (cm) | Photo reading against fitted body (cm) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `shoulder` | direct | 1.5 | 1.38 [1.23, 1.52] | 62% | unresolved | 1.07 [0.95, 1.19] | 77% | 2.40 [2.22, 2.58] | 1.09 | 0.55 |
| `chest` | direct | 2.0 | 2.29 [2.03, 2.56] | 49% | misses | 2.91 [2.58, 3.27] | 42% | 6.96 [5.99, 8.04] | 1.69 | 1.40 |
| `waist` | proxy | 2.0 | 2.84 [2.53, 3.11] | 39% | misses | 3.60 [3.20, 4.08] | 36% | 5.20 [4.80, 5.61] | 1.56 | 1.66 |
| `top_length` | proxy | 1.5 | 2.84 [2.57, 3.12] | 27% | misses | 1.86 [1.62, 2.10] | 49% | 12.56 [12.11, 13.03] | 1.59 | 1.56 |
| `thigh` | direct | 2.0 | 2.82 [2.51, 3.15] | 41% | misses | 2.19 [1.97, 2.40] | 52% | 16.67 [14.09, 19.17] | 2.97 | 0.77 |
| `hip` | direct | 2.0 | 3.00 [2.67, 3.34] | 40% | misses | 2.45 [2.18, 2.73] | 49% | 2.81 [2.49, 3.16] | 1.87 | 1.66 |
| `knee` | proxy | 2.0 | 1.71 [1.53, 1.89] | 63% | meets | 1.32 [1.18, 1.48] | 76% | 3.68 [3.41, 3.97] | 1.90 | 0.53 |
| `shin` | proxy | 1.5 | 1.91 [1.71, 2.13] | 48% | misses | 1.26 [1.12, 1.42] | 70% | 1.49 [1.30, 1.67] | 1.40 | 0.77 |
| `waist_to_knee` | proxy | 1.5 | 1.53 [1.35, 1.72] | 59% | unresolved | 1.64 [1.47, 1.80] | 50% | 2.08 [1.87, 2.32] | 1.33 | 0.96 |
| `trouser_length` | proxy | 1.5 | 2.10 [1.84, 2.39] | 48% | misses | 2.05 [1.80, 2.32] | 41% | 2.87 [2.55, 3.20] | 1.42 | 1.59 |
| `trouser_inseam` | proxy | 1.5 | 2.56 [2.30, 2.83] | 32% | misses | 2.09 [1.84, 2.35] | 46% | 3.15 [2.80, 3.50] | 1.70 | 1.29 |
| `biceps` | proxy | 2.0 | 1.84 [1.64, 2.03] | 63% | unresolved | 1.54 [1.35, 1.75] | 72% | 185.08 [180.17, 189.42] | 1.65 | 0.65 |
| `sleeve_length` | direct | 1.5 | 2.64 [2.39, 2.88] | 28% | misses | 1.49 [1.29, 1.68] | 59% | 1.72 [1.51, 1.94] | 3.26 | 1.04 |
| `neck` | proxy | 2.0 | 2.56 [2.33, 2.77] | 37% | misses | 1.20 [1.05, 1.35] | 80% | 38.20 [36.24, 40.10] | 1.82 | 0.90 |

- **The photo reading is not where the error is.** At the measured height the estimate is 0.2 to 1.0 cm from the fitted body it was shown (most measures under 0.6); the rest of each error is the fitted body's own gap to the tape (C) plus the pose the body is taped in.
- **The sleeve is short by the arm raise, on both sexes.** Women -4.35 cm bias (MAE 4.35 [4.13, 4.58]), men -2.98 (3.07 [2.83, 3.33]); the fitted body taped with the arms raised is -4.11 and -3.19 from the tape and the reading adds -0.25 and +0.21. The estimator tapes its mesh in the photo's pose, a tailor tapes the arm hanging (C3). The old estimator, which does not tape a raised mesh, reads the sleeve better (2.04 and 1.85).
- **Women, measured height: 9 of 15 measures meet the target, 3 are unresolved (hip 1.82, shoulder to waist 1.52, knee 1.97) and 3 miss** (sleeve 4.35, waist 2.38, gown length 2.12). The estimate beats the height-and-weight guess clearly (the two intervals do not overlap) on bust (1.65 [1.43, 1.91] against 3.40 [3.04, 3.78]), waist (2.38 against 3.87), shoulder to bust point, half length and skirt and trouser length, and loses clearly on the sleeve, gown length (2.12 against 0.85) and knee (1.97 against 1.39). The waist misses partly by definition: ANSUR tapes it at the navel, the product returns the natural waist (bias -1.42; on one mesh the navel is +0.62 wider, C2).
- **Men, measured height: 2 of 14 meet, 5 are unresolved and 7 miss**: thigh 3.06 [2.73, 3.42] (bias -2.78, the trained shape ranges cannot make men's thighs as full as ANSUR's, C6), sleeve 3.07, hip 2.46 (+1.54), `top_length` 2.35 (+2.14), neck 2.26 (+2.18), waist 2.23 (+1.56) and `trouser_inseam` 1.79. The estimate beats the guess clearly only on chest (1.76 [1.53, 2.02] against 2.49 [2.20, 2.78]) and waist (2.23 against 3.17); the guess is clearly better on thigh, neck, knee, shin, `top_length` and sleeve ("clearly": the two intervals do not overlap).
- **A typed height costs the estimator more than it costs the guess.** The soldiers report a height 1.24 (women) and 2.27 cm (men) taller than their stature on average; the estimator builds the body to the typed height and carries that into every measure (men's photo-reading MAE rises from 0.23 to 1.01 cm at the measured height to 0.53 to 1.66 at the typed one, and men miss 10 of 14), while the guess, fitted on reported heights, learns the offset. Women at a typed height meet 6 of 15 and miss 4 (sleeve, waist, gown, trouser length).
- **The old estimator is far behind on almost everything** and broken on the thigh, arm and neck girths and men's trunk length (MAE at measured height: women's thigh 28.46 and sleeve width 144.08; men's thigh 15.88, biceps 182.55, neck 37.34 and `top_length` 11.67 cm); it is ahead of `anny_fit_v1` only on the sleeve (both sexes), women's gown length (1.42 against 2.12) and men's hip (2.20 against 2.46) and shin (1.33 against 1.59).
- **What this cannot show**: real clothes, hair, posture, light and camera, and any body the Anny shape space cannot fit. The fitted body's own gap is part of every number here; on real photos the reading error would be added to a body that may fit worse.

## What the numbers point to

Round 2 ([real-people-accuracy.md](real-people-accuracy.md), 8 Dec 2026) made fixes 1, 2 and 3 and scored them on a held-out half of these stand-ins; the table below is this round's ranking as it was.

Ranked by the gain expected on real people, from the corrected numbers above; each row cites what it rests on. None is made here (the estimator is edited on another branch; these numbers describe `anny-fit-v1` at 1ece498 and the 4 Dec round 3 results). No noise floor of the search per measure was measured (C1), so a fix resting on a difference under about half a centimetre is marked as such.

| # | Fix | Evidence | Where |
| ---: | --- | --- | --- |
| 1 | Read the sleeve (and men's chest) off the arms-down body, or correct for the arm raise, instead of the 45 degree front-pose mesh; settle which arm definition (chord or surface tape) matches a tailor's tape | The same fitted bodies read the chord sleeve 2.80 (women) and 3.08 cm (men) shorter at 45 degrees than hanging, and 4.11 and 3.16 cm under ANSUR, against -1.31 and -0.08 cm hanging (C3); men's chest is 2.07 cm larger at 45 degrees. On photos (E) the estimator's sleeve is 4.35 [4.13, 4.58] (women) and 3.07 [2.83, 3.33] cm (men) MAE, bias -4.35 and -2.98, of which the photo reading is -0.25 and +0.21: the whole gap is the raised-arm tape. The synthetic training and benchmark truth carry the same front pose (15 to 85 degrees), so a reading-only change will not show on the synthetic benchmark; it must be scored on E or real tape | `anny_fit/tape.py` `tape_measure` (taped on `posed_vertices`) and `benchmark/synth/generate.py` (truth taped on the front-pose mesh) |
| 2 | Take a typed weight as an optional input, and gate each girth's release on beating the height-and-weight guess | On photos (E) the estimate beats the guess clearly on women's bust and waist and men's chest and waist only, and the guess is clearly better on men's thigh, neck and knee and women's knee. Height alone is 5.6 to 8.9 cm off on bust or chest, waist and hip; height and reported weight 3.7 (bust), 2.8 (chest), 4.2 and 4.0 (waist), 2.7 and 2.4 (hip), 2.1 and 2.0 (thigh); the oracle mesh holds men's chest and thigh no better than that guess (2.37 and 2.97 against 2.82 and 2.16, C4) | `anny_fit/` inputs; release gate |
| 3 | Widen the training shape ranges of gender (within its side), age and proportions to what `BodyBuilder` allows (muscle and weight are already as wide) | Men's thigh 2.97 [2.66, 3.29] to 1.91 [1.69, 2.14] (miss to unresolved), women's hip 1.85 to 1.28, waist 1.73 to 1.08 and 1.56 to 1.25, men's neck 1.95 to 1.39, at a cost of up to 0.4 cm on women's thigh and men's hip and shin (C6); 92% of women's fits sit at a range limit at the trained ranges (C1) | `benchmark/synth/generate.py` `TRAIN` |
| 4 | Replace the 64-body benchmark with a real-shaped one (the 432 fitted bodies plus a draw matched to ANSUR on height, chest, navel girth and hip) and report coverage beside every score | The benchmark covers 29.4% and 33.4% of real bodies on height, chest and hip, 11.0% and 14.4% with the navel girth; the training set 98.6% and 98.0% (B) | `benchmark/` |
| 5 | State each length target against the guess from a typed height and report the gain over it beside every error | From a typed (self-reported) height the guess is within 1.5 cm on 1 of 9 women's and 2 of 7 men's matched lengths, from the measured stature on 3 and 4 (D); the oracle mesh is no better than the measured-stature guess on shoulder, sleeve and men's shin (C4) | `docs/` targets (C21) |
| 6 | Cover the heavy end and fix the BMI mix of the training set to the population Apparule serves | BMI of 35 or more covered 89.5% (women) and 86.1% (men); train-v3 has 21.9% of women under BMI 18.5 against 0.7% real (B) | `benchmark/synth/generate.py` `TRAIN` |
| 7 | Say which level the knee measure means; if it is the suprapatella, derive its offset above the joint per sex from ANSUR's knee landmarks rather than the fixed 3 cm | The joint girth reads -1.53 and -1.64 cm under ANSUR's; the girth 3 cm above (a constant chosen in code) reads +0.55 [+0.22, +0.88] and -0.35 [-0.63, -0.08]; the level is worth +2.08 and +1.29 cm on the same mesh; ANSUR's mid-patella sits 1.69 (women) and 0.33 cm (men) below the epicondyle (C2) | `benchmark/body_truth.py` knee, `dataset_validation/landmarks.py`; an owner decision on the definition |
| 8 | Do not validate `gown_length` against the ANSUR proxy; tape it on real people | The fit told the proxy stays 1.86 cm short (MAE 1.88 against 0.84 for the height guess); the proxy does not follow the mesh's gown line, cause not isolated (C2) | NOMO or BodyM if permission comes, or the owner's own tape (H12) |
| 9 | Check the African share and proportions parameters on a larger sample of Black men | Black men's weighted MAE is larger on thigh (5.14 against 2.70 cm), waist, `top_length` and sleeve, not on chest, hip, inseam or shin; n = 26 only, no interval on the differences (C7) | rerun with a Black-men stratum |
| 10 | Treat the proxy lengths' biases of 1.1 to 1.4 cm (men's `top_length` +1.37, `trouser_inseam` +1.24, `shin` +1.15) as a calibration to learn on real data | Fitted to their own tape they still sit that far off (C2); untested on photos | an offset table fitted on the 432 subjects, cross-validated |
| 11 | Tape the three women's measures with no public column on real people | Under bust, bust span and shoulder to under bust are in no public set here (A) | NOMO and BodyM if permission comes, or the owner's own tape (H12) |

Open, not ranked: varying arm, leg and trunk lengths in the training generator (at a fixed arm angle the synthetic sleeve is less spread than the real one, D; the leg and trunk drops cannot separate proportion from definition). Dropped from the first pass because the corrected numbers do not support them: lengthening Anny's arm (a fitted body reproduces a real arm length when taped hanging, C3); deciding between a natural and a navel waist for definition reasons (under 0.7 cm on one mesh, C2); and finding why the tape returned no value for heavy start bodies (all 1,296 fits were read, C1). The thigh tape's level (5 cm below the crotch against ANSUR's gluteal furrow) was not tested here; wider ranges close most of men's thigh gap (C6).

Not a fix: the girth targets. Fitted to the tape the girths are within 2.0 cm for most subjects, so the mesh can carry them; the gap to close is the photo estimator's, and D gives the number to beat.

## Rerun

All commands run from the repository root; they read the dataset folders (never copied into git) and write every number to `VALIDATION_OUT`, outside the repository. The tables here were written from `~/work/apparule-datasets-out/run4`: the 5 Dec run's 1,296 fits (`run3`) with the prior stage rerun on 7 Dec for the reported-height columns (`run.py prior`; every number `run3` held is unchanged, and the length-spread table gained the shoulder rows the text already cited), and E from `~/work/apparule-measure-photos`.

| Target | What it does | Time |
| --- | --- | --- |
| `make dataset-validation-fast` | the synthetic bodies' navel girths and landmark heights (torch and anny), then measure map, coverage and prior baseline | about 5 minutes |
| `make dataset-validation` | the same plus the definition check (`WORKERS=5 PER_STRATUM=12`) | about 6 hours on 8 workers (1,296 fits, 40 iterations and up to 12 starts each, niced, on a loaded machine) |
| `make dataset-validation-photos` | E: the 432 fitted bodies rendered as photos, both estimators on them at both heights, the summary and its tables (`PHOTOS_OUT`, `WORKERS=4`); E's tables are pasted from its output | about 2.5 hours on homebox at four workers (loaded) |
| `make dataset-validation-report` | writes the tables of this document from the numbers | seconds |
| `make benchmark-test` | the Anny tests | seconds |

Paths default to `~/work/apparule-datasets/{ansur2,mendeley-bjv6c9pmp4}`, `~/work/apparule-ml/synth/{train-v3,v2-heldout}` and the L6 results in `~/work/apparule-ml/synth/results_r3_heldout_{exact,typed}`; override `ANSUR`, `MENDELEY`, `SYNTH_TRAIN`, `SYNTH_HELDOUT`, `BENCH_EXACT`, `BENCH_TYPED`. The fit needs the benchmark virtual environment (`~/work/venvs/apparule-ml`, `requirements-benchmark.txt`).

## What this does not show

- A–D involve no photo. E reads photos, but rendered ones of fitted Anny bodies in skin-tight clothes on a plain wall: it cannot show what real clothes, hair, light, cameras or poses do to the estimate.
- ANSUR II is a US Army sample of 17 to 58 year olds. Its Black subgroup is large but is not a Nigerian customer base; in the fit it is 26 men and 73 women.
- Proxy rows stand for the landmark gaps stated in the map; an error on one is a definition gap, a shape-space gap, a search shortfall and ANSUR's own repeatability error together. Held out, the proxies are separated from the rest only as far as `direct_only`'s search settles (C1, C5).
- The fitted errors are those of the bodies this search found, not strict bounds per measure (C1), and not forecasts for the estimator.
- How the estimator's sleeve compares with a tape on real arms photographed by a phone is not measured; E measures it on rendered photos of real-shaped bodies only.
- Three women's measures (under bust, bust span, shoulder to under bust) have no public tape and were not validated; gown length is validated only against a proxy that does not follow its definition.
