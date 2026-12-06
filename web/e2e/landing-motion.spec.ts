// The landing's motion layer: nothing is hidden without script, every reveal
// ends visible with its animated properties released, Reduce Motion moves
// nothing, and cards tilt only under a hovering mouse.
import { expect, test, type Page } from "@playwright/test";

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
  await page.waitForTimeout(2500);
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
  await page.waitForTimeout(3000);
  expect(await page.locator("[data-reveal]").count()).toBeGreaterThan(40);
  expect(await page.evaluate(AT_REST)).toEqual([]);
  await context.close();
});

test("scrolling reveals everything, ends visible and releases will-change", async ({
  page,
}) => {
  await page.goto("/");
  await expect(page.locator(".landing")).toHaveAttribute("data-motion", "on");
  await scrollThrough(page);
  expect(
    await page
      .locator("[data-reveal='view']:not([data-state='done'])")
      .evaluateAll(
        (els) => els.filter((el) => el.getClientRects().length > 0).length,
      ),
    "reveals still waiting after a full scroll",
  ).toBe(0);
  expect(await page.evaluate(AT_REST)).toEqual([]);
  const overflow = await page.evaluate(
    () =>
      document.documentElement.scrollWidth -
      document.documentElement.clientWidth,
  );
  expect(overflow).toBeLessThanOrEqual(0);
});

test("Reduce Motion: reveals are opacity fades only and nothing tilts or drifts", async ({
  browser,
  baseURL,
}) => {
  const context = await browser.newContext({
    reducedMotion: "reduce",
    viewport: { width: 1280, height: 800 },
  });
  const page = await context.newPage();
  await page.addInitScript(() => {
    const seen = new Set<string>();
    (window as unknown as { __props: Set<string> }).__props = seen;
    const scan = () => {
      for (const a of document.getAnimations())
        for (const k of (a.effect as KeyframeEffect | null)?.getKeyframes() ??
          [])
          for (const p of Object.keys(k))
            if (
              !["offset", "easing", "composite", "computedOffset"].includes(p)
            )
              seen.add(p);
      requestAnimationFrame(scan);
    };
    requestAnimationFrame(scan);
  });
  await page.goto(`${baseURL}/`);
  await expect(page.locator(".landing")).toHaveAttribute(
    "data-motion",
    "reduced",
  );
  await page.mouse.move(900, 400);
  await page.mouse.move(930, 430);
  await scrollThrough(page);
  const props = await page.evaluate(() => [
    ...(window as unknown as { __props: Set<string> }).__props,
  ]);
  expect(props.filter((p) => p !== "opacity")).toEqual([]);
  expect(await page.locator("[data-tilting]").count()).toBe(0);
  expect(
    await page
      .locator("[data-parallax]")
      .evaluateAll((els) =>
        els.map((el) => (el as HTMLElement).style.transform),
      ),
  ).toEqual(
    expect.not.arrayContaining([expect.stringContaining("translate3d")]),
  );
  await context.close();
});

test("a card tilts under a mouse and springs back on leave", async ({
  page,
}) => {
  await page.setViewportSize({ width: 1280, height: 800 });
  await page.goto("/");
  await scrollThrough(page);
  const card = page.locator("#marketplace [data-tilt]").nth(1);
  await card.scrollIntoViewIfNeeded();
  await page.waitForTimeout(800);
  const box = (await card.boundingBox())!;
  await page.mouse.move(box.x + box.width * 0.85, box.y + box.height * 0.2, {
    steps: 5,
  });
  await expect(card).toHaveAttribute("data-tilting", "true");
  await expect
    .poll(() => card.evaluate((el) => getComputedStyle(el).transform))
    .toContain("matrix3d");
  await page.mouse.move(2, 2, { steps: 4 });
  await expect(card).not.toHaveAttribute("data-tilting", "true");
  await expect
    .poll(() => card.evaluate((el) => getComputedStyle(el).transform), {
      timeout: 4000,
    })
    .toBe("none");
});
