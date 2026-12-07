// The landing's third scroll scene (the runway walk) draws the model as a
// video-textured billboard. The clip's backdrop is transparent; an engine that
// decodes a clip without its alpha plane (WebKit uploading the HEVC clip to
// WebGL, or its VP9 clip) fills it with black, a slab round her. The scene
// reads the first drawn frame of the clip it was given, moves to the next clip
// when that frame is opaque and shows the matted still frame when none has
// alpha. Sampled on the scene's canvas on a phone and on an iPad in portrait,
// in Chromium and WebKit (a real iPhone and iPad Safari are checked by hand).
// Which clips keep alpha depends on the engine build (macOS WebKit keeps the
// HEVC clip's; WebKit on Linux keeps neither), so the spec probes each clip the
// engine is offered and expects the still exactly when none of them has alpha.
import { readFileSync } from "node:fs";
import { join } from "node:path";
import {
  expect,
  test,
  type Browser,
  type Page,
  type Route,
} from "@playwright/test";

const VIEWS = [
  { name: "phone", width: 390, height: 844 },
  { name: "iPad portrait", width: 744, height: 1133 },
] as const;
// A clip with no alpha at all: the venue's opaque runway video.
const OPAQUE_CLIP = readFileSync(
  join(process.cwd(), "public/landing/runway/runway-480p.webm"),
);
// Pure black cannot come from the lit venue or from her, only from a slab.
const SLAB_MAX_SHARE = 0.002;
// Her red gown: enough of it in the canvas to know she was drawn.
const WALKER_MIN_SHARE = 0.01;
// Near the end of the scroll she walks up to the camera and fills the frame.
const WALKER_NEAR_SHARE = 0.07;

test.setTimeout(120_000);

// Serves the opaque clip with the byte ranges a video element asks for.
async function serveOpaque(route: Route) {
  const range = /bytes=(\d+)-(\d*)/.exec(route.request().headers().range ?? "");
  const start = range ? Number(range[1]) : 0;
  const end = range?.[2]
    ? Math.min(Number(range[2]), OPAQUE_CLIP.length - 1)
    : OPAQUE_CLIP.length - 1;
  await route.fulfill({
    status: range ? 206 : 200,
    contentType: "video/webm",
    headers: {
      "accept-ranges": "bytes",
      ...(range
        ? { "content-range": `bytes ${start}-${end}/${OPAQUE_CLIP.length}` }
        : {}),
    },
    body: OPAQUE_CLIP.subarray(start, end + 1),
  });
}

// The clips an engine is offered, in the order the scene tries them.
const CLIPS = {
  webkit: ["/landing/runway/walker.mov", "/landing/runway/walker.webm"],
  chromium: ["/landing/runway/walker.webm"],
} as const;

// Draws the clip's first frame on a 2D canvas, as the scene does, and reads
// whether the four corners are clear: "alpha", "opaque" or "unplayable".
async function clipKeepsAlpha(
  page: Page,
  src: string,
): Promise<"alpha" | "opaque" | "unplayable"> {
  return page.evaluate(async (url) => {
    const video = document.createElement("video");
    video.muted = true;
    video.playsInline = true;
    video.preload = "auto";
    video.crossOrigin = "anonymous";
    Object.assign(video.style, {
      position: "fixed",
      left: "0",
      top: "0",
      width: "1px",
      height: "1px",
      opacity: "0",
      pointerEvents: "none",
    });
    document.body.appendChild(video);
    let failed = false;
    video.addEventListener("error", () => {
      failed = true;
    });
    video.src = url;
    video.load();
    const canvas = document.createElement("canvas");
    const ctx = canvas.getContext("2d", { willReadFrequently: true })!;
    const alphaAt = (x: number, y: number, w: number, h: number) =>
      ctx.getImageData(Math.max(0, x), Math.max(0, y), w, h).data;
    let verdict: "alpha" | "opaque" | "unplayable" = "unplayable";
    for (let i = 0; i < 300 && !failed; i++) {
      await new Promise((resolve) => setTimeout(resolve, 100));
      if (video.readyState < 2 || !video.videoWidth) continue;
      canvas.width = video.videoWidth;
      canvas.height = video.videoHeight;
      ctx.globalCompositeOperation = "copy";
      ctx.drawImage(video, 0, 0);
      const { width, height } = canvas;
      const figure = alphaAt(
        Math.round(width / 2) - 8,
        Math.round(height * 0.45),
        16,
        16,
      );
      let drawn = false;
      for (let k = 3; k < figure.length; k += 4)
        if (figure[k] > 0) drawn = true;
      if (!drawn) continue;
      verdict = "alpha";
      for (const [x, y] of [
        [0, 0],
        [width - 8, 0],
        [0, height - 8],
        [width - 8, height - 8],
      ]) {
        const corner = alphaAt(x, y, 8, 8);
        for (let k = 3; k < corner.length; k += 4)
          if (corner[k] > 8) verdict = "opaque";
      }
      break;
    }
    video.remove();
    return verdict;
  }, src);
}

async function openRunway(
  browser: Browser,
  view: (typeof VIEWS)[number],
  opaque: boolean,
) {
  const context = await browser.newContext({
    viewport: { width: view.width, height: view.height },
    deviceScaleFactor: 1,
    hasTouch: true,
    isMobile: true,
  });
  const page = await context.newPage();
  const requested: string[] = [];
  page.on("request", (request) => {
    const match = /\/landing\/runway\/((?:walker|venue)[^?]*)/.exec(
      request.url(),
    );
    if (match) requested.push(match[1]);
  });
  if (opaque) {
    await page.route(/\/landing\/runway\/walker\.(mov|webm)/, serveOpaque);
  }
  await page.goto("/", { waitUntil: "load" });
  return { page, context, requested };
}

async function scrollTo(page: Page, progress: number) {
  await page.evaluate((to) => {
    const track = document.querySelector<HTMLElement>('[data-scene="runway"]');
    if (!track) throw new Error("no runway scene");
    const stage = track.firstElementChild as HTMLElement;
    const pin = parseFloat(getComputedStyle(stage).top);
    const rect = track.getBoundingClientRect();
    const travel = rect.height - stage.offsetHeight;
    window.scrollTo(0, window.scrollY + rect.top - pin + travel * to);
  }, progress);
}

async function measure(page: Page) {
  return page.evaluate(() => {
    const canvas = document.querySelector<HTMLCanvasElement>(
      '[data-scene="runway"] canvas',
    );
    const ctx = canvas?.getContext("2d");
    if (!canvas || !ctx || canvas.width < 2) return null;
    const { data } = ctx.getImageData(0, 0, canvas.width, canvas.height);
    let black = 0;
    let red = 0;
    for (let i = 0; i < data.length; i += 4) {
      const [r, g, b] = [data[i], data[i + 1], data[i + 2]];
      if (Math.max(r, g, b) <= 3) black++;
      if (r > 140 && g < 90 && b < 90) red++;
    }
    const total = canvas.width * canvas.height;
    return { black: black / total, red: red / total };
  });
}

for (const view of VIEWS) {
  test.describe(view.name, () => {
    test("she is drawn with no opaque slab round her, on the clip the engine can use", async ({
      browser,
      browserName,
    }) => {
      const { page, context, requested } = await openRunway(
        browser,
        view,
        false,
      );
      for (const progress of [0.6, 0.95]) {
        await scrollTo(page, progress);
        await expect
          .poll(async () => (await measure(page))?.red ?? 0, {
            message: "her gown never reached the scene's canvas",
            timeout: 60_000,
          })
          .toBeGreaterThan(WALKER_MIN_SHARE);
        await page.waitForTimeout(1500);
        const sample = await measure(page);
        expect(sample?.black ?? 1, `black share at ${progress}`).toBeLessThan(
          SLAB_MAX_SHARE,
        );
        expect(sample?.red ?? 0).toBeGreaterThan(WALKER_MIN_SHARE);
        if (progress > 0.9)
          expect(sample?.red ?? 0, "she should fill the frame").toBeGreaterThan(
            WALKER_NEAR_SHARE,
          );
      }
      expect(
        requested.some((name) => /^venue-(light|dark)\.webp$/.test(name)),
        "the rendered venue plate was never loaded",
      ).toBe(true);
      const verdicts: string[] = [];
      let usable = false;
      for (const src of CLIPS[browserName as keyof typeof CLIPS]) {
        const verdict = await clipKeepsAlpha(page, src);
        verdicts.push(`${src}: ${verdict}`);
        if (verdict === "alpha") {
          usable = true;
          break;
        }
      }
      expect(
        requested.includes("walker-still.webp"),
        `the still is only for engines where no clip keeps alpha (${verdicts.join(", ")})`,
      ).toBe(!usable);
      // Safari stays on the HEVC clip while it has alpha; the others take the VP9 one.
      if (browserName === "webkit" && process.platform === "darwin") {
        expect(usable, verdicts.join(", ")).toBe(true);
        expect(requested).toContain("walker.mov");
        expect(requested).not.toContain("walker.webm");
      }
      if (browserName === "chromium") {
        expect(usable, verdicts.join(", ")).toBe(true);
        expect(requested).toContain("walker.webm");
        expect(requested).not.toContain("walker.mov");
      }
      await context.close();
    });

    test("with no alpha in any clip she is the matted still, never a black box", async ({
      browser,
    }) => {
      const { page, context, requested } = await openRunway(
        browser,
        view,
        true,
      );
      await scrollTo(page, 0.6);
      await expect
        .poll(async () => (await measure(page))?.red ?? 0, {
          message: "the still frame never reached the scene's canvas",
          timeout: 60_000,
        })
        .toBeGreaterThan(WALKER_MIN_SHARE);
      await page.waitForTimeout(1500);
      const sample = await measure(page);
      expect(sample?.black ?? 1).toBeLessThan(SLAB_MAX_SHARE);
      expect(requested).toContain("walker-still.webp");
      await context.close();
    });
  });
}
