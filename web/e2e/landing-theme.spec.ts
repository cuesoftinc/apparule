// The landing's theme switch: Light or Dark in the footer (and in the phone
// menu) overrides the device, is kept across a reload, and System hands the
// page back to the device. Fails when a pick does not set <html data-theme>
// or is not remembered.
import { expect, test } from "@playwright/test";

test("footer theme switch sets and keeps the page theme", async ({ page }) => {
  await page.emulateMedia({ colorScheme: "light" });
  await page.goto("/");
  const html = page.locator("html");
  const footer = page.locator("footer [data-testid=public-theme]");
  await footer.locator("[data-theme-choice=dark]").click();
  await expect(html).toHaveAttribute("data-theme", "dark");
  await page.reload();
  await expect(html).toHaveAttribute("data-theme", "dark");
  await expect(footer.locator("[data-theme-choice=dark]")).toHaveAttribute(
    "aria-pressed",
    "true",
  );
  await footer.locator("[data-theme-choice=system]").click();
  await expect(html).toHaveAttribute("data-theme", "light");
});

test("phone menu carries the theme switch", async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await page.emulateMedia({ colorScheme: "dark" });
  await page.goto("/");
  await page.getByRole("button", { name: "Menu" }).click();
  const menu = page.getByRole("dialog", { name: "Menu" });
  await menu.locator("[data-theme-choice=light]").click();
  await expect(page.locator("html")).toHaveAttribute("data-theme", "light");
});
