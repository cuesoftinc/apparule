// Profile, Settings, Moderation and Under Review are designed for the width
// they are on [7 Dec 2026, C84, C87]: "it's like you didn't take time to
// really design the platform for each screen size". From 744 the profile
// header puts a 120 px avatar beside left-aligned stats and buttons at their
// own width, and the tile grid takes the content column (3 columns, 4 from
// 1024, 5 from 1280); Settings and Moderation are a list column beside the
// open pane from 880 (320, 360 from 1024, 400 from 1280), one column under
// it; a settings form keeps a readable width; Under Review is two columns
// from 1024. Phones keep the phone layouts. The scaffold geometry itself
// (content column, title edge, centred states) is desktop-scaffold.spec.ts.
import { expect, test, type Page } from "@playwright/test";
import { holdMockStore } from "./store-lock";

holdMockStore();
test.describe.configure({ mode: "serial" });

test.beforeAll(async ({ request }) => {
  const res = await request.post("/api/mock/v1/testing/reset");
  if (!res.ok()) throw new Error("mock store reset failed");
});

const WIDTHS = [1440, 1280, 1024, 834, 744, 393] as const;
const listWidth = (w: number) =>
  w >= 1280 ? 400 : w >= 1024 ? 360 : w >= 880 ? 320 : null;
const columns = (w: number) => (w >= 1280 ? 5 : w >= 1024 ? 4 : 3);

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

const box = async (page: Page, selector: string) => {
  const b = await page.locator(selector).first().boundingBox();
  if (!b) throw new Error(`${selector} has no box`);
  return b;
};

/** The profile header and grid faults at one width. */
async function profileFaults(page: Page, width: number): Promise<string[]> {
  const out: string[] = [];
  const avatar = await box(page, '[aria-label="Profile"] [data-wide]');
  const stats = await box(page, '[aria-label="Profile"] ul');
  const button = await box(page, '[aria-label="Profile"] button[data-tone]');
  if (width >= 744) {
    if (Math.abs(avatar.width - 120) > 0.5)
      out.push(`avatar ${avatar.width} wide, not 120`);
    if (stats.x < avatar.x + avatar.width + 24)
      out.push("the stats are not beside the avatar");
    if (stats.y > avatar.y + avatar.height)
      out.push("the stats sit under the avatar");
    if (button.width > 260)
      out.push(`a profile button is stretched to ${button.width}`);
  } else {
    if (Math.abs(avatar.width - 72) > 0.5)
      out.push(`phone avatar ${avatar.width} wide, not 72`);
    if (button.width < 150) out.push("phone buttons are not side by side");
  }
  const tracks = await page
    .getByTestId("profile-grid")
    .evaluate(
      (el) => getComputedStyle(el).gridTemplateColumns.split(" ").length,
    );
  if (tracks !== columns(width))
    out.push(`${tracks} grid columns, expected ${columns(width)}`);
  return out;
}

/** A list column beside the open pane from 880, one column under it. */
async function splitFaults(
  page: Page,
  width: number,
  list: string,
  pane: string,
): Promise<string[]> {
  const out: string[] = [];
  const expected = listWidth(width);
  const l = await page.locator(list).boundingBox();
  const p = await page.locator(pane).boundingBox();
  if (expected === null) {
    if (l && p) out.push("list and pane both show under 880");
    return out;
  }
  if (!l || !p) return ["the list or the pane is missing from 880"];
  if (Math.abs(l.width - expected) > 1)
    out.push(`list column ${l.width} wide, expected ${expected}`);
  if (p.x < l.x + l.width + 16) out.push("the pane is not beside the list");
  return out;
}

/**
 * A pane's title row from 744 starts at the pane's content edge: the page
 * column's edge while the pane is alone (under 880), 16 px into the pane
 * slot beside the list; a back arrow's 44 px target sits 18 px out so its
 * glyph meets the edge, as every drill-in's arrow (desktop-scaffold.spec.ts).
 * Under 744 the title is centred (the phone header).
 */
async function paneTitleFaults(
  page: Page,
  width: number,
  slot: string,
): Promise<string[]> {
  const r = await page.evaluate((sel) => {
    const slotEl = document.querySelector(sel)!;
    const header = slotEl.querySelector("[data-pane-header]")!;
    const visible = (el: Element | null) =>
      el && el.checkVisibility() ? el.getBoundingClientRect() : null;
    const column = document
      .querySelector("[data-page-content]")!
      .getBoundingClientRect();
    const s = slotEl.getBoundingClientRect();
    const t = visible(header.querySelector("h1,h2"))!;
    const a = visible(header.querySelector("a,button"));
    return {
      column: column.left,
      slot: { left: s.left, width: s.width },
      title: { left: t.left, centre: t.left + t.width / 2 },
      arrow: a ? a.left : null,
    };
  }, slot);
  const out: string[] = [];
  if (width < 744) {
    const centre = r.slot.left + r.slot.width / 2;
    if (Math.abs(r.title.centre - centre) > 2)
      out.push(`phone pane title ${r.title.centre - centre} px off centre`);
    return out;
  }
  const edge = width < 880 ? r.column : r.slot.left + 16;
  if (width >= 880 && r.arrow !== null)
    out.push("a back arrow beside the list");
  if (r.arrow !== null && Math.abs(r.arrow - (edge - 18)) > 1)
    out.push(`the pane arrow starts ${r.arrow - edge} px off the edge`);
  if (r.arrow === null && Math.abs(r.title.left - edge) > 1)
    out.push(`the pane title starts ${r.title.left - edge} px off the edge`);
  return out;
}

/** The report pane beside the queue (from 880), or alone under it. */
async function reportPaneFaults(page: Page, width: number): Promise<string[]> {
  const r = await page.evaluate(() => {
    const rect = (el: Element | null) =>
      el && el.checkVisibility() ? el.getBoundingClientRect() : null;
    const pane = document.querySelector(
      '[data-testid="moderation-report-pane"]',
    )!;
    const header = rect(pane.querySelector("[data-pane-header]"));
    const firstSection = rect(
      pane.querySelector("[data-testid=report-detail] h2"),
    );
    const firstRow = rect(document.querySelector('[data-testid="queue-row"]'));
    const actions = rect(
      document.querySelector('[data-testid="report-actions"]'),
    );
    const section = pane.querySelector("[data-testid=report-detail] h2");
    const range = document.createRange();
    range.selectNodeContents(section!);
    const p = pane.getBoundingClientRect();
    return {
      header: header ? { top: header.top, bottom: header.bottom } : null,
      sectionTop: firstSection ? firstSection.top : null,
      firstRow: firstRow ? { top: firstRow.top, right: firstRow.right } : null,
      actions: actions
        ? {
            top: actions.top,
            bottom: actions.bottom,
            left: actions.left,
            right: actions.right,
          }
        : null,
      sectionText: range.getBoundingClientRect().left,
      pane: {
        left: p.left,
        right: p.right,
        top: p.top,
        bottom: Math.min(p.bottom, innerHeight),
      },
      column: document
        .querySelector("[data-page-content]")!
        .getBoundingClientRect().left,
      viewport: innerHeight,
    };
  });
  const out: string[] = [];
  if (!r.header) out.push("the report pane has no title row");
  if (!r.actions) out.push("the report actions are not drawn");
  // the first section title follows the pane title with no extra band, from
  // 744 (the phone keeps its 19 px, held by phone-parity.spec.ts, C87)
  if (
    width >= 744 &&
    r.header &&
    r.sectionTop !== null &&
    Math.abs(r.sectionTop - r.header.bottom) > 0.5
  )
    out.push(
      `the report starts ${r.sectionTop - r.header.bottom} px under its title row`,
    );
  if (width >= 880) {
    if (!r.firstRow) return [...out, "the queue is not beside the report"];
    if (r.header && Math.abs(r.header.top - r.firstRow.top) > 1)
      out.push(
        `the report pane starts ${r.header.top - r.firstRow.top} px below the list`,
      );
    // the same gutter as Settings: 32 px gap, then the pane's 16 px inset
    if (Math.abs(r.sectionText - (r.pane.left + 16)) > 1)
      out.push(
        `the report content starts ${r.sectionText - r.pane.left} px into the pane, not 16`,
      );
    if (
      r.actions &&
      (r.actions.bottom > r.pane.bottom + 0.5 || r.actions.top < r.pane.top)
    )
      out.push(
        `the report actions sit at ${r.actions.top}-${r.actions.bottom}, outside the pane's view (ends ${r.pane.bottom})`,
      );
    // the actions are the pane's footer: at its foot, their rule from one
    // content edge to the other (16 px inside the pane on both sides)
    if (r.actions) {
      if (
        Math.abs(r.actions.left - (r.pane.left + 16)) > 1 ||
        Math.abs(r.actions.right - (r.pane.right - 16)) > 1
      )
        out.push(
          `the report actions run ${r.actions.left - r.pane.left} to ${r.pane.right - r.actions.right} px inside the pane, not 16 and 16`,
        );
      if (Math.abs(r.actions.bottom - r.pane.bottom) > 1)
        out.push(
          `the report actions end ${r.pane.bottom - r.actions.bottom} px above the pane's foot`,
        );
    }
  } else if (width >= 744) {
    if (r.firstRow) out.push("the queue shows beside a report under 880");
    if (Math.abs(r.sectionText - r.column) > 1)
      out.push(
        `the report content starts ${r.sectionText - r.column} px off the content edge`,
      );
  }
  return out;
}

for (const width of WIDTHS) {
  const height = width === 834 ? 1112 : width === 744 ? 1133 : 900;
  const touch = width < 1024;
  test.describe(`${width}`, () => {
    test.use({
      viewport: { width, height },
      hasTouch: touch,
      isMobile: touch,
    });

    test("profiles: header beside the avatar, the grid across the column", async ({
      page,
    }) => {
      await signIn(page, "ada.eze");
      await page.goto("/dashboard/amara.designs");
      await expect(page.getByTestId("profile-grid")).toBeVisible();
      await expect(
        page.locator("[data-page-header]").getByRole("button", {
          name: "Back",
        }),
      ).toBeVisible();
      expect(await profileFaults(page, width)).toEqual([]);
      // the initials keep one size in the avatar, also after the page changes
      const initials = page.locator("[data-wide] .select-none");
      const size = width >= 744 ? "20px" : "12px";
      await expect(initials).toHaveCSS("font-size", size);
      await page.getByRole("tab", { name: "Tagged" }).click();
      await expect(initials).toHaveCSS("font-size", size);
      await page.getByTestId("stat-followers").click();
      await expect(page.getByRole("dialog")).toBeVisible();
      await expect(initials).toHaveCSS("font-size", size);
      await page.keyboard.press("Escape");
      await page.goto("/dashboard/ada.eze");
      await expect(
        page.getByRole("button", { name: "Edit Profile" }),
      ).toBeVisible();
      // your own profile opens from the rail: no back arrow
      await expect(
        page.locator("[data-page-header]").getByRole("button", {
          name: "Back",
        }),
      ).toHaveCount(0);
    });

    test("settings and moderation: list beside the pane from 880, forms at a readable width", async ({
      page,
    }) => {
      await signIn(page);
      await page.goto("/dashboard/settings/profile");
      await expect(page.getByTestId("profile-pane")).toBeVisible();
      expect(
        await splitFaults(
          page,
          width,
          '[data-testid="settings-list-pane"]',
          '[data-testid="settings-pane-slot"]',
        ),
      ).toEqual([]);
      const form = await box(page, '[data-testid="profile-pane"] form');
      // beside the list a readable 528 px; alone on its route under 880 the
      // pane is the page, and its form runs to the content column's right
      // edge like every sibling page at iPad widths
      if (width >= 880) expect(form.width).toBeLessThanOrEqual(528.5);
      else if (width >= 744) {
        const column = await box(page, "[data-page-content]");
        // the form box carries the pane's 16 px inset past the edge
        expect(form.x + form.width).toBeGreaterThanOrEqual(
          column.x + column.width - 1,
        );
      }
      expect(
        await paneTitleFaults(
          page,
          width,
          '[data-testid="settings-pane-slot"]',
        ),
      ).toEqual([]);

      await page.goto("/dashboard/admin/moderation");
      await expect(page.getByTestId("queue-row").first()).toBeVisible();
      expect(
        await splitFaults(
          page,
          width,
          '[data-testid="moderation-list-pane"]',
          '[data-testid="report-detail"]',
        ),
      ).toEqual([]);
      if (width >= 880) {
        expect(await reportPaneFaults(page, width)).toEqual([]);
        expect(
          await paneTitleFaults(
            page,
            width,
            '[data-testid="moderation-report-pane"]',
          ),
        ).toEqual([]);
      }
    });

    test("moderation: a report opened on its own address", async ({ page }) => {
      await signIn(page);
      await page.goto("/dashboard/admin/moderation?report=rep-1");
      await expect(page.getByTestId("report-detail")).toBeVisible();
      expect(await reportPaneFaults(page, width)).toEqual([]);
      expect(
        await paneTitleFaults(
          page,
          width,
          '[data-testid="moderation-report-pane"]',
        ),
      ).toEqual([]);
      if (width < 880) {
        // the arrow goes back to the queue
        await page.getByRole("link", { name: "Back to reports" }).click();
        await page.waitForURL("**/dashboard/admin/moderation");
        await expect(page.getByTestId("queue-row").first()).toBeVisible();
      }
    });

    test("settings: the loading rows mirror the loaded rows, the load error is centred", async ({
      page,
    }) => {
      test.skip(width < 744, "phones: phone-parity.spec.ts");
      await signIn(page);
      // where the loaded rows sit: the list under 880, Account and Data beside it
      const where =
        width >= 880
          ? '[data-testid="settings-pane-slot"]'
          : '[data-testid="settings-list-pane"]';
      const rows = (sel: string) =>
        page.evaluate((s) => {
          const root = document.querySelector(s)!;
          const tops = (q: string) =>
            [...root.querySelectorAll(q)]
              .filter((el) => el.checkVisibility())
              .map((el) => Math.round(el.getBoundingClientRect().top));
          return {
            title: tops("[data-pane-header] h2"),
            heads: tops("h2:not([data-pane-header] h2), [data-skeleton-head]"),
            rows: tops(
              'a[class*="min-h-14"], button[class*="min-h-14"], div[class*="min-h-14"]',
            ),
          };
        }, sel);
      await page.goto("/dashboard/settings");
      await expect(
        page.getByRole("navigation", { name: "Settings" }),
      ).toBeVisible();
      await expect(page.locator('[aria-busy="true"]:visible')).toHaveCount(0);
      const loaded = await rows(where);
      expect(loaded.rows.length, "read no loaded rows").toBeGreaterThan(3);

      // held: the account never answers while the skeleton is read
      await page.route("**/api/mock/v1/consent", () => undefined);
      await page.reload();
      await expect(
        page.locator('[data-testid="rows-skeleton"]:visible').first(),
      ).toBeVisible();
      const loading = await rows(where);
      await page.unrouteAll({ behavior: "ignoreErrors" });
      expect(loading).toEqual(loaded);

      await page.route("**/api/mock/v1/consent", (route) =>
        route.fulfill({
          status: 500,
          json: { error: { code: "internal", message: "x" } },
        }),
      );
      await page.reload();
      const alert = page
        .getByRole("alert")
        .filter({ hasText: "Couldn't load settings" });
      await expect(alert).toBeVisible();
      const c = await alert.evaluate((el) => {
        const kids = [...el.children].map((k) => k.getBoundingClientRect());
        const top = Math.min(...kids.map((k) => k.top));
        const bottom = Math.max(...kids.map((k) => k.bottom));
        const left = Math.min(...kids.map((k) => k.left));
        const right = Math.max(...kids.map((k) => k.right));
        const area = (el.closest("[data-page-state]") ??
          el.closest(
            '[data-testid="settings-pane-slot"]',
          ))!.getBoundingClientRect();
        const head = el
          .closest('[data-testid="settings-pane-slot"]')
          ?.querySelector("[data-pane-header]")
          ?.getBoundingClientRect();
        const areaTop = head ? head.bottom : area.top;
        return {
          dx: (left + right) / 2 - (area.left + area.right) / 2,
          dy: (top + bottom) / 2 - (areaTop + area.bottom) / 2,
          inPane: Boolean(el.closest('[data-testid="settings-pane-slot"]')),
        };
      });
      expect(c.inPane, "the error's place").toBe(width >= 880);
      expect(Math.abs(c.dx), `${c.dx} px off centre across`).toBeLessThan(2);
      expect(Math.abs(c.dy), `${c.dy} px off centre down`).toBeLessThan(2);
      if (width >= 880)
        await expect(
          page.getByRole("navigation", { name: "Settings" }),
        ).toBeVisible();
    });

    test("under review: two columns from 1024, one under it", async ({
      page,
    }) => {
      await signIn(page);
      await page.goto("/dashboard/review/post-review-1");
      const banner = await box(page, '[data-testid="review-banner"]');
      const next = await box(page, 'h2:text("What Happens Next")');
      if (width >= 1024) {
        expect(next.x).toBeGreaterThan(banner.x + banner.width);
        expect(Math.abs(next.y - banner.y)).toBeLessThan(2);
      } else {
        expect(next.y).toBeGreaterThan(banner.y + banner.height);
      }
    });
  });
}

for (const [width, height] of [
  [1440, 900],
  [1280, 640],
  [1024, 700],
] as const) {
  test(`${width}x${height}: Log Out shows whole at the foot of the Settings list`, async ({
    page,
  }) => {
    await page.setViewportSize({ width, height });
    await signIn(page);
    await page.goto("/dashboard/settings");
    const row = page.getByTestId("settings-log-out");
    await expect(row).toBeVisible();
    const seen = await row.evaluate((el) => {
      const b = el.getBoundingClientRect();
      const list = document
        .querySelector('[data-testid="settings-list-pane"]')!
        .getBoundingClientRect();
      const hit = document.elementFromPoint(
        b.left + b.width / 2,
        b.top + b.height / 2,
      );
      return {
        top: b.top,
        bottom: b.bottom,
        listBottom: Math.min(list.bottom, innerHeight),
        drawn: Boolean(hit && el.contains(hit)),
      };
    });
    // the whole row, inside the list's own view, and not drawn over
    expect(seen.bottom, JSON.stringify(seen)).toBeLessThanOrEqual(
      seen.listBottom + 0.5,
    );
    expect(seen.top).toBeGreaterThanOrEqual(0);
    expect(seen.drawn).toBe(true);
  });
}

test("the profile check fails a stretched phone header on desktop", async ({
  page,
}) => {
  await page.setViewportSize({ width: 1440, height: 900 });
  await signIn(page, "ada.eze");
  await page.goto("/dashboard/amara.designs");
  await expect(page.getByTestId("profile-grid")).toBeVisible();
  // the phone header and grid as they were before 7 Dec
  await page.addStyleTag({
    // in the utilities layer: a layered !important outranks an unlayered one
    content:
      '@layer utilities{[aria-label="Profile"]{display:flex!important;flex-direction:column!important}[aria-label="Profile"] > div:first-child{display:flex!important}[data-wide],[data-wide] > span:last-child{width:72px!important;height:72px!important}[aria-label="Profile"] button[data-tone]{flex:1 1 0%!important}[data-testid="profile-grid"]{grid-template-columns:repeat(3,minmax(0,1fr))!important}}',
  });
  await page.waitForTimeout(200);
  const found = (await profileFaults(page, 1440)).join("\n");
  expect(found).toContain("avatar 72 wide");
  expect(found).toContain("not beside the avatar");
  expect(found).toContain("stretched");
  expect(found).toContain("3 grid columns, expected 5");
});
