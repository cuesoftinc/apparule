// Dialogs centre in the dimmed room beside the nav rail [7 Dec 2026, review
// of the desktop pass]: Filters, Post Options and Request This Outfit sat
// 36 px left of that room's centre while only the post dialog was moved. At
// 1440 every dialog opened from the feed and Discover fails here when its
// centre is off the room's centre or it runs into the rail.
import { expect, test, type Locator, type Page } from "@playwright/test";

const width = 1440;
const height = 900;
const RAIL = 72;

async function signIn(page: Page) {
  await page.goto("/signin");
  await page.getByRole("button", { name: /continue with google/i }).click();
  await page.waitForURL("**/dashboard");
  await expect(page.getByTestId("post-card").first()).toBeVisible();
}

const DIALOGS: {
  name: string;
  open: (page: Page) => Promise<Locator>;
}[] = [
  {
    name: "Post Options",
    open: async (page) => {
      await page
        .getByTestId("post-card")
        .first()
        .getByRole("button", { name: "More options" })
        .click();
      return page.getByRole("dialog", { name: "Post Options" });
    },
  },
  {
    name: "Request This Outfit",
    open: async (page) => {
      await page
        .getByTestId("post-card")
        .first()
        .getByRole("button", { name: "Request this outfit" })
        .click();
      return page.getByRole("dialog", { name: "Request This Outfit" });
    },
  },
  {
    name: "Filters",
    open: async (page) => {
      await page.goto("/dashboard/explore");
      await expect(page.getByTestId("looks-grid")).toBeVisible();
      await page.getByRole("button", { name: "Filters" }).click();
      return page.getByRole("dialog", { name: "Filters" });
    },
  },
  {
    name: "Post",
    open: async (page) => {
      await page.goto("/dashboard/explore");
      await expect(page.getByTestId("looks-grid")).toBeVisible();
      await page.getByTestId("looks-grid").getByRole("button").first().click();
      return page.getByTestId("post-dialog");
    },
  },
];

test.describe(`${width}`, () => {
  for (const dialog of DIALOGS) {
    test(`${width} ${dialog.name}: centred in the room beside the rail`, async ({
      page,
    }) => {
      await page.setViewportSize({ width, height });
      await signIn(page);
      const el = await dialog.open(page);
      await expect(el).toBeVisible();
      await page.waitForTimeout(400);
      const box = (await el.boundingBox())!;
      const room = (RAIL + width) / 2;
      expect(Math.abs(box.x + box.width / 2 - room)).toBeLessThanOrEqual(1);
      expect(Math.abs(box.y + box.height / 2 - height / 2)).toBeLessThan(2);
      expect(box.x).toBeGreaterThanOrEqual(RAIL + 24);
    });
  }
});

test("the check fails a dialog centred on the window", async ({ page }) => {
  await page.setViewportSize({ width: 1280, height: 900 });
  await signIn(page);
  const el = await DIALOGS[0]!.open(page);
  await expect(el).toBeVisible();
  // put the window's centre back, as before the fix
  await page.addStyleTag({
    content: '[role="dialog"]{left:50%!important}',
  });
  await page.waitForTimeout(200);
  const box = (await el.boundingBox())!;
  expect(Math.round(box.x + box.width / 2 - (RAIL + 1280) / 2)).toBe(-36);
});
