// Contrast of the stage caption's text measured on glyph pixels: the pixels of a render that change when the text is shown or hidden, scored against the background under each one.
import type { Rgb } from "./fashion-events";
import { SUBLINE_WHITE_ALPHA, whiteTextContrast } from "./fashion-legibility";

export type GlyphKind = "name" | "date";

/** Contrast the date line (17 to 21 px) must hold on 99.5% of its glyph pixels. */
export const DATE_MIN_CONTRAST = 4.5;
export const DATE_PIXEL_SHARE = 0.995;
/** Contrast the name (large bold) must hold on every glyph pixel. */
export const NAME_MIN_CONTRAST = 3;
/** A pixel is a glyph pixel when any channel differs by this many levels between the text shown and hidden. */
export const GLYPH_MIN_DIFF = 6;
/** Pixels around each text box that may change; the rest of the picture must not. */
export const BOX_PAD = 2;

export interface RawImage {
  data: Uint8Array;
  width: number;
  height: number;
  channels: number;
}

export interface GlyphBox {
  kind: GlyphKind;
  x: number;
  y: number;
  w: number;
  h: number;
}

export interface GlyphPixel {
  kind: GlyphKind;
  x: number;
  y: number;
  /** Background under the glyph pixel: the render with the text hidden. */
  bg: Rgb;
}

function at(image: RawImage, x: number, y: number): [number, number, number] {
  const k = (y * image.width + x) * image.channels;
  return [image.data[k], image.data[k + 1], image.data[k + 2]];
}

function maxDiff(a: RawImage, b: RawImage, x: number, y: number): number {
  const p = at(a, x, y);
  const q = at(b, x, y);
  return Math.max(
    Math.abs(p[0] - q[0]),
    Math.abs(p[1] - q[1]),
    Math.abs(p[2] - q[2]),
  );
}

function inside(box: GlyphBox, x: number, y: number, pad: number): boolean {
  return (
    x >= Math.floor(box.x) - pad &&
    x < Math.ceil(box.x + box.w) + pad &&
    y >= Math.floor(box.y) - pad &&
    y < Math.ceil(box.y + box.h) + pad
  );
}

/** The glyph pixels of the boxes. The text is rendered three times over the same picture: white (`shown`), black (`black`) and not at all (`hidden`); a pixel is a glyph pixel when white or black text changes it, so white text on a white floor, which leaves it unchanged, is still found by the black pass. */
export function glyphPixels(
  shown: RawImage,
  black: RawImage,
  hidden: RawImage,
  boxes: readonly GlyphBox[],
): GlyphPixel[] {
  const out: GlyphPixel[] = [];
  const seen = new Set<number>();
  for (const box of boxes) {
    for (
      let y = Math.max(0, Math.floor(box.y));
      y < Math.min(hidden.height, Math.ceil(box.y + box.h));
      y++
    ) {
      for (
        let x = Math.max(0, Math.floor(box.x));
        x < Math.min(hidden.width, Math.ceil(box.x + box.w));
        x++
      ) {
        const key = y * hidden.width + x;
        if (seen.has(key)) continue;
        if (
          Math.max(maxDiff(shown, hidden, x, y), maxDiff(black, hidden, x, y)) <
          GLYPH_MIN_DIFF
        ) {
          continue;
        }
        seen.add(key);
        out.push({ kind: box.kind, x, y, bg: at(hidden, x, y) });
      }
    }
  }
  return out;
}

/** Pixels outside the boxes that the text changed: a render that moved under the text (a repaint, a video frame) cannot be scored. */
export function strayPixels(
  shown: RawImage,
  black: RawImage,
  hidden: RawImage,
  boxes: readonly GlyphBox[],
): number {
  let stray = 0;
  for (let y = 0; y < hidden.height; y++) {
    for (let x = 0; x < hidden.width; x++) {
      if (boxes.some((box) => inside(box, x, y, BOX_PAD))) continue;
      if (
        Math.max(maxDiff(shown, hidden, x, y), maxDiff(black, hidden, x, y)) >=
        GLYPH_MIN_DIFF
      ) {
        stray += 1;
      }
    }
  }
  return stray;
}

export interface GlyphScore {
  pixels: number;
  /** Lowest contrast of any pixel. */
  min: number;
  /** Pixels under the bar. */
  below: number;
  /** Share of pixels at or over the bar. */
  held: number;
}

export interface GlyphReport {
  name: GlyphScore;
  date: GlyphScore;
  /** Both bars met. */
  ok: boolean;
}

function score(ratios: number[], bar: number): GlyphScore {
  const below = ratios.filter((r) => r < bar).length;
  return {
    pixels: ratios.length,
    min: ratios.length ? Math.min(...ratios) : 0,
    below,
    held: ratios.length ? 1 - below / ratios.length : 0,
  };
}

/** Contrast of the text colour (white; the date line at its 88% alpha) against `ground` for each glyph pixel, scored against the bars. A report with no pixels of a kind is not ok. */
export function reportGlyphs(
  pixels: readonly { kind: GlyphKind; ground: Rgb }[],
): GlyphReport {
  const names: number[] = [];
  const dates: number[] = [];
  for (const { kind, ground } of pixels) {
    const ratio = whiteTextContrast(
      ground,
      ground,
      0,
      kind === "name" ? 1 : SUBLINE_WHITE_ALPHA,
    );
    (kind === "name" ? names : dates).push(ratio);
  }
  const name = score(names, NAME_MIN_CONTRAST);
  const date = score(dates, DATE_MIN_CONTRAST);
  return {
    name,
    date,
    ok:
      name.pixels > 0 &&
      date.pixels > 0 &&
      name.below === 0 &&
      date.held >= DATE_PIXEL_SHARE,
  };
}
