// Pre-generate the narrower copies of the landing's cut-outs, clip posters and the Google Play badge, so a
// phone does not fetch the desktop file (the host serves static files only; the copies are committed).
//
//   public/landing/objects/<kind>.w256.webp and .w512.webp   (the file itself is the widest rung)
//   public/landing/clips/<id>-<theme>-<first|last>.w352.avif (the poster itself, 704 wide, is the widest)
//   public/landing/store/google-play.w322.webp               (the png, 564 wide, is the widest)
//
// Keep OBJECT_WIDTHS, POSTER_WIDTH and BADGE_WIDTH in sync with src/components/landing/small-variants.ts.
// Every copy is exactly its labelled width (image-delivery.guard.test.ts checks), and a copy is only made
// where it is narrower than its source. After running: npm run public-assets
import { readdir } from "node:fs/promises";
import { fileURLToPath } from "node:url";
import path from "node:path";
import sharp from "sharp"; // next's bundled optional dependency

const OBJECT_WIDTHS = [256, 512];
const POSTER_WIDTH = 352;
const BADGE_WIDTH = 322;

const root = fileURLToPath(new URL("../public/landing/", import.meta.url));
let made = 0;

async function narrower(input, width, output, encode) {
  const { width: own } = await sharp(input).metadata();
  if (!own || width >= own) return;
  await encode(sharp(input).resize({ width }), output);
  made += 1;
}

for (const file of (await readdir(path.join(root, "objects"))).sort()) {
  if (!/^[a-z-]+\.webp$/.test(file)) continue;
  for (const width of OBJECT_WIDTHS)
    await narrower(
      path.join(root, "objects", file),
      width,
      path.join(root, "objects", file.replace(".webp", `.w${width}.webp`)),
      (s, out) => s.webp({ quality: 80, alphaQuality: 100 }).toFile(out),
    );
}

for (const file of (await readdir(path.join(root, "clips"))).sort()) {
  if (!/-(first|last)\.avif$/.test(file)) continue;
  await narrower(
    path.join(root, "clips", file),
    POSTER_WIDTH,
    path.join(root, "clips", file.replace(".avif", `.w${POSTER_WIDTH}.avif`)),
    (s, out) => s.avif({ quality: 60 }).toFile(out),
  );
}

await narrower(
  path.join(root, "store", "google-play.png"),
  BADGE_WIDTH,
  path.join(root, "store", `google-play.w${BADGE_WIDTH}.webp`),
  (s, out) => s.webp({ quality: 90, alphaQuality: 100 }).toFile(out),
);

console.log(`${made} narrower copies written`);
