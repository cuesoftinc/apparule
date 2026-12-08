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
 *                                             the Figma frame "Play Feature
 *                                             Graphic · 1024 x 500"
 *   store/source/feature-graphic.manifest.json
 *                                             the words and input hashes the
 *                                             graphic was drawn from
 *
 * The feature graphic's layout, type and colours are the Figma master's
 * (store/source/feature-graphic.figma.json, read from file A node 1310:22,
 * rendered in store/source/feature-graphic.figma.png); its words are the
 * landing HERO (web/src/components/landing/landing-content.ts), and the run
 * fails when the frame's words differ from HERO. Like test/store/
 * store_graphics_test.dart, it compares the picture with the render element
 * by element (ink box and ink count) and tile by tile, and fails when any
 * type, the wordmark's letters included, reads under 40 px. The test fails
 * when HERO, the frame or an input changes without a rerun.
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

const FEATURE = { width: 1024, height: 500 };
// Play crops and overlays the feature graphic's edges on some surfaces, so
// every word stays inside this margin.
const SAFE_X = 96;
const SAFE_Y = 64;
// Play shows the 1024 px graphic about 360 dp wide on a phone (x0.35), so
// no type is smaller than 40 px on the canvas (14 dp there).
const MIN_TYPE_PX = 40;
// Figma and Chromium raster the same fonts with different antialiasing.
const FIGMA_MAX_MEAN_DIFF = 1;
const FIGMA_MAX_BOX_DRIFT_PX = 2;
// Each element lays down within 10% of the ink the Figma render has in its
// box, and no 32 px tile of the picture differs from the render by more
// than a mean of 12 per channel.
const FIGMA_MAX_INK_RATIO_DIFF = 0.1;
const FIGMA_TILE_PX = 32;
const FIGMA_MAX_TILE_MEAN_DIFF = 12;
const PLAY_ICON_MAX_BYTES = 1024 * 1024;

const SOURCE_DIR = path.join(storeDir, "source");
const SPEC_FILE = path.join(SOURCE_DIR, "feature-graphic.figma.json");
const FIGMA_RENDER = path.join(SOURCE_DIR, "feature-graphic.figma.png");
const MANIFEST_FILE = path.join(SOURCE_DIR, "feature-graphic.manifest.json");
const FONT_WEIGHT = { Regular: 400, Medium: 500, SemiBold: 600, Bold: 700 };
const fontFile = (t) => `${t.fontFamily.replace(/ /g, "")}-${t.fontStyle}.ttf`;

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

const fontFace = (t) =>
  `@font-face{font-family:"${t.fontFamily}";font-weight:${FONT_WEIGHT[t.fontStyle]};src:url(data:font/ttf;base64,${readFileSync(
    path.join(fontDir, fontFile(t)),
  ).toString("base64")}) format("truetype")}`;

const escapeHtml = (s) =>
  s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");

const at = (b) =>
  `position:absolute;left:${b.x}px;top:${b.y}px;width:${b.width}px;height:${b.height}px`;

/** The Figma frame, laid out at its own coordinates; words from HERO. */
function featureHtml(spec, copy) {
  const wordmark = readFileSync(
    path.join(flutterRoot, spec.wordmark.file),
    "utf8",
  )
    .replace(/<title>[^<]*<\/title>/, "")
    .replace(/ width="[^"]+" height="[^"]+"/, ' width="100%" height="100%"');
  const text = (id) => {
    const t = spec.texts[id];
    return `<p id="${id}" style="${at(t.box)};font:${FONT_WEIGHT[t.fontStyle]} ${t.fontSize}px/${t.lineHeight}px '${t.fontFamily}';letter-spacing:${t.letterSpacing}px;color:${t.fill.hex}">${escapeHtml(copy[id])}</p>`;
  };
  const faces = [...new Set(Object.values(spec.texts).map(fontFace))].join(
    "\n",
  );
  return `<!doctype html><html><head><style>
${faces}
*{margin:0;padding:0;box-sizing:border-box}
html,body{width:${spec.width}px;height:${spec.height}px;background:${spec.fill.hex};position:relative;overflow:hidden}
body{-webkit-font-smoothing:antialiased;text-rendering:geometricPrecision}
p{text-align:center;white-space:nowrap}
#wordmark{display:block}
</style></head><body>
<div id="wordmark" style="${at(spec.wordmark.box)}">${wordmark}</div>
${text("eyebrow")}
${text("headline")}
</body></html>`;
}

const sha256 = (buf) => createHash("sha256").update(buf).digest("hex");

/** OS/2 sxHeight over unitsPerEm of a TrueType file. */
function xHeightRatio(file) {
  const b = readFileSync(file);
  const tables = {};
  for (let i = 0; i < b.readUInt16BE(4); i++) {
    const at = 12 + 16 * i;
    tables[b.toString("latin1", at, at + 4)] = b.readUInt32BE(at + 8);
  }
  if (tables.head === undefined || tables["OS/2"] === undefined) {
    throw new Error(`${file}: no head or OS/2 table`);
  }
  if (b.readUInt16BE(tables["OS/2"]) < 2) {
    throw new Error(`${file}: OS/2 has no sxHeight`);
  }
  return b.readInt16BE(tables["OS/2"] + 86) / b.readUInt16BE(tables.head + 18);
}

/**
 * The font size the wordmark's letters read as at the frame's height. The
 * Logo's Letters layer is one outlined vector (the last path of the SVG):
 * its x-height (baseline of the ascender glyph to the flat top of the
 * shortest outer glyph) over the font's x-height ratio is its em, scaled
 * from the SVG view box to the box height.
 */
function wordmarkLetterPx(spec) {
  const svg = readFileSync(path.join(flutterRoot, spec.wordmark.file), "utf8");
  const viewBox = svg
    .match(/viewBox="([^"]+)"/)?.[1]
    .split(/\s+/)
    .map(Number);
  const d = [...svg.matchAll(/<path d="([^"]+)"/g)].at(-1)?.[1];
  if (!viewBox || viewBox.length !== 4 || !d) {
    throw new Error(
      `${spec.wordmark.file}: view box or letters path not found`,
    );
  }
  if (/[^MLQZ0-9.\s-]/.test(d)) {
    throw new Error(
      `${spec.wordmark.file}: letters use commands other than M L Q Z`,
    );
  }
  const boxes = d
    .split("M")
    .filter((p) => p.trim())
    .map((p) => {
      const n = p.match(/-?\d+(?:\.\d+)?/g).map(Number);
      const xs = n.filter((_, i) => i % 2 === 0);
      const ys = n.filter((_, i) => i % 2 === 1);
      return {
        x0: Math.min(...xs),
        x1: Math.max(...xs),
        y0: Math.min(...ys),
        y1: Math.max(...ys),
      };
    });
  // Counters (the holes of p, a, e) sit inside another glyph's box.
  const outer = boxes.filter(
    (b) =>
      !boxes.some(
        (o) =>
          o !== b &&
          o.x0 <= b.x0 &&
          o.x1 >= b.x1 &&
          o.y0 <= b.y0 &&
          o.y1 >= b.y1,
      ),
  );
  const ascender = outer.reduce((a, b) => (b.y0 < a.y0 ? b : a));
  const baseline = ascender.y1;
  const xTop = Math.max(
    ...outer.filter((b) => b !== ascender).map((b) => b.y0),
  );
  const em =
    (baseline - xTop) /
    xHeightRatio(path.join(flutterRoot, spec.wordmark.letters.font));
  return (em * spec.wordmark.box.height) / viewBox[3];
}

/** Every file the feature graphic is drawn from, by path from mobile/flutter. */
function inputFiles(spec) {
  return [
    "tool/gen_store_graphics.mjs",
    path.relative(flutterRoot, SPEC_FILE),
    spec.wordmark.file,
    ...[
      ...new Set([
        ...Object.values(spec.texts).map((t) => `assets/fonts/${fontFile(t)}`),
        spec.wordmark.letters.font,
      ]),
    ].sort(),
  ];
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

  // Feature graphic: the Figma frame, with the landing HERO words.
  const copy = heroCopy();
  const spec = JSON.parse(readFileSync(SPEC_FILE, "utf8"));
  const browser = await chromium.launch();
  const page = await browser.newPage({
    viewport: { width: spec.width, height: spec.height },
    deviceScaleFactor: 1,
  });
  await page.setContent(featureHtml(spec, copy));
  await page.evaluate(() => document.fonts.ready);
  const layout = await page.evaluate(
    (texts) => {
      const box = (el) => {
        const r = el.getBoundingClientRect();
        return { x: r.x, y: r.y, width: r.width, height: r.height };
      };
      // The run of the words, not their positioned box.
      const run = (id) => {
        const range = document.createRange();
        range.selectNodeContents(document.getElementById(id));
        return box(range);
      };
      return {
        fonts: Object.fromEntries(
          Object.entries(texts).map(([id, t]) => [
            id,
            document.fonts.check(
              `${t.weight} ${t.fontSize}px "${t.fontFamily}"`,
            ),
          ]),
        ),
        wordmark: box(document.querySelector("#wordmark svg")),
        eyebrow: run("eyebrow"),
        headline: run("headline"),
        text: {
          eyebrow: document.getElementById("eyebrow").textContent,
          headline: document.getElementById("headline").textContent,
        },
      };
    },
    Object.fromEntries(
      Object.entries(spec.texts).map(([id, t]) => [
        id,
        { ...t, weight: FONT_WEIGHT[t.fontStyle] },
      ]),
    ),
  );
  const shot = await page.screenshot({
    clip: { x: 0, y: 0, width: spec.width, height: spec.height },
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
  let figmaMeanDiff = null;
  let tileMeanDiff = null;
  const inkDrift = {};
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
  check(
    spec.width === FEATURE.width && spec.height === FEATURE.height,
    `Figma frame is ${FEATURE.width} x ${FEATURE.height}`,
  );
  for (const [id, ok] of Object.entries(layout.fonts)) {
    check(ok, `${id} font ${spec.texts[id].fontFamily} loaded`);
  }
  const letterPx = wordmarkLetterPx(spec);
  check(
    letterPx >= MIN_TYPE_PX,
    `wordmark letters read as ${letterPx.toFixed(1)} px, at least ${MIN_TYPE_PX} px on the canvas`,
  );
  for (const id of ["eyebrow", "headline"]) {
    const t = spec.texts[id];
    check(
      t.characters === copy[id],
      `Figma frame ${id} "${t.characters}" equals HERO.${id} "${copy[id]}"`,
    );
    check(layout.text[id] === copy[id], `feature graphic ${id} is HERO.${id}`);
    check(
      t.fontSize >= MIN_TYPE_PX,
      `${id} is ${t.fontSize} px, at least ${MIN_TYPE_PX} px on the canvas`,
    );
    // The run's height is the font's content area, so only its x and
    // width are the frame's; the rows are compared as ink below.
    const b = layout[id];
    const drift = Math.max(
      Math.abs(b.x - t.box.x),
      Math.abs(b.width - t.box.width),
    );
    check(
      drift <= FIGMA_MAX_BOX_DRIFT_PX,
      `${id} run sits where the Figma frame puts it (drift ${drift.toFixed(2)} px)`,
    );
  }
  {
    const b = layout.wordmark;
    const f = spec.wordmark.box;
    const drift = Math.max(
      Math.abs(b.x - f.x),
      Math.abs(b.y - f.y),
      Math.abs(b.width - f.width),
      Math.abs(b.height - f.height),
    );
    check(
      drift <= FIGMA_MAX_BOX_DRIFT_PX,
      `wordmark sits where the Figma frame puts it (drift ${drift.toFixed(2)} px)`,
    );
  }
  for (const [name, b] of Object.entries({
    wordmark: layout.wordmark,
    eyebrow: layout.eyebrow,
    headline: layout.headline,
  })) {
    check(
      b.width > 0 &&
        b.x >= SAFE_X &&
        b.x + b.width <= FEATURE.width - SAFE_X &&
        b.y >= SAFE_Y &&
        b.y + b.height <= FEATURE.height - SAFE_Y,
      `${name} inside the ${SAFE_X} x ${SAFE_Y} px safe margin (${b.x.toFixed(0)},${b.y.toFixed(0)} ${b.width.toFixed(0)}x${b.height.toFixed(0)})`,
    );
  }
  {
    // The picture matches the Figma frame's own render.
    const ref = await sharp(FIGMA_RENDER)
      .removeAlpha()
      .raw()
      .toBuffer({ resolveWithObject: true });
    check(
      ref.info.width === FEATURE.width && ref.info.height === FEATURE.height,
      "Figma render is 1024 x 500",
    );
    let sum = 0;
    for (let i = 0; i < ref.data.length; i++)
      sum += Math.abs(ref.data[i] - fg.data[i]);
    const mean = sum / ref.data.length;
    figmaMeanDiff = mean;
    check(
      mean <= FIGMA_MAX_MEAN_DIFF,
      `feature graphic matches the Figma render (mean channel diff ${mean.toFixed(3)})`,
    );
    let worstTile = 0;
    for (let ty = 0; ty < FEATURE.height; ty += FIGMA_TILE_PX) {
      for (let tx = 0; tx < FEATURE.width; tx += FIGMA_TILE_PX) {
        let tileSum = 0;
        let n = 0;
        for (
          let y = ty;
          y < Math.min(ty + FIGMA_TILE_PX, FEATURE.height);
          y++
        ) {
          for (
            let x = tx;
            x < Math.min(tx + FIGMA_TILE_PX, FEATURE.width);
            x++
          ) {
            const i = (y * FEATURE.width + x) * 3;
            for (let c = 0; c < 3; c++) {
              tileSum += Math.abs(ref.data[i + c] - fg.data[i + c]);
              n++;
            }
          }
        }
        worstTile = Math.max(worstTile, tileSum / n);
      }
    }
    tileMeanDiff = worstTile;
    check(
      worstTile <= FIGMA_MAX_TILE_MEAN_DIFF,
      `every ${FIGMA_TILE_PX} px tile matches the Figma render (worst mean channel diff ${worstTile.toFixed(2)})`,
    );
    // Each element's ink lands on the same pixels in both pictures.
    const ground = [0xee, 0xf1, 0xf6];
    const ink = (data, b) => {
      const pad = 8;
      let x0 = Infinity;
      let y0 = Infinity;
      let x1 = -1;
      let y1 = -1;
      const top = Math.max(0, Math.floor(b.y) - pad);
      const bottom = Math.min(FEATURE.height, Math.ceil(b.y + b.height) + pad);
      for (let y = top; y < bottom; y++) {
        for (let x = 0; x < FEATURE.width; x++) {
          const i = (y * FEATURE.width + x) * 3;
          const d = ground.reduce(
            (m, v, c) => Math.max(m, Math.abs(data[i + c] - v)),
            0,
          );
          if (d > 64) {
            x0 = Math.min(x0, x);
            y0 = Math.min(y0, y);
            x1 = Math.max(x1, x);
            y1 = Math.max(y1, y);
          }
        }
      }
      return { x0, y0, x1, y1 };
    };
    // The ink inside an element's own box, counted the same way.
    const inkCount = (data, b) => {
      let count = 0;
      for (let y = Math.floor(b.y); y < Math.ceil(b.y + b.height); y++) {
        for (let x = Math.floor(b.x); x < Math.ceil(b.x + b.width); x++) {
          const i = (y * FEATURE.width + x) * 3;
          if (ground.some((v, c) => Math.abs(data[i + c] - v) > 64)) count++;
        }
      }
      return count;
    };
    for (const [name, b] of Object.entries({
      wordmark: spec.wordmark.box,
      eyebrow: spec.texts.eyebrow.box,
      headline: spec.texts.headline.box,
    })) {
      const a = ink(fg.data, b);
      const f = ink(ref.data, b);
      const drift = Math.max(
        ...["x0", "y0", "x1", "y1"].map((k) => Math.abs(a[k] - f[k])),
      );
      const inkA = inkCount(fg.data, b);
      const inkF = inkCount(ref.data, b);
      const ratio = inkF > 0 ? Math.abs(inkA - inkF) / inkF : Infinity;
      inkDrift[name] = { generated: a, figma: f, drift, inkA, inkF };
      check(
        Number.isFinite(drift) && drift <= FIGMA_MAX_BOX_DRIFT_PX,
        `${name} ink matches the Figma render (drift ${drift} px)`,
      );
      check(
        inkF > 0 && ratio <= FIGMA_MAX_INK_RATIO_DIFF,
        `${name} lays down the Figma render's ink (${inkA} px against ${inkF})`,
      );
    }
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

  const manifest = {
    figma: { fileKey: spec.fileKey, nodeId: spec.nodeId },
    words: { eyebrow: copy.eyebrow, headline: copy.headline },
    inputs: Object.fromEntries(
      inputFiles(spec).map((f) => [
        f,
        sha256(readFileSync(path.join(flutterRoot, f))),
      ]),
    ),
    image: sha256(readFileSync(OUT.feature)),
  };
  if (failures.length === 0) {
    writeFileSync(MANIFEST_FILE, `${JSON.stringify(manifest, null, 2)}\n`);
  }

  for (const file of Object.values(OUT)) {
    const buf = readFileSync(file);
    const sha = sha256(buf);
    console.log(
      `${path.relative(flutterRoot, file)}  ${buf.length}B  sha256 ${sha}`,
    );
  }
  console.log(
    `layout ${JSON.stringify({ wordmark: layout.wordmark, eyebrow: layout.eyebrow, headline: layout.headline })}`,
  );
  console.log(
    `figma mean channel diff ${figmaMeanDiff?.toFixed(3)}, worst tile ${tileMeanDiff?.toFixed(2)}, wordmark letters ${letterPx.toFixed(1)} px`,
  );
  console.log(`figma ink ${JSON.stringify(inkDrift)}`);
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
