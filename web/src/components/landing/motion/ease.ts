// The app's one standard easing, cubic-bezier(0.2, 0, 0, 1), for what script
// animates (the counters); the stylesheet's `--ln-ease` is the same curve.
const X1 = 0.2;
const Y1 = 0;
const X2 = 0;
const Y2 = 1;

function bezier(t: number, a: number, b: number): number {
  const u = 1 - t;
  return 3 * u * u * t * a + 3 * u * t * t * b + t * t * t;
}

/** Eased progress for linear progress `t` in 0..1. */
export function standardEase(t: number): number {
  if (t <= 0) return 0;
  if (t >= 1) return 1;
  let lo = 0;
  let hi = 1;
  for (let i = 0; i < 24; i += 1) {
    const mid = (lo + hi) / 2;
    if (bezier(mid, X1, X2) < t) lo = mid;
    else hi = mid;
  }
  return bezier((lo + hi) / 2, Y1, Y2);
}
