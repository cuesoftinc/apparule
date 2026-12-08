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
// is cut short (an ellipsis that shows); no section lead or card caption
// leaves one word alone on its last line, and no title a short one; every
// snap row that scrolls has Page Dots under it; every `[data-device]` is at least its band
// size (§1.7: single 340, 300, 260; pair 300, 280, 260, at desktop
// min(300, (span - gaps) / n) of its row; never under 260) and no row of
// devices scrolls at desktop; every child of a `.ln-grid[data-grid]` starts and ends on a column line (±1), centred in its
// span when `data-centred`, and an `even-3` row is three equal thirds; the
// text of every ghost button, footer link and `[data-text-edge]` that starts
// a line sits on its column edge (±1), and a centring one across its whole
// line has its label centred; and nothing overflows sideways from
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
    titleLines: 0,
    snapRows: 0,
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

  // titles and card captions: never a short word alone on the last line. A
  // title is balanced by its role; where its column cannot hold it on one
  // line and its last word is long ("Get Your / Measurements"), that word
  // may close it, but never one under half the widest line ("Sponsored").
  // A title of three words or fewer has no other balanced split than two
  // and one ("A Runway / Walk"), so only longer titles are held to it. Card
  // captions are prose: never one word alone at all.
  const titleSel = [
    ".landing h2",
    ".landing h3",
    ".landing [data-trust-title]",
    ".landing [data-faq-question]",
  ].join(", ");
  const captionSel = ".landing article > p";
  for (const el of document.querySelectorAll<HTMLElement>(
    `${titleSel}, ${captionSel}`,
  )) {
    if (!shown(el) || el.closest("[data-menu]")) continue;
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
    counts.titleLines += 1;
    const lines = new Map<number, { left: number; right: number; n: number }>();
    for (const w of words) {
      const key =
        [...lines.keys()].find((t) => Math.abs(t - w.top) < 2) ?? w.top;
      const line = lines.get(key) ?? { left: w.left, right: w.right, n: 0 };
      line.left = Math.min(line.left, w.left);
      line.right = Math.max(line.right, w.right);
      line.n += 1;
      lines.set(key, line);
    }
    if (lines.size < 2) continue;
    const ordered = [...lines.entries()].sort((a, b) => a[0] - b[0]);
    const last = ordered[ordered.length - 1][1];
    if (last.n !== 1) continue;
    const widest = Math.max(...ordered.map(([, l]) => l.right - l.left));
    const caption = el.matches(captionSel);
    if (caption || (words.length > 3 && last.right - last.left < widest / 2))
      out.push(
        `${name(el)} "${(el.textContent ?? "").trim().slice(0, 40)}": its last line holds one ${caption ? "" : "short "}word`,
      );
  }

  // every snap row that scrolls has its Page Dots under it (§1.6)
  for (const row of document.querySelectorAll<HTMLElement>(
    ".landing [data-snap-row]",
  )) {
    if (!shown(row)) continue;
    counts.snapRows += 1;
    if (row.dataset.snapRow !== "scrolls") continue;
    const dots = row.parentElement?.querySelector<HTMLElement>(
      ":scope > [data-page-dots]",
    );
    if (!dots || getComputedStyle(dots).visibility === "hidden")
      out.push(`${name(row)}: a snap row that scrolls has no Page Dots`);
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
    const pcs = getComputedStyle(el.parentElement);
    const edgeRight =
      el.parentElement.getBoundingClientRect().right -
      parseFloat(pcs.borderRightWidth) -
      parseFloat(pcs.paddingRight);
    // a button across its whole line that centres its label (a stacked
    // action) is read by its centre
    if (
      box.right >= edgeRight - 1 &&
      getComputedStyle(el).justifyContent === "center"
    ) {
      const off = (text.left + text.right) / 2 - (box.left + box.right) / 2;
      if (Math.abs(off) > 1)
        out.push(
          `${name(el)} "${(el.textContent ?? "").trim().slice(0, 30)}": spans its line with its label ${off.toFixed(1)} off centre`,
        );
      continue;
    }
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

// P10, the footer (spec C85 P10), Light and Dark: the brand block and every
// link column start and end where the spec places them for the band and
// edition (from 744 to 833, one row across the content: three equal thirds,
// or in open source four columns that each hold their longest link); link
// rows are 44 tall, their text (and each heading's) on the column edge, the
// hover fill 8 px past both column edges; every link and heading is one line,
// the two Cuesoft Inc. links of the legal line included; the type roles
// (label headings, 14/20 links, body tagline at most 320 wide, caption legal
// line); the rhythm (64 on top, 48 below, 32 from the brand to stacked
// columns, 40 to the hairline, 24 to the legal line); the legal line is
// ruling C39 word for word; and nothing in the footer animates, moves or
// transitions anything but colour.
const C39 =
  "© Cuesoft Inc. 2026. Apparule™ is a Product of Cuesoft Inc. All Rights Reserved.";

type FooterLayout =
  | { kind: "lines"; brand: number[]; columns: number[][]; stacked: boolean }
  | { kind: "even"; brand: number[]; count: number; stacked: true };

/**
 * Where each footer block sits, per band and edition, so every link takes one
 * line ("Age and parent consent" is about 158 px): commercial is three equal
 * thirds across the whole tablet band; open source is two columns of four
 * (cols 1 to 4 and 5 to 8) until 834, where a two-column span holds it, then
 * cols 1 to 2, 3 to 4, 5 to 6 and 7 to 8; phones take two columns from 375
 * and one under it.
 */
function footerLayout(width: number): FooterLayout {
  const os = EDITION === "open-source";
  if (width >= 1180)
    return {
      kind: "lines",
      brand: [1, 4],
      columns: (os ? [5, 7, 9, 11] : [7, 9, 11]).map((s) => [s, 2]),
      stacked: false,
    };
  if (width >= 744 && !os)
    return { kind: "even", brand: [1, 8], count: 3, stacked: true };
  if (width >= 834)
    return {
      kind: "lines",
      brand: [1, 8],
      columns: [1, 3, 5, 7].map((s) => [s, 2]),
      stacked: true,
    };
  if (width >= 744)
    return {
      kind: "lines",
      brand: [1, 8],
      columns: [1, 5, 1, 5].map((s) => [s, 4]),
      stacked: true,
    };
  if (width >= 375)
    return {
      kind: "lines",
      brand: [1, 4],
      columns: (os ? [1, 3, 1, 3] : [1, 3, 1]).map((s) => [s, 2]),
      stacked: true,
    };
  return {
    kind: "lines",
    brand: [1, 4],
    columns: (os ? [1, 1, 1, 1] : [1, 1, 1]).map((s) => [s, 4]),
    stacked: true,
  };
}

/** The type roles of §1.3 the footer uses, [size, line height, weight], per band. */
function footerType(width: number) {
  const phone = width < 744;
  return {
    heading: [12, 16, 600], // label
    link: [14, 20, 400], // footer link
    tagline: phone ? [16, 24, 400] : [17, 26, 400], // body
    legal: phone ? [13, 18, 400] : [14, 20, 400], // caption
  };
}

function measureFooter(args: {
  cols: number;
  gutter: number;
  layout: FooterLayout;
  type: ReturnType<typeof footerType>;
  c39: string;
}) {
  const out: string[] = [];
  const counts = {
    blocks: 0,
    links: 0,
    headings: 0,
    fills: 0,
    lines: 0,
    type: 0,
    elements: 0,
    legal: 0,
  };
  const footer = document.querySelector<HTMLElement>(".landing footer");
  const grid = footer?.querySelector<HTMLElement>(
    '.ln-grid[data-grid="footer"]',
  );
  if (!footer || !grid)
    return { counts, out: ["no footer on the landing grid"], height: 0 };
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
  const textBox = (el: Element) => {
    const range = document.createRange();
    range.selectNodeContents(el);
    return range;
  };
  // the lines a piece of text takes: its line boxes, by their top
  const lineCount = (el: Element) =>
    new Set(
      [...textBox(el).getClientRects()]
        .filter((r) => r.width > 0)
        .map((r) => Math.round(r.top)),
    ).size;
  const oneLine = (el: Element, what: string) => {
    counts.lines += 1;
    const n = lineCount(el);
    if (n !== 1) out.push(`${what} takes ${n} lines, not 1`);
  };
  const role = (el: Element, what: string, [size, lh, weight]: number[]) => {
    counts.type += 1;
    const cs = getComputedStyle(el);
    if (
      parseFloat(cs.fontSize) !== size ||
      parseFloat(cs.lineHeight) !== lh ||
      Number(cs.fontWeight) !== weight ||
      !/jakarta/i.test(cs.fontFamily)
    )
      out.push(
        `${what} is ${cs.fontSize}/${cs.lineHeight} ${cs.fontWeight} ${cs.fontFamily.split(",")[0]}, not Plus Jakarta Sans ${size}/${lh} ${weight}`,
      );
  };

  // the blocks where the spec places them
  const brand = grid.querySelector("[data-footer-brand]");
  const columns = [...footer.querySelectorAll("[data-footer-column]")];
  const want =
    args.layout.kind === "lines"
      ? args.layout.columns.length
      : args.layout.count;
  if (!brand) out.push("no brand block");
  if (columns.length !== want)
    out.push(`${columns.length} link columns, not ${want}`);
  const b = brand ? span(brand, "brand block", args.layout.brand) : null;
  const boxes = columns.map((c) => c.getBoundingClientRect());
  if (args.layout.kind === "lines") {
    const spans = args.layout.columns;
    columns.forEach((c, i) =>
      span(
        c,
        `column ${c.getAttribute("data-footer-column")}`,
        spans[i] ?? [0, 0],
      ),
    );
  } else if (boxes.length) {
    // one row across the content, the gutter between the columns
    counts.blocks += boxes.length;
    const tops = boxes.map((r) => r.top);
    if (Math.max(...tops) - Math.min(...tops) > 0.5)
      out.push(
        `columns are not on one row (tops ${tops.map((t) => t.toFixed(1)).join(", ")})`,
      );
    if (Math.abs(boxes[0].left - g.left) > 1)
      out.push(
        `first column starts at ${boxes[0].left.toFixed(1)}, not on the content edge ${g.left.toFixed(1)}`,
      );
    const last = boxes[boxes.length - 1];
    if (Math.abs(last.right - g.right) > 1)
      out.push(
        `last column ends at ${last.right.toFixed(1)}, not on the content edge ${g.right.toFixed(1)}`,
      );
    boxes.slice(1).forEach((r, i) => {
      const gap = r.left - boxes[i].right;
      if (Math.abs(gap - args.gutter) > 1)
        out.push(
          `gap before column ${i + 2} is ${gap.toFixed(1)}, not the ${args.gutter} gutter`,
        );
    });
    if (args.layout.kind === "even") {
      const ws = boxes.map((r) => r.width);
      if (Math.max(...ws) - Math.min(...ws) > 0.5)
        out.push(
          `the three columns are not equal thirds (${ws.map((w) => w.toFixed(1)).join(", ")})`,
        );
    }
  }
  // the brand beside the columns at desktop, 32 above them where they stack
  if (b && boxes.length) {
    const first = Math.min(...boxes.map((r) => r.top));
    if (!args.layout.stacked && Math.abs(first - b.top) > 1)
      out.push(
        `columns start at ${first.toFixed(1)}, not on the brand's top ${b.top.toFixed(1)}`,
      );
    if (args.layout.stacked && Math.abs(first - b.bottom - 32) > 1)
      out.push(
        `columns start ${(first - b.bottom).toFixed(1)} below the brand, not 32`,
      );
  }

  // the tagline: body, at most 320 wide
  const tagline = brand?.querySelector("p");
  if (!tagline) out.push("no tagline");
  else {
    role(tagline, "tagline", args.type.tagline);
    const w = tagline.getBoundingClientRect().width;
    if (getComputedStyle(tagline).maxWidth !== "320px" || w > 320.5)
      out.push(
        `tagline is ${w.toFixed(1)} wide with max ${getComputedStyle(tagline).maxWidth}, not at most 320`,
      );
  }

  // link rows 44 tall on one line; text on the column edge; fill 8 px past both edges
  for (const c of columns) {
    const box = c.getBoundingClientRect();
    const heading = c.firstElementChild;
    if (heading) {
      counts.headings += 1;
      role(heading, `heading "${heading.textContent}"`, args.type.heading);
      oneLine(heading, `heading "${heading.textContent}"`);
      const left = textBox(heading).getBoundingClientRect().left;
      if (Math.abs(left - box.left) > 1)
        out.push(
          `heading "${heading.textContent}" starts at ${left.toFixed(1)}, not ${box.left.toFixed(1)}`,
        );
    }
    for (const a of c.querySelectorAll("a")) {
      counts.links += 1;
      const what = `"${a.textContent}"`;
      const r = a.getBoundingClientRect();
      const text = textBox(a).getBoundingClientRect();
      role(a, what, args.type.link);
      oneLine(a, what);
      if (Math.abs(r.height - 44) > 0.5)
        out.push(`${what} row is ${r.height.toFixed(1)} tall, not 44`);
      if (Math.abs(text.left - box.left) > 1)
        out.push(
          `${what} text starts at ${text.left.toFixed(1)}, not ${box.left.toFixed(1)}`,
        );
      counts.fills += 1;
      if (Math.abs(box.left - r.left - 8) > 1)
        out.push(
          `${what} fill starts ${(box.left - r.left).toFixed(1)} before the column edge, not 8`,
        );
      if (Math.abs(r.right - box.right - 8) > 1)
        out.push(
          `${what} fill ends ${(r.right - box.right).toFixed(1)} past the column edge, not 8`,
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
    // C39, word for word, in the caption role, with both Cuesoft Inc. links
    // to cuesoft.io, each on one line
    counts.legal += 1;
    role(legal, "legal line", args.type.legal);
    const text = (legal.textContent ?? "").replace(/\s+/g, " ").trim();
    if (text !== args.c39) out.push(`legal line reads "${text}"`);
    const links = [...legal.querySelectorAll("a")].filter(
      (a) =>
        a.textContent === "Cuesoft Inc." &&
        a.getAttribute("href") === "https://cuesoft.io",
    );
    if (links.length !== 2)
      out.push(`legal line has ${links.length} Cuesoft Inc. links, not 2`);
    links.forEach((a, i) => {
      oneLine(a, `Cuesoft Inc. link ${i + 1}`);
      if (a.getClientRects().length !== 1)
        out.push(
          `Cuesoft Inc. link ${i + 1} draws in ${a.getClientRects().length} pieces`,
        );
    });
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
  return { counts, out, height: footer.getBoundingClientRect().height };
}

/** The design views, then the band edges and small phones where the columns change (a band rule a pixel short once collapsed them at 833). */
const FOOTER_VIEWS = [
  ...([834, 744, 1440, 1180, 393] as const).map((w) => VIEWS[w]),
  ...[320, 360, 374, 375, 743, 833, 1179].map((width) => ({
    ...(width < 744 ? VIEWS[393] : width < 1180 ? VIEWS[834] : VIEWS[1180]),
    name: `${width} edge`,
    width,
  })),
];

for (const view of FOOTER_VIEWS)
  for (const theme of THEMES)
    test(`P10 ${EDITION} ${view.name} ${theme}: the footer on its columns, rows, lines, type and rhythm, the C39 line, colour-only`, async ({
      browser,
    }) => {
      const width = view.width;
      const { context, page } = await newView(browser, view, theme);
      await noWebGL(page);
      await openLanding(page);
      await page.locator("footer").scrollIntoViewIfNeeded();
      await page.waitForTimeout(800);
      const result = await page.evaluate(measureFooter, {
        ...band(width),
        layout: footerLayout(width),
        type: footerType(width),
        c39: C39,
      });
      console.info(
        `P10 ${EDITION} ${view.name} ${theme}: read ${JSON.stringify(result.counts)}; footer ${result.height.toFixed(0)} tall; ${result.out.length} findings`,
      );
      const empty = Object.entries(result.counts)
        .filter(([, n]) => n === 0)
        .map(([rule]) => `footer.${rule} read 0 items`);
      expect([...empty, ...result.out]).toEqual([]);
      await context.close();
    });
