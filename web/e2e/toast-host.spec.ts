// Toasts are the iOS glass pill on the web (C91; Figma Toast 1148:4248) and
// sit where the page's content is: from 744 centred on the content beside
// the 72 px rail, not on the window; on a phone centred above the tab bar.
// This fails when a toast is the solid ink bar, when it centres on the window
// behind the rail, or when it sits on the phone tab bar.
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

for (const vp of [
  { width: 1440, height: 900 },
  { width: 1024, height: 768 },
  { width: 744, height: 1133 },
  { width: 393, height: 852 },
]) {
  test(`a toast at ${vp.width} is a glass pill centred on the content`, async ({
    page,
  }) => {
    await page.setViewportSize(vp);
    const toast = await errorToast(page);
    const m = await toast.evaluate((el) => {
      const s = getComputedStyle(el);
      const r = el.getBoundingClientRect();
      const bar = document
        .querySelector('nav[aria-label="Tabs"]')
        ?.getBoundingClientRect();
      return {
        cx: r.left + r.width / 2,
        bottom: r.bottom,
        height: r.height,
        radius: parseFloat(s.borderTopLeftRadius),
        blur: s.backdropFilter || s.getPropertyValue("-webkit-backdrop-filter"),
        background: s.backgroundColor,
        barTop: bar && bar.width < window.innerWidth ? bar.top : null,
      };
    });
    expect(m.blur).toContain("blur(12px)");
    expect(m.radius).toBeGreaterThanOrEqual(m.height / 2 - 0.5);
    // a translucent fill, never the solid ink bar
    expect(m.background).toMatch(/(rgba|color\(srgb|oklab).*\d?\.\d+\)$/);
    const centre =
      vp.width >= 744 ? RAIL + (vp.width - RAIL) / 2 : vp.width / 2;
    expect(Math.abs(m.cx - centre)).toBeLessThanOrEqual(1.5);
    if (vp.width < 744 && m.barTop !== null) {
      expect(m.bottom).toBeLessThanOrEqual(m.barTop);
    }
  });
}
