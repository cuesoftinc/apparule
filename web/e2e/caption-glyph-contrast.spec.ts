// The stage caption's contrast, measured on the pixels of its glyphs as the
// browser renders them: the text is rendered white, black and not at all over
// the same picture; the pixels the text changes are the glyph pixels, and each
// is scored as the text colour against the background under it (src/data/glyph-contrast.ts).
// Date line 4.5 to 1 on 99.5% of its glyph pixels, name 3 to 1 (large bold) on
// all of them, for every event at 390, 744, 834, 1024 and 1440 px, in Light
// and Dark, at the caption's centre and at both ends of its shown window.
import { appendFileSync } from "node:fs";
import { expect, test, type Browser, type Page } from "@playwright/test";
import sharp from "sharp";
import {
  glyphPixels,
  reportGlyphs,
  strayPixels,
  type GlyphBox,
  type RawImage,
} from "../src/data/glyph-contrast";
import {
  slideshowEvents,
  todayIso,
  eventSlug,
} from "../src/data/fashion-events";

const WIDTHS = [
  { name: "phone 390", width: 390, height: 844, touch: true },
  { name: "iPad 744", width: 744, height: 1133, touch: true },
  { name: "iPad 834", width: 834, height: 1194, touch: true },
  { name: "iPad Pro 1024", width: 1024, height: 1366, touch: true },
  { name: "desktop 1440", width: 1440, height: 900, touch: false },
];
// The caption is fully shown within 0.34 of a slide of its own.
const DRIFTS = [-0.34, 0, 0.34];
// The separator dot before the date is the one glyph outside the measured boxes.
const MAX_STRAY = 16;
const TOGGLE =
  'html[data-glyph="hide"] [data-testid="fashion-caption"] h3,html[data-glyph="hide"] [data-testid="fashion-dateline"]{visibility:hidden !important}html[data-glyph="black"] [data-testid="fashion-caption"] h3,html[data-glyph="black"] [data-testid="fashion-dateline"]{color:#000 !important}nextjs-portal{visibility:hidden !important}';

async function open(
  browser: Browser,
  baseURL: string | undefined,
  view: (typeof WIDTHS)[number],
  scheme: "light" | "dark",
) {
  const context = await browser.newContext({
    baseURL,
    viewport: { width: view.width, height: view.height },
    deviceScaleFactor: 1,
    hasTouch: view.touch,
    isMobile: view.touch,
    colorScheme: scheme,
  });
  await context.addInitScript((theme) => {
    try {
      localStorage.setItem("apparule.theme", theme);
    } catch {
      // storage blocked: the colour scheme still applies
    }
  }, scheme);
  const page = await context.newPage();
  await page.goto("/");
  await page.getByTestId("fashion-track").waitFor();
  await page.locator("video source").first().waitFor({ state: "attached" });
  await page.addStyleTag({ content: TOGGLE });
  return { context, page };
}

async function scrollToStep(page: Page, t: number) {
  await page.evaluate(async (at) => {
    const track = document.querySelector<HTMLElement>(
      '[data-testid="fashion-track"]',
    )!;
    const height = track.querySelector<HTMLElement>(
      '[data-testid="fashion-stage"]',
    )!.offsetHeight;
    for (let attempt = 0; attempt < 6; attempt += 1) {
      const wanted = at * height;
      const now = 64 - track.getBoundingClientRect().top;
      if (attempt > 0 && Math.abs(now - wanted) < 0.5) break;
      window.scrollTo(0, window.scrollY + wanted - now);
      await new Promise((done) =>
        requestAnimationFrame(() => requestAnimationFrame(done)),
      );
    }
  }, t);
}

const frames = (page: Page) =>
  page.evaluate(
    () =>
      new Promise<void>((done) =>
        requestAnimationFrame(() => requestAnimationFrame(() => done())),
      ),
  );

async function raw(
  page: Page,
  clip: { x: number; y: number; width: number; height: number },
): Promise<RawImage> {
  const { data, info } = await sharp(
    await page.screenshot({ type: "png", clip }),
  )
    .removeAlpha()
    .raw()
    .toBuffer({ resolveWithObject: true });
  return { data, width: info.width, height: info.height, channels: 3 };
}

/** Glyph-pixel report of the caption of slide `index` with the stage at `index + drift` slides. */
async function measure(page: Page, index: number, drift: number) {
  await scrollToStep(page, index + drift);
  await page.waitForFunction((n) => {
    const img = document.querySelectorAll<HTMLImageElement>(
      '[data-testid="fashion-track"] [data-testid="fashion-picture"] img',
    )[n];
    return !!img && img.complete && img.naturalWidth > 0;
  }, index);
  const info = await page.evaluate((n) => {
    const caption = document.querySelectorAll(
      '[data-testid="fashion-track"] [data-testid="fashion-caption"]',
    )[n]!;
    const boxes: GlyphBox[] = [];
    for (const el of caption.querySelectorAll(
      'h3, [data-testid="fashion-dateline"] > span',
    )) {
      const range = document.createRange();
      range.selectNodeContents(el);
      for (const q of range.getClientRects()) {
        boxes.push({
          kind: el.tagName === "H3" ? "name" : "date",
          x: q.left,
          y: q.top,
          w: q.width,
          h: q.height,
        });
      }
    }
    return boxes;
  }, index);
  const view = page.viewportSize()!;
  const left = Math.max(0, Math.floor(Math.min(...info.map((b) => b.x))) - 12);
  const top = Math.max(0, Math.floor(Math.min(...info.map((b) => b.y))) - 12);
  const clip = {
    x: left,
    y: top,
    width:
      Math.min(
        view.width,
        Math.ceil(Math.max(...info.map((b) => b.x + b.w))) + 12,
      ) - left,
    height:
      Math.min(
        view.height,
        Math.ceil(Math.max(...info.map((b) => b.y + b.h))) + 12,
      ) - top,
  };
  const boxes = info.map((b) => ({ ...b, x: b.x - left, y: b.y - top }));
  // the three renders are taken back to back and retaken if the picture moved under the text
  for (let attempt = 0; attempt < 6; attempt += 1) {
    await page.waitForTimeout(attempt === 0 ? 450 : 800);
    const shown = await raw(page, clip);
    await page.evaluate(() =>
      document.documentElement.setAttribute("data-glyph", "hide"),
    );
    await frames(page);
    const hidden = await raw(page, clip);
    await page.evaluate(() =>
      document.documentElement.setAttribute("data-glyph", "black"),
    );
    await frames(page);
    const black = await raw(page, clip);
    await page.evaluate(() =>
      document.documentElement.removeAttribute("data-glyph"),
    );
    const stray = strayPixels(shown, black, hidden, boxes);
    if (stray > MAX_STRAY && attempt < 5) continue;
    const pixels = glyphPixels(shown, black, hidden, boxes).map((p) => ({
      kind: p.kind,
      ground: p.bg,
    }));
    return { report: reportGlyphs(pixels), stray };
  }
  throw new Error("unreachable");
}

function note(line: string) {
  if (process.env.GLYPH_OUT) appendFileSync(process.env.GLYPH_OUT, `${line}\n`);
}

for (const scheme of ["light", "dark"] as const) {
  test(`caption glyph pixels hold 4.5 to 1 (date line, 99.5%) and 3 to 1 (name) for all 26 events at 5 widths, ${scheme}`, async ({
    browser,
    baseURL,
  }) => {
    test.setTimeout(3_600_000);
    const order = slideshowEvents(todayIso());
    let cases = 0;
    for (const view of WIDTHS) {
      const { context, page } = await open(browser, baseURL, view, scheme);
      for (const [i, event] of order.entries()) {
        const slug = eventSlug(event.name);
        for (const drift of DRIFTS) {
          if (i + drift < 0 || i + drift > order.length - 1) continue;
          const { report, stray } = await measure(page, i, drift);
          cases += 1;
          note(
            `${scheme} ${view.width} ${slug} d${drift} name_px ${report.name.pixels} name_min ${report.name.min.toFixed(2)} date_px ${report.date.pixels} date_held ${(report.date.held * 100).toFixed(2)} date_min ${report.date.min.toFixed(2)} stray ${stray}`,
          );
          const label = `${slug} ${view.name} ${scheme} drift ${drift}`;
          expect(report.name.pixels, `${label} name pixels`).toBeGreaterThan(
            300,
          );
          expect(report.date.pixels, `${label} date pixels`).toBeGreaterThan(
            500,
          );
          expect(
            stray,
            `${label} pixels moved outside the text`,
          ).toBeLessThanOrEqual(MAX_STRAY);
          expect(
            report.name.below,
            `${label} name glyph pixels under 3 to 1 (lowest ${report.name.min.toFixed(2)})`,
          ).toBe(0);
          expect(
            report.date.held,
            `${label} date glyph pixels at 4.5 to 1 (lowest ${report.date.min.toFixed(2)})`,
          ).toBeGreaterThanOrEqual(0.995);
        }
      }
      await context.close();
    }
    expect(cases).toBe(WIDTHS.length * (26 * 3 - 2));
  });
}

test("the glyph measurement fails where there is no scrim: a bright floor is read under 4.5 to 1", async ({
  browser,
  baseURL,
}) => {
  const order = slideshowEvents(todayIso());
  const index = order.findIndex((e) => eventSlug(e.name) === "kafart");
  const { context, page } = await open(browser, baseURL, WIDTHS[0], "light");
  await page.addStyleTag({
    content: '[data-testid="fashion-scrim"]{--scrim-a:0 !important}',
  });
  const { report } = await measure(page, index, 0);
  expect(report.ok).toBe(false);
  expect(report.date.held).toBeLessThan(0.9);
  await context.close();
});
