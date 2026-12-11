// The phone tab bar on the web is the app's floating pill: 358 px wide (or the
// window less 16 px each side when that is narrower), centred, never stretched
// edge to edge, at every width below 744 (from 744 the rail takes its place:
// the tablet edge is 744).
import { expect, test } from "@playwright/test";
import { holdMockStore } from "./store-lock";

holdMockStore();

for (const width of [360, 393, 430, 600, 743] as const) {
  test(`${width}: the tab bar is a centred pill`, async ({ page }) => {
    await page.setViewportSize({ width, height: 852 });
    await page.goto("/signin");
    await page.getByRole("button", { name: /continue with google/i }).click();
    await page.waitForURL("**/dashboard");
    const nav = page.getByRole("navigation", { name: "Tabs" });
    await expect(nav).toBeVisible();
    const box = (await nav.boundingBox())!;
    expect(Math.abs(box.width - Math.min(358, width - 32))).toBeLessThanOrEqual(
      0.5,
    );
    expect(
      Math.abs(box.x - (width - (box.x + box.width))),
      "equal space left and right",
    ).toBeLessThanOrEqual(0.5);
    const tabs = await nav.getByRole("link").all();
    for (const tab of tabs) {
      const t = (await tab.boundingBox())!;
      expect(t.x).toBeGreaterThanOrEqual(box.x);
      expect(t.x + t.width).toBeLessThanOrEqual(box.x + box.width + 0.5);
    }
    if (process.env.SHOTS_OUT)
      await page.screenshot({
        path: `${process.env.SHOTS_OUT}/tab-bar-${width}.png`,
      });
  });
}
