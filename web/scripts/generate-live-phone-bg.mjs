// Samples the background colour behind every patch the landing's live phone
// screens draw over a phone picture (light and dark) and writes
// live-bg.json next to live-rects.json. Re-run after a phone picture or a
// rect changes: src/components/landing/motion/live-bg.test.ts samples again
// and fails when the committed file differs.
import { readFileSync, writeFileSync } from "node:fs";
import { pathToFileURL } from "node:url";
import sharp from "sharp";

const dir = new URL("../src/components/landing/motion/", import.meta.url);
const pictures = new URL("../public/landing/", import.meta.url);
const SCREEN = {
  meas: "measurements",
  req: "request-review",
  des: "designer-profile",
  ord: "orders",
  age: "age-and-parent-consent",
  chk: "capture-checking",
  reels: "reels",
};
const INSIDE = /(btn|pill|follow)/;

const hex = (p) => "#" + p.map((v) => v.toString(16).padStart(2, "0")).join("");

/** The light and dark background behind every rect of live-rects.json. */
export async function sampleLiveBackgrounds() {
  const rects = JSON.parse(
    readFileSync(new URL("live-rects.json", dir), "utf8"),
  );
  const out = {};
  let count = 0;
  for (const theme of ["light", "dark"]) {
    const cache = {};
    for (const [key, [x, y, w, h]] of Object.entries(rects)) {
      const screen = SCREEN[key.split(".")[0]];
      if (!screen) continue;
      cache[screen] ??= await sharp(
        new URL(`phone-${screen}-${theme}.w411.webp`, pictures).pathname,
      )
        .raw()
        .toBuffer({ resolveWithObject: true });
      const { data, info } = cache[screen];
      const at = (px, py) => {
        const ix = Math.min(
          info.width - 1,
          Math.round((px / 100) * info.width),
        );
        const iy = Math.min(
          info.height - 1,
          Math.round((py / 100) * info.height),
        );
        const i = (iy * info.width + ix) * info.channels;
        return [data[i], data[i + 1], data[i + 2]];
      };
      const cy = y + h / 2;
      const [a, b] = INSIDE.test(key)
        ? [at(x + 1.4, cy), at(x + w - 1.4, cy)]
        : [at(x - 0.9, cy), at(x + w + 0.9, cy)];
      const mid = a.map((v, k) => Math.round((v + b[k]) / 2));
      (out[key] ??= [])[theme === "light" ? 0 : 1] = hex(mid);
      count += 1;
    }
  }
  if (count === 0) throw new Error("no patch sampled");
  return out;
}

if (
  process.argv[1] &&
  import.meta.url === pathToFileURL(process.argv[1]).href
) {
  const out = await sampleLiveBackgrounds();
  writeFileSync(
    new URL("live-bg.json", dir),
    JSON.stringify(out, null, 2) + "\n",
  );
  console.log(`${Object.keys(out).length} patches sampled`);
}
