// The stage caption's contrast, measured on the pixels of its glyphs as the
// browser renders them, in Chromium and WebKit: the text is rendered white,
// black and transparent over the same picture (its halo stays, as part of the
// text); the pixels the text changes are the glyph pixels, and each is scored
// as the text colour against the background under it (src/data/glyph-contrast.ts).
// Date line 4.5 to 1 and name 3 to 1 (large bold) on EVERY glyph pixel, with no
// share allowed under, for every event at 390, 744, 834, 1024 and 1440 px, in
// Light and Dark, at the caption's centre and at both ends of its shown window.
// A test is one width in one theme; it is the `glyph-*` Playwright projects, run
// once per integration batch (`make web-glyph`), about 4 minutes per engine.
import { appendFileSync } from "node:fs";
import { expect, test, type Page } from "@playwright/test";
import {
  glyphPixels,
  reportGlyphs,
  strayPixels,
  type GlyphBox,
} from "../src/data/glyph-contrast";
import { CAPTION_SCRIM_STRENGTH } from "../src/data/caption-scrim";
import { SUBLINE_WHITE_ALPHA } from "../src/data/fashion-legibility";
import {
  slideshowEvents,
  todayIso,
  eventSlug,
} from "../src/data/fashion-events";
import { WIDTHS, frames, open, raw, scrollToStep } from "./slideshow-helpers";

// The caption is fully shown within 0.34 of a slide of its own.
const DRIFTS = [-0.34, 0, 0.34];
// The separator dot before the date is the one glyph outside the measured boxes.
const MAX_STRAY = 16;
// Hidden text is transparent, not removed: its halo stays in the render, so the
// background under a glyph pixel is the picture, the scrim and the halo.
const TOGGLE =
  'html[data-glyph="hide"] [data-testid="fashion-caption"] h3,html[data-glyph="hide"] [data-testid="fashion-caption"] h3 *,html[data-glyph="hide"] [data-testid="fashion-dateline"],html[data-glyph="hide"] [data-testid="fashion-dateline"] *{color:transparent !important}html[data-glyph="black"] [data-testid="fashion-caption"] h3,html[data-glyph="black"] [data-testid="fashion-caption"] h3 *,html[data-glyph="black"] [data-testid="fashion-dateline"],html[data-glyph="black"] [data-testid="fashion-dateline"] *{color:#000 !important}nextjs-portal{visibility:hidden !important}';

/** The text colour the browser paints the name and the date line with, as red, green, blue and alpha (0 to 1), read as the independent check reads it: through a canvas pixel. */
async function textColours(page: Page) {
  return page.evaluate(() => {
    const read = (el: Element) => {
      const canvas = document.createElement("canvas");
      canvas.width = 1;
      canvas.height = 1;
      const ctx = canvas.getContext("2d", { willReadFrequently: true })!;
      ctx.clearRect(0, 0, 1, 1);
      ctx.fillStyle = getComputedStyle(el).color;
      ctx.fillRect(0, 0, 1, 1);
      const px = ctx.getImageData(0, 0, 1, 1).data;
      return [px[0], px[1], px[2], Math.round((px[3] / 255) * 100) / 100];
    };
    const caption = document.querySelector(
      '[data-testid="fashion-track"] [data-testid="fashion-caption"]',
    )!;
    return {
      name: read(caption.querySelector("h3")!),
      date: read(caption.querySelector('[data-testid="fashion-dateline"]')!),
    };
  });
}

/** Glyph-pixel report of the caption of slide `index` with the stage at `index + drift` slides. */
async function measure(page: Page, index: number, drift: number) {
  const view = page.viewportSize()!;
  let info: GlyphBox[] = [];
  // a scroll that has not settled (a loaded machine) leaves the text off the screen: scroll again until it is on it
  for (let attempt = 0; attempt < 6; attempt += 1) {
    await scrollToStep(page, index + drift);
    await page.waitForFunction((n) => {
      const img = document.querySelectorAll<HTMLImageElement>(
        '[data-testid="fashion-track"] [data-testid="fashion-picture"] img',
      )[n];
      return !!img && img.complete && img.naturalWidth > 0;
    }, index);
    info = await page.evaluate((n) => {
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
    const onScreen =
      info.length > 0 &&
      info.every(
        (b) =>
          b.y >= 0 &&
          b.y + b.h <= view.height &&
          b.x >= 0 &&
          b.x + b.w <= view.width,
      );
    if (onScreen) break;
    if (attempt === 5) {
      throw new Error(
        `caption of slide ${index} at drift ${drift} is not on the screen: ${JSON.stringify(info)}`,
      );
    }
    await page.waitForTimeout(600);
  }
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

function browserName(page: Page): string {
  return page.context().browser()?.browserType().name() ?? "browser";
}

function note(line: string) {
  if (process.env.GLYPH_OUT) appendFileSync(process.env.GLYPH_OUT, `${line}\n`);
}

for (const scheme of ["light", "dark"] as const) {
  for (const view of WIDTHS) {
    test(`caption glyph pixels hold 4.5 to 1 (date line) and 3 to 1 (name) on every pixel for all 26 events at ${view.name}, ${scheme}`, async ({
      browser,
      baseURL,
    }) => {
      test.setTimeout(1_800_000);
      const order = slideshowEvents(todayIso());
      let cases = 0;
      const { context, page } = await open(
        browser,
        baseURL,
        view,
        scheme,
        TOGGLE,
      );
      // the measure scores white at these alphas: the browser paints exactly that
      const colours = await textColours(page);
      expect(colours.name, "name colour").toEqual([255, 255, 255, 1]);
      expect(colours.date, "date line colour").toEqual([
        255,
        255,
        255,
        SUBLINE_WHITE_ALPHA,
      ]);
      for (const [i, event] of order.entries()) {
        const slug = eventSlug(event.name);
        for (const drift of DRIFTS) {
          if (i + drift < 0 || i + drift > order.length - 1) continue;
          const { report, stray } = await measure(page, i, drift);
          cases += 1;
          note(
            `${browserName(page)} ${scheme} ${view.width} ${slug} d${drift} name_px ${report.name.pixels} name_min ${report.name.min.toFixed(2)} date_px ${report.date.pixels} date_below ${report.date.below} date_min ${report.date.min.toFixed(2)} stray ${stray}`,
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
          // soft: one run lists every case that fails
          expect
            .soft(
              report.name.below,
              `${label} name glyph pixels under 3 to 1 (lowest ${report.name.min.toFixed(2)})`,
            )
            .toBe(0);
          expect
            .soft(
              report.date.below,
              `${label} date glyph pixels under 4.5 to 1 (lowest ${report.date.min.toFixed(2)})`,
            )
            .toBe(0);
        }
      }
      await context.close();
      expect(cases).toBe(26 * 3 - 2);
    });
  }
}

// A scrim is darkening for nothing when a lighter one still passes: 0.07 less than each event's strength (0.03 of it headroom for dither) fails on a glyph pixel somewhere.
const LESS = 0.07;
const FLOOR_STRENGTH = 0.1;

test(`each scrim is near the least that passes: ${LESS} less fails on a glyph pixel at some width, Light`, async ({
  browser,
  baseURL,
  browserName: engine,
}) => {
  test.skip(
    engine !== "webkit",
    "WebKit needs the heavier scrim at every event; Chromium passes with less, so only WebKit shows the least",
  );
  test.setTimeout(1_800_000);
  const order = slideshowEvents(todayIso());
  const contexts = [];
  const pages = [];
  for (const view of WIDTHS) {
    const opened = await open(browser, baseURL, view, "light", TOGGLE);
    contexts.push(opened.context);
    pages.push(opened.page);
  }
  const tested: string[] = [];
  for (const [i, event] of order.entries()) {
    const slug = eventSlug(event.name);
    const strength = CAPTION_SCRIM_STRENGTH[slug];
    if (strength < FLOOR_STRENGTH) continue;
    tested.push(slug);
    let failed = "";
    for (const [w, page] of pages.entries()) {
      await page.evaluate(
        ([n, a]) =>
          document
            .querySelectorAll<HTMLElement>('[data-testid="fashion-scrim"]')
            [n].style.setProperty("--scrim-a", String(a)),
        [i, strength - LESS] as const,
      );
      for (const drift of [0, -0.34, 0.34]) {
        if (i + drift < 0 || i + drift > order.length - 1) continue;
        const { report } = await measure(page, i, drift);
        if (report.name.below + report.date.below > 0) {
          failed = `${WIDTHS[w].width} d${drift}`;
          break;
        }
      }
      if (failed) break;
    }
    note(
      `${browserName(pages[0])} least ${slug} ${strength} fails at ${failed || "never"}`,
    );
    expect
      .soft(
        failed,
        `${slug}: strength ${strength} less ${LESS} still passes at every width and drift, so it is darker than it needs to be`,
      )
      .not.toBe("");
  }
  for (const context of contexts) await context.close();
  expect(tested.length).toBeGreaterThan(15);
});

test("the glyph measurement fails where there is no scrim and no halo: a bright floor is read under 4.5 to 1", async ({
  browser,
  baseURL,
}) => {
  const order = slideshowEvents(todayIso());
  const index = order.findIndex((e) => eventSlug(e.name) === "kafart");
  const { context, page } = await open(
    browser,
    baseURL,
    WIDTHS[0],
    "light",
    `${TOGGLE}[data-testid="fashion-scrim"]{--scrim-a:0 !important}[data-testid="fashion-caption"] h3,[data-testid="fashion-dateline"]{text-shadow:none !important}`,
  );
  const { report } = await measure(page, index, 0);
  expect(report.ok).toBe(false);
  expect(report.date.below).toBeGreaterThan(100);
  await context.close();
});
