/**
 * gen_brand_assets.mjs — mobile brand asset generator (the mobile
 * sibling of web/scripts/generate-brand-assets.mjs).
 *
 * Draws the Story mark (an "a" stepping out of a stitched story ring;
 * design.md §2, rulings C28 to C30) from the committed SVG sources in
 * assets/brand/src/ and writes the PNGs flutter_launcher_icons and
 * flutter_native_splash consume (assets/brand/ — tool inputs, never
 * bundled at runtime):
 *
 *   icon_ios.png               1024 opaque full-bleed Violet tile, white mark,
 *                              ring 54.5% of the tile (Figma App Icon iOS Light)
 *   icon_ios_dark.png          1024 opaque Violet Dark tile, dark mark (iOS Dark)
 *   icon_android_legacy.png    1024 Violet tile, corner radius 20%, same mark
 *   icon_adaptive_bg.png       1024 solid Violet (adaptive background)
 *   icon_adaptive_fg.png       1024 white mark, ring 38.8 of 108 dp (Figma Android)
 *   icon_adaptive_mono.png     same geometry (Android 13+ themed icons)
 *   splash_tile.png            512 px = 128 dp, mark 112 dp wide, Violet, transparent
 *   splash_tile_dark.png       512 mark, Violet Dark
 *   splash_android12.png       1152 px = 288 dp, mark 112 dp wide, inside the 768 px circle
 *   splash_android12_dark.png  Dark variant
 *
 * Run from mobile/flutter/ (assets are committed, not built):
 *   node tool/gen_brand_assets.mjs
 * then re-run the consumers:
 *   dart run flutter_launcher_icons
 *   dart run flutter_native_splash:create
 *
 * Raw hex is intentional: assets render outside the app, so tokens are
 * quoted by VALUE with their names in comments. The script ends with
 * measured checks on the written PNGs and exits 3 when one fails.
 * Chromium and sharp come from web/node_modules (run `npm ci` in web/
 * first if missing); a worktree without node_modules points NODE_PATH at
 * the integration worktree's web/node_modules.
 */

import { createHash } from "node:crypto";
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { createRequire } from "node:module";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const flutterRoot = path.resolve(__dirname, "..");
const repoRoot = path.resolve(flutterRoot, "..", "..");
const brandDir = path.join(flutterRoot, "assets", "brand");
const srcDir = path.join(brandDir, "src");

const require = createRequire(path.join(repoRoot, "web", "package.json"));
const { chromium } = require("@playwright/test");
const sharp = require("sharp");

const ACCENT = "#6D5BE8"; // accent (Light)
const ON_ACCENT = "#FFFFFF"; // on-accent
const INK = "#1E2433"; // text (Light), the themed-icon layer colour

// Mark geometry in source units: ring outer radius, farthest ink radius
// (the foot of the a), both measured on assets/brand/src/mark.svg.
const RING_OUTER = 248;
const MAX_INK = 251;

// Figma file A, Brand App Icon page: the ring measures 558 of 1024 px on the
// iOS tiles and 388 of 1080 px (108 dp canvas) on the Android adaptive frames.
const IOS_RING = 558 / 1024; // ring diameter as a share of the tile
const ADAPTIVE_RING_DP = 38.8; // ring diameter on the 108 dp adaptive canvas
const SAFE_DP = 66; // Android adaptive safe circle diameter
const ACCENT_DARK = "#A296F4"; // accent (Dark)
const ON_ACCENT_DARK = "#141824"; // on-accent (Dark)
const ADAPTIVE_DP = 108; // Android adaptive canvas
const SPLASH_MARK_DP = 112; // the splash mark's width in the Figma Splash frames

/** The ring and the a, as two path strings, from a source mark SVG. */
function markPaths(file) {
  const svg = readFileSync(path.join(srcDir, file), "utf8");
  const ds = [...svg.matchAll(/<path d="([^"]+)"/g)].map((m) => m[1]);
  if (ds.length !== 2) {
    throw new Error(`${file}: expected 2 paths (ring, a), found ${ds.length}`);
  }
  const fill = svg.match(/fill="(#[0-9A-Fa-f]{6})"/)?.[1];
  return { ring: ds[0], a: ds[1], fill };
}

const markInner = ({ ring, a }, fill) =>
  `<path d="${ring}" fill="${fill}"/><path d="${a}" fill="${fill}"/>`;

/** An SVG document of [size] px square; [body] draws in a 0..size box. */
const doc = (size, body) =>
  `<svg xmlns="http://www.w3.org/2000/svg" width="${size}" height="${size}" viewBox="0 0 ${size} ${size}">${body}</svg>`;

/** The mark centred on a [size] canvas at [scale] source units to px. */
const centred = (size, scale, paths, fill) =>
  `<g transform="translate(${size / 2} ${size / 2}) scale(${scale})">${markInner(paths, fill)}</g>`;

async function main() {
  mkdirSync(brandDir, { recursive: true });
  const light = markPaths("mark.svg");
  const dark = markPaths("mark-dark.svg");
  if (light.fill?.toUpperCase() !== ACCENT) {
    throw new Error(`mark.svg fill ${light.fill} is not ${ACCENT}`);
  }

  const browser = await chromium.launch();
  const page = await browser.newPage({ deviceScaleFactor: 1 });
  const files = new Map();

  const shoot = async (name, size, svg) => {
    await page.setViewportSize({ width: size, height: size });
    await page.setContent(
      `<!doctype html><style>*{margin:0}html,body{background:transparent}svg{display:block}</style>${svg}`,
    );
    const buf = await page.screenshot({
      clip: { x: 0, y: 0, width: size, height: size },
      omitBackground: true,
    });
    writeFileSync(path.join(brandDir, `${name}.png`), buf);
    files.set(name, { size, buf });
  };

  // iOS: opaque full-bleed square — the OS applies its own mask.
  const iosScale = (1024 * IOS_RING) / (RING_OUTER * 2);
  const tile = (radius) =>
    `<rect width="1024" height="1024" rx="${radius}" fill="${ACCENT}"/>${centred(1024, iosScale, light, ON_ACCENT)}`;
  await shoot("icon_ios", 1024, doc(1024, tile(0)));
  await shoot(
    "icon_ios_dark",
    1024,
    doc(
      1024,
      `<rect width="1024" height="1024" fill="${ACCENT_DARK}"/>${centred(1024, iosScale, light, ON_ACCENT_DARK)}`,
    ),
  );
  // Pre-26 launchers render the PNG as-is: a rounded tile.
  await shoot(
    "icon_android_legacy",
    1024,
    doc(1024, tile(Math.round(1024 * 0.2))),
  );

  // Adaptive (26+): solid background, the ring 38.8 dp wide centred on the
  // 108 dp canvas (well inside the 66 dp safe circle).
  const k = 1024 / ADAPTIVE_DP; // px per dp
  const safeR = (SAFE_DP / 2) * k;
  const adaptiveScale = (ADAPTIVE_RING_DP * k) / (RING_OUTER * 2);
  await shoot(
    "icon_adaptive_bg",
    1024,
    doc(1024, `<rect width="1024" height="1024" fill="${ACCENT}"/>`),
  );
  await shoot(
    "icon_adaptive_fg",
    1024,
    doc(1024, centred(1024, adaptiveScale, light, ON_ACCENT)),
  );
  await shoot(
    "icon_adaptive_mono",
    1024,
    doc(1024, centred(1024, adaptiveScale, light, INK)),
  );

  // Splash: the mark source viewBox (512 units) is drawn 112 dp wide, the
  // size of the Figma Splash Logo (234:970, 235:2224) and of the in-app
  // BootScreen mark, so the native launch image and the first Flutter frame
  // agree. The iOS and pre-12 tile is 128 dp; the Android 12 canvas is 288 dp,
  // whose 192 dp circle crop (2/3) clips no ink.
  const unitsFor = (canvasDp) => (canvasDp * 512) / SPLASH_MARK_DP / 2;
  const splash = (size, dp, p) => {
    const half = unitsFor(dp);
    return `<svg xmlns="http://www.w3.org/2000/svg" width="${size}" height="${size}" viewBox="${-half} ${-half} ${2 * half} ${2 * half}">${markInner(p, p.fill)}</svg>`;
  };
  await shoot("splash_tile", 512, splash(512, 128, light));
  await shoot("splash_tile_dark", 512, splash(512, 128, dark));
  await shoot("splash_android12", 1152, splash(1152, 288, light));
  await shoot("splash_android12_dark", 1152, splash(1152, 288, dark));

  await browser.close();

  // Measured checks on the written PNGs.
  const failures = [];
  let checks = 0;
  const check = (ok, what) => {
    checks += 1;
    if (!ok) failures.push(what);
  };
  const raw = async (name) => {
    const { buf, size } = files.get(name);
    const img = await sharp(buf)
      .ensureAlpha()
      .raw()
      .toBuffer({ resolveWithObject: true });
    check(
      img.info.width === size && img.info.height === size,
      `${name} is ${size}x${size}`,
    );
    return { data: img.data, size };
  };
  const inkRadius = ({ data, size }) => {
    let max = 0;
    let count = 0;
    for (let y = 0; y < size; y++) {
      for (let x = 0; x < size; x++) {
        if (data[(y * size + x) * 4 + 3] > 8) {
          count += 1;
          max = Math.max(
            max,
            Math.hypot(x + 0.5 - size / 2, y + 0.5 - size / 2),
          );
        }
      }
    }
    return { max, count };
  };

  const ios = await raw("icon_ios");
  let minAlpha = 255;
  for (let i = 3; i < ios.data.length; i += 4)
    minAlpha = Math.min(minAlpha, ios.data[i]);
  check(minAlpha === 255, "icon_ios is fully opaque");
  const iosDark = await raw("icon_ios_dark");
  check(
    iosDark.data[0] === 0xa2 &&
      iosDark.data[1] === 0x96 &&
      iosDark.data[2] === 0xf4,
    "icon_ios_dark is Violet Dark",
  );
  let minAlphaDark = 255;
  for (let i = 3; i < iosDark.data.length; i += 4)
    minAlphaDark = Math.min(minAlphaDark, iosDark.data[i]);
  check(minAlphaDark === 255, "icon_ios_dark is fully opaque");
  for (const [name, img] of [
    ["icon_ios", ios],
    ["icon_ios_dark", iosDark],
  ]) {
    let max = 0;
    const bgPx = [img.data[0], img.data[1], img.data[2]];
    for (let y = 0; y < 1024; y++) {
      for (let x = 0; x < 1024; x++) {
        const i = (y * 1024 + x) * 4;
        const d =
          Math.abs(img.data[i] - bgPx[0]) +
          Math.abs(img.data[i + 1] - bgPx[1]) +
          Math.abs(img.data[i + 2] - bgPx[2]);
        if (d > 120)
          max = Math.max(max, Math.hypot(x + 0.5 - 512, y + 0.5 - 512));
      }
    }
    const share = (2 * max * (RING_OUTER / MAX_INK)) / 1024;
    check(
      Math.abs(share - IOS_RING) < 0.004,
      `${name} ring ${(share * 100).toFixed(1)}% of the tile, the ${(IOS_RING * 100).toFixed(1)}% of Figma`,
    );
  }

  const legacy = await raw("icon_android_legacy");
  check(legacy.data[3] === 0, "icon_android_legacy has transparent corners");

  for (const name of ["icon_adaptive_fg", "icon_adaptive_mono"]) {
    const { max, count } = inkRadius(await raw(name));
    check(count > 0, `${name} has ink`);
    check(
      max <= safeR,
      `${name} ink radius ${max.toFixed(1)} within safe ${safeR.toFixed(1)}`,
    );
    const ringDp = (2 * max * (RING_OUTER / MAX_INK)) / k;
    check(
      Math.abs(ringDp - ADAPTIVE_RING_DP) < 0.4,
      `${name} ring ${ringDp.toFixed(1)} dp, the ${ADAPTIVE_RING_DP} dp of Figma`,
    );
  }
  for (const name of ["splash_android12", "splash_android12_dark"]) {
    const { max, count } = inkRadius(await raw(name));
    check(count > 0, `${name} has ink`);
    check(
      max <= 384,
      `${name} ink radius ${max.toFixed(1)} within the 384 px circle`,
    );
  }
  for (const name of ["splash_tile", "splash_tile_dark"]) {
    const { max, count } = inkRadius(await raw(name));
    check(count > 0, `${name} has ink`);
    const inkDp = (2 * max * 128) / 512;
    check(
      inkDp >= SPLASH_MARK_DP - 4 && inkDp <= SPLASH_MARK_DP,
      `${name} ink ${inkDp.toFixed(1)} dp wide, the ${SPLASH_MARK_DP} dp Figma splash mark`,
    );
  }
  const bg = await raw("icon_adaptive_bg");
  check(
    bg.data[0] === 0x6d && bg.data[1] === 0x5b && bg.data[2] === 0xe8,
    "icon_adaptive_bg is Violet",
  );

  for (const [name, { buf }] of files) {
    const sha = createHash("sha256").update(buf).digest("hex");
    console.log(`${name}.png  ${buf.length}B  sha256 ${sha}`);
  }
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
