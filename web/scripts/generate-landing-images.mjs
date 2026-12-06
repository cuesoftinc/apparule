// Pre-generate responsive WebP variants of the apparule.com landing pictures.
//
// The deploy target serves static files only, so variants are committed
// artifacts: for every entry of PICTURES this emits
// `public/landing/<slug>.w<width>.webp` at the widths src/components/landing/
// LandingImage.tsx puts in its srcset (keep WIDTHS in sync).
//
//   node scripts/generate-landing-images.mjs <folder holding the source pictures> [output folder]
import { existsSync } from "node:fs";
import { mkdir } from "node:fs/promises";
import { fileURLToPath } from "node:url";
import path from "node:path";
import sharp from "sharp"; // next's bundled optional dependency

/** Keep in sync with LANDING_WIDTHS in src/components/landing/LandingImage.tsx. */
const WIDTHS = [480, 960];
const QUALITY = 74;

/** slug: source file name (no extension) inside the source folder */
const PICTURES = {
  "couple-agbada": "04f893",
  "gele-portrait": "0c9140",
  "runway-walk": "26b0dc",
  "feed-ankara-dress": "274fb1",
  "body-your-body": "322296",
  sketch: "3dfbd7",
  "look-ankara-suit": "68f1dd",
  "look-iro-buba": "699098",
  "runway-entrance": "79e21f",
  "body-two-photos": "7fac16",
  "tailor-seams": "8014c1",
  "runway-turn": "8ac5aa",
  "body-outline": "b04649",
  "garment-3d": "bc28a9",
  "body-mesh": "bf2b33",
  "look-kaftan": "bf85b1",
  "ankara-cloths": "c0faec",
  "designer-red-gele": "f0f0ac",
  "runway-pose": "fe2e81",
  "body-still": "body",
};

const [, , source, outArg] = process.argv;
if (!source) {
  console.error(
    "usage: node scripts/generate-landing-images.mjs <source folder>",
  );
  process.exit(1);
}
const out =
  outArg ?? fileURLToPath(new URL("../public/landing/", import.meta.url));
await mkdir(out, { recursive: true });

let files = 0;
for (const [slug, name] of Object.entries(PICTURES)) {
  const file = ["jpg", "png"]
    .map((ext) => path.join(source, `${name}.${ext}`))
    .find((candidate) => existsSync(candidate));
  const meta = await sharp(file).metadata();
  for (const width of WIDTHS) {
    if (width > meta.width && width !== WIDTHS[0]) continue;
    const info = await sharp(file)
      .resize({ width: Math.min(width, meta.width), withoutEnlargement: true })
      .webp({ quality: QUALITY })
      .toFile(path.join(out, `${slug}.w${width}.webp`));
    files += 1;
    console.log(
      `${slug}.w${width}.webp ${info.width}x${info.height} ${(info.size / 1024).toFixed(1)}KB`,
    );
  }
}
console.log(`${files} variants for ${Object.keys(PICTURES).length} pictures`);
