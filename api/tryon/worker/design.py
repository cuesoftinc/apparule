"""Reads a garment's design off its pictures: a vision model, injected as a callable, answers GarmentCode settings; they are checked against GarmentCode's own parameter list.

`Vision` takes the prompt and the pictures as (media type, bytes) and answers the model's text.
`design_vision` is the real one (Gemini on Vertex AI, Claude as the fallback, worker/llm.py); tests pass a fake.
"""

from __future__ import annotations

import base64
import json
import logging
import re
from collections.abc import Callable
from pathlib import Path
from typing import NamedTuple

from tryon.fabric import FABRICS, fabric_word, material_from_files

from .category import category_in
from .config import VisionConfig
from .llm import GeminiThenClaude, GeminiVertex, RejectedAnswer

Vision = Callable[[str, list[tuple[str, bytes]]], str]
log = logging.getLogger("worker.design")

DETAILS = ("zip", "buttons", "placket", "hem_band", "drawstring", "pockets", "embroidery", "hood_cord")  # what a reading may report the pattern leaves out
COLOUR = re.compile(r"^#[0-9a-fA-F]{6}$")
WEARERS = ("female", "male")
DEFAULT_HEM_GAP = 2.0
MIN_HEM_GAP = 1.5  # cm: the hem hangs clear of the floor plane the cloth rests on
MEDIA_TYPES = {".jpg": "image/jpeg", ".jpeg": "image/jpeg", ".png": "image/png", ".webp": "image/webp", ".gif": "image/gif"}
NO_GARMENT = "No garment found in the picture."
UNREADABLE = "The picture could not be read as a garment."
BACK_VIEW = "Only the back of the garment is shown. Add a photo of its front."  # common (garment3d.go) tells the seller to add one by this opening
MAX_WEARERS = 4  # people listed by the people question


BOTTOM_LENGTH = {  # meta.bottom -> the setting that sets its hem; a setting of another garment part moves nothing
    "SkirtCircle": "flare-skirt.length",
    "AsymmSkirtCircle": "flare-skirt.length",
    "SkirtManyPanels": "flare-skirt.length",
    "Skirt2": "skirt.length",
    "PencilSkirt": "pencil-skirt.length",
    "SkirtLevels": "levels-skirt.length",
    "Pants": "pants.length",
}
GODET_BASE_LENGTH = {"Skirt2": "skirt.length", "PencilSkirt": "pencil-skirt.length"}
UPPER_LENGTH = "shirt.length"  # a dress cut as one long top has no skirt
# The skirts' lengths share one scale (the share of the leg below the hip), so a length the reading put on the wrong skirt carries over as it is; pants.length
# (the share of the whole leg) and shirt.length (waist lines from the neck) do not. Each skirt length names the skirt that reads it.
SKIRT_LENGTH = {"skirt.length": "Skirt2", "pencil-skirt.length": "PencilSkirt", "flare-skirt.length": "SkirtCircle", "levels-skirt.length": "SkirtLevels"}
# shirt.length (waist lines from the neck) and the skirt length that ends at the same place, from the guide's marks: mid-thigh, knee, ankle.
SHIRT_TO_SKIRT = ((1.7, 0.2), (2.2, 0.4), (3.5, 0.9))


class DesignError(ValueError):
    """The reading is not a usable design; the text is plain words."""


def flat_schema(design: dict) -> dict[str, dict]:
    """GarmentCode's nested `design` tree (assets/design_params/default.yaml) to {"meta.upper": {type, range}}."""
    flat: dict[str, dict] = {}

    def walk(node: dict, prefix: str) -> None:
        for name, child in node.items():
            if isinstance(child, dict) and "v" in child and "type" in child:
                flat[prefix + name] = {"type": child["type"], "range": child["range"], "default": child["v"]}
            elif isinstance(child, dict):
                walk(child, prefix + name + ".")

    walk(design, "")
    return flat


def load_schema(garmentcode_dir: str | Path) -> dict[str, dict]:
    import yaml

    path = Path(garmentcode_dir) / "assets" / "design_params" / "default.yaml"
    return flat_schema(yaml.safe_load(path.read_text())["design"])


GUIDE = """How the settings read a garment (measured on GarmentCode's own body, `waist_line` is the neck-to-waist length, about 32 cm):
- shirt.length is in waist lines: 1.0 reaches the waist, 1.3 the hip (a shirt), 1.5 the upper thigh (a blazer or jacket), 1.7 mid-thigh (a tunic or long shirt), 2.2 the knee, 3.5 the ankle (a shirt-cut gown or kaftan, with floor_param "shirt.length").
- pants.length is the share of the leg: 0.5 the knee, 0.7 mid-calf, 0.8 the ankle. Skirt lengths (skirt, pencil-skirt, flare-skirt, levels-skirt) are the share of the leg from the hip: 0.4 the knee, 0.7 mid-calf, 0.95 the floor.
- sleeve.length is the share of the arm: 0.3 a short sleeve, 0.5 the elbow, 0.75 three-quarter, 1.0 the wrist. A fitted long sleeve to the wrist is sleeve.length 1.08 with sleeve.end_width 0.3 (the cuff then fits the wrist); sleeve.end_width 1.0 and above opens the cuff like a bell or a wide kaftan sleeve.
- FittedShirt is a bodice that always ends at the waist: use it only sewn to a skirt (a dress). A top worn alone, fitted or not (a t-shirt, a blouse, a fitted top), is
  meta.upper Shirt, with shirt.width 1.0 when it is fitted.
- A one-piece dress is meta.upper (FittedShirt for a fitted bodice) with shirt.length 1.0 and a skirt in meta.bottom; the skirt carries the dress's length, to the knee, mid-calf or floor, so always set the length of the skirt you chose (skirt.length for Skirt2, pencil-skirt.length for PencilSkirt, flare-skirt.length for SkirtCircle): the length of another skirt is ignored and the dress is drafted at its skirt's short default. A slip dress is FittedShirt with sleeve.sleeveless true and a skirt. An A-line skirt (widening from the hip to a wide hem) is Skirt2 with skirt.flare 16 (clearly A-line) to 20 (8 is slight); the hem widens with it; a straight skirt is Skirt2 with skirt.flare 0 or PencilSkirt, and a pencil-skirt.flare of 1.0 keeps its hem as wide as the hip. Without a flare a long skirt hugs the legs and splits open at the sides when they spread. A long top alone (a tunic, kaftan, abaya) is meta.upper with a long shirt.length and no meta.bottom.
- When the picture shows a top and a bottom that are separate garments (a blazer or jacket over trousers, a tunic over trousers, a shirt with a skirt, a two-piece set), answer `pieces` and leave `settings` out. A single `settings` object with both meta.upper and meta.bottom is sewn into one jumpsuit or dress.
- A caption names what the post sells. Read only that item: a jacket sold on a model who also wears trousers and a hoodie is the jacket alone, a top with no meta.bottom. Say which in `sells`.
- A coach jacket, bomber, parka or coat is meta.upper Shirt, shirt.length 1.4 to 1.5 (mid-thigh at most), shirt.width 1.2 to 1.3 when oversized, sleeve.sleeveless false and sleeve.length 1.0; no meta.bottom when it is sold alone.
- A blazer or jacket is meta.upper Shirt with shirt.length 1.5, collar.component.style SimpleLapel, collar.f_collar VNeckHalf, collar.fc_depth in bust lines down to the top button (1.0 when it buttons at the bust, 1.2 for a low single button), collar.component.depth 7 (the lapel's width in cm: a notched blazer lapel is 7 to 8) and sleeve.sleeveless false with sleeve.length 1.0; shirt.width 1.0 for a fitted blazer, 1.1 for a loose one or one over another layer. Buttons, pockets and embroidery are not drafted.
- Collars: GarmentCode drafts three real collars besides the neckline, set in collar.component.style. A shirt, coach, bomber, varsity or camp collar is SimpleLapel with collar.component.lapel_standing true and collar.component.depth 2 to 3 (4 for a wide camp collar), over collar.f_collar CircleNeckHalf when the front closes at the throat, or VNeckHalf with collar.fc_depth 0.5 to 0.8 when the top button or zip stops at the collarbone. A Mandarin or band collar is the same with depth 2. A turtle, funnel or high neck is style Turtle. A hood is Hood2Panels (collar.component.hood_depth and hood_length 1.0 to 1.5). A crew, scoop or square neck has no style: choose the neckline in collar.f_collar. Never leave a jacket with a visible collar on a bare round neckline.
- Front closures: buttons, zips and plackets are not drafted, but where the front opens is. A jacket zipped or buttoned shut keeps the closed front (a collar over CircleNeckHalf or a shallow V). A cardigan, open abaya, duster or jacket worn open is VNeckHalf with collar.fc_depth at its maximum (the front opens to the hem) and collar.component.style SimpleLapel when it has a collar. List the details the picture shows that the pattern cannot draw in `details`.
- A ribbed or elasticated hem band, drawstring or patch pocket is not drafted either; name it in `details` and keep the length and width the picture shows.
- Trousers or a skirt that reach the shoe or cover it are floor length: set floor_param. Trousers that stop at the ankle bone are pants.length 0.8 with floor_param null. Wide-leg trousers are Pants with pants.width 1.3 to 1.5 and pants.flare 1.0 to 1.2, and they are floor length (floor_param pants.length) unless the photo shows the ankle; cargo or loose trousers pants.width 1.3. Hijabs, scarves, bags and headwraps are not part of the garment.
- A wrap or draped bodice has no GarmentCode part: use the nearest neckline (VNeckHalf with a deep fc_depth) and say so in the summary."""  # noqa: E501


LENGTH_MIN_CM, LENGTH_MAX_CM = 20, 300  # what the listing accepts


def length_note(length_cm: object) -> str:
    """The seller's garment length as a sentence for the reader, or "" when none was given or it is not a usable number.

    A photo that cuts off the hem leaves the reader guessing the length (8 to 11 cm off on 27 staging photos); the seller's number brought that back to
    about 2 cm. The conversion uses the guide body the settings are measured on (neck to waist 32 cm, waist to hip 24.3 cm, hip to floor 75.6 cm).
    """
    if isinstance(length_cm, bool) or not isinstance(length_cm, (int, float)) or not LENGTH_MIN_CM <= length_cm <= LENGTH_MAX_CM:
        return ""
    cm = f"{float(length_cm):g}"
    return (
        f"The seller measured the garment's length: {cm} cm, from its highest point (the shoulder of a top or dress, the waist of a skirt or trousers) to the hem. "
        "The picture may cut the hem off, so take the hem from this number, not from where the picture ends. "
        f"On the guide body a top's shirt.length is {cm} cm divided by 32 (a long top alone; a top sewn to a skirt stops at the waist), a skirt's or trousers' length is "
        f"({cm} minus 24.3 cm) divided by 75.6 when measured from the waist, and a dress's skirt length is ({cm} minus 56.3 cm) divided by 75.6; "
        "a hem at or below 72 cm under the hip reaches the floor, so set floor_param then.\n"
    )


def build_prompt(schema: dict[str, dict], wearer_hint: str | None, title: str | None = None, named: str | None = None, garment_length_cm: float | None = None) -> str:
    rows = "\n".join(f"{name}: {node['type']} {json.dumps(node['range'])} (default {json.dumps(node['default'])})" for name, node in schema.items())
    hint = f"The garment is cut for a {wearer_hint}." if wearer_hint else "Say whom the garment is cut for."
    caption = " ".join((title or "").split())[:300]
    sold = f"The post's caption, in any language, names what is sold: {caption!r}.\n" if caption else ""
    named = named or category_in(caption)
    if named:
        sold += f'The post says it is {"trousers or a skirt" if named == "bottom" else "a top, jacket or coat"}: `sells` is "{named}", whatever else the picture shows.\n'
    sold += length_note(garment_length_cm)
    return (
        "You read the garment worn or drawn in the attached picture(s) into GarmentCode design settings, so a pattern can be drafted and draped.\n"
        f"{hint}\n{sold}\n"
        "Settings you may use (name: type range (default)). `meta.upper` is the top, `meta.bottom` the skirt or trousers, `meta.wb` the waistband; "
        "set at least one of meta.upper and meta.bottom. Leave out what the default already says. A select takes one value of its range, a float or int a number inside it.\n"
        f"{rows}\n\n{GUIDE}\n\n"
        "Answer with one JSON object and nothing else:\n"
        '{"garment": true, "wearer": "female" or "male", "base_colour": "#rrggbb" (the main fabric colour of the item sold), "summary": "one plain sentence", '
        '"fabric": the cloth of the item sold, one of '
        + ", ".join(FABRICS)
        + " (read it from the caption in any language first, then the picture: a nylon coach jacket is nylon, a wax print is wax), "
        '"printed": true when the cloth carries a print, pattern or stripes, false when it is plain, '
        '"details": the list of what the picture shows that the pattern cannot draw, from ' + ", ".join(DETAILS) + " (an empty list when none), "
        '"sells": "top" (the item sold is one top, jacket or coat), "bottom" (one pair of trousers or one skirt) '
        'or "outfit" (a dress, a jumpsuit, a set sold together, or no caption), '
        '"settings": {"meta.upper": ..., ...} (one garment), or '
        '"pieces": [{"role": "top" or "bottom", "settings": {...}, "floor_param": ..., "hem_gap": ...}, ...] (separate garments), '
        '"floor_param": "<the length setting of the skirt, trousers or top you chose: flare-skirt.length for SkirtCircle, AsymmSkirtCircle and SkirtManyPanels, '
        "skirt.length for Skirt2, pencil-skirt.length for PencilSkirt, levels-skirt.length for SkirtLevels, pants.length for Pants, "
        'shirt.length for a dress cut as one top>" for a hem that reaches the floor (gowns, maxi and floor-length dresses, floor-length trousers), or null for any other hem, '
        '"hem_gap": cm above the floor (default 2), '
        '"hem_cut": true when the picture ends before the garment\'s hem (the hem is out of frame or hidden), else false}\n'
        'If the picture shows no garment, answer {"garment": false}.'
    )


def hem_param(settings: dict, schema: dict[str, dict]) -> str | None:
    """The setting that moves this design's hem: its skirt's or trousers' length, else the top's; None when the design has neither."""
    bottom = settings.get("meta.bottom")
    if bottom == "GodetSkirt":
        return GODET_BASE_LENGTH.get(settings.get("godet-skirt.base", schema.get("godet-skirt.base", {}).get("default")))
    if bottom:
        return BOTTOM_LENGTH.get(bottom)
    return UPPER_LENGTH if settings.get("meta.upper") not in (None, "FittedShirt") else None  # a fitted bodice ends at the waist, whatever shirt.length says


def _floor_param(answer: dict, settings: dict, schema: dict[str, dict]) -> str | None:
    """The model's hem setting when it moves the hem of the chosen garment, else the one that does.

    A length setting of a part the design does not use is accepted by GarmentCode and ignored, which left a floor-length gown at its default knee length.
    """
    named = answer.get("floor_param")
    if named is not None and (named not in schema or schema[named]["type"] != "float"):
        raise DesignError("The hem length setting was not usable.")
    if named is None:
        return None
    right = hem_param(settings, schema)
    return right if right in schema else named


def _json_object(text: str) -> dict:
    start, end = text.find("{"), text.rfind("}")
    if start < 0 or end <= start:
        raise DesignError(UNREADABLE)
    try:
        value = json.loads(text[start : end + 1])
    except ValueError:
        raise DesignError(UNREADABLE) from None
    if not isinstance(value, dict):
        raise DesignError(UNREADABLE)
    return value


ROLE_KEYS = {"top": ("meta.bottom",), "bottom": ("meta.upper",)}  # what a separate piece may not set
JOINED_SHIRT_MAX = 1.2  # a top sewn to a bottom ends at the waist or hip, where the bottom begins
FITTED_CUFF = 0.3  # the cuff half-width in arm widths; GarmentCode never draws it narrower than half the wrist, so a sleeve that reaches the wrist ends fitted to it
LONG_SLEEVE = 0.8
ALONE_WIDTH = 1.0  # shirt.width of a fitted top worn alone: the narrowest
WRIST_LENGTH = 1.08  # sleeve.length 1.0 stops mid-forearm (the opening takes part of the arm) and 1.15 runs past the wrist into a flap
LONG_SKIRT = 0.8  # share of the leg
MIN_LONG_FLARE = 16  # a long skirt with less hugs the legs and splits open at the sides when they spread


def clamp(settings: dict, schema: dict[str, dict]) -> dict:
    """Numbers the model put just outside a setting's range moved onto its edge: a reading that says 0.95 where the range ends at 0.9 means the longest."""
    out = dict(settings)
    for name, value in settings.items():
        node = schema.get(name)
        if node and node["type"] in ("float", "int") and isinstance(value, (int, float)) and not isinstance(value, bool):
            low, high = node["range"]
            out[name] = type(value)(min(max(value, low), high))
    return out


def _skirt_from_shirt(length: float) -> float:
    """The skirt length (share of the leg below the hip) that ends where a top of `length` waist lines would."""
    marks = SHIRT_TO_SKIRT
    i = next((i for i in range(len(marks) - 2) if length <= marks[i + 1][0]), len(marks) - 2)  # the mark segment it falls in, the end ones carried on past
    (s0, k0), (s1, k1) = marks[i], marks[i + 1]
    return k0 + (length - s0) * (k1 - k0) / (s1 - s0)


def _put_length(out: dict, name: str, value: float, schema: dict[str, dict]) -> None:
    node = schema.get(name)
    if node is not None:
        low, high = node["range"]
        value = min(max(value, low), high)
    out[name] = round(float(value), 3)


def keep_length(out: dict, schema: dict[str, dict], top_only: bool = False) -> None:
    """Moves the reading's length onto the setting that draws the hem, so a dress is never drafted at its skirt's default (0.2 of the leg, mid-thigh).

    GarmentCode takes a length setting of a part the design does not use and ignores it. A slip dress read as FittedShirt and Skirt2 with its mid-calf length on
    pencil-skirt.length was drafted as a mini; read with no skirt at all it became a top ending at the waist. So: a skirt length with no skirt adds the skirt it
    names (unless the top is long itself, or is one piece of separates), a length on another skirt moves to the skirt in use, and a top sewn to a skirt that
    was read as long as the dress hands its length to the skirt before it is cut back to the waist."""
    upper, bottom = out.get("meta.upper"), out.get("meta.bottom")
    skirt_lengths = [name for name in SKIRT_LENGTH if isinstance(out.get(name), (int, float)) and not isinstance(out.get(name), bool)]
    if upper and not bottom and skirt_lengths and not top_only and out.get(UPPER_LENGTH, 0) <= JOINED_SHIRT_MAX:
        skirt = SKIRT_LENGTH[skirt_lengths[0]]
        if skirt in schema.get("meta.bottom", {}).get("range", ()):
            bottom = out["meta.bottom"] = skirt
    if not bottom:
        return
    target = hem_param(out, schema)
    if target not in SKIRT_LENGTH or target in out:
        return
    stray = next((name for name in skirt_lengths if name != target), None)
    if stray is not None:
        _put_length(out, target, out.pop(stray), schema)
    elif upper and out.get(UPPER_LENGTH, 0) > JOINED_SHIRT_MAX:
        length = _skirt_from_shirt(out[UPPER_LENGTH])
        if length > schema.get(target, {}).get("default", -1.0):  # a top read to the hip says nothing of the skirt: it is never drafted shorter than its default
            _put_length(out, target, length, schema)


def sanitise(settings: dict, schema: dict[str, dict], top_only: bool = False) -> dict:
    """The reading's settings with the slips the pattern cannot take: a length on a part the design does not draw, a fitted bodice worn alone, a top sewn to a
    bottom cut as long as a dress, and a long sleeve left at the default bell cuff. `top_only`: the top of separates, which never gains a skirt."""
    out = dict(settings)
    keep_length(out, schema, top_only)
    if out.get("meta.upper") == "FittedShirt" and not out.get("meta.bottom"):
        out["meta.upper"] = "Shirt"  # GarmentCode's fitted bodice always ends at the waist: worn alone it is a crop top, whatever its length says
        out.setdefault("shirt.width", ALONE_WIDTH)
    if out.get("meta.upper") and out.get("meta.bottom") and out.get("shirt.length", 0) > JOINED_SHIRT_MAX:
        out["shirt.length"] = JOINED_SHIRT_MAX
    if out.get("meta.upper") and out.get("sleeve.sleeveless") is False and out.get("sleeve.length", 0) >= LONG_SLEEVE:
        fitted = out.setdefault("sleeve.end_width", FITTED_CUFF) <= 0.6
        if out["sleeve.length"] >= 0.95 and fitted:
            out["sleeve.length"] = WRIST_LENGTH
            out.setdefault("sleeve.cuff.type", "CuffBand")  # a band closes the sleeve end: the bare end opens into a flap at the wrist
    if out.get("meta.bottom") == "Skirt2":
        if out.get("skirt.length", 0) >= LONG_SKIRT and out.get("skirt.flare", 0) < MIN_LONG_FLARE:
            out["skirt.flare"] = MIN_LONG_FLARE
    return out


def _gap(value: object) -> float:
    if isinstance(value, bool) or not isinstance(value, (int, float)) or not 0 <= value <= 40:
        return DEFAULT_HEM_GAP
    return max(float(value), MIN_HEM_GAP)


def _piece(role: str, raw: object, schema: dict[str, dict]) -> dict:
    if role not in ROLE_KEYS or not isinstance(raw, dict) or not isinstance(raw.get("settings"), dict):
        raise DesignError("The garment reading was not usable: a piece needs a role of top or bottom and its settings.")
    from tryon.post3d import check_design

    settings = clamp({k: v for k, v in raw["settings"].items() if k not in ROLE_KEYS[role]}, schema)
    wanted = "meta.upper" if role == "top" else "meta.bottom"
    if not settings.get(wanted):
        raise DesignError(f"The garment reading was not usable: the {role} piece sets no {wanted}.")
    problems = check_design(settings, schema)
    if problems:
        raise DesignError("The garment reading was not usable: " + "; ".join(problems[:3]))
    settings = sanitise(settings, schema, top_only=role == "top")
    floor_param = _floor_param({"floor_param": raw.get("floor_param")}, settings, schema)
    return {"role": role, "settings": settings, "floor_param": floor_param, "hem_gap": _gap(raw.get("hem_gap", DEFAULT_HEM_GAP))}


ROLE_OF_SALE = {"top": "top", "bottom": "bottom"}  # the model's `sells` -> the piece kept
BOTTOM_PREFIXES = ("skirt.", "pencil-skirt.", "flare-skirt.", "levels-skirt.", "godet-skirt.", "pants.", "meta.bottom", "meta.wb")
TOP_PREFIXES = ("shirt.", "sleeve.", "collar.", "meta.upper")


def _one_item(answer: dict, role: str, schema: dict[str, dict]) -> dict:
    """The answer cut to the one item the post sells: that piece's settings (or the one garment's, without the other part), its own hem."""
    pieces = answer.get("pieces")
    piece = next((p for p in pieces if isinstance(p, dict) and p.get("role") == role), None) if isinstance(pieces, list) else None
    source = piece if piece is not None else answer
    settings, floor_param = source.get("settings"), source.get("floor_param")
    if not isinstance(settings, dict):
        raise DesignError("The garment reading was not usable: it names no settings for what the post sells.")
    drop = BOTTOM_PREFIXES if role == "top" else TOP_PREFIXES
    kept = {k: v for k, v in settings.items() if not k.startswith(drop)}
    if not kept.get("meta.upper" if role == "top" else "meta.bottom"):
        raise DesignError(f"The garment reading was not usable: the {role} the post sells has no settings.")
    return {
        **answer,
        "settings": kept,
        "floor_param": floor_param if role == "bottom" or floor_param == UPPER_LENGTH else None,
        "hem_gap": source.get("hem_gap", answer.get("hem_gap", DEFAULT_HEM_GAP)),
    }


def parse_reading(text: str, schema: dict[str, dict], wearer_hint: str | None = None, named: str | None = None) -> dict:
    """The model's answer to {design, wearer, base_colour, summary} as `post3d.run_job` takes it; raises DesignError with plain words.

    A design is `{settings, floor_param, hem_gap}` (one garment) or `{pieces: [...]}`: separate garments, the inner one (the bottom) first, each its own
    pattern, draped together in that order."""
    from tryon.post3d import check_design

    answer = _json_object(text)
    pieces = answer.get("pieces")
    settings = answer.get("settings")
    if answer.get("garment") is False or not (isinstance(settings, dict) and settings) and not (isinstance(pieces, list) and pieces):
        raise DesignError(NO_GARMENT)
    sells = named or answer.get("sells")  # the post's own words (category_in) outrank the picture's reading; an answer with no such piece fails, it does not flip
    if sells in ROLE_OF_SALE:  # the post sells one item, however much else the model wears: the design is that item alone
        answer, pieces = _one_item(answer, ROLE_OF_SALE[sells], schema), None
        settings = answer["settings"]
    if isinstance(pieces, list) and pieces:
        by_role = {}
        for raw in pieces:
            role = raw.get("role") if isinstance(raw, dict) else None
            if role in by_role:
                raise DesignError("The garment reading was not usable: two pieces for one role.")
            by_role[role] = _piece(role, raw, schema)
        if set(by_role) != {"top", "bottom"}:
            raise DesignError("The garment reading was not usable: separate garments need a top and a bottom.")
        design: dict = {"pieces": [by_role["bottom"], by_role["top"]]}
    else:
        settings = clamp(settings, schema)
        problems = check_design(settings, schema)
        if problems:
            raise DesignError("The garment reading was not usable: " + "; ".join(problems[:3]))
        settings = sanitise(settings, schema)
        design = {"settings": settings, "floor_param": _floor_param(answer, settings, schema), "hem_gap": _gap(answer.get("hem_gap", DEFAULT_HEM_GAP))}
    wearer = wearer_hint or answer.get("wearer")
    if wearer not in WEARERS:
        raise DesignError("Could not tell whom the garment is cut for.")
    colour = str(answer.get("base_colour", ""))
    if not COLOUR.match(colour):
        raise DesignError("Could not read the garment's colour.")
    printed = answer.get("printed")
    return {
        "design": design,
        "wearer": wearer,
        "base_colour": colour.lower(),
        "summary": " ".join(str(answer.get("summary", "")).split())[:200],
        "fabric": fabric_word(answer.get("fabric")),
        "printed": printed if isinstance(printed, bool) else None,
        "details": [d for d in answer.get("details", []) if d in DETAILS] if isinstance(answer.get("details"), list) else [],
        "sells": sells if sells in ("top", "bottom") else "outfit",
        "hem_cut": answer.get("hem_cut") is True,
    }


def people_prompt(summary: str, title: str | None = None) -> str:
    """The second, small question asked of every picture: how many people, where the one wearing the garment read is, and whether the picture cuts the garment
    off at its hem. The reading's own prompt is left as it was, so the seeded reading of a picture of one person does not move; this question is the reader's
    own check of the frame, and its answer can only raise `hem_cut`.

    The summary and the caption are here to pick the wearer (this is a reading, not a drawing). Nothing from them goes on to the image model."""
    caption = " ".join((title or "").split())[:300]
    sold = f"The post's caption: {caption!r}. " if caption else ""
    return (
        f"{sold}The garment read off this picture: {summary.rstrip('.') or 'the item the caption sells'}.\n"
        "How many people are in the foreground (everyone whose clothes could be read, even a person partly in frame; not small figures far behind)? "
        "The description only names the item sold; it does not choose a person. List every person in the foreground who wears the item sold or a piece of it, "
        "most fully in view first, and leave out anyone who only stands by, in other clothes. For each: whether the person is a woman or a man (sex: female or male), "
        "the box that whole person fills, and where that person stands, in a few plain words that name no clothing, cloth or colour of the garment (for example "
        "'the second woman from the left' or 'the man at the back, facing away').\n"
        "Is the garment's lower hem in the picture? Look at the picture's edges: when the bottom edge (or a side edge) cuts through the garment, so that the hem of the "
        "dress, skirt, trousers, top or jacket runs off the frame, or the hem is hidden behind something, hem_cut is true. It is false only when the whole lower "
        "edge of the garment is in view above the picture's bottom edge. A long gown or skirt photographed from the waist or the knees up is cut; so is a garment "
        "whose hem touches the very bottom of the picture.\n"
        'Answer with one JSON object and nothing else: {"people": n, "wearers": [{"sex": "female" or "male", "box": [ymin, xmin, ymax, xmax] on a 0-1000 scale, '
        'that whole person, head to lowest point, "where": "..."}], "hem_cut": true or false}'
    )


def parse_people(text: str) -> tuple[int, list[int] | None]:
    """(people, the first wearer's box) from the answer to `people_prompt`; (1, None) for an answer that cannot be read."""
    try:
        answer = _json_object(text)
    except DesignError:
        return 1, None
    wearers = _wearers(answer)
    return _people(answer.get("people")), wearers[0].box if wearers else None


class Wearer(NamedTuple):
    sex: str | None  # female or male, when the answer said
    box: list[int]  # [ymin, xmin, ymax, xmax] on the 0-1000 scale
    where: str


def parse_wearers(text: str) -> list[Wearer]:
    """Everyone the people question found wearing the item sold, most fully in view first, at most MAX_WEARERS; [] for an answer that cannot be read."""
    try:
        return _wearers(_json_object(text))
    except DesignError:
        return []


def _wearers(answer: dict) -> list[Wearer]:
    listed = answer.get("wearers")
    if not isinstance(listed, list):  # an answer in the one-wearer shape
        listed = [{"box": answer.get("wearer_box"), "where": answer.get("wearer_where")}]
    out = []
    for item in listed[:MAX_WEARERS]:
        if not isinstance(item, dict) or (box := _box(item.get("box"))) is None:
            continue
        sex, where = item.get("sex"), item.get("where")
        out.append(Wearer(sex if sex in WEARERS else None, box, " ".join(where.split())[:120] if isinstance(where, str) else ""))
    return out


def parse_frame(text: str) -> tuple[str, bool]:
    """(where the first wearer stands, whether the picture cuts the hem off) from the answer to `people_prompt`; ("", False) for an answer that cannot be read."""
    try:
        answer = _json_object(text)
    except DesignError:
        return "", False
    wearers = _wearers(answer)
    return (wearers[0].where if wearers else ""), answer.get("hem_cut") is True


def views_prompt(count: int) -> str:
    """The question that finds a seller's back-view photo: which side of the garment each picture shows. A garment seen from the front in any picture is fine."""
    return (
        f"{count} picture{'s' if count != 1 else ''} of one garment {'are' if count != 1 else 'is'} attached, in order. For each picture say which side of the garment it shows: "
        "'front' when the garment's front (its neckline, bodice, buttons or closure) is in view, even from a three-quarter angle or with the person turned a little; "
        "'back' only when the person or the garment is turned away so that only its back is in view and the front cannot be seen at all; 'side' for a side-on view. "
        "A garment with an open or draped back photographed from the front is 'front'. When unsure, say 'front'.\n"
        'Answer with one JSON object and nothing else: {"views": ["front" or "back" or "side", ... one for each picture, in order]}'
    )


def parse_views(text: str, count: int) -> list[str]:
    """One of front, back or side for each of `count` pictures; every picture is 'front' when the answer cannot be read (a failed question never blocks a garment)."""
    try:
        views = _json_object(text).get("views")
    except DesignError:
        views = None
    if not isinstance(views, list) or len(views) != count:
        return ["front"] * count
    return [v if v in ("front", "back", "side") else "front" for v in views]


def _people(value: object) -> int:
    """The number of people in the picture; 1 when the answer gave none or nonsense."""
    return value if isinstance(value, int) and not isinstance(value, bool) and 1 <= value <= 50 else 1


def _box(value: object) -> list[int] | None:
    """[ymin, xmin, ymax, xmax] on the 0-1000 scale with some area, else None."""
    if not isinstance(value, list) or len(value) != 4 or not all(isinstance(v, (int, float)) and not isinstance(v, bool) for v in value):
        return None
    y0, x0, y1, x1 = (int(round(min(max(float(v), 0.0), 1000.0))) for v in value)
    return [y0, x0, y1, x1] if y1 - y0 >= 50 and x1 - x0 >= 20 else None


def _media_type(path: Path, data: bytes) -> str:
    if data[:3] == b"\xff\xd8\xff":
        return "image/jpeg"
    if data[:8] == b"\x89PNG\r\n\x1a\n":
        return "image/png"
    if data[:4] == b"RIFF" and data[8:12] == b"WEBP":
        return "image/webp"
    return MEDIA_TYPES.get(path.suffix.lower(), "image/jpeg")


Isolate = Callable[[bytes, list[int], str], bytes]  # (the photo, the wearer's box, where the wearer stands) -> a JPEG of that wearer alone
TWO_PICTURES = (
    "Two pictures are attached. The first is a crop of the seller's own photo around the wearer (parts of other people may show at its edges): it is the authority "
    "for the garment's shape. The second is the same wearer redrawn alone on white by an image model, for the cloth and the whole garment in view; it can differ "
    "in small details. Where the two differ in the neckline, straps, sleeves, closure, hem or length, follow the first picture. hem_cut is true when the first "
    "picture ends before the hem.\n"
)
CROP_MARGIN = 0.06  # of the picture's side, round the wearer's box
SEVERAL = "The picture shows several people and the garment's wearer could not be told apart."


def crop_wearer(photo: bytes, box: list[int], others: list[list[int]] | None = None) -> bytes:
    """The seller's own pixels around the wearer's box (a JPEG), with a margin; the photo itself when it cannot be cut.

    The margin never reaches into another wearer's box: where one stands beside her, the cut falls halfway between the two boxes, so a partner's arm or
    cloth is not left in her picture."""
    import io

    from PIL import Image

    try:
        with Image.open(io.BytesIO(photo)) as im:
            im = im.convert("RGB")
            w, h = im.size
            y0, x0, y1, x1 = box
            cx0, cx1 = x0 - CROP_MARGIN * 1000, x1 + CROP_MARGIN * 1000
            for oy0, ox0, oy1, ox1 in others or []:
                if min(y1, oy1) - max(y0, oy0) <= 0:
                    continue  # not beside her at all
                if (ox0 + ox1) < (x0 + x1):  # to her left
                    cx0 = max(cx0, (ox1 + x0) / 2) if ox1 > cx0 else cx0
                else:
                    cx1 = min(cx1, (x1 + ox0) / 2) if ox0 < cx1 else cx1
            my = h * CROP_MARGIN
            part = im.crop((max(0, int(w * cx0 / 1000)), max(0, int(h * y0 / 1000 - my)), min(w, int(w * cx1 / 1000)), min(h, int(h * y1 / 1000 + my))))
            out = io.BytesIO()
            part.save(out, "JPEG", quality=92)
            return out.getvalue()
    except Exception:  # noqa: BLE001  a photo that cannot be cut is sent whole
        return photo


class DesignReader:
    """The `read_design` adapter of `post3d.Adapters`.

    After the reading, a second small question (`people_prompt`) counts the people in the first picture and boxes the one wearing the garment read. In a
    picture of several (a bridal party, a couple in a matching set) that wearer is cut out (`isolate`, worker/isolate.py), and the cut-out is read again
    and gives the material, so the reading, the colour and the try-on picture are one person's garment. The cut-out rides in the reading as
    `garment_picture` (base64 JPEG) and the garment handler stores it beside the glb as `<job>.garment.jpg`. A picture of one person keeps its reading."""

    def __init__(self, vision: Vision, schema: dict[str, dict], max_images: int = 4, isolate: Isolate | None = None):
        self._vision = vision
        self._schema = schema
        self._max_images = max_images
        self._isolate = isolate

    def __call__(
        self, images: list[Path], wearer_hint: str | None, title: str | None = None, context: str | None = None, category: str | None = None, garment_length_cm: float | None = None
    ) -> dict:
        pictures = []
        for path in images[: self._max_images]:
            data = path.read_bytes()
            pictures.append((_media_type(path, data), data))
        named = category_in(f"{title or ''} {context or ''}") or (category if category in ROLE_OF_SALE else None)  # the post's words, else what it was last read as
        prompt = build_prompt(self._schema, wearer_hint, title, named, garment_length_cm)
        reading = self._read(prompt, pictures, wearer_hint, named)
        views = self._views(pictures)
        if "back" in views and all(v == "back" for v in views):  # a back is never drawn as a front: the seller is asked for a front photo
            raise DesignError(BACK_VIEW)
        lead = next((i for i, v in enumerate(views) if v != "back"), 0)  # the first picture that shows the front: the one the people question and the try-on use
        role = {"top": "top", "bottom": "bottom"}.get(reading.get("sells"), "outfit")
        if pictures:
            try:
                answer = self._vision(people_prompt(reading.get("summary", ""), title), pictures[lead : lead + 1])
                people = parse_people(answer)[0]
                wearers = parse_wearers(answer)
                cut = parse_frame(answer)[1]
            except Exception as exc:  # noqa: BLE001  no answer to the count: the picture is read as one person's, as before this question existed
                log.warning("people count failed", extra={"error": type(exc).__name__})
                people, wearers, cut = 1, [], False
            if cut:  # the frame check is a second opinion that only ever raises the flag: a cropped hem missed on the first pass still asks the seller for the length
                reading = {**reading, "hem_cut": True}
            if people > 1 and self._isolate is not None:
                return self._one_wearer(reading, people, wearers, prompt, pictures[lead][1], wearer_hint, named)
            if lead:  # the seller's first picture is a back: the try-on is given the picture that shows the front
                reading = {**reading, "garment_picture": base64.b64encode(pictures[lead][1]).decode()}
        material = material_from_files(images, reading.get("fabric"), reading.get("printed"), role, reading["base_colour"])
        return {**reading, "material": material} if material else reading

    def _views(self, pictures: list[tuple[str, bytes]]) -> list[str]:
        """Which side of the garment each picture shows; every picture is a front when the question fails."""
        if not pictures:
            return []
        try:
            return parse_views(self._vision(views_prompt(len(pictures)), pictures), len(pictures))
        except Exception as exc:  # noqa: BLE001  a failed question never blocks a garment
            log.warning("view question failed", extra={"error": type(exc).__name__})
            return ["front"] * len(pictures)

    def _read(self, prompt: str, pictures: list[tuple[str, bytes]], wearer_hint: str | None, named: str | None) -> dict:
        if isinstance(self._vision, GeminiThenClaude):
            return parse_reading(self._vision(prompt, pictures, accept=self._usable(wearer_hint, named)), self._schema, wearer_hint, named)
        return parse_reading(self._vision(prompt, pictures), self._schema, wearer_hint, named)

    def _one_wearer(self, first: dict, people: int, wearers: list[Wearer], prompt: str, photo: bytes, wearer_hint: str | None, named: str | None) -> dict:
        """The garment of a picture of several people. Each sex in view gets its own wearer cut out (one image-model call each, so at most two): the one
        the post's wearer tag names, else the first listed, drives the reading and the 3D garment; the other is stored for the shopper whose body it fits
        (`wearer_pictures`; the seller's own crop of that person when the image model gives none). Raises DesignError when the reading's own wearer cannot be
        cut out, never answering the group photo's reading (that is the mixed garment)."""
        import io

        from PIL import Image

        from tryon.fabric import derive_material

        from .isolate import IsolateError

        if not wearers:
            raise DesignError(SEVERAL)
        chosen: dict[str | None, Wearer] = {}
        for w in wearers:
            chosen.setdefault(w.sex, w)  # the first listed of each sex; a sexless answer is one wearer
        main = (chosen.get(wearer_hint) if wearer_hint else None) or wearers[0]
        try:
            alone = self._isolate(photo, main.box, main.where)  # type: ignore[misc]
        except IsolateError as exc:
            raise DesignError(str(exc)) from None
        others = {}
        for sex, w in chosen.items():
            if sex is None or w is main:
                continue
            try:
                others[sex] = self._isolate(photo, w.box, w.where)  # type: ignore[misc]
            except (
                IsolateError
            ) as exc:  # the image model can refuse a person (a bra on a bride): the shopper of that sex is given the seller's own pixels of her, never the other wearer's cloth
                log.warning("other wearer not cut out; the seller's crop is used", extra={"sex": sex, "error": str(exc)[:80]})
                others[sex] = crop_wearer(photo, w.box, [o.box for o in wearers if o is not w])
        # The cut-out is redrawn by an image model and can bend a shape (a round neckline came back square) or finish a hem the photo cuts off. So the reading
        # takes the seller's own pixels around the wearer first, as the authority for shapes, and the cut-out second, for the cloth.
        both = prompt.replace("Answer with one JSON object and nothing else:", TWO_PICTURES + "Answer with one JSON object and nothing else:", 1)
        reading = self._read(both, [("image/jpeg", crop_wearer(photo, main.box, [o.box for o in wearers if o is not main])), ("image/jpeg", alone)], wearer_hint, named)
        reading = {**reading, "hem_cut": reading["hem_cut"] or first.get("hem_cut") is True}
        role = {"top": "top", "bottom": "bottom"}.get(reading.get("sells"), "outfit")
        try:
            with Image.open(io.BytesIO(alone)) as img:
                material = derive_material(img, reading.get("fabric"), reading.get("printed"), role, reading["base_colour"])
        except Exception:  # noqa: BLE001  a material that cannot be read leaves the reading's colour, as for a photo
            material = None
        out = {**reading, "people": people, "wearer_box": main.box, "garment_picture": base64.b64encode(alone).decode()}
        if others:
            out["wearer_pictures"] = {sex: base64.b64encode(picture).decode() for sex, picture in others.items()}
        return {**out, "material": material} if material else out

    def _usable(self, wearer_hint: str | None, named: str | None = None):
        """What decides Gemini's text is good enough to keep: it reads into a design (or says there is no garment); anything else goes to Claude."""

        def accept(text: str) -> None:
            try:
                parse_reading(text, self._schema, wearer_hint, named)
            except DesignError as exc:
                if str(exc) != NO_GARMENT:
                    raise RejectedAnswer(str(exc)) from None

        return accept


def anthropic_vision(cfg: VisionConfig, retries: int = 2) -> Callable[..., str]:
    """Claude: through Vertex AI (the runtime account's own credentials) when a Vertex project and region are set, else with ANTHROPIC_API_KEY."""
    import anthropic

    if cfg.vertex_project and cfg.vertex_region:
        client = anthropic.AnthropicVertex(project_id=cfg.vertex_project, region=cfg.vertex_region, timeout=cfg.timeout, max_retries=retries)
    else:
        client = anthropic.Anthropic(timeout=cfg.timeout, max_retries=retries)

    def call(prompt: str, pictures: list[tuple[str, bytes]], timeout: float | None = None) -> str:
        content: list[dict] = [{"type": "image", "source": {"type": "base64", "media_type": mt, "data": base64.b64encode(data).decode()}} for mt, data in pictures]
        content.append({"type": "text", "text": prompt})
        extra = {"timeout": timeout} if timeout is not None else {}
        reply = client.messages.create(model=cfg.model, max_tokens=cfg.max_tokens, messages=[{"role": "user", "content": content}], **extra)
        return "".join(block.text for block in reply.content if block.type == "text")

    return call


def design_vision(cfg: VisionConfig, env: dict[str, str] | None = None) -> Vision:
    """The model call for reading a design: Gemini on Vertex AI first, Claude as the fallback (worker/llm.py).

    Claude is the fallback only when ANTHROPIC_API_KEY or a Vertex project and region are set; with neither, Gemini answers alone, and with no
    Gemini model set (VISION_GEMINI_MODEL empty) Claude answers alone, as before."""
    import os

    env = os.environ if env is None else env
    has_claude = bool(env.get("ANTHROPIC_API_KEY", "").strip()) or bool(cfg.vertex_project and cfg.vertex_region)
    claude = anthropic_vision(cfg, retries=0 if cfg.gemini_model else 2) if has_claude else None
    gemini = (
        GeminiVertex(model=cfg.gemini_model, location=cfg.gemini_location, project=cfg.gemini_project, max_tokens=cfg.max_tokens, thinking_level=cfg.gemini_thinking)
        if cfg.gemini_model
        else None
    )
    if gemini is None and claude is None:
        raise ValueError("No model is set: give VISION_GEMINI_MODEL, or ANTHROPIC_API_KEY or ANTHROPIC_VERTEX_PROJECT_ID with CLOUD_ML_REGION.")
    return GeminiThenClaude(gemini, claude, wait=cfg.timeout)


def design_isolate(cfg: VisionConfig) -> Isolate | None:
    """The image model that cuts one wearer out of a picture of several (worker/isolate.py), on Vertex AI where Gemini reads; None when it is switched off
    (VISION_ISOLATE_MODEL empty), and then a group photo is read as it is."""
    if not cfg.isolate_model:
        return None
    from .isolate import GeminiIsolate

    return GeminiIsolate(model=cfg.isolate_model, location=cfg.gemini_location, project=cfg.gemini_project, timeout=cfg.timeout)
