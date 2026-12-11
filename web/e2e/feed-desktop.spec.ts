// The home feed is designed for each width [7 Dec 2026]: "it's like you
// didn't take time to really design the platform for each screen size". As on
// Instagram, the feed is one column with the side column (your measurements,
// suggested designers) beside it: 630 + 64 + 320 at 1440, the pair centred in
// the scaffold's content column. An empty or failed feed centres its
// state in the room left under the story tray.
import { expect, test, type Page } from "@playwright/test";

const width = 1440;

const emptyPage = { items: [], next_cursor: null };

async function signIn(page: Page) {
  await page.goto("/signin");
  await page.getByRole("button", { name: /continue with google/i }).click();
  await page.waitForURL("**/dashboard");
}

const l = { width: 1440, feed: 630, side: 320, gap: 64 } as const;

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
  expect(r.side).not.toBeNull();
  expect(Math.round(r.side!.width)).toBe(l.side);
  expect(Math.round(r.side!.left - r.feed.right)).toBe(l.gap);
  // the pair (or the lone column) is centred beside the rail
  const bandL = left - r.main.left;
  const bandR = r.main.right - right;
  expect(Math.abs(bandL - bandR)).toBeLessThanOrEqual(1);
});

for (const state of ["empty", "error"] as const) {
}
