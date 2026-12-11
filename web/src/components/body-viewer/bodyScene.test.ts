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
