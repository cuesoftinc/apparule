// Web area 9: Settings, Become a Designer, Payout Account and Earnings
// (Figma Web 09), run in TEST_MODE against the in-app mock server.
import { expect, test, type Page } from "@playwright/test";
import { holdMockStore } from "./store-lock";

holdMockStore();

test.describe.configure({ mode: "serial" });

test.beforeAll(async ({ request }) => {
  const res = await request.post("/api/mock/v1/testing/reset");
  if (!res.ok()) throw new Error("mock store reset failed");
});

async function signIn(page: Page, actor?: string) {
  if (actor) {
    await page.addInitScript((who) => {
      window.sessionStorage.setItem("apparule.testmode.actor", who);
    }, actor);
  }
  await page.goto("/signin");
  await page.getByRole("button", { name: /continue with google/i }).click();
  await page.waitForURL("**/dashboard");
}

test.describe("desktop 1440", () => {
  test.use({ viewport: { width: 1440, height: 900 } });

  test("list and pane sit side by side; a row swaps the pane and keeps the list", async ({
    page,
  }) => {
    await signIn(page);
    await page.goto("/dashboard/settings");
    const list = page.getByRole("navigation", { name: "Settings" });
    await expect(list).toBeVisible();
    await expect(page.getByTestId("account-pane")).toBeVisible();
    await expect(page.getByTestId("settings-row-account")).toHaveAttribute(
      "aria-current",
      "page",
    );

    await list.getByRole("link", { name: /Notifications/ }).click();
    await page.waitForURL("**/dashboard/settings/notifications");
    await expect(page.getByTestId("notifications-pane")).toBeVisible();
    await expect(list).toBeVisible();
    await expect(
      page.getByTestId("settings-row-notifications"),
    ).toHaveAttribute("aria-current", "page");
    await expect(page.getByTestId("settings-row-account")).not.toHaveAttribute(
      "aria-current",
      "page",
    );
  });

  test("notification, privacy and appearance choices persist across a reload", async ({
    page,
  }) => {
    await signIn(page);
    await page.goto("/dashboard/settings/notifications");
    const followers = page.getByRole("switch", { name: "New Followers" });
    await expect(followers).toHaveAttribute("aria-checked", "true");
    await followers.click();
    await expect(followers).toHaveAttribute("aria-checked", "false");

    await page.goto("/dashboard/settings/privacy");
    const training = page.getByRole("switch", {
      name: "Help Improve Measurements",
    });
    await expect(training).toHaveAttribute("aria-checked", "false");
    await training.click();
    await expect(training).toHaveAttribute("aria-checked", "true");
    await expect(page.getByTestId("consent-history")).toContainText(
      "Terms and Privacy Policy",
    );
    await expect(page.getByTestId("consent-history")).toContainText(
      "Measurement Capture",
    );

    await page.reload();
    await expect(
      page.getByRole("switch", { name: "Help Improve Measurements" }),
    ).toHaveAttribute("aria-checked", "true");
    await page.goto("/dashboard/settings/notifications");
    await expect(
      page.getByRole("switch", { name: "New Followers" }),
    ).toHaveAttribute("aria-checked", "false");

    await page.goto("/dashboard/settings/appearance");
    await page.getByRole("radio", { name: "Dark" }).click();
    await expect(page.locator("html")).toHaveAttribute("data-theme", "dark");
    await page.reload();
    await expect(page.getByRole("radio", { name: "Dark" })).toBeChecked();
    await page.getByRole("radio", { name: /System/ }).click();
  });

  test("Height Unit is remembered", async ({ page }) => {
    await signIn(page);
    await page.goto("/dashboard/settings");
    await page.getByRole("radio", { name: "ft in" }).click();
    await page.reload();
    await expect(page.getByRole("radio", { name: "ft in" })).toBeChecked();
    await page.getByRole("radio", { name: "cm" }).click();
    await page.reload();
    await expect(page.getByRole("radio", { name: "cm" })).toBeChecked();
  });

  test("Edit Profile and Profile Location save and read back", async ({
    page,
  }) => {
    await signIn(page);
    await page.goto("/dashboard/settings/profile");
    await expect(page.getByLabel("Bio")).toHaveCount(0);
    await page.getByLabel("Name", { exact: true }).fill("Kiki Adeyemi-Cole");
    await page.getByRole("button", { name: "Save Changes" }).click();
    await expect(page.getByText("Profile saved")).toBeVisible();
    await page.reload();
    await expect(page.getByLabel("Name", { exact: true })).toHaveValue(
      "Kiki Adeyemi-Cole",
    );

    await page.getByLabel("Username").fill("amara.designs");
    await page.getByRole("button", { name: "Save Changes" }).click();
    await expect(page.getByText("That username is taken.")).toBeVisible();

    await page.goto("/dashboard/settings/location");
    await page.getByLabel("City").fill("Abuja");
    await page.getByLabel("State").fill("FCT Abuja");
    await page.getByRole("button", { name: "Save Location" }).click();
    await expect(page.getByText("Location saved")).toBeVisible();
    await page.reload();
    await expect(page.getByLabel("City")).toHaveValue("Abuja");
  });

  test("Delete Account stops at the typed word and Keep My Account backs out", async ({
    page,
  }) => {
    await signIn(page);
    await page.goto("/dashboard/settings/account/delete");
    await expect(page.getByText("What Gets Deleted")).toBeVisible();
    await page.getByRole("button", { name: "Delete My Account" }).click();
    await expect(
      page.getByRole("button", { name: "Delete My Account" }),
    ).toBeDisabled();
    await page.getByRole("button", { name: "Keep My Account" }).click();
    await page.waitForURL("**/dashboard/settings/account");
  });

  test("a customer sees Earnings and Payout Account as designer-only", async ({
    page,
  }) => {
    await signIn(page);
    await page.goto("/dashboard/earnings");
    await expect(
      page.getByRole("button", { name: "Become a Designer" }),
    ).toBeVisible();
    await page.goto("/dashboard/settings/payout");
    await expect(
      page.getByRole("button", { name: "Become a Designer" }),
    ).toBeVisible();
  });

  test("Become a Designer, then the payout account through the Paystack states", async ({
    page,
  }) => {
    await signIn(page);
    await page.goto("/dashboard/designer/onboarding");
    const submit = page.getByRole("button", { name: "Submit Application" });
    await expect(submit).toBeDisabled();
    await page.getByLabel("Brand Name").fill("Atelier Zainab");
    await page.getByLabel("Location").fill("Abuja, Nigeria");
    await page.getByLabel("Instagram or Website").fill("@atelierzainab");
    await page
      .getByRole("checkbox", { name: "I agree to the Designer terms" })
      .click();
    await submit.click();
    await expect(page.getByText("Application sent")).toBeVisible();
    await page.getByRole("button", { name: "Back to Settings" }).click();
    await page.waitForURL("**/dashboard/settings");

    await page.goto("/dashboard/designer/onboarding");
    await expect(page.getByTestId("payout-pane")).toBeVisible();
    await page.getByLabel("Account Number").fill("1111111111");
    await page.getByRole("button", { name: "Continue" }).click();
    await expect(page.getByTestId("resolution-error")).toContainText(
      "doesn't match your verified name",
    );
    await page.getByRole("button", { name: "Try Again" }).click();
    for (const attempt of [1, 2, 3]) {
      await page.getByLabel("Account Number").fill("0012345678");
      await page.getByRole("button", { name: "Continue" }).click();
      await expect(page.getByTestId("resolution-error")).toBeVisible();
      if (attempt < 3) {
        await page.getByRole("button", { name: "Try Again" }).click();
      }
    }
    await expect(page.getByTestId("resolution-error")).toContainText(
      "We couldn't verify this account after 3 tries.",
    );
    await expect(
      page.getByRole("link", { name: "Contact Support" }),
    ).toBeVisible();
    await page.getByRole("button", { name: "Try Again" }).click();
    await page.getByLabel("Account Number").fill("0123456789");
    await page.getByRole("button", { name: "Continue" }).click();
    await expect(page.getByTestId("resolved-name")).toContainText(
      "KIKI ADEYEMI",
    );
    await page.getByRole("button", { name: "Confirm Account" }).click();
    await page.waitForURL("**/dashboard/earnings");
    await expect(page.getByTestId("payout-status-chip")).toContainText(
      "GTBank ••6789 Verified",
    );
    await expect(page.getByTestId("earnings-empty")).toContainText(
      "No earnings yet",
    );
  });

  test("a designer's Earnings list opens the order; a lapsed account shows the banner", async ({
    page,
    request,
  }) => {
    await signIn(page, "tunde.o");
    await page.goto("/dashboard/earnings");
    await expect(page.getByTestId("balance-card")).toContainText("Available");
    await expect(page.getByTestId("pending-card")).toContainText("Pending");
    const rows = page.getByTestId("transactions-list").locator("li");
    expect(await rows.count()).toBeGreaterThan(1);
    await expect(page.getByTestId("kyc-lapse-banner")).toHaveCount(0);
    await rows.first().getByRole("link").click();
    await page.waitForURL("**/dashboard/orders/**");

    const lapse = await request.post("/api/mock/v1/designer/payout-account", {
      headers: { "x-mock-actor": "tunde.o" },
      data: { bank_code: "058", account_number: "9999999999" },
    });
    expect(lapse.ok()).toBeTruthy();
    await page.goto("/dashboard/earnings");
    await expect(page.getByTestId("kyc-lapse-banner")).toContainText(
      "Verify your payout account again.",
    );
    await expect(page.getByTestId("payout-status-chip")).toContainText(
      "Payout Account Needs Checking",
    );
    await page.getByRole("link", { name: "Verify Now" }).click();
    await page.waitForURL("**/dashboard/settings/payout");
  });

  test("every settings control has a pointer cursor and keyboard focus", async ({
    page,
  }) => {
    await signIn(page);
    await page.goto("/dashboard/settings");
    const row = page.getByTestId("settings-row-profile");
    await expect(row).toHaveCSS("cursor", "pointer");
    await row.focus();
    const outline = await row.evaluate(
      (el) => getComputedStyle(el).outlineStyle,
    );
    expect(outline).not.toBe("none");
    await page.keyboard.press("Tab");
    await page.keyboard.press("Enter");
    await page.waitForURL("**/dashboard/settings/account");
  });
});

test.describe("phone 390", () => {
  test.use({
    viewport: { width: 390, height: 844 },
    hasTouch: true,
    isMobile: true,
  });

  test("the index is the list alone, a row opens one pane, back returns", async ({
    page,
  }) => {
    await signIn(page);
    await page.goto("/dashboard/settings");
    await expect(
      page.getByRole("navigation", { name: "Settings" }),
    ).toBeVisible();
    await expect(page.getByTestId("account-pane")).toBeHidden();
    await page.getByTestId("settings-row-privacy").tap();
    await page.waitForURL("**/dashboard/settings/privacy");
    await expect(page.getByTestId("privacy-pane")).toBeVisible();
    await expect(
      page.getByRole("navigation", { name: "Settings" }),
    ).toBeHidden();
    await page.getByRole("button", { name: "Back" }).tap();
    await page.waitForURL("**/dashboard/settings");
    await expect(
      page.getByRole("navigation", { name: "Settings" }),
    ).toBeVisible();
  });

  test("no settings screen overflows the viewport", async ({ page }) => {
    await signIn(page);
    for (const route of [
      "/dashboard/settings",
      "/dashboard/settings/profile",
      "/dashboard/settings/account",
      "/dashboard/settings/account/delete",
      "/dashboard/settings/notifications",
      "/dashboard/settings/privacy",
      "/dashboard/settings/location",
      "/dashboard/settings/appearance",
      "/dashboard/settings/designer",
      "/dashboard/settings/payout",
      "/dashboard/earnings",
    ]) {
      await page.goto(route);
      const overflow = await page.evaluate(
        () =>
          document.documentElement.scrollWidth -
          document.documentElement.clientWidth,
      );
      expect(overflow, `${route} overflows`).toBeLessThanOrEqual(0);
    }
  });
});

test.describe("iPad portrait 744", () => {
  test.use({
    viewport: { width: 744, height: 1133 },
    hasTouch: true,
    isMobile: true,
  });

  test("one column at 744: the list first, then a pane on its own", async ({
    page,
  }) => {
    await signIn(page);
    await page.goto("/dashboard/settings");
    await expect(
      page.getByRole("navigation", { name: "Settings" }),
    ).toBeVisible();
    await page.getByTestId("settings-row-notifications").tap();
    await expect(page.getByTestId("notifications-pane")).toBeVisible();
    await expect(
      page.getByRole("navigation", { name: "Settings" }),
    ).toBeHidden();
  });
});

test.describe("reduced motion", () => {
  test.use({ viewport: { width: 1440, height: 900 }, reducedMotion: "reduce" });

  test("the switch and its row do not animate", async ({ page }) => {
    await signIn(page);
    await page.goto("/dashboard/settings/notifications");
    const property = await page
      .getByRole("switch", { name: "Likes" })
      .evaluate((el) => getComputedStyle(el).transitionProperty);
    expect(property).toBe("none");
    const row = await page
      .getByRole("switch", { name: "Likes" })
      .locator("xpath=ancestor::*[contains(@class,'min-h-14')][1]")
      .evaluate((el) => getComputedStyle(el).transitionProperty);
    expect(row).toBe("none");
  });
});
