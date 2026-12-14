"""Builds assets/fonts/PhosphorRound.ttf: Phosphor Regular v2.1 outlines with
every inside corner rounded (a morphological closing, radius CLOSE font units,
1024 per em), cut to the code points in a file. The 1.5 px stroke, round caps
and outer corners are unchanged. Needs fonttools and pyclipper.

  python3 tool/phosphor_round.py PhosphorRegular.ttf PhosphorRound.ttf tool/phosphor_codepoints.txt
  python3 tool/phosphor_center.py PhosphorRound.ttf

PhosphorRegular.ttf is package/src/regular/Phosphor.ttf of @phosphor-icons/web
2.1.1; the same cut, unrounded, is test/fixtures/PhosphorRegularSubset.ttf,
the reference the glyph guard test compares against.

The closing runs on flattened polygons through Clipper's integer offsetter.
skia-pathops stroke-and-subtract, used before, left lumps on the gear and
lost the wifi slash. A closing also fills any gap narrower than 2 x CLOSE, so
a radius that changes a glyph's topology (a counter filled, two strokes
joined) or fills a slot is refused and the next smaller one tried, down to
no rounding. test/src/core/ui/phosphor_round_glyph_test.dart fails the build
when a shipped glyph drifts from its Regular source.
"""
import sys

import pyclipper
from fontTools import subset
from fontTools.pens.basePen import BasePen
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTFont

RADII = (40, 32, 24, 16, 8, 0)
SCALE = 16  # Clipper works in integers: 1/16 font unit.
# A closing adds only corner fillets; one added piece larger than FILLET x
# radius squared is a filled slot (the wallet's top band), not a corner.
FILLET = 3
# Strokes the closing leaves a hairline apart read as joined: the topology
# must also hold with every outline grown by MARGIN font units.
MARGIN = 16
STEPS = 16  # Line segments per curve when flattening.


class Flatten(BasePen):
    def __init__(self, glyph_set):
        super().__init__(glyph_set)
        self.polys = []

    def _moveTo(self, p):
        self.polys.append([p])

    def _lineTo(self, p):
        self.polys[-1].append(p)

    def _qCurveToOne(self, c, p):
        (x0, y0) = self.polys[-1][-1]
        for i in range(1, STEPS + 1):
            t = i / STEPS
            u = 1 - t
            self.polys[-1].append(
                (
                    u * u * x0 + 2 * u * t * c[0] + t * t * p[0],
                    u * u * y0 + 2 * u * t * c[1] + t * t * p[1],
                )
            )

    def _curveToOne(self, c1, c2, p):
        (x0, y0) = self.polys[-1][-1]
        for i in range(1, STEPS + 1):
            t = i / STEPS
            u = 1 - t
            self.polys[-1].append(
                tuple(
                    u**3 * a + 3 * u * u * t * b + 3 * u * t * t * c + t**3 * d
                    for a, b, c, d in zip((x0, y0), c1, c2, p)
                )
            )


def normalise(polys):
    """Union under the nonzero rule TrueType renders with."""
    clip = pyclipper.Pyclipper()
    clip.AddPaths(polys, pyclipper.PT_SUBJECT, True)
    merged = clip.Execute(pyclipper.CT_UNION, pyclipper.PFT_NONZERO, pyclipper.PFT_NONZERO)
    return [p for p in pyclipper.CleanPolygons(merged, 0.5 * SCALE) if len(p) > 2]


def offset(polys, delta):
    off = pyclipper.PyclipperOffset(arc_tolerance=0.25 * SCALE)
    off.AddPaths(polys, pyclipper.JT_ROUND, pyclipper.ET_CLOSEDPOLYGON)
    return off.Execute(delta * SCALE)


def topology(polys):
    """Outer contours and counters, by orientation."""
    outers = sum(1 for p in polys if pyclipper.Orientation(p))
    return outers, len(polys) - outers


def area(polys):
    return sum(pyclipper.Area(p) for p in polys)


def added(closed, source):
    """Largest single piece the closing added, in square font units."""
    clip = pyclipper.Pyclipper()
    clip.AddPaths(closed, pyclipper.PT_SUBJECT, True)
    clip.AddPaths(source, pyclipper.PT_CLIP, True)
    tree = clip.Execute2(pyclipper.CT_DIFFERENCE, pyclipper.PFT_NONZERO, pyclipper.PFT_NONZERO)
    pieces = [abs(pyclipper.Area(c.Contour)) for c in tree.Childs]
    return max(pieces, default=0) / SCALE**2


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
names = {name: code for code, name in font.getBestCmap().items()}
for name in font.getGlyphOrder():
    if name == ".notdef":
        continue
    pen = Flatten(glyphs)
    glyphs[name].draw(pen)
    source = normalise(
        [[(round(x * SCALE), round(y * SCALE)) for x, y in p] for p in pen.polys]
    )
    for radius in RADII:
        if radius == 0:
            closed = source
            break
        closed = normalise(offset(offset(source, radius), -radius))
        if (
            topology(closed) == topology(source)
            and topology(normalise(offset(closed, MARGIN)))
            == topology(normalise(offset(source, MARGIN)))
            and area(closed) >= 0.998 * area(source)
            and added(closed, source) <= FILLET * radius**2
        ):
            break
    if radius != RADII[0]:
        print(f"U+{names.get(name, 0):04X} {name}: radius {radius}")
    tt = TTGlyphPen(glyphs)
    for poly in closed:
        poly = poly[::-1]  # TrueType winds outer contours clockwise.
        tt.moveTo((round(poly[0][0] / SCALE), round(poly[0][1] / SCALE)))
        last = None
        for x, y in poly[1:]:
            pt = (round(x / SCALE), round(y / SCALE))
            if pt != last:
                tt.lineTo(pt)
                last = pt
        tt.closePath()
    glyph = tt.glyph()
    glyph.recalcBounds(glyf)
    glyf[name] = glyph
    font["hmtx"][name] = (font["hmtx"][name][0], glyph.xMin)
font.save(out)
