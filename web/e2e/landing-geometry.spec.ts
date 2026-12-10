// G3, geometry (extends landing-grid.spec.ts and landing-screen.spec.ts): at
// 1440, 1180, 834, 744 and 393, Light and Dark, in the edition the server was
// built for: no text is cut short (an ellipsis that shows), and, in the
// open-source edition, every child of a `.ln-grid[data-grid]` starts and ends
// on a column line of its own grid (±1), centred in its span when
// `data-centred`, and an `even-3` row is three equal thirds; and nothing
// overflows sideways from 320 to 1920. Each rule prints what it read and fails
// when it reads nothing.
import { expect, test } from "@playwright/test";
import {
  EDITION,
  THEMES,
  VIEWS,
  band,
  newView,
  openLanding,
} from "./landing-guard-kit";
import { noWebGL } from "./slideshow-helpers";

const WIDTHS = [1440, 1180, 834, 744, 393] as const;
/** The design widths, small phones and each band's last pixel (743, 833, 1179). */
const OVERFLOW_WIDTHS = [
  320, 360, 393, 414, 600, 743, 744, 833, 834, 1024, 1179, 1180, 1280, 1440,
  1920,
];

interface Measures {
  counts: Record<string, number>;
  out: string[];
}

/** In the page: every geometry rule, with what each read. */
function measure(args: { cols: number; gutter: number }): Measures {
  const out: string[] = [];
  const counts: Record<string, number> = {
    textCuts: 0,
    gridItems: 0,
    centred: 0,
  };
  const shown = (el: Element) => el.getClientRects().length > 0;
  const name = (el: Element) =>
    `${el.tagName.toLowerCase()}[${[...el.attributes]
      .filter((a) => a.name.startsWith("data-"))
      .map((a) => `${a.name}=${a.value}`)
      .join(" ")}]`.slice(0, 90);

  // no text cut short: an element that ends in an ellipsis holds its text
  for (const el of document.querySelectorAll<HTMLElement>(".landing *")) {
    if (!el.firstChild || !shown(el)) continue;
    const cs = getComputedStyle(el);
    const clamped = cs.webkitLineClamp !== "none";
    if (cs.textOverflow !== "ellipsis" && !clamped) continue;
    if (!(el.textContent ?? "").trim()) continue;
    counts.textCuts += 1;
    if (
      el.scrollWidth > el.clientWidth ||
      (clamped && el.scrollHeight > el.clientHeight)
    )
      out.push(
        `${name(el)} "${(el.textContent ?? "").trim().slice(0, 30)}": cut short (${el.scrollWidth} in ${el.clientWidth})`,
      );
  }

  // children of the grid utility on column lines
  for (const grid of document.querySelectorAll<HTMLElement>(
    ".landing .ln-grid[data-grid]",
  )) {
    if (!shown(grid)) continue;
    const r = grid.getBoundingClientRect();
    const cs = getComputedStyle(grid);
    const x0 = r.left + parseFloat(cs.paddingLeft);
    const width =
      r.width - parseFloat(cs.paddingLeft) - parseFloat(cs.paddingRight);
    const items = [...grid.children].filter(shown) as HTMLElement[];
    if (grid.dataset.grid === "even-3") {
      const ws = items.map((i) => i.getBoundingClientRect().width);
      counts.gridItems += items.length;
      if (Math.max(...ws) - Math.min(...ws) > 0.5)
        out.push(
          `${name(grid)}: thirds differ (${ws.map((v) => v.toFixed(1)).join(", ")})`,
        );
      continue;
    }
    const col = (width - (args.cols - 1) * args.gutter) / args.cols;
    const starts = Array.from(
      { length: args.cols },
      (_, k) => x0 + k * (col + args.gutter),
    );
    const ends = starts.map((s) => s + col);
    for (const item of items) {
      counts.gridItems += 1;
      const b = item.getBoundingClientRect();
      const onStart = starts.some((s) => Math.abs(s - b.left) <= 1);
      const onEnd = ends.some((e) => Math.abs(e - b.right) <= 1);
      if (!onStart || !onEnd)
        out.push(
          `${name(item)} runs ${b.left.toFixed(1)} to ${b.right.toFixed(1)}, off the column lines`,
        );
      if (item.hasAttribute("data-centred")) {
        counts.centred += 1;
        const first = item.firstElementChild?.getBoundingClientRect();
        if (!first) out.push(`${name(item)}: centred, but holds nothing`);
        else if (
          Math.abs((first.left + first.right) / 2 - (b.left + b.width / 2)) > 1
        )
          out.push(
            `${name(item)}: its media runs ${first.left.toFixed(1)} to ${first.right.toFixed(1)}, not centred in its span`,
          );
      }
    }
  }
  return { counts, out };
}

for (const width of WIDTHS)
  for (const theme of THEMES)
    test(`G3 ${EDITION} ${VIEWS[width].name} ${theme}: no text cut short, the open-source grids on their column lines`, async ({
      browser,
    }) => {
      const view = VIEWS[width];
      const { context, page } = await newView(browser, view, theme, {
        motionOff: true,
      });
      await noWebGL(page);
      await openLanding(page);
      const { cols, gutter } = band(width);
      const result = await page.evaluate(measure, { cols, gutter });
      console.info(
        `G3 ${EDITION} ${view.name} ${theme}: read ${JSON.stringify(result.counts)}; ${result.out.length} findings`,
      );
      // every rule reads items, and what it read is on the geometry
      expect(result.counts.textCuts, "ellipsis texts read").toBeGreaterThan(0);
      if (EDITION === "open-source")
        expect(result.counts.gridItems, "grid items read").toBeGreaterThan(0);
      expect(result.out).toEqual([]);
      await context.close();
    });

test(`G3 ${EDITION}: nothing overflows sideways from 320 to 1920`, async ({
  browser,
}) => {
  const { context, page } = await newView(browser, VIEWS[1440], "light", {
    motionOff: true,
  });
  await noWebGL(page);
  await openLanding(page);
  const out: string[] = [];
  for (const width of OVERFLOW_WIDTHS) {
    await page.setViewportSize({ width, height: 900 });
    await page.waitForTimeout(150);
    const over = await page.evaluate(
      () =>
        document.documentElement.scrollWidth -
        document.documentElement.clientWidth,
    );
    if (over > 0) out.push(`${width}: ${over} px overflow`);
  }
  console.info(
    `G3 ${EDITION}: read ${OVERFLOW_WIDTHS.length} widths for overflow`,
  );
  expect(out).toEqual([]);
  await context.close();
});
