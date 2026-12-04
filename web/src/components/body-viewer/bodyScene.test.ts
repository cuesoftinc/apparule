import { describe, expect, it } from "vitest";
import { cameraPose, VIEW_AZIMUTH } from "./bodyScene";

describe("cameraPose", () => {
  it("looks at the body centre from front, side and back", () => {
    const front = cameraPose("front", 1.7, 30, 1);
    const side = cameraPose("side", 1.7, 30, 1);
    const back = cameraPose("back", 1.7, 30, 1);
    expect(front.target).toEqual([0, 0.85, 0]);
    expect(front.position[2]).toBeGreaterThan(0);
    expect(Math.abs(front.position[0])).toBeLessThan(1e-9);
    expect(side.position[0]).toBeGreaterThan(0);
    expect(Math.abs(side.position[2])).toBeLessThan(1e-9);
    expect(back.position[2]).toBeLessThan(0);
  });

  it("keeps the same distance across presets", () => {
    const d = (v: "front" | "side" | "back") => {
      const p = cameraPose(v, 1.7, 30, 0.8).position;
      return Math.hypot(p[0], p[2]);
    };
    expect(d("side")).toBeCloseTo(d("front"), 9);
    expect(d("back")).toBeCloseTo(d("front"), 9);
  });

  it("backs off further in a narrow portrait container", () => {
    const wide = cameraPose("front", 1.7, 30, 1.5).position[2];
    const narrow = cameraPose("front", 1.7, 30, 0.3).position[2];
    expect(narrow).toBeGreaterThan(wide);
  });

  it("scales with body height", () => {
    const tall = cameraPose("front", 2.0, 30, 1.5).position[2];
    const short = cameraPose("front", 1.5, 30, 1.5).position[2];
    expect(tall).toBeGreaterThan(short);
  });

  it("defines three preset azimuths", () => {
    expect(Object.keys(VIEW_AZIMUTH).sort()).toEqual(["back", "front", "side"]);
  });
});
