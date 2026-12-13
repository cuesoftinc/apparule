"""2D pattern pieces with seam allowance, notches and grain line, as an SVG sheet."""

from __future__ import annotations

from dataclasses import dataclass
from xml.sax.saxutils import escape

import numpy as np

from .mesh import PieceOutline

SA_SIDE, SA_TOP, SA_HEM = 1.5, 1.5, 4.0
FABRIC_WIDTH = 114.0  # 44 in


@dataclass
class Piece:
    name: str
    part: str
    copies: int
    seam: np.ndarray  # (n, 2) sewing line, cm, y down
    cut: np.ndarray  # (n, 2) cutting line with seam allowance
    notches: list[tuple[str, float, float, str]]  # (label, x, y, side)
    width: float
    height: float
    widths_at: dict[str, float]


def _offset(outline: np.ndarray, tags: list[str], sa: dict[str, float]) -> np.ndarray:
    n = len(outline)
    area = 0.5 * np.sum(outline[:, 0] * np.roll(outline[:, 1], -1) - np.roll(outline[:, 0], -1) * outline[:, 1])
    sign = 1.0 if area > 0 else -1.0
    out = np.zeros_like(outline)
    for i in range(n):
        p, q, r = outline[i - 1], outline[i], outline[(i + 1) % n]
        n1 = np.array([q[1] - p[1], -(q[0] - p[0])])
        n2 = np.array([r[1] - q[1], -(r[0] - q[0])])
        n1 = n1 / max(np.linalg.norm(n1), 1e-9)
        n2 = n2 / max(np.linalg.norm(n2), 1e-9)
        nn = (n1 + n2) * sign
        nn = nn / max(np.linalg.norm(nn), 1e-9)
        t_prev, t_next = tags[i - 1], tags[(i + 1) % n]
        d = 0.5 * (sa[tags[i]] + 0.5 * (sa[t_prev] + sa[t_next]))
        out[i] = q + nn * d
    return out


def make_piece(p: PieceOutline, zones: dict[str, float], sa: dict[str, float] | None = None) -> Piece:
    sa = {"L": SA_SIDE, "R": SA_SIDE, "T": SA_TOP, "B": SA_HEM, **(sa or {})}
    seam = p.outline - p.outline.min(0)
    cut = _offset(seam, p.tags, sa)
    shift = cut.min(0)
    seam, cut = seam - shift, cut - shift
    notches, widths = [], {}
    rows = p.rows - p.outline.min(0) - shift
    for label, z in zones.items():
        i = int(np.abs(p.row_z - z).argmin())
        if abs(p.row_z[i] - z) > 2.0:
            continue
        notches.append((label, float(rows[i, 0, 0]), float(rows[i, 0, 1]), "L"))
        notches.append((label, float(rows[i, 1, 0]), float(rows[i, 1, 1]), "R"))
        widths[label] = float(p.width_at_rows[i])
    return Piece(p.name, p.part, p.copies, seam, cut, notches, float(cut[:, 0].max()), float(cut[:, 1].max()), widths)


def group_pieces(pieces: list[PieceOutline], zones: dict[str, float]) -> list[Piece]:
    """One pattern piece per mirrored pair: "Side front L" and "Side front R" become one, cut 2."""
    out: dict[tuple[str, str], Piece] = {}
    for po in pieces:
        base = po.name
        for suf in (" L", " R"):
            if base.endswith(suf):
                base = base[: -len(suf)]
        part = po.part[:-2] if po.part.endswith(("_L", "_R")) else po.part
        key = (part, base)
        if key in out:
            out[key].copies += 1
            continue
        pc = make_piece(po, zones)
        pc.name = base
        out[key] = pc
    return list(out.values())


def fabric_length(pieces: list[Piece], width: float = FABRIC_WIDTH) -> float:
    """Shelf-packed length of fabric, cm, for every copy of every piece."""
    boxes = sorted([(pc.width + 1.0, pc.height + 1.0) for pc in pieces for _ in range(pc.copies)], key=lambda b: -b[1])
    shelves: list[list[float]] = []  # [used width, height]
    for w, h in boxes:
        for s in shelves:
            if s[0] + w <= width:
                s[0] += w
                break
        else:
            shelves.append([w, h])
    return float(sum(s[1] for s in shelves))


def _poly(pts: np.ndarray) -> str:
    return " ".join(f"{x:.2f},{y:.2f}" for x, y in pts)


def sheet_svg(
    title: str,
    subtitle: str,
    pieces: list[Piece],
    measures: dict[str, float],
    ease: dict[str, float],
    notes: list[str],
    px_per_cm: float = 5.0,
) -> str:
    margin, gap, head = 6.0, 6.0, 26.0
    cols = 3
    cell_w = max(max(p.width for p in pieces) + gap, 58.0)
    rows_h: list[float] = []
    for i in range(0, len(pieces), cols):
        rows_h.append(max(p.height for p in pieces[i : i + cols]) + 17.0 + gap)
    total_w = max(margin * 2 + cell_w * min(cols, len(pieces)), 130.0)
    total_h = margin * 2 + head + sum(rows_h) + 22.0
    fl = fabric_length(pieces)
    out = [
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {total_w:.1f} {total_h:.1f}" '
        f'width="{total_w * px_per_cm:.0f}" height="{total_h * px_per_cm:.0f}" font-family="Helvetica, Arial, sans-serif">',
        '<rect width="100%" height="100%" fill="#f7f5ef"/>',
        f'<text x="{margin}" y="{margin + 5}" font-size="4.2" font-weight="700" fill="#1f2430">{escape(title)}</text>',
        f'<text x="{margin}" y="{margin + 10.5}" font-size="2.6" fill="#4a5163">{escape(subtitle)}</text>',
    ]
    mtxt = "  ".join(f"{k.replace('_', ' ')} {v:g}" for k, v in measures.items())
    out.append(f'<text x="{margin}" y="{margin + 15}" font-size="2.0" fill="#4a5163">{escape("Measures (cm): " + mtxt)[:260]}</text>')
    etxt = "  ".join(f"{k} +{v:g}" for k, v in ease.items())
    out.append(f'<text x="{margin}" y="{margin + 19}" font-size="2.0" fill="#4a5163">{escape("Ease (cm): " + etxt)}</text>')
    out.append(
        f'<text x="{margin}" y="{margin + 23}" font-size="2.0" fill="#4a5163">'
        f"Solid line: cut. Dashed line: sew. Seam allowance {SA_SIDE:g} cm sides and top, {SA_HEM:g} cm hem. "
        f"Fabric {FABRIC_WIDTH:g} cm wide: about {fl / 100:.1f} m.</text>"
    )
    y = margin + head
    for ri, i in enumerate(range(0, len(pieces), cols)):
        for ci, pc in enumerate(pieces[i : i + cols]):
            x = margin + ci * cell_w
            out.append(f'<g transform="translate({x:.2f},{y + 11:.2f})">')
            out.append(f'<polygon points="{_poly(pc.cut)}" fill="#fffdf7" stroke="#1f2430" stroke-width="0.35"/>')
            out.append(f'<polygon points="{_poly(pc.seam + (pc.cut.min(0) * 0))}" fill="none" stroke="#6d5be8" stroke-width="0.25" stroke-dasharray="1.2,0.8"/>')
            gx = pc.width / 2
            out.append(
                f'<line x1="{gx:.1f}" y1="{pc.height * 0.2:.1f}" x2="{gx:.1f}" y2="{pc.height * 0.8:.1f}" stroke="#1f2430" stroke-width="0.3" '
                f'marker-end="url(#a)" marker-start="url(#a)"/>'
            )
            for _label, nx, ny, side in pc.notches:
                dx = -1.6 if side == "L" else 1.6
                out.append(f'<polyline points="{nx:.2f},{ny - 0.9:.2f} {nx + dx:.2f},{ny:.2f} {nx:.2f},{ny + 0.9:.2f}" fill="none" stroke="#d0422a" stroke-width="0.3"/>')
            ws = ", ".join(f"{k} {v:.1f}" for k, v in pc.widths_at.items())
            cut = f"Cut {pc.copies}" + (", mirror pairs" if pc.copies > 1 else "")
            out.append(
                f'<text x="0" y="-7.8" font-size="2.9" font-weight="700" fill="#1f2430">{escape(pc.name)}</text>'
                f'<text x="0" y="-4.6" font-size="2.2" fill="#4a5163">{escape(cut)}</text>'
                f'<text x="0" y="-1.6" font-size="2.2" fill="#4a5163">{escape("Width at " + ws if ws else "")}</text>'
            )
            out.append("</g>")
        y += rows_h[ri]
    out.append(
        f'<line x1="{margin}" y1="{total_h - 8:.1f}" x2="{margin + 10}" y2="{total_h - 8:.1f}" stroke="#1f2430" stroke-width="0.4"/>'
        f'<text x="{margin + 12}" y="{total_h - 7.2:.1f}" font-size="2.2" fill="#1f2430">10 cm</text>'
    )
    for i, n in enumerate(notes):
        out.append(f'<text x="{margin + 40}" y="{total_h - 8 + i * 2.8:.1f}" font-size="2.0" fill="#4a5163">{escape(n)}</text>')
    out.insert(
        2,
        '<defs><marker id="a" markerWidth="4" markerHeight="4" refX="2" refY="2" orient="auto">'
        '<path d="M0,3 L2,0 L4,3" fill="none" stroke="#1f2430" stroke-width="0.5"/></marker></defs>',
    )
    out.append("</svg>")
    return "\n".join(out)
