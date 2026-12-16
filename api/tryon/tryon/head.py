"""The fitted Try On body is the Measure body: composed by body3d (api/segmentation), not drawn here.

body3d's `build_glb` writes the Measure body: the sculpted, photo-textured head of the baseline character (F1 for a woman, M1 for a man), the skin maps, the
eyes, brows and lashes, and the shopper's hair, hijab or head wrap. Here the Anny body of the fit is put into the geometry it reads and `build_glb` writes it,
with the garment added as one more node (`post3d.garment_nodes`); the body is composed there only, so the person looks the same in Measure and Try On.
"""

from __future__ import annotations

import os
import re
import sys
from collections.abc import Callable
from dataclasses import replace
from pathlib import Path

import numpy as np

NAME = re.compile(r"^[a-z_]{1,24}$")
TEXTURE_SIZE = 1024  # the skin maps' side in pixels: the Measure body's (api/segmentation anny_fit.mesh.TEXTURE_SIZE), so the two files weigh the same


def _body3d():
    """The `body3d` package: beside this one in the image (`/app/body3d`), else api/segmentation or $TRYON_BODY3D."""
    try:
        import body3d  # noqa: F401
    except ImportError:
        sys.path.insert(0, os.environ.get("TRYON_BODY3D") or str(Path(__file__).resolve().parents[2] / "segmentation"))


def read_look(raw: object) -> tuple[str, str] | None:
    """(hair style id, hair or wrap colour) of a request's look, or None when it names none; a malformed one is an error."""
    if not raw:
        return None
    if not isinstance(raw, dict) or not all(isinstance(raw.get(k), str) and NAME.match(raw[k]) for k in ("hair", "hair_colour")):
        raise ValueError("look needs a hair style and a hair colour")
    return raw["hair"], raw["hair_colour"]


def read_skin(raw: object) -> str | None:
    """The look's skin tone, one of the Measure body's palette (body3d.params.SKIN_TONES); None when the look names none, an unknown tone is an error."""
    if not isinstance(raw, dict) or raw.get("skin_tone") is None:
        return None
    _body3d()
    from body3d.params import SKIN_TONES

    tone = raw["skin_tone"]
    if not isinstance(tone, str) or tone not in SKIN_TONES:
        raise ValueError("look names an unknown skin tone")
    return tone


def params_for(phenotype: dict[str, float], wearer: str, look: tuple[str, str] | None, skin_tone: str | None):
    """The body3d BodyParams of the fit: the phenotype the fit solved, on the wearer's baseline character (as the Measure body is), in the shopper's look.

    A look names its hair (a style id, or a hijab or head wrap in a fabric colour) and so does the Measure body; without one the character keeps its own
    hair and skin tone. Everything the fit does not solve (cup size, ethnic weights) stays at the default of the body the cloth was draped on."""
    _body3d()
    from body3d.params import PRESETS

    character = PRESETS["m1" if wearer == "male" else "f1"]
    params = replace(
        character,
        name="try-on",
        **{k: float(phenotype[k]) for k in ("gender", "age", "muscle", "weight", "height", "proportions")},
        cupsize=0.5,
        african=1 / 3,
        asian=1 / 3,
        caucasian=1 / 3,
        hair=look[0] if look else None,
        hair_colour=look[1] if look else character.hair_colour,
        skin_tone=skin_tone or character.skin_tone,
    )
    params.validate()
    return params


def write_body_glb(path: Path, params, body_v: np.ndarray, extra: Callable[[object], list[int]], base=None) -> dict:
    """The Measure body of `params` written to `path` with `extra`'s nodes (the garment) in the same scene.

    `base` (a `modesty.BasePieces`) is the Measure body's grey tee and shorts that the garment leaves bare, worn close to the skin under the garment; None wears none.

    `body_v` (cm, GarmentCode frame, floor at 0) is the body the cloth was draped on. It is Anny's mesh in the pose the drape used, about 2 cm off the rest pose
    body3d builds, so body3d's body is conformed to it and held there from the neck's base down (`hold_body`): the garment then sits on the skin it was
    fitted to, and the head, eyes and hair follow."""
    _body3d()
    from body3d.body import build_geometry, conform_to
    from body3d.export import build_glb

    geometry = conform_to(build_geometry(params), body_v / 100.0)
    worn = base.names if base is not None else frozenset()
    return build_glb(
        params,
        path,
        geometry=geometry,
        texture_size=TEXTURE_SIZE,
        clothes=worn,
        snug_clothes=True,
        tee_to_waist=bool(base and base.tee_to_waist),
        hold_body=True,
        extra=extra,
    )
