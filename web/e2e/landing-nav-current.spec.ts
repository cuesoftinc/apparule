// A nav jump lands its section under the bar and that section's link is the
// highlighted one. Fails when the bar marks the section before (the bar's
// middle line still sitting in it) or when the jump stops short.
import { expect, test } from "@playwright/test";

test("each nav link, once clicked, is the current one", async ({ page }) => {
  await page.setViewportSize({ width: 1440, height: 900 });
  await page.goto("/");
  const nav = page.locator("nav").first();
  const hrefs = await nav
    .locator("a[href^='#']:visible")
    .evaluateAll((links) => [
      ...new Set(links.map((link) => link.getAttribute("href") ?? "")),
    ]);
  const sections = hrefs.filter(
    (href) => href !== "#top" && href !== "#get-the-app",
  );
  expect(sections.length).toBeGreaterThan(0);
  for (const href of sections) {
    await nav.locator(`a[href='${href}']:visible`).first().click();
    await expect(
      nav.locator("a[aria-current=location]").first(),
    ).toHaveAttribute("href", href);
    const bar = await nav.evaluate((el) => el.getBoundingClientRect().bottom);
    await expect
      .poll(() =>
        page.locator(href).evaluate((el) => el.getBoundingClientRect().top),
      )
      .toBeCloseTo(bar, 0);
  }
});
