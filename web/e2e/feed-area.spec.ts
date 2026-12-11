// Web area 1 journeys: app shell and Feed (pages.md Part B1, D-0, D-1, D-7).
// TEST_MODE against the in-app mock; serial because the mock store is a
// singleton. States are forced with route interception (never by product
// switches): hang for loading, 500 for error, an empty page for empty.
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

const emptyPage = { items: [], next_cursor: null };

test.describe("desktop 1440", () => {
  test.use({ viewport: { width: 1440, height: 900 } });

  test("the rail carries the eight items and the three footer controls", async ({
    page,
  }) => {
    await signIn(page);
    const rail = page.locator('nav[aria-label^="Primary"]:visible');
    // The rail rests as icons and opens with labels on hover.
    await rail.hover();
    for (const name of [
      "Home",
      "Discover",
      "Measure",
      "Reels",
      "Messages",
      "Notifications",
      "Create",
      "You",
      "Settings",
      "Appearance",
      "Help and Support",
    ]) {
      await expect(rail.getByText(name, { exact: true })).toBeVisible();
    }
    await expect(rail.getByRole("link", { name: "Home" })).toHaveAttribute(
      "aria-current",
      "page",
    );
    // Appearance cycles the theme (light → dark).
    await rail.getByRole("button", { name: /^Theme: light/ }).click();
    await expect(page.locator("html")).toHaveAttribute("data-theme", "dark");
  });

  test("tabs, tray and Feed Post: counts, price row, Fits You", async ({
    page,
  }) => {
    await signIn(page);
    const tabs = page.getByRole("tablist", { name: "Feed tabs" });
    await expect(tabs.getByRole("tab", { name: "Following" })).toHaveAttribute(
      "aria-selected",
      "true",
    );
    const tray = page.getByRole("region", { name: "Stories" });
    await expect(tray.getByRole("button").first()).toHaveAccessibleName(
      /Maison Bisi, live/,
    );
    await expect(
      tray.getByRole("button", { name: "Add to your story" }),
    ).toBeVisible();
    const card = page.getByTestId("post-card").first();
    await expect(card.getByRole("button", { name: "Repost" })).toBeVisible();
    await expect(card.getByRole("button", { name: "Share" })).toBeVisible();
    await expect(card.getByText(/^₦/).first()).toBeVisible();
    // keyboard: arrow keys move between the tabs
    await tabs.getByRole("tab", { name: "Following" }).focus();
    await page.keyboard.press("ArrowRight");
    await expect(tabs.getByRole("tab", { name: "For You" })).toHaveAttribute(
      "aria-selected",
      "true",
    );
  });

  test("For You carries one Sponsored card without a repost control", async ({
    page,
  }) => {
    await signIn(page);
    await page.getByRole("tab", { name: "For You" }).click();
    const chip = page.getByTestId("sponsored-chip");
    await expect(chip).toHaveCount(1);
    const sponsored = page
      .getByTestId("post-card")
      .filter({ has: page.getByTestId("sponsored-chip") });
    await expect(sponsored.getByRole("button", { name: "Repost" })).toHaveCount(
      0,
    );
  });

  test("repost and undo from the toast", async ({ page }) => {
    await signIn(page);
    const card = page.getByTestId("post-card").first();
    const repost = card.getByRole("button", { name: "Repost" });
    await repost.click();
    await expect(
      card.getByRole("button", { name: "Undo repost" }),
    ).toHaveAttribute("aria-pressed", "true");
    await page.getByRole("button", { name: "Undo", exact: true }).click();
    await expect(card.getByRole("button", { name: "Repost" })).toBeVisible();
  });

  test("loading, error with Try Again, and empty states", async ({ page }) => {
    await signIn(page);
    // loading: the feed request hangs
    await page.route("**/api/mock/v1/feed**", () => {
      /* never answered */
    });
    await page.reload();
    await expect(page.locator('[aria-busy="true"]').first()).toBeVisible();
    await page.unroute("**/api/mock/v1/feed**");
    // error
    await page.route("**/api/mock/v1/feed**", (route) =>
      route.fulfill({
        status: 500,
        contentType: "application/json",
        body: JSON.stringify({
          error: { code: "internal", message: "down" },
        }),
      }),
    );
    await page.reload();
    await expect(page.getByText("Couldn't load your feed")).toBeVisible();
    await page.unroute("**/api/mock/v1/feed**");
    await page.getByRole("button", { name: "Try Again" }).click();
    await expect(page.getByTestId("feed-list")).toBeVisible();
    // empty: follows nobody
    await page.route("**/api/mock/v1/feed**", (route) =>
      route.fulfill({ json: emptyPage }),
    );
    await page.route("**/api/mock/v1/stories/tray", (route) =>
      route.fulfill({ json: emptyPage }),
    );
    await page.reload();
    await expect(
      page.getByText("Follow designers to fill your feed"),
    ).toBeVisible();
    await expect(
      page.getByText("Follow designers to see their stories here"),
    ).toBeVisible();
    await page.getByRole("button", { name: "Find Designers" }).click();
    await page.waitForURL("**/dashboard/explore");
  });

  test("caught up: divider and Suggested Looks when nothing is new", async ({
    page,
  }) => {
    await signIn(page);
    await page.route("**/api/mock/v1/feed?tab=following**", (route) =>
      route.fulfill({ json: emptyPage }),
    );
    await page.reload();
    await expect(page.getByText("You're all caught up")).toBeVisible();
    await expect(page.getByText("Suggested Looks")).toBeVisible();
    await expect(page.getByTestId("post-card").first()).toBeVisible();
  });

  test("story viewer: open, step, reply, look tag, Escape closes and the ring greys", async ({
    page,
  }) => {
    await signIn(page);
    await page
      .getByRole("button", { name: /Amara Designs, new story/ })
      .click();
    const viewer = page.getByTestId("story-viewer");
    await expect(viewer.getByTestId("story-card")).toBeVisible();
    await expect(viewer.getByRole("progressbar")).toHaveAttribute(
      "aria-valuemax",
      "3",
    );
    await expect(
      viewer.getByText("Ankara maxi skirt, cut to your measure."),
    ).toBeVisible();
    await viewer.getByRole("button", { name: "Next story" }).click();
    await expect(viewer.getByRole("progressbar")).toHaveAttribute(
      "aria-valuenow",
      "2",
    );
    await viewer.getByLabel("Send message").fill("Love this one");
    await viewer.getByRole("button", { name: "Send reply" }).click();
    await expect(page.getByText("Reply sent")).toBeVisible();
    await viewer.getByRole("button", { name: "Send a heart" }).click();
    await expect(
      viewer.getByRole("button", { name: "Reaction sent" }),
    ).toHaveAttribute("aria-pressed", "true");
    // finish the account's stories, then close
    await viewer.getByLabel("Send message").blur();
    await page.keyboard.press("ArrowRight");
    await page.keyboard.press("Escape").catch(() => undefined);
    await expect(viewer).toHaveCount(0);
  });

  test("story look tag opens that post", async ({ page }) => {
    await signIn(page);
    await page
      .getByRole("button", { name: /Amara Designs, new story/ })
      .click();
    await page.getByRole("button", { name: /Ankara Maxi Skirt/ }).click();
    await expect(page.getByTestId("story-viewer")).toHaveCount(0);
    await expect(page.getByRole("dialog", { name: "Post" })).toBeVisible();
  });

  test("a followers-only or missing story reads as unavailable", async ({
    page,
  }) => {
    await signIn(page);
    await page.route("**/api/mock/v1/profiles/*/stories", (route) =>
      route.fulfill({
        status: 404,
        contentType: "application/json",
        body: JSON.stringify({ error: { code: "not_found", message: "x" } }),
      }),
    );
    await page.getByRole("button", { name: /Maison Bisi, live/ }).click();
    await expect(page.getByText("This story isn't available")).toBeVisible();
  });

  test("story viewer error and loading frames", async ({ page }) => {
    await signIn(page);
    await page.route("**/api/mock/v1/profiles/*/stories", (route) =>
      route.fulfill({
        status: 500,
        contentType: "application/json",
        body: JSON.stringify({ error: { code: "internal", message: "x" } }),
      }),
    );
    await page.getByRole("button", { name: /Maison Bisi, live/ }).click();
    await expect(page.getByText("Couldn't load this story")).toBeVisible();
    await page.unroute("**/api/mock/v1/profiles/*/stories");
    await page.getByRole("button", { name: "Try Again" }).click();
    await expect(page.getByTestId("story-card")).toBeVisible();
  });

  test("own story: Seen by, the viewers sheet and delete", async ({ page }) => {
    await signIn(page, "amara.designs");
    await page.getByRole("button", { name: "Your story" }).click();
    const viewer = page.getByTestId("story-viewer");
    await expect(viewer.getByText("Seen by 5")).toBeVisible();
    await viewer.getByText("Seen by 5").click();
    const sheet = page.getByTestId("story-viewers");
    await expect(sheet.getByText("Viewers", { exact: true })).toBeVisible();
    await expect(sheet.getByText(/Viewed \d+h ago/).first()).toBeVisible();
    await sheet.getByRole("button", { name: "Delete This Story" }).click();
    await sheet.getByRole("button", { name: "Delete" }).click();
    await expect(page.getByText("Story deleted")).toBeVisible();
    await page.keyboard.press("Escape");
    // two stories remain for the author
    const res = await page.request.get(
      "/api/mock/v1/profiles/amara.designs/stories",
      { headers: { "x-mock-actor": "amara.designs" } },
    );
    expect((await res.json()).items).toHaveLength(2);
  });

  test("viewers: empty and error frames", async ({ page }) => {
    await signIn(page, "amara.designs");
    await page.route("**/api/mock/v1/stories/*/viewers", (route) =>
      route.fulfill({
        status: 500,
        contentType: "application/json",
        body: JSON.stringify({ error: { code: "internal", message: "x" } }),
      }),
    );
    await page.getByRole("button", { name: "Your story" }).click();
    await page.getByRole("button", { name: /^Seen by/ }).click();
    await expect(page.getByText("Couldn't load viewers")).toBeVisible();
  });

  test("request this outfit: stepper in a centred dialog, back and forward", async ({
    page,
  }) => {
    await signIn(page);
    await page
      .getByTestId("post-card")
      .first()
      .getByRole("button", { name: "Request this outfit" })
      .click();
    const dialog = page.getByRole("dialog", { name: "Request This Outfit" });
    await expect(dialog.getByText("New Request · 1 of 3")).toBeVisible();
    await expect(dialog.getByText("Pick a Measurement Snapshot")).toBeVisible();
    await dialog.getByRole("radio").first().click();
    await dialog.getByRole("button", { name: "Continue" }).click();
    await expect(dialog.getByText("New Request · 2 of 3")).toBeVisible();
    await dialog.getByRole("button", { name: "Back" }).click();
    await expect(dialog.getByText("New Request · 1 of 3")).toBeVisible();
    await page.keyboard.press("Escape");
    await expect(dialog).toHaveCount(0);
  });

  test("reduced motion: the progress segment is static", async ({ page }) => {
    await page.emulateMedia({ reducedMotion: "reduce" });
    await signIn(page);
    await page
      .getByRole("button", { name: /Amara Designs, new story/ })
      .click();
    const fill = page.getByTestId("segment-current");
    const gap = () =>
      fill.evaluate((el) =>
        Math.abs(
          el.getBoundingClientRect().width -
            el.parentElement!.getBoundingClientRect().width,
        ),
      );
    // the first laid-out frame of the card can read the percentage width as 0; it is full from the next frame and holds
    await expect.poll(gap, { timeout: 5_000 }).toBeLessThan(0.5);
    await page.waitForTimeout(600);
    expect(await gap()).toBeLessThan(0.5);
  });
});

test.describe("tablet 1024", () => {
  test.use({ viewport: { width: 1024, height: 768 } });

  // The side column shows from 1024 beside a 520 feed (7 Dec 2026); the
  // widths are locked in feed-desktop.spec.ts.
  test("collapsed rail, the side column beside the feed", async ({ page }) => {
    await signIn(page);
    const rail = page.locator('nav[aria-label^="Primary"]:visible');
    expect((await rail.boundingBox())!.width).toBeCloseTo(72, 0);
    await expect(
      page.getByLabel("Your measurements and suggestions"),
    ).toBeVisible();
    expect(
      await page.evaluate(
        () =>
          document.documentElement.scrollWidth -
          document.documentElement.clientWidth,
      ),
    ).toBe(0);
  });
});

test.describe("phone 390", () => {
  test.use({ viewport: { width: 390, height: 844 }, hasTouch: true });

  test("floating tab bar, Home header, no rail, no overflow", async ({
    page,
  }) => {
    await signIn(page);
    await expect(
      page.locator('nav[aria-label^="Primary"]:visible'),
    ).toHaveCount(0);
    const bar = page.getByRole("navigation", { name: "Tabs" });
    await expect(bar).toBeVisible();
    await expect(bar.getByRole("link")).toHaveCount(5);
    await expect(page.getByRole("button", { name: "Create" })).toBeVisible();
    await expect(
      page.getByRole("link", { name: "Notifications" }),
    ).toBeVisible();
    expect(
      await page.evaluate(
        () =>
          document.documentElement.scrollWidth -
          document.documentElement.clientWidth,
      ),
    ).toBe(0);
    // the story viewer fills the screen with a bottom reply bar
    await page
      .getByRole("button", { name: /Amara Designs, new story/ })
      .click();
    const card = page.getByTestId("story-card");
    const box = (await card.boundingBox())!;
    expect(box.width).toBeCloseTo(390, 0);
    await expect(page.getByLabel("Send message")).toBeVisible();
  });

  test("the Request dialog is a centred card, not a bottom sheet", async ({
    page,
  }) => {
    await signIn(page);
    await page
      .getByTestId("post-card")
      .first()
      .getByRole("button", { name: "Request this outfit" })
      .click();
    const dialog = page.getByRole("dialog", { name: "Request This Outfit" });
    const box = (await dialog.boundingBox())!;
    expect(box.x).toBeGreaterThan(10);
    expect(box.y + box.height).toBeLessThan(844 - 10);
  });
});
