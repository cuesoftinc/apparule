// The 404 is a way back, not a dead end: a signed-in visitor goes back to
// their feed, anyone else to the landing page; the CTA reads Title Case.
import { expect, test } from "@playwright/test";

test("signed out, the 404 leads to the landing page", async ({ page }) => {
  await page.goto("/no-such-page");
  await expect(
    page.getByRole("link", { name: "Back to Apparule" }),
  ).toHaveAttribute("href", "/");
});

test("signed in, the 404 leads back to the feed", async ({ page }) => {
  await page.goto("/signin");
  await page.getByRole("button", { name: /continue with google/i }).click();
  await page.waitForURL("**/dashboard");
  await page.goto("/no-such-page");
  const home = page.getByRole("link", { name: "Back to Apparule" });
  await expect(home).toHaveAttribute("href", "/dashboard");
  await home.click();
  await page.waitForURL("**/dashboard");
});
