"""Centres every Phosphor glyph's ink box on the em box, in place, so an icon
sits in the middle of the round disc or button that holds it. Run after
phosphor_round.py. The four chevrons keep their optical weight toward the
point. Needs fonttools.

  python3 tool/phosphor_center.py assets/fonts/PhosphorRound.ttf assets/fonts/PhosphorFill.ttf
"""
import sys

from fontTools.ttLib import TTFont

CHEVRONS = {0xE138, 0xE13A, 0xE136, 0xE13C}
CENTRE_X, CENTRE_Y = 512, 439

for path in sys.argv[1:]:
    font = TTFont(path)
    glyf = font["glyf"]
    for code, name in font.getBestCmap().items():
        glyph = glyf[name]
        if glyph.numberOfContours == 0 or glyph.isComposite():
            continue
        if code not in CHEVRONS:
            xs = [x for x, _ in glyph.coordinates]
            ys = [y for _, y in glyph.coordinates]
            glyph.coordinates.translate(
                (
                    round(CENTRE_X - (min(xs) + max(xs)) / 2),
                    round(CENTRE_Y - (min(ys) + max(ys)) / 2),
                )
            )
        glyph.recalcBounds(glyf)
        font["hmtx"][name] = (font["hmtx"][name][0], glyph.xMin)
    font.save(path)
