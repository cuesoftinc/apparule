// White text on the slideshow's pictures: the pill strengths the stage uses and the contrast helpers (the caption scrim's own strengths are per event in caption-scrim.ts).
import type { Rgb } from "./fashion-events";

/** Strength (percent) of the filled pills behind the counter and the Illustration label. */
export const META_PILL_PERCENT = 65;
/** Sub-line (location and dates) white at 88%, the Figma value; the name is white at 100%. */
export const SUBLINE_WHITE_ALPHA = 0.88;

/** Overlay colour (--ap-scrim) in Light and Dark. */
export const SCRIM_LIGHT: Rgb = [30, 36, 51];
export const SCRIM_DARK: Rgb = [14, 18, 32];

function channel(value: number): number {
  const v = value / 255;
  return v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4;
}

/** WCAG relative luminance of an sRGB colour (0 to 255 per channel). */
export function luminance(color: Rgb): number {
  return (
    0.2126 * channel(color[0]) +
    0.7152 * channel(color[1]) +
    0.0722 * channel(color[2])
  );
}

/** `top` laid over `bottom` at `alpha`. */
export function over(top: Rgb, bottom: Rgb, alpha: number): Rgb {
  return [
    top[0] * alpha + bottom[0] * (1 - alpha),
    top[1] * alpha + bottom[1] * (1 - alpha),
    top[2] * alpha + bottom[2] * (1 - alpha),
  ];
}

export function contrastRatio(a: Rgb, b: Rgb): number {
  const [hi, lo] = [luminance(a), luminance(b)].sort((x, y) => y - x);
  return (hi + 0.05) / (lo + 0.05);
}

const WHITE: Rgb = [255, 255, 255];

/** WCAG contrast of white text at `textAlpha` over the pixel the scrim at `scrimAlpha` leaves of `background`: the text colour is laid over that pixel, then the ratio of the two luminances is taken. */
export function whiteTextContrast(
  background: Rgb,
  scrim: Rgb,
  scrimAlpha: number,
  textAlpha = 1,
): number {
  const ground = over(scrim, background, scrimAlpha);
  return contrastRatio(over(WHITE, ground, textAlpha), ground);
}
