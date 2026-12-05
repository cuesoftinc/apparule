import { join } from "node:path";
import sharp from "sharp";
import { describe, expect, it } from "vitest";
import {
  FASHION_EVENTS,
  WALKER_ANCHORS,
  WALKER_LOOKS,
  eventSlug,
} from "./fashion-events";

const STILLS = join(__dirname, "../../public/landing/fashion-weeks");
const SLUGS = FASHION_EVENTS.map((e) => eventSlug(e.name));
// Noise std (luminance levels) the clip already carries at display size, measured on her suit.
const OWN_NOISE = 0.3;
// A grain above this reads as dirt on a smooth garment.
const CAP = 2;
const FLOOR = 0.25;
const WINDOW = 12;

/** Immerkaer's fast noise estimate on one window: the mean absolute response of the 3x3 [1 -2 1; -2 4 -2; 1 -2 1] mask, which is 6 sigma for white noise and stays low on edges and gradients. */
function windowSigma(
  lum: Float32Array,
  width: number,
  x0: number,
  y0: number,
): number {
  let total = 0;
  let count = 0;
  for (let y = 1; y < WINDOW - 1; y++) {
    for (let x = 1; x < WINDOW - 1; x++) {
      const i = (y0 + y) * width + x0 + x;
      total += Math.abs(
        lum[i - width - 1] -
          2 * lum[i - width] +
          lum[i - width + 1] -
          2 * lum[i - 1] +
          4 * lum[i] -
          2 * lum[i + 1] +
          lum[i + width - 1] -
          2 * lum[i + width] +
          lum[i + width + 1],
      );
      count += 1;
    }
  }
  return (Math.sqrt(Math.PI / 2) * total) / (6 * count);
}

/** Film grain of a still: the 10th percentile of the window noise over the floor in front of her feet, the cleanest windows, so a floor's own texture does not pass for grain. */
async function stillGrain(slug: string): Promise<number> {
  const { data, info } = await sharp(join(STILLS, `${slug}-1280.webp`))
    .removeAlpha()
    .raw()
    .toBuffer({ resolveWithObject: true });
  const { width, height } = info;
  const lum = new Float32Array(width * height);
  for (let i = 0; i < width * height; i++) {
    lum[i] =
      0.2126 * data[i * 3] +
      0.7152 * data[i * 3 + 1] +
      0.0722 * data[i * 3 + 2];
  }
  const anchor = WALKER_ANCHORS[slug];
  const cx = Math.round((anchor.x / 100) * width);
  const fy = Math.round((anchor.feetY / 100) * height);
  const left = Math.max(0, cx - Math.round(width * 0.22));
  const right = Math.min(width - WINDOW, cx + Math.round(width * 0.22));
  const top = Math.min(height - WINDOW - 1, fy + 6);
  const bottom = Math.min(height - WINDOW, fy + Math.round(height * 0.1));
  const sigmas: number[] = [];
  for (let y = top; y <= bottom; y += WINDOW) {
    for (let x = left; x <= right; x += WINDOW) {
      sigmas.push(windowSigma(lum, width, x, y));
    }
  }
  sigmas.sort((a, b) => a - b);
  return sigmas[Math.floor(sigmas.length * 0.1)];
}

/** What the walker layer has to add so her noise matches the still's: the difference in quadrature with her own, capped, and nothing below the floor. */
function expectedGrain(measured: number): number {
  const added = Math.sqrt(Math.max(0, measured ** 2 - OWN_NOISE ** 2));
  const capped = Math.min(CAP, added);
  return capped < FLOOR ? 0 : capped;
}

describe("walker film grain", () => {
  it("matches the grain measured on each still's floor, to a tenth of a level", async () => {
    let measuredCount = 0;
    for (const slug of SLUGS) {
      const measured = await stillGrain(slug);
      measuredCount += 1;
      expect(
        Math.abs(WALKER_LOOKS[slug].grain - expectedGrain(measured)),
        `${slug} measured ${measured.toFixed(2)}`,
      ).toBeLessThanOrEqual(0.1);
    }
    expect(measuredCount).toBe(26);
  }, 60_000);

  it("measures real noise: a flat picture reads near zero and a speckled one does not", () => {
    const side = 36;
    const flat = new Float32Array(side * side).fill(120);
    expect(windowSigma(flat, side, 0, 0)).toBe(0);
    const speckle = new Float32Array(side * side);
    let seed = 7;
    for (let i = 0; i < speckle.length; i++) {
      seed = (seed * 1664525 + 1013904223) >>> 0;
      speckle[i] = 120 + ((seed / 4294967296) * 2 - 1) * 5.5;
    }
    // uniform noise of half-range 5.5 has a standard deviation of 3.2
    expect(windowSigma(speckle, side, 12, 12)).toBeGreaterThan(2.2);
    expect(windowSigma(speckle, side, 12, 12)).toBeLessThan(4.2);
    const ramp = new Float32Array(side * side);
    for (let i = 0; i < ramp.length; i++) ramp[i] = (i % side) * 3;
    expect(windowSigma(ramp, side, 12, 12)).toBeLessThan(0.01);
  });
});
