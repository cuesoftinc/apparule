// Profile, Settings, Moderation and Under Review are designed for the width
// they are on [7 Dec 2026, C84, C87]: "it's like you didn't take time to
// really design the platform for each screen size". From 744 the profile
// header puts a 120 px avatar beside left-aligned stats and buttons at their
// own width, and the tile grid takes the content column (3 columns, 4 from
// 1024, 5 from 1280); Settings and Moderation are a list column beside the
// open pane from 880 (320, 360 from 1024, 400 from 1280), one column under
// it; a settings form keeps a readable width; Under Review is two columns
// from 1024. Phones keep the phone layouts. The scaffold geometry itself
// (content column, title edge, centred states) is desktop-scaffold.spec.ts.
import { expect, test, type Page } from "@playwright/test";
import { holdMockStore } from "./store-lock";

holdMockStore();
test.describe.configure({ mode: "serial" });

test.beforeAll(async ({ request }) => {
  const res = await request.post("/api/mock/v1/testing/reset");
  if (!res.ok()) throw new Error("mock store reset failed");
});

const WIDTHS = [1440, 1280, 1024, 834, 744, 393] as const;
const listWidth = (w: number) =>
  w >= 1280 ? 400 : w >= 1024 ? 360 : w >= 880 ? 320 : null;
const columns = (w: number) => (w >= 1280 ? 5 : w >= 1024 ? 4 : 3);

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
  if (!b) throw new Error(`${selector} has no box`);
  return b;
};

/** The profile header and grid faults at one width. */
async function profileFaults(page: Page, width: number): Promise<string[]> {
  const out: string[] = [];
  const avatar = await box(page, '[aria-label="Profile"] [data-wide]');
  const stats = await box(page, '[aria-label="Profile"] ul');
  const button = await box(page, '[aria-label="Profile"] button[data-tone]');
  if (width >= 744) {
    if (Math.abs(avatar.width - 120) > 0.5)
      out.push(`avatar ${avatar.width} wide, not 120`);
    if (stats.x < avatar.x + avatar.width + 24)
      out.push("the stats are not beside the avatar");
    if (stats.y > avatar.y + avatar.height)
      out.push("the stats sit under the avatar");
    if (button.width > 260)
      out.push(`a profile button is stretched to ${button.width}`);
  } else {
    if (Math.abs(avatar.width - 72) > 0.5)
      out.push(`phone avatar ${avatar.width} wide, not 72`);
    if (button.width < 150) out.push("phone buttons are not side by side");
  }
  const tracks = await page
    .getByTestId("profile-grid")
    .evaluate(
      (el) => getComputedStyle(el).gridTemplateColumns.split(" ").length,
    );
  if (tracks !== columns(width))
    out.push(`${tracks} grid columns, expected ${columns(width)}`);
  return out;
}

/** A list column beside the open pane from 880, one column under it. */
async function splitFaults(
  page: Page,
  width: number,
  list: string,
  pane: string,
): Promise<string[]> {
  const out: string[] = [];
  const expected = listWidth(width);
  const l = await page.locator(list).boundingBox();
  const p = await page.locator(pane).boundingBox();
  if (expected === null) {
    if (l && p) out.push("list and pane both show under 880");
    return out;
  }
  if (!l || !p) return ["the list or the pane is missing from 880"];
  if (Math.abs(l.width - expected) > 1)
    out.push(`list column ${l.width} wide, expected ${expected}`);
  if (p.x < l.x + l.width + 16) out.push("the pane is not beside the list");
  return out;
}

for (const width of WIDTHS) {
  const height = width === 834 ? 1112 : width === 744 ? 1133 : 900;
  const touch = width < 1024;
  test.describe(`${width}`, () => {
    test.use({
      viewport: { width, height },
      hasTouch: touch,
      isMobile: touch,
    });

    test("profiles: header beside the avatar, the grid across the column", async ({
      page,
    }) => {
      await signIn(page, "ada.eze");
      await page.goto("/dashboard/amara.designs");
      await expect(page.getByTestId("profile-grid")).toBeVisible();
      await expect(
        page.locator("[data-page-header]").getByRole("button", {
          name: "Back",
        }),
      ).toBeVisible();
      expect(await profileFaults(page, width)).toEqual([]);
      await page.goto("/dashboard/ada.eze");
      await expect(
        page.getByRole("button", { name: "Edit Profile" }),
      ).toBeVisible();
      // your own profile opens from the rail: no back arrow
      await expect(
        page.locator("[data-page-header]").getByRole("button", {
          name: "Back",
        }),
      ).toHaveCount(0);
    });

    test("settings and moderation: list beside the pane from 880, forms at a readable width", async ({
      page,
    }) => {
      await signIn(page);
      await page.goto("/dashboard/settings/profile");
      await expect(page.getByTestId("profile-pane")).toBeVisible();
      expect(
        await splitFaults(
          page,
          width,
          '[data-testid="settings-list-pane"]',
          '[data-testid="settings-pane-slot"]',
        ),
      ).toEqual([]);
      const form = await box(page, '[data-testid="profile-pane"] form');
      if (width >= 744) expect(form.width).toBeLessThanOrEqual(528.5);
      const title = await box(page, "[data-pane-header] h2");
      const pane = await box(page, '[data-testid="settings-pane-slot"]');
      // the pane title sits left from 744, centred on a phone
      if (width >= 880) expect(title.x - pane.x).toBeLessThan(20);
      if (width < 744)
        expect(
          Math.abs(title.x + title.width / 2 - (pane.x + pane.width / 2)),
        ).toBeLessThan(2);

      await page.goto("/dashboard/admin/moderation");
      await expect(page.getByTestId("queue-row").first()).toBeVisible();
      expect(
        await splitFaults(
          page,
          width,
          '[data-testid="moderation-list-pane"]',
          '[data-testid="report-detail"]',
        ),
      ).toEqual([]);
    });

    test("under review: two columns from 1024, one under it", async ({
      page,
    }) => {
      await signIn(page);
      await page.goto("/dashboard/review/post-review-1");
      const banner = await box(page, '[data-testid="review-banner"]');
      const next = await box(page, 'h2:text("What Happens Next")');
      if (width >= 1024) {
        expect(next.x).toBeGreaterThan(banner.x + banner.width);
        expect(Math.abs(next.y - banner.y)).toBeLessThan(2);
      } else {
        expect(next.y).toBeGreaterThan(banner.y + banner.height);
      }
    });
  });
}

test("the profile check fails a stretched phone header on desktop", async ({
  page,
}) => {
  await page.setViewportSize({ width: 1440, height: 900 });
  await signIn(page, "ada.eze");
  await page.goto("/dashboard/amara.designs");
  await expect(page.getByTestId("profile-grid")).toBeVisible();
  // the phone header and grid as they were before 7 Dec
  await page.addStyleTag({
    // in the utilities layer: a layered !important outranks an unlayered one
    content:
      '@layer utilities{[aria-label="Profile"]{display:flex!important;flex-direction:column!important}[aria-label="Profile"] > div:first-child{display:flex!important}[data-wide],[data-wide] > span:last-child{width:72px!important;height:72px!important}[aria-label="Profile"] button[data-tone]{flex:1 1 0%!important}[data-testid="profile-grid"]{grid-template-columns:repeat(3,minmax(0,1fr))!important}}',
  });
  await page.waitForTimeout(200);
  const found = (await profileFaults(page, 1440)).join("\n");
  expect(found).toContain("avatar 72 wide");
  expect(found).toContain("not beside the avatar");
  expect(found).toContain("stretched");
  expect(found).toContain("3 grid columns, expected 5");
});
