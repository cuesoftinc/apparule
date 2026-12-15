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
/** Keep in sync with LANDING_EXTRA_WIDTHS in src/components/landing/landing-pictures.ts. */
const EXTRA_WIDTHS = { "feed-ankara-dress": [640] };
/** Keep in sync with LANDING_AVIF: these also get an AVIF at every width. */
const AVIF = ["feed-ankara-dress"];
const QUALITY = 74;

/** slug: source file name (no extension) inside the source folder */
const PICTURES = {
  "couple-agbada": "04f893",
  "gele-portrait": "0c9140",
  "feed-ankara-dress": "274fb1",
  "look-ankara-suit": "68f1dd",
  "look-kaftan": "bf85b1",
  "designer-red-gele": "f0f0ac",
  "look-red-carpet": "ifeoma-red-gown",
  "market-ankara-suit": "worn-imani.carter-ytc-co-ord",
  "market-iro-buba": "iyabo-adire-iro",
  "market-kaftan": "salimata-kaftan-lin",
  "designer-atelier": "salimata-atelier",
  "sponsored-agbada": "iyabo-agbada-royal",
  "sponsored-ankara": "ytc-ankara-bomber",
  "sponsored-iro-buba": "awa-wax-ensemble",
};

/** Phone Mockup variants of Figma file A (Components page): slug is `phone-<screen>-<theme>`, the source is `<slug>.png` exported at scale 2. */
const PHONE_SCREENS = ["feed"];
/** Screens of the iOS pages of file A that no Phone Mockup variant holds yet: the source `<slug>.png` is the 393 by 852 screen alone, laid into the frame box at the screen's place. */
const SCREEN_ONLY = [
  "capture",
  "measurements",
  "body",
  "try-on",
  "request",
  "designer-profile",
  "orders",
  "vault",
  "reels",
];
const PHONE_THEMES = ["light", "dark"];
/** The screen inside the 411 by 869 frame box (src/components/landing/device/DeviceFrame.tsx SCREEN). */
const SCREEN_BOX = { x: 9, y: 8, width: 393, height: 852 };
/** Keep in sync with PHONE_WIDTHS in src/components/landing/landing-pictures.ts. */
const PHONE_WIDTHS = [411, 822];
const PHONE_HEIGHT = 1738;
const PHONE_QUALITY = 86;

/**
 * The Figma export of a Phone Mockup is flattened on white: flood the white
 * outside the bezel to transparent and turn the antialiased rim into alpha of
 * the bezel colour, so the phone sits on any ground.
 */
async function cutOutside(file) {
  const { data, info } = await sharp(file)
    .ensureAlpha()
    .raw()
    .toBuffer({ resolveWithObject: true });
  const { width, height } = info;
  const at = (x, y) => (y * width + x) * 4;
  const white = (i) =>
    data[i] >= 253 && data[i + 1] >= 253 && data[i + 2] >= 253;
  const outside = new Uint8Array(width * height);
  const stack = [];
  const push = (x, y) => {
    if (x < 0 || y < 0 || x >= width || y >= height) return;
    if (outside[y * width + x] || !white(at(x, y))) return;
    outside[y * width + x] = 1;
    stack.push(x, y);
  };
  for (let x = 0; x < width; x += 1) {
    push(x, 0);
    push(x, height - 1);
  }
  for (let y = 0; y < height; y += 1) {
    push(0, y);
    push(width - 1, y);
  }
  while (stack.length) {
    const y = stack.pop();
    const x = stack.pop();
    push(x + 1, y);
    push(x - 1, y);
    push(x, y + 1);
    push(x, y - 1);
  }
  const rim = at(5, height >> 1);
  const bezel = [data[rim], data[rim + 1], data[rim + 2]];
  const channel = bezel.indexOf(Math.min(...bezel));
  let cleared = 0;
  for (let i = 0; i < width * height; i += 1)
    if (outside[i]) {
      data[i * 4 + 3] = 0;
      cleared += 1;
    }
  for (let pass = 0; pass < 2; pass += 1) {
    const rimPixels = [];
    for (let y = 1; y < height - 1; y += 1)
      for (let x = 1; x < width - 1; x += 1) {
        const i = y * width + x;
        if (data[i * 4 + 3] === 0) continue;
        const touches =
          data[(i - 1) * 4 + 3] === 0 ||
          data[(i + 1) * 4 + 3] === 0 ||
          data[(i - width) * 4 + 3] === 0 ||
          data[(i + width) * 4 + 3] === 0;
        if (touches) rimPixels.push(i);
      }
    for (const i of rimPixels) {
      const alpha = Math.min(
        1,
        Math.max(0, (255 - data[i * 4 + channel]) / (255 - bezel[channel])),
      );
      if (alpha >= 0.98) continue;
      data[i * 4] = bezel[0];
      data[i * 4 + 1] = bezel[1];
      data[i * 4 + 2] = bezel[2];
      data[i * 4 + 3] = Math.round(alpha * 255);
    }
  }
  if (cleared < width * height * 0.0005)
    throw new Error(`${file}: no white outside the bezel found`);
  return sharp(data, { raw: { width, height, channels: 4 } })
    .png()
    .toBuffer();
}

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
  for (const width of [...WIDTHS, ...(EXTRA_WIDTHS[slug] ?? [])]) {
    if (width > meta.width && width !== WIDTHS[0]) continue;
    const info = await sharp(file)
      .resize({ width: Math.min(width, meta.width), withoutEnlargement: true })
      .webp({ quality: QUALITY })
      .toFile(path.join(out, `${slug}.w${width}.webp`));
    if (AVIF.includes(slug))
      await sharp(file)
        .resize({
          width: Math.min(width, meta.width),
          withoutEnlargement: true,
        })
        .avif({ quality: 50, effort: 6 })
        .toFile(path.join(out, `${slug}.w${width}.avif`));
    files += 1;
    console.log(
      `${slug}.w${width}.webp ${info.width}x${info.height} ${(info.size / 1024).toFixed(1)}KB`,
    );
  }
}
/** A screen alone, laid on a clear frame box at the screen's place (the device draws its own bezel). */
async function inFrame(file) {
  const scale = PHONE_WIDTHS[1] / 411;
  const screen = await sharp(file)
    .resize({
      width: Math.round(SCREEN_BOX.width * scale),
      height: Math.round(SCREEN_BOX.height * scale),
      fit: "fill",
      kernel: "lanczos3",
    })
    .png()
    .toBuffer();
  return sharp({
    create: {
      width: PHONE_WIDTHS[1],
      height: PHONE_HEIGHT,
      channels: 4,
      background: { r: 0, g: 0, b: 0, alpha: 0 },
    },
  })
    .composite([
      {
        input: screen,
        left: Math.round(SCREEN_BOX.x * scale),
        top: Math.round(SCREEN_BOX.y * scale),
      },
    ])
    .png()
    .toBuffer();
}

for (const screen of [...PHONE_SCREENS, ...SCREEN_ONLY])
  for (const theme of PHONE_THEMES) {
    const slug = `phone-${screen}-${theme}`;
    const file = path.join(source, `${slug}.png`);
    const cut = SCREEN_ONLY.includes(screen)
      ? await inFrame(file)
      : await cutOutside(file);
    for (const width of PHONE_WIDTHS) {
      const info = await sharp(cut)
        .resize({
          width,
          height: Math.round((width * PHONE_HEIGHT) / PHONE_WIDTHS[1]),
          fit: "fill",
        })
        .webp({ quality: PHONE_QUALITY, alphaQuality: 100 })
        .toFile(path.join(out, `${slug}.w${width}.webp`));
      files += 1;
      console.log(
        `${slug}.w${width}.webp ${info.width}x${info.height} ${(info.size / 1024).toFixed(1)}KB`,
      );
    }
  }
console.log(
  `${files} variants for ${Object.keys(PICTURES).length} pictures and ${(PHONE_SCREENS.length + SCREEN_ONLY.length) * PHONE_THEMES.length} phone screens`,
);
