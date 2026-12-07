// G3, geometry (spec C85 §1.9, extends landing-grid.spec.ts): at 1440, 1180,
// 834, 744 and 393, Light and Dark, in the edition the server was built for:
// every content column sits on its band's margins; the items of a
// `[data-row]` share one width, height, picture height and top (±0.5); a
// fixed-size `[data-device]` is at least its band size and devices in a row
// match; every child of a `.ln-grid[data-grid]` starts and ends on a column
// line (±1), centred in its span when `data-centred`, and an `even-3` row is
// three equal thirds; `[data-text-edge]` link text sits on its column edge
// (±1); and nothing overflows sideways from 320 to 1920. It prints what it
// read per rule and fails if it read nothing.
import { expect, test } from "@playwright/test";
import {
  EDITION,
  THEMES,
  VIEWS,
  band,
  deviceMin,
  newView,
  openLanding,
  pending,
  pendingLine,
} from "./landing-guard-kit";
import { noWebGL } from "./slideshow-helpers";

const WIDTHS = [1440, 1180, 834, 744, 393] as const;
const OVERFLOW_WIDTHS = [
  320, 360, 393, 414, 600, 744, 834, 1024, 1180, 1280, 1440, 1920,
];

interface Measures {
  counts: Record<string, number>;
  out: string[];
}

/** In the page: every geometry rule, with what each read. */
function measure(args: {
  cols: number;
  gutter: number;
  margin: number;
  minSingle: number;
  minPair: number;
  textEdge: boolean;
}): Measures {
  const out: string[] = [];
  const counts: Record<string, number> = {
    containers: 0,
    rows: 0,
    devices: 0,
    interimDevices: 0,
    gridItems: 0,
    textEdges: 0,
  };
  const vw = document.documentElement.clientWidth;
  const shown = (el: Element) => el.getClientRects().length > 0;
  const name = (el: Element) =>
    `${el.tagName.toLowerCase()}[${[...el.attributes]
      .filter((a) => a.name.startsWith("data-"))
      .map((a) => `${a.name}=${a.value}`)
      .join(" ")}]`.slice(0, 90);

  // containers on the band margins: at most 1200 wide, centred
  const content = Math.min(1200, vw - 2 * args.margin);
  const left = (vw - content) / 2;
  for (const el of document.querySelectorAll<HTMLElement>(
    ".landing [data-container]",
  )) {
    if (!shown(el)) continue;
    counts.containers += 1;
    const r = el.getBoundingClientRect();
    const cs = getComputedStyle(el);
    const l = r.left + parseFloat(cs.paddingLeft);
    const w =
      r.width - parseFloat(cs.paddingLeft) - parseFloat(cs.paddingRight);
    if (Math.abs(l - left) > 1 || Math.abs(w - content) > 1)
      out.push(
        `${name(el)} content runs ${l.toFixed(1)} to ${(l + w).toFixed(1)}, not ${left} to ${left + content}`,
      );
  }

  // rows of like items
  for (const row of document.querySelectorAll<HTMLElement>(
    ".landing [data-row]",
  )) {
    const items = [...row.children].filter(shown) as HTMLElement[];
    if (items.length < 2) continue;
    counts.rows += 1;
    const boxes = items.map((el) => {
      const r = el.getBoundingClientRect();
      const photo = el.querySelector("[data-photo]")?.getBoundingClientRect();
      return {
        w: r.width,
        h: r.height,
        top: r.top,
        photo: photo?.height ?? null,
      };
    });
    for (const key of ["w", "h", "top", "photo"] as const) {
      const values = boxes
        .map((b) => b[key])
        .filter((v) => v !== null) as number[];
      if (values.length > 1 && Math.max(...values) - Math.min(...values) > 0.5)
        out.push(
          `${name(row)}: items differ in ${key} (${values.map((v) => v.toFixed(1)).join(", ")})`,
        );
    }
  }

  // devices
  for (const el of document.querySelectorAll<HTMLElement>(
    ".landing [data-device]",
  )) {
    if (!shown(el)) continue;
    const size = el.dataset.deviceSize;
    if (size === "interim") {
      counts.interimDevices += 1;
      continue;
    }
    counts.devices += 1;
    const min = size === "pair" ? args.minPair : args.minSingle;
    const w = el.getBoundingClientRect().width;
    if (w < min - 0.5)
      out.push(`${name(el)} is ${w.toFixed(1)} wide, under ${min.toFixed(1)}`);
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
        const media = item.firstElementChild?.getBoundingClientRect();
        if (
          media &&
          Math.abs(media.left + media.width / 2 - (b.left + b.width / 2)) > 1
        )
          out.push(`${name(item)}: its media is not centred in its span`);
      }
    }
  }

  // link text on its column edge
  if (args.textEdge)
    for (const el of document.querySelectorAll<HTMLElement>(
      ".landing [data-text-edge]",
    )) {
      if (!shown(el)) continue;
      counts.textEdges += 1;
      const range = document.createRange();
      range.selectNodeContents(el);
      const text = range.getBoundingClientRect();
      const edge =
        el.closest("[data-column]") ?? el.closest("[data-container]");
      if (!edge) continue;
      const er = edge.getBoundingClientRect();
      const ecs = getComputedStyle(edge);
      const target =
        er.left +
        (edge.hasAttribute("data-container") ? parseFloat(ecs.paddingLeft) : 0);
      if (Math.abs(text.left - target) > 1)
        out.push(
          `${name(el)}: text starts at ${text.left.toFixed(1)}, not on its column edge ${target.toFixed(1)}`,
        );
    }
  return { counts, out };
}

for (const width of WIDTHS)
  for (const theme of THEMES)
    test(`G3 ${EDITION} ${VIEWS[width].name} ${theme}: columns, rows, devices and grids on the spec geometry`, async ({
      browser,
    }) => {
      const view = VIEWS[width];
      const { context, page } = await newView(browser, view, theme, {
        motionOff: true,
      });
      await noWebGL(page);
      await openLanding(page);
      const b = band(width);
      const result = await page.evaluate(measure, {
        ...b,
        minSingle: deviceMin("single", width, view.height),
        minPair: deviceMin("pair", width, view.height),
        textEdge: !pending("g3.text-edge"),
      });
      console.info(
        `G3 ${EDITION} ${view.name} ${theme}: read ${JSON.stringify(result.counts)}; ${pendingLine("g3")}`,
      );
      const read = Object.values(result.counts).reduce((s, n) => s + n, 0);
      expect(read, "items read").toBeGreaterThan(0);
      expect(result.counts.containers, "containers read").toBeGreaterThan(5);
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
