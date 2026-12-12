"""Builds assets/fonts/PhosphorRound.ttf: Phosphor Regular v2.1 outlines grown
GROW font units on every side (1024 per em; the 64 unit stroke becomes 76, about
1.9 pt at 26 pt) with round caps and joins, then every inside corner rounded by
a morphological closing of radius CLOSE, cut to the code points in a file.
Needs fonttools and skia-pathops.

  python3 tool/phosphor_round.py PhosphorRegular.ttf PhosphorRound.ttf codepoints.txt
"""
import sys

import pathops
from fontTools import subset
from fontTools.pens.cu2quPen import Cu2QuPen
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTFont

GROW = 6
CLOSE = 30


def stroked(path, width):
    out = pathops.Path(path)
    out.stroke(width, pathops.LineCap.ROUND_CAP, pathops.LineJoin.ROUND_JOIN, 4)
    out.convertConicsToQuads(0.3)
    return out


src, out, keep = sys.argv[1:4]
font = TTFont(src)
opts = subset.Options()
opts.notdef_outline = True
opts.layout_features = []
sub = subset.Subsetter(opts)
sub.populate(unicodes=sorted({int(x, 16) for x in open(keep).read().split()}))
sub.subset(font)
glyphs = font.getGlyphSet()
glyf = font["glyf"]
for name in font.getGlyphOrder():
    if name == ".notdef":
        continue
    path = pathops.Path()
    glyphs[name].draw(path.getPen(glyphSet=glyphs))
    grown = pathops.op(
        path, stroked(path, 2 * GROW), pathops.PathOp.UNION, fix_winding=True
    )
    wide = pathops.op(
        grown, stroked(grown, 2 * CLOSE), pathops.PathOp.UNION, fix_winding=True
    )
    closed = pathops.op(
        wide, stroked(wide, 2 * CLOSE), pathops.PathOp.DIFFERENCE, fix_winding=True
    )
    pen = TTGlyphPen(glyphs)
    closed.draw(Cu2QuPen(pen, 1.0))
    glyf[name] = pen.glyph()
font.save(out)
