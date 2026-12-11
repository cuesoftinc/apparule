/**
 * generate-email-header.mjs — the header band of every Apparule email.
 *
 * Draws public/brand/wordmark-light.svg and wordmark-dark.svg on the accent
 * tint of each theme (the design tokens, Figma file A) at 600 x 99 CSS px and 2x:
 *
 *   public/email/header.png       light band
 *   public/email/header-dark.png  dark band
 *
 * The emails (api/common/contract/email/brand.json) link them from apparule.com;
 * email clients cannot draw an SVG. Run `make email-header` after a change to
 * the wordmark; the assets are committed.
 */

import { readFileSync } from "node:fs";
import { createRequire } from "node:module";
import path from "node:path";
import { fileURLToPath } from "node:url";

const require = createRequire(import.meta.url);
const { chromium } = require("@playwright/test");

const webRoot = path.resolve(
  path.dirname(fileURLToPath(import.meta.url)),
  "..",
);
const publicDir = path.join(webRoot, "public");

// Raw hex is intentional: the PNG is drawn outside the app. accent-tint of
// each theme (tokens.css --ap-accent-tint).
const BANDS = [
  { file: "header.png", wordmark: "wordmark-light.svg", tint: "#ECE9FD" },
  { file: "header-dark.png", wordmark: "wordmark-dark.svg", tint: "#342F66" },
];

const browser = await chromium.launch();
try {
  const page = await browser.newPage({
    viewport: { width: 600, height: 99 },
    deviceScaleFactor: 2,
  });
  for (const { file, wordmark, tint } of BANDS) {
    const svg = readFileSync(path.join(publicDir, "brand", wordmark), "utf8");
    const src = `data:image/svg+xml;base64,${Buffer.from(svg).toString("base64")}`;
    await page.setContent(
      `<body style="margin:0;background:${tint}"><div style="width:600px;height:99px;display:flex;align-items:center;padding-left:40px;box-sizing:border-box"><img src="${src}" style="height:36px;display:block"></div></body>`,
    );
    await page.screenshot({
      path: path.join(publicDir, "email", file),
      clip: { x: 0, y: 0, width: 600, height: 99 },
    });
    console.log(`public/email/${file}`);
  }
} finally {
  await browser.close();
}
