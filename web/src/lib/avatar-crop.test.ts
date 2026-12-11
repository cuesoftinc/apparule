// The profile photo's crop maths: the stage shows a square of the source,
// the written side is capped at 1024 and never above the source's pixels,
// and the canvas encoder draws exactly that square.
import { afterEach, describe, expect, it, vi } from "vitest";
import {
  AVATAR_MAX_SIDE,
  AVATAR_MAX_ZOOM,
  clampView,
  coverScale,
  cropRect,
  encodeSquareJpeg,
  outputSide,
} from "./avatar-crop";

const STAGE = 288;
const WIDE = { width: 2000, height: 1000 };

describe("cropRect", () => {
  it("centres a landscape photo at zoom 1", () => {
    const rect = cropRect({ zoom: 1, x: 0, y: 0 }, WIDE, STAGE);
    expect(rect.side).toBeCloseTo(1000);
    expect(rect.sx).toBeCloseTo(500);
    expect(rect.sy).toBeCloseTo(0);
  });

  it("shows half the side at zoom 2", () => {
    const rect = cropRect({ zoom: 2, x: 0, y: 0 }, WIDE, STAGE);
    expect(rect.side).toBeCloseTo(500);
    expect(rect.sx).toBeCloseTo(750);
    expect(rect.sy).toBeCloseTo(250);
  });

  it("moves the square the way the photo is dragged", () => {
    const left = cropRect({ zoom: 1, x: -100, y: 0 }, WIDE, STAGE);
    expect(left.sx).toBeCloseTo(500 + 100 / coverScale(WIDE, STAGE));
  });

  it("never leaves the photo", () => {
    const far = cropRect({ zoom: 1, x: -9999, y: 9999 }, WIDE, STAGE);
    expect(far.sx).toBeCloseTo(1000);
    expect(far.sy).toBeCloseTo(0);
    const deep = cropRect({ zoom: 99, x: 0, y: 0 }, WIDE, STAGE);
    expect(deep.side).toBeCloseTo(1000 / AVATAR_MAX_ZOOM);
  });
});

describe("clampView", () => {
  it("keeps the zoom between 1 and the maximum", () => {
    expect(clampView({ zoom: 0.2, x: 0, y: 0 }, WIDE, STAGE).zoom).toBe(1);
    expect(clampView({ zoom: 9, x: 0, y: 0 }, WIDE, STAGE).zoom).toBe(
      AVATAR_MAX_ZOOM,
    );
  });

  it("leaves no room to move across a square photo at zoom 1", () => {
    const view = clampView(
      { zoom: 1, x: 50, y: -50 },
      { width: 500, height: 500 },
      STAGE,
    );
    expect(view.x).toBeCloseTo(0);
    expect(view.y).toBeCloseTo(0);
  });
});

describe("outputSide", () => {
  it("caps at 1024", () => {
    expect(outputSide(3000)).toBe(AVATAR_MAX_SIDE);
  });

  it("never upscales a smaller source", () => {
    expect(outputSide(300.7)).toBe(300);
    expect(outputSide(64)).toBe(64);
  });

  it("is never below 1 px", () => {
    expect(outputSide(0.2)).toBe(1);
  });
});

describe("encodeSquareJpeg", () => {
  afterEach(() => vi.restoreAllMocks());

  it("draws the square onto a square canvas and returns a JPEG", async () => {
    const drawImage = vi.fn();
    const context = {
      fillRect: vi.fn(),
      drawImage,
      fillStyle: "",
      imageSmoothingQuality: "",
    };
    vi.spyOn(HTMLCanvasElement.prototype, "getContext").mockReturnValue(
      context as unknown as CanvasRenderingContext2D,
    );
    let type = "";
    vi.spyOn(HTMLCanvasElement.prototype, "toBlob").mockImplementation(
      function (this: HTMLCanvasElement, callback, mime) {
        type = String(mime);
        expect([this.width, this.height]).toEqual([512, 512]);
        callback(new Blob(["jpeg"], { type: "image/jpeg" }));
      },
    );
    const image = document.createElement("img");
    const blob = await encodeSquareJpeg({
      image,
      sx: 10,
      sy: 20,
      side: 512,
      size: 512,
    });
    expect(blob.type).toBe("image/jpeg");
    expect(type).toBe("image/jpeg");
    expect(drawImage).toHaveBeenCalledWith(
      image,
      10,
      20,
      512,
      512,
      0,
      0,
      512,
      512,
    );
  });

  it("rejects when the canvas cannot draw", async () => {
    vi.spyOn(HTMLCanvasElement.prototype, "getContext").mockReturnValue(null);
    await expect(
      encodeSquareJpeg({
        image: document.createElement("img"),
        sx: 0,
        sy: 0,
        side: 10,
        size: 10,
      }),
    ).rejects.toThrow("canvas_unavailable");
  });

  it("rejects when the browser returns no picture", async () => {
    vi.spyOn(HTMLCanvasElement.prototype, "getContext").mockReturnValue({
      fillRect: vi.fn(),
      drawImage: vi.fn(),
    } as unknown as CanvasRenderingContext2D);
    vi.spyOn(HTMLCanvasElement.prototype, "toBlob").mockImplementation(
      (callback) => callback(null),
    );
    await expect(
      encodeSquareJpeg({
        image: document.createElement("img"),
        sx: 0,
        sy: 0,
        side: 10,
        size: 10,
      }),
    ).rejects.toThrow("encode_failed");
  });
});
