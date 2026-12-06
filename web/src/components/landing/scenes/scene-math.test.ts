import { describe, expect, it } from "vitest";
import { SCENES } from "../landing-content";
import { captionIndex, ease, segment, trackProgress } from "./scene-math";
import { maskOutline } from "./silhouette";

describe("scene progress", () => {
  it("is 0 before the track reaches the sticky line and 1 at its end", () => {
    expect(trackProgress(500, 2400, 800, 84)).toBe(0);
    expect(trackProgress(84, 2400, 800, 84)).toBe(0);
    expect(trackProgress(84 - (2400 - (800 - 84)), 2400, 800, 84)).toBe(1);
    expect(trackProgress(-3000, 2400, 800, 84)).toBe(1);
    expect(trackProgress(84 - 842, 2400, 800, 84)).toBeCloseTo(0.5, 2);
  });

  it("eases a segment and clamps outside it", () => {
    expect(segment(0.1, 0.2, 0.4)).toBe(0);
    expect(segment(0.5, 0.2, 0.4)).toBe(1);
    expect(ease(0.3, 0.2, 0.4)).toBeCloseTo(0.5, 5);
  });

  it("picks the last caption whose start has been reached", () => {
    const steps = [{ at: 0 }, { at: 0.3 }, { at: 0.7 }];
    expect(captionIndex(steps, 0)).toBe(0);
    expect(captionIndex(steps, 0.3)).toBe(1);
    expect(captionIndex(steps, 0.69)).toBe(1);
    expect(captionIndex(steps, 1)).toBe(2);
  });

  it("every scene starts at 0 with captions in order", () => {
    for (const scene of SCENES) {
      expect(scene.steps[0].at).toBe(0);
      const marks = scene.steps.map((s) => s.at);
      expect([...marks].sort((a, b) => a - b)).toEqual(marks);
      expect(Math.max(...marks)).toBeLessThan(1);
    }
  });
});

describe("silhouette walk", () => {
  it("walks the outer edge of a block back to its start", () => {
    const w = 6;
    const h = 5;
    const mask = new Uint8Array(w * h);
    for (let y = 1; y <= 3; y++)
      for (let x = 1; x <= 4; x++) mask[y * w + x] = 1;
    const loop = maskOutline(mask, w, h);
    expect(loop[0]).toEqual([1, 1]);
    // The 10 pixels on the rim of a 4 x 3 block.
    expect(new Set(loop.map(([x, y]) => `${x},${y}`)).size).toBe(10);
    for (const [x, y] of loop) expect(mask[y * w + x]).toBe(1);
  });

  it("returns nothing for an empty mask", () => {
    expect(maskOutline(new Uint8Array(9), 3, 3)).toEqual([]);
  });
});
