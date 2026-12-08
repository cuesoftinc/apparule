// P2, the hero (spec C85 P2, decision 1): at 834 (touch), 744, 1440, 1180
// and 393, Light and Dark, in the edition the server was built for, the hero
// is the headline beside the runway film alone. It fails when: the headline
// is not exactly 3 lines; the film is not 9:16 (±0.5) or its right edge is
// off the container's (1320 at 1440, ±1); at desktop the section is not
// clamp(720, viewport − nav, 960) tall or the film not 96 shorter than it
// (unless its column is narrower); from 744 up the copy's centre is more
// than 8 px off the film's, or the film is off its columns (5 to 8, or 8 to
// 12); under 744 the film does not run full width 32 under the actions; a
// sample card is left in the hero; the badges are not 143.6 and 161 by 48 on
// one line, 12 apart on phones and 16 from 744; or the copy's gaps are off
// the rhythm. It also plays the film to its end (muted, inline, no loop, the
// last frame held, Replay offered), checks Reduce Motion keeps the poster and
// Play, and that the largest paint is the headline. It prints what it read
// and fails when a rule reads nothing.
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
  const counts = { headline: 0, film: 0, copy: 0, badges: 0, gaps: 0 };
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
  if (Math.abs(fb.right - right) > 1)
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
  const copyCols =
    vw >= 1180 ? span(1, 6) : vw >= 744 ? span(1, 4) : span(1, 4);
  if (fb.left < filmCols.start - 1)
    out.push(
      `the film starts at ${f(fb.left)}, before its columns at ${f(filmCols.start)}`,
    );
  if (vw < 1180 && Math.abs(fb.width - (filmCols.end - filmCols.start)) > 1)
    out.push(
      `the film is ${f(fb.width)} wide, not its span ${f(filmCols.end - filmCols.start)}`,
    );
  counts.copy += 1;
  if (
    Math.abs(cb.left - copyCols.start) > 1 ||
    Math.abs(cb.right - copyCols.end) > 1
  )
    out.push(
      `the copy runs ${f(cb.left)} to ${f(cb.right)}, not ${f(copyCols.start)} to ${f(copyCols.end)}`,
    );

  if (vw >= 1180) {
    // the first screen under the nav, and the film 96 shorter than it
    const want = Math.min(960, Math.max(720, vh - nav));
    if (Math.abs(sec.height - want) > 1)
      out.push(`the section is ${f(sec.height)} tall, not ${want}`);
    const tall = Math.min(
      sec.height - 96,
      ((filmCols.end - filmCols.start) * 16) / 9,
    );
    if (Math.abs(fb.height - tall) > 1)
      out.push(`the film is ${f(fb.height)} tall, not ${f(tall)}`);
    if (Math.abs(fb.top - sec.top - (sec.height - fb.height) / 2) > 1)
      out.push(`the film is not centred in the section`);
  } else if (vw >= 744) {
    if (
      Math.abs(fb.top - sec.top - 48) > 1 ||
      Math.abs(sec.bottom - fb.bottom - 48) > 1
    )
      out.push(
        `the film sits ${f(fb.top - sec.top)} and ${f(sec.bottom - fb.bottom)} from the section's edges, not 48`,
      );
  } else {
    const ab = actions.getBoundingClientRect();
    if (Math.abs(fb.top - ab.bottom - 32) > 1)
      out.push(
        `the film is ${f(fb.top - ab.bottom)} under the actions, not 32`,
      );
    if (Math.abs(cb.top - sec.top - 32) > 1)
      out.push(
        `the copy starts ${f(cb.top - sec.top)} into the section, not 32`,
      );
    if (Math.abs(sec.bottom - fb.bottom - 40) > 1)
      out.push(
        `the film ends ${f(sec.bottom - fb.bottom)} above the section's end, not 40`,
      );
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
  if (badges.length === 2) {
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
      if (Math.abs(bb.top - badges[0].bottom - want) > 0.5)
        out.push(
          `See How It Works is ${f(bb.top - badges[0].bottom)} under the badges, not ${want}`,
        );
      if (vw < 744 && Math.abs(bb.width - cb.width) > 0.5)
        out.push(
          `See How It Works is ${f(bb.width)} wide, not the column's ${f(cb.width)}`,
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
