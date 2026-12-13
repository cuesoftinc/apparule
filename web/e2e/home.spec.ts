// Fashion Weeks and Runways on the apparule.com landing: one pinned full-width
// stage that moves through the real shows in calendar order with a cross-fade;
// each show's walk is scrubbed frame by frame by the scroll (and walks back
// when the scroll goes up), only the active show and its neighbours load video,
// and with Reduce Motion a gallery of stills stands in and no walk is requested.
// The landing itself is measured by the landing specs.
import { expect, test, type Locator, type Page } from "@playwright/test";
import {
  EVENT_PICTURES,
  RUNWAY_EVENTS,
  eventStill,
} from "../src/components/landing/runway-events";

const N = RUNWAY_EVENTS.length;
const WALK_FILE = /\/(\w+)-(wide|crop)-(480|720|1080)\.(mp4|webm)/;

async function trackLayoutShift(page: Page) {
  await page.addInitScript(() => {
    const w = window as unknown as { __cls: number };
    w.__cls = 0;
    new PerformanceObserver((list) => {
      for (const entry of list.getEntries()) {
        const shift = entry as PerformanceEntry & {
          value: number;
          hadRecentInput: boolean;
        };
        if (!shift.hadRecentInput) w.__cls += shift.value;
      }
    }).observe({ type: "layout-shift", buffered: true });
  });
}

/** Scrolls the page to the stage's position `u`, in shows: show i's walk is the scroll from u = i to u = i + 1. */
async function scrollToShows(page: Page, u: number) {
  await page.evaluate((at) => {
    const track = document.querySelector<HTMLElement>(
      '[data-track="fashion-weeks"]',
    )!;
    const stage = track.querySelector<HTMLElement>("[data-stage]")!;
    const pin = parseFloat(getComputedStyle(stage).top);
    const travel = track.offsetHeight - stage.offsetHeight;
    const n = track.querySelectorAll("[data-event]").length;
    window.scrollTo(
      0,
      track.getBoundingClientRect().top +
        window.scrollY -
        pin +
        (at / n) * travel,
    );
  }, u);
}

const layer = (section: Locator, id: string) =>
  section.locator(`[data-event="${id}"]`);

const opacityOf = (el: Locator) =>
  el.evaluate((node) => parseFloat(getComputedStyle(node).opacity));

/** The current time of a show's walk, once it has drawn. */
const walkTime = (section: Locator, id: string) =>
  layer(section, id)
    .locator("video[data-drawn]")
    .evaluate((v) => (v as HTMLVideoElement).currentTime);

test.describe("Landing: fashion weeks and runways", () => {
  test("the stage pins under the nav and scrubs every show's walk with the scroll, forward and back, without a layout shift", async ({
    page,
  }) => {
    // eleven walks, each fetched whole and scrubbed forward and back
    test.slow();
    await trackLayoutShift(page);
    await page.goto("/");
    const section = page.locator("#fashion-weeks");
    await section.evaluate((node) => node.scrollIntoView());
    await expect(
      section.getByRole("heading", {
        level: 2,
        name: "Fashion Weeks and Runways",
      }),
    ).toBeVisible();
    await expect(section.locator("[data-event]")).toHaveCount(N);
    const stage = section.locator("[data-stage]");
    const pinned: number[] = [];

    for (const [i, event] of RUNWAY_EVENTS.entries()) {
      await scrollToShows(page, i + 0.5);
      const here = layer(section, event.id);
      await expect(stage).toHaveAttribute("data-active", String(i));
      await expect(here.locator("video[data-drawn]")).toHaveCount(1, {
        timeout: 30_000,
      });
      // the counter, the caption and the streaming line of this show only
      await expect(page.getByTestId("fashion-progress")).toHaveText(
        `${i + 1} / ${N}`,
      );
      await expect(here.locator("[data-caption]")).toContainText(event.name);
      await expect(here.locator("[data-caption]")).toContainText(event.city);
      await expect(here.locator("[data-caption]")).toContainText(event.month);
      await expect(here.locator("[data-caption]")).toContainText(
        `Streaming Exclusively on Apparule · Next Edition ${event.month}`,
      );
      await expect(
        here.getByRole("link", { name: /Remind Me/ }),
      ).toHaveAttribute("href", "#get-the-app");
      await expect.poll(() => opacityOf(here)).toBeGreaterThan(0.99);
      pinned.push(
        await stage.evaluate((node) =>
          Math.round(node.getBoundingClientRect().top),
        ),
      );

      // forward: the model walks toward the visitor as the scroll goes down the show
      await scrollToShows(page, i + 0.2);
      // the walk follows the scroll, so read it once it has settled near a fifth of its ten seconds
      await expect
        .poll(() => walkTime(section, event.id), { timeout: 10_000 })
        .toBeGreaterThan(1.2);
      await expect
        .poll(() => walkTime(section, event.id), { timeout: 10_000 })
        .toBeLessThan(3.5);
      const early = await walkTime(section, event.id);
      await scrollToShows(page, i + 0.8);
      await expect
        .poll(() => walkTime(section, event.id), { timeout: 10_000 })
        .toBeGreaterThan(early + 3);
      // and back: scrolling up walks her back
      await scrollToShows(page, i + 0.2);
      await expect
        .poll(() => walkTime(section, event.id), { timeout: 10_000 })
        .toBeLessThan(early + 1.5);
    }
    expect(new Set(pinned).size, `the stage stays pinned: ${pinned}`).toBe(1);

    // a show holds whole until the last 0.04 of its scroll: at rest exactly one show is on screen, at full strength with its caption
    for (let i = 0; i < N; i++) {
      for (const at of [i + 0.1, i + 0.5, i + 0.8]) {
        await scrollToShows(page, at);
        const read = () =>
          page.evaluate(
            ([ids]) =>
              (ids as string[]).map((id) => {
                const el = document.querySelector<HTMLElement>(
                  `[data-event="${id}"]`,
                )!;
                const caption =
                  el.querySelector<HTMLElement>("[data-caption]")!;
                return [
                  parseFloat(getComputedStyle(el).opacity),
                  parseFloat(getComputedStyle(caption).opacity),
                ];
              }),
            [RUNWAY_EVENTS.map((e) => e.id)],
          );
        await expect
          .poll(async () => (await read()).map(([o]) => o > 0.001), {
            message: `at ${at} only show ${i} is on screen`,
          })
          .toEqual(RUNWAY_EVENTS.map((_, k) => k === i));
        const shown = await read();
        expect(
          shown[i],
          `show ${i} and its caption are whole at ${at}`,
        ).toEqual([1, 1]);
      }
    }
    // inside the window the next show is part-way up over the one leaving, which stays whole; read before the settle
    for (let i = 0; i < N - 1; i++) {
      // the middle of the cross-fade window (RunwayEvents WINDOW_START 0.9: the last tenth of each show)
      await scrollToShows(page, i + 0.952);
      const [coming, leaving] = await page.evaluate(
        async ([from, to]) => {
          for (let f = 0; f < 3; f++)
            await new Promise((r) => requestAnimationFrame(() => r(null)));
          const read = (id: string) =>
            parseFloat(
              getComputedStyle(document.querySelector(`[data-event="${id}"]`)!)
                .opacity,
            );
          return [read(to), read(from)];
        },
        [RUNWAY_EVENTS[i].id, RUNWAY_EVENTS[i + 1].id],
      );
      expect(
        coming,
        `show ${i + 1} is part-way through the cross-fade`,
      ).toBeGreaterThan(0.25);
      expect(coming).toBeLessThan(0.75);
      expect(leaving).toBeGreaterThan(0.99);
      // stopped there, it eases to the nearer show
      await expect
        .poll(() => opacityOf(layer(section, RUNWAY_EVENTS[i + 1].id)), {
          timeout: 3_000,
        })
        .toBeGreaterThan(0.99);
    }

    // a walk of the whole section, top to bottom, adds no layout shift (the shifts of the page's own load are not the walk's)
    const cls = () =>
      page.evaluate(() => (window as unknown as { __cls: number }).__cls);
    const before = await cls();
    await page.evaluate(async () => {
      const el = document.querySelector("#fashion-weeks")!;
      const top = el.getBoundingClientRect().top + window.scrollY;
      for (let y = top; y < top + (el as HTMLElement).offsetHeight; y += 240) {
        window.scrollTo(0, y);
        await new Promise((resolve) => setTimeout(resolve, 16));
      }
    });
    expect((await cls()) - before).toBeLessThan(0.001);
  });

  test("only the active show and its neighbours load video, one file each", async ({
    page,
  }) => {
    const walks: string[] = [];
    page.on("request", (request) => {
      if (WALK_FILE.test(request.url())) walks.push(request.url());
    });
    await page.goto("/");
    await page.waitForLoadState("networkidle");
    expect(walks, "walks fetched before any scroll").toEqual([]);
    const section = page.locator("#fashion-weeks");
    await section.evaluate((node) => node.scrollIntoView());
    await scrollToShows(page, 0.5);
    await expect.poll(() => walks.length).toBeGreaterThan(0);
    const shows = (list: string[]) =>
      new Set(list.map((url) => url.match(WALK_FILE)![1]));
    expect(
      [...shows(walks)].sort(),
      `walks fetched at the first show: ${walks}`,
    ).toEqual([RUNWAY_EVENTS[0].art, RUNWAY_EVENTS[1].art].sort());

    // in the middle of the list: that show and its two neighbours, never more than three videos
    const mid = 5;
    await scrollToShows(page, mid + 0.5);
    await expect(
      layer(section, RUNWAY_EVENTS[mid].id).locator("video"),
    ).toHaveCount(1, { timeout: 30_000 });
    await expect
      .poll(() => page.locator("#fashion-weeks video").count())
      .toBeLessThanOrEqual(3);
    for (const k of [mid - 1, mid, mid + 1])
      await expect(
        layer(section, RUNWAY_EVENTS[k].id).locator("video"),
      ).toHaveCount(1);
    await expect(
      layer(section, RUNWAY_EVENTS[0].id).locator("video"),
    ).toHaveCount(0);
  });

  test("a show's four pictures sit in a strip under its caption and open full screen with previous and next", async ({
    page,
  }) => {
    await page.goto("/");
    const section = page.locator("#fashion-weeks");
    await section.evaluate((node) => node.scrollIntoView());
    await scrollToShows(page, 0.5);
    const here = layer(section, RUNWAY_EVENTS[0].id);
    await expect(here.locator("[data-caption]")).not.toContainText("Usually");
    const thumbs = here.locator("[data-picture-strip] button");
    await expect(thumbs).toHaveCount(EVENT_PICTURES.length);
    await thumbs.nth(1).click();
    const viewer = page.locator("[data-picture-viewer]");
    await expect(viewer).toBeVisible();
    await expect(viewer.locator("[data-picture-count]")).toHaveText(
      `2 / ${EVENT_PICTURES.length}`,
    );
    await page.keyboard.press("ArrowRight");
    await expect(viewer.locator("[data-picture-count]")).toHaveText(
      `3 / ${EVENT_PICTURES.length}`,
    );
    await viewer.getByRole("button", { name: "Previous picture" }).click();
    await viewer.getByRole("button", { name: "Previous picture" }).click();
    await expect(viewer.locator("[data-picture-count]")).toHaveText(
      `1 / ${EVENT_PICTURES.length}`,
    );
    await expect(viewer.locator("[data-picture-full]")).toBeVisible();
    await page.keyboard.press("Escape");
    await expect(viewer).toHaveCount(0);
    await expect(thumbs.nth(1)).toBeFocused();
  });

  test.describe("Reduce Motion", () => {
    test.use({ reducedMotion: "reduce" });

    test("a gallery of stills stands in: every show is a card, the stage is hidden and no walk is requested", async ({
      page,
    }) => {
      const walks: string[] = [];
      page.on("request", (request) => {
        if (WALK_FILE.test(request.url())) walks.push(request.url());
      });
      await page.goto("/");
      const section = page.locator("#fashion-weeks");
      await section.evaluate((node) => node.scrollIntoView());
      await expect(section.locator("[data-track]")).toBeHidden();
      await expect(section.locator("[data-gallery-card]")).toHaveCount(N);
      for (const event of RUNWAY_EVENTS) {
        const card = section.locator(`[data-gallery-card="${event.id}"]`);
        await card.scrollIntoViewIfNeeded();
        const still = card.locator("[data-event-still]");
        await expect(still).toBeVisible();
        await expect(still).toHaveAttribute("src", eventStill(event.art));
        await expect(card).toContainText(event.name);
        await expect(card).toContainText(
          `Streaming Exclusively on Apparule · Next Edition ${event.month}`,
        );
        await expect(card.getByRole("link", { name: /Remind Me/ })).toHaveCount(
          1,
        );
        await expect(card.locator("img")).toHaveCount(
          1 + EVENT_PICTURES.length,
        );
      }
      await expect(section.locator("video")).toHaveCount(0);
      await page.waitForLoadState("networkidle");
      expect(walks, "walk files requested").toEqual([]);
    });
  });
});
