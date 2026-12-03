"""Body in, outfit out: measure, draft, fit, pattern sheet, fit read-out and a .glb."""

from __future__ import annotations

import json
from dataclasses import dataclass
from pathlib import Path

from .body import Body
from .draft import draft_dress, draft_kaftan, draft_trousers
from .export import export_glb
from .fit import as_dicts, fit_report, zone_level
from .garment import Garment, build_dress, build_kaftan, build_trousers
from .materials import ankara_fabric, kaftan_fabric, skin_tone, trouser_fabric
from .measure import measure_body
from .pattern import fabric_length, group_pieces, sheet_svg


@dataclass
class Outfit:
    body: Body
    measures: dict[str, float]
    garments: list[Garment]
    fits: dict[str, list[dict]]
    sheets: dict[str, str]
    readout: dict


def _zones(g: Garment, body: Body) -> dict[str, float]:
    names = {"dress": ("bust", "waist", "hip"), "kaftan": ("chest", "waist", "hip"), "trousers": ("waist", "hip", "knee")}
    return {n: zone_level(body, n) for n in names[g.draft.kind]}


def garment_sheet(g: Garment, body: Body, title: str) -> tuple[str, list]:
    pieces = group_pieces(g.mesh.pieces, _zones(g, body))
    keys = [k for k in g.draft.measures if k in {x.name for x in g.draft.knots} or k in ("shoulder", "waist", "hip", "bust", "chest", "top_length", "gown_length")]
    shown = {k: round(g.draft.measures[k], 1) for k in keys}
    svg = sheet_svg(title, f"{g.draft.style.replace('_', ' ')} for {body.name}", pieces, shown, g.draft.ease, g.draft.notes)
    return svg, pieces


def draft_for(body: Body, measures: dict[str, float], ease: dict[str, dict[str, float]] | None = None) -> list:
    ease = ease or {}
    if body.sex == "female":
        return [(draft_dress(measures, ease=ease.get("dress")), build_dress)]
    return [
        (draft_kaftan(measures, ease=ease.get("kaftan")), build_kaftan),
        (draft_trousers(measures, ease=ease.get("trousers")), build_trousers),
    ]


KAFTAN_COLOURS = [(34, 82, 104), (118, 42, 60), (40, 96, 66), (150, 118, 62)]  # teal blue, wine, green, gold


def fabrics_for(garment_kind: str, assets: Path, colour: int = 0):
    rgb = KAFTAN_COLOURS[colour % len(KAFTAN_COLOURS)]
    if garment_kind == "dress":
        return ankara_fabric(assets)
    if garment_kind == "kaftan":
        return kaftan_fabric(assets, rgb)
    return trouser_fabric(assets, tuple(int(c * 0.82) for c in rgb))


def make_outfit(body: Body, assets: Path, drafted_from: dict[str, float] | None = None, ease: dict[str, dict[str, float]] | None = None) -> Outfit:
    """`drafted_from` drafts the outfit from another person's measures (a stock size) and fits it on `body`."""
    own = measure_body(body)
    measures = drafted_from or own
    garments, fits, sheets, rows = [], {}, {}, []
    for draft, build in draft_for(body, measures, ease):
        g = build(draft, body)
        fit = as_dicts(fit_report(g, body))
        svg, pieces = garment_sheet(g, body, f"{draft.kind.title()} pattern")
        garments.append(g)
        fits[draft.kind] = fit
        sheets[draft.kind] = svg
        rows.append(
            {
                "garment": draft.kind,
                "style": draft.style,
                "drafted_from_measures": {k: round(v, 1) for k, v in measures.items()},
                "ease_drafted_cm": draft.ease,
                "fit": fit,
                "min_clearance_cm": round(g.min_clearance, 2),
                "vertices_pushed_out": g.corrected_vertices,
                "triangles": int(len(g.mesh.faces)),
                "fabric_m": round(fabric_length(pieces) / 100.0, 2),
                "pieces": [{"name": p.name, "cut": p.copies, "width_cm": round(p.width, 1), "height_cm": round(p.height, 1)} for p in pieces],
                "notes": draft.notes,
            }
        )
    readout = {"body": body.name, "sex": body.sex, "height_cm": round(float(body.height), 1), "measures_cm": {k: round(v, 1) for k, v in own.items()}, "garments": rows}
    return Outfit(body, own, garments, fits, sheets, readout)


def write_outfit(o: Outfit, out: Path, assets: Path, skin_index: int = 0, tag: str = "", colour: int = 0, glb: bool = True) -> dict:
    out.mkdir(parents=True, exist_ok=True)
    stem = f"{o.body.name}{tag}"
    for kind, svg in o.sheets.items():
        (out / f"{stem}_{kind}_pattern.svg").write_text(svg)
    (out / f"{stem}_readout.json").write_text(json.dumps(o.readout, indent=1))
    if not glb:
        return {}
    parts = []
    for g in o.garments:
        fab = fabrics_for(g.draft.kind, assets, colour)
        parts.append((g.draft.kind, g.mesh, {n: fab for n in g.mesh.part_names}))
    info = export_glb(out / f"{stem}.glb", o.body, skin_tone(skin_index), parts, {"body": o.body.name, "readout": o.readout["garments"]})
    return info
