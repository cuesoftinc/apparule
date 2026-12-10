// The split pages of the live area (Events, Fashion Weeks) and their
// siblings [7 Dec 2026, review of the desktop pass]. Fails when:
// - an item's own route has no h1, or more than one, at any width (393 to
//   1440): under 880 the item's title row is the page's, from 880 the list's;
// - a loading page is not the split it loads into (list beside the pane from
//   880, both drawn as skeletons, at the loaded page's places);
// - the event pane's primary action is cut by the pane's bottom edge;
// - a week card is lit at 744 to 879, where no pane shows it;
// - a week card's counts disagree with its page, or the week's empty state
//   leads back to the page the person is on;
// - a card, a tile, a chip row or a ghost link leaves the content edge, or
//   week cards and tiles are a different gap apart;
// - the phone header moves: the back arrow 16 px in, the row 76 tall.
import { expect, test, type Page } from "@playwright/test";

const EVENT = "/dashboard/events/evt-ankara-night-market";
const WEEK = "/dashboard/fashion-weeks/africa-fashion-week-nigeria";

async function signIn(page: Page) {
  await page.goto("/signin");
  await page.getByRole("button", { name: /continue with google/i }).click();
  await page.waitForURL("**/dashboard");
}

const touch = (width: number) => width < 1024;
const sizeFor = (width: number) => ({
  width,
  height: width < 744 ? 852 : touch(width) ? 1133 : 900,
});

for (const width of [393, 744, 834, 1024, 1440]) {
  test.describe(`${width}`, () => {
    if (touch(width)) test.use({ hasTouch: true });
    for (const [route, item, list] of [
      [EVENT, "Event", "Events"],
      [WEEK, "Fashion Week", "Fashion Weeks"],
    ] as const) {
      test(`${width} ${route}: one h1`, async ({ page }) => {
        await page.setViewportSize(sizeFor(width));
        await signIn(page);
        await page.goto(route);
        const h1 = page.getByRole("heading", { level: 1 });
        await expect(h1).toHaveCount(1);
        await expect(h1).toHaveText(width < 880 ? item : list);
      });
    }
  });
}

const SPLITS = [
  {
    route: "/dashboard/events",
    api: (u: URL) => u.pathname === "/api/mock/v1/events",
    list: "events-list-pane",
    pane: "event-pane",
    skeletons: ["events-skeleton", "event-skeleton"],
  },
  {
    route: "/dashboard/fashion-weeks",
    api: (u: URL) => u.pathname === "/api/mock/v1/fashion-weeks",
    list: "fashion-weeks-list-pane",
    pane: "fashion-week-pane",
    skeletons: ["fashion-weeks-skeleton", "fashion-week-skeleton"],
  },
];

for (const width of [1024, 1280, 1440]) {
  for (const split of SPLITS) {
    test(`${width} ${split.route}: loading is the split it loads into`, async ({
      page,
    }) => {
      await page.setViewportSize({ width, height: 900 });
      await signIn(page);
      const boxes = async () => {
        const list = (await page.getByTestId(split.list).boundingBox())!;
        const pane = (await page.getByTestId(split.pane).boundingBox())!;
        return [list.x, list.width, pane.x, pane.width].map(Math.round);
      };
      await page.route(split.api, () => undefined);
      await page.goto(split.route);
      for (const id of split.skeletons) {
        await expect(page.getByTestId(id)).toBeVisible();
      }
      const loading = await boxes();
      await page.unroute(split.api);
      await page.reload();
      await expect(page.getByTestId(split.skeletons[0]!)).toBeHidden();
      await expect(
        page.getByTestId(split.pane).locator("h2, img").first(),
      ).toBeVisible();
      expect(loading).toEqual(await boxes());
    });
  }
}

for (const width of [744, 834, 1024, 1280, 1440]) {
  test.describe(`${width} events loading`, () => {
    if (touch(width)) test.use({ hasTouch: true });
    test(`${width} Events: the row skeletons sit where the rows load`, async ({
      page,
    }) => {
      await page.setViewportSize(sizeFor(width));
      await signIn(page);
      const rows = (id: string) =>
        page.evaluate((testId) => {
          const pane = document.querySelector(
            '[data-testid="events-list-pane"]',
          )!;
          return [...pane.querySelectorAll(`[data-testid="${testId}"]`)].map(
            (el) => {
              const r = el.getBoundingClientRect();
              return { top: Math.round(r.top), height: Math.round(r.height) };
            },
          );
        }, id);
      const api = (u: URL) => u.pathname === "/api/mock/v1/events";
      await page.route(api, () => undefined);
      await page.goto("/dashboard/events");
      await expect(page.getByTestId("events-skeleton")).toBeVisible();
      const bones = await rows("event-row-skeleton");
      await page.unroute(api);
      await page.reload();
      await expect(page.getByTestId("event-row").first()).toBeVisible();
      const loaded = await rows("event-row");
      expect(bones.length).toBeGreaterThan(1);
      expect(loaded.length).toBeGreaterThan(1);
      // the first row, its height and the pitch to the next line of rows
      expect(Math.abs(bones[0]!.top - loaded[0]!.top)).toBeLessThanOrEqual(1);
      expect(
        Math.abs(bones[0]!.height - loaded[0]!.height),
      ).toBeLessThanOrEqual(1);
      const across = width < 880 ? 2 : 1;
      if (bones.length > across && loaded.length > across) {
        expect(
          Math.abs(
            bones[across]!.top -
              bones[0]!.top -
              (loaded[across]!.top - loaded[0]!.top),
          ),
        ).toBeLessThanOrEqual(1);
      }
    });
  });
}

test("1440 x 900: the event's primary action sits whole on the pane's foot", async ({
  page,
}) => {
  await page.setViewportSize({ width: 1440, height: 900 });
  await signIn(page);
  await page.goto("/dashboard/events");
  const pane = page.getByTestId("event-pane");
  const foot = pane.getByTestId("event-foot");
  await expect(foot.getByRole("button")).toBeVisible();
  const p = (await pane.boundingBox())!;
  const f = (await foot.getByRole("button").boundingBox())!;
  expect(f.y).toBeGreaterThanOrEqual(p.y);
  expect(f.y + f.height).toBeLessThanOrEqual(p.y + p.height + 1);
});

for (const width of [744, 834, 1024]) {
  test.describe(`${width} weeks`, () => {
    if (touch(width)) test.use({ hasTouch: true });
    test(`${width}: a week card is lit only where the pane shows it`, async ({
      page,
    }) => {
      await page.setViewportSize(sizeFor(width));
      await signIn(page);
      await page.goto("/dashboard/fashion-weeks");
      const card = page.getByTestId("fashion-week-card").first();
      await expect(card).toBeVisible();
      const fill = await card.evaluate(
        (el) => getComputedStyle(el).backgroundColor,
      );
      if (width < 880) expect(fill).toBe("rgba(0, 0, 0, 0)");
      else expect(fill).not.toBe("rgba(0, 0, 0, 0)");
    });
  });
}

test("1440: a filtered week's counts match its pane, and its empty state leads on", async ({
  page,
}) => {
  await page.setViewportSize({ width: 1440, height: 900 });
  await signIn(page);
  await page.goto("/dashboard/fashion-weeks");
  await page.getByRole("button", { name: "Ghana", exact: true }).click();
  const card = page
    .getByTestId("fashion-weeks-list-pane")
    .getByTestId("fashion-week-card");
  await expect(card).toHaveCount(1);
  await expect(card).toContainText("0 runways · 0 events");
  // a week with nothing to show offers no View Shows, on the card as in the pane
  await expect(card).not.toContainText("View Shows");
  const pane = page.getByTestId("fashion-week-pane");
  await expect(pane.getByText("No runways or events yet")).toBeVisible();
  await expect(
    pane.getByRole("link", { name: "Browse Events" }),
  ).toHaveAttribute("href", "/dashboard/events");
});

test("1440 Runways: cards, tiles, chips and See All share the content edges and one gap", async ({
  page,
}) => {
  await page.setViewportSize({ width: 1440, height: 900 });
  await signIn(page);
  await page.goto("/dashboard/live");
  await expect(page.getByTestId("live-tile").first()).toBeVisible();
  const r = await page.evaluate(() => {
    const col = document
      .querySelector("[data-page-content]")!
      .getBoundingClientRect();
    const rect = (el: Element | null) => el!.getBoundingClientRect();
    const chips = rect(
      document.querySelector('[aria-label="Filter runways"] button'),
    );
    const tiles = [
      ...document.querySelectorAll('[data-testid="live-tile"]'),
    ].map(rect);
    const covers = [
      ...document.querySelectorAll(
        '[data-testid="fashion-week-card"] > span:first-child',
      ),
    ].map(rect);
    const seeAll = [
      ...document.querySelectorAll("main section a, main section button"),
    ]
      .filter((el) => /See All/.test(el.textContent ?? ""))
      .map((el) => rect(el.querySelector("span")));
    return {
      left: col.left,
      right: col.right,
      chips: chips.left,
      tile: tiles[0]!.left,
      tileGap: tiles[1]!.left - tiles[0]!.right,
      cover: covers[0]!.left,
      coverGap: covers[1]!.left - covers[0]!.right,
      seeAll: seeAll.map((b) => b.right),
    };
  });
  expect(Math.round(r.chips - r.left)).toBe(0);
  expect(Math.round(r.tile - r.left)).toBe(0);
  expect(Math.round(r.cover - r.left)).toBe(0);
  expect(Math.round(r.coverGap)).toBe(Math.round(r.tileGap));
  expect(r.seeAll.length).toBeGreaterThan(0);
  for (const right of r.seeAll)
    expect(Math.abs(right - r.right)).toBeLessThanOrEqual(1);
});

test("744 Events: the list is laid out for the width, two rows across", async ({
  page,
}) => {
  await page.setViewportSize({ width: 744, height: 1133 });
  await signIn(page);
  await page.goto("/dashboard/events");
  const rows = page.getByTestId("event-row");
  await expect(rows.nth(1)).toBeVisible();
  const a = (await rows.nth(0).boundingBox())!;
  const b = (await rows.nth(1).boundingBox())!;
  expect(Math.round(a.y)).toBe(Math.round(b.y));
  expect(b.x).toBeGreaterThan(a.x + a.width);
});

test.describe("393 phone header", () => {
  test.use({ hasTouch: true });
  for (const route of [
    "/dashboard/live",
    "/dashboard/events",
    "/dashboard/fashion-weeks",
    WEEK,
  ]) {
    test(`${route}: the arrow 16 px in on a 76 px row`, async ({ page }) => {
      await page.setViewportSize({ width: 393, height: 852 });
      await signIn(page);
      await page.goto(route);
      const back = page
        .getByRole("link", { name: /^Back to/ })
        .filter({ visible: true });
      await expect(back).toHaveCount(1);
      const box = (await back.boundingBox())!;
      expect(Math.round(box.x)).toBe(16);
      const row = (await back.locator("xpath=..").boundingBox())!;
      expect(Math.round(row.height)).toBe(76);
    });
  }
});
