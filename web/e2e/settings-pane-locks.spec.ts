// Loading mirrors the loaded page, and the Settings panes are one system
// [8 Dec 2026]: "loading states still don't match the loaded layout", "two
// different action placements in one Settings pane system", "the pane has
// two left edges". This spec fails, from 1024, when the Moderation queue or
// the open report, or Under Review, loads into a layout unlike the loaded
// page (missing tabs, rows on another pitch or edge, one column for two);
// when a Settings form pane rests its action away from its content; or when
// a Settings pane starts any of its content off the pane title's edge.
import { expect, test, type Page } from "@playwright/test";
import { takeMockStore } from "./store-lock";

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

const hang = (page: Page, glob: string) =>
  page.route(glob, (route) =>
    route.request().method() === "GET"
      ? new Promise<void>(() => undefined)
      : route.continue(),
  );

type Box = { x: number; y: number; width: number; height: number };
const box = async (page: Page, selector: string): Promise<Box> => {
  const loc = page.locator(selector).first();
  await expect(loc).toBeVisible();
  const b = await loc.boundingBox();
  if (!b) throw new Error(`no box for ${selector}`);
  return b;
};
const near = (a: number, b: number) => Math.abs(a - b) <= 1;

test.describe("loading mirrors the loaded page", () => {
  for (const width of [1024, 1440] as const) {
    test(`${width}: Moderation queue and the open report`, async ({ page }) => {
      await page.setViewportSize({ width, height: 900 });
      await signIn(page);
      await page.goto("/dashboard/admin/moderation");
      await expect(page.getByTestId("report-detail")).toBeVisible();
      const tabs = await box(page, '[role="tablist"][aria-label="Reports"]');
      const row = await box(page, '[data-testid="queue-row"]');
      const second = await box(page, '[data-testid="queue-row"] >> nth=1');
      const title = await box(page, "[data-testid=report-detail] h2");

      await hang(page, "**/api/mock/v1/moderation/queue*");
      await page.reload();
      const tabBones = await box(page, '[data-testid="queue-tabs-skeleton"]');
      const bones = page.locator('[data-testid="queue-skeleton-wide"] > div');
      const bone = await bones.first().boundingBox();
      const bone2 = await bones.nth(1).boundingBox();
      const skeletonTitle = await box(
        page,
        '[data-testid="report-skeleton"] > div',
      );
      const faults: string[] = [];
      if (!near(tabBones.y + tabBones.height / 2, tabs.y + tabs.height / 2))
        faults.push(`tabs at ${tabBones.y}, loaded ${tabs.y}`);
      if (!bone || !bone2) faults.push("no skeleton rows");
      else {
        if (!near(bone.x, row.x) || !near(bone.width, row.width))
          faults.push(
            `rows ${bone.x}+${bone.width}, loaded ${row.x}+${row.width}`,
          );
        if (!near(bone.y, row.y) || !near(bone.height, row.height))
          faults.push(
            `first row ${bone.y}/${bone.height}, loaded ${row.y}/${row.height}`,
          );
        if (!near(bone2.y - bone.y, second.y - row.y))
          faults.push(
            `row pitch ${bone2.y - bone.y}, loaded ${second.y - row.y}`,
          );
      }
      if (!near(skeletonTitle.y, title.y) || !near(skeletonTitle.x, title.x))
        faults.push(
          `report starts ${skeletonTitle.x},${skeletonTitle.y}, loaded ${title.x},${title.y}`,
        );
      expect(faults).toEqual([]);
    });
  }

  test("1440: Under Review", async ({ page }) => {
    await page.setViewportSize({ width: 1440, height: 900 });
    await signIn(page);
    await page.goto("/dashboard/review/post-review-1");
    await expect(page.getByTestId("review-banner")).toBeVisible();
    const banner = await box(page, '[data-testid="review-banner"]');
    const next = await box(page, 'h2:has-text("What Happens Next")');
    const action = await box(page, 'button:has-text("Back to Profile")');

    await hang(page, "**/api/mock/v1/me/under-review/*");
    await page.reload();
    const wide = await box(page, '[data-testid="review-skeleton-wide"]');
    const loadingAction = await box(page, 'button:has-text("Back to Profile")');
    const faults: string[] = [];
    if (!near(wide.x, banner.x) || !near(wide.y, banner.y))
      faults.push(
        `status column at ${wide.x},${wide.y}, loaded ${banner.x},${banner.y}`,
      );
    // the actions sit under What Happens Next, in its column
    if (!near(loadingAction.x, action.x) || !near(loadingAction.y, action.y))
      faults.push(
        `actions at ${loadingAction.x},${loadingAction.y}, loaded ${action.x},${action.y}`,
      );
    if (!(loadingAction.x >= next.x - 1))
      faults.push("the actions are not in the second column");
    expect(faults).toEqual([]);
  });
});

/** The pane's action and the content right above it. */
const actionGap = (page: Page, selector: string) =>
  page
    .locator(selector)
    .first()
    .evaluate((el) => {
      // the action's own wrapper when it has one (a footer of two buttons)
      let action: Element = el;
      while (
        action.parentElement &&
        action.parentElement.children.length === 1 &&
        !action.parentElement.matches("form, section")
      )
        action = action.parentElement;
      if (
        action.parentElement &&
        !action.parentElement.matches("form, section") &&
        action.parentElement.querySelectorAll("button").length > 1
      )
        action = action.parentElement;
      // the footer wrapper around a button row (R87: side by side in one group)
      while (
        action.parentElement &&
        action.parentElement.children.length === 1 &&
        !action.parentElement.matches("form, section")
      )
        action = action.parentElement;
      let before = action.previousElementSibling;
      while (before && before.getBoundingClientRect().height === 0)
        before = before.previousElementSibling;
      const a = action.getBoundingClientRect();
      const b = before?.getBoundingClientRect();
      return b ? Math.round(a.top - b.bottom) : null;
    });

test.describe("Settings form panes are one system", () => {
  for (const width of [1024, 1440] as const) {
    test(`${width}: every form rests its action under its content`, async ({
      page,
    }) => {
      await page.setViewportSize({ width, height: 900 });
      // Become a Designer's form is the seeded customer's: other files make
      // that account a designer, so the store is reseeded and held here
      const release = await takeMockStore(page.request);
      try {
        await signIn(page);
        const seen: Record<string, number | null> = {};
        for (const [route, action] of [
          ["/dashboard/settings/profile", "button[type=submit]"],
          ["/dashboard/settings/location", "button[type=submit]"],
          ["/dashboard/settings/designer", "button[type=submit]"],
          [
            "/dashboard/settings/account/delete",
            '[data-testid="delete-my-account"]',
          ],
        ] as const) {
          await page.goto(route);
          await expect(page.locator(action).first()).toBeVisible();
          seen[route] = await actionGap(page, action);
        }
        for (const [route, gap] of Object.entries(seen))
          expect(gap, `${route}: ${JSON.stringify(seen)}`).not.toBeNull();
        // 12 px under the content everywhere (a gap-3 form, or 8 + 4)
        expect(new Set(Object.values(seen)), JSON.stringify(seen)).toEqual(
          new Set([12]),
        );
      } finally {
        release();
      }
    });

    test(`${width}: every Settings pane starts its content on the title's edge`, async ({
      page,
    }) => {
      await page.setViewportSize({ width, height: 900 });
      await signIn(page, DESIGNER);
      const seen: Record<string, { title: number; left: number }> = {};
      for (const route of [
        "/dashboard/settings/profile",
        "/dashboard/settings/account",
        "/dashboard/settings/location",
        "/dashboard/settings/payout",
        "/dashboard/earnings",
      ]) {
        await page.goto(route);
        await expect(
          page.locator('[data-testid="settings-pane-slot"] [aria-busy="true"]'),
        ).toHaveCount(0);
        await page.waitForTimeout(300);
        seen[route] = await page.evaluate(() => {
          const slot = document.querySelector(
            '[data-testid="settings-pane-slot"]',
          )!;
          const heading = slot.querySelector(
            "[data-pane-header] h1, [data-pane-header] h2",
          )!;
          const range = document.createRange();
          range.selectNodeContents(heading);
          const title = range.getBoundingClientRect().left;
          let left = Infinity;
          const walk = document.createTreeWalker(slot, NodeFilter.SHOW_TEXT);
          for (let n = walk.nextNode(); n; n = walk.nextNode()) {
            if (!n.textContent?.trim() || n.parentElement?.closest(".sr-only"))
              continue;
            const r = document.createRange();
            r.selectNodeContents(n);
            const b = r.getBoundingClientRect();
            if (b.width > 0) left = Math.min(left, b.left);
          }
          slot.querySelectorAll("img, svg path").forEach((el) => {
            const b = el.getBoundingClientRect();
            const half =
              el.tagName === "path"
                ? parseFloat(getComputedStyle(el).strokeWidth || "0") / 2
                : 0;
            if (b.width > 0) left = Math.min(left, b.left - half);
          });
          return { title: Math.round(title), left: Math.round(left) };
        });
      }
      for (const [route, s] of Object.entries(seen))
        expect(
          Math.abs(s.left - s.title),
          `${route}: ${JSON.stringify(seen)}`,
        ).toBeLessThanOrEqual(1);
    });
  }
});
