// The Measure tab asks "Use Your Photo?" the first time its picture is made, a modal over the whole page.
// A spec that is not about that question answers it the moment it appears, so the page behind it stays reachable.
import type { Page } from "@playwright/test";

export async function answerPhotoConsent(page: Page): Promise<void> {
  const dialog = page.getByTestId("try-on-consent");
  await page.addLocatorHandler(dialog, async () => {
    await dialog.getByRole("button", { name: "Not Now" }).click();
  });
}

/** Waits for the question and answers it, for a spec that drives the keyboard and cannot rely on a click being blocked. The handler is taken off first: left on, it answers during this click and the click then waits for a button that is gone. */
export async function dismissPhotoConsent(page: Page): Promise<void> {
  const dialog = page.getByTestId("try-on-consent");
  await page.removeLocatorHandler(dialog);
  try {
    await dialog.waitFor({ timeout: 5000 });
  } catch {
    return;
  }
  await dialog.getByRole("button", { name: "Not Now" }).click();
  await dialog.waitFor({ state: "detached" });
}
