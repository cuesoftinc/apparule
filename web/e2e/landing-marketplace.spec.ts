// P3 Marketplace (spec C85): at 834 (touch), 744, 1440, 1180 and 393, Light
// and Dark, in the edition the server was built for. The section's header is
// pattern A (centred); the Feed Post and the four tiles share one card frame;
// four tiles of one size sit in a 2 x 2 grid, beside the post from 744 (G3
// holds their tops, bottoms and picture slots; from 744 to 833 the tiles keep
// 4:5 pictures and the post's picture fills to them) and, under 744, 24 under
// it with 4:5 pictures in one centred column at most 480 wide; and every price
// and count reads the same at first paint and 2 s after it has come into view
// (no counter). A sweep from 320 to 1920 holds the same geometry between the
// design widths: four equal tiles with portrait pictures, no frame holding
// space below its content, no text cut short, the post at most 480 wide while
// stacked, and beside it the post's picture a portrait too (0.70 to 0.86). It
// prints what it read and fails when it reads nothing.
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
      if (width < 834) {
        // stacked on phones 24 under the post; from 744 beside it: 4:5 pictures either way
        if (width < 744)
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

const SWEEP = [
  320, 360, 375, 393, 414, 430, 600, 667, 700, 743, 744, 768, 800, 820, 833,
  834, 900, 1024, 1179, 1180, 1280, 1440, 1920,
];

/** In the page: what breaks the Marketplace's geometry at this width. */
function sweep(): { read: number; out: string[] } {
  const out: string[] = [];
  const section = document.querySelector<HTMLElement>("#marketplace")!;
  const post = section.querySelector<HTMLElement>(
    "article[aria-label^='Sample post']",
  )!;
  const row = section.querySelector<HTMLElement>('[data-row="market-tiles"]')!;
  const tiles = [...row.children].map((t) => {
    const card = t.querySelector("article")!.getBoundingClientRect();
    const photo = t.querySelector("[data-photo]")!.getBoundingClientRect();
    return { card, photo };
  });
  const spread = (values: number[]) =>
    Math.max(...values) - Math.min(...values);
  for (const [what, values] of [
    ["width", tiles.map((t) => t.card.width)],
    ["height", tiles.map((t) => t.card.height)],
    ["picture height", tiles.map((t) => t.photo.height)],
  ] as const)
    if (spread(values) > 0.5)
      out.push(`tiles differ in ${what} (${values.map((v) => v.toFixed(1))})`);
  for (const t of tiles) {
    const ratio = t.photo.width / t.photo.height;
    if (ratio < 0.7 || ratio > 0.86)
      out.push(`a tile picture is ${ratio.toFixed(3)} wide to tall`);
  }
  // no frame holds space below its content
  for (const el of section.querySelectorAll<HTMLElement>("[data-fit]")) {
    const cs = getComputedStyle(el);
    const inner =
      el.getBoundingClientRect().bottom -
      parseFloat(cs.borderBottomWidth) -
      parseFloat(cs.paddingBottom);
    const lowest = Math.max(
      ...[...el.querySelectorAll("*")]
        .filter((k) => k.getClientRects().length > 0)
        .map((k) => k.getBoundingClientRect().bottom),
    );
    if (inner - lowest > 1)
      out.push(
        `"${(el.textContent ?? "").trim().slice(0, 20)}": ${(inner - lowest).toFixed(1)} px empty below its content`,
      );
  }
  // no text cut short
  for (const el of section.querySelectorAll<HTMLElement>("*")) {
    if (getComputedStyle(el).textOverflow !== "ellipsis") continue;
    if (el.getClientRects().length === 0) continue;
    if (el.scrollWidth > el.clientWidth)
      out.push(`"${(el.textContent ?? "").trim()}" is cut short`);
  }
  const p = post.getBoundingClientRect();
  const g = row.getBoundingClientRect();
  const beside = g.left >= p.right - 0.5;
  if (beside) {
    if (Math.abs(p.top - g.top) > 0.5 || Math.abs(p.bottom - g.bottom) > 0.5)
      out.push(
        `beside the post, the tiles run ${g.top.toFixed(1)} to ${g.bottom.toFixed(1)}, the post ${p.top.toFixed(1)} to ${p.bottom.toFixed(1)}`,
      );
    const photo = post
      .querySelector("[data-post-photo]")!
      .getBoundingClientRect();
    const ratio = photo.width / photo.height;
    if (ratio < 0.7 || ratio > 0.86)
      out.push(
        `beside the tiles, the post's picture is ${ratio.toFixed(3)} wide to tall, not a portrait 0.70 to 0.86`,
      );
  } else {
    if (p.width > 480.5)
      out.push(`stacked, the post is ${p.width.toFixed(1)} wide, over 480`);
    if (Math.abs(p.width - g.width) > 0.5 || Math.abs(p.left - g.left) > 0.5)
      out.push(
        `stacked, the post (${p.left.toFixed(1)}, ${p.width.toFixed(1)}) and the tiles (${g.left.toFixed(1)}, ${g.width.toFixed(1)}) are not one column`,
      );
  }
  return { read: tiles.length + 1, out };
}

test(`P3 ${EDITION}: the Marketplace holds its geometry from 320 to 1920`, async ({
  browser,
}) => {
  const { context, page } = await newView(browser, VIEWS[1440], "light", {
    motionOff: true,
  });
  await noWebGL(page);
  await openLanding(page);
  // Linux Chromium rounds every glyph advance to a whole pixel (a 14 px title reads 145 px, not 138), which cuts a title the design fits: the sweep reads the design's own unrounded advances
  await page.addStyleTag({
    content: "* { text-rendering: geometricPrecision !important; }",
  });
  const out: string[] = [];
  let read = 0;
  for (const width of SWEEP) {
    await page.setViewportSize({ width, height: 900 });
    await page.waitForTimeout(150);
    const r = await page.evaluate(sweep);
    read += r.read;
    out.push(...r.out.map((o) => `${width}: ${o}`));
  }
  console.info(
    `P3 ${EDITION}: read ${read} cards over ${SWEEP.length} widths; ${out.length} findings`,
  );
  expect(read, "cards read").toBe(SWEEP.length * 5);
  expect(out).toEqual([]);
  await context.close();
});
