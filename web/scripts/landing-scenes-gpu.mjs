// The See It First checks that need a real GPU (spec C85 §1.9), run in a
// local real-browser gate, never headless CI: in Chromium on the machine's GPU
// (Metal on a Mac) at 1440 and iPad 834 and iPhone 393, Light and Dark, each
// scene clears to the page ground (corner pixel within 2 per channel), every
// 10% of its track changes at least 0.5% of the picture, and scrolling its
// track keeps the frame time in budget (95% of frames within 20 ms from 744,
// 40 ms on phones, which draw at 30 fps; none over 100 ms). Needs the web app
// serving (BASE, default http://127.0.0.1:3311). Prints what it read; exits 3
// on findings, 1 when it breaks, and fails when it reads nothing.
import { chromium } from "@playwright/test";

const BASE = process.env.BASE ?? "http://127.0.0.1:3311";
const IPAD =
  "Mozilla/5.0 (iPad; CPU OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1";
const IPHONE =
  "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1";
const VIEWS = [
  { name: "desktop 1440", width: 1440, height: 900, touch: false, budget: 20 },
  { name: "iPad 834", width: 834, height: 1112, ua: IPAD, budget: 20 },
  { name: "iPhone 393", width: 393, height: 852, ua: IPHONE, budget: 40 },
];
const SCENES = ["garment", "body", "runway"];
const ARGS =
  process.platform === "darwin"
    ? ["--use-angle=metal", "--enable-gpu", "--ignore-gpu-blocklist"]
    : ["--enable-gpu", "--ignore-gpu-blocklist"];

const findings = [];
console.info(
  "See It First GPU gate: pending the runway clear colour (P5b: its venue until candidate B's walk)",
);
const counts = { clears: 0, tenths: 0, scrolls: 0 };

async function toProgress(page, id, p) {
  await page.evaluate(
    ([sid, f]) => {
      const el = document.querySelector(`[data-track="scene-${sid}"]`);
      const st = el.querySelector("[data-stage]");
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

// waits until the canvas stops changing: the smoothing has reached the scroll position
async function settled(page, id) {
  let last = "";
  for (let i = 0; i < 120; i += 1) {
    await page.waitForTimeout(250);
    const now = (await frame(page, id, 48)).join(",");
    if (now === last) return;
    last = now;
  }
  throw new Error(`scene-${id} never settled`);
}

async function frame(page, id, size = 120) {
  return page.evaluate(
    ([sid, w]) => {
      const c = document.querySelector(`[data-track="scene-${sid}"] canvas`);
      const h = Math.round((w * c.height) / c.width);
      const o = document.createElement("canvas");
      o.width = w;
      o.height = h;
      const ctx = o.getContext("2d");
      ctx.drawImage(c, 0, 0, w, h);
      return Array.from(ctx.getImageData(0, 0, w, h).data);
    },
    [id, size],
  );
}

try {
  const browser = await chromium.launch({ args: ARGS });
  for (const view of VIEWS)
    for (const theme of ["light", "dark"]) {
      const touch = view.ua !== undefined;
      const context = await browser.newContext({
        viewport: { width: view.width, height: view.height },
        deviceScaleFactor: 2,
        hasTouch: touch,
        isMobile: touch,
        userAgent: view.ua,
      });
      await context.addInitScript((t) => {
        localStorage.setItem("apparule.theme", t);
      }, theme);
      const page = await context.newPage();
      await page.goto(`${BASE}/`, { waitUntil: "load" });
      await page
        .locator(".landing[data-motion]")
        .waitFor({ state: "attached" });
      const gpu = await page.evaluate(() => {
        const gl = document.createElement("canvas").getContext("webgl2");
        const info = gl?.getExtension("WEBGL_debug_renderer_info");
        return info ? gl.getParameter(info.UNMASKED_RENDERER_WEBGL) : "none";
      });
      if (/swiftshader|llvmpipe|software|none/i.test(gpu))
        throw new Error(`no real GPU in this browser (${gpu})`);
      const ground = await page.evaluate(() => {
        const probe = document.createElement("span");
        probe.style.color = "var(--ln-ground)";
        document.querySelector(".landing").appendChild(probe);
        const c = getComputedStyle(probe).color;
        probe.remove();
        return (c.match(/\d+(\.\d+)?/g) ?? []).slice(0, 3).map(Number);
      });
      const where = `${view.name} ${theme}`;
      for (const id of SCENES) {
        await page.evaluate((sid) => {
          const el = document.querySelector(`[data-track="scene-${sid}"]`);
          window.scrollTo(
            0,
            el.getBoundingClientRect().top + scrollY - innerHeight * 1.5,
          );
        }, id);
        await page
          .locator(`[data-stage="scene-${id}"][data-phase="drawn"]`)
          .waitFor({ state: "attached", timeout: 180_000 });
        // the clear colour
        await toProgress(page, id, 0);
        await settled(page, id);
        const corner = await page.evaluate((sid) => {
          const c = document.querySelector(
            `[data-track="scene-${sid}"] canvas`,
          );
          return Array.from(
            c.getContext("2d").getImageData(2, 2, 1, 1).data.slice(0, 3),
          );
        }, id);
        counts.clears += 1;
        if (
          id !== "runway" &&
          corner.some((v, i) => Math.abs(v - ground[i]) > 2)
        )
          findings.push(
            `${where} ${id}: clears to rgb(${corner.join(", ")}), not the ground rgb(${ground.join(", ")})`,
          );
        // every tenth of the track changes the picture
        let before = await frame(page, id);
        for (let k = 1; k <= 10; k += 1) {
          await toProgress(page, id, k / 10);
          await settled(page, id);
          const now = await frame(page, id);
          let changed = 0;
          for (let i = 0; i < now.length; i += 4) {
            const d =
              (Math.abs(now[i] - before[i]) +
                Math.abs(now[i + 1] - before[i + 1]) +
                Math.abs(now[i + 2] - before[i + 2])) /
              3;
            if (d > 12) changed += 1;
          }
          counts.tenths += 1;
          const share = changed / (now.length / 4);
          if (share < 0.005)
            findings.push(
              `${where} ${id}: ${(k - 1) * 10}% to ${k * 10}% of its track changes ${(share * 100).toFixed(2)}% of the picture`,
            );
          before = now;
        }
        // frame time while the track scrolls through in about two seconds
        await toProgress(page, id, 0);
        await page.waitForTimeout(800);
        const times = await page.evaluate(async (sid) => {
          const el = document.querySelector(`[data-track="scene-${sid}"]`);
          const st = el.querySelector("[data-stage]");
          const travel = el.offsetHeight - st.offsetHeight;
          const from = scrollY;
          const out = [];
          await new Promise((done) => {
            let last = performance.now();
            let n = 0;
            const step = (now) => {
              out.push(now - last);
              last = now;
              n += 1;
              window.scrollTo(0, from + (travel * n) / 120);
              if (n < 120) requestAnimationFrame(step);
              else done();
            };
            requestAnimationFrame(step);
          });
          return out.slice(1);
        }, id);
        counts.scrolls += 1;
        const sorted = [...times].sort((a, b) => a - b);
        const p95 = sorted[Math.floor(sorted.length * 0.95)];
        const max = sorted[sorted.length - 1];
        console.info(
          `${where} ${id}: frame time p95 ${p95.toFixed(1)} ms, max ${max.toFixed(1)} ms over ${times.length} frames`,
        );
        if (p95 > view.budget || max > 100)
          findings.push(
            `${where} ${id}: frame time p95 ${p95.toFixed(1)} ms (budget ${view.budget}), max ${max.toFixed(1)} ms`,
          );
      }
      await context.close();
    }
  await browser.close();
} catch (error) {
  console.error(
    `See It First GPU gate broke: ${error instanceof Error ? error.message : error}`,
  );
  process.exit(1);
}

const empty = Object.entries(counts).filter(([, n]) => n === 0);
for (const [rule] of empty) findings.push(`${rule} read 0 items`);
console.info(
  `See It First GPU gate: read ${JSON.stringify(counts)}; ${findings.length} findings`,
);
for (const f of findings) console.info(`  ${f}`);
process.exit(findings.length > 0 ? 3 : 0);
