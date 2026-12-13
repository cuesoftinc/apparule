// A phone in landscape is too short to hold a pinned stage: the landing lays
// every stage out still (stacked, nothing pinned) and nothing runs off the
// side. Fails when a stage stays pinned at a landscape phone's size, or when
// the still layout of How It Works is not the one shown.
import { expect, test } from "@playwright/test";

for (const size of [
  { width: 844, height: 390 },
  { width: 932, height: 430 },
  { width: 667, height: 375 },
]) {
  test(`landscape phone ${size.width}×${size.height} lays the stages out still`, async ({
    page,
  }) => {
    await page.setViewportSize(size);
    await page.goto("/");
    const pinned = await page.evaluate(() =>
      [...document.querySelectorAll<HTMLElement>("main *")]
        .filter((el) => {
          const style = getComputedStyle(el);
          return style.position === "sticky" && style.display !== "none";
        })
        .filter((el) => el.offsetParent !== null || el.getClientRects().length)
        .map((el) => el.className.toString().slice(0, 80)),
    );
    expect(pinned).toEqual([]);
    await expect(page.locator(".hw-track")).toBeHidden();
    const width = await page.evaluate(
      () => document.documentElement.scrollWidth,
    );
    expect(width).toBeLessThanOrEqual(size.width);
  });
}
