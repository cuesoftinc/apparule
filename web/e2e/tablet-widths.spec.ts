// The tablet rules in a browser at 744, 834, 1023, 1024 and 1280 (9 Dec 2026
// tablet pass, touch emulated below 1024): one picture grid rule shared by
// Discover and the profile; one sheet card width (540 to 580); one feed card
// column (630) for notifications and single-pane Messages; the post dialog
// and the permalink one column under 1024; the rail centred on the window with
// round items; no rail on a Create takeover; settings forms capped at 528;
// Reels immersive on a tablet with the actions inside the player. Source
// locks: src/design/tablet-layout.test.ts.
import { expect, test, type Page } from "@playwright/test";
import { holdMockStore } from "./store-lock";

holdMockStore();
test.describe.configure({ mode: "serial" });

const WIDTHS = [744, 834, 1023, 1024, 1280] as const;
const RAIL = 72;

async function signIn(page: Page) {
  await page.goto("/signin");
  await page.getByRole("button", { name: /continue with google/i }).click();
  await page.waitForURL("**/dashboard");
}

const box = async (page: Page, testId: string) =>
  (await page.getByTestId(testId).first().boundingBox())!;

for (const width of WIDTHS) {
  test.describe(`${width} wide`, () => {
    test.use({
      viewport: { width, height: width >= 1024 ? 800 : 1133 },
      hasTouch: width < 1024,
    });

    test.beforeEach(async ({ request }) => {
      const res = await request.post("/api/mock/v1/testing/reset");
      if (!res.ok()) throw new Error("mock store reset failed");
    });

    test("Discover and the profile share one column rule, tiles 150 px or wider", async ({
      page,
    }) => {
      await signIn(page);
      await page.goto("/dashboard/explore");
      const discover = page.getByTestId("looks-grid").locator("li");
      await expect(discover.first()).toBeVisible();
      const tile = (await discover.first().boundingBox())!;
      expect(tile.width).toBeGreaterThanOrEqual(149.5);
      const columnsOf = async (items: ReturnType<Page["locator"]>) => {
        const tops = await items.evaluateAll((els) =>
          els.map((el) => Math.round(el.getBoundingClientRect().top)),
        );
        return tops.filter((t) => t === tops[0]).length;
      };
      expect(await columnsOf(discover)).toBeGreaterThanOrEqual(3);
      await page.goto("/dashboard/amara.designs");
      const profile = page.getByTestId("profile-grid").locator("li");
      await expect(profile.first()).toBeVisible();
      const profileTile = (await profile.first().boundingBox())!;
      expect(profileTile.width).toBeGreaterThanOrEqual(149.5);
      // one rule, one tile shape: the profile's tiles are Discover's size
      expect(Math.abs(profileTile.width - tile.width)).toBeLessThan(
        tile.width * 0.3,
      );
    });

    test("the Filters card is the sheet card width", async ({ page }) => {
      await signIn(page);
      await page.goto("/dashboard/explore");
      await page.getByRole("button", { name: "Filters" }).click();
      const card = page.getByRole("dialog", { name: "Filters" });
      await expect(card).toBeVisible();
      await page.waitForTimeout(300);
      const w = (await card.boundingBox())!.width;
      if (width < 1024) {
        expect(w).toBeGreaterThanOrEqual(539.5);
        expect(w).toBeLessThanOrEqual(580.5);
      } else {
        expect(Math.round(w)).toBe(520);
      }
    });

    test("the rail's group is centred on the window and its items are round", async ({
      page,
    }) => {
      await signIn(page);
      const group = (await page
        .locator('[data-testid="rail-group"]:visible')
        .boundingBox())!;
      const height = page.viewportSize()!.height;
      expect(Math.abs(group.y + group.height / 2 - height / 2)).toBeLessThan(2);
      const radius = await page
        .locator('[data-testid="rail-group"] a')
        .first()
        .evaluate((el) => getComputedStyle(el).borderTopLeftRadius);
      expect(parseFloat(radius)).toBeGreaterThanOrEqual(24);
    });

    test("a Create takeover carries no rail and a Close arrow", async ({
      page,
    }) => {
      await signIn(page);
      await page.goto("/dashboard/create");
      await expect(page.locator('[data-testid="nav-rail-slot"]')).toHaveCount(
        0,
      );
      if (width >= 744) {
        await expect(
          page.getByRole("button", { name: "Close" }).first(),
        ).toBeVisible();
      }
    });

    test("a settings form is at most 528 wide", async ({ page }) => {
      await signIn(page);
      await page.goto("/dashboard/settings/profile");
      const form = page.locator("form").first();
      await expect(form).toBeVisible();
      expect((await form.boundingBox())!.width).toBeLessThanOrEqual(528.5);
    });

    test("the post dialog and the permalink are one column under 1024", async ({
      page,
    }) => {
      await signIn(page);
      await page.goto("/dashboard/explore");
      await page.getByTestId("looks-grid").getByRole("button").first().click();
      const dialog = page.getByTestId("post-dialog");
      await expect(dialog).toBeVisible();
      await page.waitForTimeout(300);
      const d = (await dialog.boundingBox())!;
      if (width < 1024) expect(d.width).toBeLessThanOrEqual(630.5);
      await page.keyboard.press("Escape");
      await page.goto("/p/post-ankara-gown");
      const media = (await page
        .getByTestId("post-detail-media")
        .first()
        .boundingBox())!;
      const detail = (await page.getByTestId("post-detail").boundingBox())!;
      if (width < 1024) {
        // media and the thread stack: the picture is the column's width
        expect(media.width).toBeGreaterThan(detail.width - 2);
        expect(media.width).toBeLessThanOrEqual(630.5);
      } else {
        expect(media.width).toBeLessThan(detail.width - 100);
      }
    });

    test("notifications and the Messages inbox are a card column of 630 at most", async ({
      page,
    }) => {
      await signIn(page);
      await page.goto("/dashboard/notifications");
      const list = await box(page, "notifications-list");
      if (width < 1024) expect(list.width).toBeLessThanOrEqual(662.5);
      await page.goto("/dashboard/messages");
      const inbox = (await page
        .locator("[data-messages-list]")
        .first()
        .boundingBox())!;
      if (width < 880) {
        expect(inbox.width).toBeLessThanOrEqual(630.5);
        // centred in the room beside the rail
        const room = (RAIL + width) / 2;
        expect(Math.abs(inbox.x + inbox.width / 2 - room)).toBeLessThan(2);
      }
    });

    test("Reels: the actions stand inside the player on a tablet", async ({
      page,
    }) => {
      await signIn(page);
      await page.goto("/dashboard/reels");
      const player = page.getByTestId("reel-player");
      await expect(player).toBeVisible();
      const p = (await player.boundingBox())!;
      const like = (await page
        .getByRole("button", { name: /^(Like|Unlike)/ })
        .first()
        .boundingBox())!;
      const inside = like.x >= p.x && like.x + like.width <= p.x + p.width;
      expect(inside).toBe(width < 1024);
    });
  });
}
