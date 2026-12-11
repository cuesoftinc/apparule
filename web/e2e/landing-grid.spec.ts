// "The grids should be perfect grids": every card set of the apparule.com
// landing is a real grid at every width and in both themes. For each
// `[data-grid]` container that is on screen it measures its children and
// requires: nothing overlaps, nothing leaves the container, one gap
// everywhere (the same between columns and rows), rows hold cards of equal height, a column's cards are
// equally wide in every row, every card picture is equally tall, every column ends on the grid's bottom edge, and
// no row is left ragged (it fills the width, or sits centred). The How It Works
// phone strip is five recordings in one wrapping row: its phones keep one
// column gap and one row gap of their own (a phone floats and fans, so its rows
// sit further apart than its columns).
import { expect, test, type Page } from "@playwright/test";
import { motionOff } from "./slideshow-helpers";

const WIDTHS = [1440, 1280, 1024, 834, 744, 393, 360] as const;
const THEMES = ["light", "dark"] as const;
const TOL = 0.75;

interface Cell {
  left: number;
  top: number;
  width: number;
  height: number;
  span: boolean;
  photo: number | null;
}
interface Measured {
  name: string;
  parent: { left: number; top: number; width: number; height: number };
  columnGap: number;
  rowGap: number;
  cells: Cell[];
}

async function measureGrids(page: Page): Promise<Measured[]> {
  return page.evaluate(() => {
    const out: Measured[] = [];
    // card sets only: the open-source chapter's `.ln-grid` layouts sit on the columns, which landing-open-source measures
    for (const grid of document.querySelectorAll<HTMLElement>(
      "[data-grid]:not(.ln-grid)",
    )) {
      if (grid.getBoundingClientRect().height === 0) continue;
      // under 744 the hero's cards are one swipeable row (R127): the first card is the one in view, the others wait off screen
      const swipe =
        grid.dataset.grid === "hero" &&
        getComputedStyle(grid).display !== "grid";
      const box = grid.getBoundingClientRect();
      out.push({
        name: grid.dataset.grid ?? "grid",
        columnGap: parseFloat(getComputedStyle(grid).columnGap) || 0,
        rowGap: parseFloat(getComputedStyle(grid).rowGap) || 0,
        parent: {
          left: box.left,
          top: box.top,
          width: box.width,
          height: box.height,
        },
        cells: [...grid.children]
          .slice(0, swipe ? 1 : undefined)
          .filter((child) => child.getBoundingClientRect().width > 0)
          .map((child) => {
            const r = child.getBoundingClientRect();
            const photo = child.querySelector<HTMLElement>("[data-photo]");
            return {
              photo: photo ? photo.getBoundingClientRect().height : null,
              left: r.left,
              top: r.top,
              width: r.width,
              height: r.height,
              span:
                child.hasAttribute("data-span") ||
                child.querySelector(":scope > [data-span]") !== null,
            };
          }),
      });
    }
    return out;
  });
}

function findings(grid: Measured): string[] {
  const out: string[] = [];
  const { cells, parent, name } = grid;
  const GAP = grid.columnGap;
  // the phone strip wraps three then two: its rows keep the grid's own row gap
  const rowGap = name === "strip" ? grid.rowGap : GAP;
  // a card as wide as the grid beside narrower ones is a full row (the third promoted post on phones): it takes part in the row rules only
  const fullRow = (c: Cell) =>
    cells.length > 1 &&
    c.width >= parent.width - TOL &&
    cells.some((o) => o.width < parent.width - TOL);
  if (name === "strip" ? grid.rowGap <= 0 : grid.columnGap !== grid.rowGap)
    out.push(
      name === "strip"
        ? `${name}: the row gap ${grid.rowGap} is not set`
        : `${name}: column gap ${grid.columnGap} and row gap ${grid.rowGap} differ`,
    );
  const label = (i: number) => `${name}[${i}]`;
  // inside the container
  cells.forEach((c, i) => {
    if (
      c.left < parent.left - TOL ||
      c.left + c.width > parent.left + parent.width + TOL ||
      c.top < parent.top - TOL ||
      c.top + c.height > parent.top + parent.height + TOL
    )
      out.push(`${label(i)} leaves its grid`);
  });
  // no overlap
  for (let i = 0; i < cells.length; i += 1)
    for (let j = i + 1; j < cells.length; j += 1) {
      const a = cells[i];
      const b = cells[j];
      const w =
        Math.min(a.left + a.width, b.left + b.width) - Math.max(a.left, b.left);
      const h =
        Math.min(a.top + a.height, b.top + b.height) - Math.max(a.top, b.top);
      if (w > TOL && h > TOL) out.push(`${label(i)} overlaps ${label(j)}`);
    }
  // every card picture in the grid is the same height
  const photos = cells.filter((c) => !c.span && c.photo !== null);
  for (const c of photos)
    if (Math.abs((c.photo as number) - (photos[0].photo as number)) > TOL)
      out.push(
        `${name}: card pictures are ${(photos[0].photo as number).toFixed(1)} and ${(c.photo as number).toFixed(1)} tall`,
      );
  // rows by top edge
  const rows: Cell[][] = [];
  for (const c of [...cells].sort((a, b) => a.top - b.top || a.left - b.left)) {
    const row = rows.find((r) => Math.abs(r[0].top - c.top) <= TOL);
    if (row) row.push(c);
    else rows.push([c]);
  }
  // horizontal gaps inside a row, vertical gaps between rows
  for (const row of rows) {
    row.sort((a, b) => a.left - b.left);
    for (let i = 1; i < row.length; i += 1) {
      const gap = row[i].left - (row[i - 1].left + row[i - 1].width);
      if (Math.abs(gap - GAP) > TOL)
        out.push(`${name}: column gap ${gap.toFixed(1)} is not ${GAP}`);
    }
    // equal heights in a row (cells that span rows are measured by their column)
    const plain = row.filter((c) => !c.span);
    if (plain.length > 1) {
      const h0 = plain[0].height;
      for (const c of plain)
        if (Math.abs(c.height - h0) > TOL)
          out.push(
            `${name}: a row holds heights ${h0.toFixed(1)} and ${c.height.toFixed(1)}`,
          );
    }
    // ragged rows: left and right margins match (a grid with a spanning cell has partial rows by design)
    if (cells.some((c) => c.span)) continue;
    const left = row[0].left - parent.left;
    const right =
      parent.left +
      parent.width -
      (row[row.length - 1].left + row[row.length - 1].width);
    if (Math.abs(left - right) > TOL)
      out.push(
        `${name}: a row is ragged (left ${left.toFixed(1)}, right ${right.toFixed(1)})`,
      );
  }
  for (let i = 1; i < rows.length; i += 1) {
    const above = rows[i - 1].filter((c) => !c.span);
    if (above.length === 0 || rows[i].some((c) => c.span)) continue;
    const prev = Math.max(...above.map((c) => c.top + c.height));
    const gap = rows[i][0].top - prev;
    if (Math.abs(gap - rowGap) > TOL)
      out.push(`${name}: row gap ${gap.toFixed(1)} is not ${rowGap}`);
  }
  // a column's cells are equally wide in every row
  const columns = new Map<number, Cell[]>();
  for (const c of cells) {
    if (fullRow(c)) continue;
    const key = [...columns.keys()].find((k) => Math.abs(k - c.left) <= TOL);
    if (key === undefined) columns.set(c.left, [c]);
    else columns.get(key)!.push(c);
  }
  for (const [left, col] of columns)
    for (const c of col.filter((cell) => !cell.span && !fullRow(cell)))
      if (
        Math.abs(
          c.width - col.filter((cell) => !cell.span && !fullRow(cell))[0].width,
        ) > TOL
      )
        out.push(
          `${name}: column at ${left.toFixed(0)} holds widths ${col[0].width.toFixed(1)} and ${c.width.toFixed(1)}`,
        );
  // every column ends on the grid's bottom edge (grids with a spanning cell)
  const bottom = Math.max(...cells.map((c) => c.top + c.height));
  for (const [left, col] of cells.some((c) => c.span) ? columns : []) {
    const end = Math.max(...col.map((c) => c.top + c.height));
    if (Math.abs(end - bottom) > TOL)
      out.push(
        `${name}: the column at ${left.toFixed(0)} ends ${(bottom - end).toFixed(1)} short`,
      );
  }
  return out;
}

for (const theme of THEMES) {
  for (const width of WIDTHS) {
    test(`${theme} ${width}: every card set is a perfect grid, nothing overflows`, async ({
      page,
    }) => {
      await page.addInitScript(
        (t) => localStorage.setItem("apparule.theme", t),
        theme,
      );
      await motionOff(page);
      await page.setViewportSize({ width, height: 900 });
      await page.goto("/");
      await page.evaluate(() => document.fonts.ready);
      const grids = await measureGrids(page);
      // eight card sets: the two scroll scenes are canvases, not card grids
      expect(
        grids.length,
        "the page has card sets to measure",
      ).toBeGreaterThanOrEqual(8);
      const bad = grids.flatMap(findings);
      expect(bad).toEqual([]);
      const overflow = await page.evaluate(
        () =>
          document.documentElement.scrollWidth -
          document.documentElement.clientWidth,
      );
      expect(overflow, "no horizontal overflow").toBeLessThanOrEqual(0);
    });
  }
}

test("Reduce Motion: the card grids are perfect grids too", async ({
  page,
}) => {
  await page.emulateMedia({ reducedMotion: "reduce" });
  for (const width of [1440, 834, 393]) {
    await page.setViewportSize({ width, height: 900 });
    await page.goto("/");
    const grids = await measureGrids(page);
    const names = grids.map((g) => g.name);
    // the scenes freeze on their final frame: no still-frame grids replace them
    expect(names).toEqual(
      expect.arrayContaining([
        "hero",
        "market",
        "steps",
        "strip",
        "features",
        "sponsored",
        "trust-screens",
        "faces",
      ]),
    );
    expect(names).not.toContain("stills");
    expect(names).not.toContain("phone-stills");
    expect(names).not.toContain("keyframes");
    expect(grids.flatMap(findings)).toEqual([]);
  }
});
