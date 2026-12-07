// The home feed is designed for each width [7 Dec 2026]: "it's like you
// didn't take time to really design the platform for each screen size". As on
// Instagram, the feed is one column with the side column (your measurements,
// suggested designers) beside it from 1024: 520 + 32 + 320 at 1024, 630 + 64 +
// 320 from 1280, the pair centred in the scaffold's content column. Under 1024
// the feed column stands alone, centred, at most 630 (608 at 744). An empty or failed feed centres its
// state in the room left under the story tray, on every width.
import { expect, test, type Page } from "@playwright/test";

const emptyPage = { items: [], next_cursor: null };

async function signIn(page: Page) {
  await page.goto("/signin");
  await page.getByRole("button", { name: /continue with google/i }).click();
  await page.waitForURL("**/dashboard");
}

const LAYOUT = [
  { width: 1440, feed: 630, side: 320, gap: 64 },
  { width: 1280, feed: 630, side: 320, gap: 64 },
  { width: 1024, feed: 520, side: 320, gap: 32 },
  { width: 834, feed: 630, side: 0, gap: 0 },
  { width: 744, feed: 608, side: 0, gap: 0 },
] as const;

const readLayout = (page: Page) =>
  page.evaluate(() => {
    const main = document.querySelector("main")!.getBoundingClientRect();
    const tabs = document
      .querySelector('[role="tablist"][aria-label="Feed tabs"]')!
      .parentElement!.getBoundingClientRect();
    const side = document.querySelector('[data-testid="feed-sidebar"]');
    const sideBox = side?.getBoundingClientRect();
    return {
      main: { left: main.left, right: main.right },
      feed: { left: tabs.left, right: tabs.right, width: tabs.width },
      side:
        sideBox && sideBox.width > 0
          ? { left: sideBox.left, right: sideBox.right, width: sideBox.width }
          : null,
    };
  });

for (const l of LAYOUT) {
  test(`${l.width}: the feed column and the side column fit the width`, async ({
    page,
  }) => {
    await page.setViewportSize({ width: l.width, height: 900 });
    await signIn(page);
    await expect(page.getByTestId("feed-list")).toBeVisible();
    const r = await readLayout(page);
    expect(Math.round(r.feed.width)).toBe(l.feed);
    const left = r.feed.left;
    const right = r.side ? r.side.right : r.feed.right;
    if (l.side) {
      expect(r.side).not.toBeNull();
      expect(Math.round(r.side!.width)).toBe(l.side);
      expect(Math.round(r.side!.left - r.feed.right)).toBe(l.gap);
    } else {
      expect(r.side).toBeNull();
    }
    // the pair (or the lone column) is centred beside the rail
    const bandL = left - r.main.left;
    const bandR = r.main.right - right;
    expect(Math.abs(bandL - bandR)).toBeLessThanOrEqual(1);
  });
}

for (const width of [1440, 1024, 834, 393]) {
  for (const state of ["empty", "error"] as const) {
    test(`${width}: an ${state} feed centres its state in the room left`, async ({
      page,
    }) => {
      await page.setViewportSize({ width, height: 900 });
      await signIn(page);
      await page.route("**/api/mock/v1/feed**", (route) =>
        state === "empty"
          ? route.fulfill({ json: emptyPage })
          : route.fulfill({
              status: 500,
              json: { error: { code: "internal", message: "down" } },
            }),
      );
      if (state === "empty") {
        await page.route("**/api/mock/v1/stories/tray", (route) =>
          route.fulfill({ json: emptyPage }),
        );
      }
      await page.reload();
      const area = page.locator("main [data-page-state]");
      await expect(area).toHaveCount(1);
      await expect(area.locator("> *")).toBeVisible();
      await page.waitForTimeout(400);
      const m = await area.evaluate((el) => {
        const a = el.getBoundingClientRect();
        const b = el.firstElementChild!.getBoundingClientRect();
        const prev = el.previousElementSibling!.getBoundingClientRect();
        const tabBar = document.querySelector('nav[aria-label="Tabs"]');
        const bar = tabBar?.getBoundingClientRect();
        const floor = bar && bar.height > 0 ? bar.top : window.innerHeight;
        return {
          gapAbove: a.top - prev.bottom,
          bottom: a.bottom,
          floor,
          dy: b.top + b.height / 2 - (a.top + a.height / 2),
          dx: b.left + b.width / 2 - (a.left + a.width / 2),
          blockBottom: b.bottom,
        };
      });
      // the area starts under the tray, reaches the foot of the page and
      // holds its one block in its middle
      expect(m.gapAbove).toBeLessThanOrEqual(40);
      expect(Math.abs(m.dx)).toBeLessThanOrEqual(2);
      expect(Math.abs(m.dy)).toBeLessThanOrEqual(2);
      expect(m.bottom).toBeGreaterThanOrEqual(m.floor - 80);
      expect(m.blockBottom).toBeLessThanOrEqual(m.floor);
    });
  }
}
