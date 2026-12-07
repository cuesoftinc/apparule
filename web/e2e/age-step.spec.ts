// The age step on the web (Figma Age and Parent Consent; the phone app's
// AgeConsentScreen): an account whose GET /me has age_band null is sent to
// /signin/age before any dashboard page paints, answers PUT /me/age-band and
// lands on the feed; 13 to 17 needs the parent's address and the tick; Back
// signs out. An account that has answered never sees the step.
import { expect, test, type Page } from "@playwright/test";

async function unanswered(page: Page) {
  const puts: unknown[] = [];
  await page.route("**/api/mock/v1/me/age-band", async (route) => {
    puts.push(route.request().postDataJSON());
    await route.continue();
  });
  await page.route("**/api/mock/v1/me", async (route) => {
    if (route.request().method() !== "GET" || puts.length > 0) {
      return route.continue();
    }
    const res = await route.fetch();
    const json = await res.json();
    return route.fulfill({ response: res, json: { ...json, age_band: null } });
  });
  return puts;
}

async function signIn(page: Page) {
  await page.goto("/signin");
  await page.getByRole("button", { name: /continue with google/i }).click();
}

test("an unanswered account answers 18 or older and lands on the feed", async ({
  page,
}) => {
  const puts = await unanswered(page);
  await signIn(page);
  await page.waitForURL("**/signin/age");
  await expect(page.getByTestId("feed-list")).toHaveCount(0);
  await expect(
    page.getByRole("heading", { name: "How Old Are You?" }),
  ).toBeVisible();
  const go = page.getByRole("button", { name: "Continue" });
  await expect(go).toBeDisabled();
  await page.getByRole("radio", { name: /I am 18 or older/ }).click();
  await go.click();
  await page.waitForURL("**/dashboard");
  await expect(page.getByTestId("feed-list")).toBeVisible();
  expect(puts).toEqual([{ band: "18_plus" }]);
});

test("13 to 17 needs the parent's address and the tick", async ({ page }) => {
  const puts = await unanswered(page);
  await signIn(page);
  await page.waitForURL("**/signin/age");
  await page.getByRole("radio", { name: /I am 13 to 17/ }).click();
  const send = page.getByRole("button", { name: "Send Consent Request" });
  await expect(send).toBeDisabled();
  await page.getByLabel("Parent or Guardian Email").fill("not-an-email");
  await page
    .getByRole("checkbox", { name: "I have asked my parent or guardian" })
    .click();
  await send.click();
  await expect(page.getByText("Enter a valid email address.")).toBeVisible();
  expect(puts).toEqual([]);
  await page.getByLabel("Parent or Guardian Email").fill("parent@example.com");
  await send.click();
  await page.waitForURL("**/dashboard");
  expect(puts).toEqual([{ band: "13_17", parent_consent: true }]);
});

test("Back signs out to the sign-in page", async ({ page }) => {
  await unanswered(page);
  await signIn(page);
  await page.waitForURL("**/signin/age");
  await page.getByRole("button", { name: "Back" }).click();
  await page.waitForURL("**/signin");
  await page.goto("/dashboard");
  await page.waitForURL("**/signin");
});

test("an answered account never sees the step", async ({ page }) => {
  await signIn(page);
  await page.waitForURL("**/dashboard");
  await expect(page.getByTestId("feed-list")).toBeVisible();
  await page.goto("/signin/age");
  await page.waitForURL("**/dashboard");
});
