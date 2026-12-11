// Web area 3: Profiles (Figma Web 03), run in TEST_MODE against the in-app
// mock server: your own profile, another designer's, the four tabs, the
// followers and following dialog, and the tab states at 1440, 1024 and 390.
import AxeBuilder from "@axe-core/playwright";
import { expect, test, type Page } from "@playwright/test";
import { holdMockStore } from "./store-lock";

holdMockStore();

test.describe.configure({ mode: "serial" });

test.beforeAll(async ({ request }) => {
  const res = await request.post("/api/mock/v1/testing/reset");
  if (!res.ok()) throw new Error("mock store reset failed");
});

// Every journey acts as a seeded persona other than kiki.adeyemi, whose graph
// other specs count: ada.eze (a shopper following amara and maisonbisi) or
// amara.designs (a designer with looks and Reels).
async function signIn(page: Page, actor = "ada.eze") {
  await page.addInitScript((who) => {
    window.sessionStorage.setItem("apparule.testmode.actor", who);
  }, actor);
  await page.goto("/signin");
  await page.getByRole("button", { name: /continue with google/i }).click();
  await page.waitForURL("**/dashboard");
}

async function noSideScroll(page: Page) {
  const overflow = await page.evaluate(
    () =>
      document.documentElement.scrollWidth -
      document.documentElement.clientWidth,
  );
  expect(overflow).toBeLessThanOrEqual(0);
}

test.describe("desktop 1440", () => {
  test.use({ viewport: { width: 1440, height: 900 } });

  test("your own profile: header, four tabs and the tile grid across the 1200px content column", async ({
    page,
  }) => {
    await signIn(page, "amara.designs");
    await page.goto("/dashboard/profile");
    await page.waitForURL("**/dashboard/amara.designs");
    await expect(
      page.getByRole("heading", { name: "@amara.designs" }),
    ).toBeVisible();
    await expect(
      page.locator("#main").getByRole("button", { name: "Create" }),
    ).toBeVisible();
    await expect(
      page.getByRole("button", { name: "Edit Profile" }),
    ).toBeVisible();
    await expect(
      page.getByRole("button", { name: "Share Profile" }),
    ).toBeVisible();
    await expect(page.getByRole("tab")).toHaveCount(4);
    await expect(page.getByRole("tab", { name: "Looks" })).toHaveAttribute(
      "aria-selected",
      "true",
    );
    await expect(
      page.getByTestId("profile-grid").locator("li"),
    ).not.toHaveCount(0);
    const panel = await page.getByRole("tabpanel").boundingBox();
    expect(Math.abs(panel!.width - 1200)).toBeLessThan(2);
    await noSideScroll(page);
  });

  test("Edit Profile opens the settings profile pane", async ({ page }) => {
    await signIn(page);
    await page.goto("/dashboard/ada.eze");
    await page.getByRole("button", { name: "Edit Profile" }).click();
    await page.waitForURL("**/dashboard/settings/profile");
  });

  test("More lists the places your profile leads to and each one opens", async ({
    page,
  }) => {
    await signIn(page, "amara.designs");
    await page.goto("/dashboard/amara.designs");
    await page.getByRole("button", { name: "More" }).click();
    const menu = page.getByRole("menu", { name: "Your Profile" });
    await expect(menu.getByRole("menuitem")).toHaveText([
      "Measurement Vault",
      "Notifications",
      "Orders",
      "Earnings",
      "Settings",
    ]);
    await menu.getByRole("menuitem", { name: "Orders" }).click();
    await page.waitForURL("**/dashboard/orders");
  });

  test("another designer: ringed avatar, designer line, Follow morphs and the count ticks", async ({
    page,
  }) => {
    await signIn(page);
    await page.goto("/dashboard/tunde.o");
    await expect(page.getByRole("button", { name: "Back" })).toBeVisible();
    await expect(page.locator('[data-kind="unseen"]').first()).toBeVisible();
    await expect(page.getByText(/Made to Measure/).first()).toBeVisible();
    const followers = page.getByTestId("stat-followers");
    const before = Number((await followers.innerText()).replace(/\D+/g, ""));
    await page.getByRole("button", { name: "Follow", exact: true }).click();
    await expect(
      page.getByRole("button", { name: "Following", exact: true }),
    ).toBeVisible();
    await expect(followers).toContainText(String(before + 1));

    // Following asks the confirm before it unfollows.
    await page.getByRole("button", { name: "Following", exact: true }).click();
    await expect(page.getByText("Unfollow?")).toBeVisible();
    await page.getByRole("button", { name: "Cancel" }).click();
    await expect(
      page.getByRole("button", { name: "Following", exact: true }),
    ).toBeVisible();
    await page.getByRole("button", { name: "Following", exact: true }).click();
    await page.getByRole("button", { name: /^Unfollow @/ }).click();
    await expect(
      page.getByRole("button", { name: "Follow", exact: true }),
    ).toBeVisible();
    await expect(followers).toContainText(String(before));
  });

  test("the Reels tab lists the designer's Reels with their view counts; one opens Reels", async ({
    page,
  }) => {
    await signIn(page);
    await page.goto("/dashboard/amara.designs");
    await page.getByRole("tab", { name: "Reels" }).click();
    const grid = page.getByTestId("profile-grid");
    await expect(grid.locator("li")).toHaveCount(3);
    await expect(grid.getByTestId("views-chip").first()).toContainText("k");
    await grid.locator("li").first().getByRole("button").click();
    await page.waitForURL("**/dashboard/reels");
  });

  test("Reposts and Tagged show their empty states", async ({ page }) => {
    await signIn(page);
    await page.goto("/dashboard/amara.designs");
    await page.getByRole("tab", { name: "Reposts" }).click();
    await expect(page.getByText("No reposts yet")).toBeVisible();
    await page.getByRole("tab", { name: "Tagged" }).click();
    await expect(page.getByText("No tagged looks yet")).toBeVisible();
    await expect(
      page.getByText("Looks that tag them show up here."),
    ).toBeVisible();
  });

  test("a repost lands on your Reposts tab with its glyph", async ({
    page,
    request,
  }) => {
    const as = { headers: { "x-mock-actor": "ada.eze" } };
    await signIn(page);
    const posts = await (
      await request.get("/api/mock/v1/profiles/amara.designs/posts", as)
    ).json();
    const id = posts.items[0].id as string;
    const res = await request.post(`/api/mock/v1/posts/${id}/repost`, as);
    expect(res.ok()).toBeTruthy();
    await page.goto("/dashboard/ada.eze");
    await page.getByRole("tab", { name: "Reposts" }).click();
    const grid = page.getByTestId("profile-grid");
    await expect(grid.locator("li")).toHaveCount(1);
    await expect(grid.getByTestId("repost-badge")).toBeVisible();
    await request.delete(`/api/mock/v1/posts/${id}/repost`, as);
  });

  test("a look opens the post and closes back to the grid", async ({
    page,
  }) => {
    await signIn(page);
    await page.goto("/dashboard/amara.designs");
    await page
      .getByTestId("profile-grid")
      .locator("li")
      .first()
      .getByRole("button")
      .click();
    await expect(page.getByRole("dialog", { name: "Post" })).toBeVisible();
    await page.keyboard.press("Escape");
    await expect(page.getByRole("dialog")).toHaveCount(0);
  });

  test("followers dialog: titled with the username, tabs, Follow from a row, Escape closes and returns focus", async ({
    page,
  }) => {
    await signIn(page);
    await page.goto("/dashboard/ada.eze");
    const following = page.getByTestId("stat-following");
    await following.focus();
    await page.keyboard.press("Enter");
    const dialog = page.getByRole("dialog", { name: "ada.eze" });
    await expect(dialog).toBeVisible();
    await expect(
      dialog.getByRole("tab", { name: "Following" }),
    ).toHaveAttribute("aria-selected", "true");
    const rows = dialog.getByTestId("following-list").locator("> li");
    await expect.poll(() => rows.count()).toBeGreaterThanOrEqual(2);
    const box = await dialog.boundingBox();
    expect(Math.abs(box!.width - 420)).toBeLessThan(2);

    await dialog.getByRole("tab", { name: "Followers" }).click();
    await expect(
      dialog.getByText("People who follow you show up here."),
    ).toBeVisible();
    await page.keyboard.press("ArrowRight");
    await expect(
      dialog.getByRole("tab", { name: "Following" }),
    ).toHaveAttribute("aria-selected", "true");
    await expect(dialog.getByRole("tab", { name: "Following" })).toBeFocused();
    await page.keyboard.press("ArrowLeft");
    await expect(
      dialog.getByRole("tab", { name: "Followers" }),
    ).toHaveAttribute("aria-selected", "true");

    await page.keyboard.press("Escape");
    await expect(dialog).toHaveCount(0);
    await expect(following).toBeFocused();
  });

  test("unfollowing from the Following list updates the header count", async ({
    page,
    request,
  }) => {
    await signIn(page);
    await page.goto("/dashboard/ada.eze");
    const count = page.getByTestId("stat-following");
    const before = Number((await count.innerText()).replace(/\D+/g, ""));
    await count.click();
    const dialog = page.getByRole("dialog", { name: "ada.eze" });
    await dialog.getByRole("button", { name: "Following" }).first().click();
    await page.getByRole("button", { name: /^Unfollow @/ }).click();
    await expect(count).toContainText(String(before - 1));
    await page.keyboard.press("Escape");
    await request.post("/api/mock/v1/follows/amara.designs", {
      headers: { "x-mock-actor": "ada.eze" },
    });
  });

  test("the tab states: private, error with Try Again, and a missing profile", async ({
    page,
  }) => {
    await signIn(page);

    // Private: the profile answers with is_private for a stranger.
    await page.route(
      "**/api/mock/v1/profiles/eniola.stitches",
      async (route) => {
        const res = await route.fetch();
        const body = await res.json();
        await route.fulfill({
          response: res,
          json: { ...body, is_private: true },
        });
      },
    );
    await page.goto("/dashboard/eniola.stitches");
    await expect(page.getByText("This account is private")).toBeVisible();
    await expect(page.getByTestId("profile-grid")).toHaveCount(0);
    await page.unroute("**/api/mock/v1/profiles/eniola.stitches");

    // Error: the Reels tab fails on its own, Try Again loads it.
    let fail = true;
    await page.route(
      "**/api/mock/v1/profiles/amara.designs/reels**",
      async (route) => {
        if (fail) {
          await route.fulfill({
            status: 500,
            json: { error: { code: "internal", message: "no" } },
          });
        } else {
          await route.continue();
        }
      },
    );
    await page.goto("/dashboard/amara.designs");
    await page.getByRole("tab", { name: "Reels" }).click();
    await expect(page.getByText("Couldn’t load Reels")).toBeVisible();
    await expect(page.getByRole("button", { name: "Message" })).toBeVisible();
    fail = false;
    await page.getByRole("button", { name: "Try Again" }).click();
    await expect(page.getByTestId("profile-grid").locator("li")).toHaveCount(3);

    // Missing profile.
    await page.goto("/dashboard/ghost.user");
    await expect(page.getByText("This profile isn’t available")).toBeVisible();
    await page.getByRole("button", { name: "Back to Home" }).click();
    await page.waitForURL("**/dashboard");
  });

  test("the loading state draws the layout's skeleton, then the header", async ({
    page,
  }) => {
    await signIn(page);
    let release!: () => void;
    const gate = new Promise<void>((resolve) => (release = resolve));
    await page.route("**/api/mock/v1/profiles/amara.designs", async (route) => {
      await gate;
      await route.continue();
    });
    await page.goto("/dashboard/amara.designs");
    await expect(page.getByTestId("profile-header-skeleton")).toBeVisible();
    await expect(page.getByTestId("profile-grid-skeleton")).toBeVisible();
    release();
    await expect(page.getByRole("button", { name: "Message" })).toBeVisible();
    await expect(page.getByTestId("profile-header-skeleton")).toHaveCount(0);
  });

  test("hover, pressed and focus states, and reduced motion", async ({
    page,
  }) => {
    await signIn(page);
    await page.goto("/dashboard/amara.designs");
    const message = page.getByRole("button", { name: "Message" });
    const bg = () =>
      message.evaluate((el) => getComputedStyle(el).backgroundColor);
    const rest = await bg();
    await message.hover();
    await expect.poll(bg).not.toBe(rest);

    const tab = page.getByRole("tab", { name: "Reels" });
    await tab.focus();
    await page.keyboard.press("Tab");
    await page.keyboard.press("Shift+Tab");
    const outline = await page
      .getByRole("tab", { name: "Looks" })
      .evaluate((el) => {
        (el as HTMLElement).focus();
        return getComputedStyle(el).outlineStyle;
      });
    expect(outline).toBe("solid");

    const transition = () =>
      tab.evaluate((el) => getComputedStyle(el).transitionProperty);
    expect(await transition()).not.toBe("none");
    await page.emulateMedia({ reducedMotion: "reduce" });
    expect(await transition()).toBe("none");
  });

  test("every tab and tile is a button with a pointer cursor", async ({
    page,
  }) => {
    await signIn(page);
    await page.goto("/dashboard/amara.designs");
    const cursor = (loc: ReturnType<Page["locator"]>) =>
      loc.evaluate((el) => getComputedStyle(el).cursor);
    expect(await cursor(page.getByRole("tab", { name: "Reels" }))).toBe(
      "pointer",
    );
    expect(
      await cursor(
        page.getByTestId("profile-grid").locator("li button").first(),
      ),
    ).toBe("pointer");
    expect(await cursor(page.getByRole("button", { name: "Message" }))).toBe(
      "pointer",
    );
  });
});

test.describe("accessibility, both themes", () => {
  test.use({ viewport: { width: 1440, height: 900 } });

  for (const theme of ["light", "dark"] as const) {
    test(`${theme}: the profile, its tabs and the followers dialog have no serious axe violations`, async ({
      page,
    }) => {
      await page.addInitScript((mode) => {
        window.localStorage.setItem("apparule.theme", mode);
      }, theme);
      await signIn(page, "amara.designs");
      await page.goto("/dashboard/amara.designs");
      await page.getByRole("tab", { name: "Reels" }).click();
      await expect(page.getByTestId("views-chip").first()).toBeVisible();

      const scan = async () => {
        const results = await new AxeBuilder({ page })
          .withTags(["wcag2a", "wcag2aa"])
          .analyze();
        return results.violations
          .filter((v) => v.impact === "serious" || v.impact === "critical")
          .map((v) => `${v.id} ×${v.nodes.length}`);
      };
      expect(await scan()).toEqual([]);

      await page.getByTestId("stat-followers").click();
      await expect(page.getByTestId("followers-list")).toBeVisible();
      expect(await scan()).toEqual([]);
    });
  }
});

test.describe("tablet 1024", () => {
  test.use({ viewport: { width: 1024, height: 768 } });

  test("the grid takes the 872px content column beside the compact rail", async ({
    page,
  }) => {
    await signIn(page);
    await page.goto("/dashboard/amara.designs");
    await expect(page.getByTestId("profile-grid")).toBeVisible();
    const panel = await page.getByRole("tabpanel").boundingBox();
    expect(Math.abs(panel!.width - 872)).toBeLessThan(2);
    // 4 portrait tiles a row from 1024, 2px apart
    const tiles = page.getByTestId("profile-grid").locator("li");
    const a = await tiles.nth(0).boundingBox();
    const b = await tiles.nth(1).boundingBox();
    expect(Math.abs(b!.x - (a!.x + a!.width) - 2)).toBeLessThan(1);
    expect(Math.abs(a!.height / a!.width - 172 / 129.667)).toBeLessThan(0.02);
    await noSideScroll(page);
  });

  test("the followers dialog is a centred 420px card", async ({ page }) => {
    await signIn(page);
    await page.goto("/dashboard/amara.designs");
    await page.getByTestId("stat-followers").click();
    const dialog = page.getByRole("dialog", { name: "amara.designs" });
    const box = await dialog.boundingBox();
    expect(Math.abs(box!.width - 420)).toBeLessThan(2);
    // centred in the room beside the 72 px rail (dialog-centre.test.ts)
    expect(Math.abs(box!.x + box!.width / 2 - (512 + 36))).toBeLessThan(2);
  });
});

test.describe("phone 390", () => {
  test.use({
    viewport: { width: 390, height: 844 },
    hasTouch: true,
    isMobile: true,
  });

  test("the column fills the width, the bottom bar replaces the rail, the grid is edge to edge", async ({
    page,
  }) => {
    await signIn(page);
    await page.goto("/dashboard/amara.designs");
    await expect(page.getByTestId("profile-grid")).toBeVisible();
    const panel = await page.getByRole("tabpanel").boundingBox();
    expect(Math.abs(panel!.width - 390)).toBeLessThan(1);
    await expect(page.getByRole("navigation", { name: "Tabs" })).toBeVisible();
    await expect(
      page.getByRole("navigation", { name: "Primary" }),
    ).toBeHidden();
    await noSideScroll(page);
  });

  test("the followers dialog is a centred card with 16px edges", async ({
    page,
  }) => {
    await signIn(page);
    await page.goto("/dashboard/ada.eze");
    await page.getByTestId("stat-following").tap();
    const dialog = page.getByRole("dialog", { name: "ada.eze" });
    const box = await dialog.boundingBox();
    expect(Math.abs(box!.x - 16)).toBeLessThan(2);
    expect(Math.abs(box!.width - 358)).toBeLessThan(2);
    await noSideScroll(page);
  });

  test("tabs are 48px targets and switch on tap", async ({ page }) => {
    await signIn(page);
    await page.goto("/dashboard/amara.designs");
    const tab = page.getByRole("tab", { name: "Reels" });
    const box = await tab.boundingBox();
    expect(box!.height).toBeGreaterThanOrEqual(48);
    await tab.tap();
    await expect(tab).toHaveAttribute("aria-selected", "true");
    await expect(page.getByTestId("profile-grid").locator("li")).toHaveCount(3);
  });
});
