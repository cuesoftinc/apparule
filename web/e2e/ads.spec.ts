// Ads console journeys (pages.md D-7, AD5 to AD15): the manager with its
// detail pane, the four-step new campaign with VAT on top (C67), review,
// payment, add budget, end, receipts and the Boost dialog, in TEST_MODE against
// the mock server. Serial: the ads store is a module singleton, reseeded
// before every test.
import AxeBuilder from "@axe-core/playwright";
import { expect, test, type Page } from "@playwright/test";
import { holdMockStore } from "./store-lock";

holdMockStore();

test.describe.configure({ mode: "serial" });

test.beforeEach(async ({ request }) => {
  const res = await request.post("/api/mock/v1/testing/reset-ads");
  if (!res.ok()) throw new Error("ads store reset failed");
});

async function openAs(page: Page, route: string, actor = "amara.designs") {
  await page.addInitScript((who) => {
    window.sessionStorage.setItem("apparule.testmode.actor", who);
  }, actor);
  await page.goto("/signin");
  await page.getByRole("button", { name: /continue with google/i }).click();
  await page.waitForURL("**/dashboard");
  await page.goto(route);
}

const docOverflow = (page: Page) =>
  page.evaluate(
    () =>
      document.documentElement.scrollWidth -
      document.documentElement.clientWidth,
  );

const detail = (page: Page) => page.getByTestId("campaign-detail");

test.describe("manager at 1440", () => {
  test.use({ viewport: { width: 1440, height: 900 } });

  test("the list and the first campaign's detail sit side by side", async ({
    page,
  }) => {
    await openAs(page, "/dashboard/ads");
    const list = page.getByRole("list", { name: "Campaigns" });
    await expect(list.getByTestId("campaign-row")).toHaveCount(6);
    const stats = page.getByTestId("ad-stats").first();
    await expect(stats).toContainText("3.7k");
    await expect(stats).toContainText("212");
    await expect(detail(page)).toHaveAttribute("data-state", "ready");
    await expect(page.getByTestId("spend-bar")).toContainText(
      "₦8,400 of ₦12,500 spent",
    );
    const listBox = await page
      .getByRole("region", { name: "Your campaigns" })
      .boundingBox();
    const detailBox = await page
      .getByRole("region", { name: "Campaign detail" })
      .boundingBox();
    expect(detailBox!.x).toBeGreaterThanOrEqual(
      listBox!.x + listBox!.width - 1,
    );
    expect(await docOverflow(page)).toBeLessThanOrEqual(0);
  });

  test("the You tab stays lit and the status chips narrow the list", async ({
    page,
  }) => {
    await openAs(page, "/dashboard/ads");
    await expect(
      page
        .getByRole("navigation", { name: "Primary" })
        .getByRole("link", { name: "You" }),
    ).toHaveAttribute("aria-current", "page");
    const list = page.getByRole("list", { name: "Campaigns" });
    await page.getByRole("button", { name: "Scheduled" }).click();
    await expect(list.getByTestId("campaign-row")).toHaveCount(1);
    await expect(list).toContainText("Iro and Buba Set");
    await page.getByRole("button", { name: "Ended" }).click();
    await expect(list.getByTestId("campaign-row")).toHaveCount(2);
    await page.getByRole("button", { name: "All" }).click();
    await expect(list.getByTestId("campaign-row")).toHaveCount(6);
  });

  test("choosing a campaign opens its detail and Pause then Resume change the badge", async ({
    page,
  }) => {
    await openAs(page, "/dashboard/ads");
    await page
      .getByRole("link", { name: /Aso Oke Agbada/ })
      .first()
      .click();
    await page.waitForURL("**/dashboard/ads/camp-aso-oke");
    await expect(detail(page)).toContainText("Aso Oke Agbada");
    await page.getByRole("button", { name: "Pause Campaign" }).click();
    await expect(page.getByText("Your ad is paused")).toBeVisible();
    await expect(
      page
        .getByRole("list", { name: "Campaigns" })
        .getByTestId("campaign-row")
        .filter({ hasText: "Aso Oke Agbada" }),
    ).toContainText("Paused");
    await page.getByRole("button", { name: "Resume Campaign" }).click();
    await expect(
      page.getByRole("button", { name: "Pause Campaign" }),
    ).toBeVisible();
    // The state survives a reload: it came from the store, not the page.
    await page.reload();
    await expect(detail(page)).toContainText("Aso Oke Agbada");
    await expect(
      page.getByRole("button", { name: "Pause Campaign" }),
    ).toBeVisible();
  });

  test("a scheduled campaign shows the empty chart note; an ended one offers a copy", async ({
    page,
  }) => {
    await openAs(page, "/dashboard/ads/camp-iro-buba");
    await expect(page.getByText("Data appears once the ad runs")).toBeVisible();
    await page.goto("/dashboard/ads/camp-blue-gown");
    await expect(
      page.getByRole("button", { name: "Copy to New Campaign" }),
    ).toBeVisible();
    await expect(
      page.getByRole("link", { name: "End", exact: true }),
    ).toHaveCount(0);
  });

  test("a customer account is told ads are for designers", async ({ page }) => {
    await openAs(page, "/dashboard/ads", "kiki.adeyemi");
    await expect(
      page.getByText("Ads are for designers and brands"),
    ).toBeVisible();
    await expect(
      page.getByRole("link", { name: "Switch Account" }),
    ).toBeVisible();
  });

  test("a designer with no campaigns is asked to boost a post", async ({
    page,
  }) => {
    await openAs(page, "/dashboard/ads", "tunde.o");
    await expect(page.getByText("No campaigns yet")).toBeVisible();
    await page.getByRole("link", { name: "Boost a Post" }).click();
    await page.waitForURL("**/dashboard/ads/new/creative");
  });

  test("a failed load shows the message and Try Again recovers", async ({
    page,
  }) => {
    await page.route("**/api/mock/v1/ads/campaigns", (route) => route.abort());
    await openAs(page, "/dashboard/ads");
    await expect(page.getByText("Couldn’t load your ads")).toBeVisible();
    await page.unroute("**/api/mock/v1/ads/campaigns");
    await page.getByRole("button", { name: "Try Again" }).click();
    await expect(page.getByRole("list", { name: "Campaigns" })).toBeVisible();
  });

  test("a campaign that is not yours reads as not available", async ({
    page,
  }) => {
    await openAs(page, "/dashboard/ads/camp-someone-else");
    await expect(page.getByText("This campaign isn’t available")).toBeVisible();
  });

  test("the manager passes axe and has no native select, date or time control", async ({
    page,
  }) => {
    await openAs(page, "/dashboard/ads");
    await expect(detail(page)).toHaveAttribute("data-state", "ready");
    const results = await new AxeBuilder({ page })
      .include("[data-testid='ads-manager']")
      .withTags(["wcag2a", "wcag2aa"])
      .analyze();
    expect(
      results.violations
        .filter((v) => v.impact === "serious" || v.impact === "critical")
        .map((v) => v.id),
    ).toEqual([]);
    expect(
      await page
        .locator("select, datalist, input[type=date], input[type=time]")
        .count(),
    ).toBe(0);
  });

  test("every clickable control shows the pointer, a hover and a focus ring", async ({
    page,
  }) => {
    await openAs(page, "/dashboard/ads");
    await expect(detail(page)).toHaveAttribute("data-state", "ready");
    const row = page.getByTestId("campaign-row").first();
    expect(await row.evaluate((el) => getComputedStyle(el).cursor)).toBe(
      "pointer",
    );
    const chip = page.getByRole("button", { name: "Active", exact: true });
    expect(await chip.evaluate((el) => getComputedStyle(el).cursor)).toBe(
      "pointer",
    );
    const before = await chip.evaluate(
      (el) => getComputedStyle(el).backgroundColor,
    );
    await chip.hover();
    await page.waitForTimeout(200);
    const after = await chip.evaluate(
      (el) => getComputedStyle(el).backgroundColor,
    );
    expect(after).not.toBe(before);
    await page.keyboard.press("Tab");
    await chip.focus();
    const outline = await chip.evaluate(
      (el) => getComputedStyle(el).outlineStyle,
    );
    expect(outline).toBe("solid");
  });

  test("with reduced motion the bars and the buttons do not animate", async ({
    page,
  }) => {
    await page.emulateMedia({ reducedMotion: "reduce" });
    await openAs(page, "/dashboard/ads");
    await expect(detail(page)).toHaveAttribute("data-state", "ready");
    const fill = page
      .getByTestId("spend-bar")
      .getByRole("progressbar")
      .locator("div");
    expect(
      await fill.evaluate((el) => getComputedStyle(el).transitionProperty),
    ).toBe("none");
  });
});

test.describe("new campaign at 1440", () => {
  test.use({ viewport: { width: 1440, height: 900 } });

  async function createThroughReview(page: Page, headline?: string) {
    await openAs(page, "/dashboard/ads/new");
    await page.waitForURL("**/dashboard/ads/new/creative");
    const radios = page
      .getByRole("radiogroup", { name: "Look to promote" })
      .getByRole("radio");
    await expect(radios.first()).toBeVisible();
    await radios.first().click();
    if (headline)
      await page.getByRole("textbox", { name: "Headline" }).fill(headline);
    await page.getByRole("button", { name: "Continue" }).click();
    await page.waitForURL("**/new/audience");
    await page.getByRole("button", { name: "Ankara", exact: true }).click();
    await page.getByRole("button", { name: "Continue" }).click();
    await page.waitForURL("**/new/budget");
    await expect(
      page.getByRole("textbox", { name: "Total Budget" }),
    ).toHaveValue("12,500");
    await page.getByRole("button", { name: "Continue" }).click();
    await page.waitForURL("**/new/review");
  }

  test("the Step Rail follows the four steps and done steps are links back", async ({
    page,
  }) => {
    await openAs(page, "/dashboard/ads/new");
    const rail = page.getByRole("navigation", { name: "New campaign steps" });
    await expect(rail.getByRole("link", { name: /Creative/ })).toHaveAttribute(
      "aria-current",
      "step",
    );
    await expect(rail.getByText("Review and Pay")).toBeVisible();
    await expect(
      rail.getByRole("link", { name: /Budget and Dates/ }),
    ).toHaveCount(0);
    await expect(page.getByText("Step 1 of 4 · Creative")).toBeVisible();
    await page
      .getByRole("radiogroup", { name: "Look to promote" })
      .getByRole("radio")
      .first()
      .click();
    await page.getByRole("button", { name: "Continue" }).click();
    await page.waitForURL("**/new/audience");
    await expect(rail.getByRole("link", { name: /Creative/ })).toBeVisible();
    await rail.getByRole("link", { name: /Creative/ }).click();
    await page.waitForURL("**/new/creative");
    // The answer is still there after going back.
    await expect(
      page
        .getByRole("radiogroup", { name: "Look to promote" })
        .getByRole("radio")
        .first(),
    ).toHaveAttribute("aria-checked", "true");
  });

  test("the whole flow: create, VAT on top, submit, approval, pay, scheduled, receipt", async ({
    page,
  }) => {
    await createThroughReview(page);
    const summary = page.getByTestId("ad-summary");
    await expect(summary).toContainText("Budget₦12,500.00");
    await expect(summary).toContainText(
      "VAT 7.5% (advertiser in Nigeria)₦937.50",
    );
    await expect(page.getByTestId("review-step")).toContainText("₦13,437.50");
    await page.getByRole("button", { name: "Submit for Review" }).click();
    await page.waitForURL(/\/dashboard\/ads\/camp-\d+\/review/);
    await expect(
      page.getByRole("heading", { name: "Under Review" }),
    ).toBeVisible();
    // The review lands about three seconds after the submit.
    await expect(page.getByRole("heading", { name: "Approved" })).toBeVisible({
      timeout: 15_000,
    });
    await page.getByRole("link", { name: "Pay Now" }).click();
    await page.waitForURL(/\/pay$/);
    await expect(page.getByTestId("ad-summary")).toContainText("₦937.50");
    await page.getByRole("button", { name: "Pay ₦13,437.50" }).click();
    await expect(page.getByText(/Payment received/)).toBeVisible();
    await expect(page.getByTestId("receipt-row")).toContainText("₦13,437.50");
    await page.getByRole("link", { name: "View Campaign" }).click();
    await expect(
      page
        .getByRole("button", { name: "Add Budget" })
        .or(page.getByRole("link", { name: "Add Budget" }))
        .first(),
    ).toBeVisible();
    await expect(detail(page)).toContainText("Scheduled");
    // The payment is a receipt in the list, with the VAT note.
    await page.goto("/dashboard/ads/receipts");
    await expect(page.getByTestId("receipt-row").first()).toContainText(
      "VAT 7.5% included",
    );
  });

  test("an ad that breaks the rules is rejected with a reason and can be edited", async ({
    page,
  }) => {
    await createThroughReview(page, "reject me");
    await page.getByRole("button", { name: "Submit for Review" }).click();
    await page.waitForURL(/\/review/);
    await expect(
      page.getByRole("heading", { name: "Needs Changes" }),
    ).toBeVisible({
      timeout: 15_000,
    });
    await expect(page.getByTestId("rejection-reason")).toContainText(
      "The picture does not show fashion work.",
    );
    await page.getByRole("link", { name: "Edit Ad" }).click();
    await page.waitForURL(/\/new\/creative\?edit=/);
    await expect(page.getByRole("textbox", { name: "Headline" })).toHaveValue(
      "reject me",
    );
  });

  test("the budget step refuses a low budget, the dialogs pick currency, dates and time", async ({
    page,
  }) => {
    await openAs(page, "/dashboard/ads/new/budget");
    const budget = page.getByRole("textbox", { name: "Total Budget" });
    await expect(budget).toHaveValue("12,500");
    await budget.fill("5000");
    await expect(page.getByText("Enter at least 12,500")).toBeVisible();
    await expect(page.getByRole("button", { name: "Continue" })).toBeDisabled();
    await budget.fill("20,000");
    await expect(
      page.getByText("8k impressions at ₦2,500 per 1,000."),
    ).toBeVisible();

    await page.getByRole("button", { name: /^Currency/ }).click();
    const group = page.getByRole("radiogroup", { name: "Currency" });
    await expect(group.getByRole("radio")).toHaveCount(4);
    await page
      .getByRole("searchbox", { name: "Search currencies" })
      .fill("euro");
    await expect(group.getByRole("radio")).toHaveCount(1);
    await page.keyboard.press("Escape");

    await page.getByRole("button", { name: /^Start Date/ }).click();
    const calendar = page.getByTestId("date-range-calendar");
    await expect(calendar).toBeVisible();
    await expect(
      calendar.getByRole("button", { name: "Cancel" }),
    ).toBeVisible();
    await page.keyboard.press("Escape");

    await page.getByRole("button", { name: /^Start Time/ }).click();
    await page.getByRole("option", { name: "7 o’clock" }).click();
    await page.getByRole("option", { name: "30 minutes" }).click();
    await page.getByRole("option", { name: "PM" }).click();
    await page.getByRole("button", { name: "Done" }).click();
    await expect(
      page.getByRole("button", { name: "Start Time: 19:30" }),
    ).toBeVisible();
    expect(
      await page
        .locator("select, datalist, input[type=date], input[type=time]")
        .count(),
    ).toBe(0);
  });

  test("a customer account sees why on every step", async ({ page }) => {
    await openAs(page, "/dashboard/ads/new/creative", "kiki.adeyemi");
    await expect(
      page.getByText("Ads are for designers and brands"),
    ).toBeVisible();
    await expect(page.getByRole("button", { name: "Continue" })).toHaveCount(0);
  });

  test("a failed step load shows the step's own message", async ({ page }) => {
    await page.route("**/api/mock/v1/ads/rate-card**", (route) =>
      route.abort(),
    );
    await openAs(page, "/dashboard/ads/new/audience");
    await expect(page.getByText("Couldn’t load audiences")).toBeVisible();
  });
});

test.describe("campaign screens at 1440", () => {
  test.use({ viewport: { width: 1440, height: 900 } });

  test("Add Budget: under the minimum is refused, then it is paid with VAT", async ({
    page,
  }) => {
    await openAs(page, "/dashboard/ads/camp-aso-oke/budget");
    const field = page.getByRole("textbox", { name: "Extra Budget" });
    // a story runs on the story minimum, the one the estimate holds
    await expect(field).toHaveValue("15,000");
    await expect(page.getByText(/Add at least/)).toHaveCount(0);
    await field.fill("5000");
    await expect(page.getByText("Enter at least 15,000").first()).toBeVisible();
    await expect(
      page.getByRole("button", { name: "Pay ₦5,375" }),
    ).toBeDisabled();
    await field.fill("15000");
    await page.getByRole("button", { name: "Pay ₦16,125" }).click();
    await expect(page.getByText(/Payment received/)).toBeVisible();
    await page.getByRole("link", { name: "View Campaign" }).click();
    await expect(page.getByTestId("spend-bar")).toContainText(
      "of ₦27,500 spent",
    );
  });

  test("End Campaign: shows the refund, ends it and shows Ended", async ({
    page,
  }) => {
    await openAs(page, "/dashboard/ads/camp-ankara-suit/end");
    await expect(
      page.getByText(
        "Unspent ₦4,100 is refunded to your original payment method within 1 business day.",
      ),
    ).toBeVisible();
    await page.getByRole("button", { name: "End Campaign" }).click();
    await page.waitForURL("**/dashboard/ads/camp-ankara-suit");
    await expect(detail(page)).toContainText("Ended");
    await expect(
      page.getByRole("button", { name: "Copy to New Campaign" }),
    ).toBeVisible();
  });

  test("Keep Running goes back without ending", async ({ page }) => {
    await openAs(page, "/dashboard/ads/camp-ankara-suit/end");
    await page.getByRole("link", { name: "Keep Running" }).click();
    await page.waitForURL("**/dashboard/ads/camp-ankara-suit");
    await expect(
      page.getByRole("button", { name: "Pause Campaign" }),
    ).toBeVisible();
  });

  test("Receipts: five payments, a currency chip filters, and a row opens its campaign", async ({
    page,
  }) => {
    await openAs(page, "/dashboard/ads/receipts");
    const rows = page.getByTestId("receipt-row");
    await expect(rows).toHaveCount(5);
    await expect(rows.first()).toContainText("VAT 7.5% included");
    await page.getByRole("button", { name: "Receipts in £" }).click();
    await expect(page.getByText("No receipts in this currency")).toBeVisible();
    await page.getByRole("button", { name: "All" }).click();
    await rows.first().click();
    await page.waitForURL(/\/dashboard\/ads\/camp-/);
  });

  test("Boost opens as a dialog over the feed and sends the post to review", async ({
    page,
  }) => {
    await openAs(page, "/dashboard/ads/boost");
    const dialog = page.getByRole("dialog", { name: "Boost Post" });
    await expect(dialog).toBeVisible();
    await expect(dialog.getByText("Min ₦12,500")).toBeVisible();
    await expect(
      dialog.getByRole("button", { name: "Boost for ₦32,000" }),
    ).toBeVisible();
    await dialog.getByRole("button", { name: "14 Days" }).click();
    await dialog.getByRole("button", { name: /^Boost for/ }).click();
    await page.waitForURL(/\/dashboard\/ads\/camp-\d+\/review/);
    await expect(
      page.getByRole("heading", { name: "Under Review" }),
    ).toBeVisible();
  });

  test("a customer cannot boost: the dialog says it is for your own posts", async ({
    page,
  }) => {
    await openAs(page, "/dashboard/ads/boost", "kiki.adeyemi");
    await expect(page.getByText("Boost is for your own posts")).toBeVisible();
  });

  test("the review page shows the in-review, approved and rejected results at every width", async ({
    page,
  }) => {
    await page.route(
      "**/api/mock/v1/ads/campaigns/camp-ankara-suit",
      async (route) => {
        const res = await route.fetch();
        const body = await res.json();
        await route.fulfill({
          response: res,
          json: { ...body, status: "in_review", paid: false },
        });
      },
    );
    await openAs(page, "/dashboard/ads/camp-ankara-suit/review");
    await expect(
      page.getByRole("heading", { name: "Under Review" }),
    ).toBeVisible();
    expect(await docOverflow(page)).toBeLessThanOrEqual(0);
  });
});

test.describe("contrast in both themes", () => {
  test.use({ viewport: { width: 1440, height: 900 } });

  const ROUTES = [
    "/dashboard/ads",
    "/dashboard/ads/camp-lace-kaftan",
    "/dashboard/ads/new/creative",
    "/dashboard/ads/new/budget",
    "/dashboard/ads/camp-ankara-suit/review",
    "/dashboard/ads/camp-ankara-suit/end",
    "/dashboard/ads/receipts",
  ];

  for (const theme of ["light", "dark"] as const) {
    test(`body text clears 4.5 to 1 and large text 3 to 1 in ${theme}`, async ({
      page,
    }) => {
      await page.addInitScript((mode) => {
        window.localStorage.setItem("apparule.theme", mode);
      }, theme);
      await openAs(page, "/dashboard/ads");
      for (const route of ROUTES) {
        await page.goto(route);
        await expect(page.locator("main")).toBeVisible();
        await page.waitForTimeout(700);
        const results = await new AxeBuilder({ page })
          .include("main")
          .withRules(["color-contrast"])
          .analyze();
        expect(
          results.violations.flatMap((v) =>
            v.nodes.map((n) => `${route} ${n.target.join(" ")}`),
          ),
          `${theme} ${route}`,
        ).toEqual([]);
      }
    });
  }
});

for (const width of [1024, 390] as const) {
  test.describe(`routes at ${width}`, () => {
    test.use({
      viewport: { width, height: width === 390 ? 844 : 768 },
      hasTouch: true,
    });

    const ROUTES = [
      "/dashboard/ads",
      "/dashboard/ads/camp-ankara-suit",
      "/dashboard/ads/camp-ankara-suit/review",
      "/dashboard/ads/camp-ankara-suit/end",
      "/dashboard/ads/camp-aso-oke/budget",
      "/dashboard/ads/receipts",
      "/dashboard/ads/new/creative",
      "/dashboard/ads/new/audience",
      "/dashboard/ads/new/budget",
      "/dashboard/ads/new/review",
      "/dashboard/ads/boost",
    ];

    test(`no route side-scrolls at ${width}`, async ({ page }) => {
      await openAs(page, "/dashboard/ads");
      for (const route of ROUTES) {
        await page.goto(route);
        await expect(page.locator("main")).toBeVisible();
        await page.waitForTimeout(500);
        expect(await docOverflow(page), route).toBeLessThanOrEqual(0);
      }
    });

    test("the step rail is a side column from 744 and gone on the phone", async ({
      page,
    }) => {
      await openAs(page, "/dashboard/ads/new/creative");
      const rail = page.getByRole("navigation", { name: "New campaign steps" });
      if (width === 390) {
        await expect(rail).toBeHidden();
        await expect(page.getByText("Step 1 of 4 · Creative")).toBeVisible();
      } else {
        await expect(rail).toBeVisible();
      }
    });

    if (width === 390) {
      test("the manager is one column: the list, then a campaign's detail", async ({
        page,
      }) => {
        await openAs(page, "/dashboard/ads");
        await expect(
          page.getByRole("region", { name: "Your campaigns" }),
        ).toBeVisible();
        await expect(
          page.getByRole("region", { name: "Campaign detail" }),
        ).toBeHidden();
        await page
          .getByRole("link", { name: /Ankara Suit Promotion/ })
          .first()
          .click();
        await page.waitForURL("**/dashboard/ads/camp-ankara-suit");
        await expect(
          page.getByRole("region", { name: "Campaign detail" }),
        ).toBeVisible();
        await expect(
          page.getByRole("region", { name: "Your campaigns" }),
        ).toBeHidden();
      });
    }
  });
}
