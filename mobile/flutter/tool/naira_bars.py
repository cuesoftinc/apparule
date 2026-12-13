"""Gives Plus Jakarta Sans a naira sign with two bars. The font ships a
single-barred U+20A6; the sign has two bars everywhere else. Rebuilds the
glyph in place: stems and bar extent come from the font's own outline, the
diagonal from its N, and the one bar becomes two. Needs fonttools
and skia-pathops.

  python3 tool/naira_bars.py assets/fonts/PlusJakartaSans-*.ttf
"""
import sys

import pathops
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTFont

NAIRA = 0x20A6
BAR_SCALE = 0.8
GAP_SCALE = 0.85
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

    ys = [y for x, y in glyf[name].getCoordinates(glyf)[0] if x in (left, right)]
    y0, y1 = min(ys), max(ys)
    thick, centre = y1 - y0, (y0 + y1) / 2
    bar = round(thick * BAR_SCALE)
    gap = round(thick * GAP_SCALE)
    low = (round(centre - gap / 2 - bar), round(centre - gap / 2))
    high = (round(centre + gap / 2), round(centre + gap / 2 + bar))

    stem_l = span(sign, rect(left, bottom + 10, mid, bottom + 50))
    stem_r = span(sign, rect(mid, top - 50, right, top - 10))

    n = path_of(gs, cmap[ord("N")])
    nb = glyf[cmap[ord("N")]]
    sx = (stem_r[1] - stem_l[0]) / (nb.xMax - nb.xMin)
    n_fit = affine(n, sx, stem_l[0] - nb.xMin * sx)

    band = rect(left - 10, y0 - 1, right + 10, y1 + 1)
    keep_cols = rect(stem_l[0], y0 - 1, stem_l[1], y1 + 1)
    keep_cols = pathops.op(keep_cols, rect(stem_r[0], y0 - 1, stem_r[1], y1 + 1), OP.UNION)
    columns = pathops.op(sign, keep_cols, OP.INTERSECTION)
    between = rect(stem_l[1], y0 - 1, stem_r[0], y1 + 1)
    diagonal = pathops.op(n_fit, between, OP.INTERSECTION)

    out = pathops.op(sign, band, OP.DIFFERENCE)
    out = pathops.op(out, columns, OP.UNION)
    out = pathops.op(out, diagonal, OP.UNION)
    for b in (low, high):
        out = pathops.op(out, rect(left, b[0], right, b[1]), OP.UNION)
    pen = TTGlyphPen(gs)
    out.draw(pen)
    glyf[name] = pen.glyph()
    font.save(file)
    print(file, "bars", low, high, "stems", stem_l, stem_r)


for f in sys.argv[1:]:
    patch(f)
