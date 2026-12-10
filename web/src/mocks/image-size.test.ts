// The header reader behind the TEST_MODE square-photo check.
import { describe, expect, it } from "vitest";
import { imageSize, isSquare } from "./image-size";

const png = (w: number, h: number) => {
  const b = new Uint8Array(24);
  b.set([0x89, 0x50, 0x4e, 0x47]);
  new DataView(b.buffer).setUint32(16, w);
  new DataView(b.buffer).setUint32(20, h);
  return b;
};

function jpeg(w: number, h: number) {
  // SOI, an APP0 segment to skip, then a baseline frame header.
  const b = new Uint8Array(2 + 4 + 4 + 2 + 7 + 2);
  b.set([0xff, 0xd8, 0xff, 0xe0, 0x00, 0x04, 0, 0]);
  b.set([0xff, 0xc0, 0x00, 0x0b, 8], 8);
  const v = new DataView(b.buffer);
  v.setUint16(13, h);
  v.setUint16(15, w);
  return b;
}

function webpLossless(w: number, h: number) {
  const b = new Uint8Array(30);
  b.set([
    ...("RIFF" + "\0\0\0\0" + "WEBP" + "VP8L")
      .split("")
      .map((c) => c.charCodeAt(0)),
  ]);
  new DataView(b.buffer).setUint32(21, (w - 1) | ((h - 1) << 14), true);
  return b;
}

describe("imageSize", () => {
  it("reads a PNG", () => {
    expect(imageSize(png(640, 480))).toEqual({ width: 640, height: 480 });
  });
  it("reads a JPEG past its leading segments", () => {
    expect(imageSize(jpeg(300, 200))).toEqual({ width: 300, height: 200 });
  });
  it("reads a lossless WebP", () => {
    expect(imageSize(webpLossless(512, 256))).toEqual({
      width: 512,
      height: 256,
    });
  });
  it("answers null for anything else", () => {
    expect(imageSize(new Uint8Array([1, 2, 3, 4, 5]))).toBeNull();
    expect(imageSize(new Uint8Array(0))).toBeNull();
  });
});

describe("isSquare", () => {
  it("holds within 1% of the longer side", () => {
    expect(isSquare({ width: 100, height: 100 })).toBe(true);
    expect(isSquare({ width: 1000, height: 990 })).toBe(true);
    expect(isSquare({ width: 1000, height: 989 })).toBe(false);
    expect(isSquare({ width: 0, height: 0 })).toBe(false);
  });
});
