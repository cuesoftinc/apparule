// The Body Capture sample frames of every body type, drawn from the body's own model file by the landing engine (the
// same model and look as the app's 3D viewer). Each body is placed so its outline, a constant margin outside it, fills
// the guide rectangle the app draws (api/segmentation/body3d/tools/capture_guide.py: GUIDE_TOP, GUIDE_HEIGHT, MARGIN),
// then written as `<out>/<body>/sample_<view>.png` (2400 x 1280, the frame the fake camera serves) with its alpha
// `<out>/<body>/sample_<view>_mask.png`. `capture_guide.py trace <out>` traces the dashed outline from those masks.
//   node scripts/landing-capture-frames.mjs <out dir>
import { chromium } from "@playwright/test";
import { createServer } from "vite";
import { mkdir, writeFile } from "node:fs/promises";
import { fileURLToPath } from "node:url";
import path from "node:path";
import sharp from "sharp";

const web = fileURLToPath(new URL("../", import.meta.url));
const out = process.argv[2];
if (!out) {
  console.error("usage: node scripts/landing-capture-frames.mjs <out dir>");
  process.exit(1);
}
const WIDTH = 2400;
const HEIGHT = 1280;
const GUIDE_TOP = 0.0797;
const GUIDE_HEIGHT = 0.8224;
const MARGIN = (7 * HEIGHT) / 458;
const TOP = GUIDE_TOP * HEIGHT + MARGIN;
const BOTTOM = (GUIDE_TOP + GUIDE_HEIGHT) * HEIGHT - MARGIN;
/** Each body type's own model file, as the app serves it (mobile/flutter/assets/seed/dev/demo/body-sample*.glb). */
const DEMO = path.join(web, "../mobile/flutter/assets/seed/dev/demo");
const BODIES = {
  women: `/@fs${DEMO}/body-sample.glb`,
  men: `/@fs${DEMO}/body-sample-men.glb`,
  neutral: `/@fs${DEMO}/body-sample-neutral.glb`,
};
const VIEWS = { front: 0, side: 90 };

async function box(png) {
  const { data, info } = await sharp(png)
    .ensureAlpha()
    .raw()
    .toBuffer({ resolveWithObject: true });
  let x0 = info.width;
  let x1 = 0;
  let y0 = info.height;
  let y1 = 0;
  for (let y = 0; y < info.height; y += 1)
    for (let x = 0; x < info.width; x += 1)
      if (data[(y * info.width + x) * 4 + 3] > 127) {
        if (x < x0) x0 = x;
        if (x > x1) x1 = x;
        if (y < y0) y0 = y;
        if (y > y1) y1 = y;
      }
  return { x0, x1: x1 + 1, y0, y1: y1 + 1 };
}

const server = await createServer({
  configFile: false,
  root: path.join(web, "scripts/landing-render"),
  publicDir: path.join(web, "public"),
  resolve: { alias: { "@": path.join(web, "src") } },
  server: {
    port: 5719,
    strictPort: true,
    fs: { allow: [web, path.join(web, "../mobile")] },
  },
  logLevel: "warn",
});
await server.listen();
const browser = await chromium.launch({
  channel: "chrome",
  args: ["--use-angle=metal", "--ignore-gpu-blocklist"],
});
try {
  for (const [body, model] of Object.entries(BODIES)) {
    const page = await browser.newPage();
    page.on("pageerror", (e) => console.error("pageerror:", e.message));
    await page.goto(
      `http://localhost:5719/?model=${encodeURIComponent(model)}`,
    );
    await page.evaluate(() => window.stillReady);
    await mkdir(path.join(out, body), { recursive: true });
    for (const [view, turn] of Object.entries(VIEWS)) {
      let halfH = 1.2;
      let centre = 0.86;
      let offsetX = 0;
      const still = async (mask) =>
        Buffer.from(
          (
            await page.evaluate((o) => window.renderStill(o), {
              width: WIDTH,
              height: HEIGHT,
              theme: "light",
              dress: false,
              turn,
              halfW: 0.3,
              halfH,
              centre,
              cloth: 0,
              clear: false,
              mask,
              offsetX,
            })
          ).split(",")[1],
          "base64",
        );
      let mask;
      for (let pass = 0; pass < 6; pass += 1) {
        mask = await still(true);
        const b = await box(mask);
        const k = (BOTTOM - TOP) / (b.y1 - b.y0);
        const ppm = HEIGHT / 2 / halfH;
        const dy = (b.y0 + b.y1) / 2 - (TOP + BOTTOM) / 2;
        const dx = (b.x0 + b.x1) / 2 - WIDTH / 2;
        if (Math.abs(k - 1) < 0.001 && Math.abs(dy) < 1 && Math.abs(dx) < 1)
          break;
        // a figure lower than the guide wants the camera lower (it then sits higher in the frame); a figure too small
        // wants less room round it; one right of centre wants the view slid right
        centre -= dy / ppm;
        halfH /= k;
        offsetX += dx;
      }
      const b = await box(mask);
      await writeFile(path.join(out, body, `sample_${view}_mask.png`), mask);
      await writeFile(
        path.join(out, body, `sample_${view}.png`),
        await still(false),
      );
      console.info(
        body,
        view,
        `top ${b.y0} (${TOP.toFixed(1)}) bottom ${b.y1} (${BOTTOM.toFixed(1)}) centre x ${((b.x0 + b.x1) / 2).toFixed(1)}`,
      );
    }
    await page.close();
  }
} finally {
  await browser.close();
  await server.close();
}
