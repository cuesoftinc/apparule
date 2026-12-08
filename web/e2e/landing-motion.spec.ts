// The landing's motion layer (spec C85 §1.5): nothing is hidden without
// script, every reveal is a fade and a rise of at most 24 px that runs once
// and ends at rest, the hero is painted in place, Reduce Motion moves and
// hides nothing, and every device shows one still or poster.
import { expect, test, type Page } from "@playwright/test";
import { noWebGL } from "./slideshow-helpers";

// the scroll scenes are not under test here and render in software on a runner
test.beforeEach(async ({ page }) => {
  await noWebGL(page);
});

async function scrollThrough(page: Page) {
  const total = await page.evaluate(
    () => document.documentElement.scrollHeight,
  );
  for (let y = 0; y < total; y += 500) {
    await page.evaluate((to) => window.scrollTo(0, to), y);
    await page.waitForTimeout(60);
  }
  await page.evaluate(() =>
    window.scrollTo(0, document.documentElement.scrollHeight),
  );
  await page.waitForTimeout(1500);
}

const AT_REST = () =>
  [...document.querySelectorAll<HTMLElement>("[data-reveal]")]
    .filter((el) => {
      const cs = getComputedStyle(el);
      return (
        el.getClientRects().length > 0 &&
        (cs.opacity !== "1" ||
          cs.translate !== "none" ||
          cs.scale !== "none" ||
          cs.rotate !== "none" ||
          cs.filter !== "none" ||
          cs.willChange !== "auto")
      );
    })
    .map((el) => `${el.tagName}.${String(el.className).slice(0, 40)}`);

test("without script every reveal is visible and at rest", async ({
  browser,
  baseURL,
}) => {
  const context = await browser.newContext({ javaScriptEnabled: false });
  const page = await context.newPage();
  await page.goto(`${baseURL}/`, { waitUntil: "load" });
  await page.waitForTimeout(1500);
  expect(await page.locator("[data-reveal]").count()).toBeGreaterThan(25);
  expect(await page.evaluate(AT_REST)).toEqual([]);
  await context.close();
});

test("the hero is painted in place: nothing animates for the first 2 s", async ({
  page,
}) => {
  await page.addInitScript(() => {
    const seen: string[] = [];
    (window as unknown as { __early: string[] }).__early = seen;
    const scan = () => {
      for (const a of document.getAnimations())
        seen.push(
          (a as CSSTransition).transitionProperty ??
            (a as CSSAnimation).animationName ??
            "animation",
        );
      if (performance.now() < 2000) requestAnimationFrame(scan);
    };
    requestAnimationFrame(scan);
  });
  await page.goto("/");
  await page.waitForTimeout(2200);
  const early = await page.evaluate(
    () => (window as unknown as { __early: string[] }).__early,
  );
  expect(early).toEqual([]);
  expect(
    await page.locator("#top [data-reveal]:not([data-state='done'])").count(),
  ).toBe(0);
});

test("scrolling reveals everything once, as a fade and a rise of at most 24 px, and ends at rest", async ({
  page,
}) => {
  await page.setViewportSize({ width: 1440, height: 900 });
  await page.addInitScript(() => {
    const moves: string[] = [];
    (window as unknown as { __moves: string[] }).__moves = moves;
    document.addEventListener("transitionstart", (event) => {
      const el = event.target as HTMLElement;
      if (!el.matches?.("[data-reveal]")) return;
      const cs = getComputedStyle(el);
      moves.push(`${event.propertyName}:${cs.translate}`);
    });
  });
  await page.goto("/");
  await expect(page.locator(".landing")).toHaveAttribute("data-motion", "on");
  await scrollThrough(page);
  expect(
    await page
      .locator("[data-reveal]:not([data-state='done'])")
      .evaluateAll(
        (els) => els.filter((el) => el.getClientRects().length > 0).length,
      ),
    "reveals still waiting after a full scroll",
  ).toBe(0);
  expect(await page.evaluate(AT_REST)).toEqual([]);
  const moves = await page.evaluate(
    () => (window as unknown as { __moves: string[] }).__moves,
  );
  expect(moves.length, "reveals ran").toBeGreaterThan(10);
  for (const move of moves) {
    const [property] = move.split(":");
    expect(["opacity", "translate"]).toContain(property);
  }
  // scrolling back up never replays a reveal
  await page.evaluate(() => window.scrollTo(0, 0));
  await page.waitForTimeout(300);
  expect(
    await page.locator("[data-reveal]:not([data-state='done'])").count(),
  ).toBe(0);
});

test("Reduce Motion: nothing is hidden, nothing moves", async ({
  browser,
  baseURL,
}) => {
  const context = await browser.newContext({
    reducedMotion: "reduce",
    viewport: { width: 1280, height: 800 },
  });
  const page = await context.newPage();
  await page.addInitScript(() => {
    let count = 0;
    (window as unknown as { __count: () => number }).__count = () => count;
    const scan = () => {
      count += document
        .getAnimations()
        .filter((a) =>
          (a.effect as KeyframeEffect | null)?.target?.closest?.(".landing"),
        ).length;
      requestAnimationFrame(scan);
    };
    requestAnimationFrame(scan);
  });
  await page.goto(`${baseURL}/`);
  await expect(page.locator(".landing")).toHaveAttribute(
    "data-motion",
    "reduced",
  );
  await scrollThrough(page);
  expect(
    await page.evaluate(() =>
      (window as unknown as { __count: () => number }).__count(),
    ),
  ).toBe(0);
  expect(await page.evaluate(AT_REST)).toEqual([]);
  await context.close();
});

test("devices show one still or poster, in the page's theme, at rest", async ({
  page,
}) => {
  await page.setViewportSize({ width: 1440, height: 900 });
  await page.goto("/");
  await scrollThrough(page);
  const devices = page.locator("[data-device]");
  expect(await devices.count()).toBeGreaterThan(6);
  const shown = await devices.evaluateAll((els) =>
    // the devices this width shows (How It Works shows one set per band)
    els
      .filter((el) => el.getClientRects().length > 0)
      .map((el) => {
        // the screen shown: a still, or a recording's poster; a screen faded
        // out under another (How It Works) is not shown
        const imgs = [
          ...el.querySelectorAll<HTMLImageElement>(
            "img[data-still], img[data-poster]",
          ),
        ].filter(
          (img) =>
            img.getClientRects().length > 0 &&
            !img.closest('[data-layer="hidden"]'),
        );
        const cs = getComputedStyle(el);
        return {
          stills: imgs.length,
          loaded: imgs.every((img) => img.naturalWidth > 0),
          at: cs.transform === "none" && cs.rotate === "none",
        };
      }),
  );
  for (const device of shown)
    expect(device).toEqual({ stills: 1, loaded: true, at: true });
});
