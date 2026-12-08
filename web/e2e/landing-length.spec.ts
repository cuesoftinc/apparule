// G5, lengths, one at a time (spec C85 §1.9, §1.10, §1.11): at 1440, 834 and
// 393 in the edition the server was built for, every pinned or sticky track
// (`[data-track="<id>"]`) is its spec height (±1 px), the page is no more than
// 5% over its locked length budget, and while the page is walked no more than
// one video plays and no more than one WebGL context is live at any stop. It
// prints what it read, and the measured length while the budget is unlocked.
import { expect, test } from "@playwright/test";
import {
  EDITION,
  LENGTH_BUDGET,
  TRACKS,
  VIEWS,
  newView,
  openLanding,
  pending,
  pendingLine,
  stops,
} from "./landing-guard-kit";

for (const width of [1440, 834, 393] as const)
  test(`G5 ${EDITION} ${VIEWS[width].name}: tracks at their spec length, the page within budget, one video and one WebGL context at a time`, async ({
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
    console.info(pendingLine("g5"));
    const out: string[] = [];

    // tracks
    const svh = view.height / 100;
    const found = await page.evaluate(() => ({
      tracks: [...document.querySelectorAll<HTMLElement>("[data-track]")].map(
        (el) => ({
          id: el.dataset.track ?? "",
          height: el.getBoundingClientRect().height,
        }),
      ),
      events: document.querySelectorAll("[data-fw-event]").length,
    }));
    for (const track of found.tracks) {
      const spec = TRACKS[track.id];
      if (!spec) {
        out.push(`track "${track.id}" has no spec length`);
        continue;
      }
      const value = spec(width, found.events);
      if (value === null) continue;
      if (Math.abs(track.height - value * svh) > 1)
        out.push(
          `track ${track.id} is ${track.height.toFixed(1)} px, not ${(value * svh).toFixed(1)} (${value} svh)`,
        );
    }
    for (const id of Object.keys(TRACKS)) {
      const due = TRACKS[id](width, found.events) !== null;
      if (
        due &&
        !found.tracks.some((t) => t.id === id) &&
        !pending(`g5.track.${id}`)
      )
        out.push(`track ${id} is missing`);
    }

    // the page within its budget
    const length = await page.evaluate(
      () => document.documentElement.scrollHeight,
    );
    const estimate =
      (LENGTH_BUDGET.commercial[width] ?? 0) +
      (EDITION === "open-source"
        ? (LENGTH_BUDGET.openSourceChapter[width] ?? 0)
        : 0);
    if (LENGTH_BUDGET.locked && !pending("g5.length.locked") && estimate > 0) {
      if (length > estimate * (1 + LENGTH_BUDGET.tolerance))
        out.push(
          `the page is ${length} px, over ${estimate} px + ${LENGTH_BUDGET.tolerance * 100}%`,
        );
    }

    // layout shift and the largest paint (§1.10)
    const paint = await page.evaluate(
      () =>
        new Promise<{ shift: number; largest: string }>((resolve) => {
          let shift = 0;
          let largest = "";
          new PerformanceObserver((list) => {
            for (const e of list.getEntries() as (PerformanceEntry & {
              value: number;
              hadRecentInput: boolean;
            })[])
              if (!e.hadRecentInput) shift += e.value;
          }).observe({ type: "layout-shift", buffered: true });
          new PerformanceObserver((list) => {
            const last = list.getEntries().at(-1) as
              (PerformanceEntry & { element?: Element | null }) | undefined;
            const el = last?.element;
            if (el)
              largest =
                el.matches("#top [data-hero-film] video")
                  ? "the hero film"
                  : `${el.tagName.toLowerCase()}${el.id ? `#${el.id}` : ""}`;
          }).observe({ type: "largest-contentful-paint", buffered: true });
          setTimeout(() => resolve({ shift, largest }), 500);
        }),
    );
    // the hero's headline, or its film's poster (the clip's first frame,
    // preloaded first), which is larger than the headline at every width
    if (!["h1#hero-heading", "the hero film"].includes(paint.largest))
      out.push(
        `the largest paint is ${paint.largest || "nothing"}, not the hero headline or film`,
      );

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
    if (shifted > 0.001 && !pending("g5.layout-shift"))
      out.push(`the layout shifted by ${shifted.toFixed(4)} over the walk`);

    console.info(
      `G5 ${EDITION} ${view.name}: layout shift ${shifted.toFixed(4)} (at load ${paint.shift.toFixed(4)}), largest paint ${paint.largest}; read ${found.tracks.length} tracks, ${walked} stops, ${videosSeen} videos (at most ${maxPlaying} playing), at most ${maxGl} WebGL contexts; page ${length} px against the ${LENGTH_BUDGET.locked ? "locked" : "estimated"} ${estimate} px`,
    );
    expect(walked, "stops walked").toBeGreaterThan(5);
    expect(videosSeen, "videos read").toBeGreaterThan(0);
    expect(out).toEqual([]);
    await context.close();
  });
