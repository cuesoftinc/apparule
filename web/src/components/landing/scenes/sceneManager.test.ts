import { describe, expect, it } from "vitest";
import { SCENE_WINDOWS, SMOOTHING_S, damp, sceneTime } from "./sceneManager";

// The scroll mapping of the See It First scenes (spec C85 §1.5, §1.8): scene
// time holds in the first and last 4% of the track and eases across the part
// of each scene that moves, then critically damped smoothing with a 100 ms
// time constant.
describe("scene scroll mapping", () => {
  const IDS = ["garment", "body", "runway"] as const;

  it("scene time holds in the first and last 4% and eases across each scene's window", () => {
    for (const id of IDS) {
      const [from, to] = SCENE_WINDOWS[id];
      expect(sceneTime(0, id)).toBe(from);
      expect(sceneTime(0.04, id)).toBe(from);
      expect(sceneTime(0.5, id)).toBeCloseTo((from + to) / 2, 10);
      expect(sceneTime(0.96, id)).toBe(to);
      expect(sceneTime(1, id)).toBe(to);
      const p = 0.25;
      const u = (p - 0.04) / 0.92;
      const eased = (u + u * u * (3 - 2 * u)) / 2;
      expect(sceneTime(p, id)).toBeCloseTo(from + (to - from) * eased, 10);
      // it only moves forward
      for (let q = 0.01; q <= 1; q += 0.01)
        expect(sceneTime(q, id)).toBeGreaterThanOrEqual(
          sceneTime(q - 0.01, id),
        );
    }
    // the garment's sketch holds before 0.19, its turn ends at 0.99; the body is laid out by 0.95
    expect(SCENE_WINDOWS).toEqual({
      garment: [0.19, 0.99],
      body: [0, 0.95],
      runway: [0, 1],
    });
  });

  it("every 10% of the track moves scene time on by at least 3% of its window", () => {
    let steps = 0;
    for (const id of IDS) {
      const [from, to] = SCENE_WINDOWS[id];
      for (let k = 0; k < 10; k += 1) {
        const a = sceneTime(k / 10, id);
        const b = sceneTime((k + 1) / 10, id);
        expect(
          (b - a) / (to - from),
          `${id} ${k * 10}% to ${(k + 1) * 10}%`,
        ).toBeGreaterThan(0.03);
        steps += 1;
      }
    }
    expect(steps).toBe(30);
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
