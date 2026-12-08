// G3, geometry (spec C85 §1.9, extends landing-grid.spec.ts): at 1440, 1180,
// 834, 744 and 393, Light and Dark, in the edition the server was built for:
// every content column sits on its band's margins; the items of a
// `[data-row]` share one width, height and picture height, the items on
// one line share one top (±0.5), and their pictures keep a portrait slot
// (width to height 0.70 to 0.86, so none is squashed or stretched); the
// `[data-end]` parts of a `[data-ends="match"]` block that sit side by side
// start on one top and end on one bottom (±0.5); a `[data-fit]` frame holds
// no space below its own content (±1), so a block that ends with another
// ends because its parts fit it, never because one was stretched; no text
// is cut short (an ellipsis that shows); no section lead leaves one word
// alone on its last line; every `[data-device]` is at least its band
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
    endsMatched: 0,
    fits: 0,
    textCuts: 0,
    headerLines: 0,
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
        ratio: photo ? photo.width / photo.height : null,
      };
    });
    if (boxes.filter((b) => b.photo !== null).length > 1) {
      counts.photoRows += 1;
      for (const b of boxes)
        if (b.ratio !== null && (b.ratio < 0.7 || b.ratio > 0.86))
          out.push(
            `${name(row)}: a picture slot is ${b.ratio.toFixed(3)} wide to tall, outside 0.70 to 0.86`,
          );
    }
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

  // the parts of a block that end together: side by side, one top and one
  // bottom; stacked, nothing to compare
  for (const block of document.querySelectorAll<HTMLElement>(
    '.landing [data-ends="match"]',
  )) {
    if (!shown(block)) continue;
    counts.endsMatched += 1;
    const parts = (
      [...block.querySelectorAll("[data-end]")].filter(shown) as HTMLElement[]
    ).map((el) => el.getBoundingClientRect());
    if (parts.length < 2) {
      out.push(
        `${name(block)}: holds ${parts.length} [data-end] parts, not 2 or more`,
      );
      continue;
    }
    const sideBySide = parts.every(
      (h, i) => i === 0 || h.left >= parts[i - 1].right - 0.5,
    );
    if (!sideBySide) continue;
    for (const [edge, values] of [
      ["top", parts.map((h) => h.top)],
      ["bottom", parts.map((h) => h.bottom)],
    ] as const)
      if (Math.max(...values) - Math.min(...values) > 0.5)
        out.push(
          `${name(block)}: its parts differ in ${edge} (${values.map((v) => v.toFixed(1)).join(", ")})`,
        );
  }

  // a frame that fits its content: no space below the lowest thing it holds
  for (const el of document.querySelectorAll<HTMLElement>(
    ".landing [data-fit]",
  )) {
    if (!shown(el)) continue;
    counts.fits += 1;
    const cs = getComputedStyle(el);
    const inner =
      el.getBoundingClientRect().bottom -
      parseFloat(cs.borderBottomWidth) -
      parseFloat(cs.paddingBottom);
    let lowest = -Infinity;
    for (const kid of el.querySelectorAll("*"))
      if (shown(kid))
        lowest = Math.max(lowest, kid.getBoundingClientRect().bottom);
    if (lowest === -Infinity) continue;
    if (inner - lowest > 1)
      out.push(
        `${name(el)} "${(el.textContent ?? "").trim().slice(0, 24)}": ${(inner - lowest).toFixed(1)} px empty below its content`,
      );
  }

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

  // section leads: never one word alone on the last line (titles are
  // balanced by their role, and a short title in a narrow column may end on
  // one long word)
  for (const el of document.querySelectorAll<HTMLElement>(
    ".landing [data-header] p",
  )) {
    if (!shown(el)) continue;
    const words: DOMRect[] = [];
    const walker = document.createTreeWalker(el, NodeFilter.SHOW_TEXT);
    for (let node = walker.nextNode(); node; node = walker.nextNode()) {
      const text = node.textContent ?? "";
      for (const m of text.matchAll(/\S+/g)) {
        const range = document.createRange();
        const at = m.index ?? 0;
        range.setStart(node, at);
        range.setEnd(node, at + m[0].length);
        const r = range.getClientRects()[0];
        if (r) words.push(r);
      }
    }
    if (words.length < 2) continue;
    counts.headerLines += 1;
    const lastTop = words[words.length - 1].top;
    const onLast = words.filter((w) => Math.abs(w.top - lastTop) < 2).length;
    if (onLast === 1 && Math.abs(words[0].top - lastTop) >= 2)
      out.push(
        `${name(el)} "${(el.textContent ?? "").trim().slice(0, 40)}": its last line holds one word`,
      );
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
