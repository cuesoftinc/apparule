import { describe, expect, it, vi } from "vitest";
import {
  NEUTRAL_LOOK,
  WALKER_LOOKS,
  type WalkerLook,
} from "@/data/fashion-events";
import { WALKER_FEET, WALKER_SOLES, WALKER_SOLE_Y } from "@/data/walker-feet";
import {
  GRAIN_GAIN,
  GRAIN_TILE,
  clipHasAlpha,
  REFLECTION_MAX,
  WALKER_H,
  WALKER_W,
  createSurface,
  grainTileData,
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
    const saved: [number, string][] = [];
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
      save: vi.fn(() => {
        saved.push([ctx.globalAlpha, ctx.globalCompositeOperation]);
        log.push({
          ctx: name,
          op: "save",
          comp: ctx.globalCompositeOperation,
          alpha: ctx.globalAlpha,
        });
      }),
      restore: vi.fn(() => {
        const [alpha, comp] = saved.pop()!;
        ctx.globalAlpha = alpha;
        ctx.globalCompositeOperation = comp;
      }),
      translate: vi.fn((x: number, y: number) => {
        log.push({
          ctx: name,
          op: "translate",
          comp: ctx.globalCompositeOperation,
          alpha: ctx.globalAlpha,
          style: [x, y],
        });
      }),
      scale: vi.fn((x: number) => {
        log.push({
          ctx: name,
          op: "scale",
          comp: ctx.globalCompositeOperation,
          alpha: ctx.globalAlpha,
          style: x,
        });
      }),
      getImageData: vi.fn(() => ({
        data: new Uint8ClampedArray(figure ? [9, 9, 9, 255] : [0, 0, 0, 0]),
      })),
    };
    return ctx;
  };
  const surface = {
    main: make("main"),
    reflection: make("reflection"),
    grain: { pattern: true } as unknown as CanvasPattern,
  };
  const video = { readyState: 4 } as unknown as HTMLVideoElement;
  return { log, surface: surface as unknown as WalkerSurface, video };
}

// A glossy venue with a visible grain, to prove the paths the shipped looks use sparingly.
const EPIC: WalkerLook = {
  ...WALKER_LOOKS["soweto-fashion-week"],
  grain: 1.5,
};
const MATTE: WalkerLook = {
  ...WALKER_LOOKS["nigeria-fashion-week"],
  grain: 0,
};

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

  it("builds the grain pattern from the seeded tile and a reflection context", () => {
    const ctx = { canvas: {}, createPattern: vi.fn(() => ({ tile: true })) };
    const main = {
      width: 1080,
      height: 1920,
      getContext: () => ctx,
    } as unknown as HTMLCanvasElement;
    const refl = {
      getContext: () => ({ r: 1 }),
    } as unknown as HTMLCanvasElement;
    const put = vi.fn();
    const scratch = vi
      .spyOn(HTMLCanvasElement.prototype, "getContext")
      .mockReturnValue({
        putImageData: put,
      } as unknown as CanvasRenderingContext2D);
    vi.stubGlobal(
      "ImageData",
      class {
        constructor(
          public data: Uint8ClampedArray,
          public width: number,
          public height: number,
        ) {}
      },
    );
    const surface = createSurface(main, refl);
    expect(surface?.main).toBe(ctx);
    expect(surface?.reflection).toEqual({ r: 1 });
    expect(surface?.grain).toEqual({ tile: true });
    expect(put).toHaveBeenCalledTimes(1);
    expect(ctx.createPattern).toHaveBeenCalledWith(expect.anything(), "repeat");
    expect(createSurface(main, null)?.reflection).toBeNull();
    vi.unstubAllGlobals();
    // without ImageData she is shown ungrained, not broken
    expect(createSurface(main, null)?.grain).toBeNull();
    scratch.mockRestore();
  });
});

describe("grainTileData", () => {
  it("is the same tile every time, white above zero and black below, with Gaussian strength", () => {
    const tile = grainTileData();
    expect(tile).toHaveLength(GRAIN_TILE * GRAIN_TILE * 4);
    expect(Array.from(grainTileData().slice(0, 64))).toEqual(
      Array.from(tile.slice(0, 64)),
    );
    let white = 0;
    let sumSquares = 0;
    let max = 0;
    for (let i = 0; i < GRAIN_TILE * GRAIN_TILE; i++) {
      const level = tile[i * 4];
      expect([0, 255], `pixel ${i}`).toContain(level);
      if (level === 255) white += 1;
      const v = (tile[i * 4 + 3] / 255) * 3;
      sumSquares += v * v;
      max = Math.max(max, tile[i * 4 + 3]);
    }
    const count = GRAIN_TILE * GRAIN_TILE;
    expect(white / count).toBeGreaterThan(0.47);
    expect(white / count).toBeLessThan(0.53);
    // the standard deviation of the noise is 1 (clipped at 3, which trims a hair)
    expect(Math.sqrt(sumSquares / count)).toBeGreaterThan(0.95);
    expect(Math.sqrt(sumSquares / count)).toBeLessThan(1.02);
    expect(max).toBeLessThanOrEqual(255);
  });
});

describe("clipHasAlpha", () => {
  const corners = (alphaAt: (x: number, y: number) => number) =>
    ({
      getImageData: vi.fn((x: number, y: number) => ({
        data: new Uint8ClampedArray([9, 9, 9, alphaAt(x, y)]),
      })),
    }) as unknown as CanvasRenderingContext2D;

  it("reads all four corners and passes a frame whose backdrop is transparent", () => {
    const ctx = corners(() => 0);
    expect(clipHasAlpha(ctx, 200, 300)).toBe(true);
    const reads = (ctx.getImageData as ReturnType<typeof vi.fn>).mock.calls;
    expect(reads.map((call) => [call[0], call[1]])).toEqual([
      [0, 0],
      [192, 0],
      [0, 292],
      [192, 292],
    ]);
  });

  it("fails a frame that is opaque in any corner", () => {
    expect(
      clipHasAlpha(
        corners(() => 255),
        200,
        300,
      ),
    ).toBe(false);
    expect(
      clipHasAlpha(
        corners((x, y) => (x > 0 && y > 0 ? 255 : 0)),
        200,
        300,
      ),
    ).toBe(false);
  });

  it("fails where the pixels cannot be read", () => {
    const ctx = {
      getImageData: vi.fn(() => {
        throw new Error("tainted");
      }),
    } as unknown as CanvasRenderingContext2D;
    expect(clipHasAlpha(ctx, 200, 300)).toBe(false);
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

  it("lays film grain source-atop at the look's strength over the gain, and none for a look without", () => {
    const grained = harness();
    paintWalker(grained.surface, grained.video, EPIC, EPIC, 0);
    const fill = grained.log.filter(
      (c) => c.ctx === "main" && c.op === "fillRect",
    );
    // one for the key light, one for the grain
    expect(fill).toHaveLength(2);
    expect(fill[1].comp).toBe("source-atop");
    expect(fill[1].alpha).toBeCloseTo(EPIC.grain / GRAIN_GAIN, 6);
    expect(fill[1].style).toEqual({ pattern: true });
    const plain = harness();
    paintWalker(plain.surface, plain.video, MATTE, MATTE, 0);
    expect(
      plain.log.filter((c) => c.ctx === "main" && c.op === "fillRect"),
    ).toHaveLength(1);
    const none = harness();
    paintWalker(none.surface, none.video, NEUTRAL_LOOK, NEUTRAL_LOOK, 0);
    expect(none.log.some((c) => c.op === "scale")).toBe(false);
  });

  it("scales the grain to one screen pixel and moves it with the frame, the same way for the same frame", () => {
    const at = (cell: number, frame: number) => {
      const h = harness();
      paintWalker(h.surface, h.video, EPIC, EPIC, 0, WALKER_W, WALKER_H, {
        cell,
        frame,
      });
      return {
        scale: h.log.find((c) => c.op === "scale")!.style,
        shift: h.log.find((c) => c.op === "translate")!.style as number[],
      };
    };
    expect(at(3, 5).scale).toBe(3);
    expect(at(0.2, 5).scale).toBe(1);
    expect(at(3, 5).shift).toEqual(at(3, 5).shift);
    expect(at(3, 5).shift).not.toEqual(at(3, 6).shift);
    for (const frame of [0, 1, 17, 64]) {
      const [x, y] = at(2, frame).shift;
      expect(x).toBeLessThanOrEqual(0);
      expect(x).toBeGreaterThan(-2 * GRAIN_TILE * 2);
      expect(y).toBeLessThanOrEqual(0);
    }
  });

  it("blends the grain between two looks by weight", () => {
    const half = harness();
    paintWalker(half.surface, half.video, EPIC, MATTE, 0.5);
    const fill = half.log.filter(
      (c) => c.ctx === "main" && c.op === "fillRect" && c.alpha < 1,
    );
    expect(fill.at(-1)!.alpha).toBeCloseTo((EPIC.grain * 0.5) / GRAIN_GAIN, 6);
    const end = harness();
    paintWalker(end.surface, end.video, EPIC, MATTE, 1);
    expect(end.log.some((c) => c.op === "scale")).toBe(false);
  });

  it("fades the reflection out as the look blends to a matte one", () => {
    const half = harness();
    const r = paintWalker(half.surface, half.video, EPIC, MATTE, 0.5);
    expect(r.gloss).toBeCloseTo(EPIC.gloss * 0.5, 6);
    const done = harness();
    const end = paintWalker(done.surface, done.video, EPIC, MATTE, 1);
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
