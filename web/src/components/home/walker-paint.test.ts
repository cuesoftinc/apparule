import { describe, expect, it, vi } from "vitest";
import {
  NEUTRAL_LOOK,
  WALKER_LOOKS,
  type WalkerLook,
} from "@/data/fashion-events";
import { WALKER_FEET, WALKER_SOLES, WALKER_SOLE_Y } from "@/data/walker-feet";
import {
  REFLECTION_MAX,
  WALKER_H,
  WALKER_W,
  createSurface,
  CONTACT_FLOOR,
  SHADOW_BOX,
  SHADOW_CONTACT_BOX,
  feetAt,
  paintWalker,
  plantedAt,
  reflectionMask,
  soleAt,
  soleXAt,
  type WalkerSurface,
} from "./walker-paint";

interface Call {
  ctx: string;
  op: string;
  src?: string;
  comp: string;
  alpha: number;
  style?: unknown;
}

function harness(figure = true) {
  const log: Call[] = [];
  const make = (name: string) => {
    const ctx = {
      canvas: { name },
      globalAlpha: 1,
      globalCompositeOperation: "source-over",
      fillStyle: "" as unknown,
      clearRect: vi.fn(() => {
        log.push({
          ctx: name,
          op: "clearRect",
          comp: ctx.globalCompositeOperation,
          alpha: ctx.globalAlpha,
        });
      }),
      drawImage: vi.fn((src: { name?: string }) => {
        log.push({
          ctx: name,
          op: "drawImage",
          src: src.name ?? "video",
          comp: ctx.globalCompositeOperation,
          alpha: ctx.globalAlpha,
        });
      }),
      fillRect: vi.fn(() => {
        log.push({
          ctx: name,
          op: "fillRect",
          comp: ctx.globalCompositeOperation,
          alpha: ctx.globalAlpha,
          style: ctx.fillStyle,
        });
      }),
      createLinearGradient: vi.fn(() => ({ addColorStop: vi.fn() })),
      getImageData: vi.fn(() => ({
        data: new Uint8ClampedArray(figure ? [9, 9, 9, 255] : [0, 0, 0, 0]),
      })),
    };
    return ctx;
  };
  const surface = {
    main: make("main"),
    reflection: make("reflection"),
    rim: { a: make("rimA"), b: make("rimB"), width: 270, height: 480 },
  };
  const video = { readyState: 4 } as unknown as HTMLVideoElement;
  return { log, surface: surface as unknown as WalkerSurface, video };
}

// No event sets a rim (data/fashion-events.test.ts), so the paint path is
// proved on a look that does: a glossy venue with a two-sided rim.
const EPIC: WalkerLook = {
  ...WALKER_LOOKS["soweto-fashion-week"],
  rim: { color: [255, 240, 214], strength: 0.3, sides: "both" },
};
const MATTE = WALKER_LOOKS["nigeria-fashion-week"];

describe("feetAt", () => {
  it("reads the foot table by loop fraction and clamps at both ends", () => {
    expect(WALKER_FEET).toHaveLength(65);
    expect(feetAt(0)).toEqual({
      y: WALKER_FEET[0][0],
      x: WALKER_FEET[0][1],
      lowX: WALKER_FEET[0][2],
    });
    expect(feetAt(-2).y).toBe(WALKER_FEET[0][0]);
    expect(feetAt(5).y).toBe(WALKER_FEET[64][0]);
    expect(feetAt(0.5).y).toBe(WALKER_FEET[32][0]);
  });

  it("follows her feet through the cycle, so the shadow moves with them", () => {
    const ys = WALKER_FEET.map((row) => row[0]);
    expect(Math.max(...ys) - Math.min(...ys)).toBeGreaterThan(0.4);
    const xs = WALKER_FEET.map((row) => row[2]);
    expect(Math.max(...xs) - Math.min(...xs)).toBeGreaterThan(2);
    for (const [y, x, low] of WALKER_FEET) {
      expect(y).toBeGreaterThan(85);
      expect(y).toBeLessThan(100);
      expect(x).toBeGreaterThan(30);
      expect(x).toBeLessThan(70);
      expect(low).toBeGreaterThan(30);
      expect(low).toBeLessThan(70);
    }
  });
});

describe("soleAt", () => {
  const FRAMES = Array.from({ length: 65 }, (_, i) => (i + 0.5) / 65);

  it("reads the sole table by loop fraction and has the clip's sole line as its mean", () => {
    expect(WALKER_SOLES).toHaveLength(65);
    expect(soleAt(0)).toBe(WALKER_SOLES[0][0]);
    expect(soleAt(0.5)).toBe(WALKER_SOLES[32][0]);
    expect(soleAt(-2)).toBe(WALKER_SOLES[0][0]);
    expect(soleAt(5)).toBe(WALKER_SOLES[64][0]);
    expect(soleXAt(0.5)).toBe(WALKER_SOLES[32][1]);
    const mean = FRAMES.reduce((sum, f) => sum + soleAt(f), 0) / FRAMES.length;
    expect(mean).toBeCloseTo(WALKER_SOLE_Y, 2);
    expect(Math.max(...FRAMES.map(soleAt))).toBeGreaterThan(WALKER_SOLE_Y + 1);
    expect(Math.min(...FRAMES.map(soleAt))).toBeLessThan(WALKER_SOLE_Y - 1);
  });

  it("sits at the lowest opaque pixel of the figure, within a pixel of the foot table", () => {
    WALKER_SOLES.forEach(([y, x], i) => {
      // the foot table is rounded to 0.1% and the sole is the 0.5 alpha crossing
      expect(Math.abs(y - WALKER_FEET[i][0]), `frame ${i}`).toBeLessThan(0.3);
      expect(x).toBeGreaterThan(30);
      expect(x).toBeLessThan(70);
    });
  });
});

describe("plantedAt", () => {
  it("is 1 mid-stance, 0 mid-swing and eased between", () => {
    const planted = WALKER_SOLES.map((row) => row[2]);
    expect(planted.filter(Boolean).length).toBeGreaterThan(30);
    expect(planted.filter((flag) => !flag).length).toBeGreaterThan(15);
    // mid-stance of the right foot (frames 14 to 33) and mid-swing (34 to 45)
    expect(plantedAt(24.5 / 65)).toBeCloseTo(1, 6);
    expect(plantedAt(39.5 / 65)).toBeCloseTo(0, 6);
    for (let i = 0; i < 65; i += 1) {
      const value = plantedAt((i + 0.5) / 65);
      expect(value).toBeGreaterThanOrEqual(0);
      expect(value).toBeLessThanOrEqual(1);
    }
    // a heel strike is eased in, not a step
    const strike = [12, 13, 14, 15, 16].map((i) => plantedAt((i + 0.5) / 65));
    for (let k = 1; k < strike.length; k++) {
      expect(strike[k] - strike[k - 1]).toBeLessThanOrEqual(0.2 + 1e-9);
    }
    expect(CONTACT_FLOOR).toBeGreaterThan(0.4);
    expect(CONTACT_FLOOR).toBeLessThan(1);
  });
});

describe("ground shadow geometry", () => {
  it("keeps the contact ellipse tight and inside the soft shadow, all centred on the sole line", () => {
    const contactH = (SHADOW_BOX.h * SHADOW_CONTACT_BOX.h) / 100;
    expect(contactH).toBeLessThan(2);
    expect(contactH).toBeGreaterThan(0.5);
    expect(SHADOW_CONTACT_BOX.w).toBeLessThan(100);
    expect(SHADOW_CONTACT_BOX.h).toBeLessThan(100);
  });

  it("opens the reflection mask from the knees to below the lowest sole of the loop, so the mirror always meets the soles", () => {
    const stops = [...reflectionMask().matchAll(/(\d+(?:\.\d+)?)%/g)].map((m) =>
      Number(m[1]),
    );
    expect(stops).toHaveLength(3);
    const lowestSole = Math.max(
      ...Array.from({ length: 65 }, (_, i) => soleAt((i + 0.5) / 65)),
    );
    expect(stops[0]).toBe(62);
    expect(stops[1]).toBeGreaterThanOrEqual(lowestSole - 0.01);
    expect(stops[2]).toBeGreaterThan(stops[1]);
  });
});

describe("createSurface", () => {
  it("returns null where canvas is unavailable", () => {
    const main = { getContext: () => null } as unknown as HTMLCanvasElement;
    expect(createSurface(main, null)).toBeNull();
  });

  it("builds quarter-size scratch canvases for the rim and a reflection context", () => {
    const ctx = { canvas: {} };
    const main = {
      width: 1080,
      height: 1920,
      getContext: () => ctx,
    } as unknown as HTMLCanvasElement;
    const refl = {
      getContext: () => ({ r: 1 }),
    } as unknown as HTMLCanvasElement;
    const scratch = vi
      .spyOn(HTMLCanvasElement.prototype, "getContext")
      .mockReturnValue({} as CanvasRenderingContext2D);
    const surface = createSurface(main, refl);
    expect(surface?.main).toBe(ctx);
    expect(surface?.reflection).toEqual({ r: 1 });
    expect(surface?.rim).toMatchObject({ width: 270, height: 480 });
    expect(createSurface(main, null)?.reflection).toBeNull();
    scratch.mockRestore();
  });
});

describe("paintWalker", () => {
  it("paints nothing until the video has a frame", () => {
    const { log, surface, video } = harness();
    (video as { readyState: number }).readyState = 1;
    const result = paintWalker(surface, video, MATTE, MATTE, 0);
    expect(result.drawn).toBe(false);
    expect(log).toHaveLength(0);
  });

  it("falls back to the plain video when the draw left the figure empty", () => {
    const { log, surface, video } = harness(false);
    const result = paintWalker(surface, video, EPIC, EPIC, 0);
    expect(result.drawn).toBe(false);
    expect(log.filter((c) => c.comp === "source-atop")).toHaveLength(0);
    expect(log.filter((c) => c.ctx === "reflection")).toHaveLength(0);
  });

  it("draws the frame at full size and lights it only through source-atop", () => {
    const { log, surface, video } = harness();
    const result = paintWalker(surface, video, EPIC, EPIC, 0);
    expect(result.drawn).toBe(true);
    const main = log.filter((c) => c.ctx === "main");
    expect(main[0]).toMatchObject({ op: "clearRect" });
    expect(main[1]).toMatchObject({
      op: "drawImage",
      src: "video",
      comp: "source-over",
    });
    const lit = main.slice(2);
    expect(lit.length).toBeGreaterThan(0);
    for (const call of lit) expect(call.comp).toBe("source-atop");
    expect(surface.main.globalCompositeOperation).toBe("source-over");
    expect(surface.main.globalAlpha).toBe(1);
    expect(
      (surface.main.drawImage as ReturnType<typeof vi.fn>).mock.calls[0],
    ).toEqual([video, 0, 0, WALKER_W, WALKER_H]);
  });

  it("adds the key light as a gradient fill over the whole clip", () => {
    const { log, surface, video } = harness();
    paintWalker(surface, video, MATTE, MATTE, 0);
    const fills = log.filter((c) => c.ctx === "main" && c.op === "fillRect");
    expect(fills).toHaveLength(1);
    expect(fills[0].alpha).toBeCloseTo(1, 6);
    expect(surface.main.createLinearGradient).toHaveBeenCalledTimes(1);
  });

  it("draws no key light for the neutral look", () => {
    const { log, surface, video } = harness();
    paintWalker(surface, video, NEUTRAL_LOOK, NEUTRAL_LOOK, 0);
    expect(
      log.filter((c) => c.ctx === "main" && c.op === "fillRect"),
    ).toHaveLength(0);
  });

  it("rims a look at the rim's strength and every look without one not at all", () => {
    for (const [slug, look] of Object.entries(WALKER_LOOKS)) {
      const { log, surface, video } = harness();
      paintWalker(surface, video, look, look, 0);
      const rim = log.filter(
        (c) => c.ctx === "main" && c.op === "drawImage" && c.src === "rimB",
      );
      if (look.rim) {
        expect(rim, slug).toHaveLength(1);
        expect(rim[0].alpha, slug).toBeCloseTo(look.rim.strength, 6);
        expect(rim[0].comp, slug).toBe("source-atop");
      } else {
        expect(rim, slug).toHaveLength(0);
      }
    }
  });

  it("cuts the rim as the clip minus itself shifted in, tinted the rim colour", () => {
    const { log, surface, video } = harness();
    paintWalker(surface, video, EPIC, EPIC, 0);
    const b = log.filter((c) => c.ctx === "rimB");
    expect(b.map((c) => c.op)).toEqual([
      "clearRect",
      "drawImage",
      "drawImage",
      "fillRect",
    ]);
    expect(b[2]).toMatchObject({ src: "rimA", comp: "destination-out" });
    expect(b[3]).toMatchObject({ comp: "source-in" });
    expect(String(b[3].style)).toMatch(/^rgba\(255,240,214,1\.000\)$/);
    const a = log.filter((c) => c.ctx === "rimA" && c.op === "drawImage");
    expect(a).toHaveLength(2);
    expect(a[1].comp).toBe("destination-in");
  });

  it("fades the rim and the reflection out as the look blends to a matte one", () => {
    const half = harness();
    const r = paintWalker(half.surface, half.video, EPIC, MATTE, 0.5);
    const rim = half.log.find((c) => c.ctx === "main" && c.src === "rimB");
    expect(rim?.alpha).toBeCloseTo(EPIC.rim!.strength * 0.5, 6);
    expect(r.gloss).toBeCloseTo(EPIC.gloss * 0.5, 6);
    const done = harness();
    const end = paintWalker(done.surface, done.video, EPIC, MATTE, 1);
    expect(done.log.some((c) => c.src === "rimB")).toBe(false);
    expect(end.gloss).toBe(0);
  });

  it("mirrors the same frame into the reflection in the same call, after the light", () => {
    const { log, surface, video } = harness();
    const result = paintWalker(surface, video, EPIC, EPIC, 0);
    expect(result.gloss).toBe(EPIC.gloss);
    const mirror = log.findIndex(
      (c) => c.ctx === "reflection" && c.op === "drawImage",
    );
    const lastLight = log.map((c) => c.ctx).lastIndexOf("main");
    expect(mirror).toBeGreaterThan(lastLight);
    expect(log[mirror].src).toBe("main");
    expect(log[mirror - 1]).toMatchObject({
      ctx: "reflection",
      op: "clearRect",
    });
  });

  it("leaves the reflection empty on a matte runway", () => {
    const { log, surface, video } = harness();
    const result = paintWalker(surface, video, MATTE, MATTE, 0);
    expect(result.gloss).toBe(0);
    expect(log.filter((c) => c.ctx === "reflection").map((c) => c.op)).toEqual([
      "clearRect",
    ]);
  });

  it("keeps the reflection faint", () => {
    expect(REFLECTION_MAX).toBeLessThanOrEqual(0.4);
    expect(REFLECTION_MAX).toBeGreaterThan(0.2);
  });
});
