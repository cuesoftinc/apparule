// W3 dashboard journeys (design.md §8.4, web-implementation.md §7), run in
// TEST_MODE against the in-app mock server. Serial: the mock store is a
// module singleton shared by every test in this file — journeys build on
// the seeded narrative in order.
import { expect, test, type Page } from "@playwright/test";
import { addPickup, chooseShipping } from "./shipping-choice";
import { holdMockStore } from "./store-lock";

holdMockStore();
test.describe.configure({ mode: "serial" });

// The store is dev-persistent — reseed so journeys start from the canonical
// narrative even when Playwright reuses a running dev server.
test.beforeAll(async ({ request }) => {
  const res = await request.post("/api/mock/v1/testing/reset");
  if (!res.ok()) throw new Error("mock store reset failed");
});

// One tiny valid JPEG — uploads must survive the next/image optimizer.
const TINY_JPEG = Buffer.from(
  "/9j/4AAQSkZJRgABAQEAYABgAAD/2wBDAAgGBgcGBQgHBwcJCQgKDBQNDAsLDBkSEw8UHRofHh0aHBwgJC4nICIsIxwcKDcpLDAxNDQ0Hyc5PTgyPC4zNDL/wAALCAABAAEBAREA/8QAFAABAAAAAAAAAAAAAAAAAAAACf/EABQQAQAAAAAAAAAAAAAAAAAAAAD/2gAIAQEAAD8AVN//2Q==",
  "base64",
);

async function signIn(page: Page) {
  await page.goto("/signin");
  await page.getByRole("button", { name: /continue with google/i }).click();
  await page.waitForURL("**/dashboard");
}

test.use({ viewport: { width: 1440, height: 900 } });

test("semantic landmarks: every dashboard screen renders one <main> and the primary <nav>", async ({
  page,
}) => {
  await signIn(page);
  const routes = [
    "/dashboard",
    "/dashboard/explore",
    "/dashboard/orders",
    "/dashboard/orders/req-apr-1042",
    "/dashboard/orders/req-apr-1042/thread",
    "/dashboard/orders/req-apr-1042/details",
    "/dashboard/orders/req-apr-1042/dispute",
    "/dashboard/vault",
    "/dashboard/create",
    "/dashboard/kiki.adeyemi",
    "/dashboard/amara.designs",
    "/dashboard/settings",
    "/dashboard/settings/notifications",
    "/dashboard/settings/privacy",
    "/dashboard/settings/account",
    "/dashboard/admin/moderation",
    "/dashboard/designer/onboarding",
    "/dashboard/earnings",
  ];
  for (const route of routes) {
    await page.goto(route);
    await expect(page.locator("main"), `${route} has one <main>`).toHaveCount(
      1,
    );
    await expect(
      // Prefix match: rail labels are distinct per instance
      // ("Primary" / "Primary, compact" — landmark rules).
      page.locator('nav[aria-label^="Primary"]:visible'),
      `${route} shows the primary nav`,
    ).toHaveCount(1);
  }
});

// Runs BEFORE the B1 journey (serial file): the journey follows tunde,
// which grows the feed past the canonical 7-post seed this test paginates.
test("B1 MI-6: infinite scroll — failed page retries, skeleton ×2, caught-up", async ({
  page,
}) => {
  // The feed reads 4 at a time here so the 7-post seed pages. The first
  // cursor request FAILS (transient network); subsequent ones are slowed so
  // the MI-6 skeletons are observable.
  let cursorCalls = 0;
  await page.route(
    (url) => url.pathname.endsWith("/api/mock/v1/feed"),
    async (route) => {
      const url = new URL(route.request().url());
      url.searchParams.set("limit", "4");
      if (!url.searchParams.has("cursor")) {
        await route.continue({ url: url.toString() });
        return;
      }
      cursorCalls += 1;
      if (cursorCalls === 1) {
        await route.abort("connectionfailed");
        return;
      }
      await new Promise((resolve) => setTimeout(resolve, 700));
      await route.continue({ url: url.toString() });
    },
  );
  await signIn(page);

  const cards = page.getByTestId("feed-list").locator("> li");
  // First ranked page (MI-6 page size 4 over the 7-post seeded feed).
  await expect(cards).toHaveCount(4);

  // Walking toward the end crosses the 3-from-end observer → prefetch;
  // the aborted page surfaces the explicit retry control (PR #103) —
  // the feed must not silently stop at an incomplete page.
  await cards.last().scrollIntoViewIfNeeded();
  const retry = page.getByTestId("feed-load-more-retry");
  await expect(retry).toBeVisible();
  await expect(cards).toHaveCount(4);

  // Retry → skeleton ×2 while the page is in flight → cards append.
  await retry.click();
  await expect(page.getByTestId("feed-loading-more")).toBeVisible();
  await expect(cards).toHaveCount(7);
  await expect(page.getByTestId("feed-loading-more")).toHaveCount(0);

  // Cursor exhausted → the MI-6 caught-up divider.
  await cards.last().scrollIntoViewIfNeeded();
  await expect(page.getByText(/all caught up/i)).toBeVisible();
});

test("B1 journey: like/save/follow → request stepper → order → quote → pay → escrow-held → thread MI-17", async ({
  page,
  request,
}) => {
  await signIn(page);

  // Feed renders the followed designers' posts (seed narrative).
  const feed = page.getByTestId("feed-list");
  await expect(feed).toBeVisible();
  const firstCard = page.getByTestId("post-card").first();

  // MI-2 like (optimistic) + MI-3 save. exact: true — Playwright's default
  // substring matching would let "Like" match "Unlike".
  await firstCard.getByRole("button", { name: /^Like(,|$)/ }).click();
  await expect(
    firstCard.getByRole("button", { name: /^Unlike(,|$)/ }),
  ).toBeVisible();
  await firstCard.getByRole("button", { name: "Save", exact: true }).click();
  await expect(
    firstCard.getByRole("button", { name: "Remove from saved" }),
  ).toBeVisible();

  // MI-7 follow morph in the right-column suggestions (tunde is seeded).
  const suggestions = page.getByLabel("Suggested designers");
  await suggestions.getByRole("button", { name: "Follow" }).first().click();
  await expect(
    suggestions.getByRole("button", { name: "Following" }).first(),
  ).toBeVisible();

  // MI-10 request stepper on the aso-oke post (no open seeded order).
  const asoOke = page.getByTestId("post-card").filter({ hasText: "aso-oke" });
  await asoOke.getByRole("button", { name: "Request this outfit" }).click();
  await expect(page.getByTestId("stepper-step-1")).toBeVisible();
  await page.getByRole("button", { name: "Continue" }).click();
  // Step 2 delivery pre-fills from the most recent order.
  await expect(page.getByTestId("stepper-step-2")).toBeVisible();
  await expect(page.getByLabel("Recipient name")).toHaveValue(/Kiki/);
  await page.getByRole("button", { name: "Continue" }).click();
  await expect(page.getByTestId("stepper-step-3")).toBeVisible();
  await page.getByTestId("stepper-submit").click();

  // Success: confetti + View order → the order exists in the mock store.
  // The dialog title reads "Request Sent"; the body heading "Request sent".
  await expect(page.getByText("Request sent", { exact: true })).toBeVisible();
  await page.getByRole("link", { name: "View order" }).click();
  await page.waitForURL("**/dashboard/orders/*");
  const orderId = page.url().split("/").pop()!;
  await expect(
    page.getByText("Requested", { exact: true }).first(),
  ).toBeVisible();

  // Designer quotes via the mock actor seam (x-mock-actor honored in TEST_MODE).
  const quoteRes = await request.post(
    `/api/mock/v1/requests/${orderId}/quote`,
    {
      headers: { "x-mock-actor": "maisonbisi" },
      data: { quote_cents: 7_000_000, currency: "NGN", due_at: "2026-08-30" },
    },
  );
  expect(quoteRes.status()).toBe(200);

  // Customer chooses a carrier rate, then pays → escrow-held (MI-15).
  await addPickup(request, "maisonbisi");
  await page.reload();
  await chooseShipping(page);
  await page.getByRole("button", { name: /^Pay ₦/ }).click();
  await expect(page.getByTestId("order-banner")).toContainText(
    "Payment received",
  );

  // MI-17: sending a message raises the typing pulse, then the scripted reply.
  await page.getByRole("button", { name: "Message Designer" }).click();
  await page.waitForURL("**/thread");
  await page.getByLabel(/Message maisonbisi/).fill("Can't wait!");
  await page.getByRole("button", { name: "Send" }).click();
  await expect(page.getByTestId("thread-typing")).toBeVisible();
  await expect(page.getByText(/reply properly shortly/)).toBeVisible({
    timeout: 5_000,
  });
  // B3 frame: every delivered bubble carries its send time beneath it
  // ("14:05" today, dated when older).
  await expect(
    page.getByTestId("order-thread").locator("time").first(),
  ).toBeVisible();
});

test("entity-nav: feed author links + detail header + comment authors navigate to profiles", async ({
  page,
}) => {
  await signIn(page);

  // B1 feed card: the header avatar+username is a real anchor to the
  // designer profile (the web sibling of the mobile PostCard author bug).
  const firstAuthor = page.getByTestId("post-author-link").first();
  const href = await firstAuthor.getAttribute("href");
  expect(href).toMatch(/^\/dashboard\/[a-z0-9._]+$/);
  await firstAuthor.click();
  await page.waitForURL(`**${href}`);
  await expect(page.getByRole("heading", { level: 1 })).toContainText(
    href!.split("/").pop()!,
  );

  // Post detail: header link wraps the avatar too (no dead zone), and
  // comment rows carry author links.
  await page.goBack();
  await page
    .getByRole("button", { name: /View all \d+ comments/ })
    .first()
    .click();
  const detailAuthor = page.getByTestId("detail-author-link");
  await expect(detailAuthor).toBeVisible();
  expect(await detailAuthor.getAttribute("href")).toMatch(/^\/dashboard\//);
  await expect(detailAuthor.locator("span").last()).toBeVisible(); // username inside the link
  // the post page lists its comments with its own rows (Figma Comments Sheet State): the avatar is the row's first profile link
  const commentAvatar = page
    .getByTestId("post-comment")
    .first()
    .getByRole("link", { name: /'s profile$/ });
  await expect(commentAvatar).toBeVisible();
  expect(await commentAvatar.getAttribute("href")).toMatch(/^\/dashboard\//);
});

test("B3: the seeded list covers all ten lifecycle states", async ({
  page,
}) => {
  await signIn(page);
  await page.goto("/dashboard/orders");
  const list = page.getByTestId("orders-list");
  for (const label of [
    "Requested",
    "Quoted",
    "Paid",
    "In Progress",
    "Shipped",
    "Delivered",
    "Refunded",
    "Declined",
    "Disputed",
    "Cancelled",
  ]) {
    await expect(
      list.getByText(label, { exact: true }).first(),
      `state pill ${label}`,
    ).toBeVisible();
  }
});

test("B2 explore: Fits You and Near Me rank without dropping posts; Newest leads with the newest post", async ({
  page,
}) => {
  await signIn(page);
  await page.goto("/dashboard/explore");
  // Discover is built from the Figma frames (0043c7e8): the Looks grid, the
  // chip row and the Filters card replaced the turnaround chip.
  const grid = page.getByTestId("looks-grid");
  await expect(grid).toBeVisible();
  const tiles = grid.locator("li");
  const tileImgs = grid.locator("li img");
  await expect(tiles.first()).toBeVisible();
  const total = await tiles.count();

  // Fits You is on: it ranks by the viewer's city (kiki is Lagos-based), so
  // the Abuja designer's atelier post comes last — and still renders: ranking
  // is never a hard gate (pages.md B2).
  await expect(tileImgs.first()).not.toHaveAttribute("alt", /atelier/);
  await expect(tileImgs.last()).toHaveAttribute("alt", /atelier/);

  // The city chip reads Near Me once tapped; the ranking keeps every post.
  await page.getByRole("button", { name: "Lagos", exact: true }).click();
  await expect(page.getByRole("button", { name: "Near Me" })).toHaveAttribute(
    "aria-pressed",
    "true",
  );
  await expect(tiles).toHaveCount(total);
  await expect(tileImgs.last()).toHaveAttribute("alt", /atelier/);
  await page.getByRole("button", { name: "Near Me" }).click();

  // Sort by Newest: the newest post — the Abuja atelier — leads.
  await page.getByRole("button", { name: "Filters" }).click();
  const card = page.getByRole("dialog", { name: "Filters" });
  await card.getByRole("button", { name: "Newest" }).click();
  await card.getByRole("button", { name: "Show Results" }).click();
  await expect(card).toBeHidden();
  await expect(tileImgs.first()).toHaveAttribute("alt", /atelier/);
  await expect(tiles).toHaveCount(total);
});

test("create menu: rail Create opens a menu with Story for a buyer", async ({
  page,
}) => {
  await signIn(page);
  const rail = page.locator('nav[aria-label="Primary"]:visible');
  const create = rail.getByRole("button", { name: "Create" });
  await expect(create).toHaveAttribute("aria-haspopup", "menu");
  await create.click();

  const menu = page.getByRole("menu", { name: "Create" });
  await expect(menu).toBeVisible();
  await expect(menu.getByRole("menuitem")).toHaveText(["Story"]);

  await page.keyboard.press("Escape");
  await expect(menu).toBeHidden();
  await expect(create).toBeFocused();
});

test("B5/B8: creator upsell → Become a Designer → payout account with Paystack states → publish → profile grid", async ({
  page,
}) => {
  await signIn(page);

  // Non-creator sees the upsell (B5).
  await page.goto("/dashboard/create");
  await page.getByTestId("become-designer").click();
  await page.waitForURL("**/dashboard/designer/onboarding");

  // Become a Designer (Figma Web 09): brand name, location, link, terms.
  await page.getByLabel("Brand Name").fill("Kiki Ade Studio");
  await page.getByLabel("Location").fill("Lagos, Nigeria");
  await page.getByLabel("Instagram or Website").fill("@kikiadestudio");
  await page
    .getByRole("checkbox", { name: "I agree to the Designer terms" })
    .click();
  await page.getByRole("button", { name: "Submit Application" }).click();
  await expect(page.getByText("Welcome, designer")).toBeVisible();

  // Payout Account: mismatch fixture (00…) → error; then the resolved name.
  await page.goto("/dashboard/settings/payout");
  await page.getByRole("combobox", { name: "Bank" }).click();
  await page.getByRole("option", { name: "Guaranty Trust Bank" }).click();
  await page.getByLabel("Account Number").fill("0012345678");
  await page.getByRole("button", { name: "Continue" }).click();
  await expect(page.getByTestId("resolution-error")).toContainText(
    /Could not resolve/,
  );
  await page.getByRole("button", { name: "Try Again" }).click();
  await page.getByLabel("Account Number").fill("0123456789");
  await page.getByRole("button", { name: "Continue" }).click();
  await expect(page.getByTestId("resolved-name")).toContainText("KIKI ADEYEMI");
  await page.getByRole("button", { name: "Confirm Account" }).click();
  await page.waitForURL("**/dashboard/earnings");
  await expect(page.getByTestId("payout-status-chip")).toContainText(
    "GTBank ••6789 Verified",
  );

  // Composer unlocks (auth context refreshed) → publish to the feed store.
  await page.goto("/dashboard/create");
  await page.getByTestId("media-input").setInputFiles({
    name: "look.jpg",
    mimeType: "image/jpeg",
    buffer: TINY_JPEG,
  });
  await expect(page.getByTestId("composer-tiles")).toBeVisible();
  await page.getByLabel("Caption").fill("First drop — ankara wrap dress.");
  await page.getByLabel("Turnaround").fill("14");
  await expect(page.getByTestId("composer-publish")).toBeEnabled();
  await page.getByTestId("composer-publish").click();
  await expect(page.getByText("Outfit published")).toBeVisible();
  await page.waitForURL("**/dashboard");

  // The post lands on the designer's own B6 grid.
  await page.goto("/dashboard/kiki.adeyemi");
  await expect(page.getByTestId("profile-grid").locator("li")).toHaveCount(1);

  // Counts survive onboarding: the header derives from the follow graph, so
  // completing designer onboarding must NOT zero it (live bug 2026-07-22:
  // the fresh DESIGNER_PROFILE's stored zeros shadowed the graph while the
  // graph-backed sheets kept the real lists). kiki's graph at this point in
  // the serial file: amara + maisonbisi (seed) + tunde (B1 journey).
  await expect(page.getByTestId("stat-following")).toContainText("3");
  await expect(page.getByTestId("stat-followers")).toContainText("0");
  // Header == dialog: the count opens a list of exactly that many rows.
  await page.getByTestId("stat-following").click();
  await expect(page.getByTestId("following-list").locator("> li")).toHaveCount(
    3,
  );
});

test("B6 own profile: the avatar is the plain Own Add ring, no freshness ring (MI-11, Decided 2026-07-20)", async ({
  page,
}) => {
  await signIn(page);
  // /dashboard/profile redirects to the canonical own-profile route.
  await page.goto("/dashboard/profile");
  await page.waitForURL("**/dashboard/kiki.adeyemi");
  // The freshness ring is a vault-header affordance (design.md §2 MI-11): the
  // profile avatar is the Story Ring's Own Add kind (photo and plus badge).
  await expect(page.locator('[data-kind="own-add"]').first()).toBeVisible();
  await expect(page.locator('[data-ring="amber"]')).toHaveCount(0);
  await expect(page.locator('[data-ring="gradient"]')).toHaveCount(0);
});
