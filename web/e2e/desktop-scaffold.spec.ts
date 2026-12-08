// Every page is designed for the screen it is on [7 Dec 2026]: "it's like you
// didn't take time to really design the platform for each screen size". At
// 1024 and wider, a dashboard page on the scaffold (components/dashboard/
// page-scaffold.tsx) fails here when its content column is narrower than the
// scaffold's width, when its content is a narrow column centred between empty
// bands (the phone screen lifted into a wide window), when its title is not
// at the content edge, when a page the rail opens carries a back arrow or a
// drill-in page (`drillIn`) lacks one or does not start its row with the
// arrow's visible glyph on the content edge, or when an empty, error or
// no-access state is not centred on both axes in the space left under the
// header. To add a page: put it on the scaffold, then add its route and its
// states to PAGES.
import { expect, test, type Page, type Route } from "@playwright/test";

const WIDTHS = [1024, 1280, 1440] as const;
const RAIL = 72;
const MAX = 1200;
const margin = (width: number) => (width >= 1280 ? 48 : 40);
/** The content column the scaffold promises beside the rail. */
const columnWidth = (width: number) =>
  Math.min(MAX, width - RAIL - 2 * margin(width));

/** no-access: the signed-in persona cannot use the page; the page is its state. */
type State = "default" | "empty" | "error" | "no-access";
interface PageSpec {
  route: string;
  /** The API path the page lists from, to draw its empty and error states. */
  api?: string;
  states: State[];
  /** The seeded account to sign in as (a designer for the ads console). */
  actor?: string;
  /** Opened from another page, not the rail: it leads with a back arrow. */
  drillIn?: boolean;
}

const DESIGNER = "amara.designs";
const AD = "/dashboard/ads/camp-ankara-suit";
const AD_API = "**/api/mock/v1/ads/campaigns/camp-ankara-suit";

/** The money pages: the ads console (a drill-in from the profile). */
const MONEY_PAGES: PageSpec[] = [
  {
    route: "/dashboard/ads",
    api: "**/api/mock/v1/ads/campaigns",
    states: ["default", "empty", "error"],
    actor: DESIGNER,
    drillIn: true,
  },
  // the default persona is a customer: ads are for designers
  { route: "/dashboard/ads", states: ["no-access"], drillIn: true },
  {
    route: "/dashboard/ads/receipts",
    api: "**/api/mock/v1/ads/receipts",
    states: ["default", "empty", "error"],
    actor: DESIGNER,
    drillIn: true,
  },
  ...["review", "pay", "end", "budget"].map((step): PageSpec => ({
    route: `${AD}/${step}`,
    api: AD_API,
    states: ["default", "error"],
    actor: DESIGNER,
    drillIn: true,
  })),
  ...["creative", "audience", "budget", "review"].map((step): PageSpec => ({
    route: `/dashboard/ads/new/${step}`,
    states: ["default"],
    actor: DESIGNER,
    drillIn: true,
  })),
];

const PAGES: PageSpec[] = [
  ...MONEY_PAGES,
  {
    route: "/dashboard/orders",
    api: "**/api/mock/v1/requests?role=*",
    states: ["default", "empty", "error"],
  },
  {
    route: "/dashboard/vault",
    api: "**/api/mock/v1/me/sessions*",
    states: ["default", "empty", "error"],
  },
  {
    route: "/dashboard/notifications",
    api: "**/api/mock/v1/notifications",
    states: ["default", "empty", "error"],
  },
];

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

async function holdState(page: Page, spec: PageSpec, state: State) {
  if (state === "default" || state === "no-access" || !spec.api) return;
  await page.route(spec.api, (route: Route) =>
    route.request().method() !== "GET"
      ? route.continue()
      : state === "empty"
        ? route.fulfill({ json: { items: [], next_cursor: null } })
        : route.fulfill({
            status: 500,
            json: { error: { code: "internal", message: "boom" } },
          }),
  );
}

interface Reading {
  main: { left: number; right: number };
  column: { left: number; width: number } | null;
  title: { left: number } | null;
  /** A back arrow on the page header: its visible glyph, its hit area. */
  back: { glyph: number; right: number } | null;
  leaves: { left: number; right: number; count: number };
  states: {
    area: { top: number; bottom: number; left: number; right: number };
    above: number;
    contentBottom: number;
    block: { cx: number; cy: number; w: number; h: number } | null;
  }[];
  strayStates: number;
}

const read = (page: Page) =>
  page.evaluate((): Reading => {
    const main = document.querySelector("main")!.getBoundingClientRect();
    const column = document.querySelector("[data-page-content]");
    const title = document.querySelector("[data-page-header] h1");
    // The arrow's visible glyph: the chevron's path, less half its stroke
    // (the svg box carries 8 px of empty room around the glyph).
    const arrow = [
      ...document.querySelectorAll<HTMLElement>(
        "[data-page-header] > a, [data-page-header] > button",
      ),
    ].find(
      (el) =>
        el.getBoundingClientRect().width > 0 &&
        el.querySelector("svg path, svg polyline"),
    );
    const path = arrow?.querySelector("svg path, svg polyline");
    const stroke = path
      ? parseFloat(getComputedStyle(path).strokeWidth || "0")
      : 0;
    const content = column?.getBoundingClientRect();
    // Painted leaves: text, pictures and controls, not their wrappers.
    let left = Infinity;
    let right = -Infinity;
    let count = 0;
    const seen = (r: DOMRect) => {
      if (r.width < 1 || r.height < 1) return;
      left = Math.min(left, r.left);
      right = Math.max(right, r.right);
      count++;
    };
    const walker = document.createTreeWalker(
      document.querySelector("main")!,
      NodeFilter.SHOW_TEXT,
    );
    for (let n = walker.nextNode(); n; n = walker.nextNode()) {
      if (!n.textContent?.trim()) continue;
      const range = document.createRange();
      range.selectNodeContents(n);
      seen(range.getBoundingClientRect());
    }
    document
      .querySelector("main")!
      .querySelectorAll("img,svg,video,canvas,input,button")
      .forEach((el) => {
        if (getComputedStyle(el).visibility === "hidden") return;
        seen(el.getBoundingClientRect());
      });
    const states = [...document.querySelectorAll("[data-page-state]")].map(
      (el) => {
        const area = el.getBoundingClientRect();
        const block = el.firstElementChild?.getBoundingClientRect() ?? null;
        const prev = el.previousElementSibling?.getBoundingClientRect();
        const page = el.closest("[data-page]")!;
        const pad = parseFloat(getComputedStyle(page).paddingBottom);
        return {
          area: {
            top: area.top,
            bottom: area.bottom,
            left: area.left,
            right: area.right,
          },
          above: prev ? prev.bottom : page.getBoundingClientRect().top,
          contentBottom: page.getBoundingClientRect().bottom - pad,
          block: block
            ? {
                cx: block.left + block.width / 2,
                cy: block.top + block.height / 2,
                w: block.width,
                h: block.height,
              }
            : null,
        };
      },
    );
    const strayStates = [
      ...document.querySelectorAll(
        'main [data-testid="error-state"], main [data-context]',
      ),
    ].filter(
      (el) =>
        !el.closest("[data-page-state]") &&
        // a pane's own state inside a split page sits in that pane
        !el.closest('[data-testid$="-pane"]'),
    ).length;
    return {
      main: { left: main.left, right: main.right },
      column: content ? { left: content.left, width: content.width } : null,
      title: title ? { left: title.getBoundingClientRect().left } : null,
      back:
        arrow && path
          ? {
              glyph: path.getBoundingClientRect().left - stroke / 2,
              right: arrow.getBoundingClientRect().right,
            }
          : null,
      leaves: { left, right, count },
      states,
      strayStates,
    };
  });

function faults(
  width: number,
  state: State,
  r: Reading,
  drillIn = false,
): string[] {
  const out: string[] = [];
  const expected = columnWidth(width);
  const mainWidth = r.main.right - r.main.left;
  if (!r.column)
    return ["the page is not on the scaffold (no [data-page-content])"];
  if (Math.abs(r.column.width - expected) > 1) {
    out.push(
      `content column ${r.column.width} wide, the scaffold gives ${expected}`,
    );
  }
  const leftBand = r.column.left - r.main.left;
  const expectedBand = (mainWidth - expected) / 2;
  if (Math.abs(leftBand - expectedBand) > 1) {
    out.push(
      `content column starts ${leftBand} px in, expected ${expectedBand}`,
    );
  }
  if (r.back && !drillIn)
    out.push("a back arrow on a page the rail opens (not a drill-in)");
  if (!r.back && drillIn) out.push("a drill-in page with no back arrow");
  if (!r.title) out.push("no page title");
  else if (r.back) {
    if (Math.abs(r.back.glyph - r.column.left) > 1) {
      out.push(
        `the back arrow's glyph starts ${Math.round(r.back.glyph - r.column.left)} px off the content edge`,
      );
    }
    if (r.title.left < r.back.right)
      out.push("the title starts under the back arrow");
  } else if (Math.abs(r.title.left - r.column.left) > 1) {
    out.push(
      `the title starts ${r.title.left - r.column.left} px off the content edge`,
    );
  }
  if (r.leaves.count < 3) out.push(`only ${r.leaves.count} painted parts read`);
  // A narrow island with empty bands both sides: the phone screen lifted.
  const used = r.leaves.right - r.leaves.left;
  const bandL = r.leaves.left - r.main.left;
  const bandR = r.main.right - r.leaves.right;
  if (
    used < expected - 24 &&
    bandL > expectedBand + 24 &&
    bandR > expectedBand + 24
  ) {
    out.push(
      `content is a ${Math.round(used)} px column centred between empty bands`,
    );
  }
  if (state !== "default") {
    if (r.states.length !== 1) out.push(`${r.states.length} state areas`);
    for (const s of r.states) {
      if (!s.block) {
        out.push("an empty state area");
        continue;
      }
      if (
        Math.abs(s.area.left - r.column.left) > 1 ||
        Math.abs(s.area.right - (r.column.left + r.column.width)) > 1
      ) {
        out.push("the state area is not the content column's width");
      }
      if (s.area.top - s.above > 25 || s.area.top < s.above - 1) {
        out.push(
          `the state area starts ${s.area.top - s.above} px under what sits above it`,
        );
      }
      if (Math.abs(s.area.bottom - s.contentBottom) > 1) {
        out.push(
          `the state area ends ${s.contentBottom - s.area.bottom} px short of the content`,
        );
      }
      const cx = (s.area.left + s.area.right) / 2;
      const cy = (s.area.top + s.area.bottom) / 2;
      if (Math.abs(s.block.cx - cx) > 2 || Math.abs(s.block.cy - cy) > 2) {
        out.push(
          `the state sits ${Math.round(s.block.cx - cx)} x, ${Math.round(s.block.cy - cy)} y off the centre of the space left`,
        );
      }
    }
  }
  if (r.strayStates > 0)
    out.push(`${r.strayStates} state blocks outside a state area`);
  return out;
}

for (const width of WIDTHS) {
  for (const spec of PAGES) {
    for (const state of spec.states) {
      const who = spec.actor ? ` as ${spec.actor}` : "";
      test(`${width} ${spec.route}${who} ${state}: designed for the width`, async ({
        page,
      }) => {
        await page.setViewportSize({ width, height: 900 });
        // the console's seeded campaigns, as no other suite has left them
        if (spec.route.startsWith("/dashboard/ads"))
          await page.request.post("/api/mock/v1/testing/reset-ads");
        await signIn(page, spec.actor);
        await holdState(page, spec, state);
        await page.goto(spec.route);
        await expect(page.locator("[data-page-header] h1")).toBeVisible();
        // the loaded page, not its skeleton
        await expect(page.locator('main [aria-busy="true"]')).toHaveCount(0);
        if (state !== "default") {
          await expect(page.locator("[data-page-state] > *")).toBeVisible();
        }
        await page.waitForTimeout(500);
        expect(faults(width, state, await read(page), spec.drillIn)).toEqual(
          [],
        );
      });
    }
  }
}

test("the check fails a phone column centred in a wide window", async ({
  page,
}) => {
  await page.setViewportSize({ width: 1440, height: 900 });
  await signIn(page);
  await holdState(
    page,
    PAGES.find((p) => p.route === "/dashboard/orders")!,
    "empty",
  );
  await page.goto("/dashboard/orders");
  await expect(page.locator("[data-page-state] > *")).toBeVisible();
  // squeeze the page into a 400 px column in the middle, as before 7 Dec
  await page.addStyleTag({
    content:
      "[data-page-content]{max-width:400px!important}[data-page-state]{justify-content:flex-start!important}",
  });
  await page.waitForTimeout(200);
  const found = faults(1440, "empty", await read(page));
  expect(found.join("\n")).toContain("content column 400 wide");
  expect(found.join("\n")).toContain("centred between empty bands");
  expect(found.join("\n")).toContain("off the centre of the space left");
});

test("the check tells a drill-in from a page the rail opens", async ({
  page,
}) => {
  await page.setViewportSize({ width: 1440, height: 900 });
  await signIn(page);
  await page.goto("/dashboard/orders");
  await expect(page.locator("[data-page-header] h1")).toBeVisible();
  expect(faults(1440, "default", await read(page))).toEqual([]);
  // the phone's arrow drawn on the wide page the rail opens
  await page.addStyleTag({
    content: "[data-page-header] > button{display:grid!important}",
  });
  await page.waitForTimeout(200);
  expect(faults(1440, "default", await read(page)).join("\n")).toContain(
    "a back arrow on a page the rail opens",
  );
});

test("the check reads a drill-in arrow by its visible glyph", async ({
  page,
}) => {
  await page.setViewportSize({ width: 1440, height: 900 });
  // a drill-in whose arrow keeps its svg box, not its glyph, on the edge
  await signIn(page, DESIGNER);
  await page.goto("/dashboard/ads/receipts");
  await expect(page.getByTestId("receipt-row").first()).toBeVisible();
  expect(faults(1440, "default", await read(page), true)).toEqual([]);
  expect(faults(1440, "default", await read(page), false).join("\n")).toContain(
    "a back arrow on a page the rail opens",
  );
  await page.addStyleTag({
    content: "[data-page-header] > a{margin-left:-8px!important}",
  });
  await page.waitForTimeout(200);
  expect(faults(1440, "default", await read(page), true).join("\n")).toContain(
    "the back arrow's glyph starts 8 px off the content edge",
  );
});
