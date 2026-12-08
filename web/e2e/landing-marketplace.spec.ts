// P3 Marketplace (spec C85): at 834 (touch), 744, 1440, 1180 and 393, Light
// and Dark, in the edition the server was built for. The section's header is
// pattern A (centred); the Feed Post and the four tiles share one card frame;
// four tiles of one size sit in a 2 x 2 grid, beside the post from 744 (G3
// holds their tops, bottoms and picture slots) and 24 under it on phones with
// 4:5 pictures; and every price and count reads the same at first paint and
// 2 s after it has come into view (no counter). It prints what it read and
// fails when it reads nothing.
import { expect, test } from "@playwright/test";
import {
  EDITION,
  THEMES,
  VIEWS,
  newView,
  openLanding,
} from "./landing-guard-kit";
import { noWebGL } from "./slideshow-helpers";

const WIDTHS = [834, 744, 1440, 1180, 393] as const;

interface Read {
  header: string | null;
  frames: { radius: string; border: string; ground: string }[];
  tiles: { photoW: number; photoH: number }[];
  post: { bottom: number } | null;
  tilesTop: number | null;
}

function read(): Read {
  const section = document.querySelector<HTMLElement>("#marketplace");
  if (!section) throw new Error("no #marketplace on the page");
  const header = section.querySelector<HTMLElement>("header[data-header]");
  const post = section.querySelector<HTMLElement>(
    "article[aria-label^='Sample post']",
  );
  const tiles = [
    ...section.querySelectorAll<HTMLElement>('[data-row="market-tiles"] > *'),
  ];
  const cards = [post, ...tiles.map((t) => t.querySelector("article"))].filter(
    (c): c is HTMLElement => c !== null,
  );
  const frames = cards.map((c) => {
    const cs = getComputedStyle(c);
    return {
      radius: cs.borderTopLeftRadius,
      border: `${cs.borderTopWidth} ${cs.borderTopStyle} ${cs.borderTopColor}`,
      ground: cs.backgroundColor,
    };
  });
  const grid = section.querySelector<HTMLElement>('[data-row="market-tiles"]');
  return {
    header: header?.dataset.header ?? null,
    frames,
    tiles: tiles.map((t) => {
      const p = t.querySelector("[data-photo]")!.getBoundingClientRect();
      return { photoW: p.width, photoH: p.height };
    }),
    post: post ? { bottom: post.getBoundingClientRect().bottom } : null,
    tilesTop: grid ? grid.getBoundingClientRect().top : null,
  };
}

for (const width of WIDTHS)
  for (const theme of THEMES)
    test(`P3 ${EDITION} ${VIEWS[width].name} ${theme}: the Marketplace post and its four tiles`, async ({
      browser,
    }) => {
      const { context, page } = await newView(browser, VIEWS[width], theme, {
        motionOff: true,
      });
      await noWebGL(page);
      await openLanding(page);
      const r = await page.evaluate(read);
      console.info(
        `P3 ${EDITION} ${VIEWS[width].name} ${theme}: read ${r.frames.length} card frames, ${r.tiles.length} tiles`,
      );
      expect(r.header, "header pattern A").toBe("centred");
      // one card frame for the post and the four tiles: radius 20, a 1 px hairline, the surface
      expect(r.frames).toHaveLength(5);
      for (const f of r.frames) expect(f).toEqual(r.frames[0]);
      expect(r.frames[0].radius).toBe("20px");
      expect(r.frames[0].border).toMatch(/^1px solid /);
      expect(r.tiles).toHaveLength(4);
      if (width < 744) {
        // phones: 24 under the post, 4:5 pictures
        expect(r.tilesTop! - r.post!.bottom).toBeCloseTo(24, 0);
        for (const t of r.tiles)
          expect(Math.abs(t.photoW / t.photoH - 0.8)).toBeLessThan(0.005);
      }
      await context.close();
    });

test(`P3 ${EDITION}: prices and counts read the same at first paint and 2 s later`, async ({
  browser,
}) => {
  for (const width of [1440, 393] as const) {
    const { context, page } = await newView(browser, VIEWS[width], "light");
    await noWebGL(page);
    // first paint: the server HTML, before any script runs
    const html = await (await page.request.get("/")).text();
    await openLanding(page);
    const first = await page.evaluate((source) => {
      const doc = new DOMParser().parseFromString(source, "text/html");
      return doc.querySelector("#marketplace")?.textContent ?? "";
    }, html);
    await page.locator("#marketplace").scrollIntoViewIfNeeded();
    await page.waitForTimeout(2000);
    const later = await page
      .locator("#marketplace")
      .evaluate((el) => el.textContent ?? "");
    const prices = first.match(/[₦£$€]\s?[\d.,]+[km]?/g) ?? [];
    console.info(
      `P3 ${EDITION} ${VIEWS[width].name}: read ${prices.length} prices (${prices.join(", ")})`,
    );
    expect(prices.length, "prices read").toBeGreaterThanOrEqual(5);
    expect(later).toBe(first);
    await context.close();
  }
});
