// Every page and state the profile, settings, moderation and under-review
// lane owns, as one list the phone-parity lock and the picture walks share.
// Each scenario signs in as a seeded persona, forces its state with route
// interception (hang for loading, 500 for error, empty items for empty) and
// waits for something every version of the page draws.
import { expect as baseExpect, type Page, type Route } from "@playwright/test";

// the dev server under a loaded machine can take a few seconds per page
const expect = baseExpect.configure({ timeout: 15_000 });

export interface Scenario {
  name: string;
  actor?: string;
  path: string;
  /** Routes held before the page loads. */
  setup?: (page: Page) => Promise<unknown>;
  /** Clicks after the page loads, then the wait. */
  after?: (page: Page) => Promise<void>;
  ready: (page: Page) => Promise<void>;
  /** The state is a loading skeleton (others wait for every skeleton to go). */
  loading?: true;
}

const fail = (route: Route) =>
  route.fulfill({
    status: 500,
    contentType: "application/json",
    body: JSON.stringify({ error: { code: "internal", message: "x" } }),
  });
const hang = () => new Promise<void>(() => undefined);
const empty = (route: Route) =>
  route.fulfill({ json: { items: [], next_cursor: null } });

const PROFILE = "**/api/mock/v1/profiles/amara.designs";
const QUEUE = "**/api/mock/v1/moderation/queue*";
const REVIEW = "**/api/mock/v1/me/under-review/*";
const CONSENT = "**/api/mock/v1/consent";

const grid = (page: Page) =>
  expect(page.getByTestId("profile-grid")).toBeVisible();
const text = (t: string | RegExp) => (page: Page) =>
  expect(page.getByText(t).first()).toBeVisible();
const testId = (id: string) => (page: Page) =>
  expect(page.getByTestId(id).first()).toBeVisible();
/** A settings pane drawn with its data (no skeleton left in it). */
const paneReady = async (page: Page, pane: string) => {
  const el = page.getByTestId(`${pane}-pane`);
  await expect(el).toBeVisible();
  await expect(el.locator('[aria-busy="true"]')).toHaveCount(0);
};

export const SCENARIOS: Scenario[] = [
  {
    name: "01-profile-own-designer",
    actor: "amara.designs",
    path: "/dashboard/profile",
    ready: grid,
  },
  {
    name: "02-profile-own-tagged-empty",
    actor: "amara.designs",
    path: "/dashboard/profile",
    after: (p) => p.getByRole("tab", { name: "Tagged" }).click(),
    ready: text("No tagged looks yet"),
  },
  {
    name: "03-profile-own-shopper",
    actor: "ada.eze",
    path: "/dashboard/profile",
    ready: (p) =>
      expect(p.getByRole("button", { name: "Edit Profile" })).toBeVisible(),
  },
  {
    name: "04-profile-other-designer",
    actor: "ada.eze",
    path: "/dashboard/amara.designs",
    ready: grid,
  },
  {
    name: "05-profile-followers-dialog",
    actor: "ada.eze",
    path: "/dashboard/amara.designs",
    after: async (p) => {
      await grid(p);
      await p.getByTestId("stat-followers").click();
    },
    ready: (p) => expect(p.getByRole("dialog")).toBeVisible(),
  },
  {
    name: "06-profile-more-menu",
    actor: "amara.designs",
    path: "/dashboard/profile",
    after: async (p) => {
      await grid(p);
      await p.getByRole("button", { name: "More" }).click();
    },
    ready: (p) => expect(p.getByRole("menu")).toBeVisible(),
  },
  {
    name: "07-profile-loading",
    loading: true,
    actor: "ada.eze",
    path: "/dashboard/amara.designs",
    setup: (p) => p.route(PROFILE, hang),
    ready: testId("profile-header-skeleton"),
  },
  {
    name: "08-profile-error",
    actor: "ada.eze",
    path: "/dashboard/amara.designs",
    setup: (p) => p.route(PROFILE, fail),
    ready: (p) =>
      expect(p.getByRole("button", { name: "Try Again" })).toBeVisible(),
  },
  {
    name: "09-profile-not-found",
    actor: "ada.eze",
    path: "/dashboard/ghost.user",
    ready: text("This profile isn’t available"),
  },
  {
    name: "10-profile-private",
    actor: "ada.eze",
    path: "/dashboard/eniola.stitches",
    setup: (p) =>
      p.route("**/api/mock/v1/profiles/eniola.stitches", async (route) => {
        const res = await route.fetch();
        const body = await res.json();
        await route.fulfill({
          response: res,
          json: { ...body, is_private: true },
        });
      }),
    ready: text("This account is private"),
  },
  {
    name: "11-profile-tab-error",
    actor: "ada.eze",
    path: "/dashboard/amara.designs",
    setup: (p) => p.route(`${PROFILE}/reels**`, fail),
    after: async (p) => {
      await grid(p);
      await p.getByRole("tab", { name: "Reels" }).click();
    },
    ready: text("Couldn’t load Reels"),
  },
  {
    name: "12-settings-index",
    path: "/dashboard/settings",
    ready: async (p) => {
      await expect(
        p.getByRole("navigation", { name: "Settings" }),
      ).toBeVisible();
      await expect(p.locator('[aria-busy="true"]')).toHaveCount(0);
    },
  },
  ...(
    [
      ["13-settings-edit-profile", "/dashboard/settings/profile", "profile"],
      ["14-settings-account", "/dashboard/settings/account", "account"],
      [
        "15-settings-notifications",
        "/dashboard/settings/notifications",
        "notifications",
      ],
      ["16-settings-privacy", "/dashboard/settings/privacy", "privacy"],
      ["17-settings-location", "/dashboard/settings/location", "location"],
      [
        "18-settings-appearance",
        "/dashboard/settings/appearance",
        "appearance",
      ],
      ["19-settings-designer", "/dashboard/settings/designer", "designer"],
      ["20-settings-payout", "/dashboard/settings/payout", "payout"],
      [
        "21-settings-delete-account",
        "/dashboard/settings/account/delete",
        "delete",
      ],
      ["22-settings-earnings", "/dashboard/earnings", "earnings"],
    ] as const
  ).map(([name, path, pane]): Scenario => ({
    name,
    path,
    ready: (p) => paneReady(p, pane),
  })),
  {
    name: "23-settings-loading",
    loading: true,
    path: "/dashboard/settings",
    setup: (p) => p.route(CONSENT, hang),
    // from 880 the list's skeleton is hidden and the pane's shows
    ready: (p) =>
      expect(
        p.getByLabel("Loading").locator("visible=true").first(),
      ).toBeVisible(),
  },
  {
    name: "24-settings-error",
    path: "/dashboard/settings",
    setup: (p) => p.route(CONSENT, fail),
    ready: (p) =>
      expect(
        p.getByText("Couldn't load settings").locator("visible=true").first(),
      ).toBeVisible(),
  },
  {
    name: "25-moderation",
    path: "/dashboard/admin/moderation",
    ready: (p) => expect(p.getByTestId("queue-row").first()).toBeVisible(),
  },
  {
    name: "26-moderation-loading",
    loading: true,
    path: "/dashboard/admin/moderation",
    setup: (p) => p.route(QUEUE, hang),
    ready: (p) => expect(p.getByLabel("Loading").first()).toBeVisible(),
  },
  {
    name: "27-moderation-empty",
    path: "/dashboard/admin/moderation",
    setup: (p) => p.route(QUEUE, empty),
    ready: text("No open reports"),
  },
  {
    name: "28-moderation-error",
    path: "/dashboard/admin/moderation",
    setup: (p) => p.route(QUEUE, fail),
    ready: text("Couldn’t load the queue"),
  },
  {
    name: "29-review",
    path: "/dashboard/review/post-review-1",
    ready: text("What Happens Next"),
  },
  {
    name: "30-review-loading",
    loading: true,
    path: "/dashboard/review/post-review-1",
    setup: (p) => p.route(REVIEW, hang),
    ready: (p) => expect(p.getByLabel("Loading").first()).toBeVisible(),
  },
  {
    name: "31-review-error",
    path: "/dashboard/review/post-review-1",
    setup: (p) => p.route(REVIEW, fail),
    ready: text("Couldn’t load this review"),
  },
  {
    name: "33-moderation-denied",
    actor: "tunde.o",
    path: "/dashboard/admin/moderation",
    ready: text("Moderation is for Apparule staff"),
  },
  {
    name: "34-review-denied",
    actor: "tunde.o",
    path: "/dashboard/review/post-review-1",
    ready: text("You can’t view this review"),
  },
  {
    name: "35-profile-own-staff",
    path: "/dashboard/profile",
    ready: grid,
  },
  {
    name: "36-moderation-report-alone",
    path: "/dashboard/admin/moderation?report=rep-1",
    ready: (p) => expect(p.getByTestId("report-detail")).toBeVisible(),
  },
  {
    name: "37-settings-payout-designer",
    actor: "amara.designs",
    path: "/dashboard/settings/payout",
    ready: (p) => paneReady(p, "payout"),
  },
  {
    name: "38-settings-earnings-designer",
    actor: "amara.designs",
    path: "/dashboard/earnings",
    ready: async (p) => {
      await paneReady(p, "earnings");
      await expect(p.getByTestId("balance-card")).toBeVisible();
    },
  },
];

export async function signInAs(page: Page, actor?: string) {
  await page.addInitScript((who) => {
    if (who) window.sessionStorage.setItem("apparule.testmode.actor", who);
  }, actor ?? null);
  await page.goto("/signin");
  await page.getByRole("button", { name: /continue with google/i }).click();
  await page.waitForURL("**/dashboard");
}

export async function openScenario(page: Page, s: Scenario) {
  await signInAs(page, s.actor);
  if (s.setup) await s.setup(page);
  await page.goto(s.path);
  if (s.after) await s.after(page);
  await s.ready(page);
  if (!s.loading)
    await expect(page.locator('[class*="shimmer"]:visible')).toHaveCount(0);
  // fonts, pictures and the 120 ms transitions settle
  await page.evaluate(() => document.fonts.ready);
  await page.waitForTimeout(400);
}
