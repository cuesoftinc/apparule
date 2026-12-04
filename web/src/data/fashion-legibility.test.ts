import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import {
  CAPTION_SCRIM_PERCENT,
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
  ])("holds 4.5 to 1 in %s under the caption scrim", (_theme, scrim) => {
    expect(
      whiteTextContrast(WHITE, scrim, CAPTION_SCRIM_PERCENT / 100, 1),
    ).toBeGreaterThanOrEqual(4.5);
    expect(
      whiteTextContrast(
        WHITE,
        scrim,
        CAPTION_SCRIM_PERCENT / 100,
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
  it("uses the same scrim, pill and sub-line strengths the contrast is proved for", () => {
    expect(SOURCE).toContain(
      ` bg-scrim/${CAPTION_SCRIM_PERCENT} caption-scrim-mask `,
    );
    expect(
      SOURCE.match(new RegExp(`bg-scrim/${META_PILL_PERCENT} px`, "g")),
    ).toHaveLength(2);
    expect(SOURCE).toContain(
      `text-white/[.${String(SUBLINE_WHITE_ALPHA).slice(2)}] max-[743px]:pr-11 min-[744px]`,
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

  it("ships a caption scrim mask eased over 36px, on the top edge always and the right edge from lg", () => {
    const utility = /@utility caption-scrim-mask \{([\s\S]*)\n\}/.exec(GLOBALS);
    expect(utility).not.toBeNull();
    const body = utility![1];
    expect(body).toContain("@media (min-width: 1024px)");
    expect(body).toContain("mask-composite: intersect");
    expect(body).toContain("to right");
    expect(body.match(/to bottom/g)).toHaveLength(2);
    expect(SOURCE).toContain("caption-scrim-mask");
    expect(SOURCE).not.toContain("halo");
    expect(GLOBALS).not.toContain("halo-mask");
  });

  // The vertical mask outside the media query: stops in px from the scrim's top edge.
  const PHONE_MASK = /@utility caption-scrim-mask \{([\s\S]*?)@media/.exec(
    GLOBALS,
  )![1];
  const STOPS = [
    ...PHONE_MASK.matchAll(/rgb\(0 0 0 \/ ([\d.]+)\) (\d+)px/g),
  ].map((m) => [Number(m[2]), Number(m[1])] as const);

  it("starts the scrim 20px above the caption, inside the 24px her shoes stand clear, and reaches full strength 16px in", () => {
    expect(SOURCE).toContain("-top-5 ");
    expect(STOPS.length).toBeGreaterThan(6);
    expect(STOPS[0]).toEqual([5, 0.05]);
    for (let i = 1; i < STOPS.length; i++) {
      expect(STOPS[i][0]).toBeGreaterThan(STOPS[i - 1][0]);
      expect(STOPS[i][1]).toBeGreaterThan(STOPS[i - 1][1]);
    }
    expect(STOPS.at(-1)![0]).toBe(32);
    expect(PHONE_MASK).toContain("#000 36px");
  });

  it.each([
    ["Light", SCRIM_LIGHT],
    ["Dark", SCRIM_DARK],
  ])(
    "holds 4.5 to 1 in %s at the name's cap line, 27px into the scrim, even over pure white",
    (_theme, scrim) => {
      const alpha = STOPS.find(([px]) => px === 27)![1];
      expect(
        whiteTextContrast(
          WHITE,
          scrim,
          (alpha * CAPTION_SCRIM_PERCENT) / 100,
          1,
        ),
      ).toBeGreaterThanOrEqual(4.5);
    },
  );
});
