// G3, geometry (spec C85 §1.9, extends landing-grid.spec.ts): at 1440, 1180,
// 834, 744 and 393, Light and Dark, in the edition the server was built for:
// every content column sits on its band's margins; the items of a
// `[data-row]` share one width, height and picture height, and the items on
// one line share one top (±0.5); every `[data-device]` is at least its band
// size (§1.7: single 340, 300, 260; pair 300, 280, 260, at desktop
// min(300, (span - gaps) / n) of its row; never under 260) and no row of
// devices scrolls at desktop; every child of a `.ln-grid[data-grid]` starts and ends on a column line (±1), centred in its
// span when `data-centred`, and an `even-3` row is three equal thirds; the
// text of every ghost button, footer link and `[data-text-edge]` that starts
// a line sits on its column edge (±1); and nothing overflows sideways from
// 320 to 1920. It prints what each rule read and fails when a rule reads
// nothing, unless the rule is PENDING on a later piece.
import { expect, test } from "@playwright/test";
import {
  EDITION,
  THEMES,
  VIEWS,
  band,
  deviceMin,
  floors,
  newView,
  openLanding,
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
}): Measures {
  const out: string[] = [];
  const counts: Record<string, number> = {
    containers: 0,
    rows: 0,
    photoRows: 0,
    devices: 0,
    gridItems: 0,
    centred: 0,
    textEdges: 0,
  };
  const vw = document.documentElement.clientWidth;
  const shown = (el: Element) => el.getClientRects().length > 0;
  const name = (el: Element) =>
    `${el.tagName.toLowerCase()}[${[...el.attributes]
      .filter((a) => a.name.startsWith("data-"))
      .map((a) => `${a.name}=${a.value}`)
      .join(" ")}]`.slice(0, 90);
  const contentLeft = (el: Element) => {
    const r = el.getBoundingClientRect();
    const cs = getComputedStyle(el);
    return r.left + parseFloat(cs.borderLeftWidth) + parseFloat(cs.paddingLeft);
  };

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

  // rows of like items: one width, height and picture height; one top per line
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
    if (boxes.filter((b) => b.photo !== null).length > 1) counts.photoRows += 1;
    for (const key of ["w", "h", "photo"] as const) {
      const values = boxes
        .map((b) => b[key])
        .filter((v) => v !== null) as number[];
      if (values.length > 1 && Math.max(...values) - Math.min(...values) > 0.5)
        out.push(
          `${name(row)}: items differ in ${key === "w" ? "width" : key === "h" ? "height" : "picture height"} (${values.map((v) => v.toFixed(1)).join(", ")})`,
        );
    }
    // items whose boxes share most of their height are on one line
    const lines: (typeof boxes)[] = [];
    for (const b of boxes) {
      const line = lines.find(
        (l) =>
          Math.min(l[0].top + l[0].h, b.top + b.h) - Math.max(l[0].top, b.top) >
          Math.min(l[0].h, b.h) / 2,
      );
      if (line) line.push(b);
      else lines.push([b]);
    }
    for (const line of lines) {
      const tops = line.map((b) => b.top);
      if (Math.max(...tops) - Math.min(...tops) > 0.5)
        out.push(
          `${name(row)}: items on one line differ in top (${tops.map((v) => v.toFixed(1)).join(", ")})`,
        );
    }
  }

  // every device at least its band size: at desktop a device in a row is
  // min(300, (span - gaps) / n) of its row, and no device is under 260
  for (const el of document.querySelectorAll<HTMLElement>(
    ".landing [data-device]",
  )) {
    if (!shown(el)) continue;
    counts.devices += 1;
    const size = el.dataset.deviceSize;
    if (size !== "single" && size !== "pair") {
      out.push(`${name(el)} has no band size (single or pair)`);
      continue;
    }
    let min = size === "pair" ? args.minPair : args.minSingle;
    const box = el.closest<HTMLElement>("[data-device-row]");
    if (size === "pair" && vw >= 1180 && box) {
      const n = box.querySelectorAll("[data-device]").length;
      const gap =
        parseFloat(
          getComputedStyle(box.querySelector("[data-row]") ?? box).columnGap,
        ) || 0;
      min = Math.min(300, (box.clientWidth - (n - 1) * gap) / n);
    }
    min = Math.max(260, min);
    const w = el.getBoundingClientRect().width;
    if (w < min - 0.5)
      out.push(`${name(el)} is ${w.toFixed(1)} wide, under ${min.toFixed(1)}`);
  }
  // a row of devices scrolls only below 1180 (the snap rows of §1.6)
  if (vw >= 1180)
    for (const el of document.querySelectorAll<HTMLElement>(
      '.landing [data-row="devices"]',
    ))
      if (shown(el) && el.scrollWidth > el.clientWidth + 1)
        out.push(
          `${name(el)}: its devices are ${el.scrollWidth} wide in a ${el.clientWidth} row, so it scrolls at desktop`,
        );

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
        // the media: its devices where it holds a row of them, else its first child
        const devices = [
          ...item.querySelectorAll<HTMLElement>("[data-device]"),
        ].map((d) => d.getBoundingClientRect());
        const first = item.firstElementChild?.getBoundingClientRect();
        const media = devices.length
          ? {
              left: Math.min(...devices.map((d) => d.left)),
              right: Math.max(...devices.map((d) => d.right)),
            }
          : first
            ? { left: first.left, right: first.right }
            : null;
        const scrolling = item.querySelector('[data-snap-row="scrolls"]');
        if (!media) out.push(`${name(item)}: centred, but holds nothing`);
        // a snap row that scrolls rests its first device on the margin instead
        else if (scrolling) {
          if (Math.abs(media.left - b.left) > 1)
            out.push(
              `${name(item)}: its snap row starts at ${media.left.toFixed(1)}, not on the margin ${b.left.toFixed(1)}`,
            );
        } else if (
          Math.abs((media.left + media.right) / 2 - (b.left + b.width / 2)) > 1
        )
          out.push(
            `${name(item)}: its media runs ${media.left.toFixed(1)} to ${media.right.toFixed(1)}, not centred in its span`,
          );
      }
    }
  }

  // the text of a ghost button, a footer link or a [data-text-edge] that
  // starts a line sits on its column edge: the content edge of its parent
  for (const el of document.querySelectorAll<HTMLElement>(
    '.landing [data-variant="ghost"], .landing footer nav a, .landing [data-text-edge]',
  )) {
    if (!shown(el) || !el.parentElement) continue;
    const edge = contentLeft(el.parentElement);
    const box = el.getBoundingClientRect();
    // a link placed after another item on its line keeps its padding
    if (box.left > edge + 1) continue;
    counts.textEdges += 1;
    const range = document.createRange();
    range.selectNodeContents(el);
    const text = range.getBoundingClientRect();
    if (Math.abs(text.left - edge) > 1)
      out.push(
        `${name(el)} "${(el.textContent ?? "").trim().slice(0, 30)}": text starts at ${text.left.toFixed(1)}, not on its column edge ${edge.toFixed(1)}`,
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
      });
      const { empty, stale } = floors("g3", result.counts);
      console.info(
        `G3 ${EDITION} ${view.name} ${theme}: read ${JSON.stringify(result.counts)}; ${result.out.length} findings; ${pendingLine("g3")}`,
      );
      expect(result.counts.containers, "containers read").toBeGreaterThan(5);
      // every rule reads items, and what it read is on the spec geometry
      expect([...empty, ...stale, ...result.out]).toEqual([]);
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

// P10, the footer (spec C85 P10): on the landing grid, the brand block and
// every link column start and end on the columns the spec names for the band
// and edition; link rows are 44 tall with their text (and each heading's) on
// the column edge; the rhythm is 64 on top, 48 below, 32 from the brand to
// the stacked columns, 40 to the hairline and 24 to the legal line; the legal
// line is ruling C39 word for word with both Cuesoft Inc. links; and nothing
// in the footer animates, moves or transitions anything but colour.
const C39 =
  "© Cuesoft Inc. 2026. Apparule™ is a Product of Cuesoft Inc. All Rights Reserved.";

/** The first column (1-based) and the span of each footer block, per band. */
function footerSpans(width: number) {
  const os = EDITION === "open-source";
  if (width >= 1180)
    return {
      brand: [1, 4],
      columns: (os ? [5, 7, 9, 11] : [7, 9, 11]).map((s) => [s, 2]),
      stacked: false,
    };
  if (width >= 834)
    return {
      brand: [1, 8],
      columns: (os ? [1, 3, 5, 7] : [1, 3, 5]).map((s) => [s, 2]),
      stacked: true,
    };
  // from 744 to 833 a quarter is narrower than the longest link: halves
  if (width >= 744)
    return {
      brand: [1, 8],
      columns: (os ? [1, 5, 1, 5] : [1, 5, 1]).map((s) => [s, 4]),
      stacked: true,
    };
  return {
    brand: [1, 4],
    columns: (os ? [1, 3, 1, 3] : [1, 3, 1]).map((s) => [s, 2]),
    stacked: true,
  };
}

function measureFooter(args: {
  cols: number;
  gutter: number;
  spans: ReturnType<typeof footerSpans>;
  c39: string;
}) {
  const out: string[] = [];
  const counts = { blocks: 0, links: 0, headings: 0, elements: 0, legal: 0 };
  const footer = document.querySelector<HTMLElement>(".landing footer");
  const grid = footer?.querySelector<HTMLElement>(
    '.ln-grid[data-grid="footer"]',
  );
  if (!footer || !grid)
    return { counts, out: ["no footer on the landing grid"] };
  const g = grid.getBoundingClientRect();
  const col = (g.width - (args.cols - 1) * args.gutter) / args.cols;
  const x = (n: number) => g.left + (n - 1) * (col + args.gutter);
  const span = (el: Element, what: string, [start, n]: number[]) => {
    counts.blocks += 1;
    const b = el.getBoundingClientRect();
    const right = x(start + n - 1) + col;
    if (Math.abs(b.left - x(start)) > 1 || Math.abs(b.right - right) > 1)
      out.push(
        `${what} runs ${b.left.toFixed(1)} to ${b.right.toFixed(1)}, not cols ${start} to ${start + n - 1} (${x(start).toFixed(1)} to ${right.toFixed(1)})`,
      );
    return b;
  };

  // the blocks on their columns
  const brand = grid.querySelector("[data-footer-brand]");
  const columns = [...grid.querySelectorAll("[data-footer-column]")];
  if (!brand) out.push("no brand block");
  if (columns.length !== args.spans.columns.length)
    out.push(
      `${columns.length} link columns, not ${args.spans.columns.length}`,
    );
  const b = brand ? span(brand, "brand block", args.spans.brand) : null;
  const tops = columns.map((c, i) => {
    const r = span(
      c,
      `column ${c.getAttribute("data-footer-column")}`,
      args.spans.columns[i] ?? [0, 0],
    );
    return r.top;
  });
  // the brand beside the columns at desktop, 32 above them where they stack
  if (b && tops.length) {
    const first = Math.min(...tops);
    if (!args.spans.stacked && Math.abs(first - b.top) > 1)
      out.push(
        `columns start at ${first.toFixed(1)}, not on the brand's top ${b.top.toFixed(1)}`,
      );
    if (args.spans.stacked && Math.abs(first - b.bottom - 32) > 1)
      out.push(
        `columns start ${(first - b.bottom).toFixed(1)} below the brand, not 32`,
      );
  }

  // link rows 44 tall; link and heading text on the column edge
  for (const c of columns) {
    const edge = c.getBoundingClientRect().left;
    const heading = c.firstElementChild;
    if (heading) {
      counts.headings += 1;
      const range = document.createRange();
      range.selectNodeContents(heading);
      const left = range.getBoundingClientRect().left;
      if (Math.abs(left - edge) > 1)
        out.push(
          `heading "${heading.textContent}" starts at ${left.toFixed(1)}, not ${edge.toFixed(1)}`,
        );
    }
    for (const a of c.querySelectorAll("a")) {
      counts.links += 1;
      const r = a.getBoundingClientRect();
      const range = document.createRange();
      range.selectNodeContents(a);
      const text = range.getBoundingClientRect();
      if (Math.abs(r.height - 44) > 0.5)
        out.push(
          `"${a.textContent}" row is ${r.height.toFixed(1)} tall, not 44`,
        );
      if (Math.abs(text.left - edge) > 1)
        out.push(
          `"${a.textContent}" text starts at ${text.left.toFixed(1)}, not ${edge.toFixed(1)}`,
        );
      if (Math.abs(edge - r.left - 8) > 1)
        out.push(
          `"${a.textContent}" fill starts ${(edge - r.left).toFixed(1)} before the edge, not 8`,
        );
    }
  }

  // the rhythm
  const fs = getComputedStyle(footer);
  if (parseFloat(fs.paddingTop) !== 64 || parseFloat(fs.paddingBottom) !== 48)
    out.push(
      `footer padding is ${fs.paddingTop} / ${fs.paddingBottom}, not 64px / 48px`,
    );
  const hr = footer.querySelector("hr");
  const legal = footer.querySelector<HTMLElement>("[data-footer-legal]");
  if (!hr || !legal) out.push("no hairline or legal line");
  else {
    const h = hr.getBoundingClientRect();
    const l = legal.getBoundingClientRect();
    if (Math.abs(h.top - g.bottom - 40) > 1)
      out.push(
        `hairline is ${(h.top - g.bottom).toFixed(1)} below the columns, not 40`,
      );
    if (Math.abs(l.top - h.bottom - 24) > 1)
      out.push(
        `legal line is ${(l.top - h.bottom).toFixed(1)} below the hairline, not 24`,
      );
    // C39, word for word, with both Cuesoft Inc. links to cuesoft.io
    counts.legal += 1;
    const text = (legal.textContent ?? "").replace(/\s+/g, " ").trim();
    if (text !== args.c39) out.push(`legal line reads "${text}"`);
    const links = [...legal.querySelectorAll("a")].filter(
      (a) =>
        a.textContent === "Cuesoft Inc." &&
        a.getAttribute("href") === "https://cuesoft.io",
    );
    if (links.length !== 2)
      out.push(`legal line has ${links.length} Cuesoft Inc. links, not 2`);
  }

  // nothing moves: no animation, no transform, colour-only transitions
  const colour = new Set(["color", "background-color", "border-color"]);
  for (const el of [footer, ...footer.querySelectorAll("*")]) {
    counts.elements += 1;
    const cs = getComputedStyle(el);
    const label = `${el.tagName.toLowerCase()} "${(el.textContent ?? "").trim().slice(0, 24)}"`;
    if (el.getAnimations().length) out.push(`${label} animates`);
    if (cs.transform !== "none")
      out.push(`${label} has transform ${cs.transform}`);
    if (cs.opacity !== "1") out.push(`${label} has opacity ${cs.opacity}`);
    const props = cs.transitionProperty.split(",").map((p) => p.trim());
    const durations = cs.transitionDuration
      .split(",")
      .map((d) => parseFloat(d));
    props.forEach((p, i) => {
      const d = durations[i % durations.length] ?? 0;
      if (d > 0 && !colour.has(p)) out.push(`${label} transitions ${p}`);
    });
  }
  return { counts, out };
}

for (const width of [834, 744, 1440, 1180, 393] as const)
  test(`P10 ${EDITION} ${VIEWS[width].name}: the footer on its columns, rows and rhythm, the C39 line, colour-only`, async ({
    browser,
  }) => {
    const view = VIEWS[width];
    const { context, page } = await newView(browser, view, "light");
    await noWebGL(page);
    await openLanding(page);
    await page.locator("footer").scrollIntoViewIfNeeded();
    await page.waitForTimeout(800);
    const result = await page.evaluate(measureFooter, {
      ...band(width),
      spans: footerSpans(width),
      c39: C39,
    });
    console.info(
      `P10 ${EDITION} ${view.name}: read ${JSON.stringify(result.counts)}; ${result.out.length} findings`,
    );
    const empty = Object.entries(result.counts)
      .filter(([, n]) => n === 0)
      .map(([rule]) => `footer.${rule} read 0 items`);
    expect([...empty, ...result.out]).toEqual([]);
    await context.close();
  });
