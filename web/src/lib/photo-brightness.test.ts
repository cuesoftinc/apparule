import { describe, expect, it } from "vitest";
import { lumaOfPixels, MIN_PHOTO_LUMA, tooDark } from "./photo-brightness";

const flat = (r: number, g: number, b: number, side = 10) => {
  const data = new Uint8ClampedArray(side * side * 4);
  for (let i = 0; i < data.length; i += 4) data.set([r, g, b, 255], i);
  return data;
};

describe("photo brightness", () => {
  it("matches the segmentation service's lower bound", () => {
    expect(MIN_PHOTO_LUMA).toBe(40);
    expect(tooDark(39.9)).toBe(true);
    expect(tooDark(40)).toBe(false);
  });

  it("weights the channels like OpenCV's grayscale", () => {
    expect(lumaOfPixels(flat(255, 0, 0), 10, 10)).toBeCloseTo(76.245, 2);
    expect(lumaOfPixels(flat(0, 255, 0), 10, 10)).toBeCloseTo(149.685, 2);
    expect(lumaOfPixels(flat(0, 0, 255), 10, 10)).toBeCloseTo(29.07, 2);
  });

  it("reads the middle of the frame, not a dark border", () => {
    const side = 10;
    const data = flat(0, 0, 0, side);
    for (let y = 2; y < 8; y++)
      for (let x = 2; x < 8; x++)
        data.set([200, 200, 200, 255], (y * side + x) * 4);
    expect(tooDark(lumaOfPixels(data, side, side))).toBe(false);
    expect(tooDark(lumaOfPixels(flat(20, 20, 20), 10, 10))).toBe(true);
  });
});
