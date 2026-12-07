// "The grids should be perfect grids", in the app: every tile grid has one
// gap between columns and rows, equal tiles, and square tiles on Discover from
// 744 (md). The painted tile is measured, not its list item, so space under a tile
// counts as gap.
import { expect, test, type Page } from "@playwright/test";
import { holdMockStore } from "./store-lock";

holdMockStore();
test.describe.configure({ mode: "serial" });

const WIDTHS = [1440, 1280, 1024, 834, 744, 393] as const;
const THEMES = ["light", "dark"] as const;
const TOL = 0.75;

interface Tile {
  left: number;
  top: number;
  width: number;
  height: number;
}
interface Measured {
  gap: number;
  rowGap: number;
  tiles: Tile[];
}

test.beforeAll(async ({ request }) => {
  const res = await request.post("/api/mock/v1/testing/reset");
  if (!res.ok()) throw new Error("mock store reset failed");
});

async function signIn(page: Page, theme: string) {
  await page.addInitScript((t) => {
    window.sessionStorage.setItem("apparule.testmode.actor", "amara.designs");
    window.localStorage.setItem("apparule.theme", t);
  }, theme);
  await page.goto("/signin");
  await page.getByRole("button", { name: /continue with google/i }).click();
  await page.waitForURL("**/dashboard");
}

async function measure(page: Page, testId: string): Promise<Measured> {
  const grid = page.getByTestId(testId);
  await expect(grid).toBeVisible();
  return grid.evaluate((el) => {
    const style = getComputedStyle(el);
    return {
      gap: parseFloat(style.columnGap) || 0,
      rowGap: parseFloat(style.rowGap) || 0,
      tiles: [...el.children].map((cell) => {
        const r = (cell.firstElementChild ?? cell).getBoundingClientRect();
        return { left: r.left, top: r.top, width: r.width, height: r.height };
      }),
    };
  });
}

function findings(name: string, grid: Measured, square: boolean): string[] {
  const out: string[] = [];
  const { tiles, gap } = grid;
  if (tiles.length < 2)
    return [`${name}: only ${tiles.length} tiles to measure`];
  if (grid.rowGap !== gap)
    out.push(`${name}: column gap ${gap} and row gap ${grid.rowGap} differ`);
  for (const t of tiles) {
    if (
      Math.abs(t.width - tiles[0].width) > TOL ||
      Math.abs(t.height - tiles[0].height) > TOL
    )
      out.push(
        `${name}: tiles are ${tiles[0].width.toFixed(1)}x${tiles[0].height.toFixed(1)} and ${t.width.toFixed(1)}x${t.height.toFixed(1)}`,
      );
    if (square && Math.abs(t.width - t.height) > TOL)
      out.push(
        `${name}: a tile is ${t.width.toFixed(1)}x${t.height.toFixed(1)}, not square`,
      );
  }
  const rows: Tile[][] = [];
  for (const t of [...tiles].sort((a, b) => a.top - b.top || a.left - b.left)) {
    const row = rows.find((r) => Math.abs(r[0].top - t.top) <= TOL);
    if (row) row.push(t);
    else rows.push([t]);
  }
  for (const row of rows)
    for (let i = 1; i < row.length; i += 1) {
      const between = row[i].left - (row[i - 1].left + row[i - 1].width);
      if (Math.abs(between - gap) > TOL)
        out.push(`${name}: column gap ${between.toFixed(1)} is not ${gap}`);
    }
  for (let i = 1; i < rows.length; i += 1) {
    const between =
      rows[i][0].top - (rows[i - 1][0].top + rows[i - 1][0].height);
    if (Math.abs(between - gap) > TOL)
      out.push(`${name}: row gap ${between.toFixed(1)} is not ${gap}`);
  }
  return [...new Set(out)];
}

for (const theme of THEMES) {
  for (const width of WIDTHS) {
    test(`${theme} ${width}: Discover and profile tile grids are perfect grids`, async ({
      page,
    }) => {
      await page.setViewportSize({ width, height: 900 });
      await signIn(page, theme);
      await page.goto("/dashboard/explore");
      const looks = await measure(page, "looks-grid");
      await page.goto("/dashboard/profile");
      const profile = await measure(page, "profile-grid");
      expect([
        ...findings("looks-grid", looks, width >= 744),
        ...findings("profile-grid", profile, false),
      ]).toEqual([]);
    });
  }
}
