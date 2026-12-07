// The money pages are designed for the screen they are on [7 Dec 2026]:
// "it's like you didn't take time to really design the platform for each
// screen size". The ads console, the receipts and the money panes of
// Settings fail here when, from 744, a title is not left at its content
// edge, the ads manager is not a list beside the open campaign from 880
// (or the list is not alone under 880), the receipts are not a table from
// 1024, a payment's pay box is not beside its summary from 1024, a money
// pane keeps its back arrow beside the Settings list, or a money form runs
// wider than reading width. Under 744 the phone header (title centred)
// stands. The page frame itself is locked in desktop-scaffold.spec.ts.
import { expect, test, type Page } from "@playwright/test";

const DESIGNER = "amara.designs";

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

const box = async (page: Page, selector: string) => {
  const b = await page.locator(selector).first().boundingBox();
  if (!b) throw new Error(`no box for ${selector}`);
  return b;
};

const contentLeft = async (page: Page) =>
  (await box(page, "[data-page-content]")).x;

test.describe("ads manager", () => {
  for (const width of [1440, 1280, 1024, 880] as const) {
    test(`${width}: the list sits beside the open campaign`, async ({
      page,
    }) => {
      await page.setViewportSize({ width, height: 900 });
      await signIn(page, DESIGNER);
      await page.goto("/dashboard/ads");
      await expect(page.getByTestId("campaign-detail")).toHaveAttribute(
        "data-state",
        "ready",
      );
      const left = await contentLeft(page);
      const arrow = await box(page, "[data-page-header] > a svg");
      expect(Math.abs(arrow.x - left)).toBeLessThanOrEqual(1);
      const list = await box(page, 'section[aria-label="Your campaigns"]');
      const detail = await box(page, 'section[aria-label="Campaign detail"]');
      const expected = width >= 1280 ? 400 : width >= 1024 ? 360 : 320;
      expect(Math.round(list.width)).toBe(expected);
      expect(Math.abs(list.x - left)).toBeLessThanOrEqual(1);
      expect(detail.x - (list.x + list.width)).toBeCloseTo(32, 0);
      // the pane's title sits at the pane's edge, with no back arrow
      const paneTitle = await box(page, "[data-testid=campaign-detail] h2");
      expect(Math.abs(paneTitle.x - detail.x)).toBeLessThanOrEqual(1);
      await expect(
        page
          .getByTestId("campaign-detail")
          .getByRole("link", { name: "Back to campaigns" }),
      ).toBeHidden();
      // the page is the viewport tall: New Campaign rests at the list's foot
      const doc = await page.evaluate(
        () => document.documentElement.scrollHeight - window.innerHeight,
      );
      expect(doc).toBeLessThanOrEqual(1);
    });
  }

  test("744: the list alone at the content width, the detail on its route", async ({
    page,
  }) => {
    await page.setViewportSize({ width: 744, height: 1133 });
    await signIn(page, DESIGNER);
    await page.goto("/dashboard/ads");
    const list = await box(page, 'section[aria-label="Your campaigns"]');
    const content = await box(page, "[data-page-content]");
    expect(Math.abs(list.width - content.width)).toBeLessThanOrEqual(1);
    await expect(
      page.locator('section[aria-label="Campaign detail"]'),
    ).toBeHidden();
    await page.goto("/dashboard/ads/camp-lace-kaftan");
    await expect(page.getByTestId("campaign-detail")).toHaveAttribute(
      "data-state",
      "ready",
    );
    const paneTitle = await box(page, "[data-testid=campaign-detail] h2");
    const back = await box(
      page,
      '[data-testid=campaign-detail] a[aria-label="Back to campaigns"]',
    );
    expect(back.x).toBeLessThan(paneTitle.x);
    expect(Math.abs(back.x + 8 - content.x)).toBeLessThanOrEqual(1);
  });
});

test.describe("console pages", () => {
  test("1440: the receipts are a table", async ({ page }) => {
    await page.setViewportSize({ width: 1440, height: 900 });
    await signIn(page, DESIGNER);
    await page.goto("/dashboard/ads/receipts");
    await expect(page.getByTestId("receipt-row").first()).toBeVisible();
    const content = await box(page, "[data-page-content]");
    const rows = page.getByTestId("receipt-row");
    const n = await rows.count();
    expect(n).toBeGreaterThan(2);
    const edges = new Set<number>();
    for (let i = 0; i < n; i++) {
      const r = await rows.nth(i).boundingBox();
      // each row spans the column edge to edge, its amount on one right edge
      expect(Math.abs(r!.x - content.x)).toBeLessThanOrEqual(1);
      expect(Math.abs(r!.width - content.width)).toBeLessThanOrEqual(1);
      const amount = await rows
        .nth(i)
        .locator("span.tnum.font-semibold")
        .boundingBox();
      edges.add(Math.round(amount!.x + amount!.width));
    }
    expect([...edges]).toHaveLength(1);
    await expect(page.getByText("Receipt", { exact: true })).toBeVisible();
  });

  for (const route of [
    "/dashboard/ads/camp-ankara-suit/review",
    "/dashboard/ads/camp-lace-kaftan/budget",
  ]) {
    test(`1280: ${route} keeps an aside beside the main column`, async ({
      page,
    }) => {
      await page.setViewportSize({ width: 1280, height: 900 });
      await signIn(page, DESIGNER);
      await page.goto(route);
      const main = await box(page, "[data-ads-main]");
      const aside = await box(page, "[data-ads-aside]");
      expect(aside.x).toBeGreaterThanOrEqual(main.x + main.width + 47);
      expect(Math.abs(aside.y - main.y)).toBeLessThanOrEqual(1);
      expect(Math.abs(main.x - (await contentLeft(page)))).toBeLessThanOrEqual(
        1,
      );
    });
  }

  test("393: the phone header stands, title centred, back on the left", async ({
    page,
  }) => {
    await page.setViewportSize({ width: 393, height: 852 });
    await signIn(page, DESIGNER);
    for (const route of [
      "/dashboard/ads",
      "/dashboard/ads/receipts",
      "/dashboard/ads/camp-ankara-suit/review",
      "/dashboard/ads/new/creative",
    ]) {
      await page.goto(route);
      const h1 = await box(page, "[data-page-header] h1");
      expect(Math.abs(h1.x + h1.width / 2 - 393 / 2), route).toBeLessThan(2);
      const back = await box(page, "[data-page-header] a");
      expect(back.x, route).toBeLessThan(40);
    }
  });

  test("1440: a new campaign's step rail sits left of the step", async ({
    page,
  }) => {
    await page.setViewportSize({ width: 1440, height: 900 });
    await signIn(page, DESIGNER);
    await page.goto("/dashboard/ads/new/creative");
    const left = await contentLeft(page);
    const rail = await box(page, 'nav[aria-label="New campaign steps"]');
    const arrow = await box(page, "[data-page-header] > a svg");
    expect(Math.abs(rail.x - left)).toBeLessThanOrEqual(1);
    expect(Math.abs(arrow.x - left)).toBeLessThanOrEqual(1);
    const bars = await box(page, "text=Step 1 of 4 · Creative");
    expect(bars.x).toBeGreaterThan(rail.x + rail.width + 40);
  });
});

test.describe("money panes in Settings", () => {
  for (const [route, actor] of [
    ["/dashboard/earnings", DESIGNER],
    ["/dashboard/settings/payout", DESIGNER],
    ["/dashboard/settings/designer", undefined],
  ] as const) {
    test(`${route}: the title sits left, the back arrow only alone`, async ({
      page,
    }) => {
      await page.setViewportSize({ width: 1280, height: 900 });
      await signIn(page, actor);
      await page.goto(route);
      const header = page.locator("[data-pane-header]");
      await expect(header.locator("h1")).toBeVisible();
      await expect(header.getByRole("button", { name: "Back" })).toBeHidden();
      const h = await header.boundingBox();
      const t = await header.locator("h1").boundingBox();
      expect(t!.x - h!.x).toBeCloseTo(16, 0);
      const form = page.locator("form");
      if (await form.count()) {
        expect((await form.boundingBox())!.width).toBeLessThanOrEqual(528);
      }
      await page.setViewportSize({ width: 834, height: 1194 });
      await expect(header.getByRole("button", { name: "Back" })).toBeVisible();
      const back = await header
        .getByRole("button", { name: "Back" })
        .boundingBox();
      const title = await header.locator("h1").boundingBox();
      expect(back!.x + back!.width).toBeLessThanOrEqual(title!.x);
      await page.setViewportSize({ width: 393, height: 852 });
      const phone = await header.locator("h1").boundingBox();
      expect(Math.abs(phone!.x + phone!.width / 2 - 393 / 2)).toBeLessThan(2);
    });
  }
});
