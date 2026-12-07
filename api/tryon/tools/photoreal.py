"""Draft each review person's outfit and write what the photoreal renderer needs.

Per person, in OUT: NAME_body.glb (skin, eyes, brows, lashes), NAME_hair.npz (strands and body fuzz), NAME_clothes.glb (the
garments, floor at 0), NAME_readout.json and NAME_*_pattern.svg. `render_look.py` (Blender) draws the pictures.

python tools/photoreal.py --assets ASSETS --out OUT [--only f_average ...]
"""

from __future__ import annotations

import argparse
import json
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

from persona import PERSONAS, persona_body, posed_geometry  # noqa: E402

# isort: split
from body3d.export import build_glb  # noqa: E402

from tryon.export import export_garments_glb  # noqa: E402
from tryon.pipeline import fabrics_for, make_outfit  # noqa: E402

COLOURS = {"m_average": 0, "m_tall_athletic": 1, "m_stocky": 2}


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--assets", type=Path, required=True)
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--only", nargs="*")
    ap.add_argument("--texture-size", type=int, default=2048)
    a = ap.parse_args()
    a.out.mkdir(parents=True, exist_ok=True)
    for name in PERSONAS:
        if a.only and name not in a.only:
            continue
        t = time.time()
        body, params = persona_body(name)
        outfit = make_outfit(body, a.assets)
        geom = posed_geometry(body, params)
        build_glb(params, a.out / f"{name}_body.glb", texture_size=a.texture_size, garments=False, hair_npz=a.out / f"{name}_hair.npz", geometry=geom)
        parts = []
        for g in outfit.garments:
            fabric = fabrics_for(g.draft.kind, a.assets, COLOURS.get(name, 0))
            parts.append((g.draft.kind, g.mesh, {n: fabric for n in g.mesh.part_names}))
        info = export_garments_glb(a.out / f"{name}_clothes.glb", parts, body.floor_z, {"body": name, "readout": outfit.readout["garments"]})
        for kind, svg in outfit.sheets.items():
            (a.out / f"{name}_{kind}_pattern.svg").write_text(svg)
        (a.out / f"{name}_readout.json").write_text(json.dumps({**outfit.readout, "look": params.to_dict()}, indent=1))
        print(name, info, f"{time.time() - t:.0f}s", flush=True)


if __name__ == "__main__":
    main()
