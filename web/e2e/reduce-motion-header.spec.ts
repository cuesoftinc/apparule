// The sticky header stays above the Fashion Weeks cards scrolling under it, in
// Reduce Motion (the cards scroll with the page) and with motion (the pinned card
// leaves under the header at the end of its show), in Chromium and WebKit, in
// Light and Dark. Nothing inside a card, picture, caption or a layer of its
// own, paints above the header and ghosts its logo and links.
import { expect, test, type Page } from "@playwright/test";

const VIEWS = [
  { name: "phone 390", width: 390, height: 844, touch: true },
  { name: "desktop 1440", width: 1440, height: 900, touch: false },
];
const MOTIONS = ["reduce", "no-preference"] as const;
const CARD = "#fashion-weeks [data-event] [data-grid]";

async function openCards(page: Page, scheme: "light" | "dark", extraCss = "") {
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
  await page.locator(CARD).first().waitFor();
}

/** What is topmost at points along the header's bar with a card under it: how many belong to the header. */
async function headerTopmost(page: Page, cardTopAt: number) {
  await page.evaluate(
    ({ top, card }) => {
      const el = document.querySelector(card)!;
      const show = el.closest<HTMLElement>("[data-event]")!;
      const stage = show.querySelector<HTMLElement>("[data-stage]")!;
      // the pinned card leaves under the header once the show's scrub is over:
      // scroll to where the card's top is `top` px from the viewport's top
      const pinned = getComputedStyle(stage).position === "sticky";
      const end =
        show.getBoundingClientRect().top +
        window.scrollY +
        show.offsetHeight -
        stage.offsetHeight;
      const natural = el.getBoundingClientRect().top + window.scrollY;
      window.scrollTo(0, (pinned ? end : natural) - top);
    },
    { top: cardTopAt, card: CARD },
  );
  await page.waitForTimeout(500);
  return page.evaluate((card) => {
    const nav = document.querySelector("nav")!;
    const bar = nav.getBoundingClientRect();
    const rect = document.querySelector(card)!.getBoundingClientRect();
    let points = 0;
    let header = 0;
    const strays: string[] = [];
    for (let y = bar.top + 4; y < bar.bottom - 3; y += 6) {
      for (
        let x = Math.max(rect.left, 0) + 4;
        x < Math.min(rect.right, innerWidth) - 4;
        x += 12
      ) {
        if (y < rect.top || y > rect.bottom) continue;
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
  }, CARD);
}

for (const view of VIEWS) {
  for (const scheme of ["light", "dark"] as const) {
    for (const motion of MOTIONS) {
      test(`the sticky header stays above the show cards scrolling under it, ${view.name}, ${scheme}, ${motion === "reduce" ? "Reduce Motion" : "motion on"}`, async ({
        browser,
        baseURL,
      }) => {
        const context = await browser.newContext({
          baseURL,
          viewport: { width: view.width, height: view.height },
          deviceScaleFactor: 1,
          hasTouch: view.touch,
          isMobile: view.touch,
          reducedMotion: motion,
          colorScheme: scheme,
        });
        const page = await context.newPage();
        await openCards(page, scheme);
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
}

test("the check sees a card layer above the header when a card paints above it", async ({
  browser,
  baseURL,
}) => {
  const context = await browser.newContext({
    baseURL,
    viewport: { width: 1440, height: 900 },
    reducedMotion: "reduce",
  });
  const page = await context.newPage();
  await openCards(
    page,
    "light",
    `${CARD}{position:relative !important;z-index:50 !important}`,
  );
  const result = await headerTopmost(page, 24);
  expect(result.header).toBeLessThan(result.points);
  expect(result.strays.length).toBeGreaterThan(0);
  await context.close();
});
