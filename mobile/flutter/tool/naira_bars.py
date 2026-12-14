"""Redraws the naira sign (U+20A6) with two clearly separate bars. Plus Jakarta
Sans ships a single bar; Space Grotesk's two bars nearly touch. Rebuilds the
glyph in place: stems and bar extent come from the font's own outline, the
diagonal re-joined across the gap, and the bars redrawn. Needs fonttools
and skia-pathops.

  python3 tool/naira_bars.py assets/fonts/PlusJakartaSans-*.ttf assets/fonts/SpaceGrotesk-*.ttf
"""
import sys

import pathops
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTFont

NAIRA = 0x20A6
BAR_SCALE = 0.65
GAP_SCALE = 1.4
OVERHANG = 30
OP = pathops.PathOp


def rect(x0, y0, x1, y1):
    p = pathops.Path()
    pen = p.getPen()
    pen.moveTo((x0, y0))
    pen.lineTo((x1, y0))
    pen.lineTo((x1, y1))
    pen.lineTo((x0, y1))
    pen.closePath()
    return p


def path_of(glyph_set, name):
    p = pathops.Path()
    glyph_set[name].draw(p.getPen())
    return p


def affine(path, sx, dx):
    out = pathops.Path()
    pen = out.getPen()
    for verb, pts in path.segments:
        pts = [(x * sx + dx, y) for x, y in pts]
        if verb == "closePath":
            pen.closePath()
        else:
            getattr(pen, verb)(*pts)
    return out


def span(path, box):
    b = pathops.op(path, box, OP.INTERSECTION).bounds
    return b[0], b[2]


def patch(file):
    font = TTFont(file)
    glyf, cmap, gs = font["glyf"], font.getBestCmap(), font.getGlyphSet()
    name = cmap[NAIRA]
    sign = path_of(gs, name)
    left, bottom, right, top = sign.bounds
    mid = (left + right) / 2

    ys = sorted({y for x, y in glyf[name].getCoordinates(glyf)[0] if x in (left, right)})
    y0, y1 = ys[0], ys[-1]
    thick = ys[1] - ys[0] if len(ys) >= 4 else y1 - y0
    centre = (y0 + y1) / 2
    bar = round(thick * BAR_SCALE)
    gap = round(thick * GAP_SCALE)
    low = (round(centre - gap / 2 - bar), round(centre - gap / 2))
    high = (round(centre + gap / 2), round(centre + gap / 2 + bar))

    stem_l = span(sign, rect(left, bottom + 10, mid, bottom + 50))
    stem_r = span(sign, rect(mid, top - 50, right, top - 10))

    band = rect(left - 10, y0 - 1, right + 10, y1 + 1)
    keep_cols = rect(stem_l[0], y0 - 1, stem_l[1], y1 + 1)
    keep_cols = pathops.op(keep_cols, rect(stem_r[0], y0 - 1, stem_r[1], y1 + 1), OP.UNION)
    columns = pathops.op(sign, keep_cols, OP.INTERSECTION)
    # the diagonal is straight: join its ink just below and just above the band
    lo_row = span(sign, rect(stem_l[1], y0 - 3, stem_r[0], y0 - 2))
    hi_row = span(sign, rect(stem_l[1], y1 + 2, stem_r[0], y1 + 3))
    diagonal = pathops.Path()
    pen = diagonal.getPen()
    pen.moveTo((lo_row[0], y0 - 2))
    pen.lineTo((lo_row[1], y0 - 2))
    pen.lineTo((hi_row[1], y1 + 2))
    pen.lineTo((hi_row[0], y1 + 2))
    pen.closePath()

    out = pathops.op(sign, band, OP.DIFFERENCE)
    out = pathops.op(out, columns, OP.UNION)
    out = pathops.op(out, diagonal, OP.UNION)
    for b in (low, high):
        out = pathops.op(out, rect(left - OVERHANG, b[0], right + OVERHANG, b[1]), OP.UNION)
    pen = TTGlyphPen(gs)
    out.draw(pen)
    glyf[name] = pen.glyph()
    glyf[name].recalcBounds(glyf)
    font["hmtx"][name] = (font["hmtx"][name][0], glyf[name].xMin)
    font.save(file)
    print(file, "bars", low, high, "stems", stem_l, stem_r)


for f in sys.argv[1:]:
    patch(f)
