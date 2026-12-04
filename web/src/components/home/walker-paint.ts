// Draws the walker's current video frame onto a canvas lit by the venue: a key
// light across the figure, a rim on its lit edge for night and dusk, and a
// mirrored copy for the reflection on glossy runways. Everything is drawn from
// the same frame in the same call, so the layers never fall out of step with
// the scrubbed time, and the key light and rim are drawn source-atop so they
// only ever land on the walker.
import type { Rgb, WalkerLook } from "@/data/fashion-events";
import { WALKER_FEET } from "@/data/walker-feet";

type Ctx = CanvasRenderingContext2D;

/** Canvas pixel size of the walker clip. */
export const WALKER_W = 1080;
export const WALKER_H = 1920;
// The rim is cut at a quarter of the size, which also softens it.
const RIM_DIV = 4;
const RIM_SHIFT = 2;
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

export interface WalkerSurface {
  main: Ctx;
  reflection: Ctx | null;
  rim: { a: Ctx; b: Ctx; width: number; height: number } | null;
}

function rgba(color: Rgb, alpha: number): string {
  return `rgba(${color[0]},${color[1]},${color[2]},${Math.max(0, Math.min(1, alpha)).toFixed(3)})`;
}

function offscreen(width: number, height: number): Ctx | null {
  const canvas = document.createElement("canvas");
  canvas.width = width;
  canvas.height = height;
  return canvas.getContext("2d");
}

/** 2D contexts for the walker canvas and its reflection, or null where canvas is unavailable. */
export function createSurface(
  main: HTMLCanvasElement,
  reflection: HTMLCanvasElement | null,
): WalkerSurface | null {
  const ctx = main.getContext("2d", { willReadFrequently: false });
  if (!ctx) return null;
  const rw = Math.round(main.width / RIM_DIV);
  const rh = Math.round(main.height / RIM_DIV);
  const a = offscreen(rw, rh);
  const b = offscreen(rw, rh);
  return {
    main: ctx,
    reflection: reflection ? reflection.getContext("2d") : null,
    rim: a && b ? { a, b, width: rw, height: rh } : null,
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

/** Edge of the figure that faces the light: the clip minus itself shifted inwards, tinted. */
function rimLayer(
  rim: NonNullable<WalkerSurface["rim"]>,
  video: HTMLVideoElement,
  look: WalkerLook,
): boolean {
  if (!look.rim) return false;
  const { a, b, width, height } = rim;
  const shifts =
    look.rim.sides === "left"
      ? [RIM_SHIFT]
      : look.rim.sides === "right"
        ? [-RIM_SHIFT]
        : [RIM_SHIFT, -RIM_SHIFT];
  a.globalCompositeOperation = "source-over";
  a.globalAlpha = 1;
  a.clearRect(0, 0, width, height);
  a.drawImage(video, shifts[0], 0, width, height);
  for (const shift of shifts.slice(1)) {
    a.globalCompositeOperation = "destination-in";
    a.drawImage(video, shift, 0, width, height);
  }
  b.globalCompositeOperation = "source-over";
  b.globalAlpha = 1;
  b.clearRect(0, 0, width, height);
  b.drawImage(video, 0, 0, width, height);
  b.globalCompositeOperation = "destination-out";
  b.drawImage(a.canvas, 0, 0);
  b.globalCompositeOperation = "source-in";
  b.fillStyle = rgba(look.rim.color, 1);
  b.fillRect(0, 0, width, height);
  return true;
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

export interface PaintResult {
  /** The canvas shows the figure and can replace the video. */
  drawn: boolean;
  /** Reflection strength for this frame, 0 to 1. */
  gloss: number;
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
    if (
      look.rim &&
      w > 0 &&
      surface.rim &&
      rimLayer(surface.rim, video, look)
    ) {
      ctx.globalAlpha = look.rim.strength * w;
      ctx.drawImage(surface.rim.b.canvas, 0, 0, width, height);
    }
  }
  ctx.globalAlpha = 1;
  ctx.globalCompositeOperation = "source-over";

  const reflection = surface.reflection;
  if (reflection) {
    reflection.globalCompositeOperation = "source-over";
    reflection.clearRect(0, 0, width, height);
    if (gloss > 0.01) reflection.drawImage(ctx.canvas, 0, 0, width, height);
  }
  return { drawn: true, gloss };
}
