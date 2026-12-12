"""Reads a garment's design off its pictures: a vision model, injected as a callable, answers GarmentCode settings; they are checked against GarmentCode's own parameter list.

`Vision` takes the prompt and the pictures as (media type, bytes) and answers the model's text.
`design_vision` is the real one (Gemini on Vertex AI, Claude as the fallback, worker/llm.py); tests pass a fake.
"""

from __future__ import annotations

import base64
import json
import re
from collections.abc import Callable
from pathlib import Path

from .config import VisionConfig
from .llm import GeminiThenClaude, GeminiVertex, RejectedAnswer

Vision = Callable[[str, list[tuple[str, bytes]]], str]

COLOUR = re.compile(r"^#[0-9a-fA-F]{6}$")
WEARERS = ("female", "male")
DEFAULT_HEM_GAP = 8.0
MEDIA_TYPES = {".jpg": "image/jpeg", ".jpeg": "image/jpeg", ".png": "image/png", ".webp": "image/webp", ".gif": "image/gif"}
NO_GARMENT = "No garment found in the picture."
UNREADABLE = "The picture could not be read as a garment."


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


def build_prompt(schema: dict[str, dict], wearer_hint: str | None) -> str:
    rows = "\n".join(f"{name}: {node['type']} {json.dumps(node['range'])} (default {json.dumps(node['default'])})" for name, node in schema.items())
    hint = f"The garment is cut for a {wearer_hint}." if wearer_hint else "Say whom the garment is cut for."
    return (
        "You read the garment worn or drawn in the attached picture(s) into GarmentCode design settings, so a pattern can be drafted and draped.\n"
        f"{hint}\n\n"
        "Settings you may use (name: type range (default)). `meta.upper` is the top, `meta.bottom` the skirt or trousers, `meta.wb` the waistband; "
        "set at least one of meta.upper and meta.bottom. Leave out what the default already says. A select takes one value of its range, a float or int a number inside it.\n"
        f"{rows}\n\n"
        "Answer with one JSON object and nothing else:\n"
        '{"garment": true, "wearer": "female" or "male", "base_colour": "#rrggbb" (the main fabric colour), "summary": "one plain sentence", '
        '"settings": {"meta.upper": ..., ...}, '
        '"floor_param": "<the length setting of the skirt, trousers or top you chose: flare-skirt.length for SkirtCircle, AsymmSkirtCircle and SkirtManyPanels, '
        "skirt.length for Skirt2, pencil-skirt.length for PencilSkirt, levels-skirt.length for SkirtLevels, pants.length for Pants, "
        'shirt.length for a dress cut as one top>" for a hem that reaches the floor (gowns, maxi and floor-length dresses), or null for any other hem, '
        '"hem_gap": cm above the floor (default 8)}\n'
        'If the picture shows no garment, answer {"garment": false}.'
    )


def hem_param(settings: dict, schema: dict[str, dict]) -> str | None:
    """The setting that moves this design's hem: its skirt's or trousers' length, else the top's; None when the design has neither."""
    bottom = settings.get("meta.bottom")
    if bottom == "GodetSkirt":
        return GODET_BASE_LENGTH.get(settings.get("godet-skirt.base", schema.get("godet-skirt.base", {}).get("default")))
    if bottom:
        return BOTTOM_LENGTH.get(bottom)
    return UPPER_LENGTH if settings.get("meta.upper") else None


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


def parse_reading(text: str, schema: dict[str, dict], wearer_hint: str | None = None) -> dict:
    """The model's answer to {design, wearer, base_colour, summary} as `post3d.run_job` takes it; raises DesignError with plain words."""
    from tryon.post3d import check_design

    answer = _json_object(text)
    settings = answer.get("settings")
    if answer.get("garment") is False or not isinstance(settings, dict) or not settings:
        raise DesignError(NO_GARMENT)
    problems = check_design(settings, schema)
    if problems:
        raise DesignError("The garment reading was not usable: " + "; ".join(problems[:3]))
    wearer = wearer_hint or answer.get("wearer")
    if wearer not in WEARERS:
        raise DesignError("Could not tell whom the garment is cut for.")
    colour = str(answer.get("base_colour", ""))
    if not COLOUR.match(colour):
        raise DesignError("Could not read the garment's colour.")
    floor_param = _floor_param(answer, settings, schema)
    gap = answer.get("hem_gap", DEFAULT_HEM_GAP)
    if isinstance(gap, bool) or not isinstance(gap, (int, float)) or not 0 <= gap <= 40:
        gap = DEFAULT_HEM_GAP
    return {
        "design": {"settings": settings, "floor_param": floor_param, "hem_gap": float(gap)},
        "wearer": wearer,
        "base_colour": colour.lower(),
        "summary": " ".join(str(answer.get("summary", "")).split())[:200],
    }


def _media_type(path: Path, data: bytes) -> str:
    if data[:3] == b"\xff\xd8\xff":
        return "image/jpeg"
    if data[:8] == b"\x89PNG\r\n\x1a\n":
        return "image/png"
    if data[:4] == b"RIFF" and data[8:12] == b"WEBP":
        return "image/webp"
    return MEDIA_TYPES.get(path.suffix.lower(), "image/jpeg")


class DesignReader:
    """The `read_design` adapter of `post3d.Adapters`."""

    def __init__(self, vision: Vision, schema: dict[str, dict], max_images: int = 4):
        self._vision = vision
        self._schema = schema
        self._max_images = max_images

    def __call__(self, images: list[Path], wearer_hint: str | None) -> dict:
        pictures = []
        for path in images[: self._max_images]:
            data = path.read_bytes()
            pictures.append((_media_type(path, data), data))
        prompt = build_prompt(self._schema, wearer_hint)
        if isinstance(self._vision, GeminiThenClaude):
            return parse_reading(self._vision(prompt, pictures, accept=self._usable(wearer_hint)), self._schema, wearer_hint)
        return parse_reading(self._vision(prompt, pictures), self._schema, wearer_hint)

    def _usable(self, wearer_hint: str | None):
        """What decides Gemini's text is good enough to keep: it reads into a design (or says there is no garment); anything else goes to Claude."""

        def accept(text: str) -> None:
            try:
                parse_reading(text, self._schema, wearer_hint)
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
