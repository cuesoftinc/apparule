// @vitest-environment node
// The shipped venue plates, decoded and read through the render's own camera: the runway band
// (the lacquer, its edge lights and apron), the doorway, and everything else (seating, walls).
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
    door: { n: 0, luma: 0, r: 0, b: 0 },
    walk: { n: 0, luma: 0 },
    // luma by half metre of the walk
    bins: new Map<number, { n: number; luma: number }>(),
  };
  for (let y = 0; y < height; y++) {
    const ndy = 1 - ((y + 0.5) / height) * 2;
    const below = (ndy + 2 * VENUE.shiftY) * TAN;
    const d = below < 0 ? -VENUE.eye / below : Infinity;
    for (let x = 0; x < width; x++) {
      const ndx = ((x + 0.5) / width) * 2 - 1;
      const i = (y * width + x) * 3;
      const [r, g, b] = [data[i], data[i + 1], data[i + 2]];
      const luma = 0.2126 * r + 0.7152 * g + 0.0722 * b;
      const onRunway =
        d <= WALL + 0.2 && Math.abs(ndx) <= half(1.45, Math.min(d, WALL + 0.2));
      const inDoor =
        Math.abs(ndx) <= half(2.1, WALL) && ndy >= doorBottom && ndy <= doorTop;
      if (onRunway) {
        if (d >= 5 && d <= 18 && Math.abs(ndx) <= half(1.0, d)) {
          out.walk.n += 1;
          out.walk.luma += luma;
          const key = Math.floor(d * 2);
          const bin = out.bins.get(key) ?? { n: 0, luma: 0 };
          bin.n += 1;
          bin.luma += luma;
          out.bins.set(key, bin);
        }
      } else if (inDoor) {
        out.door.n += 1;
        out.door.luma += luma;
        out.door.r += r;
        out.door.b += b;
      } else {
        out.seating += 1;
        // a lamp, a phone screen or an emissive box left in the crowd burns to white
        if (luma >= 245) out.hot.push(`${x},${y}`);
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
  });

  it("is warm and pale in Light", async () => {
    const plate = survey(await readPlate("light"));
    expect(plate.walk.luma / plate.walk.n).toBeGreaterThan(150);
    expect(plate.door.luma / plate.door.n).toBeGreaterThan(140);
    expect(plate.door.r).toBeGreaterThan(plate.door.b);
  });
});
