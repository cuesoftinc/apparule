// The public child safety standards page (Google Play Child Safety Standards):
// it answers signed out, never side-scrolls, and its On This Page links land
// on their sections below the sticky nav. Runs in TEST_MODE.
import { expect, test } from "@playwright/test";

const PATH = "/child-safety";
const SECTIONS = [
  "our-standards",
  "who-can-use-apparule",
  "how-to-report",
  "what-we-do-with-reports",
  "contact",
];

test.describe("Child safety standards", () => {
  test("answers 200 signed out", async ({ page }) => {
    const response = await page.goto(PATH);
    expect(response?.status()).toBe(200);
    await expect(
      page.getByRole("heading", {
        level: 1,
        name: "Apparule Child Safety Standards",
      }),
    ).toBeVisible();
    await expect(page.locator("main")).toContainText("CSAE");
  });

  for (const width of [360, 744, 834, 1280]) {
    test(`${width}: no horizontal overflow`, async ({ page }) => {
      await page.setViewportSize({ width, height: 900 });
      await page.goto(PATH);
      await expect(page.locator("main")).toBeVisible();
      const overflow = await page.evaluate(
        () =>
          document.documentElement.scrollWidth -
          document.documentElement.clientWidth,
      );
      expect(overflow).toBeLessThanOrEqual(0);
    });
  }

  test("On This Page links scroll each section below the nav", async ({
    page,
  }) => {
    await page.setViewportSize({ width: 390, height: 844 });
    await page.goto(PATH);
    const contents = page.getByRole("navigation", { name: "On This Page" });
    for (const id of SECTIONS) {
      await contents.locator(`a[href="#${id}"]`).click();
      await expect(page).toHaveURL(new RegExp(`#${id}$`));
      await expect
        .poll(() =>
          page.evaluate((sectionId) => {
            const top = document
              .getElementById(sectionId)
              ?.getBoundingClientRect().top;
            const nav = document
              .querySelector('nav[aria-label="Home"]')
              ?.getBoundingClientRect().height;
            if (top === undefined || nav === undefined)
              return Number.POSITIVE_INFINITY;
            const atBottom =
              window.scrollY + window.innerHeight >=
              document.documentElement.scrollHeight - 1;
            return atBottom && top >= nav - 2 ? 0 : Math.abs(top - nav);
          }, id),
        )
        .toBeLessThanOrEqual(2);
      await page.evaluate(() => window.scrollTo(0, 0));
    }
  });
});
