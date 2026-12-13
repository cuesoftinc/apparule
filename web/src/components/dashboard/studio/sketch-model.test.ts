import { describe, expect, it, vi } from "vitest";
import {
  SKETCH_HEIGHT,
  SKETCH_WIDTH,
  drawStrokes,
  strokesToPng,
  toSketchPoint,
  undoStroke,
  type PngCanvas,
  type Stroke,
} from "./sketch-model";

const stroke = (points: [number, number][], colour = "#26262B"): Stroke => ({
  colour,
  width: 7,
  points,
});

function fakeCtx() {
  return {
    fillStyle: "",
    strokeStyle: "",
    lineWidth: 0,
    lineCap: "butt",
    lineJoin: "miter",
    fillRect: vi.fn(),
    beginPath: vi.fn(),
    moveTo: vi.fn(),
    lineTo: vi.fn(),
    stroke: vi.fn(),
    arc: vi.fn(),
    fill: vi.fn(),
  } as unknown as CanvasRenderingContext2D &
    Record<string, ReturnType<typeof vi.fn>>;
}

describe("sketch model", () => {
  it("paints white paper, then a line per stroke and a dot for a tap", () => {
    const ctx = fakeCtx();
    drawStrokes(ctx, [
      stroke([
        [0, 0],
        [10, 10],
        [20, 5],
      ]),
      stroke([[50, 50]]),
    ]);
    expect(ctx.fillRect).toHaveBeenCalledWith(
      0,
      0,
      SKETCH_WIDTH,
      SKETCH_HEIGHT,
    );
    expect(ctx.moveTo).toHaveBeenCalledWith(0, 0);
    expect(ctx.lineTo).toHaveBeenCalledTimes(2);
    expect(ctx.stroke).toHaveBeenCalledTimes(1);
    expect(ctx.arc).toHaveBeenCalledWith(50, 50, 3.5, 0, Math.PI * 2);
  });

  it("undoes the last stroke only, and clearing is an empty list", () => {
    const a = stroke([[1, 1]]);
    const b = stroke([[2, 2]]);
    expect(undoStroke([a, b])).toEqual([a]);
    expect(undoStroke([])).toEqual([]);
  });

  it("maps a pointer on the displayed pad into sketch space, clamped", () => {
    const rect = { left: 100, top: 50, width: 512, height: 640 };
    expect(toSketchPoint(356, 370, rect)).toEqual([512, 640]);
    expect(toSketchPoint(0, 0, rect)).toEqual([0, 0]);
    expect(toSketchPoint(9999, 9999, rect)).toEqual([
      SKETCH_WIDTH,
      SKETCH_HEIGHT,
    ]);
  });

  it("exports the strokes as one PNG file", async () => {
    const ctx = fakeCtx();
    const canvas: PngCanvas = {
      width: 0,
      height: 0,
      getContext: () => ctx,
      toBlob: (done, type) => done(new Blob(["png"], { type })),
    };
    const file = await strokesToPng([stroke([[1, 1]])], () => canvas);
    expect(file.name).toBe("sketch.png");
    expect(file.type).toBe("image/png");
    expect(canvas.width).toBe(SKETCH_WIDTH);
    expect(canvas.height).toBe(SKETCH_HEIGHT);
    expect(ctx.fillRect).toHaveBeenCalled();
  });

  it("rejects when the canvas cannot draw or save", async () => {
    const noCtx: PngCanvas = {
      width: 0,
      height: 0,
      getContext: () => null,
      toBlob: () => {},
    };
    await expect(strokesToPng([], () => noCtx)).rejects.toThrow(/drawn/);
    const noBlob: PngCanvas = {
      ...noCtx,
      getContext: () => fakeCtx(),
      toBlob: (done) => done(null),
    };
    await expect(strokesToPng([], () => noBlob)).rejects.toThrow(/saved/);
  });
});
