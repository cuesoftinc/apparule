// Web area 2 journeys: Discover and post detail (pages.md B2, D-7; Figma
// Discover and Post Detail frames). TEST_MODE against the in-app mock; serial
// because the mock store is a singleton. States are forced with route
// interception: hang for loading, 500 for error.
import { expect, test, type Page } from "@playwright/test";
import { holdMockStore } from "./store-lock";

holdMockStore();
test.describe.configure({ mode: "serial" });

test.beforeEach(async ({ request }) => {
  const res = await request.post("/api/mock/v1/testing/reset");
  if (!res.ok()) throw new Error("mock store reset failed");
});

async function signIn(page: Page) {
  await page.goto("/signin");
  await page.getByRole("button", { name: /continue with google/i }).click();
  await page.waitForURL("**/dashboard");
}

async function openDiscover(page: Page) {
  await signIn(page);
  await page.goto("/dashboard/explore");
  await expect(page.getByTestId("looks-grid")).toBeVisible();
}

test.describe("desktop 1440", () => {
  test.use({ viewport: { width: 1440, height: 900 } });

  test("chip row, Runways and Events, Looks for You", async ({ page }) => {
    await openDiscover(page);
    const chips = page.getByRole("group", { name: "Filters" });
    await expect(chips.getByRole("button")).toHaveText([
      "Fits You",
      "All",
      "Women",
      "Men",
      "Ankara",
      "Aso Oke",
      "Lagos",
    ]);
    await expect(
      chips.getByRole("button", { name: "Fits You" }),
    ).toHaveAttribute("aria-pressed", "true");
    await expect(page.getByTestId("live-tile").first()).toBeVisible();
    expect(await page.getByTestId("live-tile").count()).toBeGreaterThan(0);
    await expect(page.getByTestId("live-tile").first()).toContainText("LIVE");
    await expect(
      page.getByRole("heading", { name: "Looks for You" }),
    ).toBeVisible();
    // four columns of the one picture tile (129.667:172), 2 px apart, in the scaffold's 1200 px column
    const tiles = page.getByTestId("looks-grid").locator("li");
    const a = await tiles.nth(0).boundingBox();
    const b = await tiles.nth(1).boundingBox();
    expect(Math.abs(a!.width - (1200 - 3 * 2) / 4)).toBeLessThan(0.5);
    expect(Math.abs(a!.height - (a!.width * 172) / 129.667)).toBeLessThan(0.75);
    expect(Math.round(b!.x - (a!.x + a!.width))).toBe(2);
  });

  test("a tile shows likes and comments on hover and on keyboard focus", async ({
    page,
  }) => {
    await openDiscover(page);
    const tile = page.getByTestId("looks-grid").getByRole("button").first();
    const stats = tile.getByTestId("hover-stats");
    await expect(stats).toHaveCSS("opacity", "0");
    await tile.hover();
    await expect(stats).toHaveCSS("opacity", "1");
    await page.mouse.move(5, 5);
    await tile.focus();
    await page.keyboard.press("Tab");
    await page.keyboard.press("Shift+Tab");
    await expect(stats).toHaveCSS("opacity", "1");
  });

  test("Near Me re-titles the grid and the chip reads Near Me", async ({
    page,
  }) => {
    await openDiscover(page);
    await page.getByRole("button", { name: "Lagos", exact: true }).click();
    await expect(page.getByRole("button", { name: "Near Me" })).toHaveAttribute(
      "aria-pressed",
      "true",
    );
    await expect(
      page.getByRole("heading", { name: "Looks Near You · Lagos" }),
    ).toBeVisible();
    await page.getByRole("button", { name: "Near Me" }).click();
    await expect(
      page.getByRole("heading", { name: "Looks for You" }),
    ).toBeVisible();
  });

  test("a category chip narrows the grid and All clears it", async ({
    page,
  }) => {
    await openDiscover(page);
    const all = await page.getByTestId("looks-grid").locator("li").count();
    await page.getByRole("button", { name: "Aso Oke" }).click();
    await expect
      .poll(() => page.getByTestId("looks-grid").locator("li").count())
      .toBeLessThan(all);
    await page.getByRole("button", { name: "All", exact: true }).click();
    await expect
      .poll(() => page.getByTestId("looks-grid").locator("li").count())
      .toBe(all);
  });

  test("Recent Searches opens on focus and runs a term", async ({ page }) => {
    await page.addInitScript(() => {
      window.localStorage.setItem(
        "apparule.explore.recent",
        JSON.stringify([
          { term: "Ankara gowns", kind: "search" },
          { term: "Zainab", kind: "designer" },
          { term: "Lagos designers", kind: "place" },
        ]),
      );
    });
    await openDiscover(page);
    const field = page.getByRole("textbox", { name: /search designers/i });
    await field.click();
    const list = page.getByRole("navigation", { name: "Recent searches" });
    await expect(list.getByRole("button")).toHaveCount(3);
    await list.getByRole("button", { name: "Ankara gowns" }).click();
    await expect(field).toHaveValue("Ankara gowns");
    await expect(
      page.getByRole("heading", { name: "Designers" }),
    ).toBeVisible();
    await expect(
      page.getByRole("heading", { name: "Looks", exact: true }),
    ).toBeVisible();
  });

  test("search results: Designers above Looks, Follow morphs, no match copy", async ({
    page,
  }) => {
    await openDiscover(page);
    const field = page.getByRole("textbox", { name: /search designers/i });
    await field.fill("amara");
    await field.press("Enter");
    const rows = page.getByRole("button", { name: "Follow", exact: true });
    await expect(
      page.getByRole("heading", { name: "Designers" }),
    ).toBeVisible();
    await expect(
      page.getByRole("heading", { name: "Looks", exact: true }),
    ).toBeVisible();
    if ((await rows.count()) > 0) {
      await rows.first().click();
      await expect(
        page.getByRole("button", { name: "Following" }).first(),
      ).toBeVisible();
    }
    await field.fill("zebra lace");
    await field.press("Enter");
    await expect(
      page.getByText("No designers match “zebra lace”."),
    ).toBeVisible();
    await expect(
      page.getByRole("heading", { name: "No looks match “zebra lace”" }),
    ).toBeVisible();
    await expect(
      page.getByText("Try a style, a fabric or a city."),
    ).toBeVisible();
    // no looks: one state, centred in the room under the Looks heading
    await expect(
      page.locator("[data-page-state]").getByRole("button", {
        name: "Clear Search",
        exact: true,
      }),
    ).toBeVisible();
    await page
      .getByRole("button", { name: "Clear search", exact: true })
      .click();
    await expect(page.getByTestId("looks-grid")).toBeVisible();
  });

  // Price bands show in the viewer's own currency, read from the browser's
  // region: this viewer's is the naira the API's bands are set in.
  test.describe("a viewer whose region prices in naira", () => {
    test.use({ locale: "en-NG" });

    test("Filters card: draft, Show Results, dot on the control, Reset", async ({
      page,
    }) => {
      await openDiscover(page);
      await page.getByRole("button", { name: "Filters" }).click();
      const card = page.getByRole("dialog", { name: "Filters" });
      await expect(
        card.getByRole("switch", { name: "Fits You" }),
      ).toBeChecked();
      await expect(
        card.getByRole("button", { name: "₦25,000 to ₦100,000" }),
      ).toBeVisible();
      await card.getByRole("button", { name: "Most Liked" }).click();
      await card.getByRole("button", { name: "Show Results" }).click();
      await expect(card).toBeHidden();
      await expect(page.getByTestId("filters-dot")).toBeVisible();
      await page.getByRole("button", { name: "Filters" }).click();
      await page.getByRole("button", { name: "Reset" }).click();
      await page.getByRole("button", { name: "Show Results" }).click();
      await expect(page.getByTestId("filters-dot")).toHaveCount(0);
    });
  });

  test("a post opens in the dialog: counts, thread, like, comment, Escape", async ({
    page,
  }) => {
    await openDiscover(page);
    const tile = page.getByTestId("looks-grid").getByRole("button").first();
    const tileName = (await tile.getAttribute("aria-label")) ?? "";
    await tile.click();
    const dialog = page.getByTestId("post-dialog");
    await expect(dialog).toBeVisible();
    const box = await dialog.boundingBox();
    expect(Math.round(box!.width)).toBe(1080);
    expect(Math.round(box!.height)).toBe(780);
    await expect(
      dialog.getByRole("heading", { name: "Post", exact: true }),
    ).toBeVisible();
    await expect(dialog.getByTestId("post-comment").first()).toBeVisible();
    const like = dialog.getByRole("button", { name: "Like", exact: true });
    await like.click();
    await expect(
      dialog.getByRole("button", { name: "Unlike" }),
    ).toHaveAttribute("aria-pressed", "true");
    await dialog.getByLabel("Add a comment").fill("Gorgeous work");
    await dialog.getByRole("button", { name: "Post comment" }).click();
    await expect(dialog.getByText("Gorgeous work")).toBeVisible();
    // the comment persisted: reload the post and read it back
    await page.keyboard.press("Escape");
    await expect(dialog).toBeHidden();
    await page
      .getByTestId("looks-grid")
      .getByRole("button", { name: tileName, exact: true })
      .first()
      .click();
    await expect(
      page.getByTestId("post-dialog").getByText("Gorgeous work"),
    ).toBeVisible();
  });

  test("reply under a comment and like a comment", async ({ page }) => {
    await openDiscover(page);
    await page.goto("/p/post-ankara-gown");
    const rows = page.getByTestId("post-comment");
    await expect(rows.first()).toBeVisible();
    const first = rows.first();
    await first.getByRole("button", { name: /^Reply to/ }).click();
    const composer = page.getByLabel("Add a comment");
    await expect(composer).toHaveValue(/^@\S+ $/);
    await composer.press("End");
    await composer.pressSequentially("on its way");
    await composer.press("Enter");
    await expect(page.getByText("on its way")).toBeVisible();
    const like = first.getByRole("button", { name: "Like comment" });
    await like.click();
    await expect(
      first.getByRole("button", { name: "Unlike comment" }),
    ).toBeVisible();
  });

  test("the dialog traps focus and returns it to the tile", async ({
    page,
  }) => {
    await openDiscover(page);
    const tile = page.getByTestId("looks-grid").getByRole("button").first();
    await tile.focus();
    await page.keyboard.press("Enter");
    await expect(page.getByTestId("post-dialog")).toBeVisible();
    for (let i = 0; i < 30; i++) await page.keyboard.press("Tab");
    expect(
      await page.evaluate(
        () =>
          document.activeElement?.closest('[data-testid="post-dialog"]') !==
          null,
      ),
    ).toBe(true);
    await page.keyboard.press("Escape");
    await expect(tile).toBeFocused();
  });

  test("loading, offline error with Try Again", async ({ page, context }) => {
    await signIn(page);
    await page.route("**/api/mock/v1/explore**", () => {
      /* never answered */
    });
    await page.goto("/dashboard/explore");
    await expect(page.getByTestId("looks-loading")).toBeVisible();
    await page.unroute("**/api/mock/v1/explore**");
    await page.route("**/api/mock/v1/explore**", (route) =>
      route.fulfill({
        status: 500,
        contentType: "application/json",
        body: JSON.stringify({ error: { code: "internal", message: "down" } }),
      }),
    );
    await page.reload();
    await expect(
      page.getByRole("heading", { name: "Couldn't load Discover" }),
    ).toBeVisible();
    await page.unroute("**/api/mock/v1/explore**");
    await page.getByRole("button", { name: "Try Again" }).click();
    await expect(page.getByTestId("looks-grid")).toBeVisible();
    await context.setOffline(true);
    await page.reload().catch(() => undefined);
    await context.setOffline(false);
  });

  test("reduced motion removes the hover and press transitions", async ({
    page,
  }) => {
    await page.emulateMedia({ reducedMotion: "reduce" });
    await openDiscover(page);
    const stats = page
      .getByTestId("looks-grid")
      .getByRole("button")
      .first()
      .getByTestId("hover-stats");
    await expect(stats).toHaveCSS("transition-property", "none");
    await expect(page.getByTestId("live-tile").first()).toHaveCSS(
      "transition-property",
      "none",
    );
  });
});

test.describe("permalink", () => {
  test.use({ viewport: { width: 1440, height: 900 } });

  test("signed in: inside the rail, the Post bar, media 579 wide", async ({
    page,
  }) => {
    await signIn(page);
    await page.goto("/p/post-ankara-gown");
    await expect(page.getByTestId("post-detail")).toBeVisible();
    await expect(page.getByRole("button", { name: "Back" })).toBeVisible();
    await expect(
      page.locator('nav[aria-label^="Primary"]:visible'),
    ).toBeVisible();
    const media = await page.getByTestId("post-detail-media").boundingBox();
    expect(Math.round(media!.width)).toBe(579);
  });

  test("signed out: nav, Sign In to Request, the thread but no composer", async ({
    page,
  }) => {
    await page.goto("/p/post-ankara-gown");
    await expect(
      page.getByRole("link", { name: "Sign In to Request" }),
    ).toBeVisible();
    // the nav and the banner both carry the link
    await expect(
      page.getByRole("link", { name: "Get the App" }).first(),
    ).toBeVisible();
    await expect(page.getByTestId("post-comment").first()).toBeVisible();
    await expect(page.getByLabel("Add a comment")).toHaveCount(0);
    await page.getByRole("link", { name: "Sign In to Request" }).click();
    await page.waitForURL("**/signin");
  });
});

test.describe("permalink on iPad portrait", () => {
  for (const width of [744, 768, 834]) {
    for (const signedIn of [true, false]) {
      test(`${width} ${signedIn ? "signed in" : "signed out"}: no horizontal overflow`, async ({
        page,
      }) => {
        await page.setViewportSize({ width, height: 1024 });
        if (signedIn) await signIn(page);
        await page.goto("/p/post-ankara-gown");
        await expect(
          page.getByTestId("post-detail-media").first(),
        ).toBeVisible();
        const overflow = await page.evaluate(
          () => document.documentElement.scrollWidth - window.innerWidth,
        );
        expect(overflow).toBeLessThanOrEqual(0);
      });
    }
  }
});

test.describe("tablet 1024 and phone 390", () => {
  test("1024: the rail is compact and the grid keeps four columns", async ({
    page,
  }) => {
    await page.setViewportSize({ width: 1024, height: 768 });
    await openDiscover(page);
    const tiles = page.getByTestId("looks-grid").locator("li");
    const a = await tiles.nth(0).boundingBox();
    const b = await tiles.nth(3).boundingBox();
    expect(Math.abs(a!.y - b!.y)).toBeLessThan(1);
    await page.getByTestId("looks-grid").getByRole("button").first().click();
    const dialog = page.getByTestId("post-dialog");
    const box = await dialog.boundingBox();
    // 32 px clear of the rail and of the right edge: centred beside the rail
    expect(Math.round(box!.width)).toBe(888);
    expect(Math.round(box!.x - 72)).toBe(
      Math.round(1024 - box!.x - box!.width),
    );
  });

  test("390: three columns, chips scroll sideways, the post is a page with comments in a sheet", async ({
    page,
  }) => {
    await page.setViewportSize({ width: 390, height: 844 });
    await openDiscover(page);
    const tiles = page.getByTestId("looks-grid").locator("li");
    const a = await tiles.nth(0).boundingBox();
    const c = await tiles.nth(2).boundingBox();
    const d = await tiles.nth(3).boundingBox();
    expect(Math.abs(a!.y - c!.y)).toBeLessThan(1);
    expect(d!.y).toBeGreaterThan(a!.y);
    const overflow = await page.evaluate(
      () => document.documentElement.scrollWidth > window.innerWidth,
    );
    expect(overflow).toBe(false);
    await page.getByTestId("looks-grid").getByRole("button").first().click();
    const dialog = page.getByTestId("post-dialog");
    await expect(dialog.getByRole("button", { name: "Back" })).toBeVisible();
    await expect(dialog.getByTestId("comment-list")).toHaveCount(0);
    await dialog.getByText(/^View all \d+ comments$/).click();
    const sheet = page.getByRole("dialog", { name: "Comments" });
    await expect(sheet.getByTestId("post-comment").first()).toBeVisible();
    const field = sheet.getByLabel("Add a comment");
    await field.fill("From my phone");
    await field.press("Enter");
    await expect(sheet.getByText("From my phone")).toBeVisible();
  });
});
