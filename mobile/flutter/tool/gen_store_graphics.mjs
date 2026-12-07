/**
 * gen_store_graphics.mjs — the store listing graphics, exported from the
 * approved brand sources (the sibling of tool/gen_brand_assets.mjs):
 *
 *   store/app-store/app-store-icon-1024.png   1024 x 1024, no alpha, square
 *                                             corners: the pixels of
 *                                             assets/brand/icon_ios.png
 *   store/google-play/play-icon-512.png       512 x 512, 32-bit with alpha
 *                                             (fully opaque), square corners,
 *                                             icon_ios.png scaled down
 *   store/google-play/feature-graphic-1024x500.png
 *                                             1024 x 500, 24-bit, no alpha:
 *                                             the wordmark, the landing
 *                                             eyebrow and headline
 *
 * The feature graphic's words are read from the landing copy
 * (web/src/components/landing/landing-content.ts, HERO), never typed here;
 * its type is the landing's (Space Grotesk 700, Plus Jakarta Sans 600, the
 * fonts committed in assets/fonts/) and its colours the landing tokens
 * (web/src/design/landing-tokens.css), quoted by value.
 *
 * Run from mobile/flutter/:
 *   node tool/gen_store_graphics.mjs
 * Chromium and sharp come from web/node_modules; a worktree without
 * node_modules points NODE_PATH at the integration worktree's
 * web/node_modules. Ends with measured checks; exits 3 when one fails.
 */

import { createHash } from "node:crypto";
import { mkdirSync, readFileSync, statSync, writeFileSync } from "node:fs";
import { createRequire } from "node:module";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const flutterRoot = path.resolve(__dirname, "..");
const repoRoot = path.resolve(flutterRoot, "..", "..");
const brandDir = path.join(flutterRoot, "assets", "brand");
const fontDir = path.join(flutterRoot, "assets", "fonts");
const storeDir = path.join(flutterRoot, "store");

const require = createRequire(path.join(repoRoot, "web", "package.json"));
const { chromium } = require("@playwright/test");
const sharp = require("sharp");

const ACCENT = [0x6d, 0x5b, 0xe8]; // accent/default
const GROUND = "#EEF1F6"; // bg/ground, the landing hero's tone
const TEXT = "#1E2433"; // text/primary, the hero headline
const ACCENT_PRESSED = "#5B49D6"; // accent/pressed, the eyebrow ink

const FEATURE = { width: 1024, height: 500 };
// Play crops and overlays the feature graphic's edges on some surfaces, so
// every word stays inside this margin.
const SAFE_X = 96;
const SAFE_Y = 64;
const PLAY_ICON_MAX_BYTES = 1024 * 1024;

const OUT = {
  appStoreIcon: path.join(storeDir, "app-store", "app-store-icon-1024.png"),
  playIcon: path.join(storeDir, "google-play", "play-icon-512.png"),
  feature: path.join(storeDir, "google-play", "feature-graphic-1024x500.png"),
};

/** HERO.eyebrow and HERO.headline, exactly as the landing ships them. */
function heroCopy() {
  const file = path.join(
    repoRoot,
    "web",
    "src",
    "components",
    "landing",
    "landing-content.ts",
  );
  const src = readFileSync(file, "utf8");
  const hero = src.match(/export const HERO = \{([\s\S]*?)\} as const;/)?.[1];
  const field = (name) => hero?.match(new RegExp(`${name}: "([^"]+)"`))?.[1];
  const eyebrow = field("eyebrow");
  const headline = field("headline");
  if (!eyebrow || !headline) {
    throw new Error(`${file}: HERO.eyebrow or HERO.headline not found`);
  }
  return { eyebrow, headline };
}

const fontFace = (family, weight, file) =>
  `@font-face{font-family:"${family}";font-weight:${weight};src:url(data:font/ttf;base64,${readFileSync(
    path.join(fontDir, file),
  ).toString("base64")}) format("truetype")}`;

const escapeHtml = (s) =>
  s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");

function featureHtml({ eyebrow, headline }) {
  const wordmark = readFileSync(
    path.join(brandDir, "src", "wordmark-light.svg"),
    "utf8",
  )
    .replace(/<title>[^<]*<\/title>/, "")
    .replace(/ width="[^"]+" height="[^"]+"/, ' height="52"');
  return `<!doctype html><html><head><style>
${fontFace("Space Grotesk", 700, "SpaceGrotesk-Bold.ttf")}
${fontFace("Plus Jakarta Sans", 600, "PlusJakartaSans-SemiBold.ttf")}
*{margin:0;padding:0;box-sizing:border-box}
html,body{width:${FEATURE.width}px;height:${FEATURE.height}px;background:${GROUND}}
body{display:flex;flex-direction:column;align-items:center;justify-content:center;
  -webkit-font-smoothing:antialiased;text-rendering:geometricPrecision}
#wordmark{display:block;height:52px;width:auto}
#eyebrow{margin-top:52px;font:600 22px/28px "Plus Jakarta Sans";color:${ACCENT_PRESSED}}
#headline{margin-top:14px;font:700 76px/84px "Space Grotesk";color:${TEXT};letter-spacing:-0.01em;white-space:nowrap}
</style></head><body>
<div id="wordmark-box">${wordmark.replace("<svg ", '<svg id="wordmark" ')}</div>
<p id="eyebrow">${escapeHtml(eyebrow)}</p>
<h1 id="headline">${escapeHtml(headline)}</h1>
</body></html>`;
}

async function main() {
  mkdirSync(path.dirname(OUT.appStoreIcon), { recursive: true });
  mkdirSync(path.dirname(OUT.playIcon), { recursive: true });

  const source = path.join(brandDir, "icon_ios.png");

  // App Store: the approved 1024 tile itself, alpha channel removed.
  await sharp(source)
    .removeAlpha()
    .toColourspace("srgb")
    .png({ compressionLevel: 9 })
    .toFile(OUT.appStoreIcon);

  // Google Play: the same tile at 512, stored as RGBA (Play asks for 32-bit).
  await sharp(source)
    .resize(512, 512, { kernel: "lanczos3" })
    .ensureAlpha(1)
    .toColourspace("srgb")
    .png({ compressionLevel: 9 })
    .toFile(OUT.playIcon);

  // Feature graphic.
  const copy = heroCopy();
  const browser = await chromium.launch();
  const page = await browser.newPage({
    viewport: FEATURE,
    deviceScaleFactor: 1,
  });
  await page.setContent(featureHtml(copy));
  await page.evaluate(() => document.fonts.ready);
  const layout = await page.evaluate(() => {
    const box = (id) => {
      const r = document.getElementById(id).getBoundingClientRect();
      return { x: r.x, y: r.y, w: r.width, h: r.height };
    };
    // Measure the ink of the headline, not its line box.
    const range = document.createRange();
    range.selectNodeContents(document.getElementById("headline"));
    const ink = range.getBoundingClientRect();
    return {
      fonts: {
        grotesk: document.fonts.check('700 76px "Space Grotesk"'),
        jakarta: document.fonts.check('600 22px "Plus Jakarta Sans"'),
      },
      wordmark: box("wordmark"),
      eyebrow: box("eyebrow"),
      headline: { x: ink.x, y: ink.y, w: ink.width, h: ink.height },
      text: {
        eyebrow: document.getElementById("eyebrow").textContent,
        headline: document.getElementById("headline").textContent,
      },
    };
  });
  const shot = await page.screenshot({
    clip: { x: 0, y: 0, ...FEATURE },
    omitBackground: false,
  });
  await browser.close();
  await sharp(shot)
    .removeAlpha()
    .toColourspace("srgb")
    .png({ compressionLevel: 9 })
    .toFile(OUT.feature);

  // Measured checks on the written files.
  const failures = [];
  let checks = 0;
  const check = (ok, what) => {
    checks += 1;
    if (!ok) failures.push(what);
  };
  const read = async (file) => {
    const meta = await sharp(file).metadata();
    const { data, info } = await sharp(file)
      .raw()
      .toBuffer({ resolveWithObject: true });
    return { meta, data, info };
  };
  const near = (data, i, rgb, tol = 2) =>
    rgb.every((v, k) => Math.abs(data[i + k] - v) <= tol);

  const src = await sharp(source)
    .removeAlpha()
    .raw()
    .toBuffer({ resolveWithObject: true });

  const asc = await read(OUT.appStoreIcon);
  check(
    asc.meta.width === 1024 && asc.meta.height === 1024,
    "App Store icon is 1024 x 1024",
  );
  check(
    asc.meta.channels === 3 && !asc.meta.hasAlpha,
    "App Store icon has no alpha",
  );
  check(
    asc.meta.format === "png" && asc.meta.space === "srgb",
    "App Store icon is an sRGB PNG",
  );
  check(
    Buffer.compare(asc.data, src.data) === 0,
    "App Store icon pixels equal assets/brand/icon_ios.png",
  );
  for (const [x, y] of [
    [0, 0],
    [1023, 0],
    [0, 1023],
    [1023, 1023],
  ]) {
    check(
      near(asc.data, (y * 1024 + x) * 3, ACCENT, 0),
      `App Store icon corner ${x},${y} is Violet (square, not pre-rounded)`,
    );
  }

  const play = await read(OUT.playIcon);
  check(
    play.meta.width === 512 && play.meta.height === 512,
    "Play icon is 512 x 512",
  );
  check(
    play.meta.channels === 4 && play.meta.hasAlpha,
    "Play icon is 32-bit with alpha",
  );
  check(play.meta.space === "srgb", "Play icon is sRGB");
  let minAlpha = 255;
  for (let i = 3; i < play.data.length; i += 4)
    minAlpha = Math.min(minAlpha, play.data[i]);
  check(minAlpha === 255, "Play icon is fully opaque (Play masks it)");
  for (const [x, y] of [
    [0, 0],
    [511, 0],
    [0, 511],
    [511, 511],
  ]) {
    check(
      near(play.data, (y * 512 + x) * 4, ACCENT),
      `Play icon corner ${x},${y} is Violet (square, not pre-rounded)`,
    );
  }
  {
    // Same picture as the source: compare with the source scaled the same way.
    const ref = await sharp(source)
      .resize(512, 512, { kernel: "lanczos3" })
      .removeAlpha()
      .raw()
      .toBuffer();
    let maxDiff = 0;
    for (let p = 0, q = 0; p < ref.length; p += 3, q += 4) {
      for (let k = 0; k < 3; k++)
        maxDiff = Math.max(maxDiff, Math.abs(ref[p + k] - play.data[q + k]));
    }
    check(
      maxDiff <= 1,
      `Play icon matches icon_ios.png at 512 (max diff ${maxDiff})`,
    );
  }
  const playBytes = statSync(OUT.playIcon).size;
  check(playBytes < PLAY_ICON_MAX_BYTES, `Play icon ${playBytes} B under 1 MB`);

  const fg = await read(OUT.feature);
  check(
    fg.meta.width === FEATURE.width && fg.meta.height === FEATURE.height,
    "feature graphic is 1024 x 500",
  );
  check(
    fg.meta.channels === 3 && !fg.meta.hasAlpha,
    "feature graphic is 24-bit with no alpha",
  );
  check(
    statSync(OUT.feature).size < 15 * 1024 * 1024,
    "feature graphic under 15 MB",
  );
  check(layout.fonts.grotesk, "Space Grotesk 700 loaded");
  check(layout.fonts.jakarta, "Plus Jakarta Sans 600 loaded");
  check(
    layout.text.eyebrow === copy.eyebrow &&
      layout.text.headline === copy.headline,
    "feature graphic words equal the landing HERO eyebrow and headline",
  );
  for (const [name, b] of Object.entries({
    wordmark: layout.wordmark,
    eyebrow: layout.eyebrow,
    headline: layout.headline,
  })) {
    check(
      b.w > 0 &&
        b.x >= SAFE_X &&
        b.x + b.w <= FEATURE.width - SAFE_X &&
        b.y >= SAFE_Y &&
        b.y + b.h <= FEATURE.height - SAFE_Y,
      `${name} inside the ${SAFE_X} x ${SAFE_Y} px safe margin (${b.x.toFixed(0)},${b.y.toFixed(0)} ${b.w.toFixed(0)}x${b.h.toFixed(0)})`,
    );
  }
  {
    // The wordmark's mark and the eyebrow are Violet ink: the picture has it.
    let violet = 0;
    const ground = [0xee, 0xf1, 0xf6];
    let groundEdge = true;
    for (let y = 0; y < FEATURE.height; y++) {
      for (let x = 0; x < FEATURE.width; x++) {
        const i = (y * FEATURE.width + x) * 3;
        if (near(fg.data, i, ACCENT, 3)) violet += 1;
        const edge =
          x < 8 || y < 8 || x >= FEATURE.width - 8 || y >= FEATURE.height - 8;
        if (edge && !near(fg.data, i, ground, 0)) groundEdge = false;
      }
    }
    check(
      violet > 500,
      `feature graphic carries the Violet mark (${violet} px)`,
    );
    check(groundEdge, "feature graphic edges are the plain ground");
  }

  for (const file of Object.values(OUT)) {
    const buf = readFileSync(file);
    const sha = createHash("sha256").update(buf).digest("hex");
    console.log(
      `${path.relative(flutterRoot, file)}  ${buf.length}B  sha256 ${sha}`,
    );
  }
  console.log(
    `layout ${JSON.stringify({ wordmark: layout.wordmark, eyebrow: layout.eyebrow, headline: layout.headline })}`,
  );
  console.log(`checks ${checks}, failures ${failures.length}`);
  if (checks === 0) process.exit(1);
  if (failures.length > 0) {
    for (const f of failures) console.error(`FAIL ${f}`);
    process.exit(3);
  }
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
