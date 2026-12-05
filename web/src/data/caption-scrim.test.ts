import { readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import sharp from "sharp";
import { beforeAll, describe, expect, it } from "vitest";
import {
  CAPTION_SCRIM_STRENGTH,
  GRADIENT_DITHER_LEVELS,
  SCRIM_BLEED,
  SCRIM_LAYOUTS,
  captionScrimStrength,
  scrimAlpha,
  scrimBreakpoint,
  scrimGradient,
  scrimMask,
  scrimShape,
  scrimStepOverWhite,
  rampShare,
} from "./caption-scrim";
import {
  FASHION_EVENTS,
  WALKER_ANCHORS,
  eventSlug,
  type Rgb,
} from "./fashion-events";
import {
  SCRIM_DARK,
  SCRIM_LIGHT,
  SUBLINE_WHITE_ALPHA,
  whiteTextContrast,
} from "./fashion-legibility";
import { DATE_MIN_CONTRAST, NAME_MIN_CONTRAST } from "./glyph-contrast";
import { driftAt, pictureCover, screenPoint } from "./stage-geometry";

const read = (path: string) => readFileSync(join(__dirname, path), "utf8");
const GLOBALS = read("../app/globals.css");
const SOURCE = read("../components/home/FashionCalendar.tsx");
const STILLS = join(__dirname, "../../public/landing/fashion-weeks");

// Text boxes of every caption as laid out in Chromium with Space Grotesk 700 at
// each width (`n` the name, `s` a date-line run): [kind, x, top, width, height]
// in px from the stage's top left; the stage is [width, height].
type Layout = {
  stage: [number, number];
  boxes: [string, number, number, number, number][];
};
const BOXES: Record<string, Record<string, Layout>> = JSON.parse(
  read("./fashion-caption-boxes.json"),
).events;
const WIDTHS = ["390", "744", "834", "1024", "1440"];
const SLUGS = FASHION_EVENTS.map((e) => eventSlug(e.name));
// A caption is fully shown from 0.34 slides before its slide to 0.34 after it.
// Share of box pixels the stand-in asks for (the e2e asks 99.5% of glyph pixels, and all of the name's).
const PROXY_DATE = 0.99;
const PROXY_NAME = 0.999;
const DRIFTS = [-0.34, 0, 0.34].map(driftAt);

interface Still {
  data: Buffer;
  width: number;
  height: number;
}
const stills = new Map<string, Still>();

beforeAll(async () => {
  for (const slug of SLUGS) {
    const { data, info } = await sharp(join(STILLS, `${slug}-1280.webp`))
      .removeAlpha()
      .raw()
      .toBuffer({ resolveWithObject: true });
    stills.set(slug, { data, width: info.width, height: info.height });
  }
});

function pixel(still: Still, x: number, y: number): Rgb {
  const fx = Math.min(still.width - 1, Math.max(0, x));
  const fy = Math.min(still.height - 1, Math.max(0, y));
  const x0 = Math.floor(fx);
  const y0 = Math.floor(fy);
  const x1 = Math.min(still.width - 1, x0 + 1);
  const y1 = Math.min(still.height - 1, y0 + 1);
  const tx = fx - x0;
  const ty = fy - y0;
  const at = (xx: number, yy: number, c: number) =>
    still.data[(yy * still.width + xx) * 3 + c];
  const channel = (c: number) =>
    (at(x0, y0, c) * (1 - tx) + at(x1, y0, c) * tx) * (1 - ty) +
    (at(x0, y1, c) * (1 - tx) + at(x1, y1, c) * tx) * ty;
  return [channel(0), channel(1), channel(2)];
}

// The picture pixel under stage pixel (px, py) while the picture is `scale`
// times larger about the walker's feet (its transform origin), as the stage
// draws it.
function pictureAt(
  slug: string,
  stage: [number, number],
  scale: number,
  px: number,
  py: number,
): Rgb {
  const [width, height] = stage;
  const cover = pictureCover(width, height);
  const anchor = WALKER_ANCHORS[slug];
  const ox = (screenPoint(anchor.x, cover.x, 8, 92) / 100) * width;
  const oy = (screenPoint(anchor.feetY, cover.y, 4, 96) / 100) * height;
  const still = stills.get(slug)!;
  const fit = Math.max(width / still.width, height / still.height);
  const qx = ox + (px - ox) / scale;
  const qy = oy + (py - oy) / scale;
  return pixel(
    still,
    (qx - width / 2) / fit + still.width / 2,
    (qy - height / 2) / fit + still.height / 2,
  );
}

interface BoxScore {
  /** Share of the date line's box pixels at 4.5 to 1. */
  dateHeld: number;
  /** Share of the name's box pixels at 3 to 1. */
  nameHeld: number;
}

/** A stand-in for the glyph measurement of e2e/caption-glyph-contrast.spec.ts, which is the proof: every pixel of the text boxes (ink and the gaps between letters, which sit on the same picture) scored as white text at its own alpha over the picture under the scrim, over every drift the caption is shown at, the lowest share of the three. */
function boxScore(
  slug: string,
  width: string,
  strength: number,
  scrim: Rgb,
): BoxScore {
  const { stage, boxes } = BOXES[slug][width];
  let dateHeld = 1;
  let nameHeld = 1;
  for (const scale of DRIFTS) {
    const held = { n: [0, 0], s: [0, 0] };
    for (const [kind, bx, by, bw, bh] of boxes) {
      const textAlpha = kind === "n" ? 1 : SUBLINE_WHITE_ALPHA;
      const bar = kind === "n" ? NAME_MIN_CONTRAST : DATE_MIN_CONTRAST;
      for (let y = by; y < by + bh; y++) {
        for (let x = bx; x < bx + bw; x++) {
          const alpha = scrimAlpha(
            strength,
            stage[0],
            stage[1],
            stage[1] - y,
            x,
          );
          const ratio = whiteTextContrast(
            pictureAt(slug, stage, scale, x, y),
            scrim,
            alpha,
            textAlpha,
          );
          held[kind as "n" | "s"][0] += ratio >= bar ? 1 : 0;
          held[kind as "n" | "s"][1] += 1;
        }
      }
    }
    dateHeld = Math.min(dateHeld, held.s[0] / held.s[1]);
    nameHeld = Math.min(nameHeld, held.n[0] / held.n[1]);
  }
  return { dateHeld, nameHeld };
}

describe("caption scrim data", () => {
  it("gives every event one strength and no strength without an event", () => {
    expect(Object.keys(CAPTION_SCRIM_STRENGTH).sort()).toEqual(
      [...SLUGS].sort(),
    );
    for (const slug of SLUGS) {
      expect(captionScrimStrength(slug), slug).toBeGreaterThanOrEqual(0.12);
      expect(captionScrimStrength(slug), slug).toBeLessThanOrEqual(0.7);
    }
  });

  it("has the measured text boxes of every event at every width", () => {
    expect(Object.keys(BOXES).sort()).toEqual([...SLUGS].sort());
    for (const slug of SLUGS) {
      expect(Object.keys(BOXES[slug]), slug).toEqual(WIDTHS);
      for (const width of WIDTHS) {
        const { stage, boxes } = BOXES[slug][width];
        expect(stage[0], `${slug} ${width}`).toBe(Number(width));
        expect(
          boxes.some((b) => b[0] === "n"),
          `${slug} ${width}`,
        ).toBe(true);
        expect(
          boxes.some((b) => b[0] === "s"),
          `${slug} ${width}`,
        ).toBe(true);
      }
    }
  });
});

describe("white text on every event's picture under its own scrim (a stand-in for the glyph measurement in e2e)", () => {
  it.each([
    ["Light", SCRIM_LIGHT],
    ["Dark", SCRIM_DARK],
  ])(
    "holds the date line at 4.5 to 1 and the name at 3 to 1 on the text boxes, %s, at 390, 744, 834, 1024 and 1440",
    (_theme, scrim) => {
      let measured = 0;
      const log: string[] = [];
      for (const slug of SLUGS) {
        for (const width of WIDTHS) {
          const score = boxScore(
            slug,
            width,
            captionScrimStrength(slug),
            scrim,
          );
          measured += 1;
          log.push(
            `${slug} ${width} ${score.dateHeld.toFixed(4)} ${score.nameHeld.toFixed(4)}`,
          );
          expect(
            score.dateHeld,
            `${slug} ${width} date`,
          ).toBeGreaterThanOrEqual(PROXY_DATE);
          expect(
            score.nameHeld,
            `${slug} ${width} name`,
          ).toBeGreaterThanOrEqual(PROXY_NAME);
        }
      }
      expect(measured).toBe(SLUGS.length * WIDTHS.length);
      if (process.env.BOX_LOG)
        writeFileSync(process.env.BOX_LOG + _theme, log.join("\n"));
    },
    120_000,
  );

  it("measures real contrast: no scrim leaves the bright floors under the bar, and a weaker one still fails", () => {
    const bright = [
      "kafart",
      "uyo-fashion-week",
      "coal-city-fashion-experience",
    ];
    for (const slug of bright) {
      expect(boxScore(slug, "390", 0, SCRIM_LIGHT).dateHeld, slug).toBeLessThan(
        0.5,
      );
      expect(
        boxScore(slug, "744", captionScrimStrength(slug) * 0.6, SCRIM_LIGHT)
          .dateHeld,
        slug,
      ).toBeLessThan(PROXY_DATE);
    }
  });

  it("scores a flat pixel the way WCAG does", () => {
    const white: Rgb = [255, 255, 255];
    expect(whiteTextContrast(white, SCRIM_LIGHT, 0, 1)).toBeCloseTo(1, 6);
    expect(whiteTextContrast([0, 0, 0], SCRIM_LIGHT, 0, 1)).toBeCloseTo(21, 6);
    expect(whiteTextContrast(white, SCRIM_LIGHT, 1, 1)).toBeGreaterThan(14);
  });
});

describe("scrim shape", () => {
  const STAGES = [
    [390, 780],
    [744, 1069],
    [834, 1130],
    [1024, 1302],
    [1440, 836],
    [1280, 656],
    [1920, 1016],
  ];

  it("picks the layout by stage width", () => {
    expect(scrimBreakpoint(390)).toBe("phone");
    expect(scrimBreakpoint(743)).toBe("phone");
    expect(scrimBreakpoint(744)).toBe("tablet");
    expect(scrimBreakpoint(1023)).toBe("tablet");
    expect(scrimBreakpoint(1024)).toBe("desktop");
  });

  it.each(STAGES)(
    "holds full strength to the plateau, eases to nothing by its end and never rises, at %ipx by %ipx",
    (width, height) => {
      const layout = SCRIM_LAYOUTS[scrimBreakpoint(width)];
      const end = Math.min(layout.plateau + layout.ramp, height);
      expect(scrimShape(layout, height, 0, 0)).toBe(1);
      expect(scrimShape(layout, height, layout.plateau, 0)).toBe(1);
      expect(scrimShape(layout, height, end, 0)).toBe(0);
      expect(scrimShape(layout, height, height, 0)).toBe(0);
      let previous = 1;
      for (let up = 0; up <= height; up += 4) {
        const value = scrimShape(layout, height, up, 0);
        expect(value, `up ${up}`).toBeLessThanOrEqual(previous + 1e-12);
        previous = value;
      }
    },
  );

  it.each(STAGES)(
    "steps the scrim over flat white by 4.1 levels (Light) and 5.1 (Dark) at most per 8px, up or sideways, drawn the way the browser draws it, at %ipx by %ipx",
    (width, height) => {
      // the strongest scrim over pure white, the largest step a floor can show
      const top = Math.max(...Object.values(CAPTION_SCRIM_STRENGTH));
      for (const [scrim, bound] of [
        [SCRIM_LIGHT, 4.1],
        [SCRIM_DARK, 5.1],
      ] as const) {
        const worst = scrimStepOverWhite(width, height, top, scrim);
        expect(worst).toBeLessThanOrEqual(bound);
        expect(worst).toBeGreaterThan(1.5);
      }
    },
  );

  it("is the bound e2e/home.spec.ts holds the render to: this model at 0.62 over white plus the dither a gradient adds", () => {
    // the render of that test read 4 levels at 390, 744 and 834 and 5 at 1024
    // and 1440, in Light and Dark
    for (const [scrim, rendered] of [
      [SCRIM_LIGHT, 4],
      [SCRIM_DARK, 5],
    ] as const) {
      const model = scrimStepOverWhite(390, 780, 0.62, scrim);
      expect(model).toBeGreaterThan(rendered - 1 - GRADIENT_DITHER_LEVELS);
      expect(model + GRADIENT_DITHER_LEVELS).toBeGreaterThanOrEqual(
        rendered - 1,
      );
    }
    expect(rampShare(0)).toBe(1);
    expect(rampShare(1)).toBe(0);
    expect(rampShare(0.5)).toBeCloseTo(0.5, 6);
  });

  it("fades out sideways only from desktop, past the widest caption", () => {
    for (const bp of ["phone", "tablet"] as const) {
      expect(SCRIM_LAYOUTS[bp].x0).toBeNull();
    }
    const { x0, x1 } = SCRIM_LAYOUTS.desktop;
    // the caption's right edge is at most 48 + 600 px
    expect(x0).toBeGreaterThanOrEqual(48 + 600);
    expect(x1).toBeGreaterThan(x0!);
    expect(scrimShape(SCRIM_LAYOUTS.desktop, 836, 0, x0!)).toBe(1);
    expect(scrimShape(SCRIM_LAYOUTS.desktop, 836, 0, x1!)).toBe(0);
  });

  it("stays clear of the walker's feet zone on phones and tablets by lying under her, never over her", () => {
    expect(SOURCE).toMatch(/z-10 h-\[min\(calc\(var\(--scrim-p\)/);
    expect(SOURCE).toMatch(/z-20 aspect-\[9\/16\]/);
  });
});

describe("scrim in the stylesheet and the component", () => {
  it("ships the utility the generator writes, and nothing of the old plate", () => {
    expect(GLOBALS).toContain(`background-image: ${scrimGradient()};`);
    expect(GLOBALS).toContain(`mask-image: ${scrimMask()};`);
    expect(GLOBALS).toContain(`-webkit-mask-image: ${scrimMask()};`);
    expect(GLOBALS).not.toContain("caption-scrim-mask");
    expect(SOURCE).not.toContain("bg-scrim/75");
    expect(SOURCE).not.toContain("caption-scrim-mask");
  });

  it("eases both ramps with smoothstep stops from full to nothing", () => {
    const stops = [
      ...scrimGradient().matchAll(/calc\(var\(--scrim-a\) \* ([\d.]+)%\)/g),
    ].map((m) => Number(m[1]));
    expect(stops.length).toBeGreaterThan(14);
    expect(stops[0]).toBe(100);
    expect(stops.at(-1)).toBe(0);
    for (let i = 1; i < stops.length; i++) {
      expect(stops[i]).toBeLessThanOrEqual(stops[i - 1]);
    }
    const mask = [...scrimMask().matchAll(/rgb\(0 0 0 \/ ([\d.]+)\)/g)].map(
      (m) => Number(m[1]),
    );
    expect(mask.at(-1)).toBe(0);
    expect(mask[0]).toBeGreaterThan(0.95);
  });

  it("carries the layout numbers and the bleed the model uses in the layer's classes", () => {
    const { phone, tablet, desktop } = SCRIM_LAYOUTS;
    for (const piece of [
      `[--scrim-p:${phone.plateau}px]`,
      `[--scrim-ramp:${phone.ramp}px]`,
      `min-[744px]:[--scrim-p:${tablet.plateau}px]`,
      `lg:[--scrim-p:${desktop.plateau}px]`,
      `lg:[--scrim-x0:${desktop.x0}px]`,
      `lg:[--scrim-x1:${desktop.x1}px]`,
      "-bottom-10",
      `_+_${SCRIM_BLEED}px`,
      "caption-scrim",
    ]) {
      expect(SOURCE, piece).toContain(piece);
    }
    expect(SCRIM_BLEED).toBe(40);
  });

  it("covers every plateau with the tallest caption measured at that layout", () => {
    for (const slug of SLUGS) {
      for (const width of WIDTHS) {
        const { stage, boxes } = BOXES[slug][width];
        const top = Math.min(...boxes.map((b) => b[2]));
        const layout = SCRIM_LAYOUTS[scrimBreakpoint(stage[0])];
        expect(stage[1] - top, `${slug} ${width}`).toBeLessThanOrEqual(
          layout.plateau,
        );
      }
    }
  });
});
