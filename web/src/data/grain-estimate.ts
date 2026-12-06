// Film-grain estimate shared by the unit tests and the rendered grain spec: the standard deviation, in luminance levels, of the fine noise in the quietest windows of a set of pixels.

/** Radius of the box blur the noise is taken against: a 5 by 5 window. */
export const BLUR_RADIUS = 2;
/** The high-pass of white noise keeps this share of its variance (the blur takes back the pixel's own share of the 5 by 5 mean). */
const KEPT = 1 - 1 / (2 * BLUR_RADIUS + 1) ** 2;

/** Luma (WCAG weights, on the encoded values) of an interleaved RGB or RGBA image. */
export function luma(
  data: ArrayLike<number>,
  width: number,
  height: number,
  channels: number,
): Float32Array {
  const out = new Float32Array(width * height);
  for (let i = 0; i < out.length; i++) {
    const k = i * channels;
    out[i] = 0.2126 * data[k] + 0.7152 * data[k + 1] + 0.0722 * data[k + 2];
  }
  return out;
}

/** Mean of the (2r+1) square window around every pixel, the window shrinking at the edges. */
export function boxBlur(
  src: Float32Array,
  width: number,
  height: number,
  radius = BLUR_RADIUS,
): Float32Array {
  const stride = width + 1;
  const sums = new Float64Array(stride * (height + 1));
  for (let y = 0; y < height; y++) {
    let row = 0;
    for (let x = 0; x < width; x++) {
      row += src[y * width + x];
      sums[(y + 1) * stride + x + 1] = sums[y * stride + x + 1] + row;
    }
  }
  const out = new Float32Array(width * height);
  for (let y = 0; y < height; y++) {
    for (let x = 0; x < width; x++) {
      const x0 = Math.max(0, x - radius);
      const x1 = Math.min(width, x + radius + 1);
      const y0 = Math.max(0, y - radius);
      const y1 = Math.min(height, y + radius + 1);
      out[y * width + x] =
        (sums[y1 * stride + x1] -
          sums[y0 * stride + x1] -
          sums[y1 * stride + x0] +
          sums[y0 * stride + x0]) /
        ((x1 - x0) * (y1 - y0));
    }
  }
  return out;
}

/** Whether every pixel within `radius` of (x, y) is in `mask`. */
export function erode(
  mask: Uint8Array,
  width: number,
  height: number,
  radius: number,
): Uint8Array {
  const out = new Uint8Array(width * height);
  for (let y = radius; y < height - radius; y++) {
    for (let x = radius; x < width - radius; x++) {
      let all = 1;
      for (let dy = -radius; dy <= radius && all; dy++) {
        for (let dx = -radius; dx <= radius; dx++) {
          if (!mask[(y + dy) * width + x + dx]) {
            all = 0;
            break;
          }
        }
      }
      out[y * width + x] = all;
    }
  }
  return out;
}

/** Side of the windows the cleanest-noise estimate is taken over, and the step between them. */
export const WINDOW = 12;
export const STRIDE = 6;
/** The share of windows, counted from the quietest, the estimate reads: the cleanest tenth, so a fabric weave or a floor's own grain in the other windows does not pass for film grain. */
export const CLEAN_QUANTILE = 0.1;
/** What the quantile of window estimates of pure Gaussian noise reads as a share of its sigma (measured on synthetic noise by src/data/grain-estimate.test.ts), taken back out. */
export const CLEAN_BIAS = 0.92;

export interface CleanNoise {
  /** Sigma of the quietest windows, in luminance levels; NaN with fewer than 8 windows. */
  sigma: number;
  windows: number;
}

/** Film grain on the masked pixels: the noise of the cleanest tenth of the 12 by 12 windows lying wholly inside the mask, each read as the root mean square of its pixels' deviation from their 5 by 5 neighbourhood mean (for the variance the blur takes back), the quantile's bias taken out. Texture only ever adds to a window, so the quietest windows are the grain. Read on 8-bit values it is within 4% from 1 level of noise up and reads about 17% low at 0.4 (src/data/grain-estimate.test.ts measures both). */
export function cleanNoiseSigma(
  lum: Float32Array,
  width: number,
  height: number,
  mask: Uint8Array,
): CleanNoise {
  const blur = boxBlur(lum, width, height);
  const stride = width + 1;
  const inside = new Int32Array(stride * (height + 1));
  for (let y = 0; y < height; y++) {
    let row = 0;
    for (let x = 0; x < width; x++) {
      row += mask[y * width + x];
      inside[(y + 1) * stride + x + 1] = inside[y * stride + x + 1] + row;
    }
  }
  const sigmas: number[] = [];
  for (let y0 = 0; y0 + WINDOW <= height; y0 += STRIDE) {
    for (let x0 = 0; x0 + WINDOW <= width; x0 += STRIDE) {
      const count =
        inside[(y0 + WINDOW) * stride + x0 + WINDOW] -
        inside[y0 * stride + x0 + WINDOW] -
        inside[(y0 + WINDOW) * stride + x0] +
        inside[y0 * stride + x0];
      if (count !== WINDOW * WINDOW) continue;
      let total = 0;
      for (let y = y0; y < y0 + WINDOW; y++) {
        for (let x = x0; x < x0 + WINDOW; x++) {
          total += (lum[y * width + x] - blur[y * width + x]) ** 2;
        }
      }
      sigmas.push(Math.sqrt(total / (WINDOW * WINDOW) / KEPT));
    }
  }
  if (sigmas.length < 8) return { sigma: Number.NaN, windows: sigmas.length };
  sigmas.sort((a, b) => a - b);
  const at = sigmas[Math.floor(sigmas.length * CLEAN_QUANTILE)];
  return { sigma: at / CLEAN_BIAS, windows: sigmas.length };
}
