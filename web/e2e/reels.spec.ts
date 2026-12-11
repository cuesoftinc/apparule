// Reels journeys (pages.md D-7, RL1): the centred 9:16 player, side Action
// Rail, comments panel, keyboard and wheel navigation, Following, and the
// states, run in TEST_MODE against the mock server. Serial: the Reels store
// is a module singleton, reseeded before every test (`?only=reels`).
import AxeBuilder from "@axe-core/playwright";
import { expect, test, type Page } from "@playwright/test";
import { holdMockStore } from "./store-lock";

holdMockStore();

test.describe.configure({ mode: "serial" });

test.beforeEach(async ({ request }) => {
  const res = await request.post("/api/mock/v1/testing/reset?only=reels");
  if (!res.ok()) throw new Error("reels store reset failed");
});

async function openReels(page: Page) {
  await page.goto("/signin");
  await page.getByRole("button", { name: /continue with google/i }).click();
  await page.waitForURL("**/dashboard");
  await page.goto("/dashboard/reels");
  await expect(
    page.getByRole("link", { name: /Ankara Suit · £85/ }),
  ).toBeVisible();
}

test.describe("desktop 1440", () => {
  test.use({ viewport: { width: 1440, height: 900 } });

  test("the player is a centred 9:16 column with the Action Rail beside it", async ({
    page,
  }) => {
    await openReels(page);
    const box = await page.getByTestId("reel-player").boundingBox();
    expect(box).not.toBeNull();
    expect(Math.abs(box!.width - 479)).toBeLessThan(3);
    expect(Math.abs(box!.height - 852)).toBeLessThan(3);
    const rail = await page
      .getByRole("group", { name: "Reel actions" })
      .boundingBox();
    expect(rail!.x).toBeGreaterThan(box!.x + box!.width);
    await expect(
      page.getByRole("button", { name: "Previous Reel" }),
    ).toBeDisabled();
  });

  test("arrow keys, J and K and the wheel move between Reels", async ({
    page,
  }) => {
    await openReels(page);
    await page.keyboard.press("ArrowDown");
    await expect(
      page.getByRole("link", { name: /Cream Agbada · ₦45,000/ }),
    ).toBeVisible();
    await page.keyboard.press("k");
    await expect(
      page.getByRole("link", { name: /Ankara Suit · £85/ }),
    ).toBeVisible();
    await page.getByTestId("reels-screen").hover();
    await page.mouse.wheel(0, 240);
    await expect(
      page.getByRole("link", { name: /Cream Agbada · ₦45,000/ }),
    ).toBeVisible();
    await page.getByRole("button", { name: "Next Reel" }).click();
    await expect(
      page.getByRole("link", { name: /Request this look · €120/ }),
    ).toBeVisible();
  });

  test("M toggles sound and the Sound Toggle names its state", async ({
    page,
  }) => {
    await openReels(page);
    await expect(page.getByRole("button", { name: "Sound off" })).toBeVisible();
    await page.keyboard.press("m");
    await expect(page.getByRole("button", { name: "Sound on" })).toBeVisible();
  });

  test("like and save persist across a reload", async ({ page }) => {
    await openReels(page);
    await Promise.all([
      page.waitForResponse((r) => r.url().includes("/like") && r.ok()),
      page.getByRole("button", { name: "Like", exact: true }).click(),
    ]);
    await Promise.all([
      page.waitForResponse((r) => r.url().includes("/save") && r.ok()),
      page.getByRole("button", { name: "Save", exact: true }).click(),
    ]);
    await expect(page.getByRole("button", { name: "Unlike" })).toBeVisible();
    await expect(page.getByText("3.8k")).toBeVisible();
    await page.reload();
    await expect(page.getByRole("button", { name: "Unlike" })).toBeVisible();
    await expect(
      page.getByRole("button", { name: "Remove from saved" }),
    ).toBeVisible();
  });

  test("repost toasts with Undo and the count follows", async ({ page }) => {
    await openReels(page);
    await expect(page.getByText("96", { exact: true })).toBeVisible();
    await page.getByRole("button", { name: "Repost", exact: true }).click();
    await expect(page.getByText("Reposted to your profile")).toBeVisible();
    await expect(page.getByText("97", { exact: true })).toBeVisible();
    await page.getByRole("button", { name: "Undo" }).click();
    await expect(page.getByText("96", { exact: true })).toBeVisible();
    await expect(
      page.getByRole("button", { name: "Repost", exact: true }),
    ).toBeVisible();
  });

  test("a failed repost rolls back and offers Try Again", async ({ page }) => {
    await openReels(page);
    await page.route("**/api/mock/v1/posts/*/repost", (route) =>
      route.fulfill({
        status: 500,
        contentType: "application/json",
        body: JSON.stringify({ error: { code: "internal", message: "no" } }),
      }),
    );
    await page.getByRole("button", { name: "Repost", exact: true }).click();
    await expect(page.getByText("Couldn’t repost")).toBeVisible();
    await expect(page.getByRole("button", { name: "Try Again" })).toBeVisible();
    await expect(page.getByText("96", { exact: true })).toBeVisible();
  });

  test("comments open beside the player; post, reply and like persist", async ({
    page,
  }) => {
    await openReels(page);
    await page.getByRole("button", { name: "Comment", exact: true }).click();
    const panel = page.getByRole("region", { name: "Comments" });
    await expect(panel).toBeVisible();
    await expect(panel.getByText("That walk is everything")).toBeVisible();
    await expect(panel.getByText("Author")).toBeVisible();
    await expect(
      page.getByRole("navigation", { name: "Reel navigation" }),
    ).toHaveCount(0);

    await panel.getByLabel("Add a comment").fill("This is stunning");
    await panel.getByRole("button", { name: "Post comment" }).click();
    await expect(panel.getByText("This is stunning")).toBeVisible();

    await panel.getByRole("button", { name: "Reply to tunde.bello" }).click();
    await expect(panel.getByText("Replying to @tunde.bello")).toBeVisible();
    await panel.getByLabel("Add a comment").fill("Thank you");
    await panel.getByLabel("Add a comment").press("Enter");
    await expect(panel.getByText("Thank you")).toBeVisible();

    await panel.getByRole("button", { name: "Like comment" }).first().click();
    await expect(
      panel.getByRole("button", { name: "Unlike comment" }),
    ).toHaveCount(1);

    await page.reload();
    await page.getByRole("button", { name: "Comment", exact: true }).click();
    await expect(
      page
        .getByRole("region", { name: "Comments" })
        .getByText("This is stunning"),
    ).toBeVisible();
    await expect(
      page.getByRole("region", { name: "Comments" }).getByText("Thank you"),
    ).toBeVisible();
  });

  test("keys typed in the comment field do not move the Reels; Escape closes and restores focus", async ({
    page,
  }) => {
    await openReels(page);
    const comment = page.getByRole("button", { name: "Comment", exact: true });
    await comment.focus();
    await comment.press("Enter");
    const field = page.getByLabel("Add a comment");
    await field.focus();
    await page.keyboard.type("jkm");
    await page.keyboard.press("ArrowDown");
    await expect(page.getByRole("link", { name: /Ankara Suit/ })).toBeVisible();
    await expect(field).toHaveValue("jkm");
    await page.keyboard.press("Escape");
    await expect(field).toHaveCount(0);
    await expect(comment).toBeFocused();
  });

  test("an empty thread, a slow load and a failed load each show their state", async ({
    page,
  }) => {
    await openReels(page);
    await page.route("**/api/mock/v1/posts/*/comments", async (route) => {
      await new Promise((r) => setTimeout(r, 600));
      await route.fulfill({
        status: 200,
        contentType: "application/json",
        body: JSON.stringify({ items: [], next_cursor: null }),
      });
    });
    await page.getByRole("button", { name: "Comment", exact: true }).click();
    await expect(
      page.getByRole("status", { name: "Loading comments" }),
    ).toBeVisible();
    await expect(page.getByText("No comments yet")).toBeVisible();
    await expect(page.getByText("Start the conversation.")).toBeVisible();
    await page.unroute("**/api/mock/v1/posts/*/comments");
    await page.route("**/api/mock/v1/posts/*/comments", (route) =>
      route.fulfill({
        status: 500,
        contentType: "application/json",
        body: "{}",
      }),
    );
    await page.getByRole("button", { name: "Comment", exact: true }).click();
    await page.getByRole("button", { name: "Comment", exact: true }).click();
    await expect(page.getByText("Couldn’t load comments")).toBeVisible();
    await page.unroute("**/api/mock/v1/posts/*/comments");
    await page.getByRole("button", { name: "Try Again" }).click();
    await expect(page.getByText("That walk is everything")).toBeVisible();
  });

  test("Following lists followed designers and Follow adds a designer", async ({
    page,
  }) => {
    await openReels(page);
    await page.getByRole("tab", { name: "Following" }).click();
    await expect(
      page.getByRole("link", { name: /Cream Agbada/ }),
    ).toBeVisible();
    await page.getByRole("tab", { name: "Reels" }).click();
    await Promise.all([
      page.waitForResponse((r) => r.url().includes("/follows/") && r.ok()),
      page.getByRole("button", { name: "Follow", exact: true }).click(),
    ]);
    await expect(
      page.getByRole("button", { name: "Following", exact: true }),
    ).toBeVisible();
    await page.getByRole("tab", { name: "Following" }).click();
    await expect(page.getByRole("link", { name: /Ankara Suit/ })).toBeVisible();
  });

  test("an empty Following shows Find Designers; an error shows Try Again", async ({
    page,
  }) => {
    await openReels(page);
    await page.route("**/api/mock/v1/reels/following*", (route) =>
      route.fulfill({
        status: 200,
        contentType: "application/json",
        body: JSON.stringify({ items: [], next_cursor: null }),
      }),
    );
    await page.getByRole("tab", { name: "Following" }).click();
    await expect(
      page.getByText("Follow designers to see their Reels"),
    ).toBeVisible();
    await page.getByRole("link", { name: "Find Designers" }).click();
    await page.waitForURL("**/dashboard/explore");
    await page.goto("/dashboard/reels");
    await page.route("**/api/mock/v1/reels?*", (route) =>
      route.fulfill({
        status: 500,
        contentType: "application/json",
        body: "{}",
      }),
    );
    await page.reload();
    await expect(page.getByText("Couldn’t load Reels")).toBeVisible();
    await page.unroute("**/api/mock/v1/reels?*");
    await page.getByRole("button", { name: "Try Again" }).click();
    await expect(page.getByRole("link", { name: /Ankara Suit/ })).toBeVisible();
  });

  test("the loading skeleton shows before the first Reel", async ({ page }) => {
    await page.goto("/signin");
    await page.getByRole("button", { name: /continue with google/i }).click();
    await page.waitForURL("**/dashboard");
    await page.route("**/api/mock/v1/reels?*", async (route) => {
      await new Promise((r) => setTimeout(r, 800));
      await route.continue();
    });
    await page.goto("/dashboard/reels");
    await expect(
      page.getByRole("status", { name: "Loading Reels" }),
    ).toBeVisible();
    await expect(page.getByRole("link", { name: /Ankara Suit/ })).toBeVisible();
  });

  test("the look tag opens the look and the author opens the profile", async ({
    page,
  }) => {
    await openReels(page);
    await expect(
      page.getByRole("link", { name: /Ankara Suit/ }),
    ).toHaveAttribute("href", "/p/reel-ankara-suit");
    await expect(
      page.getByRole("link", { name: "Atelier Zainab", exact: true }),
    ).toHaveAttribute("href", "/dashboard/atelier.zainab");
  });

  test("no serious or critical accessibility violations", async ({ page }) => {
    await openReels(page);
    const results = await new AxeBuilder({ page })
      .include("[data-testid='reels-screen']")
      .withTags(["wcag2a", "wcag2aa"])
      .analyze();
    const blocking = results.violations.filter(
      (v) => v.impact === "serious" || v.impact === "critical",
    );
    expect(blocking.map((v) => v.id)).toEqual([]);
  });
});

test.describe("reduced motion", () => {
  test.use({
    viewport: { width: 1440, height: 900 },
    reducedMotion: "reduce",
  });

  test("does not autoplay: the track stays at zero and Play is offered", async ({
    page,
  }) => {
    await openReels(page);
    await page.waitForTimeout(1200);
    await expect(
      page.getByRole("progressbar", { name: "Playback position" }),
    ).toHaveAttribute("aria-valuenow", "0");
    await page.getByRole("button", { name: "Play" }).click();
    await expect(page.getByRole("button", { name: "Pause" })).toBeVisible();
  });
});

test.describe("tablet 1024", () => {
  test.use({ viewport: { width: 1024, height: 768 }, hasTouch: true });

  test("the player is 406 wide and the comments panel sits beside it", async ({
    page,
  }) => {
    await openReels(page);
    const box = await page.getByTestId("reel-player").boundingBox();
    expect(Math.abs(box!.width - 405)).toBeLessThan(3);
    await page.getByRole("button", { name: "Comment", exact: true }).click();
    const panel = await page
      .getByRole("region", { name: "Comments" })
      .boundingBox();
    expect(Math.abs(panel!.width - 340)).toBeLessThan(2);
    const after = await page.getByTestId("reel-player").boundingBox();
    expect(Math.abs(after!.width - box!.width)).toBeLessThan(2);
    expect(panel!.x).toBeGreaterThan(after!.x + after!.width);
    expect(panel!.x + panel!.width).toBeLessThanOrEqual(1024);
  });
});

test.describe("ipad portrait 744", () => {
  test.use({
    viewport: { width: 744, height: 1133 },
    hasTouch: true,
    isMobile: true,
    userAgent:
      "Mozilla/5.0 (iPad; CPU OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
  });

  test("comments open as a modal sheet and nothing overflows", async ({
    page,
  }) => {
    await openReels(page);
    const scroll = await page.evaluate(
      () => document.documentElement.scrollWidth <= window.innerWidth,
    );
    expect(scroll).toBe(true);
    await page.getByRole("button", { name: "Comment", exact: true }).click();
    await expect(page.getByRole("dialog")).toBeVisible();
    await page.keyboard.press("Escape");
    await expect(page.getByRole("dialog")).toHaveCount(0);
  });
});

test.describe("phone 390", () => {
  test.use({
    viewport: { width: 390, height: 844 },
    hasTouch: true,
    isMobile: true,
  });

  test("full-bleed player with the rail inside, the plus in the header and a comments sheet", async ({
    page,
  }) => {
    await openReels(page);
    const box = await page.getByTestId("reel-player").boundingBox();
    const main = await page.locator("#main").boundingBox();
    expect(Math.round(box!.width)).toBe(Math.round(main!.width));
    await expect(
      page.getByRole("button", { name: "Create" }).first(),
    ).toBeVisible();
    await expect(
      page.getByRole("navigation", { name: "Reel navigation" }),
    ).toHaveCount(0);
    const rail = await page
      .getByRole("group", { name: "Reel actions" })
      .boundingBox();
    expect(rail!.x + rail!.width).toBeLessThanOrEqual(390);
    await page.getByRole("button", { name: "Comment", exact: true }).click();
    await expect(page.getByRole("dialog")).toBeVisible();
    await page.getByRole("button", { name: "Close comments" }).click();
    await expect(page.getByRole("dialog")).toHaveCount(0);
  });
});
