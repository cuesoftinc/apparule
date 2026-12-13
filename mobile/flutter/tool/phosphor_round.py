"""Builds assets/fonts/PhosphorRound.ttf: Phosphor Regular v2.1 outlines with
every inside corner rounded (a morphological closing, radius CLOSE font units,
1024 per em), cut to the code points in a file. The 1.5 px stroke, round caps
and outer corners are unchanged. Needs fonttools and skia-pathops.

  python3 tool/phosphor_round.py PhosphorRegular.ttf PhosphorRound.ttf tool/phosphor_codepoints.txt
  python3 tool/phosphor_center.py PhosphorRound.ttf

PhosphorRegular.ttf is package/src/regular/Phosphor.ttf of @phosphor-icons/web
2.1.1. Each glyph's left side bearing is set to its box edge so the centring
step, which measures through FreeType, sees the same outline it moves.
"""
import sys

import pathops
from fontTools import subset
from fontTools.pens.cu2quPen import Cu2QuPen
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTFont

CLOSE = 40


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
        path, stroked(path, 2 * CLOSE), pathops.PathOp.UNION, fix_winding=True
    )
    closed = pathops.op(
        grown, stroked(grown, 2 * CLOSE), pathops.PathOp.DIFFERENCE, fix_winding=True
    )
    pen = TTGlyphPen(glyphs)
    closed.draw(Cu2QuPen(pen, 1.0))
    glyph = pen.glyph()
    glyph.recalcBounds(glyf)
    glyf[name] = glyph
    font["hmtx"][name] = (font["hmtx"][name][0], glyph.xMin)
font.save(out)
