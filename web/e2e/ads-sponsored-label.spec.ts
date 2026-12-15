// flows/ads.md §7: the Sponsored label is on every sponsored card in Light and
// Dark at every width. TEST_MODE against the in-app mock; serial because the
// mock store is a singleton.
import { expect, test, type Page } from "@playwright/test";
import { holdMockStore } from "./store-lock";

holdMockStore();
test.describe.configure({ mode: "serial" });

test.beforeEach(async ({ request }) => {
  const res = await request.post("/api/mock/v1/testing/reset");
  if (!res.ok()) throw new Error("mock store reset failed");
});

const WIDTHS = [320, 375, 768, 1024, 1440];

async function openForYou(page: Page, theme: "light" | "dark") {
  await page.addInitScript((mode) => {
    window.localStorage.setItem("apparule.theme", mode);
  }, theme);
  await page.goto("/signin");
  await page.getByRole("button", { name: /continue with google/i }).click();
  await page.waitForURL("**/dashboard");
  await page.getByRole("tab", { name: "For You" }).click();
  await expect(page.getByRole("tab", { name: "For You" })).toHaveAttribute(
    "aria-selected",
    "true",
  );
  // The sponsored card sits a few cards down: scroll until the feed has drawn it.
  const chips = page.getByTestId("sponsored-chip");
  await expect
    .poll(
      async () => {
        if ((await chips.count()) === 0) await page.mouse.wheel(0, 900);
        return chips.count();
      },
      { timeout: 20_000, intervals: [250] },
    )
    .toBe(1);
}

for (const theme of ["light", "dark"] as const) {
  for (const width of WIDTHS) {
    test(`${theme} at ${width}: the sponsored card carries its label`, async ({
      page,
    }) => {
      await page.setViewportSize({ width, height: 900 });
      await openForYou(page, theme);
      await expect(page.locator("html")).toHaveAttribute("data-theme", theme);
      const card = page
        .getByTestId("post-card")
        .filter({ has: page.getByTestId("sponsored-chip") });
      await expect(card).toHaveCount(1);
      const chip = card.getByTestId("sponsored-chip");
      await chip.scrollIntoViewIfNeeded();
      await expect(chip).toBeVisible();
      await expect(chip).toHaveText("Sponsored");
      // Inside the card, never clipped off the screen.
      const [chipBox, cardBox] = await Promise.all([
        chip.boundingBox(),
        card.boundingBox(),
      ]);
      expect(chipBox!.x).toBeGreaterThanOrEqual(cardBox!.x);
      expect(chipBox!.x + chipBox!.width).toBeLessThanOrEqual(
        cardBox!.x + cardBox!.width,
      );
      expect(chipBox!.x + chipBox!.width).toBeLessThanOrEqual(width);
      // A chip with a fill and light text reads on any photo behind it.
      const paint = await chip.evaluate((el) => {
        const s = getComputedStyle(el);
        return { bg: s.backgroundColor, fg: s.color };
      });
      expect(paint.bg).not.toBe("rgba(0, 0, 0, 0)");
      expect(paint.bg).not.toBe(paint.fg);
    });
  }
}
