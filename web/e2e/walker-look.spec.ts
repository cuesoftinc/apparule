// The walker carries her picture's film grain and stands in its light, measured
// on the render in Chromium and WebKit at phone 390 and desktop 1440, for all 26
// events: the page is shot with her and again with her layers hidden (the
// picture alone, caption and scrim hidden in both), her alpha is read from her
// canvas, and
//  - grain: her noise (the quietest 10% of 12 by 12 windows inside her torso,
//    src/data/grain-estimate.ts) against the picture's (the same estimate over
//    the ground 14 to 60 px round her, clipped blacks and whites left out) is
//    within GRAIN_RATIO, or within GRAIN_CLEAN_GAP levels where the picture is
//    under GRAIN_CLEAN_BELOW levels (src/data/walker-look-bounds.ts);
//  - light: the brightest quarter of her pixels against the brightest quarter
//    of that ground (her lit cloth against the venue's lit surfaces) is within
//    LIGHT_RATIO in luminance, and the colour cast of the two (the log of red
//    over blue) within CAST_GAP;
//  - edge: no more than DARK_RING_MAX of her partly clear edge pixels sit darker
//    than both the solid pixel beside them and the picture behind.
// The measuring is src/data/walker-look-measure.ts, which the fit of the looks shares.
// A pixel measurement: it runs with the glyph contrast, once per integration batch.
import { appendFileSync } from "node:fs";
import { expect, test, type Page } from "@playwright/test";
import { measureLook, type LookReading } from "../src/data/walker-look-measure";
import {
  CAST_GAP,
  DARK_RING_MAX,
  GRAIN_CLEAN_BELOW,
  GRAIN_CLEAN_GAP,
  GRAIN_RATIO,
  LIGHT_RATIO,
  castMatches,
  grainMatches,
  lightMatches,
  ringMatches,
} from "../src/data/walker-look-bounds";
import {
  eventSlug,
  slideshowEvents,
  todayIso,
} from "../src/data/fashion-events";
import {
  WIDTHS,
  frames,
  open,
  raw,
  scrollToStep,
  waitForWalker,
} from "./slideshow-helpers";

const VIEWS = WIDTHS.filter((v) => v.width === 390 || v.width === 1440);
const HIDE_PAGE =
  'nextjs-portal,[data-testid="fashion-caption"],[data-testid="fashion-meta"],[data-testid="fashion-scrim"]{visibility:hidden !important}html[data-nw="1"] [data-testid="fashion-walker-canvas"],html[data-nw="1"] [data-testid="fashion-reflection"],html[data-nw="1"] [data-testid="fashion-shadow"],html[data-nw="1"] [data-testid="fashion-walker-poster"],html[data-nw="1"] [data-testid="fashion-walker"] video{visibility:hidden !important}';

/** Her alpha at screen resolution, the box it sits in, her sole line (percent of the box) and the stage's rectangle. */
async function readWalker(page: Page) {
  return page.evaluate(() => {
    const canvas = document.querySelector<HTMLCanvasElement>(
      '[data-testid="fashion-walker-canvas"]',
    )!;
    const rect = canvas.getBoundingClientRect();
    const w = Math.round(rect.width);
    const h = Math.round(rect.height);
    const copy = document.createElement("canvas");
    copy.width = w;
    copy.height = h;
    const ctx = copy.getContext("2d")!;
    ctx.drawImage(canvas, 0, 0, w, h);
    const data = ctx.getImageData(0, 0, w, h).data;
    const alpha = new Uint8Array(w * h);
    for (let i = 0; i < w * h; i++) alpha[i] = data[i * 4 + 3];
    let bin = "";
    for (let i = 0; i < alpha.length; i += 8192) {
      bin += String.fromCharCode.apply(
        null,
        alpha.subarray(i, i + 8192) as unknown as number[],
      );
    }
    const stage = document
      .querySelector('[data-testid="fashion-stage"]')!
      .getBoundingClientRect();
    return {
      left: rect.left,
      top: rect.top,
      w,
      h,
      alpha: btoa(bin),
      sole:
        parseFloat(
          getComputedStyle(canvas.parentElement!).getPropertyValue("--sole"),
        ) || 95,
      stage: {
        x: Math.max(0, Math.round(stage.left)),
        y: Math.max(0, Math.round(stage.top)),
        width: Math.round(stage.width),
        height: Math.round(stage.height),
      },
    };
  });
}

async function measureEvent(page: Page, index: number): Promise<LookReading> {
  await scrollToStep(page, index);
  await page.waitForFunction((n) => {
    const img = document.querySelectorAll<HTMLImageElement>(
      '[data-testid="fashion-track"] [data-testid="fashion-picture"] img',
    )[n];
    return !!img && img.complete && img.naturalWidth > 0;
  }, index);
  await waitForWalker(page);
  await page.waitForTimeout(900);
  await frames(page);
  const walker = await readWalker(page);
  const view = page.viewportSize()!;
  const full = { x: 0, y: 0, width: view.width, height: view.height };
  const withHer = await raw(page, full);
  await page.evaluate(() =>
    document.documentElement.setAttribute("data-nw", "1"),
  );
  await frames(page);
  await page.waitForTimeout(150);
  const without = await raw(page, full);
  await page.evaluate(() =>
    document.documentElement.removeAttribute("data-nw"),
  );
  return measureLook({
    withHer,
    without,
    alpha: Uint8Array.from(Buffer.from(walker.alpha, "base64")),
    box: {
      left: walker.left,
      top: walker.top,
      width: walker.w,
      height: walker.h,
    },
    sole: walker.sole,
    stage: walker.stage,
  });
}

for (const view of VIEWS) {
  test(`her grain matches the picture's within ${GRAIN_RATIO[0]} to ${GRAIN_RATIO[1]} (or ${GRAIN_CLEAN_GAP} levels under ${GRAIN_CLEAN_BELOW}), her light its venue's within ${LIGHT_RATIO[0]} to ${LIGHT_RATIO[1]} times and her cast within ${CAST_GAP} and no dark halo over ${100 * DARK_RING_MAX}% of her edge, for all 26 events at ${view.name}`, async ({
    browser,
    baseURL,
  }) => {
    test.setTimeout(1_800_000);
    const order = slideshowEvents(todayIso());
    const { context, page } = await open(
      browser,
      baseURL,
      view,
      "light",
      HIDE_PAGE,
    );
    const engine = browser.browserType().name();
    const lines: string[] = [];
    const failures: string[] = [];
    for (const [i, event] of order.entries()) {
      const slug = eventSlug(event.name);
      const r = await measureEvent(page, i);
      lines.push(
        `${engine} ${view.width} ${slug} grain ${r.grainRatio.toFixed(2)} (her ${r.herSigma.toFixed(2)}, ground ${r.roundSigma.toFixed(2)}) light ${r.lightRatio.toFixed(2)} cast ${r.castGap.toFixed(2)} dark ring ${(100 * r.darkRing).toFixed(1)}%`,
      );
      if (!grainMatches(r.herSigma, r.roundSigma)) {
        failures.push(`${slug} grain ratio ${r.grainRatio.toFixed(2)}`);
      }
      if (!lightMatches(r.lightRatio)) {
        failures.push(`${slug} light ratio ${r.lightRatio.toFixed(2)}`);
      }
      if (!castMatches(r.castGap)) {
        failures.push(`${slug} cast gap ${r.castGap.toFixed(2)}`);
      }
      if (!ringMatches(r.darkRing)) {
        failures.push(`${slug} dark ring ${(100 * r.darkRing).toFixed(1)}%`);
      }
    }
    if (process.env.GLYPH_OUT) {
      appendFileSync(process.env.GLYPH_OUT, `${lines.join("\n")}\n`);
    }
    expect(lines).toHaveLength(26);
    expect(failures, "events outside the stated tolerances").toEqual([]);
    await context.close();
  });
}
