// Pure helpers of the scroll scenes: progress maths and the caption lookup.

export type SceneId = "body" | "garment" | "runway";

export const clamp01 = (x: number) => Math.min(1, Math.max(0, x));

/** 0 before `a`, 1 after `b`, linear between. */
export const segment = (p: number, a: number, b: number) =>
  clamp01((p - a) / (b - a));

export const smooth = (t: number) => t * t * (3 - 2 * t);

/** Eased 0..1 over [a, b] of the scene's progress. */
export const ease = (p: number, a: number, b: number) =>
  smooth(segment(p, a, b));

export const lerp = (a: number, b: number, t: number) => a + (b - a) * t;

/**
 * Scroll progress of a track holding a pinned stage: 0 when the stage reaches
 * its sticky line, 1 when the track's bottom reaches the stage's bottom.
 */
export function trackProgress(
  top: number,
  height: number,
  stageHeight: number,
  stickyTop: number,
): number {
  const travel = height - stageHeight;
  if (travel <= 0) return 1;
  return clamp01((stickyTop - top) / travel);
}
