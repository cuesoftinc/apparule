import { describe, expect, it, vi } from "vitest";
import { clipHasAlpha, clipHasFigure } from "./clip-alpha";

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

describe("clipHasFigure", () => {
  const centre = (alpha: number) =>
    ({
      getImageData: vi.fn(() => ({
        data: new Uint8ClampedArray([9, 9, 9, 0, 9, 9, 9, alpha]),
      })),
    }) as unknown as CanvasRenderingContext2D;

  it("reads the centre column and passes a frame with any alpha there", () => {
    const ctx = centre(255);
    expect(clipHasFigure(ctx, 200, 300)).toBe(true);
    expect(ctx.getImageData).toHaveBeenCalledWith(92, 135, 16, 16);
  });

  it("fails an empty draw and a canvas that cannot be read", () => {
    expect(clipHasFigure(centre(0), 200, 300)).toBe(false);
    const tainted = {
      getImageData: vi.fn(() => {
        throw new Error("tainted");
      }),
    } as unknown as CanvasRenderingContext2D;
    expect(clipHasFigure(tainted, 200, 300)).toBe(false);
  });
});
