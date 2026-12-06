// Measures how well the walker sits in her picture on a render: two shots of the stage, one with her and one with her layers hidden, and her alpha. Shared by e2e/walker-look.spec.ts and the script that fits the looks.
import {
  BLUR_RADIUS,
  boxBlur,
  cleanNoiseSigma,
  erode,
  luma,
} from "./grain-estimate";

/** Interleaved RGB. */
export interface Rgb8 {
  data: ArrayLike<number>;
  width: number;
  height: number;
}

export interface LookInput {
  /** The stage as shot with her. */
  withHer: Rgb8;
  /** The stage with her canvas, reflection, shadow and poster hidden. */
  without: Rgb8;
  /** Her canvas's alpha at screen size, and where its box sits in the shot. */
  alpha: Uint8Array;
  box: { left: number; top: number; width: number; height: number };
  /** Her sole line, percent of the box. */
  sole: number;
  /** The stage in the shot. */
  stage: { x: number; y: number; width: number; height: number };
}

export interface LookReading {
  /** Noise of her torso and of the ground round her, in levels, and the windows each rests on. */
  herSigma: number;
  roundSigma: number;
  herWindows: number;
  roundWindows: number;
  grainRatio: number;
  /** Her lit cloth's luminance over the lit surfaces round her, and the gap between their colour casts (log of red over blue). */
  lightRatio: number;
  castGap: number;
  /** Her lit cloth's cast minus the ground's, signed, and the colour of the lit ground (median channels of the plainer half of its brightest quarter). */
  castDiff: number;
  litGround: [number, number, number];
  /** Share of her partly clear edge pixels darker by 10 levels or more than both the solid pixel beside them and the picture behind (a dark halo). */
  darkRing: number;
}

/** The ground round her: from this far outside her outline to that far, in px. */
export const ROUND_FROM = 14;
export const ROUND_TO = 60;

function median(values: number[]): number {
  const sorted = Float64Array.from(values).sort();
  return sorted[Math.floor(sorted.length / 2)];
}

/** Pixels within `radius` of a pixel of `mask`. */
function reach(
  mask: Uint8Array,
  width: number,
  height: number,
  radius: number,
): Uint8Array {
  const spread = boxBlur(
    Float32Array.from(mask, (v) => (v ? 1 : 0)),
    width,
    height,
    radius,
  );
  return Uint8Array.from(spread, (v) => (v > 0 ? 1 : 0));
}

export function measureLook(input: LookInput): LookReading {
  const { withHer, without, box, stage } = input;
  const { width, height } = withHer;
  const er = BLUR_RADIUS + 1;
  const lumHer = luma(withHer.data, width, height, 3);
  const lumPic = luma(without.data, width, height, 3);
  const ox = Math.round(box.left);
  const oy = Math.round(box.top);
  // her alpha placed in the shot
  const alpha = new Uint8Array(width * height);
  for (let y = 0; y < box.height; y++) {
    for (let x = 0; x < box.width; x++) {
      const sx = ox + x;
      const sy = oy + y;
      if (sx >= 0 && sy >= 0 && sx < width && sy < height) {
        alpha[sy * width + sx] = input.alpha[y * box.width + x];
      }
    }
  }
  const touched = Uint8Array.from(alpha, (a) => (a > 3 ? 1 : 0));
  const solid = Uint8Array.from(alpha, (a) => (a >= 250 ? 1 : 0));
  const body = erode(solid, width, height, er);
  const near = reach(touched, width, height, ROUND_FROM);
  const far = reach(touched, width, height, ROUND_TO);
  const top = oy + Math.round(0.12 * box.height);
  const bottom = oy + Math.round(0.9 * box.height);
  const soleRow = oy + Math.round((input.sole / 100) * box.height);
  const aboveRow = oy + Math.round(0.1 * box.height);
  const smooth = boxBlur(lumPic, width, height, 4);
  const torso = new Uint8Array(width * height);
  const band = new Uint8Array(width * height);
  const herIdx: number[] = [];
  const roundIdx: number[] = [];
  for (let y = 0; y < height; y++) {
    const inStage = y >= stage.y && y < stage.y + stage.height;
    for (let x = 0; x < width; x++) {
      const k = y * width + x;
      if (body[k] && y >= top && y < bottom) {
        torso[k] = 1;
        herIdx.push(k);
      }
      if (
        inStage &&
        x >= stage.x &&
        x < stage.x + stage.width &&
        far[k] &&
        !near[k] &&
        y >= aboveRow &&
        y < soleRow &&
        smooth[k] > 14 &&
        smooth[k] < 242
      ) {
        band[k] = 1;
        roundIdx.push(k);
      }
    }
  }
  const her = cleanNoiseSigma(lumHer, width, height, torso);
  const round = cleanNoiseSigma(
    lumPic,
    width,
    height,
    erode(band, width, height, er),
  );

  const channel = (frame: Rgb8, k: number, c: number) => frame.data[k * 3 + c];
  const lit = (idx: number[], values: Float32Array, frame: Rgb8) => {
    const order = idx
      .map((k) => [values[k], k] as const)
      .sort((a, b) => a[0] - b[0]);
    const quarter = order
      .slice(Math.floor(order.length * 0.75))
      .map((e) => e[1]);
    // the cast is read off the plainer half of the lit quarter, so a pink carpet or a green leaf does not stand for the light
    const chroma = (k: number) =>
      Math.max(
        channel(frame, k, 0),
        channel(frame, k, 1),
        channel(frame, k, 2),
      ) -
      Math.min(
        channel(frame, k, 0),
        channel(frame, k, 1),
        channel(frame, k, 2),
      );
    const plain = [...quarter]
      .sort((a, b) => chroma(a) - chroma(b))
      .slice(0, Math.max(1, Math.floor(quarter.length / 2)));
    const rgb = [0, 1, 2].map((c) =>
      median(plain.map((k) => channel(frame, k, c))),
    );
    return {
      y: median(quarter.map((k) => values[k])),
      cast: Math.log(rgb[0] / rgb[2]),
      rgb: rgb as [number, number, number],
    };
  };
  const litHer = lit(herIdx, lumHer, withHer);
  const litRound = lit(roundIdx, lumPic, without);

  // her edge: the partly clear pixels, each against the nearest solid pixel of her within 4 px
  const reachDirs = [
    [1, 0],
    [-1, 0],
    [0, 1],
    [0, -1],
    [1, 1],
    [-1, -1],
    [1, -1],
    [-1, 1],
  ] as const;
  let ring = 0;
  let dark = 0;
  for (
    let y = Math.max(oy, 1);
    y < Math.min(oy + box.height, height - 1);
    y++
  ) {
    for (
      let x = Math.max(ox, 1);
      x < Math.min(ox + box.width, width - 1);
      x++
    ) {
      const k = y * width + x;
      if (!touched[k] || solid[k]) continue;
      let inside = -1;
      for (let r = 1; r <= 4 && inside < 0; r++) {
        for (const [dx, dy] of reachDirs) {
          const xx = x + dx * r;
          const yy = y + dy * r;
          if (xx < 0 || yy < 0 || xx >= width || yy >= height) continue;
          if (solid[yy * width + xx]) {
            inside = lumHer[yy * width + xx];
            break;
          }
        }
      }
      if (inside < 0) continue;
      ring += 1;
      if (lumHer[k] < Math.min(inside, lumPic[k]) - 10) dark += 1;
    }
  }

  return {
    herSigma: her.sigma,
    roundSigma: round.sigma,
    herWindows: her.windows,
    roundWindows: round.windows,
    grainRatio: her.sigma / round.sigma,
    lightRatio: litHer.y / litRound.y,
    castGap: Math.abs(litHer.cast - litRound.cast),
    castDiff: litHer.cast - litRound.cast,
    litGround: litRound.rgb,
    darkRing: ring ? dark / ring : 0,
  };
}
