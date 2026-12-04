import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import {
  CAPTION_HALO_PERCENT,
  META_PILL_PERCENT,
  SCRIM_DARK,
  SCRIM_LIGHT,
  SUBLINE_WHITE_ALPHA,
  contrastRatio,
  luminance,
  over,
  whiteTextContrast,
} from "./fashion-legibility";

const WHITE = [255, 255, 255] as const;
const BLACK = [0, 0, 0] as const;
const read = (path: string) => readFileSync(join(__dirname, path), "utf8");
const SOURCE = read("../components/home/FashionCalendar.tsx");
const TOKENS = read("../design/tokens.css");
const GLOBALS = read("../app/globals.css");

function hex(color: readonly number[]): string {
  return `#${color.map((v) => v.toString(16).padStart(2, "0")).join("")}`;
}

describe("contrast helpers", () => {
  it("matches the WCAG reference values", () => {
    expect(luminance(WHITE)).toBeCloseTo(1, 6);
    expect(luminance(BLACK)).toBeCloseTo(0, 6);
    expect(contrastRatio(WHITE, BLACK)).toBeCloseTo(21, 6);
    expect(contrastRatio(WHITE, WHITE)).toBeCloseTo(1, 6);
    expect(over(WHITE, BLACK, 0.5)).toEqual([127.5, 127.5, 127.5]);
  });
});

describe("white text on the brightest picture", () => {
  it.each([
    ["Light", SCRIM_LIGHT],
    ["Dark", SCRIM_DARK],
  ])("holds 4.5 to 1 in %s under the caption halo", (_theme, scrim) => {
    expect(
      whiteTextContrast(WHITE, scrim, CAPTION_HALO_PERCENT / 100, 1),
    ).toBeGreaterThanOrEqual(4.5);
    expect(
      whiteTextContrast(
        WHITE,
        scrim,
        CAPTION_HALO_PERCENT / 100,
        SUBLINE_WHITE_ALPHA,
      ),
    ).toBeGreaterThanOrEqual(4.5);
  });

  it.each([
    ["Light", SCRIM_LIGHT],
    ["Dark", SCRIM_DARK],
  ])(
    "holds 4.5 to 1 in %s on the counter and Illustration pills",
    (_theme, scrim) => {
      expect(
        whiteTextContrast(WHITE, scrim, META_PILL_PERCENT / 100, 1),
      ).toBeGreaterThanOrEqual(4.5);
    },
  );

  it("fails without a scrim, so the overlay is what carries the contrast", () => {
    expect(whiteTextContrast(WHITE, SCRIM_LIGHT, 0, 1)).toBeLessThan(1.5);
    expect(
      whiteTextContrast(WHITE, SCRIM_LIGHT, 0.3, SUBLINE_WHITE_ALPHA),
    ).toBeLessThan(4.5);
  });
});

describe("overlay strengths in the component", () => {
  it("uses the same halo, pill and sub-line strengths the contrast is proved for", () => {
    expect(SOURCE).toContain(`before:bg-scrim/${CAPTION_HALO_PERCENT} `);
    expect(
      SOURCE.match(new RegExp(`bg-scrim/${META_PILL_PERCENT} px`, "g")),
    ).toHaveLength(2);
    expect(SOURCE).toContain(
      `text-white/[.${String(SUBLINE_WHITE_ALPHA).slice(2)}] min-[744px]`,
    );
  });
});

describe("overlay tokens", () => {
  it("defines the scrim in Light and Dark at the colours the contrast is proved for", () => {
    expect(TOKENS.toLowerCase()).toContain(`--ap-scrim: ${hex(SCRIM_LIGHT)}`);
    expect(TOKENS.toLowerCase()).toContain(`--ap-scrim: ${hex(SCRIM_DARK)}`);
    expect(GLOBALS).toContain("--color-scrim: var(--ap-scrim)");
    expect(GLOBALS).toContain("--color-ground: var(--ap-ground)");
  });

  it("ships the soft-edged mask the caption halo uses, faded on both axes", () => {
    const utility = /@utility halo-mask \{([^}]*)\}/.exec(GLOBALS);
    expect(utility).not.toBeNull();
    const body = utility![1];
    expect(body).toContain("mask-composite: intersect");
    expect(body).toContain("to right");
    expect(body).toContain("to bottom");
    expect(SOURCE).toContain("before:halo-mask");
  });
});
