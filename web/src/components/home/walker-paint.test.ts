import { describe, expect, it, vi } from "vitest";
import { NEUTRAL_LOOK, WALKER_LOOKS } from "@/data/fashion-events";
import { WALKER_FEET } from "@/data/walker-feet";
import {
  REFLECTION_MAX,
  WALKER_H,
  WALKER_W,
  createSurface,
  feetAt,
  paintWalker,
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

const EPIC = WALKER_LOOKS["epic-fashion-week"];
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

  it("rims the night and dusk venues at the rim's strength and no others", () => {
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
