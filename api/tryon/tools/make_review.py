"""Draft the review outfits: three bodies per sex, SVG pattern sheets, fit read-outs and .glb files."""

from __future__ import annotations

import argparse
import json
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from tryon.body import Body  # noqa: E402
from tryon.pipeline import make_outfit, tape_measures, write_outfit  # noqa: E402

WOMEN = ["f_average", "f_petite_curvy", "f_tall_slim"]
MEN = ["m_average", "m_tall_athletic", "m_stocky"]
# Same body drafted from its exact measures with the ease moved: shows the cloth realises the draft and the labels switch.
EASE_TIGHT = {
    "dress": {"bust": -4.0, "under_bust": -4.0, "waist": -5.0, "hip": -4.0},
    "kaftan": {"chest": 0.0, "waist": 0.0, "hip": 0.0},
    "trousers": {"waist": -2.0, "hip": 0.0, "thigh": -4.0},
}
EASE_LOOSE = {
    "dress": {"bust": 16.0, "under_bust": 16.0, "waist": 18.0, "hip": 16.0},
    "kaftan": {"chest": 42.0, "waist": 48.0, "hip": 48.0},
    "trousers": {"waist": 14.0, "hip": 30.0, "thigh": 22.0},
}
# (body the garment is fitted on, body whose measures it was drafted from)
STOCK = [
    ("f_petite_curvy", "f_average"), ("f_tall_slim", "f_petite_curvy"), ("f_average", "f_tall_slim"),
    ("m_stocky", "m_average"), ("m_average", "m_stocky"), ("m_tall_athletic", "m_stocky"),
]  # fmt: skip


def summary(o) -> dict:
    return {g["garment"]: [(z["zone"], z["ease_cm"], z["label"]) for z in g["fit"]] for g in o.readout["garments"]}


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--bodies", type=Path, required=True)
    ap.add_argument("--assets", type=Path, required=True)
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--only", nargs="*")
    ap.add_argument("--no-extra", action="store_true", help="skip the no-hip, tight, loose and stock-size read-outs")
    ap.add_argument("--no-glb", action="store_true", help="write only the pattern sheets and read-outs")
    a = ap.parse_args()
    tones = {n: i for i, n in enumerate(WOMEN + MEN)}
    bodies = {n: Body.load(a.bodies / f"{n}.npz") for n in WOMEN + MEN if not a.only or n in a.only or any(n == p for _, p in STOCK)}
    a.out.mkdir(parents=True, exist_ok=True)

    def save(name: str, o) -> None:
        (a.out / f"{name}.json").write_text(json.dumps(o.readout, indent=1))
        print(name, summary(o), flush=True)

    for name in WOMEN + MEN:
        if a.only and name not in a.only:
            continue
        t = time.time()
        o = make_outfit(bodies[name], a.assets)
        info = write_outfit(o, a.out, a.assets, skin_index=tones[name], colour=MEN.index(name) if name in MEN else 0, glb=not a.no_glb)
        print(name, info, f"{time.time() - t:.0f}s", flush=True)
        if a.no_extra:
            continue
        if name in WOMEN:
            save(f"{name}_nohip_readout", make_outfit(bodies[name], a.assets, without=("hip",)))
    if a.no_extra:
        return
    for name, tag in (("f_average", "tight"), ("f_average", "loose"), ("m_average", "tight"), ("m_average", "loose")):
        if not a.only or name in a.only:
            save(f"{name}_{tag}_readout", make_outfit(bodies[name], a.assets, ease=EASE_TIGHT if tag == "tight" else EASE_LOOSE, tape_error=0.0))
    for on, src in STOCK:
        if a.only and on not in a.only:
            continue
        basis = f"Drafted from {src}'s measures (a stock size) and read on {on}'s body, a different body."
        save(f"{on}_stock_of_{src}", make_outfit(bodies[on], a.assets, drafted_from=tape_measures(bodies[src]), basis=basis))


if __name__ == "__main__":
    main()
