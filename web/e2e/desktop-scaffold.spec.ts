// Every page is designed for the screen it is on [7 Dec 2026]: "it's like you
// didn't take time to really design the platform for each screen size". At
// 1024 and wider, a dashboard page on the scaffold (components/dashboard/
// page-scaffold.tsx) fails here when its content column is narrower than the
// scaffold's width, when its content is a narrow column centred between empty
// bands (the phone screen lifted into a wide window), when its title is not
// at the content edge, or when an empty, error or no-access state is not
// centred on both axes in the space left under the header. To add a page:
// put it on the scaffold, then add its route and its states to PAGES.
import { expect, test, type Page, type Route } from "@playwright/test";

const WIDTHS = [1024, 1280, 1440] as const;
const RAIL = 72;
const MAX = 1200;
const margin = (width: number) => (width >= 1280 ? 48 : 40);
/** The content column the scaffold promises beside the rail. */
const columnWidth = (width: number) =>
  Math.min(MAX, width - RAIL - 2 * margin(width));

/** no-access: the persona cannot use the page, so the page is its state. */
type State = "default" | "empty" | "error" | "no-access";
interface PageSpec {
  route: string;
  /** The API path the page lists from, to draw its empty and error states. */
  api?: string;
  states: State[];
  /** A seeded persona other than the default buyer (a designer). */
  actor?: string;
  /**
   * The page is opened from a list on another page (New Event from Events'
   * Host), so from 744 it leads with a back arrow; every other page is a
   * destination and may not carry one.
   */
  drillIn?: true;
}

const DESIGNER = "tunde.o";

const PAGES: PageSpec[] = [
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
  // The creator pages: a buyer meets the upsell or no-access state, a
  // designer the form with its picture beside the fields.
  { route: "/dashboard/create", states: ["no-access"] },
  { route: "/dashboard/create", actor: DESIGNER, states: ["default"] },
  { route: "/dashboard/live/go", states: ["no-access"] },
  { route: "/dashboard/live/go", actor: DESIGNER, states: ["default"] },
  { route: "/dashboard/events/new", drillIn: true, states: ["no-access"] },
  {
    route: "/dashboard/events/new",
    actor: DESIGNER,
    drillIn: true,
    states: ["default"],
  },
];

async function signIn(page: Page, actor?: string) {
  if (actor) {
    await page.addInitScript((who) => {
      sessionStorage.setItem("apparule.testmode.actor", who);
    }, actor);
  }
  await page.goto("/signin");
  await page.getByRole("button", { name: /continue with google/i }).click();
  await page.waitForURL("**/dashboard");
}

async function holdState(page: Page, spec: PageSpec, state: State) {
  if (state === "default" || state === "no-access" || !spec.api) return;
  await page.route(spec.api, (route: Route) =>
    state === "empty"
      ? route.fulfill({ json: { items: [], next_cursor: null } })
      : route.fulfill({
          status: 500,
          json: { error: { code: "internal" } },
        }),
  );
}

interface Reading {
  main: { left: number; right: number };
  column: { left: number; width: number } | null;
  title: { left: number } | null;
  /** A back arrow on the page header: its glyph's left, its button's right. */
  back: { left: number; right: number } | null;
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
    const backButton = document.querySelector<HTMLElement>(
      "[data-page-header] > button",
    );
    const glyph = backButton?.querySelector("svg");
    const back =
      backButton && glyph && backButton.offsetParent !== null
        ? {
            left: glyph.getBoundingClientRect().left,
            right: backButton.getBoundingClientRect().right,
          }
        : null;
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
      back,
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
  // Only a drill-in page leads with a back arrow, its glyph on the content
  // edge; a destination (anything the rail or the Create menu opens) has
  // none, and its title starts on the content edge.
  if (r.back && !drillIn)
    out.push("a back arrow on a page that is not a drill-in");
  if (!r.back && drillIn) out.push("a drill-in page with no back arrow");
  if (!r.title) out.push("no page title");
  else if (r.back) {
    if (Math.abs(r.back.left - r.column.left) > 1)
      out.push(
        `the back arrow starts ${r.back.left - r.column.left} px off the content edge`,
      );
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
        await signIn(page, spec.actor);
        await holdState(page, spec, state);
        await page.goto(spec.route);
        await expect(page.locator("[data-page-header] h1")).toBeVisible();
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
  await holdState(page, PAGES[0]!, "empty");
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

test("the check fails a back arrow on a destination and its absence on a drill-in", async ({
  page,
}) => {
  await page.setViewportSize({ width: 1280, height: 900 });
  await signIn(page, DESIGNER);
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
  expect(destination).toContain(
    "a back arrow on a page that is not a drill-in",
  );
  await page.goto("/dashboard/events/new");
  await expect(page.locator("[data-page-header] h1")).toBeVisible();
  await page.addStyleTag({
    content: "[data-page-header] > button{display:none!important}",
  });
  const drill = faults(1280, "default", await read(page), true).join("\n");
  expect(drill).toContain("a drill-in page with no back arrow");
});
