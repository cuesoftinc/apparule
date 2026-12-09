import { describe, expect, it } from "vitest";
import {
  GLYPH_MIN_DIFF,
  glyphPixels,
  reportGlyphs,
  strayPixels,
  type GlyphBox,
  type RawImage,
} from "./glyph-contrast";

function flat(width: number, height: number, value: number): RawImage {
  return {
    data: new Uint8Array(width * height * 3).fill(value),
    width,
    height,
    channels: 3,
  };
}

function paint(image: RawImage, x: number, y: number, value: number) {
  const k = (y * image.width + x) * image.channels;
  image.data.fill(value, k, k + 3);
}

const BOX: GlyphBox = { kind: "date", x: 2, y: 2, w: 8, h: 4 };

describe("glyph pixels", () => {
  it("finds the pixels the text changes, in white or in black, and only inside the boxes", () => {
    const hidden = flat(16, 8, 120);
    const shown = flat(16, 8, 120);
    const black = flat(16, 8, 120);
    paint(shown, 3, 3, 250);
    paint(black, 3, 3, 0);
    // the text is white on a white floor: only the black pass changes it
    paint(hidden, 5, 4, 255);
    paint(shown, 5, 4, 255);
    paint(black, 5, 4, 10);
    // a pixel that moved outside the box
    paint(shown, 14, 6, 0);
    const found = glyphPixels(shown, black, hidden, [BOX]);
    expect(found.map((p) => [p.x, p.y])).toEqual([
      [3, 3],
      [5, 4],
    ]);
    expect(found[1].bg).toEqual([255, 255, 255]);
    expect(strayPixels(shown, black, hidden, [BOX])).toBe(1);
  });

  it("ignores changes under the level a re-encode could make", () => {
    const hidden = flat(16, 8, 120);
    const shown = flat(16, 8, 120);
    paint(shown, 3, 3, 120 + GLYPH_MIN_DIFF - 1);
    expect(glyphPixels(shown, hidden, hidden, [BOX])).toEqual([]);
    paint(shown, 3, 3, 120 + GLYPH_MIN_DIFF);
    expect(glyphPixels(shown, hidden, hidden, [BOX])).toHaveLength(1);
  });
});

describe("glyph report", () => {
  const ground = (kind: "name" | "date", value: number) => ({
    kind,
    ground: [value, value, value] as const,
  });

  it("holds the date line to 4.5 and the name to 3 on every pixel", () => {
    const good = [
      ...Array.from({ length: 1000 }, () => ground("date", 40)),
      ...Array.from({ length: 300 }, () => ground("name", 90)),
    ];
    const report = reportGlyphs(good);
    expect(report.ok).toBe(true);
    expect(report.date.pixels).toBe(1000);
    expect(report.name.pixels).toBe(300);
  });

  it("fails on one bright date pixel in 1000 and on one bright name pixel", () => {
    const dates = (bright: number) => [
      ...Array.from({ length: 1000 - bright }, () => ground("date", 40)),
      ...Array.from({ length: bright }, () => ground("date", 200)),
    ];
    const names = [ground("name", 90)];
    expect(reportGlyphs([...dates(0), ...names]).ok).toBe(true);
    expect(reportGlyphs([...dates(1), ...names]).ok).toBe(false);
    expect(reportGlyphs([...dates(6), ...names]).ok).toBe(false);
    expect(
      reportGlyphs([...dates(0), ground("name", 90), ground("name", 190)]).ok,
    ).toBe(false);
  });

  it("scores the date line at its 88% alpha and is never ok with a kind unread", () => {
    // white at 88% over grey 130 is lighter than 130 by less than white would be
    const date = reportGlyphs([ground("date", 130), ground("name", 130)]);
    expect(date.date.min).toBeLessThan(date.name.min);
    expect(reportGlyphs([ground("date", 0)]).ok).toBe(false);
    expect(reportGlyphs([ground("name", 0)]).ok).toBe(false);
    expect(reportGlyphs([]).ok).toBe(false);
  });
});
