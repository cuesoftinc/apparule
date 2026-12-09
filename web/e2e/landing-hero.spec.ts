// P2, the hero (spec C85 P2, decision 1): the headline beside the runway film
// alone, in the edition the server was built for. The design views (834
// touch, 744, 1440, 1180 and 393, Light and Dark) and a sweep of every width
// from 320 to 1920 at short, landscape and tall window heights fail when:
// - the headline is not exactly 3 lines, or the copy is off its columns;
// - the hero is not the whole first screen (C106, D100): it starts at y=0
//   under the floating nav, is the screen's height or its content's when
//   taller, and centres its content in the room under the nav;
// - the film is not 9:16 (±0.5), or not its band's size: from 1180 96 shorter
//   than the room under the nav, clamp(720, viewport − nav, 960); from 744 its 4-column
//   span, at most the screen under the nav less 96 (never under 480 tall),
//   on the container's right edge (1320 at 1440, ±1); under 744 the width of
//   the phone column the copy and actions share (the content, at most 480 and
//   at most a film as tall as the screen under the nav, never under 240),
//   centred, 32 under the actions, ending on See How It Works's right edge;
// - a hero that fits the screen does not show all of it on the first
//   screen: the film and See How It Works;
// - from 744 the copy's centre is more than 8 px off the film's;
// - a sample card is left in the hero;
// - the badges are not 143.6 and 161 by 48, on one line 12 (phones) or 16
//   apart where 316.6 fits; See How It Works is not 52 tall (48 on phones,
//   the phone column's width); or the copy's gaps are off the rhythm.
// It also plays the film to its end (muted, inline, no loop, the last frame
// held, Replay offered) and checks Reduce Motion keeps the poster and Play.
// The largest paint (§1.10, the film's poster under C94) is G5's rule, in
// landing-length.spec.ts. It prints what it read and fails when a rule reads
// nothing.
import { expect, test } from "@playwright/test";
import {
  EDITION,
  THEMES,
  VIEWS,
  band,
  newView,
  openLanding,
} from "./landing-guard-kit";
import { noWebGL } from "./slideshow-helpers";

const WIDTHS = [834, 744, 1440, 1180, 393] as const;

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
  const film = q("#top [data-hero-film]");
  const copy = q("#top [data-hero-copy]");
  const actions = q("#top [data-hero-actions]");
  const container = q("#top [data-container]");
  if (!section || !h1 || !film || !copy || !actions || !container)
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

  // the film: 9:16, on the container's right edge, on its columns
  counts.film += 1;
  if (Math.abs(fb.height - (fb.width * 16) / 9) > 0.5)
    out.push(`the film is ${f(fb.width)} × ${f(fb.height)}, not 9:16`);
  const content = Math.min(1200, vw - 2 * args.margin);
  const left = (vw - content) / 2;
  const right = left + content;
  if (vw >= 744 && Math.abs(fb.right - right) > 1)
    out.push(`the film ends at ${f(fb.right)}, not the container's ${right}`);
  if (vw === 1440 && Math.abs(fb.right - 1320) > 1)
    out.push(`at 1440 the film ends at ${f(fb.right)}, not 1320`);
  const col = (content - (args.cols - 1) * args.gutter) / args.cols;
  const span = (from: number, to: number) => ({
    start: left + (from - 1) * (col + args.gutter),
    end: left + to * col + (to - 1) * args.gutter,
  });
  const filmCols =
    vw >= 1180 ? span(8, 12) : vw >= 744 ? span(5, 8) : span(1, 4);
  // phones: one centred column for the copy, the actions and the film
  const column = Math.min(content, 480, Math.max(240, ((vh - nav) * 9) / 16));
  const columnStart = left + (content - column) / 2;
  const phoneCol = { start: columnStart, end: columnStart + column };
  const copyCols = vw >= 1180 ? span(1, 6) : vw >= 744 ? span(1, 4) : phoneCol;
  if (fb.left < filmCols.start - 1)
    out.push(
      `the film starts at ${f(fb.left)}, before its columns at ${f(filmCols.start)}`,
    );
  const spanW = filmCols.end - filmCols.start;
  if (vw >= 744 && vw < 1180) {
    // its span, at most the screen under the nav less the section's 48 + 48
    const tall = Math.min((spanW * 16) / 9, Math.max(480, vh - nav - 96));
    if (Math.abs(fb.height - tall) > 1)
      out.push(`the film is ${f(fb.height)} tall, not ${f(tall)}`);
  } else if (vw < 744) {
    // the film fills the phone column, so its right edge is the copy's and the button's
    if (Math.abs(fb.width - column) > 1)
      out.push(`the film is ${f(fb.width)} wide, not the ${f(column)} column`);
    if (Math.abs(fb.left - columnStart) > 1)
      out.push(
        `the film starts at ${f(fb.left)}, not the column's ${f(columnStart)}`,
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
  // the room under the nav (from 1180 the nav alone, from 744 the nav + 48
  // and 48, phones the nav + 32 and 40)
  const grid = q("#top [data-grid='hero']");
  if (!grid) return { counts, out: ["the hero's grid is missing"] };
  const gb = grid.getBoundingClientRect();
  const [padTop, padBottom] =
    vw >= 1180 ? [nav, 0] : vw >= 744 ? [nav + 48, 48] : [nav + 32, 40];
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
  if (vw >= 1180) {
    // the film 96 shorter than the room under the nav, clamp(720, screen − nav, 960)
    const want = Math.min(960, Math.max(720, vh - nav));
    const tall = Math.min(
      want - 96,
      ((filmCols.end - filmCols.start) * 16) / 9,
    );
    if (Math.abs(fb.height - tall) > 1)
      out.push(`the film is ${f(fb.height)} tall, not ${f(tall)}`);
  } else if (vw < 744) {
    const ab = actions.getBoundingClientRect();
    if (Math.abs(fb.top - ab.bottom - 32) > 1)
      out.push(
        `the film is ${f(fb.top - ab.bottom)} under the actions, not 32`,
      );
  }
  if (vw >= 744 && sec.height <= vh + 1) {
    // a hero that fits the screen shows all of it on the first screen
    const cta = actions.querySelector("a[data-variant='secondary']");
    const low = [
      ["the section", sec.bottom],
      ["the film", fb.bottom],
      ["See How It Works", cta?.getBoundingClientRect().bottom ?? 0],
    ] as const;
    for (const [what, bottom] of low)
      if (bottom > vh + 1)
        out.push(`${what} ends at ${f(bottom)}, below the ${vh} screen`);
  } else if (vw < 744 && column > 240 && fb.height > vh - nav + 1) {
    out.push(`the film is ${f(fb.height)} tall, over the screen under the nav`);
  }
  if (vw >= 744) {
    // the copy's own lines, eyebrow to actions, not its grid cell
    const top = copy.firstElementChild!.getBoundingClientRect().top;
    const bottom = actions.getBoundingClientRect().bottom;
    const off = (top + bottom) / 2 - (fb.top + fb.height / 2);
    if (Math.abs(off) > 8)
      out.push(`the copy's centre is ${f(off)} off the film's`);
  }

  // decision 1: the film alone, no sample card
  const cards = section.querySelectorAll("article, [data-photo]").length;
  if (cards > 0) out.push(`the hero still holds ${cards} sample card parts`);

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
    const want = vw >= 744 ? 16 : 12;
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
    const tall = vw >= 744 ? 52 : 48;
    if (Math.abs(bb.height - tall) > 0.5)
      out.push(`See How It Works is ${f(bb.height)} tall, not ${tall}`);
    if (vw >= 1180) {
      const mid = (r: DOMRect) => r.top + r.height / 2;
      if (Math.abs(bb.left - badges[1].right - 16) > 0.5)
        out.push(
          `See How It Works is ${f(bb.left - badges[1].right)} after the badges, not 16`,
        );
      if (Math.abs(mid(bb) - mid(badges[0])) > 0.5)
        out.push(`the badges are not centred on See How It Works`);
    } else {
      const want = vw >= 744 ? 16 : 12;
      const under = Math.max(badges[0].bottom, badges[1].bottom);
      if (Math.abs(bb.top - under - want) > 0.5)
        out.push(
          `See How It Works is ${f(bb.top - under)} under the badges, not ${want}`,
        );
      if (vw < 744 && Math.abs(bb.width - column) > 0.5)
        out.push(
          `See How It Works is ${f(bb.width)} wide, not the ${f(column)} column`,
        );
      if (vw < 744 && Math.abs(bb.right - fb.right) > 0.5)
        out.push(
          `See How It Works ends at ${f(bb.right)}, the film at ${f(fb.right)}`,
        );
    }
  }

  // the copy's rhythm: eyebrow, h1, lead and actions
  const eyebrow = copy.firstElementChild!.getBoundingClientRect();
  const lead = h1.nextElementSibling!.getBoundingClientRect();
  const hb = h1.getBoundingClientRect();
  const ab = actions.getBoundingClientRect();
  const gaps: [string, number, number][] = [
    ["eyebrow to headline", hb.top - eyebrow.bottom, vw >= 744 ? 16 : 12],
    [
      "headline to lead",
      lead.top - hb.bottom,
      vw >= 1180 ? 24 : vw >= 744 ? 20 : 16,
    ],
    ["lead to actions", ab.top - lead.bottom, vw >= 744 ? 32 : 24],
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

for (const width of WIDTHS)
  for (const theme of THEMES)
    test(`P2 ${EDITION} ${VIEWS[width].name} ${theme}: the headline beside the runway film alone`, async ({
      browser,
    }) => {
      const view = VIEWS[width];
      const { context, page } = await newView(browser, view, theme, {
        motionOff: true,
      });
      await noWebGL(page);
      await openLanding(page);
      const result = await page.evaluate(measure, band(width));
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

/** Every width from 320 to 1920, and the band edges, at these window heights. */
const SWEEP_WIDTHS = [
  ...new Set([
    ...Array.from({ length: 81 }, (_, i) => 320 + i * 20),
    393,
    743,
    744,
    834,
    1133,
    1179,
    1180,
  ]),
].sort((a, b) => a - b);
const SWEEP_HEIGHTS = [568, 700, 744, 768, 800, 900, 1112, 1366] as const;

for (const theme of THEMES)
  test(`P2 ${EDITION} ${theme}: every width and window height keeps the hero designed for its band`, async ({
    browser,
  }) => {
    test.setTimeout(240_000);
    const { context, page } = await newView(browser, VIEWS[1440], theme, {
      motionOff: true,
    });
    await noWebGL(page);
    await openLanding(page);
    const findings: string[] = [];
    const counts: Record<string, number> = {};
    let views = 0;
    for (const height of SWEEP_HEIGHTS)
      for (const width of SWEEP_WIDTHS) {
        await page.setViewportSize({ width, height });
        await page.evaluate(() => window.scrollTo(0, 0));
        const result = await page.evaluate(measure, band(width));
        views += 1;
        for (const [rule, n] of Object.entries(result.counts))
          counts[rule] = (counts[rule] ?? 0) + n;
        for (const line of result.out)
          findings.push(`${width}x${height}: ${line}`);
      }
    console.info(
      `P2 ${EDITION} sweep ${theme}: ${views} views, read ${JSON.stringify(counts)}; ${findings.length} findings`,
    );
    expect(views).toBe(SWEEP_WIDTHS.length * SWEEP_HEIGHTS.length);
    expect(
      Object.entries(counts).filter(([, n]) => n === 0),
      "every rule read something",
    ).toEqual([]);
    expect(findings).toEqual([]);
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
  const { context, page } = await newView(browser, VIEWS[393], "dark", {
    reducedMotion: "reduce",
  });
  await noWebGL(page);
  const poster = page.waitForResponse((r) =>
    r.url().endsWith("/landing/runway/runway-first.avif"),
  );
  await openLanding(page);
  expect((await poster).status()).toBe(200);
  await page.waitForTimeout(1500);
  const video = page.locator("#top video[data-testid='runway-video']");
  expect(await video.getAttribute("poster")).toBe(
    "/landing/runway/runway-first.avif",
  );
  expect(
    await video.evaluate((v: HTMLVideoElement) => [v.paused, v.currentTime]),
  ).toEqual([true, 0]);
  await expect(
    page.locator("#top [data-testid='runway-play']"),
  ).toHaveAccessibleName("Play Runway Walk");
  await context.close();
});
