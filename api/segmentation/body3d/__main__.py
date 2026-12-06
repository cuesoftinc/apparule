"""python -m body3d export --preset amara --height-cm 172 --out amara.glb [--rings] [--texture-size 2048] [--params '{"weight": 0.7}']"""

from __future__ import annotations

import argparse
import json
from dataclasses import fields, replace
from pathlib import Path

from .params import PRESETS, BodyParams


def resolve_params(preset: str, overrides: str | None) -> BodyParams:
    """The preset, with any BodyParams fields from a JSON object (inline, or the path of a .json file) laid over it."""
    params = PRESETS[preset]
    if not overrides:
        return params
    text = overrides if overrides.lstrip()[:1] in ("{", "[") else Path(overrides).read_text()
    values = json.loads(text)
    if not isinstance(values, dict):
        raise ValueError("--params must be a JSON object")
    unknown = sorted(set(values) - {f.name for f in fields(BodyParams)})
    if unknown:
        raise ValueError(f"unknown body parameters {unknown}; choose from {sorted(f.name for f in fields(BodyParams))}")
    params = replace(params, **values)
    params.validate()
    return params


def main(argv: list[str] | None = None) -> None:
    parser = argparse.ArgumentParser(prog="body3d", description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    export = sub.add_parser("export", help="export one body as a .glb")
    export.add_argument("--preset", choices=sorted(PRESETS), default="amara", help="starting body; --params overrides its fields")
    export.add_argument("--params", default=None, help="JSON object, or path to a .json file, of BodyParams fields (any Anny phenotype value and the look)")
    export.add_argument("--height-cm", type=float, default=None)
    export.add_argument("--out", required=True)
    export.add_argument("--rings", action="store_true", help="include the measurement-ring overlay")
    export.add_argument("--texture-size", type=int, default=2048)
    export.add_argument("--no-hair", action="store_true")
    export.add_argument("--no-garments", action="store_true", help="leave the body bare (no t-shirt or shorts meshes)")
    export.add_argument("--ao", default=None, help="ambient-occlusion PNG baked in UV space (tools/bake_ao.py) for the occlusion channel")
    export.add_argument("--hair-npz", default=None, help="also write the hair strands (for the Cycles renderer) to this .npz")
    args = parser.parse_args(argv)
    try:
        params = resolve_params(args.preset, args.params)
    except (ValueError, OSError) as error:
        parser.error(str(error))

    from .export import build_glb

    info = build_glb(
        params,
        args.out,
        height_cm=args.height_cm,
        texture_size=args.texture_size,
        rings=args.rings,
        hair=not args.no_hair,
        garments=not args.no_garments,
        hair_npz=args.hair_npz,
        ao_image=args.ao,
    )
    print(json.dumps({k: info[k] for k in ("path", "bytes", "measurements", "arm_angle_deg")}, indent=2))


if __name__ == "__main__":
    main()
