// P2, the hero (D13 restored, C106): the headline beside the Runway Tile, the
// Feed Post and the Designer Card, in the edition the server was built for. The design view (1440, Light) fails when:
// - the headline is not exactly 3 lines, or the copy is off its columns;
// - the hero is not the whole first screen (C106, D100): it starts at y=0
//   under the floating nav, is the screen's height or its content's when
//   taller, and centres its content in the room under the nav;
// - the art (tile, Feed Post, Designer Card) is not on its columns: 7 to 12
//   ending on the container's right edge (1320 at 1440, ±1);
// - the hero does not hold the Runway Tile, the Feed Post and the Designer
//   Card, or one of them overflows the art or the viewport;
// - the copy's centre is more than 8 px off the art's;
// - the badges are not 143.6 and 161 by 48, on one line 16 apart where 316.6
//   fits; See How It Works is not 52 tall; or the copy's gaps are off the
//   rhythm.
// It also plays the film to its end (muted, inline, no loop, the last frame
// held, Replay offered) and checks Reduce Motion keeps the poster and Play.
// The largest paint (§1.10, the film's poster under C94) is G5's rule, in
// landing-length.spec.ts. It prints what it read and fails when a rule reads
// nothing.
import { expect, test } from "@playwright/test";
import {
  EDITION,
  VIEWS,
  band,
  newView,
  openLanding,
} from "./landing-guard-kit";
import { noWebGL } from "./slideshow-helpers";

const width = 1440;
const theme = "light";

/** In the page: every hero rule at this view, with what each read. */
function measure(args: { cols: number; gutter: number; margin: number }) {
  const out: string[] = [];
  const counts = {
    headline: 0,
    film: 0,
    copy: 0,
    badges: 0,
    gaps: 0,
    screen: 0,
  };
  const vw = document.documentElement.clientWidth;
  const vh = window.innerHeight;
  const q = <T extends Element = HTMLElement>(sel: string) =>
    document.querySelector<T>(sel);
  const section = q("section#top");
  const h1 = q("#hero-heading");
  const film = q("#top [data-testid='hero-art']");
  const tile = q("#top [data-hero-film]");
  const copy = q("#top [data-hero-copy]");
  const actions = q("#top [data-hero-actions]");
  const container = q("#top [data-container]");
  if (!section || !h1 || !film || !tile || !copy || !actions || !container)
    return { counts, out: ["the hero's parts are missing"] };
  const f = (n: number) => n.toFixed(1);
  const sec = section.getBoundingClientRect();
  const fb = film.getBoundingClientRect();
  const cb = copy.getBoundingClientRect();
  const nav = parseFloat(
    getComputedStyle(document.querySelector(".landing")!).getPropertyValue(
      "--landing-nav-h",
    ),
  );

  // the headline: one word per line, exactly 3 lines
  counts.headline += 1;
  const range = document.createRange();
  range.selectNodeContents(h1);
  const tops = new Set(
    [...range.getClientRects()]
      .filter((r) => r.width > 0)
      .map((r) => Math.round(r.top)),
  );
  if (tops.size !== 3) out.push(`the headline runs ${tops.size} lines, not 3`);
  if (h1.getBoundingClientRect().right > cb.right + 1)
    out.push(`the headline runs past its copy column`);

  // the art: on the container's right edge, on its columns, inside the viewport
  counts.film += 1;
  const content = Math.min(1200, vw - 2 * args.margin);
  const left = (vw - content) / 2;
  const right = left + content;
  if (Math.abs(fb.right - right) > 1)
    out.push(`the art ends at ${f(fb.right)}, not the container's ${right}`);
  if (Math.abs(fb.right - 1320) > 1)
    out.push(`at 1440 the art ends at ${f(fb.right)}, not 1320`);
  const col = (content - (args.cols - 1) * args.gutter) / args.cols;
  const span = (from: number, to: number) => ({
    start: left + (from - 1) * (col + args.gutter),
    end: left + to * col + (to - 1) * args.gutter,
  });
  const filmCols = span(7, 12);
  const copyCols = span(1, 6);
  if (Math.abs(fb.left - filmCols.start) > 1)
    out.push(
      `the art starts at ${f(fb.left)}, not its columns at ${f(filmCols.start)}`,
    );
  for (const part of film.querySelectorAll("article, [data-hero-film]")) {
    const pb = part.getBoundingClientRect();
    if (pb.left < fb.left - 1 || pb.right > fb.right + 1 || pb.right > vw + 1)
      out.push(
        `a hero card runs outside the art (${f(pb.left)} to ${f(pb.right)})`,
      );
  }
  counts.copy += 1;
  if (
    Math.abs(cb.left - copyCols.start) > 1 ||
    Math.abs(cb.right - copyCols.end) > 1
  )
    out.push(
      `the copy runs ${f(cb.left)} to ${f(cb.right)}, not ${f(copyCols.start)} to ${f(copyCols.end)}`,
    );

  // C106 (D100): the hero starts at y=0 under the floating nav, is at least
  // one screen tall, grows with taller content and centres its content in
  // the room under the nav (the nav alone)
  const grid = q("#top [data-grid='hero']");
  if (!grid) return { counts, out: ["the hero's grid is missing"] };
  const gb = grid.getBoundingClientRect();
  const [padTop, padBottom] = [nav, 0];
  counts.screen += 1;
  if (Math.abs(sec.top) > 1)
    out.push(`the hero starts at ${f(sec.top)}, not at the page top`);
  const tallest = Math.max(vh, padTop + gb.height + padBottom);
  if (Math.abs(sec.height - tallest) > 1)
    out.push(
      `the section is ${f(sec.height)} tall, not ${f(tallest)} (the screen, or its content when taller)`,
    );
  const room = sec.height - padTop - padBottom;
  const centred = sec.top + padTop + (room - gb.height) / 2;
  if (Math.abs(gb.top - centred) > 1)
    out.push(
      `the content starts at ${f(gb.top)}, not centred under the nav at ${f(centred)}`,
    );
  if (sec.height <= vh + 1) {
    // a hero that fits the screen shows all of it on the first screen
    const cta = actions.querySelector("a[data-variant='secondary']");
    const low = [
      ["the section", sec.bottom],
      ["the art", fb.bottom],
      ["See How It Works", cta?.getBoundingClientRect().bottom ?? 0],
    ] as const;
    for (const [what, bottom] of low)
      if (bottom > vh + 1)
        out.push(`${what} ends at ${f(bottom)}, below the ${vh} screen`);
  }
  // the copy's own lines, eyebrow to actions, not its grid cell
  const top = copy.firstElementChild!.getBoundingClientRect().top;
  const bottom = actions.getBoundingClientRect().bottom;
  const off = (top + bottom) / 2 - (fb.top + fb.height / 2);
  if (Math.abs(off) > 8)
    out.push(`the copy's centre is ${f(off)} off the art's`);

  // D13: the Runway Tile, the Feed Post and the Designer Card together
  const cards = section.querySelectorAll("article").length;
  if (cards !== 2) out.push(`the hero holds ${cards} sample cards, not 2`);

  // the badges: their artwork boxes on one line, 12 or 16 apart
  const badges = [
    ...section.querySelectorAll<HTMLElement>(
      "[aria-label='Download on the App Store'], [aria-label='Get it on Google Play']",
    ),
  ].map((b) => b.getBoundingClientRect());
  counts.badges += badges.length;
  const sizes = [143.6, 161];
  badges.forEach((b, i) => {
    if (Math.abs(b.width - sizes[i]) > 0.5 || Math.abs(b.height - 48) > 0.5)
      out.push(
        `badge ${i + 1} is ${f(b.width)} × ${f(b.height)}, not ${sizes[i]} × 48`,
      );
  });
  if (badges.length === 2 && cb.width >= 316.6) {
    const gap = badges[1].left - badges[0].right;
    const want = 16;
    if (
      Math.abs(badges[0].top - badges[1].top) > 0.5 ||
      Math.abs(gap - want) > 0.5
    )
      out.push(
        `the badges are ${f(gap)} apart on tops ${f(badges[0].top)} and ${f(badges[1].top)}, not ${want} on one line`,
      );
  }
  const button = actions.querySelector<HTMLElement>(
    "a[data-variant='secondary']",
  );
  if (!button) out.push("See How It Works is missing");
  else if (badges.length === 2) {
    const bb = button.getBoundingClientRect();
    if (Math.abs(bb.height - 52) > 0.5)
      out.push(`See How It Works is ${f(bb.height)} tall, not 52`);
    const mid = (r: DOMRect) => r.top + r.height / 2;
    if (Math.abs(bb.left - badges[1].right - 16) > 0.5)
      out.push(
        `See How It Works is ${f(bb.left - badges[1].right)} after the badges, not 16`,
      );
    if (Math.abs(mid(bb) - mid(badges[0])) > 0.5)
      out.push(`the badges are not centred on See How It Works`);
  }

  // the copy's rhythm: eyebrow, h1, lead and actions
  const eyebrow = copy.firstElementChild!.getBoundingClientRect();
  const lead = h1.nextElementSibling!.getBoundingClientRect();
  const hb = h1.getBoundingClientRect();
  const ab = actions.getBoundingClientRect();
  const gaps: [string, number, number][] = [
    ["eyebrow to headline", hb.top - eyebrow.bottom, 16],
    ["headline to lead", lead.top - hb.bottom, 24],
    ["lead to actions", ab.top - lead.bottom, 32],
  ];
  for (const [what, got, want] of gaps) {
    counts.gaps += 1;
    if (Math.abs(got - want) > 0.5)
      out.push(`${what} is ${f(got)}, not ${want}`);
  }
  if (lead.width > 560.5)
    out.push(`the lead is ${f(lead.width)} wide, over 560`);
  return { counts, out };
}

test(`P2 ${EDITION} ${VIEWS[width].name} ${theme}: the headline beside the Runway Tile, Feed Post and Designer Card`, async ({
  browser,
}) => {
  const view = VIEWS[width];
  const { context, page } = await newView(browser, view, theme, {
    motionOff: true,
  });
  await noWebGL(page);
  await openLanding(page);
  const result = await page.evaluate(measure, band());
  console.info(
    `P2 ${EDITION} ${view.name} ${theme}: read ${JSON.stringify(result.counts)}; ${result.out.length} findings`,
  );
  expect(
    Object.entries(result.counts).filter(([, n]) => n === 0),
    "every rule read something",
  ).toEqual([]);
  expect(result.out).toEqual([]);
  await context.close();
});

test(`P2 ${EDITION}: the film plays once, muted and inline, holds its last frame and offers Replay`, async ({
  browser,
}) => {
  const { context, page } = await newView(browser, VIEWS[1440], "light");
  await noWebGL(page);
  await openLanding(page);
  const video = page.locator("#top video[data-testid='runway-video']");
  const play = page.locator("#top [data-testid='runway-play']");
  expect(await video.getAttribute("loop")).toBeNull();
  expect(await video.evaluate((v: HTMLVideoElement) => v.muted)).toBe(true);
  expect(await video.getAttribute("playsinline")).not.toBeNull();
  await expect(play).toHaveAccessibleName("Pause Runway Walk", {
    timeout: 10_000,
  });
  // skip to the last half second, then let it play out
  await video.evaluate((v: HTMLVideoElement) => {
    v.currentTime = Math.max(0, v.duration - 0.5);
  });
  await expect(play).toHaveAccessibleName("Replay Runway Walk", {
    timeout: 10_000,
  });
  const end = await video.evaluate((v: HTMLVideoElement) => ({
    paused: v.paused,
    ended: v.ended,
    at: v.duration - v.currentTime,
  }));
  console.info(`P2 ${EDITION}: the film ended ${JSON.stringify(end)}`);
  expect(end.paused).toBe(true);
  expect(end.ended).toBe(true);
  expect(end.at).toBeLessThan(0.1);
  // it holds the last frame: nothing restarts it a second later
  await page.waitForTimeout(1000);
  expect(
    await video.evaluate((v: HTMLVideoElement) => [v.paused, v.ended]),
  ).toEqual([true, true]);
  // Replay plays it again from the start
  await play.click();
  await expect(play).toHaveAccessibleName("Pause Runway Walk");
  await context.close();
});

test(`P2 ${EDITION}: under Reduce Motion the film shows its poster and Play, and never starts`, async ({
  browser,
}) => {
  const { context, page } = await newView(browser, VIEWS[1440], "light", {
    reducedMotion: "reduce",
  });
  await noWebGL(page);
  const poster = page.waitForResponse((r) =>
    r.url().endsWith("/landing/runway/hero-walk-first.avif"),
  );
  await openLanding(page);
  expect((await poster).status()).toBe(200);
  await page.waitForTimeout(1500);
  const video = page.locator("#top video[data-testid='runway-video']");
  expect(await video.getAttribute("poster")).toBe(
    "/landing/runway/hero-walk-first.avif",
  );
  expect(
    await video.evaluate((v: HTMLVideoElement) => [v.paused, v.currentTime]),
  ).toEqual([true, 0]);
  await expect(
    page.locator("#top [data-testid='runway-play']"),
  ).toHaveAccessibleName("Play Runway Walk");
  await context.close();
});
