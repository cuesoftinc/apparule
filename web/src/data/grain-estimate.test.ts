import { describe, expect, it } from "vitest";
import {
  GRAIN_GAIN,
  GRAIN_TILE,
  grainTileData,
} from "@/components/home/walker-paint";
import {
  BLUR_RADIUS,
  CLEAN_BIAS,
  boxBlur,
  cleanNoiseSigma,
  erode,
  luma,
} from "./grain-estimate";

const SIDE = 160;

/** Seeded Gaussian generator (Box-Muller over mulberry32). */
function gaussian(seed: number): () => number {
  let t = seed >>> 0;
  const uniform = () => {
    t = (t + 0x6d2b79f5) >>> 0;
    let r = Math.imul(t ^ (t >>> 15), t | 1);
    r ^= r + Math.imul(r ^ (r >>> 7), r | 61);
    return ((r ^ (r >>> 14)) >>> 0) / 4294967296;
  };
  return () =>
    Math.sqrt(-2 * Math.log(1 - uniform())) * Math.cos(2 * Math.PI * uniform());
}

/** A SIDE by SIDE luma field: `base` plus Gaussian noise of `sigma`, optionally rounded to 8-bit levels as a screenshot is. */
function field(
  base: (x: number, y: number) => number,
  sigma: number,
  quantise: boolean,
  seed = 11,
): Float32Array {
  const next = gaussian(seed);
  const out = new Float32Array(SIDE * SIDE);
  for (let y = 0; y < SIDE; y++) {
    for (let x = 0; x < SIDE; x++) {
      const v = base(x, y) + sigma * next();
      out[y * SIDE + x] = quantise
        ? Math.round(Math.min(255, Math.max(0, v)))
        : v;
    }
  }
  return out;
}

const everywhere = (): Uint8Array =>
  erode(new Uint8Array(SIDE * SIDE).fill(1), SIDE, SIDE, BLUR_RADIUS + 1);

const read = (lum: Float32Array, mask = everywhere()) =>
  cleanNoiseSigma(lum, SIDE, SIDE, mask).sigma;

describe("grain estimate on synthetic noise of known strength", () => {
  it.each([0.4, 1, 2, 3.5])(
    "reads Gaussian noise of sigma %f within 4% on a flat field",
    (sigma) => {
      const estimate = read(field(() => 120, sigma, false));
      expect(estimate / sigma).toBeGreaterThan(0.96);
      expect(estimate / sigma).toBeLessThan(1.04);
    },
  );

  it.each([1, 2, 3.5])(
    "reads sigma %f rounded to 8-bit levels as the noise plus the rounding's 1/12, within 4%",
    (sigma) => {
      const expected = Math.sqrt(sigma ** 2 + 1 / 12);
      const estimate = read(field(() => 120, sigma, true));
      expect(estimate / expected).toBeGreaterThan(0.96);
      expect(estimate / expected).toBeLessThan(1.04);
    },
  );

  it("reads 0.4 level of rounded noise low, by under 25%: the floor of what it can tell", () => {
    const expected = Math.sqrt(0.4 ** 2 + 1 / 12);
    const estimate = read(field(() => 120, 0.4, true));
    expect(estimate / expected).toBeGreaterThan(0.75);
    expect(estimate / expected).toBeLessThan(1);
  });

  it("is not moved by a gradient or by an edge", () => {
    const sigma = 2;
    const ramp = read(field((x) => x * 1.5, sigma, true));
    const edge = read(field((x) => (x < 80 ? 60 : 200), sigma, true));
    for (const estimate of [ramp, edge]) {
      expect(estimate / sigma).toBeGreaterThan(0.93);
      expect(estimate / sigma).toBeLessThan(1.07);
    }
  });

  it("reads the grain under a texture: 70% of the field carries a weave of 8 levels, the quiet 30% reads its noise", () => {
    const sigma = 1.5;
    const weave = (x: number, y: number) =>
      x >= 56 ? 120 + 8 * (((x >> 1) + (y >> 1)) % 2 ? 1 : -1) : 120;
    const lum = field(weave, sigma, true);
    const estimate = read(lum);
    const expected = Math.sqrt(sigma ** 2 + 1 / 12);
    expect(estimate / expected).toBeGreaterThan(0.93);
    expect(estimate / expected).toBeLessThan(1.07);
    // the mean over the whole field reads the weave, several times the grain
    const blur = boxBlur(lum, SIDE, SIDE);
    let total = 0;
    let count = 0;
    for (let y = 4; y < SIDE - 4; y++) {
      for (let x = 4; x < SIDE - 4; x++) {
        total += (lum[y * SIDE + x] - blur[y * SIDE + x]) ** 2;
        count += 1;
      }
    }
    expect(Math.sqrt(total / count)).toBeGreaterThan(3 * expected);
  });

  it("ranks noise strengths in order, reads a flat field as zero and an empty or small mask as nothing", () => {
    const flat = read(field(() => 120, 0, true));
    expect(flat).toBe(0);
    const levels = [0.5, 1, 2, 3].map((s) => read(field(() => 120, s, true)));
    for (let i = 1; i < levels.length; i++) {
      expect(levels[i]).toBeGreaterThan(levels[i - 1]);
    }
    const noisy = field(() => 120, 3, true);
    expect(read(noisy, new Uint8Array(SIDE * SIDE))).toBeNaN();
    const small = new Uint8Array(SIDE * SIDE);
    for (let y = 36; y < 48; y++)
      for (let x = 36; x < 76; x++) small[y * SIDE + x] = 1;
    expect(cleanNoiseSigma(noisy, SIDE, SIDE, small).windows).toBe(5);
    expect(read(noisy, small)).toBeNaN();
  });

  it("states the bias it takes out: the cleanest tenth of Gaussian windows reads this share of sigma", () => {
    expect(CLEAN_BIAS).toBeGreaterThan(0.9);
    expect(CLEAN_BIAS).toBeLessThan(0.94);
  });

  it("blurs to the window mean, erodes a mask by its radius and weighs luma by WCAG", () => {
    const ramp = Float32Array.from({ length: 25 }, (_, i) => i);
    expect(boxBlur(ramp, 5, 5, 1)[12]).toBeCloseTo(12, 6);
    const eroded = erode(new Uint8Array(100).fill(1), 10, 10, 2);
    expect(eroded.reduce((a, b) => a + b, 0)).toBe(36);
    const rgb = Uint8Array.from([255, 255, 255, 0, 0, 0]);
    expect(luma(rgb, 2, 1, 3)[0]).toBeCloseTo(255, 4);
    expect(luma(rgb, 2, 1, 3)[1]).toBe(0);
  });
});

describe("the grain tile", () => {
  it("laid on a mid-grey at alpha A reads A times the gain, within 10%", () => {
    const tile = grainTileData();
    const base = 120;
    const mask = erode(
      new Uint8Array(GRAIN_TILE * GRAIN_TILE).fill(1),
      GRAIN_TILE,
      GRAIN_TILE,
      BLUR_RADIUS + 1,
    );
    for (const alpha of [0.05, 0.1, 0.15]) {
      const out = new Float32Array(GRAIN_TILE * GRAIN_TILE);
      for (let i = 0; i < out.length; i++) {
        const a = (tile[i * 4 + 3] / 255) * alpha;
        out[i] = Math.round(base * (1 - a) + tile[i * 4] * a);
      }
      const { sigma } = cleanNoiseSigma(out, GRAIN_TILE, GRAIN_TILE, mask);
      expect(sigma / (alpha * GRAIN_GAIN)).toBeGreaterThan(0.9);
      expect(sigma / (alpha * GRAIN_GAIN)).toBeLessThan(1.1);
    }
  });
});
