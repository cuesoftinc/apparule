"""dataset_validation: the measure map, the ANSUR loader's arithmetic, the prior baseline, the sampler and the report's block substitution."""

import csv

import numpy as np
import pytest

from benchmark.fields import ALL_NAMES, TEMPLATES
from dataset_validation import analysis, ansur, landmarks, measure_map, prior
from dataset_validation.fit import stratified_sample
from dataset_validation.report import substitute


def test_every_template_measure_is_in_exactly_one_tier():
    assert set(measure_map.MAP) == set(ALL_NAMES)
    for sex, names in TEMPLATES.items():
        direct, proxy, none = measure_map.measures(sex, "direct"), measure_map.measures(sex, "proxy"), measure_map.unmatched(sex)
        assert len(direct) + len(proxy) + len(none) == len(names)
        assert set(direct) | set(proxy) | set(none) == set(names)


def test_unmatched_measures_have_no_columns_and_matched_ones_have_some():
    for name, m in {**measure_map.MAP, **measure_map.EXTRA}.items():
        assert bool(m.columns) == (m.tier != measure_map.UNMATCHED), name


def test_only_the_measures_no_public_tape_covers_are_unmatched():
    assert measure_map.unmatched("women") == ("under_bust", "bust_span", "shoulder_to_under_bust")
    assert measure_map.unmatched("men") == ()
    assert measure_map.MAP["gown_length"].tier == measure_map.PROXY and measure_map.MAP["knee"].tier == measure_map.PROXY


def test_a_fit_is_told_the_navel_girth_and_not_the_natural_waist():
    for sex in ("women", "men"):
        names = measure_map.fit_names(sex, "all")
        assert "waist_navel" in names and "waist" not in names
        assert measure_map.fit_names(sex, "direct") == measure_map.measures(sex, "direct")
        assert measure_map.target_of("waist_navel") == 2.0 and measure_map.target_of("sleeve_length") == 1.5


def fake_ansur(folder, rows=40):
    cols = list(dict.fromkeys(list(measure_map.ansur_columns()) + list(ansur.SEGMENT_COLUMNS) + ["stature", "weightkg", "Weightlbs", "Heightin", "Age", "DODRace", "Gender"]))
    for sex, name in ansur.FILES.items():
        rng = np.random.default_rng(1 if sex == "men" else 2)
        with (folder / name).open("w", encoding="latin-1", newline="") as f:
            w = csv.writer(f)
            w.writerow(cols)
            for _ in range(rows):
                row = {c: 1000 + int(rng.integers(0, 50)) for c in cols}
                row["stature"], row["weightkg"], row["Weightlbs"], row["Heightin"], row["Age"], row["DODRace"], row["Gender"] = 1700, 700, 154, 67, 30, 2, sex
                row["cervicaleheight"], row["chestheight"] = 1450, 1250
                w.writerow([row[c] for c in cols])


def test_ansur_loader_derives_lengths_from_heights_in_centimetres(tmp_path):
    fake_ansur(tmp_path)
    t = ansur.load(tmp_path)
    assert t["women"].n == t["men"].n == 40
    assert np.allclose(t["men"].cm["shoulder_to_bust_point"], 20.0)  # (1450 - 1250) mm
    assert np.allclose(t["men"].height_cm, 170.0) and np.allclose(t["men"].weight_kg, 70.0)
    assert np.allclose(t["men"].weight_self_kg, 154 * 0.45359237)  # the reported weight, in pounds in the file
    assert np.allclose(t["men"].height_self_cm, 67 * 2.54)  # the reported height, in inches in the file
    assert "waist_navel" in t["men"].cm and "knee" in t["men"].cm and "gown_length" in t["women"].cm


def test_ansur_loader_refuses_a_missing_file_and_a_wrong_unit(tmp_path):
    with pytest.raises(ansur.DatasetError):
        ansur.load(tmp_path)
    fake_ansur(tmp_path)
    for name in ansur.FILES.values():
        text = (tmp_path / name).read_text(encoding="latin-1").replace(",1700,", ",170,")
        (tmp_path / name).write_text(text, encoding="latin-1")
    with pytest.raises(ansur.DatasetError):
        ansur.load(tmp_path)


def test_prior_recovers_a_known_linear_relation_on_held_out_rows():
    rng = np.random.default_rng(0)
    h = rng.normal(170, 8, 600)
    w = rng.normal(70, 10, 600)
    y = 0.5 * h + 0.8 * w - 20
    err = prior.cross_validate("height_weight", h, w, y) - y
    assert np.abs(err).max() < 1e-6
    assert np.abs(prior.cross_validate("sex_mean", h, w, y) - y).mean() > 3.0


def test_prior_is_scored_on_rows_it_did_not_fit():
    rng = np.random.default_rng(5)
    h, w = rng.normal(170, 8, 30), rng.normal(70, 10, 30)
    y = 0.5 * h + 0.8 * w + rng.normal(0, 5, 30)
    x = prior.design("height_weight_quadratic", h, w)
    fitted, *_ = np.linalg.lstsq(x, y, rcond=None)
    in_sample = np.abs(x @ fitted - y).mean()
    held_out = np.abs(prior.cross_validate("height_weight_quadratic", h, w, y) - y).mean()
    assert held_out > 1.15 * in_sample


def test_stratified_sample_weights_sum_to_one_and_over_sample_the_tails():
    rng = np.random.default_rng(3)
    n = 3000
    h = rng.normal(170, 8, n)
    w = rng.normal(70, 12, n)
    t = ansur.Table("men", n, h, w, np.full(n, 30.0), np.full(n, 1.0), {"waist": rng.normal(90, 8, n)}, w, {})
    rows, weights = stratified_sample(t, 10, 1, ("waist",))
    assert len(rows) == len(set(rows)) and 150 <= len(rows) <= 180  # a thin stratum gives all it has
    assert weights.sum() == pytest.approx(1.0)
    bmi = t.bmi[rows]
    assert (bmi > np.percentile(t.bmi, 95)).mean() > 0.10  # the top 5% of the population holds about 17% of the sample


def test_report_substitution_fails_closed():
    doc = "text\n<!-- table:a -->\nold\n<!-- /table:a -->\n"
    assert "new" in substitute(doc, {"a": "new"})
    with pytest.raises(ValueError):  # a block with no table
        substitute(doc.replace("table:a", "table:z") + "<!-- table:a -->\n<!-- /table:a -->\n", {"a": "x"})
    with pytest.raises(ValueError):  # a table no block asks for
        substitute(doc, {"a": "x", "extra": "y"})
    with pytest.raises(ValueError):
        substitute("no blocks", {"a": "x"})


def test_a_measure_misses_only_when_its_interval_lies_above_the_target():
    assert analysis.verdict([1.2, 1.9], 2.0) == "meets"
    assert analysis.verdict([1.8, 2.3], 2.0) == "unresolved"
    assert analysis.verdict([2.1, 2.6], 2.0) == "misses"


def test_weighted_interval_brackets_the_weighted_mean_and_shrinks_with_more_subjects():
    rng = np.random.default_rng(0)
    small, big = np.abs(rng.normal(0, 2, 60)), np.abs(rng.normal(0, 2, 600))
    a = analysis.weighted_stat(small, np.ones(60), analysis.boot_indices(60))
    b = analysis.weighted_stat(big, np.ones(600), analysis.boot_indices(600))
    assert a["ci"][0] < a["value"] < a["ci"][1] and b["ci"][0] < b["value"] < b["ci"][1]
    assert b["ci"][1] - b["ci"][0] < a["ci"][1] - a["ci"][0]


def test_group_effect_vanishes_when_weight_explains_it():
    rng = np.random.default_rng(1)
    n = 800
    black = rng.random(n) < 0.3
    weight = rng.normal(80, 10, n) + 6 * black  # the group is heavier
    height = rng.normal(170, 8, n)
    y = 0.5 * weight + rng.normal(0, 1, n)  # the measure follows weight alone
    e = analysis.group_effect(y, weight, height, black)
    assert e["raw"]["ci"][0] > 1.0  # raw: looks like a group effect of about 3 cm
    assert e["controlled"]["ci"][0] < 0.0 < e["controlled"]["ci"][1]  # held at the same weight: none


def test_the_taut_tape_spans_a_hollow_and_follows_a_bulge():
    from benchmark.body_truth import _upper_chain
    from benchmark.slicing import polyline_length

    hollow = np.array([[0.0, 0.0], [0.1, -0.05], [0.2, 0.0]])
    assert polyline_length(_upper_chain(hollow)) == pytest.approx(0.2)  # straight across
    bulge = np.array([[0.0, 0.0], [0.1, 0.05], [0.2, 0.0]])
    assert polyline_length(_upper_chain(bulge)) == pytest.approx(2 * np.hypot(0.1, 0.05))


def _arm_tube(radius=0.04, length=0.6, rings=48, around=32):
    """A closed arm hanging straight: a cylinder under a hemispherical shoulder, apex at z = length (a revolved surface, rings from the apex down)."""
    zs = [length + radius * np.cos(t) for t in np.linspace(0.0, np.pi / 2, rings // 2, endpoint=False)[1:]] + list(np.linspace(length, 0.0, rings))
    rs = [radius * np.sin(t) for t in np.linspace(0.0, np.pi / 2, rings // 2, endpoint=False)[1:]] + [radius] * rings
    ang = np.linspace(0.0, 2 * np.pi, around, endpoint=False)
    verts = [[0.0, 0.0, length + radius]] + [[r * np.cos(a), r * np.sin(a), z] for z, r in zip(zs, rs, strict=True) for a in ang] + [[0.0, 0.0, 0.0]]
    faces = [[0, 1 + i, 1 + (i + 1) % around] for i in range(around)]
    for k in range(len(zs) - 1):
        for i in range(around):
            a, b = 1 + k * around + i, 1 + k * around + (i + 1) % around
            faces += [[a, a + around, b], [b, a + around, b + around]]
    last = 1 + (len(zs) - 1) * around
    faces += [[len(verts) - 1, last + (i + 1) % around, last + i] for i in range(around)]
    return np.array(verts), np.array(faces)


def test_sleeve_outseam_follows_the_outside_of_the_arm_from_the_acromion_to_the_wrist():
    from types import SimpleNamespace

    from benchmark.body_truth import BodyTape
    from benchmark.slicing import Mesh

    radius, length = 0.04, 0.6
    v, f = _arm_tube(radius, length)
    acromion = np.array([0.0, 0.0, length + radius])
    wrist = np.array([0.0, 0.0, 0.05])  # above the tube's closed end
    tape = SimpleNamespace(mesh=Mesh(v, f), acromion=lambda side: acromion, j={"wrist_l": wrist, "wrist_r": wrist})
    tape.sleeve_outseam = lambda side, ac=None: BodyTape.sleeve_outseam(tape, side, ac)
    chord = float(np.linalg.norm(acromion - wrist)) * 100
    surface = landmarks.sleeve_outseam_side(tape, "l")
    quarter_arc_excess = (np.pi / 2 - 1.0) * radius * 100  # the shoulder's dome: a quarter circle of the radius against its straight drop
    assert surface == pytest.approx(chord + quarter_arc_excess, abs=0.15)
    assert landmarks.sleeve_outseam(tape) == pytest.approx(surface, abs=0.15)


def test_photo_score_weights_subjects_and_counts_the_target_share():
    from dataset_validation import photos

    err = np.array([0.5, -1.0, 3.0, -4.0])
    w = np.array([0.4, 0.4, 0.1, 0.1])
    s = photos.score(err, w, "bust")
    assert s["mae"]["value"] == pytest.approx(0.4 * 0.5 + 0.4 * 1.0 + 0.1 * 3.0 + 0.1 * 4.0)
    assert s["bias"]["value"] == pytest.approx(0.4 * 0.5 - 0.4 * 1.0 + 0.1 * 3.0 - 0.1 * 4.0)
    assert s["within_target"] == pytest.approx(0.8)  # the two errors under 2.0 cm carry 80% of the weight
    assert s["mae"]["ci"][0] <= s["mae"]["value"] <= s["mae"]["ci"][1]
    assert photos.score(err, w, "shoulder")["target"] == 1.5


def test_photo_worst_cases_are_the_largest_absolute_errors():
    from dataset_validation import photos

    rows = [{"id": k} for k in "abc"]
    out = photos.worst(rows, np.array([10.0, 20.0, 30.0]), np.array([11.0, 15.0, 30.5]), k=2)
    assert [d["id"] for d in out] == ["b", "a"] and out[0]["error_cm"] == 5.0


def test_photo_guess_is_fitted_without_the_scored_subjects():
    from dataset_validation import photos

    rng = np.random.default_rng(5)
    n = 400
    h = rng.normal(170, 8, n)
    w = rng.normal(70, 10, n)
    cm = {name: 0.5 * h + 0.3 * w + rng.normal(0, 1, n) for name in photos.matched("men")}
    t = ansur.Table("men", n, h, w, np.full(n, 30.0), np.full(n, 1.0), cm, w + 1.0, {}, h + 2.0)
    truths = {f"s{i}": {"sex": "men", "meta": {"ansur_row": i}} for i in range(5)}
    t.cm["chest"][:5] += 1000.0  # a scored subject leaking into the fit would drag every guess up
    guess = photos.prior_guess({"men": t}, truths)
    for i in range(5):
        assert guess["exact"][f"s{i}"]["chest"] == pytest.approx(0.5 * h[i] + 0.3 * w[i], abs=1.0)
        # fitted on the reported values, the guess learns their offset: the same body gets the same guess from either input
        assert guess["self"][f"s{i}"]["chest"] == pytest.approx(0.5 * h[i] + 0.3 * w[i], abs=1.0)


def test_typed_guess_is_fitted_and_predicted_on_the_reported_height():
    rng = np.random.default_rng(9)
    n = 600
    h = rng.normal(170, 8, n)
    w = rng.normal(70, 10, n)
    reported = h + rng.normal(2.0, 2.0, n)  # people report a little tall, with scatter
    t = ansur.Table("men", n, h, w, np.full(n, 30.0), np.full(n, 1.0), {k: 0.6 * h + rng.normal(0, 0.3, n) for k in measure_map.scored_names("men")}, w, {}, reported)
    ok, errors = prior.cv_errors(t, "men")
    e = errors["sleeve_length"]
    assert ok.all()
    assert np.mean(np.abs(e["height_typed"])) > 2 * np.mean(np.abs(e["height"]))  # the scatter of the reported height costs accuracy
    assert abs(np.mean(e["height_typed"])) < 0.2  # but its offset is learned, not passed on as a bias


# -- round 2: the held-out half, the tuned routes and the typed-weight gate (dataset_validation/accuracy.py) --


def _men_table(n: int = 3000, seed: int = 11) -> ansur.Table:
    rng = np.random.default_rng(seed)
    h, w = rng.normal(176, 7, n), rng.normal(85, 12, n)
    cm = {k: 0.4 * h + 0.3 * w + rng.normal(0, 2, n) for k in measure_map.scored_names("men")}
    return ansur.Table("men", n, h, w, np.full(n, 30.0), np.full(n, 1.0), cm, w + 1.0, {}, h + 2.0)


def test_the_held_out_half_is_fixed_disjoint_and_split_within_each_stratum():
    from dataset_validation import accuracy

    t = _men_table()
    rows, _ = stratified_sample(t, 12, 20261205, measure_map.scored_names("men"))
    sample = {"men": {"rows": rows.tolist()}}
    a, b = accuracy.split({"men": t}, sample), accuracy.split({"men": t}, sample)
    assert a == b  # fixed by its seed
    score, tune = a["score"]["men"], a["tune"]["men"]
    assert not score & tune and score | tune == set(rows.tolist())
    cell = accuracy.strata(t, "men")
    for stratum in {cell[r] for r in rows}:
        n_score = sum(cell[r] == stratum for r in score)
        n_tune = sum(cell[r] == stratum for r in tune)
        assert n_score - n_tune in (0, 1)  # half each, an odd stratum's extra subject scored


def _records(n: int, photo_noise: float, bias: float, seed: int = 3) -> tuple[list[dict], dict[str, dict], dict]:
    """`n` men whose tape is 0.4 h + 0.3 w (the guess's own model, so the guess errs only by the spread a person has from it) and whose
    photo reads the tape plus `bias` and noise; every subject in one stratum, equal weights."""
    rng = np.random.default_rng(seed)
    h, w = rng.normal(176, 7, n), rng.normal(85, 12, n)
    tape = 0.4 * h + 0.3 * w + rng.normal(0, 2.0, n)
    photo = tape + bias + rng.normal(0, photo_noise, n)
    truths = {}
    for i in range(n):
        meta = {"weight_kg": float(w[i]), "height_self_cm": float(h[i]), "weight_self_kg": float(w[i]), "sample_weight": 1.0, "ansur_cm": {"chest": float(tape[i])}}
        truths[f"ansur_men_{i:04d}"] = {"sex": "men", "height_cm": float(h[i]), "meta": meta}
    recs = [{"id": k, "sex": "men", "heights": "exact", "status": "measured", "cm": {"chest": float(photo[i])}} for i, k in enumerate(truths)]
    beta = [0.4 * 170 + 0.3 * 70, 4.0, 3.0]  # the design's centred units: height in dm from 170, weight in 10 kg from 70
    model = {"men": {"chest": {"beta": beta, "sd": 2.0}}, "women": {}}
    return recs, truths, model


def test_the_gate_releases_a_reading_better_than_the_guess_and_never_changes_it():
    from dataset_validation import accuracy

    recs, truths, model = _records(400, photo_noise=0.5, bias=0.0)
    gate = accuracy.fit_gate(recs, truths, set(truths), model, "exact")
    rule = gate["rules"]["men"]["chest"]
    assert rule["release"] and rule["tune_mae_photo"] < rule["tune_mae_guess"] and "share" not in rule
    out = accuracy.apply_gate(recs, truths, gate, "exact")
    kept = [r for r in out if "chest" in r["cm"]]
    assert len(kept) >= 0.98 * len(out)  # only a reading over three spreads from the guess is withheld
    assert all(r["withheld"] == ["chest"] for r in out if r not in kept)
    by_id = {r["id"]: r["cm"]["chest"] for r in recs}
    assert all(r["cm"]["chest"] == by_id[r["id"]] for r in kept)


def test_the_gate_withholds_a_girth_the_photos_read_worse_than_the_guess():
    from dataset_validation import accuracy

    recs, truths, model = _records(400, photo_noise=10.0, bias=6.0)  # a biased, noisy reading cannot beat the guess
    gate = accuracy.fit_gate(recs, truths, set(truths), model, "exact")
    assert not gate["rules"]["men"]["chest"]["release"]
    out = accuracy.apply_gate(recs, truths, gate, "exact")
    assert all("chest" not in r["cm"] and r["withheld"] == ["chest"] for r in out)


def test_a_proxy_girth_is_never_gated_since_the_guess_learnt_another_definition():
    from dataset_validation import accuracy

    assert set(accuracy.gated_names("men")) == {"chest", "hip", "thigh"}
    assert set(accuracy.gated_names("women")) == {"bust", "hip", "thigh"}
    recs, truths, model = _records(400, photo_noise=10.0, bias=6.0)
    for r in recs:
        r["cm"]["neck"] = r["cm"]["chest"]
    for t in truths.values():
        t["meta"]["ansur_cm"]["neck"] = t["meta"]["ansur_cm"]["chest"]
    model["men"]["neck"] = model["men"]["chest"]
    gate = accuracy.fit_gate(recs, truths, set(truths), model, "exact")
    assert "neck" not in gate["rules"]["men"]
    assert all("neck" in r["cm"] for r in accuracy.apply_gate(recs, truths, gate, "exact"))


def test_offsets_are_learnt_on_the_tune_half_and_taken_off_by_height_and_sex():
    from dataset_validation import accuracy

    recs, truths, _ = _records(100, photo_noise=0.0, bias=2.5)
    tune = set(list(truths)[:50])
    off = accuracy.fit_offsets(recs, truths, tune)
    assert off["exact/men"]["chest"] == pytest.approx(2.5)
    fixed = accuracy.take_off(recs, off)
    assert all(r["cm"]["chest"] == pytest.approx(truths[r["id"]]["meta"]["ansur_cm"]["chest"]) for r in fixed)
    typed = accuracy.take_off([r | {"heights": "typed"} for r in recs], off, {"typed": "exact"})
    assert typed[0]["cm"]["chest"] == pytest.approx(recs[0]["cm"]["chest"] - 2.5)


def test_before_and_after_are_scored_on_one_truth_and_a_redefined_measure_gets_no_verdict():
    from dataset_validation import accuracy

    truths, before, after = {}, [], []
    for i in range(40):
        k = f"s{i:02d}"
        front_chest = 103.0 if i == 0 else 100.0  # one body's landmark moved: the mean change stays under the threshold, the old truth is not used
        truths[k] = {"sex": "men", "measures": {"chest": 100.0, "sleeve_length": 60.0}, "meta": {"measures_front": {"chest": front_chest, "sleeve_length": 57.0}}}
        before.append({"id": k, "sex": "men", "status": "measured", "cm": {"chest": 101.0, "sleeve_length": 57.2}})
        after.append({"id": k, "sex": "men", "status": "measured", "cm": {"chest": 100.5, "sleeve_length": 60.3}})
    ch = accuracy.paired_change(before, after, truths)["exact/men"]
    assert ch["chest"]["verdict"] == "better" and ch["chest"]["change"] == pytest.approx(-0.5)
    assert ch["sleeve_length"]["verdict"] == "definition changed"
    assert ch["sleeve_length"]["before_own_truth"] == pytest.approx(0.2) and ch["sleeve_length"]["after_own_truth"] == pytest.approx(0.3)


def test_a_route_changes_only_when_it_beats_the_trained_one_on_the_tune_half_by_the_margin():
    from dataset_validation import accuracy

    truths = {f"ansur_men_{i:04d}": {"sex": "men", "meta": {"sample_weight": 1.0, "ansur_cm": {"hip": 100.0, "chest": 100.0}}} for i in range(20)}
    recs = [{"id": k, "sex": "men", "direct": {"hip": 102.0, "chest": 100.02}, "mesh": {"hip": 100.5, "chest": 100.0}} for k in truths]
    routes = accuracy.tune_routes(recs, truths, set(truths), {"hip": "direct", "chest": "direct"})
    assert routes["hip"]["route"] == "mesh"  # 0.5 against 2.0 cm
    assert routes["chest"]["route"] == "direct"  # 0.00 against 0.02: within the margin, the trained route stays


def test_a_proxy_measure_is_never_tuned_to_a_tape_of_another_definition():
    from dataset_validation import accuracy

    truths = {f"ansur_men_{i:04d}": {"sex": "men", "meta": {"sample_weight": 1.0, "ansur_cm": {"neck": 40.0}}} for i in range(20)}
    recs = [{"id": k, "sex": "men", "direct": {"neck": 42.0}, "mesh": {"neck": 40.0}} for k in truths]
    routes = accuracy.tune_routes(recs, truths, set(truths), {"neck": "direct"})
    assert "neck" not in routes and set(routes) == {"shoulder", "bust", "chest", "hip", "thigh", "sleeve_length"}


def test_a_route_bought_on_real_people_is_refused_when_it_costs_on_the_synthetic_held_out_captures():
    from dataset_validation import accuracy

    truths = {f"ansur_men_{i:04d}": {"sex": "men", "meta": {"sample_weight": 1.0, "ansur_cm": {"hip": 100.0}}} for i in range(20)}
    recs = [{"id": k, "sex": "men", "direct": {"hip": 102.0}, "mesh": {"hip": 100.5}} for k in truths]
    costly = {"heldout_mae_cm": {"hip": {"direct_typed": 0.60, "mesh": 0.90, "mean": 0.64}}}
    free = {"heldout_mae_cm": {"hip": {"direct_typed": 0.60, "mesh": 0.62, "mean": 0.70}}}
    assert accuracy.tune_routes(recs, truths, set(truths), {"hip": "direct"}, costly)["hip"]["route"] == "mean"  # mesh costs 0.3 cm there
    assert accuracy.tune_routes(recs, truths, set(truths), {"hip": "direct"}, free)["hip"]["route"] == "mesh"
