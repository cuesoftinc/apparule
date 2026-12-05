// The sticky header hides the page scrolling under it: rendered pixels of the bar
// with page text under it must match the bar with nothing under it, in Chromium
// and WebKit (which paints no backdrop blur here, so the fill alone holds the
// page back), in Light and Dark, with and without Reduce Motion, at 390 and
// 1440 px. Not a hit test: pixels.
import { expect, test, type Page } from "@playwright/test";
import { WIDTHS, frames, raw, viewOptions } from "./slideshow-helpers";

// The bar's fill is the page ground, opaque: two levels of rounding at most.
const MAX_SHOW_THROUGH = 2;
const BAR_HEIGHT = 64;
const VIEWS = WIDTHS.filter(
  (view) => view.width === 390 || view.width === 1440,
);
const NO_FILL =
  'nav[aria-label="Home"]{background:transparent !important;backdrop-filter:none !important;-webkit-backdrop-filter:none !important}';
const CLEAR_UNDER = "main{visibility:hidden !important}";

/** Scrolls so a line of body text sits under the bar. */
async function textUnderBar(page: Page) {
  await page.evaluate((bar) => {
    const line = [...document.querySelectorAll("p")].find((p) =>
      /Escrow held/.test(p.textContent ?? ""),
    );
    if (!line) throw new Error("no text line to put under the header");
    window.scrollTo(
      0,
      line.getBoundingClientRect().top + window.scrollY - bar / 2,
    );
  }, BAR_HEIGHT);
  await page.waitForTimeout(700);
  await frames(page);
}

/** Largest channel difference between the bar's render with the page under it and with the page cleared away. */
async function showThrough(page: Page, extraCss: string) {
  const style = await page.addStyleTag({
    content: `nextjs-portal{display:none !important}${extraCss}`,
  });
  await page.waitForTimeout(450);
  await frames(page);
  const clip = {
    x: 0,
    y: 0,
    width: page.viewportSize()!.width,
    height: BAR_HEIGHT - 1,
  };
  const over = await raw(page, clip);
  const clear = await page.addStyleTag({ content: CLEAR_UNDER });
  await frames(page);
  const bare = await raw(page, clip);
  await clear.evaluate((node) => (node as HTMLElement).remove());
  await style.evaluate((node) => (node as HTMLElement).remove());
  // the bar's fill eases back in (200 ms) when a rule that took it off goes
  await page.waitForTimeout(450);
  let worst = 0;
  for (let k = 0; k < over.data.length; k += 1) {
    worst = Math.max(worst, Math.abs(over.data[k] - bare.data[k]));
  }
  return worst;
}

for (const view of VIEWS) {
  for (const scheme of ["light", "dark"] as const) {
    for (const reduced of [false, true]) {
      const motion = reduced ? "Reduce Motion" : "normal motion";
      test(`the header shows at most ${MAX_SHOW_THROUGH} levels of the page under it, ${view.name}, ${scheme}, ${motion}`, async ({
        browser,
        baseURL,
      }) => {
        const context = await browser.newContext(
          viewOptions(baseURL, view, {
            colorScheme: scheme,
            reducedMotion: reduced ? "reduce" : "no-preference",
          }),
        );
        await context.addInitScript((theme) => {
          try {
            localStorage.setItem("apparule.theme", theme);
          } catch {
            // storage blocked: the colour scheme still applies
          }
        }, scheme);
        const page = await context.newPage();
        await page.goto("/");
        await page.locator("#fashion-weeks").waitFor({ state: "attached" });
        await textUnderBar(page);
        // the control: with the fill taken off, the page text under the bar is plain to see
        const plain = await showThrough(page, NO_FILL);
        expect(plain, "text under a bare bar").toBeGreaterThan(100);
        const shown = await showThrough(page, "");
        expect(
          shown,
          "levels of the page showing through the header",
        ).toBeLessThanOrEqual(MAX_SHOW_THROUGH);
        await context.close();
      });
    }
  }
}
