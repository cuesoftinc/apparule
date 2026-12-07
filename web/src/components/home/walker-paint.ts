// Draws the walker's current video frame onto a canvas lit by the venue: a key
// light across the figure, the venue picture's film grain, and a mirrored copy
// for the reflection on glossy runways. Everything is drawn from the same frame
// in the same call, so the layers never fall out of step with the scrubbed
// time, and the key light and the grain are drawn source-atop so they only ever
// land on the walker.
import type { Rgb, WalkerLook } from "@/data/fashion-events";
import { WALKER_FEET, WALKER_SOLES } from "@/data/walker-feet";

type Ctx = CanvasRenderingContext2D;

/** Canvas pixel size of the walker clip. */
export const WALKER_W = 1080;
export const WALKER_H = 1920;
// Film grain: a tile of seeded Gaussian noise, white where it is above zero and
// black where below, laid source-atop. Drawn at alpha A it moves a pixel of
// luminance p by A * |v| * (255 - p) / 3 up or A * |v| * p / 3 down; measured on
// screen (grain-eval at phone and desktop, torso pixels) the standard deviation
// is A * GRAIN_GAIN levels, so a look's `grain` is that standard deviation.
export const GRAIN_TILE = 128;
export const GRAIN_GAIN = 39;
const GRAIN_SEED = 0x9e3779b9;
// Subject extent in the clip: half width and half height as fractions of the canvas.
const HALF_W = 0.27;
const HALF_H = 0.43;
// Reflection canvas opacity at gloss 1.
export const REFLECTION_MAX = 0.34;

/** Where her feet are in the clip at `frac` (0 to 1) of a loop, as percents of the clip: lowest point `y`, centre of both feet `x`, centre of the lowest foot `lowX`. */
export function feetAt(frac: number): { y: number; x: number; lowX: number } {
  const index = Math.min(
    WALKER_FEET.length - 1,
    Math.max(0, Math.floor(frac * WALKER_FEET.length)),
  );
  const [y, x, lowX] = WALKER_FEET[index];
  return { y, x, lowX };
}

/** Ground shadow sizes, percent of the walker box (`w` of its width, `h` of its height) for the shadow as a whole, and percent of the shadow for the contact and occlusion ellipses; all are centred on the sole line. */
export const SHADOW_BOX = { w: 36, h: 4.6 } as const;
export const SHADOW_CONTACT_BOX = { w: 48, h: 36 } as const;
export const SHADOW_OCCLUSION_BOX = { w: 30, h: 22 } as const;
/** Contact ellipse opacity while her foot swings; it rises to 1 as the foot plants. */
export const CONTACT_FLOOR = 0.62;

/** Reflection mask, in the canvas's own (unmirrored) rows: it opens from the knees and holds to the lowest sole of the loop, so the mirror always meets the soles. */
export function reflectionMask(): string {
  const lowest = Math.max(...WALKER_SOLES.map((row) => row[0]));
  return `linear-gradient(to bottom, transparent 62%, rgb(0 0 0 / 0.9) ${lowest.toFixed(2)}%, transparent ${(lowest + 0.3).toFixed(2)}%)`;
}

function soleRow(frac: number): (typeof WALKER_SOLES)[number] {
  return WALKER_SOLES[
    Math.min(
      WALKER_SOLES.length - 1,
      Math.max(0, Math.floor(frac * WALKER_SOLES.length)),
    )
  ];
}

/** Where her soles are at `frac` of a loop, as a percent of the clip height: the lowest sole pixel of that frame, measured on the clip's alpha. */
export function soleAt(frac: number): number {
  return soleRow(frac)[0];
}

/** Where the lowest sole is across the clip at `frac` of a loop, as a percent of the clip width. */
export function soleXAt(frac: number): number {
  return soleRow(frac)[1];
}

// A step is planted for about half the loop; the flag is blurred over 5 frames
// (circular) so the contact ellipse firms up and eases off instead of jumping.
const PLANT_BLUR = 2;
const PLANTED = WALKER_SOLES.map((_, index) => {
  let sum = 0;
  for (let k = -PLANT_BLUR; k <= PLANT_BLUR; k++) {
    const at = (index + k + WALKER_SOLES.length) % WALKER_SOLES.length;
    sum += WALKER_SOLES[at][2];
  }
  return sum / (2 * PLANT_BLUR + 1);
});

/** How firmly a foot is planted at `frac` of a loop: 1 with a foot flat on the floor, 0 while she swings through, eased over 5 frames at each heel strike and toe off. */
export function plantedAt(frac: number): number {
  return PLANTED[
    Math.min(PLANTED.length - 1, Math.max(0, Math.floor(frac * PLANTED.length)))
  ];
}

export interface WalkerSurface {
  main: Ctx;
  reflection: Ctx | null;
  grain: CanvasPattern | null;
}

function rgba(color: Rgb, alpha: number): string {
  return `rgba(${color[0]},${color[1]},${color[2]},${Math.max(0, Math.min(1, alpha)).toFixed(3)})`;
}

function mulberry32(seed: number): () => number {
  let state = seed >>> 0;
  return () => {
    state = (state + 0x6d2b79f5) >>> 0;
    let t = state;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

/** The grain tile's RGBA bytes: seeded Gaussian noise (clipped at 3 sigma) as white above zero and black below, alpha |v| / 3, so the same tile comes out on every machine. */
export function grainTileData(): Uint8ClampedArray<ArrayBuffer> {
  const next = mulberry32(GRAIN_SEED);
  const data = new Uint8ClampedArray(
    new ArrayBuffer(GRAIN_TILE * GRAIN_TILE * 4),
  );
  for (let i = 0; i < GRAIN_TILE * GRAIN_TILE; i++) {
    const v = Math.max(
      -3,
      Math.min(
        3,
        Math.sqrt(-2 * Math.log(1 - next())) * Math.cos(2 * Math.PI * next()),
      ),
    );
    const level = v >= 0 ? 255 : 0;
    data[i * 4] = level;
    data[i * 4 + 1] = level;
    data[i * 4 + 2] = level;
    data[i * 4 + 3] = Math.round((Math.abs(v) / 3) * 255);
  }
  return data;
}

function grainPattern(ctx: Ctx): CanvasPattern | null {
  try {
    const tile = document.createElement("canvas");
    tile.width = GRAIN_TILE;
    tile.height = GRAIN_TILE;
    const tileCtx = tile.getContext("2d");
    if (!tileCtx) return null;
    tileCtx.putImageData(
      new ImageData(grainTileData(), GRAIN_TILE, GRAIN_TILE),
      0,
      0,
    );
    return ctx.createPattern(tile, "repeat");
  } catch {
    // grain is cosmetic: a browser without ImageData or patterns shows her without it
    return null;
  }
}

/** Backing size of the walker canvases for a box of `boxW` by `boxH` CSS px at `dpr`: one canvas pixel per screen pixel, never above the clip's own size, so the browser's downscale filter (which differs between engines and smooths film grain differently) never runs on the canvas. */
export function walkerCanvasSize(
  boxW: number,
  boxH: number,
  dpr: number,
): { width: number; height: number } {
  const scale = Math.max(1, dpr);
  return {
    width: Math.min(WALKER_W, Math.max(1, Math.round(boxW * scale))),
    height: Math.min(WALKER_H, Math.max(1, Math.round(boxH * scale))),
  };
}

/** 2D contexts for the walker canvas and its reflection, or null where canvas is unavailable. */
export function createSurface(
  main: HTMLCanvasElement,
  reflection: HTMLCanvasElement | null,
): WalkerSurface | null {
  const ctx = main.getContext("2d", { willReadFrequently: false });
  if (!ctx) return null;
  return {
    main: ctx,
    reflection: reflection ? reflection.getContext("2d") : null,
    grain: grainPattern(ctx),
  };
}

/** Key light across the figure: the lit side picks up `warm`, the far side `shade`. */
function keyLight(
  ctx: Ctx,
  width: number,
  height: number,
  look: WalkerLook,
  weight: number,
): void {
  const { angle, strength, warm, shade } = look.light;
  if (strength <= 0 || weight <= 0) return;
  const rad = (angle * Math.PI) / 180;
  const dx = Math.sin(rad);
  const dy = -Math.cos(rad);
  const radius = Math.abs(dx) * HALF_W * width + Math.abs(dy) * HALF_H * height;
  const cx = width / 2;
  const cy = height * 0.55;
  const gradient = ctx.createLinearGradient(
    cx + dx * radius,
    cy + dy * radius,
    cx - dx * radius,
    cy - dy * radius,
  );
  gradient.addColorStop(0, rgba(warm, strength * 0.7));
  gradient.addColorStop(0.5, rgba(warm, 0));
  gradient.addColorStop(1, rgba(shade, Math.min(0.42, strength * 2)));
  ctx.globalAlpha = weight;
  ctx.fillStyle = gradient;
  ctx.fillRect(0, 0, width, height);
}

/** Film grain over the figure: `sigma` levels of noise seen on screen, one grain cell being `cell` canvas pixels (the canvas pixels under one screen pixel), the tile shifted by a hash of `frame` so the grain changes with each frame of the clip as film's does. */
function filmGrain(
  ctx: Ctx,
  pattern: CanvasPattern,
  width: number,
  height: number,
  sigma: number,
  cell: number,
  frame: number,
): void {
  const alpha = Math.min(1, sigma / GRAIN_GAIN);
  if (alpha <= 0) return;
  const step = GRAIN_TILE * cell;
  const dx = ((Math.imul(frame + 1, 73856093) >>> 0) % GRAIN_TILE) * cell;
  const dy = ((Math.imul(frame + 1, 19349663) >>> 0) % GRAIN_TILE) * cell;
  ctx.save();
  ctx.globalAlpha = alpha;
  ctx.imageSmoothingEnabled = false;
  ctx.translate(dx - step, dy - step);
  ctx.scale(cell, cell);
  ctx.fillStyle = pattern;
  ctx.fillRect(
    0,
    0,
    (width + step) / cell + GRAIN_TILE,
    (height + step) / cell + GRAIN_TILE,
  );
  ctx.restore();
}

/** The figure sits in the first frame's centre column: a draw that leaves it empty did not take. */
function hasFigure(ctx: Ctx, width: number, height: number): boolean {
  try {
    const sample = ctx.getImageData(
      Math.round(width / 2) - 8,
      Math.round(height * 0.45),
      16,
      16,
    ).data;
    for (let i = 3; i < sample.length; i += 4) if (sample[i] > 0) return true;
    return false;
  } catch {
    return false;
  }
}

/** The clip's backdrop is transparent: all four corners of the drawn frame have no alpha. A frame decoded without its alpha plane (an engine that plays the HEVC clip but drops its alpha) is opaque there and would lay a solid slab over the runway. */
export function clipHasAlpha(ctx: Ctx, width: number, height: number): boolean {
  const patch = 8;
  try {
    for (const [x, y] of [
      [0, 0],
      [width - patch, 0],
      [0, height - patch],
      [width - patch, height - patch],
    ]) {
      const sample = ctx.getImageData(
        Math.max(0, x),
        Math.max(0, y),
        patch,
        patch,
      ).data;
      for (let i = 3; i < sample.length; i += 4)
        if (sample[i] > 8) return false;
    }
    return true;
  } catch {
    return false;
  }
}

export interface PaintResult {
  /** The canvas shows the figure and can replace the video. */
  drawn: boolean;
  /** Reflection strength for this frame, 0 to 1. */
  gloss: number;
}

/** How the film grain is laid: `cell` canvas pixels per screen pixel, the clip's frame number, and whether the stage is lg or wider (which picks the look's wide grain). */
export interface GrainSetting {
  cell: number;
  frame: number;
  wide?: boolean;
}

/** The look's grain, in levels, for a narrow or a wide stage. */
export function grainOf(look: WalkerLook, wide: boolean): number {
  return wide ? look.grainWide : look.grain;
}

/** Paints the current frame lit by the blend of `from` and `to` (`weight` 0 to 1 towards `to`). */
export function paintWalker(
  surface: WalkerSurface,
  video: HTMLVideoElement,
  from: WalkerLook,
  to: WalkerLook,
  weight: number,
  width = WALKER_W,
  height = WALKER_H,
  grain: GrainSetting = { cell: 1, frame: 0 },
): PaintResult {
  const gloss = from.gloss * (1 - weight) + to.gloss * weight;
  if (video.readyState < 2) return { drawn: false, gloss };
  const ctx = surface.main;
  ctx.globalCompositeOperation = "source-over";
  ctx.globalAlpha = 1;
  ctx.clearRect(0, 0, width, height);
  ctx.drawImage(video, 0, 0, width, height);
  if (!hasFigure(ctx, width, height)) return { drawn: false, gloss };

  ctx.globalCompositeOperation = "source-atop";
  for (const [look, w] of [
    [from, 1 - weight],
    [to, weight],
  ] as const) {
    keyLight(ctx, width, height, look, w);
  }
  ctx.globalAlpha = 1;
  const wide = grain.wide === true;
  const sigma = grainOf(from, wide) * (1 - weight) + grainOf(to, wide) * weight;
  if (surface.grain && sigma > 0) {
    filmGrain(
      ctx,
      surface.grain,
      width,
      height,
      sigma,
      Math.max(1, grain.cell),
      grain.frame,
    );
  }
  ctx.globalCompositeOperation = "source-over";

  const reflection = surface.reflection;
  if (reflection) {
    reflection.globalCompositeOperation = "source-over";
    reflection.clearRect(0, 0, width, height);
    if (gloss > 0.01) reflection.drawImage(ctx.canvas, 0, 0, width, height);
  }
  return { drawn: true, gloss };
}
