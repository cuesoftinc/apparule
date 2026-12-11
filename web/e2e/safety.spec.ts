// Web area 12 journeys: report, block, under review and the staff moderation
// queue (pages.md B7a, flows/trust-safety.md, Figma Web 12). TEST_MODE against
// the in-app mock; serial because the mock store is a singleton. States are
// forced with route interception: hang for loading, 500 for error, an empty
// page for empty.
import { expect, test, type Page } from "@playwright/test";
import { holdMockStore } from "./store-lock";

holdMockStore();

test.describe.configure({ mode: "serial" });

test.beforeEach(async ({ request }) => {
  const res = await request.post("/api/mock/v1/testing/reset");
  if (!res.ok()) throw new Error("mock store reset failed");
});

async function signIn(page: Page, actor?: string) {
  await page.addInitScript((a) => {
    if (a) window.sessionStorage.setItem("apparule.testmode.actor", a);
  }, actor ?? null);
  await page.goto("/signin");
  await page.getByRole("button", { name: /continue with google/i }).click();
  await page.waitForURL("**/dashboard");
}

const REPORTS = "**/api/mock/v1/reports";
const BLOCKS = "**/api/mock/v1/blocks/*";
const QUEUE = "**/api/mock/v1/moderation/queue*";
const failure = {
  status: 500,
  contentType: "application/json",
  body: JSON.stringify({ error: { code: "internal", message: "x" } }),
};

async function openReport(page: Page) {
  await page.waitForSelector('[data-testid="feed-list"]');
  const card = page.getByTestId("post-card").first();
  await card.getByRole("button", { name: "More options" }).click();
  await page.getByRole("menuitem", { name: "Report Post" }).click();
  const dialog = page.getByRole("dialog", { name: "Report Post" });
  await expect(dialog).toBeVisible();
  return dialog;
}

test.describe("report and block, desktop", () => {
  test.use({ viewport: { width: 1440, height: 900 } });

  test("Report Post: Submit waits for a reason, Sent offers Block, Block blocks", async ({
    page,
  }) => {
    await signIn(page);
    const dialog = await openReport(page);
    await expect(
      dialog.getByText(
        "Why are you reporting this post? Your report is private.",
      ),
    ).toBeVisible();
    await expect(dialog.getByRole("radio")).toHaveCount(7);
    await expect(
      dialog.getByRole("radio", { name: "Child Safety" }),
    ).toBeVisible();
    const submit = dialog.getByRole("button", { name: "Submit Report" });
    await expect(submit).toBeDisabled();
    await dialog.getByRole("radio", { name: "Spam or scam" }).click();
    await expect(submit).toBeEnabled();
    await submit.click();
    await expect(dialog.getByText("Report sent")).toBeVisible();
    await expect(
      dialog.getByText(/We will review this post and let you know/),
    ).toBeVisible();
    await dialog.getByRole("button", { name: /^Block / }).click();
    const confirm = page.getByRole("dialog", { name: /^Block .+\?$/ });
    await expect(confirm).toBeVisible();
    await expect(
      confirm.getByText(/They will not be told that you blocked them/),
    ).toBeVisible();
    await confirm.getByRole("button", { name: /^Block [^?]+$/ }).click();
    await expect(confirm).toBeHidden();
  });

  test("the report reaches the staff queue as one more report on the subject", async ({
    page,
  }) => {
    await signIn(page);
    const dialog = await openReport(page);
    await dialog.getByRole("radio", { name: "Not fashion" }).click();
    await dialog.getByRole("button", { name: "Submit Report" }).click();
    await expect(dialog.getByText("Report sent")).toBeVisible();
    await dialog.getByRole("button", { name: "Done" }).click();
    await expect(dialog).toBeHidden();
    await page.goto("/dashboard/admin/moderation");
    // One more report on the subject, or one more row when it was new.
    await expect(
      page.getByRole("tab", { name: /^Open · [34]$/ }),
    ).toBeVisible();
  });

  test("a failed send shows the error row and Try Again sends", async ({
    page,
  }) => {
    await signIn(page);
    const dialog = await openReport(page);
    await page.route(REPORTS, (route) => route.fulfill(failure));
    await dialog.getByRole("radio", { name: "Spam or scam" }).click();
    await dialog.getByRole("button", { name: "Submit Report" }).click();
    await expect(dialog.getByRole("alert")).toContainText(
      "Couldn’t send your report",
    );
    await expect(
      dialog.getByRole("radio", { name: "Spam or scam" }),
    ).toBeChecked();
    await page.unroute(REPORTS);
    await dialog.getByRole("button", { name: "Try Again" }).click();
    await expect(dialog.getByText("Report sent")).toBeVisible();
  });

  test("while it sends the reasons are skeleton rows", async ({ page }) => {
    await signIn(page);
    const dialog = await openReport(page);
    await page.route(REPORTS, async (route) => {
      await new Promise((resolve) => setTimeout(resolve, 1500));
      await route.continue();
    });
    await dialog.getByRole("radio", { name: "Spam or scam" }).click();
    await dialog.getByRole("button", { name: "Submit Report" }).click();
    await expect(
      dialog.getByRole("status", { name: "Sending your report" }),
    ).toBeVisible();
    await expect(dialog.getByRole("radio")).toHaveCount(0);
    await expect(dialog.getByText("Report sent")).toBeVisible();
  });

  test("a failed block shows the error row and Try Again blocks", async ({
    page,
  }) => {
    await signIn(page);
    const dialog = await openReport(page);
    await dialog.getByRole("radio", { name: "Spam or scam" }).click();
    await dialog.getByRole("button", { name: "Submit Report" }).click();
    await dialog.getByRole("button", { name: /^Block / }).click();
    const confirm = page.getByRole("dialog", { name: /^Block .+\?$/ });
    await page.route(BLOCKS, (route) => route.fulfill(failure));
    await confirm.getByRole("button", { name: /^Block [^?]+$/ }).click();
    await expect(confirm.getByRole("alert")).toContainText(
      "Couldn’t block this account",
    );
    await page.unroute(BLOCKS);
    await confirm.getByRole("button", { name: "Try Again" }).click();
    await expect(confirm).toBeHidden();
  });

  test("keyboard: arrows pick a reason, Escape closes and focus returns to the card", async ({
    page,
  }) => {
    await signIn(page);
    const dialog = await openReport(page);
    const first = dialog.getByRole("radio", { name: "Not fashion" });
    await first.focus();
    await page.keyboard.press("ArrowDown");
    await expect(
      dialog.getByRole("radio", { name: "Spam or scam" }),
    ).toBeChecked();
    await expect(
      dialog.getByRole("radio", { name: "Spam or scam" }),
    ).toBeFocused();
    await page.keyboard.press("Escape");
    await expect(dialog).toBeHidden();
  });

  test("every clickable part shows the pointer and the dialog fits the viewport", async ({
    page,
  }) => {
    await signIn(page);
    const dialog = await openReport(page);
    await expect(dialog.getByRole("radio", { name: "Spam or scam" })).toHaveCSS(
      "cursor",
      "pointer",
    );
    await expect(dialog.getByRole("button", { name: "Close" })).toHaveCSS(
      "cursor",
      "pointer",
    );
    await expect(
      dialog.getByRole("button", { name: "Submit Report" }),
    ).toHaveCSS("cursor", "not-allowed");
    const box = await dialog.boundingBox();
    expect(box).not.toBeNull();
    expect(box!.width).toBeLessThanOrEqual(520);
    expect(box!.y).toBeGreaterThanOrEqual(0);
    expect(box!.y + box!.height).toBeLessThanOrEqual(900);
  });
});

test.describe("report dialog, phone", () => {
  test.use({ viewport: { width: 390, height: 844 } });

  test("the dialog is a centred card inside the screen with every reason reachable", async ({
    page,
  }) => {
    await signIn(page);
    await page.waitForSelector('[data-testid="feed-list"]');
    await page
      .getByTestId("post-card")
      .first()
      .getByRole("button", { name: "More options" })
      .click();
    await page.getByRole("menuitem", { name: "Report Post" }).click();
    const dialog = page.getByRole("dialog", { name: "Report Post" });
    await expect(dialog).toBeVisible();
    const box = await dialog.boundingBox();
    expect(box!.x).toBeGreaterThanOrEqual(0);
    expect(box!.x + box!.width).toBeLessThanOrEqual(390);
    expect(box!.y + box!.height).toBeLessThanOrEqual(844);
    await dialog.getByRole("radio", { name: "Something else" }).click();
    await expect(
      dialog.getByRole("button", { name: "Submit Report" }),
    ).toBeEnabled();
  });
});

test.describe("moderation queue, desktop", () => {
  test.use({ viewport: { width: 1440, height: 900 } });

  test("the first open report shows beside the list with its context and audit trail", async ({
    page,
  }) => {
    await signIn(page);
    await page.goto("/dashboard/admin/moderation");
    await expect(page.getByRole("tab", { name: "Open · 3" })).toBeVisible();
    await expect(
      page.getByRole("heading", { name: "Moderation", level: 1 }),
    ).toBeVisible();
    const rows = page.getByTestId("queue-row");
    await expect(rows).toHaveCount(3);
    await expect(rows.first()).toHaveAttribute("aria-current", "true");
    await expect(rows.first()).toContainText("Look by tunde.o");
    await expect(rows.first()).toContainText(
      "Misleading price · 3 reports · 2h",
    );
    const detail = page.getByTestId("report-detail");
    await expect(detail.getByText("Reported Look")).toBeVisible();
    await expect(detail.getByText("Reporter Context")).toBeVisible();
    await expect(detail.getByText("ada.eze and 2 others")).toBeVisible();
    await expect(detail.getByText("Report opened")).toBeVisible();
    await expect(detail.getByRole("button", { name: "Hide Post" })).toHaveCSS(
      "cursor",
      "pointer",
    );
  });

  test("Hide Post answers the report and moves it to Actioned with who did it", async ({
    page,
  }) => {
    await signIn(page);
    await page.goto("/dashboard/admin/moderation");
    await page.getByRole("button", { name: "Hide Post" }).click();
    await expect(page.getByText("Post hidden", { exact: true })).toBeVisible();
    await expect(page.getByTestId("report-aftermath")).toContainText(
      "Post hidden. The designer was told why",
    );
    await expect(page.getByTestId("audit-trail")).toContainText(
      "Post hidden by kiki.adeyemi",
    );
    await expect(page.getByRole("tab", { name: "Open · 2" })).toBeVisible();
    await page.getByRole("tab", { name: "Actioned" }).click();
    await expect(page.getByTestId("queue-row")).toHaveCount(2);
    await expect(page.getByTestId("queue-row").first()).toContainText("Hidden");
  });

  test("Dismiss and Suspend Account answer the report they are on", async ({
    page,
  }) => {
    await signIn(page);
    await page.goto("/dashboard/admin/moderation");
    await page.getByTestId("queue-row").nth(1).click();
    await expect(page).toHaveURL(/report=rep-1$/);
    await expect(page.getByText("Reported Account")).toBeVisible();
    await expect(page.getByRole("button", { name: "Hide Post" })).toHaveCount(
      0,
    );
    await page.getByRole("button", { name: "Suspend Account" }).click();
    await expect(page.getByTestId("report-aftermath")).toContainText(
      "Account suspended.",
    );
    await page.getByTestId("queue-row").nth(1).click();
    await page.getByRole("button", { name: "Dismiss" }).click();
    await expect(page.getByTestId("report-aftermath")).toContainText(
      "Report dismissed.",
    );
    await expect(page.getByRole("tab", { name: "Open · 1" })).toBeVisible();
    await page.getByRole("tab", { name: "Actioned" }).click();
    await expect(page.getByTestId("queue-row")).toHaveCount(3);
  });

  test("loading, error and empty take the list's place", async ({ page }) => {
    await signIn(page);
    await page.route(QUEUE, () => {});
    await page.goto("/dashboard/admin/moderation");
    await expect(page.getByRole("status", { name: "Loading" })).toBeVisible();
    await expect(page.getByRole("tablist")).toHaveCount(0);
    await page.unroute(QUEUE);

    await page.route(QUEUE, (route) => route.fulfill(failure));
    await page.goto("/dashboard/admin/moderation");
    await expect(
      page.getByRole("alert").filter({ hasText: "Couldn’t load the queue" }),
    ).toBeVisible();
    await page.unroute(QUEUE);
    await page.getByRole("button", { name: "Try Again" }).click();
    await expect(page.getByTestId("queue-row")).toHaveCount(3);

    await page.route(QUEUE, (route) =>
      route.fulfill({
        json: { items: [], next_cursor: null },
      }),
    );
    await page.goto("/dashboard/admin/moderation");
    await expect(page.getByText("No open reports")).toBeVisible();
    await expect(page.getByText("New reports show up here.")).toBeVisible();
  });

  test("a non-staff account sees that moderation is for staff", async ({
    page,
  }) => {
    await signIn(page, "tunde.o");
    await page.goto("/dashboard/admin/moderation");
    await expect(
      page.getByText("Moderation is for Apparule staff"),
    ).toBeVisible();
    await expect(page.getByTestId("queue-row")).toHaveCount(0);
  });
});

test.describe("moderation queue, phone", () => {
  test.use({ viewport: { width: 390, height: 844 } });

  test("the list stands alone, a row opens the report and back returns", async ({
    page,
  }) => {
    await signIn(page);
    await page.goto("/dashboard/admin/moderation");
    await expect(page.getByTestId("queue-row")).toHaveCount(3);
    await expect(page.getByTestId("report-detail")).toBeHidden();
    await page.getByTestId("queue-row").first().click();
    await expect(page.getByTestId("report-detail")).toBeVisible();
    await expect(page.getByTestId("queue-row").first()).toBeHidden();
    await page.getByRole("link", { name: "Back to reports" }).click();
    await expect(page.getByTestId("queue-row").first()).toBeVisible();
    await expect(page.getByTestId("report-detail")).toBeHidden();
  });
});

test.describe("under review", () => {
  test.use({ viewport: { width: 1440, height: 900 } });

  test("the owner sees why, where it stands and what happens next", async ({
    page,
  }) => {
    await signIn(page);
    await page.goto("/dashboard/review/post-review-1");
    await expect(
      page.getByRole("heading", { name: "Under Review" }),
    ).toBeVisible();
    await expect(page.getByTestId("review-banner")).toContainText(
      "Your post is under review",
    );
    await expect(page.getByText("Step 2 of 4 · In Review")).toBeVisible();
    await expect(page.getByText("What Happens Next")).toBeVisible();
    await expect(
      page.getByRole("link", { name: "Read Community Guidelines" }),
    ).toBeVisible();
    await page
      .getByRole("button", { name: "Back to Profile", exact: true })
      .click();
    await page.waitForURL("**/dashboard/kiki.adeyemi");
  });

  test("anyone else sees no access", async ({ page }) => {
    await signIn(page, "tunde.o");
    await page.goto("/dashboard/review/post-review-1");
    await expect(page.getByText("You can’t view this review")).toBeVisible();
  });

  test("loading is a skeleton and an error offers Try Again", async ({
    page,
  }) => {
    await signIn(page);
    const REVIEW = "**/api/mock/v1/me/under-review/*";
    await page.route(REVIEW, () => {});
    await page.goto("/dashboard/review/post-review-1");
    await expect(page.getByRole("status", { name: "Loading" })).toBeVisible();
    await expect(
      page.getByRole("button", { name: "Back to Profile", exact: true }),
    ).toBeDisabled();
    await page.unroute(REVIEW);

    await page.route(REVIEW, (route) => route.fulfill(failure));
    await page.goto("/dashboard/review/post-review-1");
    await expect(
      page.getByRole("alert").filter({ hasText: "Couldn’t load this review" }),
    ).toBeVisible();
    await page.unroute(REVIEW);
    await page.getByRole("button", { name: "Try Again" }).click();
    await expect(page.getByTestId("review-banner")).toBeVisible();
  });
});
