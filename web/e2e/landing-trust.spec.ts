// Trust (spec C85 P8): at 1440, 1180, 834, 744 and 393, Light and Dark, in
// the edition the server was built for. The checks list has no border, fill
// or radius; its rows are equal in height (±0.5), at least 72 tall at
// desktop and 64 below, with a hairline between rows and none above the
// first or below the last; each title is in the item role (22, 20 or 18),
// keeps one line wherever it fits its span (always at 1440, 1180, 834 and
// 393), and where it wraps it is set balanced, its last line holds two
// words or more, its shortest line is at least two thirds of its widest, and
// every row has the same number of lines; the section title and lead never
// end on one stray word; from 1180 every tag's text ends on the copy
// column's right edge (±1), and below 1180 it sits under its title on the
// title's text edge; the copy runs on cols 1 to 6 (desktop) or 1 to 4; there
// is exactly one device, at least its single band size, and it is the vault
// (clip 8): its screen is the vault's own picture, still or recording, and
// its accessible name is the vault's alt text, which names the screen its
// picture shows; the device, with the control row it always holds, fits the
// viewport under the nav; it is centred in cols 8 to 11 (desktop), 5 to
// 8 (tablet) or the content (phone); from 744 up the copy's centre is within
// 8 px of the device's centre; on phones the list is 32 below the header and
// the device 40 below the list; and the section's text and check icons meet
// 4.5 to 1 (3 to 1 for the icons) on the ground. It prints what each rule
// read and fails when a rule reads nothing.
import { expect, test } from "@playwright/test";
import {
  EDITION,
  THEMES,
  VIEWS,
  band,
  deviceMin,
  newView,
  openLanding,
} from "./landing-guard-kit";
import { noWebGL } from "./slideshow-helpers";
import { CLIPS } from "../src/components/landing/landing-clips";

const WIDTHS = [834, 744, 1440, 1180, 393] as const;

interface Args {
  width: number;
  cols: number;
  gutter: number;
  minSingle: number;
  vault: {
    stage: string;
    picture: string | null;
    alt: string;
  };
}

function measure(args: Args) {
  const out: string[] = [];
  const counts = {
    lists: 0,
    rows: 0,
    tags: 0,
    titles: 0,
    titleLines: 0,
    headerLines: 0,
    devices: 0,
    vault: 0,
    fit: 0,
    centres: 0,
    columns: 0,
    stack: 0,
    contrast: 0,
  };
  const section = document.querySelector<HTMLElement>(".landing #trust");
  if (!section) return { counts, out: ["no #trust section"] };
  const grid = section.querySelector<HTMLElement>('[data-grid="trust"]');
  const copy = section.querySelector<HTMLElement>("[data-trust-copy]");
  const header = section.querySelector<HTMLElement>("header[data-header]");
  const list = section.querySelector<HTMLElement>("[data-trust-checks]");
  if (!grid || !copy || !header || !list)
    return { counts, out: ["the trust grid, copy, header or list is missing"] };
  const desktop = args.width >= 1180;
  const phone = args.width < 744;

  // the band's column lines on the trust grid
  const g = grid.getBoundingClientRect();
  const col = (g.width - (args.cols - 1) * args.gutter) / args.cols;
  const start = (n: number) => g.left + (n - 1) * (col + args.gutter);
  const end = (n: number) => start(n) + col;

  // the copy column: cols 1 to 6 at desktop, 1 to 4 below
  const copyEnd = desktop ? 6 : 4;
  const c = copy.getBoundingClientRect();
  counts.columns += 1;
  if (Math.abs(c.left - start(1)) > 1 || Math.abs(c.right - end(copyEnd)) > 1)
    out.push(
      `copy runs ${c.left.toFixed(1)} to ${c.right.toFixed(1)}, not cols 1 to ${copyEnd} (${start(1).toFixed(1)} to ${end(copyEnd).toFixed(1)})`,
    );

  // the list: no border, fill, radius or shadow
  counts.lists += 1;
  const ls = getComputedStyle(list);
  const clear = (v: string) => v === "rgba(0, 0, 0, 0)" || v === "transparent";
  for (const side of ["Top", "Right", "Bottom", "Left"] as const)
    if (parseFloat(ls.getPropertyValue(`border-${side.toLowerCase()}-width`)))
      out.push(`the list has a ${side.toLowerCase()} border`);
  if (!clear(ls.backgroundColor) || ls.backgroundImage !== "none")
    out.push(`the list has a fill (${ls.backgroundColor})`);
  if (parseFloat(ls.borderTopLeftRadius)) out.push("the list has a radius");
  if (ls.boxShadow !== "none") out.push("the list has a shadow");

  // rows: one height, at least 72 or 64, hairlines only between rows
  const rows = [
    ...list.querySelectorAll<HTMLElement>(":scope > [data-trust-check]"),
  ];
  const heights = rows.map((r) => r.getBoundingClientRect().height);
  const minRow = desktop ? 72 : 64;
  rows.forEach((row, i) => {
    counts.rows += 1;
    const rs = getComputedStyle(row);
    if (!clear(rs.backgroundColor)) out.push(`row ${i + 1} has a fill`);
    if (heights[i] < minRow - 0.5)
      out.push(
        `row ${i + 1} is ${heights[i].toFixed(1)} tall, under ${minRow}`,
      );
    const top = parseFloat(rs.borderTopWidth);
    const bottom = parseFloat(rs.borderBottomWidth);
    if (i === 0 && top) out.push("a hairline sits above the first row");
    if (i > 0 && top !== 1)
      out.push(`row ${i + 1} has no 1 px hairline above it`);
    if (i === rows.length - 1 && bottom)
      out.push("a hairline sits below the last row");
    if (parseFloat(rs.borderLeftWidth) || parseFloat(rs.borderRightWidth))
      out.push(`row ${i + 1} has a side border`);

    // the icon: 24 across on its tint circle
    const icon = row.firstElementChild as HTMLElement | null;
    const ib = icon?.getBoundingClientRect();
    if (!ib || Math.abs(ib.width - 24) > 0.5 || Math.abs(ib.height - 24) > 0.5)
      out.push(`row ${i + 1}: the check icon is not 24 across`);

    // the title in the item role, 16 past the icon
    const title = row.querySelector<HTMLElement>("[data-trust-title]");
    if (title) {
      counts.titles += 1;
      const size = parseFloat(getComputedStyle(title).fontSize);
      const want = desktop ? 22 : phone ? 18 : 20;
      if (Math.abs(size - want) > 0.1)
        out.push(`row ${i + 1}: the title is ${size} px, not ${want}`);
      if (
        ib &&
        Math.abs(title.getBoundingClientRect().left - ib.right - 16) > 1
      )
        out.push(`row ${i + 1}: the title is not 16 past the icon`);
    } else out.push(`row ${i + 1} has no title`);
    // the tag: from 1180 its text ends on the copy column's right edge, on
    // the title's line; below 1180 it sits under the title on its text edge
    const tag = row.querySelector<HTMLElement>("[data-trust-tag]");
    if (tag && title) {
      counts.tags += 1;
      const range = document.createRange();
      range.selectNodeContents(tag);
      const t = range.getBoundingClientRect();
      const tr = document.createRange();
      tr.selectNodeContents(title);
      const ti = tr.getBoundingClientRect();
      if (desktop) {
        if (Math.abs(t.right - end(copyEnd)) > 1)
          out.push(
            `row ${i + 1}: the tag ends at ${t.right.toFixed(1)}, not on the column edge ${end(copyEnd).toFixed(1)}`,
          );
        if (Math.abs(t.top + t.height / 2 - (ti.top + ti.height / 2)) > 2)
          out.push(`row ${i + 1}: the tag is off the title's line`);
      } else {
        if (Math.abs(t.left - ti.left) > 1)
          out.push(
            `row ${i + 1}: the tag starts at ${t.left.toFixed(1)}, not on the title's edge ${ti.left.toFixed(1)}`,
          );
        if (t.top < ti.bottom - 0.5)
          out.push(`row ${i + 1}: the tag is not under its title`);
      }
    } else out.push(`row ${i + 1} has no tag`);
  });
  if (heights.length && Math.max(...heights) - Math.min(...heights) > 0.5)
    out.push(
      `rows differ in height (${heights.map((h) => h.toFixed(1)).join(", ")})`,
    );

  // the words of a text block, grouped into lines by their tops
  const linesOf = (el: HTMLElement) => {
    const node = el.firstChild;
    const text = el.textContent ?? "";
    const lines: { words: number; left: number; right: number }[] = [];
    let top = Number.NaN;
    const re = /\S+/g;
    for (let m = re.exec(text); m; m = re.exec(text)) {
      const r = document.createRange();
      r.setStart(node!, m.index);
      r.setEnd(node!, m.index + m[0].length);
      const b = r.getBoundingClientRect();
      if (Number.isNaN(top) || b.top > top + b.height / 2) {
        lines.push({ words: 0, left: b.left, right: b.right });
        top = b.top;
      }
      const line = lines[lines.length - 1];
      line.words += 1;
      line.right = Math.max(line.right, b.right);
      line.left = Math.min(line.left, b.left);
    }
    return { text, lines };
  };

  // the section title and lead never end on one stray word
  for (const el of header.querySelectorAll<HTMLElement>("h2, p")) {
    const { text, lines } = linesOf(el);
    if (text.split(/\s+/).length < 3) continue;
    counts.headerLines += 1;
    if (lines.length > 1 && lines[lines.length - 1].words < 2)
      out.push(`"${text.slice(0, 40)}" ends on one stray word`);
  }

  // check titles: one line wherever the title fits its span (always at the
  // design widths but 744); where it wraps, balanced with no stray word, and
  // every row on the same number of lines
  const lineCounts: number[] = [];
  for (const [i, title] of [
    ...list.querySelectorAll<HTMLElement>("[data-trust-title]"),
  ].entries()) {
    counts.titleLines += 1;
    const { text, lines } = linesOf(title);
    lineCounts.push(lines.length);
    const probe = title.cloneNode(true) as HTMLElement;
    probe.removeAttribute("data-trust-title");
    probe.style.cssText =
      "position:absolute;visibility:hidden;white-space:nowrap;width:auto;flex:none";
    title.parentElement!.appendChild(probe);
    const natural = probe.getBoundingClientRect().width;
    probe.remove();
    const span = title.getBoundingClientRect().width;
    const mustFit = args.width !== 744;
    if (lines.length > 1 && (mustFit || natural <= span + 0.5))
      out.push(
        `row ${i + 1}: "${text}" wraps to ${lines.length} lines (${natural.toFixed(1)} wide in ${span.toFixed(1)})`,
      );
    if (lines.length > 1) {
      const wrap = getComputedStyle(title);
      const style = wrap.textWrapStyle || wrap.textWrap;
      if (!/balance|pretty/.test(style))
        out.push(`row ${i + 1}: "${text}" wraps with text-wrap "${style}"`);
      const widths = lines.map((l) => l.right - l.left);
      const widest = Math.max(...widths);
      if (lines[lines.length - 1].words < 2)
        out.push(`row ${i + 1}: "${text}" ends on one stray word`);
      if (Math.min(...widths) < (2 / 3) * widest)
        out.push(
          `row ${i + 1}: the lines of "${text}" are unbalanced (${widths.map((w) => w.toFixed(1)).join(", ")})`,
        );
    }
  }
  if (new Set(lineCounts).size > 1)
    out.push(
      `the titles run on different line counts (${lineCounts.join(", ")})`,
    );

  // exactly one device, at its band size, playing the vault, centred
  const devices = [...section.querySelectorAll<HTMLElement>("[data-device]")];
  counts.devices = devices.length;
  if (devices.length !== 1)
    out.push(`${devices.length} devices, not exactly one`);
  const device = devices[0];
  if (device) {
    const d = device.getBoundingClientRect();
    if (device.dataset.deviceSize !== "single")
      out.push(`the device is "${device.dataset.deviceSize}", not single`);
    if (d.width < args.minSingle - 0.5)
      out.push(
        `the device is ${d.width.toFixed(1)} wide, under ${args.minSingle.toFixed(1)}`,
      );
    // the vault (clip 8): its own screen, named by its own alt text, which
    // names the screen its picture shows
    const screen = device.querySelector<HTMLElement>("[data-recording-screen]");
    const stage = screen?.dataset.recordingScreen;
    const shownMedia = [
      ...device.querySelectorAll<HTMLImageElement | HTMLVideoElement>(
        "img[data-still], video[data-clip-video]",
      ),
    ].filter((m) => m.getClientRects().length > 0);
    const control = device.querySelector<HTMLElement>(
      "button[data-device-control]",
    );
    const want = args.vault;
    const src = (m: Element) =>
      m.getAttribute("src") ?? m.getAttribute("poster") ?? "";
    const named = (m: Element) =>
      m.getAttribute("alt") ?? m.getAttribute("aria-label") ?? "";
    if (stage !== want.stage)
      out.push(
        `the device's screen is a ${stage}, not the vault's ${want.stage}`,
      );
    else if (shownMedia.length !== 1)
      out.push(`${shownMedia.length} screens show, not one`);
    else {
      const m = shownMedia[0];
      const own =
        want.stage === "picture"
          ? src(m).startsWith(`/landing/phone-${want.picture}-`)
          : m.tagName === "VIDEO" || src(m).includes("/clips/vault-");
      if (!own)
        out.push(`the device shows ${src(m) || m.tagName}, not the vault`);
      if (named(m) !== want.alt)
        out.push(`the device is named "${named(m)}", not the vault's alt text`);
      if (
        want.stage === "picture" &&
        want.picture &&
        !want.alt
          .toLowerCase()
          .includes(want.picture.replace(/-/g, " ").toLowerCase())
      )
        out.push(`the vault's alt text does not name its picture's screen`);
      if (want.stage === "recording" && !control)
        out.push("the vault recording has no control");
      if (want.stage !== "recording" && control)
        out.push("a still has a control");
      if (own && named(m) === want.alt) counts.vault += 1;
    }

    // the device with the control row it always holds fits under the nav
    counts.fit += 1;
    const landing = document.querySelector<HTMLElement>(".landing")!;
    const nav = parseFloat(
      getComputedStyle(landing).getPropertyValue("--landing-nav-h"),
    );
    const room = window.innerHeight - nav;
    if (d.height > room + 0.5)
      out.push(
        `the device and its control row are ${d.height.toFixed(1)} tall; ${room.toFixed(1)} fits under the ${nav} px nav`,
      );
    const [a, b] = desktop ? [8, 11] : phone ? [1, 4] : [5, 8];
    const mid = (start(a) + end(b)) / 2;
    if (Math.abs(d.left + d.width / 2 - mid) > 1)
      out.push(
        `the device's centre is at ${(d.left + d.width / 2).toFixed(1)}, not cols ${a} to ${b} (${mid.toFixed(1)})`,
      );
    if (!phone) {
      // the visible frame, not its control row, sits centred on the copy
      counts.centres += 1;
      const f = device
        .querySelector<HTMLElement>("[data-device-frame]")!
        .getBoundingClientRect();
      const dc = f.top + f.height / 2;
      const cc = c.top + c.height / 2;
      if (Math.abs(dc - cc) > 8)
        out.push(
          `the copy's centre is ${Math.abs(dc - cc).toFixed(1)} px from the device frame's centre`,
        );
    } else {
      counts.stack += 1;
      const h = header.getBoundingClientRect();
      const l = list.getBoundingClientRect();
      if (Math.abs(l.top - h.bottom - 32) > 1)
        out.push(
          `the list is ${(l.top - h.bottom).toFixed(1)} below the header, not 32`,
        );
      if (Math.abs(d.top - l.bottom - 40) > 1)
        out.push(
          `the device is ${(d.top - l.bottom).toFixed(1)} below the list, not 40`,
        );
    }
  }
  if (!phone) {
    const h = header.getBoundingClientRect();
    const l = list.getBoundingClientRect();
    counts.stack += 1;
    if (Math.abs(l.top - h.bottom - 40) > 1)
      out.push(
        `the list is ${(l.top - h.bottom).toFixed(1)} below the header, not 40`,
      );
  }

  // contrast of the section's text and check icons on the ground
  const rgb = (v: string) => {
    const m = v.match(/[\d.]+/g)?.map(Number) ?? [0, 0, 0, 1];
    return { r: m[0], g: m[1], b: m[2], a: m[3] ?? 1 };
  };
  const lum = ({ r, g, b }: { r: number; g: number; b: number }) => {
    const ch = (x: number) => {
      const s = x / 255;
      return s <= 0.03928 ? s / 12.92 : ((s + 0.055) / 1.055) ** 2.4;
    };
    return 0.2126 * ch(r) + 0.7152 * ch(g) + 0.0722 * ch(b);
  };
  const ground = (el: Element) => {
    for (let n: Element | null = el; n; n = n.parentElement) {
      const bg = rgb(getComputedStyle(n).backgroundColor);
      if (bg.a > 0.99) return bg;
    }
    return { r: 255, g: 255, b: 255, a: 1 };
  };
  const ratio = (el: Element, ink: string) => {
    const [l1, l2] = [lum(rgb(ink)), lum(ground(el))].sort((x, y) => y - x);
    return (l1 + 0.05) / (l2 + 0.05);
  };
  const texts = [
    ...section.querySelectorAll<HTMLElement>(
      "header p, header h2, [data-trust-title], [data-trust-tag]",
    ),
  ];
  for (const el of texts) {
    counts.contrast += 1;
    const r = ratio(el, getComputedStyle(el).color);
    if (r < 4.5)
      out.push(
        `"${el.textContent?.trim().slice(0, 30)}" is ${r.toFixed(2)} to 1, under 4.5`,
      );
  }
  for (const svg of section.querySelectorAll<SVGElement>(
    "[data-trust-check] > span:first-child svg",
  )) {
    counts.contrast += 1;
    const r = ratio(svg.parentElement!, getComputedStyle(svg).color);
    if (r < 3) out.push(`a check icon is ${r.toFixed(2)} to 1, under 3`);
  }
  return { counts, out };
}

for (const width of WIDTHS)
  for (const theme of THEMES)
    test(`P8 ${EDITION} ${VIEWS[width].name} ${theme}: Trust copy, checks and the vault on the spec geometry`, async ({
      browser,
    }) => {
      const view = VIEWS[width];
      const { context, page } = await newView(browser, view, theme, {
        motionOff: true,
      });
      await noWebGL(page);
      await openLanding(page);
      await page.locator("#trust").scrollIntoViewIfNeeded();
      await page.waitForTimeout(300);
      const b = band(width);
      const result = await page.evaluate(measure, {
        width,
        cols: b.cols,
        gutter: b.gutter,
        minSingle: deviceMin("single", width, view.height),
        vault: {
          stage: CLIPS.vault.stage,
          picture: CLIPS.vault.picture,
          alt: CLIPS.vault.alt,
        },
      });
      const empty = Object.entries(result.counts)
        // the centring rule is from 744 up; phones stack instead
        .filter(([rule, n]) => n === 0 && !(rule === "centres" && width < 744))
        .map(([rule]) => `p8.${rule} read 0 items`);
      console.info(
        `P8 ${EDITION} ${view.name} ${theme}: read ${JSON.stringify(result.counts)}; ${result.out.length} findings`,
      );
      expect(result.counts.rows, "check rows read").toBe(3);
      expect([...empty, ...result.out]).toEqual([]);
      await context.close();
    });
