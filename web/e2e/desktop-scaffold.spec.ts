// Every page is designed for the screen it is on [7 Dec 2026]: "it's like you
// didn't take time to really design the platform for each screen size". From
// 744 (iPad portrait, touch, where the owner looks first) to 1440, a
// dashboard page on the scaffold (components/dashboard/page-scaffold.tsx)
// fails here when its content column is narrower than the scaffold's width,
// when its content is a narrow column centred between empty bands (the phone
// screen lifted into a wide window), when its title is not at the content
// edge (a drill-in page's back arrow leads with its visible glyph on the
// edge and the title follows it on the same row, never centred as on a
// phone), when a page the rail opens carries a back arrow or a drill-in page
// (`drillIn`) lacks one, or when an empty, error or no-access state is not
// centred on both axes in the space left under the
// header. To add a page: put it on the scaffold, then add its route and its
// states to PAGES. Two dashboard pages are deliberately not in PAGES, as
// their Figma masters are not the scaffold's content column: Home
// (/dashboard, the 630 px feed column beside the 320 px side column, centred
// as Instagram's) and Reels (/dashboard/reels, the full-room 9:16 player);
// their layouts are locked by feed-desktop.spec.ts and reels.spec.ts.
import { expect, test, type Page, type Route } from "@playwright/test";
import { takeMockStore } from "./store-lock";

const WIDTHS = [744, 834, 1024, 1280, 1440] as const;
/** iPad portrait: touch, as the owner's iPad. */
const TOUCH = new Set<number>([744, 834]);
const RAIL = 72;
const MAX = 1200;
const margin = (width: number) =>
  width >= 1280 ? 48 : width >= 1024 ? 40 : 32;
/** The content column the scaffold promises beside the rail. */
const columnWidth = (width: number, railless = false) =>
  Math.min(MAX, width - (railless ? 0 : RAIL) - 2 * margin(width));

/**
 * no-access: the signed-in persona cannot use the page; state: the page draws
 * a state as it is (a missing profile, a staff-only page). Either way the
 * page is its state.
 */
type State = "default" | "empty" | "error" | "no-access" | "state";
interface PageSpec {
  route: string;
  /** The API path the page lists from, to draw its empty and error states. */
  api?: string;
  /** More paths answered empty with it (the error state fails `api` only). */
  alsoEmpty?: string[];
  /** The empty answer when the list is not `{ items, next_cursor }`. */
  emptyBody?: Record<string, unknown>;
  states: State[];
  /** The seeded account to sign in as (a designer for the ads console). */
  actor?: string;
  /** Opened from another page, not the rail: it leads with a back arrow. */
  drillIn?: boolean;
  /** A Create takeover: no rail from 744, the page leads with a Close arrow. */
  takeover?: boolean;
  /**
   * A Settings pane: under this width the pane is the page, opened from the
   * Settings list (a drill-in titled by its pane header); from it the pane
   * sits beside the list under the page's Settings title.
   */
  paneBelow?: number;
}

const DESIGNER = "amara.designs";
/** Settings shows the list beside the chosen pane from 880 (SettingsFrame). */
const PANE_BELOW = 880;
/** The designer persona of the creator pages (Create, Go Live, New Event). */
const CREATOR = "tunde.o";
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
  {
    route: "/dashboard/explore",
    api: "**/api/mock/v1/explore**",
    states: ["default", "empty", "error"],
  },
  {
    route: "/dashboard/live",
    api: "**/api/mock/v1/live",
    emptyBody: { now: [], upcoming: [], replays: [] },
    alsoEmpty: ["**/api/mock/v1/fashion-weeks"],
    states: ["default", "empty", "error"],
    drillIn: true,
  },
  {
    route: "/dashboard/events",
    api: "**/api/mock/v1/events**",
    states: ["default", "empty", "error"],
    drillIn: true,
  },
  {
    route: "/dashboard/events/evt-ankara-night-market",
    states: ["default"],
    drillIn: true,
  },
  {
    route: "/dashboard/fashion-weeks",
    api: "**/api/mock/v1/fashion-weeks",
    emptyBody: { items: [] },
    states: ["default", "empty", "error"],
    drillIn: true,
  },
  {
    route: "/dashboard/profile",
    api: "**/api/mock/v1/profiles/kiki.adeyemi",
    states: ["default", "error"],
  },
  {
    route: "/dashboard/amara.designs",
    api: "**/api/mock/v1/profiles/amara.designs",
    states: ["default", "error"],
    drillIn: true,
  },
  { route: "/dashboard/ghost.user", states: ["state"], drillIn: true },
  { route: "/dashboard/settings", states: ["default"] },
  {
    route: "/dashboard/settings/profile",
    states: ["default"],
    paneBelow: PANE_BELOW,
  },
  {
    route: "/dashboard/settings/notifications",
    states: ["default"],
    paneBelow: PANE_BELOW,
  },
  {
    route: "/dashboard/settings/account/delete",
    states: ["default"],
    paneBelow: PANE_BELOW,
  },
  {
    route: "/dashboard/settings/account",
    states: ["default"],
    paneBelow: PANE_BELOW,
  },
  {
    route: "/dashboard/settings/privacy",
    states: ["default"],
    paneBelow: PANE_BELOW,
  },
  {
    route: "/dashboard/settings/location",
    states: ["default"],
    paneBelow: PANE_BELOW,
  },
  {
    route: "/dashboard/settings/appearance",
    states: ["default"],
    paneBelow: PANE_BELOW,
  },
  {
    route: "/dashboard/settings/designer",
    states: ["default"],
    paneBelow: PANE_BELOW,
  },
  {
    route: "/dashboard/settings/payout",
    states: ["default"],
    paneBelow: PANE_BELOW,
  },
  { route: "/dashboard/earnings", states: ["default"], paneBelow: PANE_BELOW },
  {
    route: "/dashboard/settings/payout",
    states: ["default"],
    actor: "amara.designs",
    paneBelow: PANE_BELOW,
  },
  {
    route: "/dashboard/earnings",
    states: ["default"],
    actor: "amara.designs",
    paneBelow: PANE_BELOW,
  },
  {
    route: "/dashboard/admin/moderation",
    api: "**/api/mock/v1/moderation/queue*",
    states: ["default", "empty", "error"],
    drillIn: true,
  },
  {
    route: "/dashboard/fashion-weeks/africa-fashion-week-nigeria",
    states: ["default"],
    drillIn: true,
  },
  // a live that has not started yet: the page is the state
  {
    route: "/dashboard/live/live-zainab-runway",
    states: ["default"],
    drillIn: true,
  },
  {
    route: "/dashboard/live/live-zainab-fittings",
    api: "**/api/mock/v1/live/live-zainab-fittings",
    states: ["error"],
    drillIn: true,
  },
  {
    route: "/dashboard/admin/moderation",
    states: ["state"],
    actor: CREATOR,
    drillIn: true,
  },
  {
    route: "/dashboard/review/post-review-1",
    api: "**/api/mock/v1/posts/*/review",
    states: ["default", "error"],
    drillIn: true,
  },
  {
    route: "/dashboard/review/post-review-1",
    states: ["state"],
    actor: CREATOR,
    drillIn: true,
  },
  // The creator pages: a buyer meets the upsell or no-access state, a
  // designer the form with its picture beside the fields.
  { route: "/dashboard/create", takeover: true, states: ["no-access"] },
  {
    route: "/dashboard/create",
    actor: CREATOR,
    takeover: true,
    drillIn: true,
    states: ["default"],
  },
  { route: "/dashboard/live/go", takeover: true, states: ["no-access"] },
  {
    route: "/dashboard/live/go",
    actor: CREATOR,
    takeover: true,
    drillIn: true,
    states: ["default"],
  },
  {
    route: "/dashboard/events/new",
    takeover: true,
    drillIn: true,
    states: ["no-access"],
  },
  {
    route: "/dashboard/events/new",
    actor: CREATOR,
    takeover: true,
    drillIn: true,
    states: ["default"],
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
  if (
    state === "default" ||
    state === "no-access" ||
    state === "state" ||
    !spec.api
  )
    return;
  await page.route(spec.api, (route: Route) =>
    route.request().method() !== "GET"
      ? route.continue()
      : state === "empty"
        ? route.fulfill({
            json: spec.emptyBody ?? { items: [], next_cursor: null },
          })
        : route.fulfill({
            status: 500,
            json: { error: { code: "internal", message: "boom" } },
          }),
  );
  if (state !== "empty") return;
  for (const api of spec.alsoEmpty ?? []) {
    await page.route(api, (route: Route) =>
      route.fulfill({ json: { items: [], next_cursor: null } }),
    );
  }
}

interface Reading {
  main: { left: number; right: number };
  column: { left: number; width: number } | null;
  title: {
    left: number;
    /** The drill-in arrow before the title, when there is one. */
    arrow: { left: number; right: number; cy: number } | null;
    h1: { left: number; cy: number };
  } | null;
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
    // The header in view (an item's own route draws its own title row; a
    // Settings pane that is the page is titled by its pane header).
    const inView = (selector: string) =>
      [...document.querySelectorAll(selector)].find(
        (el) => el.getBoundingClientRect().height > 1,
      );
    const header = inView("[data-page-header]") ?? inView("[data-pane-header]");
    // A drill-in page leads with its back arrow, the left chevron of a link
    // or button in the header at any depth (a header's other icons, Create
    // or More, are not the arrow): the arrow's icon sits at the content edge
    // and the title follows; otherwise the title does.
    const backEl = [
      ...(header?.querySelectorAll<HTMLElement>("a, button") ?? []),
    ].find(
      (el) =>
        el.getBoundingClientRect().width > 0 &&
        el.querySelector('svg path[d="m15 18-6-6 6-6"]'),
    );
    const arrowEl = backEl?.querySelector("svg") ?? null;
    const h1El = header?.querySelector("h1, h2");
    const box = (el: Element) => el.getBoundingClientRect();
    const range = document.createRange();
    if (h1El) range.selectNodeContents(h1El);
    const text = h1El ? range.getBoundingClientRect() : null;
    const title =
      h1El && text
        ? {
            left: arrowEl ? box(arrowEl).left : text.left,
            arrow: arrowEl
              ? {
                  left: box(arrowEl).left,
                  right: box(arrowEl).right,
                  cy: box(arrowEl).top + box(arrowEl).height / 2,
                }
              : null,
            h1: { left: text.left, cy: text.top + text.height / 2 },
          }
        : null;
    // The back arrow's visible glyph: the chevron's path, less half its
    // stroke (the svg box carries 8 px of empty room around the glyph).
    const path = backEl?.querySelector("svg path");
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
      title,
      back:
        backEl && path
          ? {
              glyph: path.getBoundingClientRect().left - stroke / 2,
              right: backEl.getBoundingClientRect().right,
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
  takeover = false,
): string[] {
  const out: string[] = [];
  const expected = columnWidth(width, takeover);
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
  else {
    if (r.back) {
      if (Math.abs(r.back.glyph - r.column.left) > 1) {
        out.push(
          `the back arrow's glyph starts ${Math.round(r.back.glyph - r.column.left)} px off the content edge`,
        );
      }
      if (r.title.h1.left < r.back.right)
        out.push("the title starts under the back arrow");
    } else if (Math.abs(r.title.left - r.column.left) > 1) {
      out.push(
        `the title starts ${r.title.left - r.column.left} px off the content edge`,
      );
    }
    // The arrow leads the title on one row: a phone header (the arrow at
    // the edge, the title centred) fails.
    const a = r.title.arrow;
    if (a) {
      const after = r.title.h1.left - a.right;
      if (after < 0 || after > 20) {
        out.push(
          `the title starts ${Math.round(after)} px after the arrow, not beside it`,
        );
      }
      if (Math.abs(r.title.h1.cy - a.cy) > 3) {
        out.push("the title is not on the arrow's row");
      }
    }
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
  test.describe(`${width}`, () => {
    if (TOUCH.has(width)) test.use({ hasTouch: true });
    for (const spec of PAGES) {
      for (const state of spec.states) {
        const who = spec.actor ? ` as ${spec.actor}` : "";
        test(`${width} ${spec.route}${who} ${state}: designed for the width`, async ({
          page,
        }) => {
          await page.setViewportSize({
            width,
            height: TOUCH.has(width) ? 1133 : 900,
          });
          const pane = spec.paneBelow !== undefined && width < spec.paneBelow;
          // the default persona's no-access needs the seeded customer: other
          // files make that account a designer, so the store is reseeded
          // and held for this test
          const release =
            state === "no-access" && !spec.actor
              ? await takeMockStore(page.request)
              : null;
          try {
            // the console's seeded campaigns, as no other suite has left them
            if (spec.route.startsWith("/dashboard/ads"))
              await page.request.post("/api/mock/v1/testing/reset-ads");
            await signIn(page, spec.actor);
            await holdState(page, spec, state);
            await page.goto(spec.route);
            await expect(
              page
                .locator(
                  pane
                    ? "[data-pane-header] :is(h1, h2)"
                    : "[data-page-header] h1",
                )
                .filter({ visible: true }),
            ).toBeVisible();
            // the loaded page, not its skeleton
            await expect(page.locator('main [aria-busy="true"]')).toHaveCount(
              0,
            );
            if (state !== "default") {
              await expect(page.locator("[data-page-state] > *")).toBeVisible();
            }
            // The state drawn is the one asked for: a failed list offers Try
            // Again (a 500 once drew the vault's empty state).
            const retry = page
              .locator("[data-page-state]")
              .getByRole("button", { name: "Try Again" });
            if (state === "error") await expect(retry).toBeVisible();
            if (state === "empty") await expect(retry).toHaveCount(0);
            await page.waitForTimeout(500);
            expect(
              faults(
                width,
                state,
                await read(page),
                spec.drillIn || pane,
                spec.takeover,
              ),
            ).toEqual([]);
          } finally {
            release?.();
          }
        });
      }
    }
  });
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

test("the check fails a drill-in page whose arrow and title leave the content edge", async ({
  page,
}) => {
  await page.setViewportSize({ width: 1440, height: 900 });
  await signIn(page);
  await page.goto("/dashboard/live");
  await expect(page.locator("[data-page-header] h1")).toBeVisible();
  expect(faults(1440, "default", await read(page), true)).toEqual([]);
  // the phone header's centred title row, lifted into the wide page
  await page.addStyleTag({
    content: "[data-page-header]{padding-left:30px!important}",
  });
  await page.waitForTimeout(200);
  // a drill-in leads with its arrow, so the arrow's glyph is what leaves the edge
  const found = faults(1440, "default", await read(page), true);
  expect(found.join("\n")).toContain(
    "the back arrow's glyph starts 30 px off the content edge",
  );
});

test("the check fails a phone header lifted into a drill-in page: the arrow at the edge, the title centred", async ({
  page,
}) => {
  await page.setViewportSize({ width: 834, height: 1133 });
  await signIn(page);
  await page.goto("/dashboard/events/evt-ankara-night-market");
  const visible = page
    .locator("[data-page-header] h1")
    .filter({ visible: true });
  await expect(visible).toBeVisible();
  expect(faults(834, "default", await read(page), true)).toEqual([]);
  // the phone's 1fr / auto / 1fr row: arrow at the left, title in the middle
  await page.addStyleTag({
    content:
      "[data-item-title]{display:grid!important;grid-template-columns:1fr auto 1fr!important}[data-item-title] h1{flex:none!important}",
  });
  await page.waitForTimeout(200);
  const found = faults(834, "default", await read(page), true).join("\n");
  expect(found).toMatch(/the title starts \d+ px after the arrow/);
  expect(found).not.toContain("off the content edge");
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

test("the check fails a back arrow on a destination and its absence on a drill-in", async ({
  page,
}) => {
  await page.setViewportSize({ width: 1280, height: 900 });
  await signIn(page, CREATOR);
  await page.goto("/dashboard/live/go");
  await expect(page.locator("[data-page-header] h1")).toBeVisible();
  expect(faults(1280, "default", await read(page))).toEqual([]);
  // Go Live given a back arrow, as on 7 Dec ("opened from runways")
  await page.evaluate(() => {
    const header = document.querySelector("[data-page-header]")!;
    const button = document.createElement("button");
    button.className = "grid size-10 place-items-center -ml-2";
    button.innerHTML =
      '<svg width="24" height="24" viewBox="0 0 24 24"><path d="m15 18-6-6 6-6"/></svg>';
    header.prepend(button);
  });
  const destination = faults(1280, "default", await read(page)).join("\n");
  expect(destination).toContain("a back arrow on a page the rail opens");
  await page.goto("/dashboard/events/new");
  await expect(page.locator("[data-page-header] h1")).toBeVisible();
  await page.addStyleTag({
    content: "[data-page-header] > button{display:none!important}",
  });
  const drill = faults(1280, "default", await read(page), true).join("\n");
  expect(drill).toContain("a drill-in page with no back arrow");
});
