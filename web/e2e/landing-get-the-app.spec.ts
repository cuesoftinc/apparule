// P9 Get the App (spec C85 §2 P9): at 1440, 1180, 834, 744 and 393, Light
// and Dark, in the edition the server was built for, the section is the
// tint band; it reads header, badges, devices from the top, the lead at most
// 640 wide, the badges centred one lead gap (32, 32, 24) under the lead and
// the devices one header gap (64, 48, 40) under the badges; the iPhone is
// first and the Android second, each at the pair size (300, 280, 260),
// equal and on one top (±0.5), the band's device gap apart, with no
// rotation, scale or skew up to the section; from 744 the pair is centred
// in the content, and under 744 it is a snap row whose first device rests on
// the margin, with Page Dots that follow the row (the arrow key moves to the
// Android and the second dot lights), hidden from 744. Each device shows its
// clip on its screen, and the lead's last line holds at least three words.
// Each rule counts what it read and fails at 0.
import { expect, test } from "@playwright/test";
import {
  EDITION,
  THEMES,
  VIEWS,
  newView,
  openLanding,
} from "./landing-guard-kit";
import { noWebGL } from "./slideshow-helpers";

const WIDTHS = [834, 744, 1440, 1180, 393] as const;

function bandValues(width: number) {
  if (width < 744) return { leadGap: 24, headerGap: 40, gap: 16, pair: 260 };
  if (width < 1180) return { leadGap: 32, headerGap: 48, gap: 40, pair: 280 };
  return { leadGap: 32, headerGap: 64, gap: 48, pair: 300 };
}

/** In the page: every P9 rule, with what each read. */
function measure(args: {
  leadGap: number;
  headerGap: number;
  gap: number;
  pair: number;
  phone: boolean;
}) {
  const counts: Record<string, number> = {
    band: 0,
    order: 0,
    lead: 0,
    badges: 0,
    devices: 0,
    gap: 0,
    calm: 0,
    centred: 0,
    snap: 0,
    dots: 0,
    screens: 0,
    lines: 0,
  };
  const out: string[] = [];
  const near = (a: number, b: number, tol: number) => Math.abs(a - b) <= tol;
  const f = (n: number) => n.toFixed(1);
  const section = document.querySelector<HTMLElement>("#get-the-app");
  if (!section) return { counts, out: ["#get-the-app is missing"] };

  if (section.dataset.band === "tint") counts.band += 1;
  else out.push("the section is not the tint band");

  const header = section.querySelector<HTMLElement>("header[data-header]");
  const lead = header?.querySelector<HTMLElement>("p:last-child");
  const badges = section.querySelector<HTMLElement>("[data-get-badges]");
  const devices = [...section.querySelectorAll<HTMLElement>("[data-device]")];
  if (!header || !lead || !badges || devices.length === 0)
    return { counts, out: [...out, "header, lead, badges or devices missing"] };

  // order: header, then badges, then devices, top to bottom and in the DOM
  const h = header.getBoundingClientRect();
  const l = lead.getBoundingClientRect();
  const b = badges.getBoundingClientRect();
  const d = devices[0].getBoundingClientRect();
  counts.order += 1;
  if (!(h.bottom <= b.top + 0.5 && b.bottom <= d.top + 0.5))
    out.push(
      `order is not header, badges, devices: header ${f(h.top)}-${f(h.bottom)}, badges ${f(b.top)}-${f(b.bottom)}, devices from ${f(d.top)}`,
    );
  if (!(
    header.compareDocumentPosition(badges) & Node.DOCUMENT_POSITION_FOLLOWING &&
    badges.compareDocumentPosition(devices[0]) &
      Node.DOCUMENT_POSITION_FOLLOWING
  ))
    out.push("the DOM order is not header, badges, devices");
  if (!near(b.top - l.bottom, args.leadGap, 1))
    out.push(
      `badges sit ${f(b.top - l.bottom)} under the lead, not ${args.leadGap}`,
    );
  if (!near(d.top - b.bottom, args.headerGap, 1))
    out.push(
      `devices sit ${f(d.top - b.bottom)} under the badges, not ${args.headerGap}`,
    );

  // the lead is at most 640 wide and centred on the section
  const centre = (r: DOMRect) => (r.left + r.right) / 2;
  const s = section.getBoundingClientRect();
  counts.lead += 1;
  if (l.width > 640.5) out.push(`the lead is ${f(l.width)} wide, over 640`);
  if (!near(centre(l), centre(s), 1))
    out.push(`the lead is off centre by ${f(centre(l) - centre(s))}`);

  // the badges are centred: the span of the badge pictures
  const art = [...badges.querySelectorAll<HTMLElement>("[role='img'], a")];
  if (art.length >= 2) {
    counts.badges += art.length;
    const left = Math.min(...art.map((a) => a.getBoundingClientRect().left));
    const right = Math.max(...art.map((a) => a.getBoundingClientRect().right));
    if (!near((left + right) / 2, centre(s), 1))
      out.push(
        `the badges are off centre by ${f((left + right) / 2 - centre(s))}`,
      );
  } else out.push(`${art.length} store badges, not 2`);

  // two devices: iPhone then Android, at the pair size, equal and level
  const kinds = devices.map((el) => el.dataset.deviceKind);
  if (kinds.join() !== "iphone,android")
    out.push(`devices are ${kinds.join(", ")}, not iphone, android`);
  const boxes = devices.map((el) => el.getBoundingClientRect());
  for (const [i, box] of boxes.entries()) {
    counts.devices += 1;
    if (!near(box.width, args.pair, 0.5))
      out.push(`device ${i + 1} is ${f(box.width)} wide, not ${args.pair}`);
    if (
      !near(box.width, boxes[0].width, 0.5) ||
      !near(box.top, boxes[0].top, 0.5)
    )
      out.push(
        `device ${i + 1} is ${f(box.width)} at ${f(box.top)}, the first ${f(boxes[0].width)} at ${f(boxes[0].top)}`,
      );
  }
  for (let i = 1; i < boxes.length; i += 1) {
    counts.gap += 1;
    const gap = boxes[i].left - boxes[i - 1].right;
    if (!near(gap, args.gap, 0.5))
      out.push(
        `devices ${i} and ${i + 1} are ${f(gap)} apart, not ${args.gap}`,
      );
  }

  // nothing from the device up to the section turns, scales or skews
  for (const device of devices)
    for (
      let el: HTMLElement | null = device;
      el && el !== section.parentElement;
      el = el.parentElement
    ) {
      counts.calm += 1;
      const t = getComputedStyle(el);
      const m = t.transform === "none" ? null : new DOMMatrix(t.transform);
      const still =
        (!m || (m.a === 1 && m.b === 0 && m.c === 0 && m.d === 1)) &&
        (t.rotate === "none" || t.rotate === "0deg") &&
        (t.scale === "none" || t.scale === "1");
      if (!still)
        out.push(
          `${el.tagName.toLowerCase()} above device turns or scales: ${t.transform} ${t.rotate} ${t.scale}`,
        );
    }

  const row = section.querySelector<HTMLElement>("[data-snap-row]");
  const container = section.querySelector<HTMLElement>("[data-container]");
  const dots = section.querySelector<HTMLElement>("[data-page-dots]");
  if (!row || !container) return { counts, out: [...out, "row missing"] };
  const pad = parseFloat(getComputedStyle(container).paddingLeft);
  const c = container.getBoundingClientRect();
  if (!args.phone) {
    // the pair fits and is centred on the content
    counts.centred += 1;
    if (row.dataset.snapRow !== "fits")
      out.push("the device row scrolls from 744");
    const mid = (boxes[0].left + boxes[boxes.length - 1].right) / 2;
    if (!near(mid, (c.left + pad + c.right - pad) / 2, 0.5))
      out.push(
        `the pair is off the content centre by ${f(mid - (c.left + c.right) / 2)}`,
      );
    counts.dots += 1;
    if (dots && dots.getClientRects().length > 0)
      out.push("Page Dots show from 744");
  } else {
    // a snap row: the first device on the margin, the second peeking
    counts.snap += 1;
    if (row.dataset.snapRow !== "scrolls")
      out.push("the device row does not scroll under 744");
    if (!near(boxes[0].left, c.left + pad, 0.5))
      out.push(
        `the first device starts at ${f(boxes[0].left)}, not the margin ${f(c.left + pad)}`,
      );
    if (!(boxes[1].left < window.innerWidth))
      out.push("the second device does not peek");
    counts.dots += 1;
    const lit = dots?.querySelectorAll('[data-page-dot="on"]').length ?? 0;
    const all = dots?.querySelectorAll("[data-page-dot]").length ?? 0;
    if (!dots || dots.getClientRects().length === 0)
      out.push("no Page Dots under the snap row");
    else if (all !== devices.length || lit !== 1)
      out.push(`${all} Page Dots with ${lit} lit, not ${devices.length} and 1`);
    else if (dots.dataset.pageDots !== "1")
      out.push(`Page Dots start on ${dots.dataset.pageDots}, not 1`);
    else if (dots.getBoundingClientRect().top < boxes[0].bottom)
      out.push("Page Dots overlap the devices");
  }

  // each device shows its clip on its screen: a picture, a still or a poster
  for (const [i, device] of devices.entries()) {
    counts.screens += 1;
    const screen = device.querySelector<HTMLElement>("[data-recording-screen]");
    const shown = [
      ...(screen?.querySelectorAll<HTMLElement>(
        "[data-still], [data-poster]",
      ) ?? []),
    ].filter((el) => el.getClientRects().length > 0);
    if (!screen || screen.dataset.recordingScreen === "pending")
      out.push(`device ${i + 1} has no clip on its screen`);
    else if (shown.length === 0)
      out.push(`device ${i + 1} shows nothing on its screen`);
  }

  // the lead's last line is no orphan: it holds at least three words
  const words: number[] = [];
  const walker = document.createTreeWalker(lead, NodeFilter.SHOW_TEXT);
  for (let node = walker.nextNode(); node; node = walker.nextNode())
    for (const match of (node.textContent ?? "").matchAll(/\S+/g)) {
      const range = document.createRange();
      range.setStart(node, match.index);
      range.setEnd(node, match.index + match[0].length);
      const rect = range.getClientRects()[0];
      if (rect) words.push(Math.round(rect.top));
    }
  counts.lines += words.length;
  const last = words.filter(
    (top) => Math.abs(top - words[words.length - 1]) <= 2,
  );
  if (words.length > 3 && last.length < 3)
    out.push(
      `the lead's last line holds ${last.length} word${last.length === 1 ? "" : "s"}: an orphan`,
    );
  return { counts, out };
}

for (const width of WIDTHS)
  for (const theme of THEMES)
    test(`P9 ${EDITION} ${VIEWS[width].name} ${theme}: Get the App reads header, badges, devices on the spec geometry`, async ({
      browser,
    }) => {
      const view = VIEWS[width];
      const { context, page } = await newView(browser, view, theme, {
        motionOff: true,
      });
      await noWebGL(page);
      await openLanding(page);
      await page.locator("#get-the-app").scrollIntoViewIfNeeded();
      const phone = width < 744;
      const result = await page.evaluate(measure, {
        ...bandValues(width),
        phone,
      });
      const empty = Object.entries(result.counts)
        .filter(
          ([rule, n]) =>
            n === 0 && !(phone ? ["centred"] : ["snap"]).includes(rule),
        )
        .map(([rule]) => `p9.${rule} read 0 items`);
      console.info(
        `P9 ${EDITION} ${view.name} ${theme}: read ${JSON.stringify(result.counts)}; ${result.out.length} findings`,
      );
      expect([...empty, ...result.out]).toEqual([]);

      if (phone) {
        // the arrow key moves the row one device and the second dot lights
        const row = page.locator("#get-the-app [data-snap-row]");
        await row.focus();
        await page.keyboard.press("ArrowRight");
        await expect(
          page.locator("#get-the-app [data-page-dots]"),
        ).toHaveAttribute("data-page-dots", "2");
        await page.keyboard.press("ArrowLeft");
        await expect(
          page.locator("#get-the-app [data-page-dots]"),
        ).toHaveAttribute("data-page-dots", "1");
      }
      await context.close();
    });
