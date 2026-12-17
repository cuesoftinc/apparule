"""Reading a design off pictures: the prompt, the parsing and the checks of the model's answer. The model is a fake callable.

Needs numpy, scipy, Pillow and pygltflib (the tryon venv): the checks are `tryon.post3d.check_design`."""

from __future__ import annotations

import base64
import json

import pytest

pytest.importorskip("numpy")
pytest.importorskip("scipy")
pytest.importorskip("pygltflib")

from worker.design import (  # noqa: E402
    NO_GARMENT,
    UNREADABLE,
    DesignError,
    DesignReader,
    build_prompt,
    category_in,
    flat_schema,
    parse_frame,
    parse_people,
    parse_reading,
    parse_wearers,
    people_prompt,
)

TREE = {
    "meta": {
        "upper": {"v": None, "range": ["FittedShirt", "Shirt", None], "type": "select_null"},
        "bottom": {"v": None, "range": ["PencilSkirt", "Pants", None], "type": "select_null"},
    },
    "shirt": {"length": {"v": 1.2, "range": [0.5, 3.5], "type": "float"}, "strapless": {"v": False, "range": [True, False], "type": "bool"}},
    "pencil-skirt": {"length": {"v": 1.0, "range": [0.2, 3.6], "type": "float"}},
}
SCHEMA = flat_schema(TREE)
GOOD = {
    "garment": True,
    "wearer": "female",
    "base_colour": "#F0EBDE",
    "summary": "Ivory gown",
    "settings": {"meta.bottom": "PencilSkirt", "shirt.length": 1.0},
    "floor_param": "pencil-skirt.length",
    "hem_gap": 6,
}


def answer(**changes) -> str:
    return "Here you go:\n```json\n" + json.dumps({**GOOD, **changes}) + "\n```"


def test_the_flat_schema_names_every_leaf_by_its_path():
    assert set(SCHEMA) == {"meta.upper", "meta.bottom", "shirt.length", "shirt.strapless", "pencil-skirt.length"}
    assert SCHEMA["shirt.length"] == {"type": "float", "range": [0.5, 3.5], "default": 1.2}


def test_the_prompt_lists_the_settings_and_the_hint():
    prompt = build_prompt(SCHEMA, "male")
    assert "shirt.length: float [0.5, 3.5] (default 1.2)" in prompt and "cut for a male" in prompt and '"garment": false' in prompt
    assert "Say whom" in build_prompt(SCHEMA, None)


def test_a_good_answer_becomes_a_reading_as_run_job_takes_it():
    r = parse_reading(answer(), SCHEMA)
    assert r == {
        "design": {"settings": GOOD["settings"], "floor_param": "pencil-skirt.length", "hem_gap": 6.0},
        "wearer": "female",
        "base_colour": "#f0ebde",
        "summary": "Ivory gown",
        "fabric": "cotton",
        "printed": None,
        "details": [],
        "sells": "outfit",
        "hem_cut": False,
    }


def test_the_prompt_teaches_the_real_collars_and_closures():
    prompt = build_prompt(SCHEMA, None)
    assert "lapel_standing true" in prompt and "Hood2Panels" in prompt and "Turtle" in prompt
    assert "zips and plackets are not drafted" in prompt and "hem_band" in prompt


def test_the_details_the_pattern_leaves_out_are_kept_and_unknown_ones_dropped():
    reading = parse_reading(answer(details=["zip", "hem_band", "wings"]), SCHEMA)
    assert reading["details"] == ["zip", "hem_band"]
    assert parse_reading(answer(details="zip"), SCHEMA)["details"] == []


def test_the_designers_hint_wins_over_the_models_guess():
    assert parse_reading(answer(wearer="female"), SCHEMA, "male")["wearer"] == "male"


@pytest.mark.parametrize(
    ("text", "reason"),
    [
        ("I cannot see a garment", UNREADABLE),
        ("{not json}", UNREADABLE),
        ('{"garment": false}', NO_GARMENT),
        (answer(settings={}), NO_GARMENT),
        (answer(settings={"meta.upper": "Cape"}), "not usable"),
        (answer(settings={"shirt.length": "nine", "meta.upper": "Shirt"}), "not a number"),
        (answer(settings={"nope": 1, "meta.upper": "Shirt"}), "unknown parameter nope"),
        (answer(wearer="child"), "whom"),
        (answer(base_colour="red"), "colour"),
        (answer(floor_param="shirt.strapless"), "hem length"),
    ],
)
def test_an_unusable_answer_fails_with_plain_words(text, reason):
    with pytest.raises(DesignError, match=reason):
        parse_reading(text, SCHEMA)


def test_a_missing_or_silly_hem_gap_falls_back_to_the_default():
    assert parse_reading(answer(hem_gap=500), SCHEMA)["design"]["hem_gap"] == 2.0
    assert parse_reading(json.dumps({k: v for k, v in GOOD.items() if k != "hem_gap"}), SCHEMA)["design"]["hem_gap"] == 2.0


def test_the_reader_sends_the_pictures_with_their_media_types(tmp_path):
    jpeg, png = tmp_path / "0.img", tmp_path / "1.png"
    jpeg.write_bytes(b"\xff\xd8\xff\xe0jpeg")
    png.write_bytes(b"\x89PNG\r\n\x1a\nrest")
    seen = {}

    def vision(prompt, pictures):
        if "How many people" in prompt or "which side of the garment" in prompt:  # the frame and view questions, not the reading
            return "{}"
        seen.update(prompt=prompt, pictures=pictures)
        return answer()

    reading = DesignReader(vision, SCHEMA, max_images=2)([jpeg, png, jpeg], "female")
    assert [mt for mt, _ in seen["pictures"]] == ["image/jpeg", "image/png"] and "cut for a female" in seen["prompt"]
    assert reading["wearer"] == "female"


def test_claude_goes_through_vertex_when_a_project_and_region_are_set_and_through_the_key_otherwise(monkeypatch):
    import sys
    import types

    from worker.config import VisionConfig
    from worker.design import anthropic_vision

    made = []

    class Reply:
        content = [types.SimpleNamespace(type="text", text="ok")]

    def client(kind):
        class C:
            def __init__(self, **kw):
                made.append((kind, kw))
                self.messages = types.SimpleNamespace(create=lambda **k: made.append((kind, "model", k["model"])) or Reply())

        return C

    fake = types.SimpleNamespace(Anthropic=client("api"), AnthropicVertex=client("vertex"))
    monkeypatch.setitem(sys.modules, "anthropic", fake)
    assert anthropic_vision(VisionConfig(vertex_project="p", vertex_region="global"))("hi", [("image/png", b"x")]) == "ok"
    assert made[0] == ("vertex", {"project_id": "p", "region": "global", "timeout": 120.0, "max_retries": 2})
    assert made[1] == ("vertex", "model", "claude-sonnet-5-5")
    made.clear()
    for cfg in (VisionConfig(), VisionConfig(vertex_project="p"), VisionConfig(vertex_region="global")):
        anthropic_vision(cfg)
        assert made.pop() == ("api", {"timeout": 120.0, "max_retries": 2})


def _chain_reader(gemini_text, claude_text, claude_calls):
    from worker.llm import GeminiThenClaude

    def claude(prompt, pictures, timeout):
        claude_calls.append(timeout)
        return claude_text

    return DesignReader(GeminiThenClaude(lambda p, pics, t: gemini_text, claude), SCHEMA)


def test_a_gemini_reading_that_is_a_usable_design_is_kept(tmp_path):
    img = tmp_path / "a.png"
    img.write_bytes(b"\x89PNG\r\n\x1a\n" + b"0" * 8)
    claude_calls = []
    reading = _chain_reader(answer(), "unused", claude_calls)([img], None)
    assert reading["summary"] == "Ivory gown" and claude_calls == []


def test_a_gemini_reading_that_is_not_a_design_goes_to_claude(tmp_path):
    img = tmp_path / "a.png"
    img.write_bytes(b"\x89PNG\r\n\x1a\n" + b"0" * 8)
    claude_calls = []
    bad_values = [answer(settings={"shirt.length": "99"}), "I think it is a gown.", answer(base_colour="ivory")]
    for bad in bad_values:
        claude_calls.clear()
        reading = _chain_reader(bad, answer(summary="From Claude"), claude_calls)([img], None)
        assert reading["summary"] == "From Claude" and len(claude_calls) == 1


def test_gemini_saying_there_is_no_garment_is_an_answer_and_claude_is_not_asked(tmp_path):
    img = tmp_path / "a.png"
    img.write_bytes(b"\x89PNG\r\n\x1a\n" + b"0" * 8)
    claude_calls = []
    with pytest.raises(DesignError, match="No garment"):
        _chain_reader('{"garment": false}', answer(), claude_calls)([img], None)
    assert claude_calls == []


def test_when_both_models_give_a_bad_reading_the_error_is_claudes(tmp_path):
    img = tmp_path / "a.png"
    img.write_bytes(b"\x89PNG\r\n\x1a\n" + b"0" * 8)
    with pytest.raises(DesignError, match="could not be read"):
        _chain_reader("nope", "still nope", [])([img], None)


FULL = flat_schema(
    {
        "meta": {
            "upper": {"v": None, "range": ["FittedShirt", "Shirt", None], "type": "select_null"},
            "bottom": {"v": None, "range": ["SkirtCircle", "Skirt2", "PencilSkirt", "GodetSkirt", None], "type": "select_null"},
        },
        "shirt": {"length": {"v": 1.2, "range": [0.5, 3.5], "type": "float"}},
        "skirt": {"length": {"v": 0.2, "range": [-0.2, 0.95], "type": "float"}},
        "flare-skirt": {"length": {"v": 0.2, "range": [-0.2, 0.95], "type": "float"}},
        "pencil-skirt": {"length": {"v": 0.4, "range": [0.2, 0.95], "type": "float"}},
        "godet-skirt": {"base": {"v": "PencilSkirt", "range": ["Skirt2", "PencilSkirt"], "type": "select"}},
    }
)


@pytest.mark.parametrize(
    ("settings", "named", "expected"),
    [
        ({"meta.bottom": "SkirtCircle"}, "skirt.length", "flare-skirt.length"),  # a setting of another skirt moves nothing: the gown stayed knee length
        ({"meta.bottom": "Skirt2"}, "flare-skirt.length", "skirt.length"),
        ({"meta.bottom": "PencilSkirt"}, "pencil-skirt.length", "pencil-skirt.length"),
        ({"meta.bottom": "GodetSkirt"}, "pencil-skirt.length", "pencil-skirt.length"),
        ({"meta.bottom": "GodetSkirt", "godet-skirt.base": "Skirt2"}, "pencil-skirt.length", "skirt.length"),
        ({"meta.upper": "Shirt"}, "skirt.length", "shirt.length"),
        ({"meta.bottom": "SkirtCircle"}, None, None),  # null stays a hem above the floor
    ],
)
def test_the_floor_setting_is_the_one_that_moves_the_chosen_hem(settings, named, expected):
    reading = parse_reading(answer(settings=settings, floor_param=named), FULL)
    assert reading["design"]["floor_param"] == expected


def test_the_prompt_tells_the_model_which_setting_each_skirt_takes():
    assert "flare-skirt.length for SkirtCircle" in build_prompt(SCHEMA, None)


PIECES = {
    "pieces": [
        {"role": "top", "settings": {"meta.upper": "Shirt", "shirt.length": 1.3}, "floor_param": None},
        {"role": "bottom", "settings": {"meta.bottom": "PencilSkirt", "pencil-skirt.length": 0.7}, "floor_param": "pencil-skirt.length", "hem_gap": 3},
    ]
}


def pieces_answer(**changes) -> str:
    return json.dumps({k: v for k, v in {**GOOD, **PIECES, **changes}.items() if k not in ("settings", "floor_param", "hem_gap")})


def test_separate_garments_are_read_as_pieces_the_bottom_first():
    design = parse_reading(pieces_answer(), SCHEMA)["design"]
    assert [p["role"] for p in design["pieces"]] == ["bottom", "top"]
    assert design["pieces"][0] == {"role": "bottom", "settings": {"meta.bottom": "PencilSkirt", "pencil-skirt.length": 0.7}, "floor_param": "pencil-skirt.length", "hem_gap": 3.0}
    assert design["pieces"][1]["floor_param"] is None and design["pieces"][1]["hem_gap"] == 2.0


def test_a_piece_may_not_set_the_other_garments_part():
    both = {"pieces": [{"role": "top", "settings": {"meta.upper": "Shirt", "meta.bottom": "PencilSkirt"}}, PIECES["pieces"][1]]}
    design = parse_reading(pieces_answer(**both), SCHEMA)["design"]
    assert "meta.bottom" not in design["pieces"][1]["settings"]


@pytest.mark.parametrize(
    "pieces",
    [
        [PIECES["pieces"][0]],
        [PIECES["pieces"][0], PIECES["pieces"][0]],
        [PIECES["pieces"][0], {"role": "bottom", "settings": {"meta.upper": "Shirt"}}],
        [PIECES["pieces"][0], {"role": "belt", "settings": {"meta.bottom": "Pants"}}],
        [PIECES["pieces"][0], {"role": "bottom", "settings": {"meta.bottom": "Pants", "shirt.length": "99"}}],
    ],
)
def test_pieces_that_are_not_a_top_and_a_bottom_are_not_a_reading(pieces):
    with pytest.raises(DesignError):
        parse_reading(pieces_answer(pieces=pieces), SCHEMA)


def test_a_top_sewn_to_a_bottom_is_not_cut_as_long_as_a_dress():
    settings = {"meta.upper": "Shirt", "meta.bottom": "PencilSkirt", "shirt.length": 3.0}
    assert parse_reading(answer(settings=settings), SCHEMA)["design"]["settings"]["shirt.length"] == 1.2
    assert parse_reading(answer(settings={"meta.upper": "Shirt", "shirt.length": 3.0}, floor_param=None), SCHEMA)["design"]["settings"]["shirt.length"] == 3.0


SLEEVES = flat_schema(
    {
        **TREE,
        "sleeve": {
            "sleeveless": {"v": True, "range": [True, False], "type": "bool"},
            "length": {"v": 0.3, "range": [0.1, 1.15], "type": "float"},
            "end_width": {"v": 1.0, "range": [0.2, 2], "type": "float"},
        },
    }
)


@pytest.mark.parametrize(
    ("sleeve", "end_width"),
    [
        ({"sleeve.sleeveless": False, "sleeve.length": 1.0}, 0.3),  # a long sleeve left at the default bell cuff is fitted
        ({"sleeve.sleeveless": False, "sleeve.length": 1.0, "sleeve.end_width": 1.4}, 1.4),  # a wide cuff the model asked for stays
        ({"sleeve.sleeveless": False, "sleeve.length": 0.3}, None),  # a short sleeve keeps its opening
        ({"sleeve.sleeveless": True}, None),
    ],
)
def test_a_long_sleeve_is_fitted_unless_the_reading_opens_it(sleeve, end_width):
    settings = parse_reading(answer(settings={"meta.upper": "Shirt", **sleeve}, floor_param=None), SLEEVES)["design"]["settings"]
    assert settings.get("sleeve.end_width") == end_width


def test_the_hem_gap_keeps_the_hem_clear_of_the_floor():
    assert parse_reading(answer(hem_gap=0), SCHEMA)["design"]["hem_gap"] == 1.5
    assert parse_reading(answer(hem_gap=None), SCHEMA)["design"]["hem_gap"] == 2.0


def test_the_prompt_teaches_lengths_separates_and_jackets():
    prompt = build_prompt(SCHEMA, None)
    for phrase in ("waist lines", "share of the arm", '"pieces"', "SimpleLapel", "one jumpsuit or dress", "floor length"):
        assert phrase in prompt


def test_a_long_fitted_sleeve_reaches_the_wrist_and_a_three_quarter_one_stays():
    def sleeve(length):
        return parse_reading(answer(settings={"meta.upper": "Shirt", "sleeve.sleeveless": False, "sleeve.length": length}, floor_param=None), SLEEVES)["design"]["settings"][
            "sleeve.length"
        ]

    assert sleeve(1.0) == 1.08 and sleeve(0.85) == 0.85


def test_a_long_skirt2_is_flared_at_least_enough_not_to_hug_the_legs_and_a_short_one_is_left_alone():
    skirt = flat_schema(
        {
            **TREE,
            "skirt": {"length": {"v": 0.2, "range": [-0.2, 0.95], "type": "float"}, "flare": {"v": 0, "range": [0, 20], "type": "int"}},
            "meta": {**TREE["meta"], "bottom": {"v": None, "range": ["Skirt2", None], "type": "select_null"}},
        }
    )

    def flare(**kw):
        return parse_reading(answer(settings={"meta.bottom": "Skirt2", **kw}, floor_param=None), skirt)["design"]["settings"].get("skirt.flare")

    assert flare(**{"skirt.length": 0.95, "skirt.flare": 5}) == 16 and flare(**{"skirt.length": 0.95}) == 16
    assert flare(**{"skirt.length": 0.95, "skirt.flare": 18}) == 18 and flare(**{"skirt.length": 0.4}) is None


def test_a_number_just_outside_its_range_is_moved_onto_the_edge_and_a_wrong_kind_still_fails():
    assert parse_reading(answer(settings={"meta.upper": "Shirt", "shirt.length": 4.0}, floor_param=None), SCHEMA)["design"]["settings"]["shirt.length"] == 3.5
    assert parse_reading(answer(settings={"meta.upper": "Shirt", "shirt.length": 0.1}, floor_param=None), SCHEMA)["design"]["settings"]["shirt.length"] == 0.5
    with pytest.raises(DesignError):
        parse_reading(answer(settings={"meta.upper": "Shirt", "shirt.length": "long"}, floor_param=None), SCHEMA)


def test_a_fitted_long_sleeve_gets_a_cuff_band_unless_the_reading_names_another_cuff():
    cuffs = flat_schema(
        {
            **TREE,
            "sleeve": {
                "sleeveless": {"v": True, "range": [True, False], "type": "bool"},
                "length": {"v": 0.3, "range": [0.1, 1.15], "type": "float"},
                "cuff": {"type": {"v": None, "range": ["CuffBand", "CuffSkirt", None], "type": "select_null"}},
            },
        }
    )

    def cuff(**kw):
        return parse_reading(answer(settings={"meta.upper": "Shirt", "sleeve.sleeveless": False, "sleeve.length": 1.0, **kw}, floor_param=None), cuffs)["design"]["settings"][
            "sleeve.cuff.type"
        ]

    assert cuff() == "CuffBand" and cuff(**{"sleeve.cuff.type": "CuffSkirt"}) == "CuffSkirt"


def test_a_fitted_top_worn_alone_is_drafted_as_a_narrow_shirt_and_a_dress_bodice_stays_fitted():
    alone = parse_reading(answer(settings={"meta.upper": "FittedShirt", "shirt.length": 1.2}, floor_param=None), SCHEMA)["design"]["settings"]
    assert alone == {"meta.upper": "Shirt", "shirt.length": 1.2, "shirt.width": 1.0}  # a fitted bodice ends at the waist: alone it would be a crop top
    tee = parse_reading(pieces_answer(pieces=[{"role": "top", "settings": {"meta.upper": "FittedShirt"}}, PIECES["pieces"][1]]), SCHEMA)["design"]["pieces"][1]
    assert tee["settings"]["meta.upper"] == "Shirt"
    dress = parse_reading(answer(settings={"meta.upper": "FittedShirt", "meta.bottom": "PencilSkirt"}), SCHEMA)["design"]["settings"]
    assert dress["meta.upper"] == "FittedShirt"


DRESS = flat_schema(  # GarmentCode's own ranges for what a dress reading touches (assets/design_params/default.yaml)
    {
        "meta": {
            "upper": {"v": None, "range": ["FittedShirt", "Shirt", None], "type": "select_null"},
            "bottom": {
                "v": None,
                "range": ["SkirtCircle", "AsymmSkirtCircle", "GodetSkirt", "Pants", "Skirt2", "SkirtManyPanels", "PencilSkirt", "SkirtLevels", None],
                "type": "select_null",
            },
        },
        "shirt": {"length": {"v": 1.2, "range": [0.5, 3.5], "type": "float"}},
        "skirt": {"length": {"v": 0.2, "range": [-0.2, 0.95], "type": "float"}, "flare": {"v": 0, "range": [0, 20], "type": "int"}},
        "flare-skirt": {"length": {"v": 0.2, "range": [-0.2, 0.95], "type": "float"}},
        "pencil-skirt": {"length": {"v": 0.4, "range": [0.2, 0.95], "type": "float"}},
        "levels-skirt": {"length": {"v": 0.5, "range": [0.2, 0.95], "type": "float"}},
        "pants": {"length": {"v": 0.3, "range": [0.2, 0.9], "type": "float"}},
        "godet-skirt": {"base": {"v": "PencilSkirt", "range": ["Skirt2", "PencilSkirt"], "type": "select"}},
        "sleeve": {"sleeveless": {"v": True, "range": [True, False], "type": "bool"}},
    }
)
# What production read off "Midnight blue satin slip dress, cut on the bias." (15 Dec): a mid-calf slip dress, its length put on a skirt it does not use.
SLIP_DRESS = {
    "garment": True,
    "wearer": "female",
    "base_colour": "#191e32",
    "summary": "A deep blue satin slip dress with thin spaghetti straps, a low scoop neckline, and a midi-length silhouette.",
    "settings": {"meta.upper": "FittedShirt", "meta.bottom": "Skirt2", "shirt.length": 1.2, "sleeve.sleeveless": True, "pencil-skirt.length": 0.8},
    "floor_param": None,
    "hem_gap": 30.0,
}


def dress(settings: dict, floor_param: str | None = None) -> dict:
    return parse_reading(json.dumps({**SLIP_DRESS, "settings": settings, "floor_param": floor_param}), DRESS)["design"]


def test_the_slip_dress_keeps_its_mid_calf_length_on_the_skirt_it_is_drafted_with():
    design = parse_reading(json.dumps(SLIP_DRESS), DRESS)["design"]
    assert design["settings"]["meta.upper"] == "FittedShirt" and design["settings"]["meta.bottom"] == "Skirt2"
    assert design["settings"]["skirt.length"] == 0.8  # was left at Skirt2's default 0.2: a mini, drafted above the knee
    assert "pencil-skirt.length" not in design["settings"]
    assert design["settings"]["skirt.flare"] == 16  # long enough to need the flare that keeps it off the legs
    assert design["floor_param"] is None


SKIRTS = {"Skirt2": "skirt.length", "PencilSkirt": "pencil-skirt.length", "SkirtCircle": "flare-skirt.length", "SkirtLevels": "levels-skirt.length"}


@pytest.mark.parametrize("bottom", [*SKIRTS, "AsymmSkirtCircle", "SkirtManyPanels", "GodetSkirt"])
@pytest.mark.parametrize("stray", list(SKIRTS.values()))
def test_a_dress_length_read_onto_any_other_skirt_moves_to_the_skirt_in_use(bottom, stray):
    from worker.design import hem_param

    settings = {"meta.upper": "FittedShirt", "meta.bottom": bottom, stray: 0.75}
    want = hem_param(settings, DRESS)
    got = dress(settings)["settings"]
    assert got[want] == 0.75
    assert all(name == want or name not in got for name in SKIRTS.values())


def test_a_length_the_skirt_already_has_is_kept_and_trousers_take_no_skirt_length():
    assert dress({"meta.upper": "FittedShirt", "meta.bottom": "Skirt2", "skirt.length": 0.4, "pencil-skirt.length": 0.8})["settings"]["skirt.length"] == 0.4
    jumpsuit = dress({"meta.upper": "Shirt", "meta.bottom": "Pants", "skirt.length": 0.8})["settings"]
    assert "pants.length" not in jumpsuit  # another scale: the share of the whole leg


def test_a_bodice_read_with_a_skirt_length_and_no_skirt_is_a_dress_and_not_a_top():
    got = dress({"meta.upper": "FittedShirt", "sleeve.sleeveless": True, "pencil-skirt.length": 0.8})["settings"]
    assert got["meta.upper"] == "FittedShirt" and got["meta.bottom"] == "PencilSkirt" and got["pencil-skirt.length"] == 0.8
    gown = dress({"meta.upper": "FittedShirt", "skirt.length": 0.9}, floor_param="skirt.length")
    assert gown["settings"]["meta.bottom"] == "Skirt2" and gown["floor_param"] == "skirt.length"


def test_a_long_top_and_the_top_of_separates_never_gain_a_skirt():
    kaftan = dress({"meta.upper": "Shirt", "shirt.length": 3.0, "skirt.length": 0.8})["settings"]
    assert "meta.bottom" not in kaftan and kaftan["shirt.length"] == 3.0
    separates = {
        "pieces": [
            {"role": "top", "settings": {"meta.upper": "Shirt", "skirt.length": 0.8}},
            {"role": "bottom", "settings": {"meta.bottom": "Skirt2", "pencil-skirt.length": 0.7}},
        ]
    }
    bottom, top = parse_reading(json.dumps({**{k: v for k, v in SLIP_DRESS.items() if k != "settings"}, **separates}), DRESS)["design"]["pieces"]
    assert "meta.bottom" not in top["settings"]
    assert bottom["settings"]["skirt.length"] == 0.7


@pytest.mark.parametrize(("shirt", "skirt"), [(1.8, 0.24), (2.2, 0.4), (2.9, 0.669), (3.5, 0.9)])
def test_a_top_read_as_long_as_the_dress_hands_its_length_to_the_skirt_before_it_is_cut_to_the_waist(shirt, skirt):
    got = dress({"meta.upper": "FittedShirt", "meta.bottom": "Skirt2", "shirt.length": shirt})["settings"]
    assert got["shirt.length"] == 1.2 and got["skirt.length"] == pytest.approx(skirt, abs=1e-3)


@pytest.mark.parametrize(("bottom", "shirt"), [("Skirt2", 1.5), ("PencilSkirt", 1.5), ("PencilSkirt", 2.0), ("SkirtLevels", 2.3), ("SkirtCircle", 1.3)])
def test_a_top_read_only_to_the_hip_or_thigh_never_drafts_the_skirt_shorter_than_its_default(bottom, shirt):
    got = dress({"meta.upper": "FittedShirt", "meta.bottom": bottom, "shirt.length": shirt})["settings"]
    assert SKIRTS[bottom] not in got and got["shirt.length"] == 1.2


# A post sells one item, however much else the model in the picture wears: the coach jacket post was drawn as a jumpsuit with trousers.
def test_a_jacket_post_is_an_upper_body_garment_with_no_legs():
    outfit = {"meta.upper": "Shirt", "meta.bottom": "Pants", "shirt.length": 1.5, "pants.length": 0.8}
    for shape in (
        {"settings": outfit, "floor_param": None},
        {"pieces": [{"role": "bottom", "settings": {"meta.bottom": "Pants"}}, {"role": "top", "settings": {"meta.upper": "Shirt", "shirt.length": 1.5}}]},
    ):
        design = parse_reading(answer(sells="top", **shape), SCHEMA)["design"]
        assert "pieces" not in design and design["floor_param"] is None
        assert design["settings"]["meta.upper"] == "Shirt" and "meta.bottom" not in design["settings"] and "pants.length" not in design["settings"]


def test_a_trousers_post_is_the_trousers_alone_and_an_outfit_stays_whole():
    both = {"meta.upper": "Shirt", "meta.bottom": "Pants", "shirt.length": 1.5}
    trousers = parse_reading(answer(sells="bottom", settings=both, floor_param=None), SCHEMA)["design"]["settings"]
    assert trousers["meta.bottom"] == "Pants" and "meta.upper" not in trousers and "shirt.length" not in trousers
    assert parse_reading(answer(sells="outfit", settings=both, floor_param=None), SCHEMA)["design"]["settings"]["meta.bottom"] == "Pants"


def test_a_sale_with_nothing_of_that_kind_is_not_a_reading():
    with pytest.raises(DesignError):
        parse_reading(answer(sells="top", settings={"meta.bottom": "Pants"}, floor_param=None), SCHEMA)


def test_the_caption_reaches_the_reader_and_the_prompt(tmp_path):
    caption = "오버사이즈 코치 재킷, 3레이어 나일론"
    assert caption in build_prompt(SCHEMA, None, caption) and '"sells"' in build_prompt(SCHEMA, None)
    seen = []
    jpeg = tmp_path / "a.jpg"
    jpeg.write_bytes(b"\xff\xd8\xff\xe0data")

    def vision(prompt, pictures):
        seen.append(prompt)
        return answer(sells="top", settings={"meta.upper": "Shirt", "meta.bottom": "Pants"}, floor_param=None)

    reading = DesignReader(vision, SCHEMA)([jpeg], None, title=caption)
    assert caption in seen[0] and "meta.bottom" not in reading["design"]["settings"]


def test_the_sellers_garment_length_reaches_the_reader_prompt():
    prompt = build_prompt(SCHEMA, None, "Maxi dress", garment_length_cm=142.5)
    assert "142.5 cm" in prompt and "cut the hem off" in prompt
    assert "142.5" not in build_prompt(SCHEMA, None, "Maxi dress")  # none given: nothing to say
    for unusable in (None, 0, 5, 301, True, "140"):
        assert "The seller measured" not in build_prompt(SCHEMA, None, "Maxi dress", garment_length_cm=unusable)


def test_the_reader_is_given_the_length_and_reports_a_cut_hem():
    seen = []

    def vision(prompt, pictures):
        if "How many people" in prompt or "which side of the garment" in prompt:  # the frame and view questions, not the reading
            return "{}"
        seen.append(prompt)
        return answer(hem_cut=True)

    jpeg = b"\xff\xd8\xff" + b"0" * 20
    reader = DesignReader(vision, SCHEMA)
    told = reader([_garment_picture(jpeg)], None, title="Gown", garment_length_cm=138)
    assert "138 cm" in seen[-1] and told["hem_cut"] is True
    plain = DesignReader(lambda prompt, pictures: answer(), SCHEMA)([_garment_picture(jpeg)], None)
    assert plain["hem_cut"] is False


def _garment_picture(data: bytes):
    import tempfile
    from pathlib import Path

    f = Path(tempfile.mkdtemp()) / "a.jpg"
    f.write_bytes(data)
    return f


def test_what_the_post_names_decides_its_category_and_a_workbench_decides_nothing():
    assert category_in("Wide-leg trousers in dark wool") == "bottom" and category_in("Jacket and trousers, sold as a set") is None
    assert category_in("Il banco di lavoro. Forbici, gesso, un metro di stoffa.") is None
    assert category_in("나일론 카고 팬츠, 와이드핏") == "bottom" and category_in("오버사이즈 코치 재킷, 3레이어 나일론") == "top"
    assert category_in("Oversized coach jacket") == "top" and category_in("Kente dress") is None
    assert '`sells` is "bottom"' in build_prompt(SCHEMA, None, "Wide-leg trousers") and "The post says it is" not in build_prompt(SCHEMA, None, "A workbench")


def test_a_dress_a_set_or_an_adjective_does_not_name_a_category():
    for words in (
        "Short kente dress, for brunch and the beach",
        "Reception dress, full skirt",
        "Ensemble couple en wax : chemise et robe assortis",
        "Street set: cropped bomber and cargo trousers",
        "A bridal suit: ivory jacket, wide-leg trouser",
    ):
        assert category_in(words) is None, words
    assert category_in("Linen shorts, high waist") == "bottom"


def test_trousers_named_by_the_post_can_never_come_out_as_a_top():
    both = {"meta.upper": "Shirt", "meta.bottom": "PencilSkirt", "shirt.length": 1.0}
    top_read = answer(settings=both, sells="top", floor_param="pencil-skirt.length")
    assert parse_reading(top_read, SCHEMA)["sells"] == "top"  # the picture alone may say top
    named = parse_reading(top_read, SCHEMA, None, "bottom")
    assert named["sells"] == "bottom" and "meta.upper" not in named["design"]["settings"] and "shirt.length" not in named["design"]["settings"]
    with pytest.raises(DesignError):  # no trousers in the answer: it fails, it does not turn into a top
        parse_reading(answer(settings={"meta.upper": "Shirt", "shirt.length": 1.0}, sells="top", floor_param=None), SCHEMA, None, "bottom")


def test_a_redraw_of_an_unchanged_post_keeps_its_category_and_a_changed_one_reads_afresh():
    both = {"meta.upper": "Shirt", "meta.bottom": "PencilSkirt", "shirt.length": 1.0}
    seen = []

    def vision(prompt, pictures):
        if "How many people" in prompt or "which side of the garment" in prompt:  # the frame and view questions, not the reading
            return "{}"
        seen.append(prompt)
        return answer(settings=both, sells="top", floor_param="pencil-skirt.length")

    jpeg = b"\xff\xd8\xff" + b"0" * 20
    reader = DesignReader(vision, SCHEMA)
    kept = reader([_write(jpeg)], None, title="A workbench", context="bottega, sartoria", category="bottom")
    assert kept["sells"] == "bottom" and 'sells` is "bottom"' in seen[-1]  # the stored category, though the picture reads as a top
    fresh = reader([_write(jpeg)], None, title="A workbench", context="bottega, sartoria", category=None)
    assert fresh["sells"] == "top"  # nothing stored (the inputs changed): the picture decides
    named = reader([_write(jpeg)], None, title="A workbench", context="wide-leg trousers, wool", category="top")
    assert named["sells"] == "bottom"  # the post's own words outrank what was stored


def _write(data: bytes):
    import tempfile
    from pathlib import Path

    f = Path(tempfile.mkdtemp()) / "a.jpg"
    f.write_bytes(data)
    return f


def _solid(rgb: tuple[int, int, int], size: tuple[int, int] = (300, 400)) -> bytes:
    import io

    from PIL import Image

    out = io.BytesIO()
    Image.new("RGB", size, rgb).save(out, "JPEG", quality=95)
    return out.getvalue()


GROUP = _solid((90, 60, 40))  # the group photo: shadow and skin
ALONE = _solid((110, 130, 140))  # the one wearer cut out: the dusty blue-grey cloth


def _counting(people: int, box, seen: list, reading_for=None, wearers=None, views=None):
    """A fake model: the people question answers `people` and `box` (or `wearers`, a list of {sex, box, where}); the view question answers `views`
    (every picture a front by default); a reading answers `reading_for(picture)` (the GOOD answer by default)."""

    def vision(prompt, pictures):
        if "which side of the garment" in prompt:
            seen.append(("views", len(pictures)))
            return json.dumps({"views": views or ["front"] * len(pictures)})
        if prompt.startswith(("The post's caption", "The garment read")) and "How many people" in prompt:
            seen.append(("count", pictures[0][1]))
            return json.dumps({"people": people, "wearers": wearers} if wearers is not None else {"people": people, "wearers": [{"box": box}] if box else []})
        seen.append(("read", pictures[0][1]))
        return reading_for(pictures[0][1]) if reading_for else answer(summary="Lace gown")

    return vision


def test_a_picture_of_several_people_is_read_off_the_one_wearer_cut_out_of_it():
    # Kemi Aso-Ebi House: five bridesmaids in five cuts of one lace. Read whole, the reading mixed the cuts and the colour came from shadow and skin, and the
    # try-on provider, handed the group, drew a bodysuit under an open robe.
    seen, cut = [], []

    def isolate(photo, box, summary):
        cut.append((photo, box, summary))
        return ALONE

    reading = DesignReader(_counting(5, [207, 360, 1000, 629], seen), SCHEMA, isolate=isolate)([_write(GROUP)], None, title="Aso-ebi season in Houston")
    assert cut == [(GROUP, [207, 360, 1000, 629], "")]  # the box and where she stands; never the summary or the caption
    assert [kind for kind, _ in seen] == ["read", "views", "count", "read"]  # read again off the one wearer, from the seller's crop and the cut-out
    assert reading["people"] == 5 and reading["wearer_box"] == [207, 360, 1000, 629]
    assert base64.b64decode(reading["garment_picture"]) == ALONE  # stored beside the glb, the try-on provider's garment
    colour = [int(reading["material"]["colour"][i : i + 2], 16) for i in (1, 3, 5)]
    assert abs(colour[0] - 110) < 12 and abs(colour[2] - 140) < 12  # the cut-out's cloth, not the group's shadow


def test_a_picture_of_one_person_keeps_mains_reading_and_is_never_redrawn():
    seen, cut = [], []
    reading = DesignReader(_counting(1, [0, 100, 1000, 900], seen), SCHEMA, isolate=lambda *a: cut.append(a) or ALONE)([_write(GROUP)], None)
    plain = DesignReader(lambda p, pics: answer(summary="Lace gown"), SCHEMA)([_write(GROUP)], None)
    assert cut == [] and seen == [("read", GROUP), ("views", 1), ("count", GROUP)]
    assert reading == plain and "garment_picture" not in reading  # the same reading and material as without the question


MAN = {"sex": "male", "box": [100, 50, 1000, 400], "where": "the man on the left"}
WOMAN = {"sex": "female", "box": [150, 550, 1000, 900], "where": "the woman on the right"}


def _couple(wearers, hint=None, views=None):
    """A couple's post read with a fake image model that gives each person's cut-out a colour of its own."""
    seen, cut = [], []

    def isolate(photo, box, where):
        cut.append((box, where))
        return {tuple(MAN["box"]): ALONE, tuple(WOMAN["box"]): OTHER}[tuple(box)]

    reading = DesignReader(_counting(2, None, seen, wearers=wearers, views=views), SCHEMA, isolate=isolate)([_write(GROUP)], hint, title="Kente wedding cloth for the couple")
    return reading, cut


OTHER = _solid((200, 60, 70))


def test_a_couples_post_cuts_out_each_wearer_and_keeps_the_one_the_wearer_tag_names_for_the_reading():
    # Staging a602b93e, a kente wedding cloth for two: the people question picked the person "most fully in view", the man, and a woman's try-on got his open
    # cloth. Both wearers are cut out now; the post's wearer tag decides which one drives the reading, and the other is kept for the shopper it fits.
    reading, cut = _couple([MAN, WOMAN])
    assert [c[0] for c in cut] == [MAN["box"]]  # only the reading's wearer goes to the image model; the other is the seller's own crop
    assert base64.b64decode(reading["garment_picture"]) == ALONE and reading["wearer_box"] == MAN["box"]  # no tag: the first listed
    assert base64.b64decode(reading["wearer_pictures"]["female"])[:3] == b"\xff\xd8\xff"
    reading, cut = _couple([MAN, WOMAN], hint="female")
    assert [c[0] for c in cut] == [WOMAN["box"]]
    assert base64.b64decode(reading["garment_picture"]) == OTHER and reading["wearer_box"] == WOMAN["box"]
    assert base64.b64decode(reading["wearer_pictures"]["male"])[:3] == b"\xff\xd8\xff"


def test_one_cut_out_for_each_sex_so_a_bridal_party_costs_no_more_than_before():
    bridesmaids = [{"sex": "female", "box": [200 + i, 100 * i, 1000, 100 * i + 90], "where": f"woman {i}"} for i in range(4)]
    cut = []
    reading = DesignReader(_counting(4, None, [], wearers=bridesmaids), SCHEMA, isolate=lambda photo, box, where: cut.append(box) or ALONE)([_write(GROUP)], None)
    assert cut == [bridesmaids[0]["box"]] and "wearer_pictures" not in reading


def test_a_couples_other_wearer_is_the_sellers_own_crop_never_a_redraw_and_never_the_other_cloth():
    # Staging a602b93e: the image model answered no picture for the woman (a bralette under the cloth), and when it did draw her the cut-out made the provider
    # draw a skin-coloured strip and a blob. Her picture is the seller's own pixels, so it cannot be refused, redrawn or the man's cloth.
    from worker.isolate import IsolateError

    asked = []

    def isolate(photo, box, where):
        asked.append(box)
        if box == WOMAN["box"]:
            raise IsolateError("The model answered no picture of the garment.")
        return ALONE

    reading = DesignReader(_counting(2, None, [], wearers=[MAN, WOMAN]), SCHEMA, isolate=isolate)([_write(GROUP)], None)
    assert asked == [MAN["box"]]
    assert base64.b64decode(reading["garment_picture"]) == ALONE
    crop = base64.b64decode(reading["wearer_pictures"]["female"])
    assert crop[:3] == b"\xff\xd8\xff" and crop != ALONE
    from worker.isolate import IsolateError as Gone

    def main_gone(photo, box, where):
        raise Gone("The one garment could not be cut out of a picture of several people; try again later.")

    with pytest.raises(DesignError, match="could not be cut out"):  # the reading's own wearer cannot be faked from the group photo
        DesignReader(_counting(2, None, [], wearers=[MAN, WOMAN]), SCHEMA, isolate=main_gone)([_write(GROUP)], None)


def test_the_people_question_lists_the_wearers_and_the_summary_does_not_pick_one():
    text = people_prompt("Open kente cloth for a man.", "Kente for the couple")
    assert "most fully in view first" in text and "does not choose a person" in text and "only stands by" in text
    assert "the one most fully in view, the most central" not in text  # the old pick-one rule
    assert [(w.sex, w.box) for w in parse_wearers(json.dumps({"people": 3, "wearers": [MAN, {"sex": "unknown", "box": [0, 0, 600, 300]}, {"box": "x"}]}))] == [
        ("male", MAN["box"]),
        (None, [0, 0, 600, 300]),
    ]
    assert parse_wearers("no idea") == []


def test_a_back_view_is_never_drawn_as_a_front_and_the_seller_is_asked_for_a_front_photo():
    # Staging 894a3fda: a black column gown photographed from behind was read and drawn as the front of a dress.
    seen = []
    with pytest.raises(DesignError, match="Only the back of the garment is shown. Add a photo of its front"):
        DesignReader(_counting(1, None, seen, views=["back"]), SCHEMA, isolate=lambda *a: ALONE)([_write(GROUP)], None)
    assert [k for k, _ in seen] == ["read", "views"]  # no people question, no cut-out


def test_a_back_photo_beside_a_front_photo_is_kept_as_an_extra_view_and_the_try_on_is_given_the_front():
    seen = []
    front = _solid((30, 30, 30))
    reading = DesignReader(_counting(1, None, seen, views=["back", "front"]), SCHEMA)([_write(GROUP), _write(front)], None)
    assert [k for k, _ in seen if k != "read"] == ["views", "count"] and ("count", front) in seen  # the front is the picture asked about
    assert base64.b64decode(reading["garment_picture"]) == front
    plain = DesignReader(_counting(1, None, [], views=["front", "back"]), SCHEMA)([_write(GROUP), _write(front)], None)
    assert "garment_picture" not in plain  # a front first, as before: the post photo is the garment


def test_a_view_question_that_fails_or_is_unreadable_never_blocks_a_garment():
    from worker.design import parse_views

    assert parse_views("no idea", 2) == ["front", "front"] and parse_views('{"views": ["back"]}', 2) == ["front", "front"]
    assert parse_views('{"views": ["back", "sideways"]}', 2) == ["back", "front"]

    def vision(prompt, pictures):
        if "which side of the garment" in prompt:
            raise RuntimeError("quota")
        return answer()

    assert DesignReader(vision, SCHEMA)([_write(GROUP)], None)["base_colour"]


def test_the_reading_prompt_is_mains_so_a_seeded_reading_does_not_move():
    # The reading is seeded (#838): any change to its prompt re-rolls every garment (the kente came back strapless, the cargo's hem moved). The count is a
    # separate question; these are main's prompts at 5187cedf9.
    import hashlib

    for args, digest in (
        ((SCHEMA, None, "Short kente dress", None, None), "88efdafbc51ae12de3c2d94a0b11f4907131719d81ddff5832093f581db503d3"),
        ((SCHEMA, "female", "Wide-leg trousers", "bottom", 138), "488bfcaed5ed1b4676c25ce08861555a714b805fc585056fb1e19da375e88622"),
    ):
        assert hashlib.sha256(build_prompt(*args).encode()).hexdigest() == digest


def test_a_group_photo_that_cannot_be_cut_out_fails_and_never_answers_the_mixed_reading():
    from worker.isolate import IsolateError

    def broken(photo, box, summary):
        raise IsolateError("The one garment could not be cut out of a picture of several people; try again later.")

    with pytest.raises(DesignError, match="could not be cut out"):
        DesignReader(_counting(2, [150, 520, 1000, 856], []), SCHEMA, isolate=broken)([_write(GROUP)], None)
    with pytest.raises(DesignError, match="could not be told apart"):  # several people and no box: no wearer to cut out
        DesignReader(_counting(3, None, []), SCHEMA, isolate=lambda *a: ALONE)([_write(GROUP)], None)


def test_the_people_answer_is_read_or_left_safe():
    assert parse_people('{"people": 5, "wearers": [{"sex": "female", "box": [207.4, 360, 1000, 629]}]}') == (5, [207, 360, 1000, 629])
    assert parse_people('{"people": 5, "wearer_box": [207.4, 360, 1000, 629]}') == (5, [207, 360, 1000, 629])  # the one-wearer shape
    for people, box in ((0, [0, 0, 10, 10]), ("two", [0, 0]), (True, "box"), (None, [1200, -5, 1400, 1000])):
        assert parse_people(json.dumps({"people": people, "wearers": [{"box": box}]})) == (1, None)
    assert parse_people("no idea") == (1, None)
    text = people_prompt("Lace gown.", "Aso-ebi season")
    assert "Lace gown" in text and "Aso-ebi season" in text and "wearers" in text


def test_the_cut_out_is_never_told_the_caption_or_the_summary():
    # Staging 9b0ce421: the caption's "one adire offcut" reached the image model through the summary and was drawn as a patch on plain denim.
    told = []
    summary = "Patchwork denim jacket with one adire offcut"

    def vision(prompt, pictures):
        if "How many people" in prompt or "which side of the garment" in prompt:
            return json.dumps({"people": 3, "wearer_box": [100, 200, 900, 700], "wearer_where": "the man in front, back to the camera"})
        return answer(summary=summary)

    DesignReader(vision, SCHEMA, isolate=lambda photo, box, where: told.append((box, where)) or ALONE)([_write(GROUP)], None, title="Patchwork denim with an adire offcut")
    assert told == [([100, 200, 900, 700], "the man in front, back to the camera")]
    from worker.isolate import prompt as isolate_prompt

    text = isolate_prompt(*told[0])
    assert "adire" not in text and "denim" not in text and "Patchwork" not in text
    assert "Draw nothing that is not visible in the photo" in text and "the man in front" in text


def test_the_wearer_is_read_off_the_sellers_crop_first_and_the_cut_out_second():
    # Staging 3418d664: the cut-out came back with a squared neckline and the reading of it said SquareNeckHalf where the photo's is round.
    import io

    from PIL import Image

    sent = []

    def vision(prompt, pictures):
        if "How many people" in prompt or "which side of the garment" in prompt:
            return json.dumps({"people": 2, "wearer_box": [300, 400, 1000, 700], "wearer_where": "the woman on the right"})
        sent.append((prompt, pictures))
        return answer()

    DesignReader(vision, SCHEMA, isolate=lambda *a: ALONE)([_write(GROUP)], None)
    prompt, pictures = sent[-1]
    assert len(pictures) == 2 and pictures[1][1] == ALONE
    crop = Image.open(io.BytesIO(pictures[0][1]))
    assert crop.size[0] < 300 and crop.size[1] <= 400  # the seller's pixels around the box (400-700 of 1000 wide, plus a margin), not the whole photo
    assert "authority for the garment's shape" in prompt and "follow the first picture" in prompt
    assert prompt.index("Two pictures are attached") < prompt.index("Answer with one JSON object")
    assert "Two pictures are attached" not in sent[0][0]  # the first reading, and so its seed, is as it was


@pytest.mark.parametrize("flag", [True, False])
def test_the_frame_check_flags_a_cropped_hem_the_first_reading_missed(flag):
    # Staging 8c8b01b5: a hem-cropped kitenge photo was read hem_cut=false, so the seller was never asked for the length.
    def vision(prompt, pictures):
        if "How many people" in prompt or "which side of the garment" in prompt:
            return json.dumps({"people": 1, "wearer_box": [0, 100, 1000, 900], "hem_cut": flag})
        return answer(hem_cut=False)

    reading = DesignReader(vision, SCHEMA)([_write(GROUP)], None, title="Kitenge dress")
    assert reading["hem_cut"] is flag


def test_the_frame_check_never_lowers_a_flag_the_reading_raised_and_a_bad_answer_changes_nothing():
    reading = DesignReader(lambda p, pics: answer(hem_cut=True), SCHEMA)([_write(GROUP)], None)
    assert reading["hem_cut"] is True  # the frame question got a design back: no count, so the first answer stands
    assert parse_frame('{"people": 1, "hem_cut": "yes"}') == ("", False)
    assert parse_frame("no idea") == ("", False)
    assert parse_frame('{"wearers": [{"where": "  the woman\\n on the left ", "box": [0, 0, 500, 500]}], "hem_cut": true}') == ("the woman on the left", True)


def test_the_frame_question_teaches_the_picture_edge_and_asks_no_garment_detail_for_the_cut_out():
    text = people_prompt("Kitenge dress.", "Kitenge dress")
    assert "hem_cut" in text and "runs off the frame" in text and "bottom edge" in text
    assert "where" in text and "name no clothing" in text


def test_a_garment_is_never_cut_out_with_a_prompt_that_takes_a_caption():
    # The class: every module that asks an image model to draw gets no caption and no reading; only the box and where the person stands.
    import inspect
    from pathlib import Path

    import worker.isolate as isolate

    assert list(inspect.signature(isolate.prompt).parameters) == ["box", "where"]
    assert list(inspect.signature(isolate.GeminiIsolate.__call__).parameters) == ["self", "picture", "box", "where"]
    drawing = [p.name for p in Path(isolate.__file__).parent.glob("*.py") if "responseModalities" in p.read_text()]
    assert drawing == ["isolate.py"]  # a second drawing module must be added to this check on purpose


def test_a_crop_of_one_wearer_stops_halfway_to_the_partner_beside_her():
    # Staging 17 Dec, a602b93e: the seller's crop of the woman kept the man's arm and cloth on her left edge.
    import io

    from PIL import Image

    from worker.design import crop_wearer

    buf = io.BytesIO()
    Image.new("RGB", (1000, 1000), "white").save(buf, "JPEG")
    her, him = [200, 520, 1000, 900], [200, 100, 1000, 560]  # y0, x0, y1, x1: his cloth reaches into her box
    alone = Image.open(io.BytesIO(crop_wearer(buf.getvalue(), her)))
    beside = Image.open(io.BytesIO(crop_wearer(buf.getvalue(), her, [him])))
    assert alone.width == 500  # 460 to 960: the margin reaches 60 units past her box on both sides
    assert abs(beside.width - (960 - 540)) <= 1  # halfway between his edge (560) and hers (520)
    far = Image.open(io.BytesIO(crop_wearer(buf.getvalue(), her, [[200, 0, 1000, 100]])))
    assert far.width == alone.width  # a partner well away leaves the margin as it was


def test_known_limit_the_second_wearer_gets_the_crop_whichever_sex_it_is():
    # Not a promise that this is better, a statement of what it does: on staging a602b93e the crop was the better input for the woman and the worse one for the man
    # (a long yellow robe where the model's cut-out gave the open cloth, red-gold wrap and dark leg). A post read or tagged female makes the man the second
    # wearer, so he gets the crop. Follow-up: pick each wearer's picture by a quality check, not by main or second (ledger N357).
    reading, cut = _couple([MAN, WOMAN], hint="female")
    assert [c[0] for c in cut] == [WOMAN["box"]]
    assert base64.b64decode(reading["wearer_pictures"]["male"])[:3] == b"\xff\xd8\xff" and base64.b64decode(reading["wearer_pictures"]["male"]) != ALONE
