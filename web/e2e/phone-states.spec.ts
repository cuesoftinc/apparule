// Phones keep their phone layouts [7 Dec 2026, C87 brief]: at 393 the empty
// and error states of Runways, Events, Fashion Weeks and Discover sit where
// the phone screens drew them before the desktop pass (bcb9182b). A live
// page that is one state is a screen-tall column with 40 px of foot, its
// state centred between the phone header and that foot; Discover's error is
// centred in a 60vh box under the search. The desktop pass moved the live
// states up 28 px (the scaffold's 6rem phone foot and its state padding)
// and Discover's error down 71 px; this fails on either.
import { expect, test, type Page } from "@playwright/test";

const W = 393;
const H = 852;

test.use({ viewport: { width: W, height: H }, hasTouch: true, isMobile: true });

async function signIn(page: Page) {
  await page.goto("/signin");
  await page.getByRole("button", { name: /continue with google/i }).click();
  await page.waitForURL("**/dashboard");
}

const empty = { items: [], next_cursor: null };

const LIVE: {
  name: string;
  route: string;
  api: string;
  emptyBody: Record<string, unknown>;
  alsoEmpty?: string[];
}[] = [
  {
    name: "Runways",
    route: "/dashboard/live",
    api: "**/api/mock/v1/live",
    emptyBody: { now: [], upcoming: [], replays: [] },
    alsoEmpty: ["**/api/mock/v1/fashion-weeks"],
  },
  {
    name: "Events",
    route: "/dashboard/events",
    api: "**/api/mock/v1/events**",
    emptyBody: empty,
  },
  {
    name: "Fashion Weeks",
    route: "/dashboard/fashion-weeks",
    api: "**/api/mock/v1/fashion-weeks",
    emptyBody: { items: [] },
  },
];

/** The state block's centre and the bottom of the phone header above it. */
const read = (page: Page) =>
  page.evaluate(() => {
    const state = document.querySelector("[data-page-state]")!;
    const block = state.firstElementChild!.getBoundingClientRect();
    // Discover draws no phone header: its search toolbar leads the page
    const header = [...document.querySelectorAll("[data-page] header")].find(
      (h) => h.getBoundingClientRect().height > 0,
    );
    const toolbar = document.querySelector("[data-page-toolbar]");
    // Events keeps its My Tickets row under the header: the state is centred in the room below it
    const yours = document.querySelector('[data-testid="your-events"]');
    const headerBottom = header ? header.getBoundingClientRect().bottom : null;
    return {
      centre: block.top + block.height / 2,
      headerBottom:
        headerBottom !== null && yours
          ? Math.max(headerBottom, yours.getBoundingClientRect().bottom)
          : headerBottom,
      toolbarBottom: toolbar ? toolbar.getBoundingClientRect().bottom : null,
    };
  });

for (const p of LIVE) {
  for (const state of ["empty", "error"] as const) {
    test(`393 ${p.name} ${state}: the state sits where the phone drew it`, async ({
      page,
    }) => {
      await signIn(page);
      await page.route(p.api, (route) =>
        route.request().method() !== "GET"
          ? route.continue()
          : state === "error"
            ? route.fulfill({ status: 500, json: { error: "down" } })
            : route.fulfill({ json: p.emptyBody }),
      );
      for (const also of p.alsoEmpty ?? []) {
        await page.route(also, (route) =>
          route.fulfill({ json: { items: [] } }),
        );
      }
      await page.goto(p.route);
      await page.locator("[data-page-state]").first().waitFor();
      await page.waitForTimeout(300);
      const r = await read(page);
      expect(r.headerBottom, "the phone header was read").not.toBeNull();
      const want = (r.headerBottom! + (H - 40)) / 2;
      expect(
        Math.abs(r.centre - want),
        `centre ${Math.round(r.centre)}, the phone's ${Math.round(want)}`,
      ).toBeLessThanOrEqual(2);
    });
  }
}

test("393 Discover error: centred in the 60vh box under the search", async ({
  page,
}) => {
  await signIn(page);
  await page.route("**/api/mock/v1/explore**", (route) =>
    route.fulfill({ status: 500, json: { error: "down" } }),
  );
  await page.goto("/dashboard/explore");
  await page.locator("[data-page-state]").first().waitFor();
  await page.waitForTimeout(300);
  const r = await read(page);
  expect(r.toolbarBottom).not.toBeNull();
  const want = r.toolbarBottom! + (0.6 * H) / 2;
  expect(
    Math.abs(r.centre - want),
    `centre ${Math.round(r.centre)}, the phone's ${Math.round(want)}`,
  ).toBeLessThanOrEqual(2);
});
