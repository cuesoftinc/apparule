import { describe, expect, it } from "vitest";
import { torsoLevels } from "./torso-rings";

// A torso 1.72 m tall: widest at the seat (0.83 m), narrowest at the waist (1.1 m), fullest in front at the bust (1.25 m).
const bump = (y: number, at: number, width: number) =>
  Math.exp(-(((y - at) / width) ** 2));
const band = (y: number) => ({
  xmax: 0.14 + 0.06 * bump(y, 0.83, 0.2) + 0.03 * bump(y, 1.25, 0.1),
  zmin: -0.09 - 0.03 * bump(y, 0.83, 0.2),
  zmax: 0.09 + 0.05 * bump(y, 1.25, 0.08),
});

describe("torsoLevels", () => {
  it("puts each ring at its landmark on the mesh, not at a template height", () => {
    const levels = torsoLevels(band, 1.72);
    expect(levels.chest).toBeCloseTo(1.25, 1);
    expect(levels.waist).toBeCloseTo(1.1, 1);
    expect(levels.hip).toBeCloseTo(0.83, 1);
  });
});
