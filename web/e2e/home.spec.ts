// Fashion Weeks and Runways on the apparule.com landing: one pinned card per
// show, the walk scrubbed by the scroll. The section pins under the nav, scrolls
// through every show without a layout shift, scrubs each walk with the scroll
// (the video's time follows the scroll's progress), and with Reduce Motion shows
// each show's still and requests no walk video at all. The landing itself is
// measured by the landing specs.
import { expect, test, type Page } from "@playwright/test";
import {
  EVENT_PICTURES,
  RUNWAY_EVENTS,
  eventStill,
} from "../src/components/landing/runway-events";

const WALK_FILE =
  /\/(blue-walk|agbada-walk|edo-walk|runway-scrub)-(480|720)\.(mp4|webm)/;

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

test.describe("Landing — fashion weeks and runways", () => {
  test("the section pins each show under the nav, scrubs its walk with the scroll and scrolls through all four without a layout shift", async ({
    page,
  }) => {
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
    await expect(section.locator("[data-event]")).toHaveCount(
      RUNWAY_EVENTS.length,
    );
    await expect(section.getByRole("link")).toHaveCount(0);

    for (const event of RUNWAY_EVENTS) {
      const track = section.locator(`[data-event="${event.id}"]`);
      // the show's details and its four venue pictures
      await track.scrollIntoViewIfNeeded();
      for (const part of [event.name, event.city, event.designer, event.look])
        await expect(track).toContainText(part);
      await expect(track.locator("figure img")).toHaveCount(
        EVENT_PICTURES.length,
      );

      // pinned: at 20, 50 and 80% of its scrub the card stays at the same place under the nav
      const tops: number[] = [];
      const times: number[] = [];
      for (const at of [0.2, 0.5, 0.8]) {
        await page.evaluate(
          ({ id, at }) => {
            const el = document.querySelector<HTMLElement>(
              `[data-event="${id}"]`,
            )!;
            const stage = el.querySelector<HTMLElement>("[data-stage]")!;
            const pin = parseFloat(getComputedStyle(stage).top);
            const travel = el.offsetHeight - stage.offsetHeight;
            window.scrollTo(
              0,
              el.getBoundingClientRect().top +
                window.scrollY -
                pin +
                at * travel,
            );
          },
          { id: event.id, at },
        );
        await expect(track.locator("[data-stage]")).toHaveAttribute(
          "data-phase",
          "drawn",
          { timeout: 30_000 },
        );
        await page.waitForTimeout(900);
        tops.push(
          await track
            .locator("[data-grid]")
            .evaluate((node) => Math.round(node.getBoundingClientRect().top)),
        );
        times.push(
          await track
            .locator("video")
            .evaluate((v) => (v as HTMLVideoElement).currentTime),
        );
      }
      expect(new Set(tops).size, `${event.id} stays pinned: ${tops}`).toBe(1);
      expect(
        times[1],
        `${event.id} walks on as the scroll goes down`,
      ).toBeGreaterThan(times[0] + 0.5);
      expect(times[2]).toBeGreaterThan(times[1] + 0.5);
    }

    // a walk of the whole section, top to bottom, adds no layout shift
    await page.evaluate(async () => {
      const el = document.querySelector("#fashion-weeks")!;
      const top = el.getBoundingClientRect().top + window.scrollY;
      for (let y = top; y < top + (el as HTMLElement).offsetHeight; y += 240) {
        window.scrollTo(0, y);
        await new Promise((resolve) => setTimeout(resolve, 16));
      }
    });
    expect(
      await page.evaluate(() => (window as unknown as { __cls: number }).__cls),
    ).toBeLessThan(0.001);
  });

  test("only the walks near the screen are fetched, one file each", async ({
    page,
  }) => {
    const walks: string[] = [];
    page.on("request", (request) => {
      if (WALK_FILE.test(request.url())) walks.push(request.url());
    });
    await page.goto("/");
    await page.waitForLoadState("networkidle");
    expect(walks, "walks fetched before any scroll").toEqual([]);
    await page
      .locator('[data-event="blue"]')
      .evaluate((node) => node.scrollIntoView());
    await expect.poll(() => walks.length).toBeGreaterThan(0);
    // the show in view, its neighbours within a screen and a half: never all four
    const shows = new Set(
      walks.map(
        (url) => url.match(/(blue|emerald|agbada|edo|runway-scrub)/)?.[1],
      ),
    );
    expect(shows.has("blue")).toBe(true);
    expect(shows.size, `walks fetched: ${[...shows]}`).toBeLessThan(
      RUNWAY_EVENTS.length,
    );
  });

  test.describe("Reduce Motion", () => {
    test.use({ reducedMotion: "reduce" });

    test("each show is still: its still is shown, no video is attached and no walk is requested", async ({
      page,
    }) => {
      const walks: string[] = [];
      page.on("request", (request) => {
        if (WALK_FILE.test(request.url())) walks.push(request.url());
      });
      await page.goto("/");
      const section = page.locator("#fashion-weeks");
      await section.evaluate((node) => node.scrollIntoView());
      await expect(section.locator("[data-event]")).toHaveCount(
        RUNWAY_EVENTS.length,
      );
      for (const event of RUNWAY_EVENTS) {
        const track = section.locator(`[data-event="${event.id}"]`);
        await track.scrollIntoViewIfNeeded();
        const still = track.locator("[data-event-still]");
        await expect(still).toBeVisible();
        await expect(still).toHaveAttribute("src", eventStill(event.id));
        await expect(track.locator("[data-scene-poster]")).toBeHidden();
        await expect(track.locator("video")).toHaveCount(0);
        // no scrub spacer: the card is as tall as the show
        const heights = await track.evaluate((node) => ({
          track: node.getBoundingClientRect().height,
          card: node.querySelector("[data-grid]")!.getBoundingClientRect()
            .height,
        }));
        expect(heights.track).toBeLessThan(heights.card + 2);
        await expect(track.locator("figure img")).toHaveCount(
          EVENT_PICTURES.length,
        );
      }
      await page.waitForLoadState("networkidle");
      expect(walks, "walk files requested").toEqual([]);
    });
  });
});
