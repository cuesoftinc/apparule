// Renders the See It First posters (public/landing/scenes/POSTERS.md): each scene's own canvas at track progress 0
// and 1, per theme and band, in Chromium on the machine's GPU (Metal on a Mac), AVIF quality 60. Needs the web app
// serving at BASE (default http://localhost:3322) and writes into OUT (default public/landing/scenes).
// ONLY=desktop-light,phone-dark limits the bands, SCENES=body limits the scenes. Exits 1 when it breaks and fails when it writes nothing.
import { chromium } from "@playwright/test";
import sharp from "sharp";

const BASE = process.env.BASE ?? "http://localhost:3322";
const OUT = process.env.OUT ?? "public/landing/scenes";
const ONLY = (process.env.ONLY ?? "").split(",").filter(Boolean);
const SCENES = (process.env.SCENES ?? "body,garment").split(",");
const IPAD =
  "Mozilla/5.0 (iPad; CPU OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1";
const IPHONE =
  "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1";
const BANDS = [
  {
    band: "desktop",
    width: 1440,
    height: 900,
    dpr: 2,
    touch: false,
    box: [690, 740],
  },
  {
    band: "tablet",
    width: 834,
    height: 1112,
    dpr: 2,
    ua: IPAD,
    touch: true,
    box: [463.75, 580],
  },
  {
    band: "phone",
    width: 393,
    height: 852,
    dpr: 1,
    ua: IPHONE,
    touch: true,
    box: [722, 902],
  },
];
const ARGS = ["--use-angle=metal", "--enable-gpu", "--ignore-gpu-blocklist"];

async function toProgress(page, id, p) {
  await page.evaluate(
    ([sid, f]) => {
      const el = document.querySelector(`[data-scene="${sid}"]`);
      const st = el.firstElementChild;
      const top =
        el.getBoundingClientRect().top +
        scrollY -
        (parseFloat(getComputedStyle(st).top) || 0);
      window.scrollTo(
        0,
        top + Math.max(0, el.offsetHeight - st.offsetHeight) * f,
      );
    },
    [id, p],
  );
}

async function settled(page, id) {
  let last = "";
  for (let i = 0; i < 160; i += 1) {
    await page.waitForTimeout(300);
    const now = await page.evaluate((sid) => {
      const c = document.querySelector(`[data-scene="${sid}"] canvas`);
      const o = document.createElement("canvas");
      o.width = 48;
      o.height = Math.round((48 * c.height) / c.width);
      const x = o.getContext("2d");
      x.drawImage(c, 0, 0, o.width, o.height);
      return Array.from(x.getImageData(0, 0, o.width, o.height).data).join(",");
    }, id);
    if (now === last && i > 2) return;
    last = now;
  }
  throw new Error(`scene ${id} never settled`);
}

let written = 0;
const browser = await chromium.launch({ channel: "chrome", args: ARGS });
try {
  for (const b of BANDS)
    for (const theme of ["light", "dark"]) {
      if (ONLY.length > 0 && !ONLY.includes(`${b.band}-${theme}`)) continue;
      const ctx = await browser.newContext({
        viewport: { width: b.width, height: b.height },
        deviceScaleFactor: b.dpr,
        hasTouch: b.touch,
        isMobile: b.touch,
        userAgent: b.ua,
      });
      await ctx.addInitScript(
        (t) => localStorage.setItem("apparule.theme", t),
        theme,
      );
      const page = await ctx.newPage();
      await page.goto(`${BASE}/`, { waitUntil: "load", timeout: 180_000 });
      await page
        .locator(".landing[data-motion]")
        .waitFor({ state: "attached", timeout: 180_000 });
      const gpu = await page.evaluate(() => {
        const gl = document.createElement("canvas").getContext("webgl2");
        const i = gl?.getExtension("WEBGL_debug_renderer_info");
        return i ? gl.getParameter(i.UNMASKED_RENDERER_WEBGL) : "none";
      });
      if (/swiftshader|llvmpipe|software|none/i.test(gpu))
        throw new Error(`no real GPU (${gpu})`);
      for (const id of SCENES) {
        await page.evaluate((sid) => {
          const el = document.querySelector(`[data-scene="${sid}"]`);
          window.scrollTo(
            0,
            el.getBoundingClientRect().top + scrollY - innerHeight * 1.5,
          );
        }, id);
        await page.waitForFunction(
          (sid) => {
            const t =
              document.querySelector(`[data-scene="${sid}"]`)?.textContent ??
              "";
            return (
              t !== "" &&
              !t.includes("Loading the 3D scene") &&
              !t.includes("cannot draw")
            );
          },
          id,
          { timeout: 240_000 },
        );
        // the poster has the box's shape and size at every viewport, so the canvas is forced to the box
        await page.addStyleTag({
          content: `[data-scene="${id}"] canvas{inset:auto !important;width:${b.box[0]}px !important;height:${b.box[1]}px !important;max-width:none !important}`,
        });
        await page.waitForTimeout(600);
        for (const [name, p] of [
          ["start", 0],
          ["end", 1],
        ]) {
          await toProgress(page, id, p);
          await settled(page, id);
          const url = await page.evaluate(
            (sid) =>
              document
                .querySelector(`[data-scene="${sid}"] canvas`)
                .toDataURL("image/png"),
            id,
          );
          const file = `${OUT}/${id}-${name}-${theme}-${b.band}.avif`;
          const png = Buffer.from(url.split(",")[1], "base64");
          const info = await sharp(png).avif({ quality: 60 }).toFile(file);
          written += 1;
          console.info(
            `${file} ${info.width}x${info.height} on ${gpu.slice(0, 40)}`,
          );
        }
      }
      await ctx.close();
    }
} finally {
  await browser.close();
}
if (written === 0) {
  console.error("wrote no posters");
  process.exit(1);
}
console.info(`${written} posters written`);
