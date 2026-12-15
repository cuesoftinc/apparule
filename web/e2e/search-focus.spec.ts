// A search field shows a focus ring on its bar: Discover and Messages [owner rule: every control shows one].
import { expect, test, type Page } from "@playwright/test";
import { holdMockStore } from "./store-lock";

holdMockStore();
test.use({ viewport: { width: 1440, height: 900 } });

async function signIn(page: Page) {
  await page.goto("/signin");
  await page.getByRole("button", { name: /continue with google/i }).click();
  await page.waitForURL("**/dashboard");
}

for (const [path, name] of [
  ["/dashboard/explore", "Search designers, looks and events"],
  ["/dashboard/messages", "Search messages"],
] as const) {
  test(`${name} shows a ring when focused by keyboard`, async ({ page }) => {
    await signIn(page);
    await page.goto(path);
    const input = page.getByLabel(name);
    await page.keyboard.press("Shift");
    await input.focus();
    const bar = input.locator(
      "xpath=ancestor::*[contains(@class,'rounded-card')][1]",
    );
    const outline = await bar.evaluate(
      (el) => getComputedStyle(el).outlineStyle,
    );
    expect(outline).not.toBe("none");
  });
}
