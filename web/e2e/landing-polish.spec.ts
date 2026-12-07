// "Make it all better": the page-wide quality rules of the apparule.com landing, measured in a real browser at every width in both themes (744 and 834 with touch and an iPad user agent first, 393 and 360 on an iPhone one). Each rule reads the live page and lists every offender: card text blocks have no slack, no line runs past 110 characters (the master's longest), no paragraph ends on one short word or leaves a short line between two long ones, post headers and card badges never truncate or wrap, no words are joined by a no-break space, a text-style button's text lines up with the text it sits with, section leads run no wider than the master's 900 px header, every phone is one width and at least 150 px, a phone pair sits on an edge of its column, the Save hanger keeps 12 px clear of the counts, every row of the step, feature and footer grids starts and ends on the grid's edges, the trust card hugs its checks, no look card picture is cropped wider than the master's 220:120, every paragraph of two lines fills at least 65% of its box, and every control shows a pointer, a hover change and a focus ring. The scroll scenes and the fashion weeks section are other lanes' and are left out.
import { expect, test, type Page } from "@playwright/test";
import { motionOff } from "./slideshow-helpers";

const WIDTHS = [744, 834, 1440, 1280, 1024, 393, 360] as const;
const THEMES = ["light", "dark"] as const;
const IPAD =
  "Mozilla/5.0 (iPad; CPU OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1";
const IPHONE =
  "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1";
// The master's longest drawn line (the open FAQ answer on Desktop) is 106 characters.
const MAX_LINE = 110;
const TOL = 1.5;

async function open(page: Page, theme: string) {
  await page.addInitScript(
    (t) => localStorage.setItem("apparule.theme", t),
    theme,
  );
  await motionOff(page);
  await page.goto("/");
  await page.evaluate(() => document.fonts.ready);
}

// Every rule returns its offenders; the page's scroll scenes and fashion weeks are skipped.
function measure({ maxLine, tol }: { maxLine: number; tol: number }) {
  const out: string[] = [];
  const skip = (el: Element) =>
    !!el.closest(
      '#scenes, #fashion-weeks, [data-testid^="fashion"], code, pre, [aria-hidden="true"], nav[aria-label="Home"]',
    );
  const landing = document.querySelector(".landing") as HTMLElement;
  const width = document.documentElement.clientWidth;

  // 1. a card's text block holds exactly its text: no slack above the bottom row
  const bodies = [...landing.querySelectorAll("article")]
    .map((a) => {
      const photo = a.querySelector("[data-photo]");
      return photo ? (photo.nextElementSibling as HTMLElement | null) : null;
    })
    .filter(
      (b): b is HTMLElement => !!b && b.getBoundingClientRect().height > 0,
    );
  if (bodies.length < 8)
    out.push(`only ${bodies.length} card text blocks read`);
  for (const body of bodies) {
    const cs = getComputedStyle(body);
    const kids = [...body.children].filter(
      (k) => k.getBoundingClientRect().height > 0,
    );
    const used =
      kids.reduce((s, k) => s + k.getBoundingClientRect().height, 0) +
      (parseFloat(cs.rowGap) || 0) * (kids.length - 1) +
      parseFloat(cs.paddingTop) +
      parseFloat(cs.paddingBottom);
    const slack = body.getBoundingClientRect().height - used;
    if (slack > 3)
      out.push(
        `card text block "${(kids[0]?.textContent ?? "").slice(0, 20)}" has ${slack.toFixed(0)}px of slack`,
      );
  }

  // 2 and 3. line length and last-line orphans, read word by word
  const text = [...landing.querySelectorAll<HTMLElement>("p, h1, h2, h3")]
    .filter((el) => !skip(el) && el.getBoundingClientRect().height > 0)
    .filter((el) => el.children.length === 0 || el.hasAttribute("data-words"));
  let readLines = 0;
  for (const el of text) {
    const rects: {
      top: number;
      chars: number;
      left: number;
      right: number;
    }[] = [];
    const walker = document.createTreeWalker(el, NodeFilter.SHOW_TEXT);
    let node: Node | null;
    while ((node = walker.nextNode())) {
      const t = node.textContent ?? "";
      const re = /\S+/g;
      let m: RegExpExecArray | null;
      while ((m = re.exec(t))) {
        const r = document.createRange();
        r.setStart(node, m.index);
        r.setEnd(node, m.index + m[0].length);
        // a hyphenated word broken across two lines ("function-named") counts on each line it touches
        const parts = [...r.getClientRects()].filter((box) => box.width > 0);
        for (const box of parts)
          rects.push({
            top: Math.round(box.top / 6),
            chars: Math.round(m[0].length / parts.length),
            left: box.left,
            right: box.right,
          });
      }
    }
    if (rects.length === 0) continue;
    const lines = new Map<
      number,
      { words: number; chars: number; left: number; right: number }
    >();
    for (const w of rects) {
      const l = lines.get(w.top) ?? {
        words: 0,
        chars: -1,
        left: w.left,
        right: w.right,
      };
      l.words += 1;
      l.chars += w.chars + 1;
      l.left = Math.min(l.left, w.left);
      l.right = Math.max(l.right, w.right);
      lines.set(w.top, l);
    }
    const list = [...lines.entries()]
      .sort((a, b) => a[0] - b[0])
      .map((e) => e[1]);
    readLines += list.length;
    const label = (el.textContent ?? "").trim().slice(0, 28);
    for (const l of list)
      if (l.chars > maxLine)
        out.push(`"${label}" has a line of ${l.chars} characters`);
    // a last line of one word is a real word's width, a quarter of the widest line at least (the master itself ends the For Designers lead on "measurements."); and no ragged middle in running text (headings balance): every line of a paragraph but the last runs at least half the widest, so a forced break (a joined pair of words) never leaves a short line between two long ones
    const widths = list.map((l) => l.right - l.left);
    const widest = Math.max(...widths);
    if (
      list.length > 1 &&
      rects.length >= 4 &&
      list[list.length - 1].words === 1 &&
      widths[widths.length - 1] < widest * 0.25
    )
      out.push(`"${label}" ends on a single short word`);
    widths.slice(0, -1).forEach((w, i) => {
      if (el.tagName === "P" && list.length > 2 && w < widest * 0.5)
        out.push(
          `"${label}" line ${i + 1} runs ${w.toFixed(0)} of the widest ${widest.toFixed(0)}px`,
        );
    });
  }
  if (readLines < 40) out.push(`only ${readLines} text lines read`);
  // 3b. no words are joined to force a break (a no-break space between words makes the browser rag the lines before it)
  for (const el of text)
    if (/[A-Za-z]\u00a0[A-Za-z]/.test(el.textContent ?? ""))
      out.push(
        `"${(el.textContent ?? "").trim().slice(0, 28)}" joins words with a no-break space`,
      );
  // 3c. a text-style (ghost) button that starts its row puts its text on the edge of the text it sits with: its text lines up with a heading or paragraph of its section
  for (const btn of landing.querySelectorAll<HTMLElement>(
    "a[data-variant='ghost']",
  )) {
    if (skip(btn) || btn.getBoundingClientRect().height === 0) continue;
    const b = btn.getBoundingClientRect();
    const firstInRow = ![...(btn.parentElement?.children ?? [])].some((o) => {
      const r = o.getBoundingClientRect();
      return (
        o !== btn &&
        r.right <= b.left + 1 &&
        r.bottom > b.top &&
        r.top < b.bottom
      );
    });
    if (!firstInRow) continue;
    const textLeft = b.left + parseFloat(getComputedStyle(btn).paddingLeft);
    const section = btn.closest("[data-section]");
    const lefts = [
      ...(section?.querySelectorAll<HTMLElement>("h2, h3, p") ?? []),
    ]
      .filter((t) => !btn.contains(t) && t.getBoundingClientRect().height > 0)
      .map((t) => t.getBoundingClientRect().left);
    if (!lefts.some((l) => Math.abs(l - textLeft) <= tol))
      out.push(
        `text button "${(btn.textContent ?? "").trim().slice(0, 24)}" starts its text at ${textLeft.toFixed(0)}, in line with no text`,
      );
  }

  // 4. post headers and the Fits You badge never truncate or wrap
  const heads = [
    ...landing.querySelectorAll(
      "article[aria-label^='Sample post'] header .truncate",
    ),
  ];
  if (heads.length < 4) out.push("post headers not read");
  for (const el of heads)
    if (el.scrollWidth > el.clientWidth + 1)
      out.push(`post header "${el.textContent}" is cut short`);
  const pills = [...landing.querySelectorAll<HTMLElement>("[data-pop]")].filter(
    (p) =>
      !skip(p) &&
      p.getBoundingClientRect().height > 0 &&
      (p.textContent ?? "").trim() !== "",
  );
  for (const p of pills)
    if (p.getBoundingClientRect().height > 28)
      out.push(`badge "${p.textContent}" wraps onto two lines`);
  // from tablet width, card names and captions are whole too
  if (width >= 744)
    for (const el of landing.querySelectorAll<HTMLElement>(
      "[data-grid] article .truncate",
    ))
      if (
        el.getBoundingClientRect().height > 0 &&
        el.scrollWidth > el.clientWidth
      )
        out.push(`card line "${el.textContent}" is cut short at ${width}px`);

  // 5. like phones are one size: every phone of the page has the same width, never under 150 px (a smaller screen cannot be read), and a pair of phones sits on an edge of its column, never floating in its middle
  const phones = [...landing.querySelectorAll<HTMLElement>(".ln-live")]
    .filter((p) => !skip(p))
    .map((p) => p.getBoundingClientRect())
    .filter((r) => r.width > 0);
  if (phones.length !== 10) out.push(`${phones.length} phones read, not 10`);
  const phoneWidths = phones.map((r) => Math.round(r.width));
  if (Math.max(...phoneWidths) - Math.min(...phoneWidths) > 1)
    out.push(`phones are drawn at ${[...new Set(phoneWidths)].join(", ")}px`);
  if (Math.min(...phoneWidths) < 150)
    out.push(`a phone is ${Math.min(...phoneWidths)}px wide, under 150`);
  for (const sel of [
    "[data-strip='designers']",
    "[data-grid='trust-screens']",
  ]) {
    const pair = landing.querySelector<HTMLElement>(sel);
    if (!pair) {
      out.push(`${sel} not found`);
      continue;
    }
    const box = pair.getBoundingClientRect();
    const items = [...pair.children].map((c) => c.getBoundingClientRect());
    const left = items[0].left - box.left;
    const right = box.right - items[items.length - 1].right;
    if (left > tol && right > tol)
      out.push(
        `${sel} phones float in their column (${left.toFixed(0)} px left, ${right.toFixed(0)} px right)`,
      );
  }

  // 5b. the Save hanger of a feed post keeps clear of the counts: at least 12 px after the last count
  for (const post of landing.querySelectorAll<HTMLElement>(
    "article[aria-label^='Sample post']",
  )) {
    // measured between the share count and the hanger (the spacer itself is empty, so it has no height)
    const spacer = post.querySelector<HTMLElement>("[data-spacer]");
    const share = spacer?.previousElementSibling;
    const hanger = spacer?.nextElementSibling;
    if (!spacer || !share || !hanger) continue;
    const gap =
      hanger.getBoundingClientRect().left - share.getBoundingClientRect().right;
    if (gap < 12)
      out.push(
        `the Save hanger of a feed post sits ${gap.toFixed(0)} px from its share count`,
      );
  }

  // 5c. every row of a card grid starts and ends on the grid's edges, so no row is centred under a fuller one
  for (const grid of landing.querySelectorAll<HTMLElement>(
    "[data-grid='steps'], [data-grid='features'], [data-links='footer']",
  )) {
    const box = grid.getBoundingClientRect();
    const rows = new Map<number, { left: number; right: number }>();
    for (const c of grid.children) {
      const r = c.getBoundingClientRect();
      if (r.height === 0) continue;
      const row = rows.get(Math.round(r.top)) ?? {
        left: r.left,
        right: r.right,
      };
      row.left = Math.min(row.left, r.left);
      row.right = Math.max(row.right, r.right);
      rows.set(Math.round(r.top), row);
    }
    const name = grid.dataset.grid ?? "footer-links";
    const list = [...rows.values()];
    if (name === "footer-links") {
      // the link columns sit on one row, or rows of equal count
      const counts = [...rows.keys()].map(
        (top) =>
          [...grid.children].filter(
            (c) => Math.round(c.getBoundingClientRect().top) === top,
          ).length,
      );
      if (width >= 744 && rows.size > 1)
        out.push(`footer link columns wrap onto ${rows.size} rows`);
      if (
        width < 744 &&
        counts.length > 1 &&
        Math.max(...counts) - Math.min(...counts) > 1
      )
        out.push(`footer link rows hold ${counts.join(" and ")} columns`);
      continue;
    }
    for (const row of list)
      if (row.left - box.left > tol || box.right - row.right > tol)
        out.push(
          `a row of ${name} runs ${(row.left - box.left).toFixed(0)} to ${(row.right - box.left).toFixed(0)} in a ${box.width.toFixed(0)} px grid`,
        );
  }

  // 6. the trust card hugs its checks: nothing empty below the last one, no row stretched past its content
  const rows = [...landing.querySelectorAll<HTMLElement>("[data-checks] > li")];
  if (rows.length !== 3) out.push(`${rows.length} trust checks read`);
  else {
    const card = rows[0].parentElement!.getBoundingClientRect();
    const pad = parseFloat(
      getComputedStyle(rows[0].parentElement!).paddingBottom,
    );
    const last = rows[2].getBoundingClientRect();
    if (card.bottom - pad - last.bottom > tol)
      out.push(
        `trust checks leave ${(card.bottom - pad - last.bottom).toFixed(0)}px empty below them`,
      );
    // and no row is taller than its own content: the card's height is its checks, never spread rows
    for (const row of rows) {
      const rs = getComputedStyle(row);
      const content = Math.max(
        ...[...row.children].map((c) => c.getBoundingClientRect().height),
      );
      const spare =
        row.getBoundingClientRect().height -
        content -
        parseFloat(rs.paddingTop) -
        parseFloat(rs.paddingBottom) -
        parseFloat(rs.borderTopWidth);
      if (spare > tol)
        out.push(
          `trust check "${(row.textContent ?? "").slice(0, 20)}" holds ${spare.toFixed(0)}px of empty space`,
        );
    }
  }

  // 7. a section lead runs no wider than the master's Section Header (900 px)
  const leads = [
    ...landing.querySelectorAll<HTMLElement>("[data-section] h2 ~ p"),
  ].filter((p) => !skip(p));
  if (leads.length < 5) out.push(`only ${leads.length} section leads read`);
  for (const p of leads)
    if (p.getBoundingClientRect().width > 900 + 1)
      out.push(
        `lead "${(p.textContent ?? "").slice(0, 24)}" is wider than 900px`,
      );

  // 9. a look card picture is never cropped to a strip: in the marketplace and promoted grids no slot is wider than the master's widest look picture (the promoted card, 220:120), so heads and garments stay in frame
  const photos = [
    ...landing.querySelectorAll<HTMLElement>(
      "[data-grid='market'] [data-photo], [data-grid='sponsored'] [data-photo]",
    ),
  ]
    .map((p) => p.getBoundingClientRect())
    .filter((r) => r.height > 0);
  if (photos.length !== 7)
    out.push(`${photos.length} look card pictures read, not 7`);
  for (const r of photos)
    if (r.width / r.height > 220 / 120 + 0.02)
      out.push(
        `a card picture is ${r.width.toFixed(0)} × ${r.height.toFixed(0)}, wider than 220:120`,
      );
  // 10. a paragraph of two or more lines fills its box: its widest line takes at least 65% of the width it may use, so no lead or card line is held in a narrow column beside empty space
  const paras = [...landing.querySelectorAll<HTMLElement>("p")].filter(
    (p) => !skip(p) && p.getBoundingClientRect().height > 0,
  );
  let readParas = 0;
  for (const p of paras) {
    const range = document.createRange();
    range.selectNodeContents(p);
    const lines = new Map<number, { left: number; right: number }>();
    for (const r of range.getClientRects()) {
      if (r.width < 1) continue;
      const key = Math.round((r.top + r.bottom) / 2 / 6);
      const line = lines.get(key) ?? { left: r.left, right: r.right };
      line.left = Math.min(line.left, r.left);
      line.right = Math.max(line.right, r.right);
      lines.set(key, line);
    }
    if (lines.size < 2) continue;
    readParas += 1;
    // the room is the parent's content width less the paragraph's own padding, up to the master's widest lead (900 px)
    const cs = getComputedStyle(p);
    const parent = p.parentElement!;
    const ps = getComputedStyle(parent);
    const room = Math.min(
      900,
      parent.getBoundingClientRect().width -
        parseFloat(ps.paddingLeft) -
        parseFloat(ps.paddingRight) -
        parseFloat(ps.borderLeftWidth) -
        parseFloat(ps.borderRightWidth) -
        parseFloat(cs.paddingLeft) -
        parseFloat(cs.paddingRight),
    );
    const widest = Math.max(
      ...[...lines.values()].map((l) => l.right - l.left),
    );
    if (widest < room * 0.65)
      out.push(
        `"${(p.textContent ?? "").trim().slice(0, 24)}" uses ${widest.toFixed(0)} of ${room.toFixed(0)}px`,
      );
  }
  if (readParas < 6) out.push(`only ${readParas} paragraphs of two lines read`);
  return out;
}

for (const theme of THEMES) {
  for (const width of WIDTHS) {
    test.describe(`${theme} ${width}`, () => {
      const touch = width <= 834;
      test.use({
        viewport: { width, height: touch ? 1100 : 900 },
        hasTouch: touch,
        isMobile: touch,
        userAgent: touch ? (width >= 744 ? IPAD : IPHONE) : undefined,
        colorScheme: theme,
      });
      test("page-wide quality rules hold", async ({ page }) => {
        await open(page, theme);
        const bad = await page.evaluate(measure, {
          maxLine: MAX_LINE,
          tol: TOL,
        });
        expect(bad).toEqual([]);
      });
    });
  }
}

// Every control of the landing says it is one: a pointer, a change on hover and a ring on keyboard focus.
for (const theme of THEMES) {
  test.describe(`${theme} controls`, () => {
    test.use({ viewport: { width: 1440, height: 900 }, colorScheme: theme });
    test("every link and button has a pointer, a hover change and a focus ring", async ({
      page,
    }) => {
      test.slow();
      await open(page, theme);
      const signature = (el: Element) => {
        const cs = getComputedStyle(el);
        const child = el.firstElementChild
          ? getComputedStyle(el.firstElementChild).opacity
          : "";
        return [
          cs.backgroundColor,
          cs.color,
          cs.opacity,
          cs.transform,
          cs.boxShadow,
          child,
        ].join("|");
      };
      const controls = page.locator(
        ".landing a:visible, .landing button:visible",
      );
      const count = await controls.count();
      expect(count, "the landing has controls to read").toBeGreaterThan(15);
      const bad: string[] = [];
      for (let i = 0; i < count; i += 1) {
        const control = controls.nth(i);
        const box = await control.boundingBox();
        if (!box || box.width < 4 || box.height < 4) continue;
        const name = (
          (await control.innerText()) ||
          (await control.getAttribute("aria-label")) ||
          "?"
        )
          .trim()
          .slice(0, 24);
        const cursor = await control.evaluate(
          (el) => getComputedStyle(el).cursor,
        );
        if (cursor !== "pointer")
          bad.push(`"${name}" shows a ${cursor} cursor`);
        const before = await control.evaluate(signature);
        await control.hover();
        await page.waitForTimeout(260);
        const after = await control.evaluate(signature);
        if (before === after) bad.push(`"${name}" does not change on hover`);
        await page.mouse.move(0, 0);
      }
      expect(bad).toEqual([]);
    });

    test("every control shows a focus ring on keyboard focus", async ({
      page,
    }) => {
      test.slow();
      await open(page, theme);
      const bad: string[] = [];
      let read = 0;
      for (let i = 0; i < 80; i += 1) {
        await page.keyboard.press("Tab");
        const ring = await page.evaluate(() => {
          const el = document.activeElement as HTMLElement | null;
          if (!el || el === document.body || el.closest("nextjs-portal"))
            return null;
          const cs = getComputedStyle(el);
          return {
            name: (el.innerText || el.getAttribute("aria-label") || el.tagName)
              .trim()
              .slice(0, 24),
            ring:
              cs.outlineStyle !== "none" && parseFloat(cs.outlineWidth) >= 2,
          };
        });
        if (!ring) break;
        read += 1;
        if (!ring.ring) bad.push(`"${ring.name}" shows no focus ring`);
      }
      expect(read, "tabbed through the landing's controls").toBeGreaterThan(15);
      expect(bad).toEqual([]);
    });
  });
}

// At 1440 the landing is the master's Desktop frame (Figma file A, Landing · Desktop): every section's columns and the marketplace cards take the frame's widths and heights, so the page never drifts from Figma where Figma draws it.
test.describe("master geometry at 1440", () => {
  test.use({ viewport: { width: 1440, height: 900 } });
  test("columns and cards match the Desktop frame", async ({ page }) => {
    await open(page, "light");
    const read = await page.evaluate(() => {
      const box = (sel: string, i = 0) => {
        const el = document.querySelectorAll<HTMLElement>(sel)[i];
        if (!el) return null;
        const r = el.getBoundingClientRect();
        return { w: r.width, h: r.height };
      };
      return {
        "hero copy": box("#top .grid > div:first-child"),
        "hero art": box("[data-grid='hero']"),
        "marketplace copy": box("#marketplace .grid > div:first-child"),
        "marketplace post": box(
          "#marketplace article[aria-label^='Sample post']",
        ),
        "look card": box("[data-grid='market'] article:not([aria-label])", 0),
        "card text block": box("[data-grid='market'] [data-photo] + div", 3),
        "step card": box("[data-grid='steps'] article"),
        "designers copy": box("#designers .grid > div:first-child"),
        "designer features": box("#designers .grid > div:nth-child(2)"),
        "trust copy": box("#trust .grid > div:first-child"),
        "trust screens": box("[data-grid='trust-screens']"),
        "trust checks": box("[data-checks]"),
        "app screen": box("[data-grid='faces'] > li"),
      };
    });
    // Desktop frame values: Hero Copy 520 and Hero Art 640; Marketplace Copy 315, Feed Post 365, look card 224 × 343 with the Designer Card's 130 info; Feature 227.2; Designers Copy 400, Designer Features 760; Trust Copy 400, Trust Checks 194 tall. The phones are the one deliberate change: every phone is 176 px (the frame draws them at 244, 204.5, 183 and 163), so the Trust Photo pair is 368 and the checks take the rest, 352, each check still on one line.
    const want: Record<string, { w: number; h?: number }> = {
      "hero copy": { w: 520 },
      "hero art": { w: 640 },
      "marketplace copy": { w: 315 },
      "marketplace post": { w: 365 },
      "look card": { w: 224, h: 343.1 },
      "card text block": { w: 224, h: 130 },
      "step card": { w: 227.2 },
      "designers copy": { w: 400 },
      "designer features": { w: 760 },
      "trust copy": { w: 400 },
      "trust screens": { w: 368 },
      "trust checks": { w: 352, h: 194 },
      "app screen": { w: 176 },
    };
    const bad: string[] = [];
    for (const [name, size] of Object.entries(want)) {
      const got = read[name as keyof typeof read];
      if (!got) {
        bad.push(`${name} not found`);
        continue;
      }
      if (Math.abs(got.w - size.w) > 2)
        bad.push(`${name} is ${got.w.toFixed(1)} wide, the master ${size.w}`);
      if (size.h !== undefined && Math.abs(got.h - size.h) > 6)
        bad.push(`${name} is ${got.h.toFixed(1)} tall, the master ${size.h}`);
    }
    expect(bad).toEqual([]);
  });
});
