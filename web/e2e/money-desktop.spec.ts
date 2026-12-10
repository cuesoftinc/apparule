// The money pages are designed for the screen they are on [7 Dec 2026]:
// "it's like you didn't take time to really design the platform for each
// screen size". The page frame is locked in desktop-scaffold.spec.ts; this
// spec fails, from 744, when the Orders or Ads Manager list does not mark the
// open item beside it (or keeps a phone drill-in chevron there), when an
// order's drill-in pane has no arrow back to the order or a pane's content
// leaves the page's content edges, when the order thread's composer is below
// the fold or a message draws under it, when a loading skeleton does not put
// its blocks where the loaded page puts them, when a console step or aside
// insets its text from the edge its dividers start on, when the run dates
// touch, when sibling pages at iPad portrait start their content or titles
// at different places, when a wide order card parts the status from its
// price, or when a money pane in Settings marks the wrong row, pins its
// submit away from the form, or draws its empty and error states unlike the
// rest. Each check was broken once and seen to fail (see the falsify tests).
import { expect, test, type Page } from "@playwright/test";
import { holdMockStore } from "./store-lock";

holdMockStore();

const DESIGNER = "amara.designs";
const ORDER = "/dashboard/orders/req-apr-1042";
const HEIGHT: Record<number, number> = { 744: 1133, 834: 1194, 393: 852 };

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

// The ads console reads seeded campaigns another suite may have ended or paid.
test.beforeEach(async ({ request }) => {
  const res = await request.post("/api/mock/v1/testing/reset-ads");
  expect(res.ok()).toBe(true);
});

const size = (page: Page, width: number) =>
  page.setViewportSize({ width, height: HEIGHT[width] ?? 900 });

type Box = { x: number; y: number; width: number; height: number };
const box = async (page: Page, selector: string): Promise<Box> => {
  const loc = page.locator(selector).first();
  await expect(loc).toBeVisible();
  // a step's skeleton gives way to the loaded step: read the box that stays
  let b = await loc.boundingBox();
  for (let i = 0; !b && i < 20; i += 1) {
    await page.waitForTimeout(250);
    b = await loc.boundingBox();
  }
  if (!b) throw new Error(`no box for ${selector}`);
  return b;
};
const right = (b: Box) => b.x + b.width;
const bottom = (b: Box) => b.y + b.height;

/** The visible left of a lucide glyph: its path less half the stroke. */
const glyphLeft = (page: Page, selector: string) =>
  page
    .locator(selector)
    .first()
    .evaluate((el) => {
      const path = el.querySelector("svg path, svg polyline")!;
      const stroke = parseFloat(getComputedStyle(path).strokeWidth || "0");
      return path.getBoundingClientRect().left - stroke / 2;
    });

const pageEdges = async (page: Page) => {
  const c = await box(page, "[data-page-content]");
  return { left: c.x, right: right(c) };
};

/** Tops (and lefts) of a container's children, to compare two layouts. */
const blocks = (page: Page, selector: string) =>
  page
    .locator(selector)
    .first()
    .evaluate((el) =>
      [...el.children]
        .map((k) => k.getBoundingClientRect())
        .filter((b) => b.height > 0)
        .map((b) => [
          Math.round(b.left),
          Math.round(b.top),
          Math.round(b.height),
        ]),
    );

const hang = (page: Page, glob: string) =>
  page.route(glob, (route) =>
    route.request().method() === "GET"
      ? new Promise<void>(() => undefined)
      : route.continue(),
  );

test.describe("the open item is marked beside its list", () => {
  for (const width of [880, 1024, 1440] as const) {
    test(`${width}: Orders marks the open order`, async ({ page }) => {
      await size(page, width);
      await signIn(page);
      await page.goto("/dashboard/orders");
      const cards = page.locator("[data-testid=orders-list] a");
      await expect(cards.first()).toBeVisible();
      await expect(cards.first()).toHaveAttribute("aria-current", "true");
      const bg = (i: number) =>
        cards.nth(i).evaluate((el) => getComputedStyle(el).backgroundColor);
      expect(await bg(0)).not.toBe(await bg(1));
      await cards.nth(1).click();
      await expect(cards.nth(1)).toHaveAttribute("aria-current", "true");
      await expect(cards.first()).not.toHaveAttribute("aria-current", "true");
    });

    test(`${width}: Ads Manager marks the open campaign, rows lose the chevron`, async ({
      page,
    }) => {
      await size(page, width);
      await signIn(page, DESIGNER);
      await page.goto("/dashboard/ads");
      await expect(page.getByTestId("campaign-detail")).toHaveAttribute(
        "data-state",
        "ready",
      );
      const rows = page.locator(
        'section[aria-label="Your campaigns"] [data-testid=campaign-row]',
      );
      await expect(rows.first()).toHaveAttribute("aria-current", "true");
      const rowBg = (i: number) =>
        rows.nth(i).evaluate((el) => getComputedStyle(el).backgroundColor);
      expect(await rowBg(0)).not.toBe(await rowBg(1));
      // the detail opens beside the row: no drill-in chevron on any row
      await expect(
        rows.locator("svg.lucide-chevron-right:visible"),
      ).toHaveCount(0);
      // a status filter opens its own first campaign, marked in the list
      await page.getByRole("button", { name: "Ended", exact: true }).click();
      await expect(rows.first()).toHaveAttribute("aria-current", "true");
      await expect(page.getByTestId("campaign-detail")).toContainText(
        await rows.first().locator("span.truncate").first().innerText(),
      );
    });
  }

  test("744: the list stands alone, rows keep their chevrons", async ({
    page,
  }) => {
    await size(page, 744);
    await signIn(page, DESIGNER);
    await page.goto("/dashboard/ads");
    const rows = page.locator(
      'section[aria-label="Your campaigns"] [data-testid=campaign-row]',
    );
    await expect(rows.first()).toBeVisible();
    expect(await rows.locator("svg.lucide-chevron-right:visible").count()).toBe(
      await rows.count(),
    );
  });
});

test.describe("order panes", () => {
  for (const width of [834, 1024, 1440] as const) {
    test(`${width}: drill-ins lead with an arrow; content on the page edges`, async ({
      page,
    }) => {
      await size(page, width);
      await signIn(page);
      await page.goto(ORDER);
      const edges = await pageEdges(page);
      const split = width >= 880;
      const left = split
        ? (await box(page, "[data-testid=order-detail]")).x + 16
        : edges.left;
      const detail = "[data-testid=order-detail]";
      // the order's own pane: an arrow only while the list is not beside it
      const back = page.locator(`${detail} header button`);
      if (split) await expect(back).toBeHidden();
      else
        expect(
          Math.abs((await glyphLeft(page, `${detail} header button`)) - left),
        ).toBeLessThanOrEqual(1);
      if (split) {
        const title = await box(page, `${detail} h2`);
        expect(Math.abs(title.x - left)).toBeLessThanOrEqual(1);
      }
      const thumb = await box(page, `${detail} a[aria-label^="Order"] img`);
      const notice = await box(page, "[data-testid=order-banner]");
      const noticeIcon = await box(page, "[data-testid=order-banner] svg");
      expect(Math.abs(noticeIcon.x - left), "notice glyph").toBeLessThanOrEqual(
        1,
      );
      const timeline = await box(page, "[data-testid=order-timeline]");
      const action = await box(page, "[data-testid^=order-action-]");
      for (const [name, b] of [
        ["picture", thumb],
        ["notice", notice],
        ["timeline", timeline],
        ["action", action],
      ] as const) {
        expect(Math.abs(b.x - left), name).toBeLessThanOrEqual(1);
      }
      // the notice's hairline and the actions end on the page's right edge
      expect(Math.abs(right(notice) - edges.right)).toBeLessThanOrEqual(1);
      expect(Math.abs(right(action) - edges.right)).toBeLessThanOrEqual(1);

      for (const [sub, id] of [
        ["details", "order-details"],
        ["dispute", "order-dispute"],
        ["thread", "order-thread-pane"],
      ] as const) {
        await page.goto(`${ORDER}/${sub}`);
        const arrow = page
          .getByTestId(id)
          .getByRole("button", { name: "Back to order" });
        await expect(arrow, sub).toBeVisible();
        const glyph = await glyphLeft(
          page,
          `[data-testid=${id}] button[aria-label="Back to order"]`,
        );
        expect(
          Math.abs(glyph - left),
          `${sub} arrow glyph`,
        ).toBeLessThanOrEqual(1);
      }
    });
  }

  for (const width of [744, 834, 1024, 1440] as const) {
    test(`${width}: the thread's composer is in view and clear of the messages`, async ({
      page,
    }) => {
      await size(page, width);
      await signIn(page);
      await page.goto(`${ORDER}/thread`);
      await expect(page.getByTestId("order-card")).toBeAttached();
      const form = await box(page, "[data-testid=order-thread-pane] form");
      const list = await box(page, "[data-testid=order-thread]");
      const view = page.viewportSize()!;
      expect(bottom(form)).toBeLessThanOrEqual(view.height);
      expect(bottom(list)).toBeLessThanOrEqual(form.y + 0.5);
      const doc = await page.evaluate(
        () => document.documentElement.scrollHeight - window.innerHeight,
      );
      expect(doc).toBeLessThanOrEqual(1);
      // it opens on the latest message
      const scrolled = await page
        .getByTestId("order-thread")
        .evaluate((el) => el.scrollHeight - el.clientHeight - el.scrollTop);
      expect(scrolled).toBeLessThanOrEqual(1);
      // the header is the pane's own: no phone divider, one row
      const header = page.locator("[data-testid=order-thread-pane] header");
      expect(
        await header.evaluate((el) => getComputedStyle(el).borderBottomWidth),
      ).toBe("0px");
    });
  }
});

test.describe("loading mirrors the loaded page", () => {
  test("1440: Orders list and pane", async ({ page }) => {
    await size(page, 1440);
    await signIn(page);
    await page.goto("/dashboard/orders");
    await expect(page.getByTestId("order-detail")).toBeVisible();
    const cards = await blocks(page, "[data-testid=orders-list]");
    const pane = await box(page, "[data-testid=order-detail] h2");
    const card = await box(
      page,
      "[data-testid=order-detail] a[aria-label^=Order]",
    );
    await hang(page, "**/api/mock/v1/requests?role=*");
    await page.reload();
    await expect(page.getByTestId("orders-list-skeleton")).toBeVisible();
    const bones = await blocks(page, "[data-testid=orders-list-skeleton]");
    expect(bones.map(([, y, h]) => [y, h])).toEqual(
      cards.slice(0, 3).map(([, y, h]) => [y, h]),
    );
    const title = await box(page, "[data-testid=order-pane-loading] h2");
    expect(
      Math.abs(title.y + title.height / 2 - (pane.y + pane.height / 2)),
    ).toBeLessThanOrEqual(1);
    const firstBone = await box(
      page,
      "[data-testid=order-pane-loading] [data-testid=order-detail-skeleton] > div",
    );
    expect(Math.abs(firstBone.y - (card.y - 8))).toBeLessThanOrEqual(1);
  });

  test("1440: Ads Manager list and detail", async ({ page }) => {
    await size(page, 1440);
    await signIn(page, DESIGNER);
    await page.goto("/dashboard/ads");
    await expect(page.getByTestId("campaign-detail")).toHaveAttribute(
      "data-state",
      "ready",
    );
    const loadedDetail = await blocks(
      page,
      "[data-testid=campaign-detail] > div:nth-child(2)",
    );
    const loadedTitle = await box(page, "[data-testid=campaign-detail] h2");
    const loadedList = await blocks(
      page,
      'section[aria-label="Your campaigns"] > div:first-child',
    );
    await hang(page, "**/api/mock/v1/ads/campaigns");
    await page.reload();
    await expect(page.getByTestId("campaign-detail-skeleton")).toBeVisible();
    const title = await box(page, "[data-testid=campaign-detail] h2");
    expect(title.x).toBe(loadedTitle.x);
    expect(title.y).toBe(loadedTitle.y);
    const bones = await blocks(
      page,
      "[data-testid=campaign-detail-skeleton] > div:first-child",
    );
    expect(bones).toEqual(loadedDetail);
    // the stats, chips and rows of the list column start where they load
    // (the rows' list bleeds its 16 px inset past the content edge)
    const listBones = await blocks(page, '[aria-label="Loading campaigns"]');
    expect(listBones.map(([x, y]) => [x, y])).toEqual(
      loadedList.slice(1, 4).map(([x, y], i) => [i === 2 ? x + 16 : x, y]),
    );
  });

  for (const width of [1440, 834] as const) {
    test(`${width}: Ad Receipts (a table from 1024, a list under it)`, async ({
      page,
    }) => {
      await size(page, width);
      await signIn(page, DESIGNER);
      await page.goto("/dashboard/ads/receipts");
      const rows = page.getByTestId("receipt-row");
      await expect(rows.first()).toBeVisible();
      const loaded = await rows.evaluateAll((els) =>
        els.slice(0, 3).map((el) => {
          const b = el.getBoundingClientRect();
          return [Math.round(b.left), Math.round(b.top), Math.round(b.height)];
        }),
      );
      await hang(page, "**/api/mock/v1/ads/receipts*");
      await page.reload();
      await expect(page.getByTestId("receipts-skeleton")).toBeVisible();
      const bones = await blocks(
        page,
        "[data-testid=receipts-skeleton] > div:last-child",
      );
      expect(bones.slice(0, 3)).toEqual(loaded);
    });
  }

  test("1440: Earnings", async ({ page }) => {
    await size(page, 1440);
    await signIn(page, DESIGNER);
    await page.goto("/dashboard/earnings");
    await expect(page.getByTestId("balance-card")).toBeVisible();
    await expect(page.getByTestId("payout-status-chip")).toBeVisible();
    const loaded = await blocks(
      page,
      "[data-testid=earnings-pane] > div:last-child",
    );
    await hang(page, "**/api/mock/v1/designer/earnings*");
    await page.reload();
    await expect(page.getByTestId("earnings-skeleton-wide")).toBeVisible();
    const bones = await blocks(page, "[data-testid=earnings-skeleton-wide]");
    // cards, chip row, heading: same tops and heights; rows start together
    expect(bones.slice(0, 3)).toEqual(loaded.slice(0, 3));
    expect(bones[3]![1]).toBe(loaded[3]![1]);
  });
});

test.describe("console steps and asides start on their edges", () => {
  test("1280: Budget and Dates, its estimate, and the dates apart", async ({
    page,
  }) => {
    await size(page, 1280);
    await signIn(page, DESIGNER);
    await page.goto("/dashboard/ads/new/budget");
    const label = await box(page, "#estimate-heading");
    const first = await box(page, "[data-testid=estimate-card] dt");
    expect(Math.abs(first.x - label.x)).toBeLessThanOrEqual(1);
    const start = await page
      .getByRole("button", { name: /^Start Date:/ })
      .boundingBox();
    const end = await page
      .getByRole("button", { name: /^End Date:/ })
      .boundingBox();
    if (!start || !end) throw new Error("no date fields");
    expect(end.x - right(start)).toBeGreaterThanOrEqual(16);
  });

  for (const route of [
    "/dashboard/ads/camp-ankara-suit/review",
    "/dashboard/ads/camp-ankara-suit/end",
    "/dashboard/ads/camp-lace-kaftan/budget",
  ]) {
    test(`1280: ${route} aside text on the aside edge`, async ({ page }) => {
      await size(page, 1280);
      await signIn(page, DESIGNER);
      await page.goto(route);
      const aside = await box(page, "[data-ads-aside]");
      const texts = await page
        .locator(
          "[data-ads-aside] h2, [data-ads-aside] li, [data-ads-aside] dt",
        )
        .evaluateAll((els) =>
          els.map((el) => {
            const range = document.createRange();
            range.selectNodeContents(el);
            const icon = el.querySelector("svg");
            return Math.round((icon ?? range).getBoundingClientRect().left);
          }),
        );
      expect(texts.length).toBeGreaterThan(0);
      for (const x of texts)
        expect(Math.abs(x - aside.x)).toBeLessThanOrEqual(1);
      const main = await box(page, "[data-ads-main]");
      // The Estimate card draws Reach, Impressions and Total in three columns by design: only its first column starts on the edge.
      const mainDt = page.locator(
        "[data-ads-main] dt:not([data-testid=estimate-card] div:not(:first-child) > dt)",
      );
      for (const b of await mainDt.evaluateAll((els) =>
        els.map((el) => el.getBoundingClientRect().left),
      ))
        expect(Math.abs(b - main.x)).toBeLessThanOrEqual(1);
    });
  }

  test("1280: Payment and Add Budget put their actions under the main column", async ({
    page,
  }) => {
    await size(page, 1280);
    await signIn(page, DESIGNER);
    await page.goto("/dashboard/ads/camp-ankara-suit/review");
    const main = await box(page, "[data-ads-main]");
    const action = await box(page, "[data-ads-actions] a");
    expect(Math.abs(action.x - main.x)).toBeLessThanOrEqual(1);
    // the summary is the full Campaign Row, as on Review and End
    await page.goto("/dashboard/ads/camp-ankara-suit/pay");
    await expect(
      page.locator("[data-ads-main] [data-testid=campaign-row]"),
    ).toBeVisible();
  });
});

test("834: sibling money pages share their content edge and title line", async ({
  page,
}) => {
  await size(page, 834);
  await signIn(page, DESIGNER);
  const read = () =>
    page.evaluate(() => {
      const main = document.querySelector("main")!;
      const heading = [...main.querySelectorAll("h1, h2")].find(
        (h) => h.getBoundingClientRect().width > 0,
      )!;
      const t = heading.getBoundingClientRect();
      let left = Infinity;
      const walk = document.createTreeWalker(main, NodeFilter.SHOW_TEXT);
      for (let n = walk.nextNode(); n; n = walk.nextNode()) {
        if (!n.textContent?.trim() || n.parentElement?.closest(".sr-only"))
          continue;
        const range = document.createRange();
        range.selectNodeContents(n);
        const b = range.getBoundingClientRect();
        if (b.width > 0) left = Math.min(left, b.left);
      }
      main.querySelectorAll("img, svg path").forEach((el) => {
        const b = el.getBoundingClientRect();
        const half =
          el.tagName === "path"
            ? parseFloat(getComputedStyle(el).strokeWidth || "0") / 2
            : 0;
        if (b.width > 0) left = Math.min(left, b.left - half);
      });
      return {
        left: Math.round(left),
        titleY: Math.round(t.top + t.height / 2),
      };
    });
  const seen: Record<string, { left: number; titleY: number }> = {};
  for (const route of [
    "/dashboard/orders",
    ORDER,
    `${ORDER}/thread`,
    "/dashboard/ads",
    "/dashboard/ads/camp-ankara-suit",
    "/dashboard/ads/receipts",
    "/dashboard/earnings",
  ]) {
    await page.goto(route);
    await expect(
      page.locator("main h1:visible, main h2:visible").first(),
    ).toBeVisible();
    await expect(page.locator('main [aria-busy="true"]')).toHaveCount(0);
    await page.waitForTimeout(300);
    seen[route] = await read();
  }
  const lefts = new Set(Object.values(seen).map((s) => s.left));
  const titles = new Set(Object.values(seen).map((s) => s.titleY));
  expect([...lefts], JSON.stringify(seen)).toHaveLength(1);
  expect([...titles], JSON.stringify(seen)).toHaveLength(1);
});

for (const [width, route, card] of [
  [1440, ORDER, "[data-testid=order-detail] a[aria-label^=Order]"],
  [1024, ORDER, "[data-testid=order-detail] a[aria-label^=Order]"],
  [834, "/dashboard/orders", "[data-testid=orders-list] a"],
  [744, "/dashboard/orders", "[data-testid=orders-list] a"],
] as const) {
  test(`${width}: a wide order card keeps the status beside its price`, async ({
    page,
  }) => {
    await size(page, width);
    await signIn(page);
    await page.goto(route);
    const price = await box(page, `${card} .tnum`);
    const chip = await box(page, `${card} [data-status]`);
    // the badge's column starts right after the price
    const slot = await page
      .locator(`${card} [data-status]`)
      .first()
      .evaluate((el) => el.parentElement!.getBoundingClientRect().left);
    expect(slot - right(price)).toBeLessThanOrEqual(24);
    if (route === "/dashboard/orders") {
      // a list of rows: the prices end on one line
      const ends = await page
        .locator(`${card} .tnum`)
        .evaluateAll((els) =>
          els.map((el) => Math.round(el.getBoundingClientRect().right)),
        );
      expect(new Set(ends).size).toBe(1);
    }
    expect(
      Math.abs(right(chip) - right(await box(page, card)) + 16),
    ).toBeLessThanOrEqual(1);
  });
}

test.describe("money panes in Settings", () => {
  // A suite that ran first may have made the buyer a designer.
  test.beforeEach(async ({ request }) => {
    const res = await request.post("/api/mock/v1/testing/reset");
    expect(res.ok()).toBe(true);
  });

  test("1280: designer onboarding marks the pane on screen", async ({
    page,
  }) => {
    await size(page, 1280);
    await signIn(page);
    await page.goto("/dashboard/designer/onboarding");
    await expect(page.getByTestId("designer-pane")).toBeVisible();
    await expect(page.getByTestId("settings-row-designer")).toHaveAttribute(
      "aria-current",
      "page",
    );
    await expect(page.getByTestId("settings-row-payout")).not.toHaveAttribute(
      "aria-current",
      "page",
    );
  });

  test("1280: Become a Designer submits under its form, as Payout does", async ({
    page,
  }) => {
    await size(page, 1280);
    await signIn(page);
    await page.goto("/dashboard/settings/designer");
    const terms = await box(page, '[role="checkbox"]');
    const submit = await box(page, 'button:has-text("Submit Application")');
    // the terms row's own 16 px padding, then the form's 24 px gap
    expect(submit.y - bottom(terms)).toBeLessThanOrEqual(48);
  });

  test("1280: Earnings' empty list centres under Transactions", async ({
    page,
  }) => {
    await size(page, 1280);
    await signIn(page, DESIGNER);
    await page.route("**/api/mock/v1/designer/earnings*", async (route) => {
      const res = await route.fetch();
      const json = await res.json();
      await route.fulfill({ json: { ...json, transactions: [] } });
    });
    await page.goto("/dashboard/earnings");
    const empty = await box(page, "[data-testid=earnings-empty]");
    const heading = await box(page, 'h2:has-text("Transactions")');
    const pane = await box(page, "[data-testid=earnings-pane]");
    const space = { top: bottom(heading) + 16, bottom: bottom(pane) - 32 };
    expect(empty.height).toBeGreaterThan(space.bottom - space.top - 2);
    const glyph = await box(page, "[data-testid=earnings-empty] span");
    expect(glyph.y - empty.y).toBeGreaterThan(40);
  });

  test("1280: Earnings' error is the app's Error State", async ({ page }) => {
    await size(page, 1280);
    for (const api of [
      "**/api/mock/v1/designer/earnings*",
      "**/api/mock/v1/ads/campaigns",
    ]) {
      await page.route(api, (route) =>
        route.request().method() === "GET"
          ? route.fulfill({
              status: 500,
              json: { error: { code: "internal" } },
            })
          : route.continue(),
      );
    }
    await signIn(page, DESIGNER);
    await page.goto("/dashboard/earnings");
    const retry = await box(page, 'main button:has-text("Try Again")');
    // the console's error (the same Error State the Orders list draws)
    await page.goto("/dashboard/ads");
    const orders = await box(page, 'main button:has-text("Try Again")');
    expect([Math.round(retry.width), Math.round(retry.height)]).toEqual([
      Math.round(orders.width),
      Math.round(orders.height),
    ]);
  });
});

test.describe("the checks fail what they guard", () => {
  test("a skeleton drawn 8 px low and an order card left unmarked", async ({
    page,
  }) => {
    await size(page, 1440);
    await signIn(page);
    await page.goto("/dashboard/orders");
    const cards = page.locator("[data-testid=orders-list] a");
    await expect(cards.first()).toHaveAttribute("aria-current", "true");
    const loaded = await blocks(page, "[data-testid=orders-list]");
    await hang(page, "**/api/mock/v1/requests?role=*");
    await page.reload();
    await page.addStyleTag({
      content:
        "[data-testid=orders-list-skeleton] > div{padding-top:8px!important}",
    });
    await expect(page.getByTestId("orders-list-skeleton")).toBeVisible();
    const bones = await blocks(page, "[data-testid=orders-list-skeleton]");
    expect(bones.map(([, y, h]) => [y, h])).not.toEqual(
      loaded.slice(0, 3).map(([, y, h]) => [y, h]),
    );
  });

  test("a composer pushed below the fold", async ({ page }) => {
    await size(page, 1440);
    await signIn(page);
    await page.goto(`${ORDER}/thread`);
    // the pane as it was: a viewport-tall sticky box under the page header
    await page.addStyleTag({
      content:
        "[data-testid=order-thread-pane]{position:sticky!important;top:0!important;height:100vh!important}",
    });
    await page.waitForTimeout(200);
    const form = await box(page, "[data-testid=order-thread-pane] form");
    expect(bottom(form)).toBeGreaterThan(900);
  });
});

// One selected row for every list beside its pane [8 Dec 2026]: the open
// order, campaign and Settings row are the same tile (16 px past the content
// edge, 16 px corners, the accent tint), and the tile still answers hover
// and press, each unlike the other and unlike rest.
test("1440: the open item of Orders, Ads and Settings is one tile with states", async ({
  page,
}) => {
  await size(page, 1440);
  await signIn(page, DESIGNER);
  const seen: Record<string, unknown> = {};
  for (const [route, selector] of [
    ["/dashboard/orders", '[data-testid=orders-list] [aria-current="true"]'],
    [
      "/dashboard/ads",
      'section[aria-label="Your campaigns"] [data-testid=campaign-row][aria-current="true"]',
    ],
    [
      "/dashboard/settings/profile",
      '[data-testid=settings-list-pane] [aria-current="page"]',
    ],
  ] as const) {
    await page.goto(route);
    // the designer persona's orders are the ones made to them
    if (route === "/dashboard/orders")
      await page.getByRole("tab", { name: "As Designer" }).click();
    const row = page.locator(selector).first();
    await expect(row).toBeVisible();
    const edge = (await pageEdges(page)).left;
    const paint = () =>
      row.evaluate((el) => {
        const s = getComputedStyle(el);
        return `${s.backgroundColor} ${s.backgroundImage}`;
      });
    const b = (await row.boundingBox())!;
    // read before the press: the press follows the link
    const radius = await row.evaluate(
      (el) => getComputedStyle(el).borderRadius,
    );
    const rest = await paint();
    await row.hover();
    await page.waitForTimeout(200);
    const hover = await paint();
    await page.mouse.down();
    await page.waitForTimeout(200);
    const pressed = await paint();
    await page.mouse.up();
    seen[route] = {
      bleed: Math.round(edge - b.x),
      radius,
      tint: rest.split(" none")[0],
      states: new Set([rest, hover, pressed]).size,
    };
    // leave without following the link the press landed on
    await page.goto("about:blank");
  }
  const values = Object.values(seen) as {
    bleed: number;
    radius: string;
    tint: string;
    states: number;
  }[];
  for (const v of values) {
    expect(v.bleed, JSON.stringify(seen)).toBe(16);
    expect(v.radius, JSON.stringify(seen)).toBe("16px");
    expect(v.states, JSON.stringify(seen)).toBe(3);
  }
  expect(new Set(values.map((v) => v.tint)).size, JSON.stringify(seen)).toBe(1);
});
