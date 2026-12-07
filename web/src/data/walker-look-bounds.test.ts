import { describe, expect, it } from "vitest";
import {
  CAST_GAP,
  DARK_RING_MAX,
  GRAIN_CLEAN_GAP,
  castMatches,
  grainMatches,
  lightMatches,
  ringMatches,
} from "./walker-look-bounds";

describe("grainMatches", () => {
  it("holds a grained picture to the 0.8 to 1.25 ratio", () => {
    expect(grainMatches(3, 3)).toBe(true);
    expect(grainMatches(2.41, 3)).toBe(true);
    expect(grainMatches(3.74, 3)).toBe(true);
    expect(grainMatches(2.39, 3)).toBe(false);
    expect(grainMatches(3.76, 3)).toBe(false);
    expect(grainMatches(2, 3)).toBe(false);
  });

  it("reads a clean picture by the gap in levels, never above its quarter", () => {
    expect(grainMatches(0.45, 0.61)).toBe(true);
    expect(grainMatches(0.61 - GRAIN_CLEAN_GAP, 0.61)).toBe(true);
    expect(grainMatches(0.35, 0.61)).toBe(false);
    expect(grainMatches(0.9, 0.61)).toBe(false);
  });

  it("gives the clean-picture gap no say once the picture is a level or louder", () => {
    expect(grainMatches(1.2, 1.8)).toBe(false);
    expect(grainMatches(2.9, 3)).toBe(true);
  });

  it("fails on nothing read", () => {
    expect(grainMatches(0, 0)).toBe(false);
    expect(grainMatches(Number.NaN, 1)).toBe(false);
  });
});

describe("lightMatches and castMatches", () => {
  it("are 0.9 to 1.5 of luminance and a quarter of cast", () => {
    expect(lightMatches(1.2)).toBe(true);
    expect(lightMatches(1.5)).toBe(true);
    expect(lightMatches(0.9)).toBe(true);
    expect(lightMatches(1.51)).toBe(false);
    expect(lightMatches(0.89)).toBe(false);
    expect(lightMatches(Number.NaN)).toBe(false);
    expect(castMatches(CAST_GAP)).toBe(true);
    expect(castMatches(CAST_GAP + 0.01)).toBe(false);
    expect(castMatches(Number.NaN)).toBe(false);
  });
});

describe("ringMatches", () => {
  it("allows two in a hundred edge pixels darker than their neighbours, and nothing unread", () => {
    expect(ringMatches(0)).toBe(true);
    expect(ringMatches(DARK_RING_MAX)).toBe(true);
    expect(ringMatches(DARK_RING_MAX + 0.001)).toBe(false);
    expect(ringMatches(0.146)).toBe(false);
    expect(ringMatches(Number.NaN)).toBe(false);
    expect(ringMatches(-0.1)).toBe(false);
  });
});
