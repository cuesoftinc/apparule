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
 * Scroll progress of a tall track: 0 when its top reaches the sticky line,
 * 1 when its bottom reaches the bottom of the viewport.
 */
export function trackProgress(
  top: number,
  height: number,
  viewport: number,
  stickyTop: number,
): number {
  const travel = height - (viewport - stickyTop);
  if (travel <= 0) return 1;
  return clamp01((stickyTop - top) / travel);
}

/** Index of the caption that applies at `progress`: the last step whose `at` has been reached. */
export function captionIndex(
  steps: readonly { at: number }[],
  progress: number,
): number {
  let index = 0;
  steps.forEach((step, i) => {
    if (progress >= step.at) index = i;
  });
  return index;
}
