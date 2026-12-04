import { describe, expect, it, vi } from "vitest";
import { ShaderChunk } from "three";
import {
  cameraPose,
  DIRECT_DIFFUSE,
  figureTone,
  LIGHT_SKIN_LUMINANCE,
  sceneTheme,
  skinWrapChunk,
  THEME_LOOK,
  VIEW_AZIMUTH,
} from "./bodyScene";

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

describe("skinWrapChunk", () => {
  it("rewrites the installed three.js lighting chunk with the per-channel wrap", () => {
    const wrapped = skinWrapChunk(ShaderChunk.lights_physical_pars_fragment);
    expect(wrapped).not.toBeNull();
    expect(wrapped).toContain("vec3( 0.5, 0.22, 0.12 )");
    expect(wrapped).not.toContain(DIRECT_DIFFUSE);
  });

  it("leaves a chunk it does not recognise alone", () => {
    expect(skinWrapChunk("void main() {}")).toBeNull();
  });
});

describe("figureTone", () => {
  it("reads the exported skin luminance", () => {
    expect(figureTone({ apparule: { skin_luminance: 0.05 } })).toBe("deep");
    expect(figureTone({ apparule: { skin_luminance: 0.4 } })).toBe("light");
    expect(
      figureTone({ apparule: { skin_luminance: LIGHT_SKIN_LUMINANCE } }),
    ).toBe("light");
  });

  it("treats a model without the number as deep skin, the safe backdrop", () => {
    expect(figureTone({})).toBe("deep");
    expect(figureTone({ apparule: {} })).toBe("deep");
    expect(figureTone({ apparule: { skin_luminance: "0.9" } })).toBe("deep");
  });
});

describe("theme look", () => {
  it("strengthens the shadows and the exposure on a dark card", () => {
    expect(THEME_LOOK.dark.shadow).toBeGreaterThan(THEME_LOOK.light.shadow);
    expect(THEME_LOOK.dark.contact).toBeGreaterThan(THEME_LOOK.light.contact);
    expect(THEME_LOOK.dark.exposure).toBeGreaterThan(THEME_LOOK.light.exposure);
  });

  it("draws pale skin with a rim and keeps the rim off deep skin on its lit backdrop", () => {
    expect(THEME_LOOK.dark.rim).toBeGreaterThan(THEME_LOOK.light.rim);
    expect(THEME_LOOK.dark.rimDeep).toBeLessThan(THEME_LOOK.dark.rim);
  });

  it("follows the colour scheme the tokens set, and falls back to light", () => {
    const el = document.createElement("div");
    const style = vi.spyOn(window, "getComputedStyle");
    style.mockReturnValue({ colorScheme: "dark" } as CSSStyleDeclaration);
    expect(sceneTheme(el)).toBe("dark");
    style.mockReturnValue({ colorScheme: "light dark" } as CSSStyleDeclaration);
    expect(sceneTheme(el)).toBe("dark");
    style.mockReturnValue({ colorScheme: "light" } as CSSStyleDeclaration);
    expect(sceneTheme(el)).toBe("light");
    style.mockReturnValue({ colorScheme: "" } as CSSStyleDeclaration);
    expect(sceneTheme(el)).toBe("light");
    style.mockRestore();
  });
});
