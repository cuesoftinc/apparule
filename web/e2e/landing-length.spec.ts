// G5, lengths, one at a time (spec C85 §1.9, §1.10): at 1440, 834 and 393 in
// the edition the server was built for, every pinned or sticky track is its
// spec height (±1 px): the Fashion Weeks track is 30svh per show plus 60svh,
// and each scroll scene is its stage (the card's own height) plus 140svh of
// scrub under 744 and 200svh from 744; and while the page is walked no more
// than one video plays and no more than one WebGL context is live at any stop.
// The largest paint is the hero film's poster (C94: the film alone, large,
// beside the headline): preloaded at high priority, at most 120 KB, and
// painted within the 2.0 s budget, here and under Lighthouse's mobile
// throttling at 393. It prints what it read.
import { expect, test, type Page } from "@playwright/test";
import {
  EDITION,
  VIEWS,
  newView,
  openLanding,
  stops,
} from "./landing-guard-kit";

/** Fashion Weeks: the pinned stage plus this many svh of scroll per show, and 60svh more (RunwayEvents). */
const SHOW_SVH = 30;
const SHOWS_EXTRA_SVH = 60;
/** A scene's scrub under its stage: 140svh under 744, 200svh from 744 (ScrollScenes). */
const sceneScrubSvh = (width: number) => (width < 744 ? 140 : 200);

/** The hero film's poster, the runway clip's own first frame (Hero.tsx). */
const HERO_POSTER = "/landing/runway/hero-walk-first.avif";
/** §1.10: the largest paint within 2.0 s; the poster file at most 120 KB. */
const PAINT_BUDGET_MS = 2000;
const POSTER_BUDGET_BYTES = 120 * 1024;

type Paint = {
  shift: number;
  largest: string;
  url: string;
  at: number;
  inHero: boolean;
  preloaded: boolean;
  bytes: number;
};

/** The layout shift at load and the largest paint: its element, picture, time, and the poster's preload and size. */
function readPaint(page: Page): Promise<Paint> {
  return page.evaluate(
    (poster) =>
      new Promise<Paint>((resolve) => {
        let shift = 0;
        const paint = { largest: "", url: "", at: 0, inHero: false };
        new PerformanceObserver((list) => {
          for (const e of list.getEntries() as (PerformanceEntry & {
            value: number;
            hadRecentInput: boolean;
          })[])
            if (!e.hadRecentInput) shift += e.value;
        }).observe({ type: "layout-shift", buffered: true });
        new PerformanceObserver((list) => {
          const last = list.getEntries().at(-1) as
            | (PerformanceEntry & {
                element?: Element | null;
                url?: string;
                renderTime?: number;
                loadTime?: number;
              })
            | undefined;
          if (!last) return;
          const el = last.element;
          paint.largest = el
            ? `${el.tagName.toLowerCase()}${el.id ? `#${el.id}` : ""}`
            : "";
          paint.url = last.url ? new URL(last.url).pathname : "";
          paint.at = last.renderTime || last.loadTime || last.startTime;
          paint.inHero = !!el?.closest("#top");
        }).observe({ type: "largest-contentful-paint", buffered: true });
        setTimeout(() => {
          const link = document.querySelector<HTMLLinkElement>(
            `link[rel="preload"][as="image"][href="${poster}"]`,
          );
          const file = performance
            .getEntriesByType("resource")
            .find((r) => new URL(r.name).pathname === poster) as
            PerformanceResourceTiming | undefined;
          resolve({
            shift,
            ...paint,
            preloaded: link?.getAttribute("fetchpriority") === "high",
            bytes: file?.encodedBodySize ?? -1,
          });
        }, 500);
      }),
    HERO_POSTER,
  );
}

/** The findings for a largest paint that is not the hero film's preloaded poster within budget. */
function paintFindings(paint: Paint): string[] {
  const out: string[] = [];
  if (paint.largest !== "video" || !paint.inHero || paint.url !== HERO_POSTER)
    out.push(
      `the largest paint is ${paint.largest || "nothing"} ${paint.url}, not the hero film's poster ${HERO_POSTER}`,
    );
  if (!(paint.at > 0 && paint.at <= PAINT_BUDGET_MS))
    out.push(
      `the largest paint lands at ${paint.at.toFixed(0)} ms, not within ${PAINT_BUDGET_MS} ms`,
    );
  if (!paint.preloaded)
    out.push(`the hero poster is not preloaded at high priority`);
  if (!(paint.bytes > 0 && paint.bytes <= POSTER_BUDGET_BYTES))
    out.push(
      `the hero poster is ${paint.bytes} bytes, not within ${POSTER_BUDGET_BYTES}`,
    );
  return out;
}

for (const width of [1440, 834, 393] as const)
  test(`G5 ${EDITION} ${VIEWS[width].name}: tracks at their spec length, one video and one WebGL context at a time`, async ({
    browser,
  }) => {
    test.setTimeout(10 * 60_000);
    const view = VIEWS[width];
    const { context, page } = await newView(browser, view, "light");
    // count every WebGL context the page makes, and the ones lost since
    await page.addInitScript(() => {
      const made: (WebGLRenderingContext | WebGL2RenderingContext)[] = [];
      (window as unknown as { __gl: typeof made }).__gl = made;
      const getContext = HTMLCanvasElement.prototype.getContext;
      HTMLCanvasElement.prototype.getContext = function (
        this: HTMLCanvasElement,
        kind: string,
        ...rest: unknown[]
      ) {
        const ctx = (getContext as (...a: unknown[]) => unknown).call(
          this,
          kind,
          ...rest,
        );
        if (
          /webgl/i.test(kind) &&
          ctx &&
          !made.includes(ctx as WebGLRenderingContext)
        )
          made.push(ctx as WebGLRenderingContext);
        return ctx;
      } as typeof getContext;
    });
    await openLanding(page);
    const out: string[] = [];

    // tracks
    const svh = view.height / 100;
    const found = await page.evaluate(() => ({
      show: (() => {
        const el = document.querySelector<HTMLElement>(
          '[data-track="fashion-weeks"]',
        );
        return el ? el.getBoundingClientRect().height : null;
      })(),
      events: document.querySelectorAll("[data-event]").length,
      scenes: [...document.querySelectorAll<HTMLElement>("[data-scene]")].map(
        (el) => ({
          id: el.dataset.scene ?? "",
          height: el.getBoundingClientRect().height,
          stage: el.firstElementChild!.getBoundingClientRect().height,
        }),
      ),
    }));
    if (found.show === null) out.push("track fashion-weeks is missing");
    else {
      const want = (found.events * SHOW_SVH + SHOWS_EXTRA_SVH) * svh;
      if (Math.abs(found.show - want) > 1)
        out.push(
          `track fashion-weeks is ${found.show.toFixed(1)} px, not ${want.toFixed(1)} (${found.events} shows)`,
        );
    }
    if (found.scenes.length !== 2)
      out.push(`${found.scenes.length} scene tracks, not 2`);
    for (const scene of found.scenes) {
      const want = scene.stage + sceneScrubSvh(width) * svh;
      if (Math.abs(scene.height - want) > 1)
        out.push(
          `track scene-${scene.id} is ${scene.height.toFixed(1)} px, not ${want.toFixed(1)} (its ${scene.stage.toFixed(1)} px stage and ${sceneScrubSvh(width)} svh of scrub)`,
        );
    }
    const tracksRead = found.scenes.length + (found.show === null ? 0 : 1);

    // layout shift and the largest paint (§1.10, C94)
    const paint = await readPaint(page);
    out.push(...paintFindings(paint));

    // one video and one WebGL context at a time
    let walked = 0;
    let videosSeen = 0;
    let maxPlaying = 0;
    let maxGl = 0;
    for (const y of await stops(page)) {
      await page.evaluate((to) => window.scrollTo(0, to), y);
      await page.waitForTimeout(450);
      const now = await page.evaluate(() => {
        const videos = [...document.querySelectorAll("video")];
        const playing = videos.filter((v) => !v.paused && !v.ended).length;
        const gl = (
          window as unknown as { __gl: WebGLRenderingContext[] }
        ).__gl.filter((c) => !c.isContextLost()).length;
        return { videos: videos.length, playing, gl };
      });
      walked += 1;
      videosSeen = Math.max(videosSeen, now.videos);
      maxPlaying = Math.max(maxPlaying, now.playing);
      maxGl = Math.max(maxGl, now.gl);
      if (now.playing > 1)
        out.push(`y ${y}: ${now.playing} videos play at once`);
      if (now.gl > 1) out.push(`y ${y}: ${now.gl} WebGL contexts are live`);
    }

    const shifted = await page.evaluate(
      () =>
        new Promise<number>((resolve) => {
          let total = 0;
          new PerformanceObserver((list) => {
            for (const e of list.getEntries() as (PerformanceEntry & {
              value: number;
              hadRecentInput: boolean;
            })[])
              if (!e.hadRecentInput) total += e.value;
          }).observe({ type: "layout-shift", buffered: true });
          setTimeout(() => resolve(total), 300);
        }),
    );
    if (shifted > 0.001)
      out.push(`the layout shifted by ${shifted.toFixed(4)} over the walk`);

    console.info(
      `G5 ${EDITION} ${view.name}: layout shift ${shifted.toFixed(4)} (at load ${paint.shift.toFixed(4)}), largest paint ${paint.largest} ${paint.url} at ${paint.at.toFixed(0)} ms (poster ${paint.bytes} bytes, preloaded ${paint.preloaded}); read ${tracksRead} tracks, ${walked} stops, ${videosSeen} videos (at most ${maxPlaying} playing), at most ${maxGl} WebGL contexts`,
    );
    expect(tracksRead, "tracks read").toBe(3);
    expect(walked, "stops walked").toBeGreaterThan(5);
    expect(videosSeen, "videos read").toBeGreaterThan(0);
    expect(out).toEqual([]);
    await context.close();
  });

test(`G5 ${EDITION}: under Lighthouse's mobile throttling the hero poster is the largest paint within 2.0 s`, async ({
  browser,
  browserName,
}) => {
  test.skip(browserName !== "chromium", "throttling and LCP are Chromium's");
  const { context, page } = await newView(browser, VIEWS[393], "light");
  const cdp = await context.newCDPSession(page);
  // Lighthouse's mobile preset: 150 ms round trip, 1.6 Mbps down, 750 Kbps up, 4x CPU
  await cdp.send("Network.enable");
  await cdp.send("Network.setCacheDisabled", { cacheDisabled: true });
  await cdp.send("Network.emulateNetworkConditions", {
    offline: false,
    latency: 150,
    downloadThroughput: (1.6 * 1024 * 1024) / 8,
    uploadThroughput: (750 * 1024) / 8,
  });
  await cdp.send("Emulation.setCPUThrottlingRate", { rate: 4 });
  await page.goto("/", { waitUntil: "load", timeout: 60_000 });
  const paint = await readPaint(page);
  console.info(
    `G5 ${EDITION} throttled 393: largest paint ${paint.largest} ${paint.url} at ${paint.at.toFixed(0)} ms, poster ${paint.bytes} bytes, preloaded ${paint.preloaded}`,
  );
  expect(paintFindings(paint)).toEqual([]);
  await context.close();
});
