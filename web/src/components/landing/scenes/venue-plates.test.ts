// @vitest-environment node
// The shipped venue plates, decoded and read through the render's own camera: the runway band
// (the lacquer, its edge lights and apron), the doorway, and everything else (seating, walls);
// and the HDRs of the hall that light the walker.
import { readFileSync } from "node:fs";
import { join } from "node:path";
import sharp from "sharp";
import { describe, expect, it } from "vitest";
import { screenY, VENUE } from "./venue";

const TAN = Math.tan((VENUE.fov * Math.PI) / 360);
const WALL = 21;

async function readPlate(mode: "light" | "dark") {
  const file = join(process.cwd(), "public", VENUE.plates[mode]);
  const { data, info } = await sharp(file)
    .removeAlpha()
    .raw()
    .toBuffer({ resolveWithObject: true });
  return { data, width: info.width, height: info.height };
}

type Plate = Awaited<ReturnType<typeof readPlate>>;

/** Reads every pixel once and sums it by where it falls in the venue. */
function survey(plate: Plate) {
  const { data, width, height } = plate;
  const aspect = width / height;
  const half = (metres: number, d: number) => metres / d / TAN / aspect;
  const doorBottom = screenY(-0.3, WALL);
  const doorTop = screenY(5.4, WALL);
  const out = {
    pixels: width * height,
    seating: 0,
    hot: [] as string[],
    door: { n: 0, luma: 0, r: 0, b: 0, sq: 0, burnt: 0 },
    // the backstage seen through the door, inside its frame
    inner: { n: 0, luma: 0, sq: 0 },
    // the lacquer's middle and its sides, 6 m to 12 m out
    streak: { middle: 0, n: 0, side: 0, m: 0 },
    // the brightest pixel on the edge lines, and at the frame's foot
    strip: 0,
    foot: 0,
    walk: { n: 0, luma: 0 },
    // luma by half metre of the walk
    bins: new Map<number, { n: number; luma: number }>(),
  };
  const luma = new Float32Array(width * height);
  for (let i = 0; i < width * height; i++)
    luma[i] =
      0.2126 * data[i * 3] +
      0.7152 * data[i * 3 + 1] +
      0.0722 * data[i * 3 + 2];
  const innerTop = screenY(4.2, WALL);
  const innerBottom = screenY(0.6, WALL);
  for (let y = 0; y < height; y++) {
    const ndy = 1 - ((y + 0.5) / height) * 2;
    const below = (ndy + 2 * VENUE.shiftY) * TAN;
    const d = below < 0 ? -VENUE.eye / below : Infinity;
    for (let x = 0; x < width; x++) {
      const ndx = ((x + 0.5) / width) * 2 - 1;
      const i = (y * width + x) * 3;
      const [r, , b] = [data[i], data[i + 1], data[i + 2]];
      const l = luma[y * width + x];
      const onRunway =
        d <= WALL + 0.2 && Math.abs(ndx) <= half(1.45, Math.min(d, WALL + 0.2));
      const inDoor =
        Math.abs(ndx) <= half(2.1, WALL) && ndy >= doorBottom && ndy <= doorTop;
      if (
        onRunway &&
        d <= WALL &&
        Math.abs(Math.abs(ndx) - half(1.15, d)) <=
          Math.max(2.5 / width, half(0.03, d))
      )
        out.strip = Math.max(out.strip, l);
      if (onRunway && y >= height * 0.96) out.foot = Math.max(out.foot, l);
      if (
        Math.abs(ndx) <= half(1.2, WALL) &&
        ndy >= innerBottom &&
        ndy <= innerTop
      ) {
        out.inner.n += 1;
        out.inner.luma += l;
        out.inner.sq += l * l;
      }
      if (onRunway && d >= 6 && d <= 12) {
        if (Math.abs(ndx) <= half(0.3, d)) {
          out.streak.middle += l;
          out.streak.n += 1;
        } else if (
          Math.abs(ndx) >= half(0.6, d) &&
          Math.abs(ndx) <= half(0.9, d)
        ) {
          out.streak.side += l;
          out.streak.m += 1;
        }
      }
      if (onRunway) {
        if (d >= 5 && d <= 18 && Math.abs(ndx) <= half(1.0, d)) {
          out.walk.n += 1;
          out.walk.luma += l;
          const key = Math.floor(d * 2);
          const bin = out.bins.get(key) ?? { n: 0, luma: 0 };
          bin.n += 1;
          bin.luma += l;
          out.bins.set(key, bin);
        }
      } else if (inDoor) {
        out.door.n += 1;
        out.door.luma += l;
        out.door.r += r;
        out.door.b += b;
        out.door.sq += l * l;
        if (l >= 250) out.door.burnt += 1;
      } else {
        out.seating += 1;
        // a lamp, a phone screen or an emissive box left in the crowd burns to white
        if (l >= 245) out.hot.push(`${x},${y}`);
      }
    }
  }
  return out;
}

describe.each(["light", "dark"] as const)("the %s plate", (mode) => {
  it("has no stray light in the seating or on the walls", async () => {
    const plate = survey(await readPlate(mode));
    expect(plate.seating).toBeGreaterThan(plate.pixels * 0.4);
    expect(
      plate.hot.slice(0, 5),
      `${plate.hot.length} burnt pixels outside the runway and the doorway`,
    ).toEqual([]);
  });
});

/**
 * The hardest left-to-right step in the lacquer where she walks (3.6 m to 10 m out), on the plate
 * blurred over 9 by 9 pixels so the film grain never counts: a hard-edged card reads high, soft
 * pools and reflections low.
 */
function hardestEdge(plate: Plate): number {
  const { data, width: w, height: h } = plate;
  const sums = new Float64Array((w + 1) * (h + 1));
  for (let y = 0; y < h; y++) {
    let row = 0;
    for (let x = 0; x < w; x++) {
      const i = (y * w + x) * 3;
      row += 0.2126 * data[i] + 0.7152 * data[i + 1] + 0.0722 * data[i + 2];
      sums[(y + 1) * (w + 1) + x + 1] = sums[y * (w + 1) + x + 1] + row;
    }
  }
  const R = 4;
  const box = (x: number, y: number) => {
    const x0 = Math.max(0, x - R);
    const x1 = Math.min(w, x + R + 1);
    const y0 = Math.max(0, y - R);
    const y1 = Math.min(h, y + R + 1);
    const total =
      sums[y1 * (w + 1) + x1] -
      sums[y0 * (w + 1) + x1] -
      sums[y1 * (w + 1) + x0] +
      sums[y0 * (w + 1) + x0];
    return total / ((x1 - x0) * (y1 - y0));
  };
  const aspect = w / h;
  let step = 0;
  for (let y = 0; y < h; y++) {
    const below = (1 - ((y + 0.5) / h) * 2 + 2 * VENUE.shiftY) * TAN;
    if (below >= 0) continue;
    const d = -VENUE.eye / below;
    if (d < 3.6 || d > 10) continue;
    for (let x = 0; x + 6 < w; x++) {
      const ndx = ((x + 0.5) / w) * 2 - 1;
      if (Math.abs(ndx) > 0.85 / d / TAN / aspect) continue;
      step = Math.max(step, Math.abs(box(x, y) - box(x + 6, y)));
    }
  }
  return step;
}

describe("the lacquer", () => {
  it("has no hard-edged card on it in Dark where she walks: only soft pools", async () => {
    // the first pass's Dark plate read 11.6 (the far lamps' gloss at the frame's foot), a render
    // with the backstage light in the gloss 32 (a bright card on the near runway); this one 2.9
    expect(hardestEdge(await readPlate("dark"))).toBeLessThan(6);
  });

  it("shows the backstage doorway's reflection down the middle in Light, not a smeared gradient", async () => {
    const plate = survey(await readPlate("light"));
    // the middle of the walk against its sides, 6 m to 12 m out (the first pass read 18.5)
    expect(
      plate.streak.middle / plate.streak.n - plate.streak.side / plate.streak.m,
    ).toBeGreaterThan(28);
  });
});

describe("theme", () => {
  it("is truly dark in Dark: dark lacquer with lit pools, and a dark doorway", async () => {
    const plate = survey(await readPlate("dark"));
    expect(plate.walk.n).toBeGreaterThan(1000);
    // the old plate read 164 here: a lit grey runway
    expect(plate.walk.luma / plate.walk.n).toBeLessThan(80);
    expect(plate.door.luma / plate.door.n).toBeLessThan(48);
    // the pools: the brightest half metre of the walk against the dimmest
    const profile = [...plate.bins.values()].map((bin) => bin.luma / bin.n);
    expect(Math.max(...profile) / Math.min(...profile)).toBeGreaterThan(1.5);
    // the edge lines are soft warm lines, never the hottest thing in the frame (the first pass's
    // read 247), and nothing glows at the frame's foot (the far lamps' gloss read 194 there)
    expect(plate.strip).toBeLessThan(190);
    expect(plate.foot).toBeLessThan(140);
  });

  it("is warm and pale in Light", async () => {
    const plate = survey(await readPlate("light"));
    expect(plate.walk.luma / plate.walk.n).toBeGreaterThan(150);
    expect(plate.door.luma / plate.door.n).toBeGreaterThan(140);
    expect(plate.door.r).toBeGreaterThan(plate.door.b);
    // backstage has depth (a lit drape, its folds, haze), not a flat glowing card (the first
    // pass read 11.3), and never burns out
    const mean = plate.inner.luma / plate.inner.n;
    expect(
      Math.sqrt(plate.inner.sq / plate.inner.n - mean * mean),
    ).toBeGreaterThan(18);
    expect(plate.door.burnt / plate.door.n).toBeLessThan(0.02);
  });
});

describe.each(["light", "dark"] as const)("the %s hall light", (mode) => {
  it("is an equirectangular HDR of the venue, 512 by 256", () => {
    const file = readFileSync(join(process.cwd(), "public", VENUE.env[mode]));
    const head = file.subarray(0, 200).toString("latin1");
    expect(head.startsWith("#?RADIANCE")).toBe(true);
    expect(head).toMatch(/FORMAT=32-bit_rle_rgbe/);
    expect(head).toMatch(/-Y 256 \+X 512/);
  });
});
