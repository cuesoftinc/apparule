#!/usr/bin/env node
// Renders the Apparule link cards (1200x628) in the site's own type and button: Space Grotesk and Plus Jakarta Sans as
// src/components/landing/landing-fonts.ts loads them, and the landing's round primary button on its purple ground
// (landing-tokens.css: white fill, #3d2fb0 label, --ln-radius-button 999px; the nav button's 40 tall, 20 padding, 15 type, scaled to the card).
//
//   node render.mjs --config commercial.config.mjs            writes the image and the manifest the config names
//   node render.mjs --config commercial.config.mjs --check   exits 3 when the image or the manifest is not what the config and this file render
import { createHash } from "node:crypto";
import { existsSync, readFileSync } from "node:fs";
import { mkdir, readFile, writeFile } from "node:fs/promises";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const HERE = dirname(fileURLToPath(import.meta.url));
const BIN = fileURLToPath(import.meta.url);

export const CANVAS = { width: 1200, height: 628 };
const MARGIN = 48;
const COLUMN = 600;
const MARK = { width: 70, height: 45, top: 50 };
const COPY_TOP = 121;
const PHOTO_LEFT = 700;

const GROUND = "#6d5be8"; // --apparule-brand, the landing's violet
const BUTTON_FILL = "#ffffff"; // --ln-accent on the purple ground
const BUTTON_INK = "#3d2fb0"; // --ln-on-accent on the purple ground
const BUTTON_RADIUS = "999px"; // --ln-radius-button
const EYEBROW_SIZE = 22;
const BUTTON_SIZE = 24; // the nav button's 15, with its 40 tall and 20 padding at the same 1.6 scale: 64 tall, 32 padding
const HEADLINE_STEPS = [
  [64, 68],
  [60, 64],
  [56, 60],
  [52, 56],
];
const SUB_STEPS = [
  [30, 42],
  [28, 40],
  [24, 34],
];

const sha256 = (data) => createHash("sha256").update(data).digest("hex");
const escapeHtml = (text) =>
  text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");

const REQUIRED = [
  "output",
  "manifest",
  "lockup",
  "photo",
  "eyebrow",
  "headline",
  "sub",
  "cta",
  "destination",
];

export function normalizeConfig(config) {
  const problems = REQUIRED.filter(
    (name) => config[name] === undefined || config[name] === "",
  );
  if (problems.length)
    throw new Error(`the card config lacks ${problems.join(", ")}`);
  return config;
}

/** Everything the card is drawn from, as one HTML document. No clock, no absolute path. */
export async function cardHtml(config, dir = HERE) {
  const CARD = normalizeConfig(config);
  const uri = async (path, mime) =>
    `data:${mime};base64,${(await readFile(join(dir, path))).toString("base64")}`;
  const jakarta = await uri("fonts/PlusJakartaSans-latin.woff2", "font/woff2");
  const grotesk = await uri("fonts/SpaceGrotesk-latin.woff2", "font/woff2");
  const lockup = await uri(`assets/${CARD.lockup}`, "image/png");
  const mark = await uri(
    `assets/${CARD.publisher ?? "cuesoft-icon-white.png"}`,
    "image/png",
  );
  const photo = await uri(CARD.photo.src, "image/webp");
  return `<!doctype html>
<html><head><meta charset="utf-8"><style>
  @font-face { font-family: 'Plus Jakarta Sans'; font-weight: 200 800; src: url('${jakarta}') format('woff2'); }
  @font-face { font-family: 'Space Grotesk'; font-weight: 300 700; src: url('${grotesk}') format('woff2'); }
  * { margin: 0; padding: 0; box-sizing: border-box; }
  body { position: relative; width: ${CANVAS.width}px; height: ${CANVAS.height}px; overflow: hidden;
    background: ${GROUND}; color: #ffffff; font-family: 'Plus Jakarta Sans', sans-serif; -webkit-font-smoothing: antialiased; }
  .rings { position: absolute; inset: 0; --x: calc(100% - 240px); --y: 120px;
    background: repeating-radial-gradient(circle at var(--x) var(--y), transparent 0 79px, rgb(255 255 255 / 0.055) 79px 80px);
    -webkit-mask-image: radial-gradient(circle at var(--x) var(--y), #000 0 480px, transparent 481px); }
  .photo { position: absolute; left: ${PHOTO_LEFT}px; top: 0; right: 0; bottom: 0; background: url('${photo}') ${CARD.photo.position} / cover; }
  .furniture { position: absolute; left: ${MARGIN}px; right: ${MARGIN}px; top: ${MARK.top}px; height: ${MARK.height}px;
    display: flex; align-items: center; justify-content: space-between; }
  .lockup { height: ${MARK.height}px; }
  .mark { height: ${MARK.height}px; ${CARD.publisher ? "width: auto;" : `width: ${MARK.width}px; object-fit: contain;`} }
  .stage { position: absolute; left: ${MARGIN}px; top: ${COPY_TOP}px; bottom: ${MARGIN}px; width: ${COLUMN}px;
    display: flex; flex-direction: column; justify-content: center; gap: 32px; }
  .copy { display: flex; flex-direction: column; align-items: flex-start; gap: 24px; }
  .eyebrow { font-weight: 600; font-size: ${EYEBROW_SIZE}px; line-height: 1; letter-spacing: 0.02em; }
  h1 { font-family: 'Space Grotesk', sans-serif; font-weight: 700; letter-spacing: -0.025em; white-space: nowrap; }
  .sub { font-weight: 400; text-wrap: pretty; color: rgb(255 255 255 / 0.96); }
  .cta { display: flex; align-items: center; gap: 28px; }
  .button { flex: none; white-space: nowrap; display: inline-flex; align-items: center; height: 64px; padding: 0 32px;
    font-weight: 600; font-size: ${BUTTON_SIZE}px; line-height: 1; border-radius: ${BUTTON_RADIUS}; background: ${BUTTON_FILL}; color: ${BUTTON_INK}; }
  .destination { font-weight: 600; font-size: ${EYEBROW_SIZE}px; line-height: 1; letter-spacing: 0.02em; }
</style></head>
<body data-headlines="${HEADLINE_STEPS.map((s) => s.join("/")).join(" ")}" data-subs="${SUB_STEPS.map((s) => s.join("/")).join(" ")}" data-limit="${MARGIN + COLUMN}">
  <div class="rings" aria-hidden="true"></div>
  <div class="photo" role="img" aria-label=""></div>
  <div class="furniture">
    <img class="lockup" src="${lockup}" alt="">
    <img class="mark" src="${mark}" alt="">
  </div>
  <div class="stage">
    <div class="copy">
      <span class="eyebrow">${escapeHtml(CARD.eyebrow)}</span>
      <h1>${escapeHtml(CARD.headline)}</h1>
      <p class="sub">${escapeHtml(CARD.sub)}</p>
    </div>
    <div class="cta"><span class="button">${escapeHtml(CARD.cta)}</span><span class="destination">${escapeHtml(CARD.destination)}</span></div>
  </div>
</body></html>`;
}

/** What the committed image must have been rendered from. */
export async function cardInputs(config, dir = HERE) {
  return {
    generator: sha256(await readFile(BIN)),
    html: sha256(await cardHtml(config, dir)),
  };
}

const pngSize = (png) => ({
  width: png.readUInt32BE(16),
  height: png.readUInt32BE(20),
});

/** Problems with the committed card and manifest; empty when the card is current. */
export async function verifyCard(config, root) {
  const CARD = normalizeConfig(config);
  const fix = "run `make og` and commit the images and the manifests";
  const problems = [];
  const manifest = JSON.parse(
    await readFile(join(root, CARD.manifest), "utf8"),
  );
  const inputs = await cardInputs(CARD);
  if (manifest.generator !== inputs.generator)
    problems.push(`render.mjs changed since the card: ${fix}`);
  if (manifest.html !== inputs.html)
    problems.push(
      `the card config, fonts or images changed since the card: ${fix}`,
    );
  const png = await readFile(join(root, CARD.output));
  if (sha256(png) !== manifest.image)
    problems.push(
      `${CARD.output} is not the image the manifest records: ${fix}`,
    );
  const { width, height } = pngSize(png);
  if (width !== CANVAS.width || height !== CANVAS.height)
    problems.push(
      `${CARD.output} is ${width}x${height}, the link card is ${CANVAS.width}x${CANVAS.height}`,
    );
  return problems;
}

async function render(config, root) {
  const CARD = normalizeConfig(config);
  const { chromium } = await import("@playwright/test");
  const html = await cardHtml(CARD);
  const browser = await chromium.launch();
  try {
    const page = await browser.newPage({
      viewport: CANVAS,
      deviceScaleFactor: 1,
    });
    await page.setContent(html, { waitUntil: "load" });
    await page.evaluate(() =>
      Promise.all([...document.fonts].map((face) => face.load())),
    );
    await page.evaluate(() => document.fonts.ready);
    const fit = await page.evaluate(() => {
      const steps = (name) =>
        document.body.dataset[name]
          .split(" ")
          .map((s) => s.split("/").map(Number));
      const stage = document.querySelector(".stage");
      const h1 = document.querySelector("h1");
      const sub = document.querySelector(".sub");
      const inkRight = () => {
        let right = 0;
        for (const el of document.querySelectorAll(
          ".eyebrow, h1, .sub, .button, .destination",
        )) {
          const range = document.createRange();
          range.selectNodeContents(el);
          for (const box of range.getClientRects())
            right = Math.max(right, box.right);
        }
        return right;
      };
      const fits = () => {
        const used = [...stage.children].reduce(
          (sum, child) => sum + child.getBoundingClientRect().height,
          0,
        );
        const gap = Number.parseFloat(getComputedStyle(stage).rowGap);
        return (
          used + gap * (stage.children.length - 1) <= stage.clientHeight &&
          inkRight() <= Number(document.body.dataset.limit)
        );
      };
      for (const [size, leading] of steps("headlines")) {
        h1.style.fontSize = `${size}px`;
        h1.style.lineHeight = `${leading}px`;
        for (const [subSize, subLeading] of steps("subs")) {
          sub.style.fontSize = `${subSize}px`;
          sub.style.lineHeight = `${subLeading}px`;
          if (fits()) return { headline: size, sub: subSize };
        }
      }
      return null;
    });
    if (!fit) throw new Error("the copy does not fit the card; shorten it");
    const png = await page.screenshot({ type: "png" });
    await mkdir(dirname(join(root, CARD.output)), { recursive: true });
    await writeFile(join(root, CARD.output), png);
    await writeFile(
      join(root, CARD.manifest),
      `${JSON.stringify({ ...(await cardInputs(CARD)), image: sha256(png), fit }, null, 2)}\n`,
    );
    console.log(
      `wrote ${CARD.output} (${CANVAS.width}x${CANVAS.height}, headline ${fit.headline}, sub ${fit.sub})`,
    );
  } finally {
    await browser.close();
  }
}

async function main(argv) {
  const root = process.cwd();
  const check = argv.includes("--check");
  const at = argv.indexOf("--config");
  const file = at >= 0 ? resolve(root, argv[at + 1] ?? "") : "";
  if (!file || !existsSync(file)) {
    console.error("usage: render.mjs --config <file> [--check]");
    process.exit(2);
  }
  const config = (await import(pathToFileURL(file).href)).default;
  if (!check) return render(config, root);
  const problems = await verifyCard(config, root);
  if (problems.length) {
    for (const problem of problems) console.error(`og-card: ${problem}`);
    console.error(`og-card: ${problems.length} problem(s)`);
    process.exit(3);
  }
  console.log("og-card: the link card is current (0 problems)");
}

if (process.argv[1] && pathToFileURL(process.argv[1]).href === import.meta.url)
  await main(process.argv.slice(2));
