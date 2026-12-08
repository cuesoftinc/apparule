import { describe, expect, it } from "vitest";
import { SMOOTHING_S, damp, sceneTime } from "./sceneManager";

// The scroll mapping of the See It First scenes (spec C85 §1.5): scene time
// is smoothstep(0.04, 0.96) of the track's progress, then critically damped
// smoothing with a 100 ms time constant.
describe("scene scroll mapping", () => {
  it("scene time holds in the first and last 4% and eases between", () => {
    expect(sceneTime(0)).toBe(0);
    expect(sceneTime(0.04)).toBe(0);
    expect(sceneTime(0.5)).toBeCloseTo(0.5, 10);
    expect(sceneTime(0.96)).toBe(1);
    expect(sceneTime(1)).toBe(1);
    const t = 0.25;
    const x = (t - 0.04) / 0.92;
    expect(sceneTime(t)).toBeCloseTo(x * x * (3 - 2 * x), 10);
  });

  it("every 10% of the track moves scene time on", () => {
    let steps = 0;
    for (let p = 0; p < 0.9 + 1e-9; p += 0.1) {
      const a = sceneTime(p);
      const b = sceneTime(p + 0.1);
      expect(
        b - a,
        `${p.toFixed(1)} to ${(p + 0.1).toFixed(1)}`,
      ).toBeGreaterThan(0.01);
      steps += 1;
    }
    expect(steps).toBe(10);
  });

  it("the smoothing is critically damped with a 100 ms time constant: no overshoot, no oscillation", () => {
    expect(SMOOTHING_S).toBe(0.1);
    // from rest at 0 toward 1, in 60 fps steps
    let state = { current: 0, velocity: 0 };
    const seen: number[] = [];
    for (let i = 0; i < 60; i += 1) {
      state = damp(state.current, state.velocity, 1, 1 / 60);
      seen.push(state.current);
    }
    for (let i = 1; i < seen.length; i += 1)
      expect(seen[i]).toBeGreaterThanOrEqual(seen[i - 1]);
    expect(Math.max(...seen)).toBeLessThanOrEqual(1);
    // one time constant in: x = 1 − (1 + t/τ)e^(−t/τ), whatever the step
    let fine = { current: 0, velocity: 0 };
    for (let i = 0; i < 6; i += 1)
      fine = damp(fine.current, fine.velocity, 1, 1 / 60);
    const coarse = damp(0, 0, 1, 0.1);
    const exact = 1 - 2 * Math.exp(-1);
    expect(fine.current).toBeCloseTo(exact, 9);
    expect(coarse.current).toBeCloseTo(exact, 9);
    // settled within a second
    expect(seen.at(-1)).toBeGreaterThan(0.999);
  });

  it("a step of no time changes nothing", () => {
    const still = damp(0.3, 0.2, 0.8, 0);
    expect(still.current).toBeCloseTo(0.3, 12);
    expect(still.velocity).toBeCloseTo(0.2, 12);
  });
});
