// C3 — dashboard two-column band balance (cross-check pass, 2026-07-20):
// the B1 feed band renders the frame's exact column geometry (Figma Feed · Following 1440 —
// 630px feed · 64px gutter · 320px meta rail). Runs in TEST_MODE against the
// mock server; read-only.
import { expect, test, type Page } from "@playwright/test";

async function signIn(page: Page) {
  await page.goto("/signin");
  await page.getByRole("button", { name: /continue with google/i }).click();
  await page.waitForURL("**/dashboard");
}

test.use({ viewport: { width: 1440, height: 900 } });

test("B1 feed band matches the Figma Feed frame: 630px feed · 64px gutter · 320px rail", async ({
  page,
}) => {
  await signIn(page);
  await page.waitForSelector('[data-testid="feed-list"]');
  const feed = await page.getByTestId("feed-list").boundingBox();
  const rail = await page
    .getByLabel("Your measurements and suggestions")
    .boundingBox();
  expect(feed).not.toBeNull();
  expect(rail).not.toBeNull();

  expect(
    Math.abs(feed!.width - 630),
    "feed column is 630px",
  ).toBeLessThanOrEqual(2);
  expect(Math.abs(rail!.width - 320), "meta rail is 320px").toBeLessThanOrEqual(
    2,
  );
  const gutter = rail!.x - (feed!.x + feed!.width);
  expect(Math.abs(gutter - 64), "gutter is 64px").toBeLessThanOrEqual(2);
});
