// Dialogs centre in the dimmed room beside the nav rail [7 Dec 2026, review
// of the desktop pass]: Filters, Post Options and Request This Outfit sat
// 36 px left of that room's centre while only the post dialog was moved. From
// 744 (iPad portrait, touch) to 1440 every dialog opened from the feed and
// Discover fails here when its centre is off the room's centre or it runs
// into the rail; on a tablet (744 to 1023) the post dialog is one column the
// content column's width, its picture the dialog's width. The Reels comments
// sheet (744 to 959) is the one layer tied to a piece of the page: it covers
// the reel it belongs to, edge to edge, and fails here when it centres on
// the window instead (it sat 4 px left of the reel and 36 px off the room).
import { expect, test, type Locator, type Page } from "@playwright/test";

const WIDTHS = [744, 834, 1024, 1280, 1440] as const;
const TOUCH = new Set<number>([744, 834]);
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

for (const width of WIDTHS) {
  test.describe(`${width}`, () => {
    if (TOUCH.has(width)) test.use({ hasTouch: true });
    const height = TOUCH.has(width) ? 1133 : 900;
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
        if (dialog.name === "Post" && width < 1024) {
          // one column, the feed card width (630 at most), the picture its width
          expect(Math.round(box.width)).toBe(Math.min(630, width - RAIL - 64));
          const media = (await el
            .getByTestId("post-detail-media")
            .boundingBox())!;
          expect(Math.round(media.width)).toBe(Math.round(box.width));
          expect(media.x).toBeCloseTo(box.x, 0);
        }
      });
    }
  });
}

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

for (const width of [744, 834, 900] as const) {
  test.describe(`${width} reels`, () => {
    test.use({ hasTouch: true });
    test(`${width} Reels comments: the sheet covers the reel`, async ({
      page,
    }) => {
      await page.setViewportSize({ width, height: 1133 });
      await signIn(page);
      await page.goto("/dashboard/reels");
      const reel = page.getByTestId("reel-player");
      await expect(reel).toBeVisible();
      await page.getByRole("button", { name: "Comment", exact: true }).click();
      const sheet = page.getByTestId("reel-comments-sheet");
      await expect(sheet).toBeVisible();
      await page.waitForTimeout(400);
      const r = (await reel.boundingBox())!;
      const b = (await sheet.boundingBox())!;
      expect(Math.abs(b.x - r.x)).toBeLessThanOrEqual(1);
      expect(Math.abs(b.x + b.width - (r.x + r.width))).toBeLessThanOrEqual(1);
      expect(b.x).toBeGreaterThanOrEqual(RAIL);
    });
  });
}
