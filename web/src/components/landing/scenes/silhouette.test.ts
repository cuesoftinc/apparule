import { describe, expect, it } from "vitest";
import { personMask } from "./silhouette";

const W = 60;
const H = 100;

// A grey backdrop with a person in grey clothes: a torso a few levels off the
// backdrop, two legs with a gap between them, a dark shadow under the feet.
function photo(): Uint8ClampedArray {
  const data = new Uint8ClampedArray(W * H * 4);
  for (let y = 0; y < H; y++)
    for (let x = 0; x < W; x++) {
      let level = 200;
      if (y > 20 && y < 60 && x > 20 && x < 40) level = 190;
      if (y >= 60 && y < 92 && ((x > 20 && x < 27) || (x > 33 && x < 40)))
        level = 188;
      if (y >= 96 && x > 14 && x < 46) level = 150;
      const i = (y * W + x) * 4;
      data[i] = data[i + 1] = data[i + 2] = level;
      data[i + 3] = 255;
    }
  return data;
}

describe("personMask", () => {
  const mask = personMask(photo(), W, H);
  const at = (x: number, y: number) => mask[y * W + x];

  it("takes clothes the colour of the backdrop by their edges", () => {
    expect(at(30, 40)).toBe(1);
    expect(at(23, 75)).toBe(1);
    expect(at(37, 75)).toBe(1);
  });

  it("leaves the backdrop and the gap between the legs out", () => {
    expect(at(5, 40)).toBe(0);
    expect(at(55, 10)).toBe(0);
    expect(at(30, 75)).toBe(0);
  });
});
