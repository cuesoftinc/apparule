// With Reduce Motion the gallery's cards scroll under the sticky header: the
// header stays on top of them, in Chromium and WebKit. A card's scrim (z-10) and
// caption (z-30) once painted over the header and ghosted its logo and links.
import { expect, test, type Page } from "@playwright/test";

const VIEWS = [
  { name: "phone 390", width: 390, height: 844, touch: true },
  { name: "desktop 1440", width: 1440, height: 900, touch: false },
];

async function openGallery(
  page: Page,
  scheme: "light" | "dark",
  extraCss = "",
) {
  await page.addInitScript((theme) => {
    try {
      localStorage.setItem("apparule.theme", theme);
    } catch {
      // storage blocked: the colour scheme still applies
    }
  }, scheme);
  await page.goto("/");
  await page.addStyleTag({
    content: `nextjs-portal{display:none !important}${extraCss}`,
  });
  await page.getByTestId("fashion-gallery").waitFor();
}

/** What is topmost at points along the header's bar with a card under it: how many belong to the header. */
async function headerTopmost(page: Page, cardTopAt: number) {
  await page.evaluate((top) => {
    const gallery = document.querySelector('[data-testid="fashion-gallery"]')!;
    const card = gallery.querySelector('[data-testid="fashion-slide"]')!;
    window.scrollTo(0, card.getBoundingClientRect().top + window.scrollY - top);
  }, cardTopAt);
  await page.waitForTimeout(400);
  return page.evaluate(() => {
    const nav = document.querySelector('nav[aria-label="Home"]')!;
    const bar = nav.getBoundingClientRect();
    const card = document
      .querySelector(
        '[data-testid="fashion-gallery"] [data-testid="fashion-slide"]',
      )!
      .getBoundingClientRect();
    let points = 0;
    let header = 0;
    const strays: string[] = [];
    for (let y = bar.top + 4; y < bar.bottom - 3; y += 6) {
      for (
        let x = Math.max(card.left, 0) + 4;
        x < Math.min(card.right, innerWidth) - 4;
        x += 12
      ) {
        if (y < card.top || y > card.bottom) continue;
        points += 1;
        const hit = document.elementFromPoint(x, y);
        if (hit && nav.contains(hit)) header += 1;
        else if (strays.length < 3) {
          strays.push(
            `${hit?.tagName}.${String(hit?.className).slice(0, 30)} at ${Math.round(x)},${Math.round(y)}`,
          );
        }
      }
    }
    return { points, header, strays };
  });
}

for (const view of VIEWS) {
  for (const scheme of ["light", "dark"] as const) {
    test(`the sticky header stays above the gallery cards scrolling under it, ${view.name}, ${scheme}`, async ({
      browser,
      baseURL,
    }) => {
      const context = await browser.newContext({
        baseURL,
        viewport: { width: view.width, height: view.height },
        deviceScaleFactor: 1,
        hasTouch: view.touch,
        isMobile: view.touch,
        reducedMotion: "reduce",
        colorScheme: scheme,
      });
      const page = await context.newPage();
      await openGallery(page, scheme);
      for (const cardTop of [10, 24, 40]) {
        const result = await headerTopmost(page, cardTop);
        expect(
          result.points,
          `points under the header at card top ${cardTop}`,
        ).toBeGreaterThan(20);
        expect(
          result.strays,
          `card layers above the header at card top ${cardTop}`,
        ).toEqual([]);
        expect(result.header).toBe(result.points);
      }
      await context.close();
    });
  }
}

test("the check sees a card layer above the header when the card does not isolate its layers", async ({
  browser,
  baseURL,
}) => {
  const context = await browser.newContext({
    baseURL,
    viewport: { width: 1440, height: 900 },
    reducedMotion: "reduce",
  });
  const page = await context.newPage();
  await openGallery(
    page,
    "light",
    '[data-testid="fashion-gallery"] [data-testid="fashion-slide"]{isolation:auto !important}',
  );
  const result = await headerTopmost(page, 24);
  expect(result.header).toBeLessThan(result.points);
  expect(result.strays.length).toBeGreaterThan(0);
  await context.close();
});
