// Toasts are the iOS glass pill on the web (C91; Figma Toast 1148:4248) and
// sit where the page's content is: centred on the content beside the 72 px
// rail, not on the window. This fails when a toast is the solid ink bar or
// when it centres on the window behind the rail.
import { expect, test, type Page } from "@playwright/test";
import { withFollowRow } from "./notification-rows";

const RAIL = 72;

async function errorToast(page: Page) {
  await withFollowRow(page);
  await page.route("**/api/mock/v1/follows/**", (route) =>
    route.request().method() === "POST"
      ? route.fulfill({
          status: 500,
          json: { error: { code: "internal", message: "boom" } },
        })
      : route.continue(),
  );
  await page.goto("/signin");
  await page.getByRole("button", { name: /continue with google/i }).click();
  await page.waitForURL("**/dashboard");
  await page.goto("/dashboard/notifications");
  await page.getByRole("button", { name: "Follow Back" }).first().click();
  const toast = page.locator("[data-toast]").first();
  await toast.waitFor();
  return toast;
}

const vp = { width: 1440, height: 900 };
test(`a toast at ${vp.width} is a glass pill centred on the content`, async ({
  page,
}) => {
  await page.setViewportSize(vp);
  const toast = await errorToast(page);
  const m = await toast.evaluate((el) => {
    const s = getComputedStyle(el);
    const r = el.getBoundingClientRect();
    return {
      cx: r.left + r.width / 2,
      height: r.height,
      radius: parseFloat(s.borderTopLeftRadius),
      blur: s.backdropFilter || s.getPropertyValue("-webkit-backdrop-filter"),
      background: s.backgroundColor,
    };
  });
  expect(m.blur).toContain("blur(12px)");
  expect(m.radius).toBeGreaterThanOrEqual(m.height / 2 - 0.5);
  // a translucent fill, never the solid ink bar
  expect(m.background).toMatch(/(rgba|color\(srgb|oklab).*\d?\.\d+\)$/);
  const centre = RAIL + (vp.width - RAIL) / 2;
  expect(Math.abs(m.cx - centre)).toBeLessThanOrEqual(1.5);
});
