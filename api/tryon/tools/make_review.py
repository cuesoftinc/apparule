"""Draft the review outfits: three bodies per sex, SVG pattern sheets, fit read-outs and .glb files."""

from __future__ import annotations

import argparse
import json
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from tryon.body import Body  # noqa: E402
from tryon.pipeline import make_outfit, write_outfit  # noqa: E402

WOMEN = ["f_average", "f_petite_curvy", "f_tall_slim"]
MEN = ["m_average", "m_tall_athletic", "m_stocky"]
# (garment on, drafted from, skin tone index)
EASE_TIGHT = {
    "dress": {"bust": -4.0, "under_bust": -4.0, "waist": -5.0, "hip": -4.0},
    "kaftan": {"chest": 0.0, "waist": 0.0, "hip": 0.0},
    "trousers": {"waist": -2.0, "hip": 0.0, "thigh": 0.0, "knee": 0.0},
}
EASE_LOOSE = {
    "dress": {"bust": 16.0, "under_bust": 16.0, "waist": 18.0, "hip": 16.0},
    "kaftan": {"chest": 42.0, "waist": 48.0, "hip": 48.0},
    "trousers": {"waist": 14.0, "hip": 30.0, "thigh": 30.0, "knee": 24.0},
}
STOCK = [("f_petite_curvy", "f_average"), ("f_tall_slim", "f_petite_curvy"), ("m_stocky", "m_average"), ("m_average", "m_stocky")]


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--bodies", type=Path, required=True)
    ap.add_argument("--assets", type=Path, required=True)
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--only", nargs="*")
    ap.add_argument("--no-stock", action="store_true")
    ap.add_argument("--no-glb", action="store_true", help="write only the pattern sheets and read-outs")
    a = ap.parse_args()
    tones = {n: i for i, n in enumerate(WOMEN + MEN)}
    for name in WOMEN + MEN:
        if a.only and name not in a.only:
            continue
        t = time.time()
        body = Body.load(a.bodies / f"{name}.npz")
        o = make_outfit(body, a.assets)
        info = write_outfit(o, a.out, a.assets, skin_index=tones[name], colour=MEN.index(name) if name in MEN else 0, glb=not a.no_glb)
        print(name, info, f"{time.time() - t:.0f}s", flush=True)
    if a.no_stock:
        return
    for name, tag in (("f_average", "tight"), ("f_average", "loose"), ("m_average", "tight"), ("m_average", "loose")):
        body = Body.load(a.bodies / f"{name}.npz")
        o = make_outfit(body, a.assets, ease=EASE_TIGHT if tag == "tight" else EASE_LOOSE)
        a.out.mkdir(parents=True, exist_ok=True)
        (a.out / f"{name}_{tag}_readout.json").write_text(json.dumps(o.readout, indent=1))
        print(tag, name, {g["garment"]: [(z["zone"], z["ease_cm"], z["label"]) for z in g["fit"]] for g in o.readout["garments"]}, flush=True)
    for on, src in STOCK:
        if a.only and on not in a.only:
            continue
        body = Body.load(a.bodies / f"{on}.npz")
        src_m = make_outfit(Body.load(a.bodies / f"{src}.npz"), a.assets).measures
        o = make_outfit(body, a.assets, drafted_from=src_m)
        (a.out).mkdir(parents=True, exist_ok=True)
        (a.out / f"{on}_stock_of_{src}.json").write_text(json.dumps(o.readout, indent=1))
        print("stock", on, "from", src, {g["garment"]: [(z["zone"], z["ease_cm"], z["label"]) for z in g["fit"]] for g in o.readout["garments"]}, flush=True)


if __name__ == "__main__":
    main()
