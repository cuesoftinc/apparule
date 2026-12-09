"""Turn the JSON fit read-outs into one HTML page (open it in a browser, or screenshot it)."""

from __future__ import annotations

import argparse
import json
from html import escape
from pathlib import Path

CHIP = {
    "fits": ("#1d6b3a", "#e3f4e8"),
    "tight": ("#9a3412", "#fde9dc"),
    "loose": ("#1e4f8f", "#e2edfb"),
    "short": ("#7a4b00", "#fbefd0"),
    "long": ("#7a4b00", "#fbefd0"),
    "not covered": ("#555", "#e8e8e8"),
}
CSS = """
body{font:14px/1.45 Helvetica,Arial,sans-serif;background:#f7f5ef;color:#1f2430;margin:0;padding:28px 32px;width:1336px}
h1{font-size:24px;margin:0 0 4px}h2{font-size:16px;margin:26px 0 8px}p{margin:0 0 10px;color:#4a5163}
.grid{display:grid;grid-template-columns:repeat(3,1fr);gap:16px}
.card{background:#fff;border:1px solid #e1dccd;border-radius:10px;padding:12px 14px}
.card h3{font-size:14px;margin:0 0 6px}table{border-collapse:collapse;width:100%;font-size:13px}
th{font-weight:600;text-align:right;color:#4a5163;padding:2px 6px}td{padding:3px 6px;text-align:right;border-top:1px solid #eee9db}
th:first-child,td:first-child{text-align:left}.chip{display:inline-block;min-width:44px;text-align:center;padding:1px 8px;border-radius:10px;font-weight:600}
.small{font-size:12px;color:#4a5163}
"""


def chip(label: str) -> str:
    fg, bg = CHIP.get(label, ("#333", "#eee"))
    return f'<span class="chip" style="color:{fg};background:{bg}">{escape(label)}</span>'


def num(x, fmt: str = "g") -> str:
    return "n/a" if x is None else format(x, fmt)


def card(title: str, sub: str, rows: list[dict]) -> str:
    body = "".join(
        f"<tr><td>{escape(z['zone'])}</td><td>{num(z['body_cm'])}</td><td>{num(z['garment_cm'])}</td><td>{num(z['ease_cm'], '+g')}</td>"
        f"<td class='small'>{z['window_cm'][0]:g} to {z['window_cm'][1]:g}</td><td>{num(z.get('clearance_cm'))}</td><td>{chip(z['label'])}"
        f"{'<div class=small>' + escape(z['note']) + '</div>' if z.get('note') else ''}</td></tr>"
        for z in rows
    )
    return (
        f"<div class='card'><h3>{escape(title)}</h3><div class='small'>{escape(sub)}</div>"
        f"<table><tr><th>Zone</th><th>Body</th><th>Garment</th><th>Ease</th><th>Window</th><th>Clear</th><th>Label</th></tr>{body}</table></div>"
    )


def section(title: str, note: str, files: list[Path]) -> str:
    cards = []
    for f in files:
        d = json.loads(f.read_text())
        for g in d["garments"]:
            kind = {"dress": "Mermaid dress", "kaftan": "Kaftan", "trousers": "Trousers"}[g["garment"]]
            sub = f"{d['basis']} {d['height_cm']:g} cm tall, min clearance {g['min_clearance_cm']:g} cm, fabric {g['fabric_m']:g} m."
            cards.append(card(f"{kind} on {d['body'].replace('_', ' ')}", sub, g["fit"]))
    return f"<h2>{escape(title)}</h2><p>{escape(note)}</p><div class='grid'>{''.join(cards)}</div>"


SECTIONS = [
    (
        "Drafted from tape measures, read on the person",
        "Each outfit drafted from that person's tape measures (each off by up to 1 cm, as a tape is) with the default ease, then read on their true body.",
        ["f_*_readout.json", "m_*_readout.json"],
        ("tight", "loose", "nohip"),
    ),
    (
        "Women with no hip measure",
        "The same dress drafted without the hip (an older session): the hip is estimated from bust and thigh and read on the true hip.",
        ["*_nohip_readout.json"],
        (),
    ),
    ("A stock size on someone else", "Drafted from another person's measures and fitted on this body.", ["*_stock_of_*.json"], ()),
    (
        "Same body, ease moved (realisation check)",
        "Drafted from the body's exact measures with the ease changed at the draft. It shows the cloth realises the draft and the labels switch; it is not a fit test.",
        ["*_tight_readout.json", "*_loose_readout.json"],
        (),
    ),
]
INTRO = (
    "Ease is the garment's girth minus the body's girth at that height, in cm. Clear is the smallest cloth to skin distance in the zone. "
    "Length is the drop read from the mesh minus the length this person needs. A zone the cloth does not reach reads not covered."
)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", type=Path, required=True, help="folder with the *_readout.json files")
    ap.add_argument("--html", type=Path, required=True)
    a = ap.parse_args()
    parts = [f"<h1>Fit read-out per garment zone</h1><p>{INTRO}</p>"]
    for title, note, patterns, skip in SECTIONS:
        files = sorted({f for pat in patterns for f in a.out.glob(pat) if not any(k in f.name for k in skip)})
        parts.append(section(title, note, files))
    a.html.write_text(f"<!doctype html><meta charset='utf-8'><title>Fit read-out</title><style>{CSS}</style>{''.join(parts)}")


if __name__ == "__main__":
    main()
