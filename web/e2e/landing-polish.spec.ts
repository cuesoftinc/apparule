// "Make it all better": the page-wide quality rules of the apparule.com landing, measured in a real browser at every width in both themes (744 and 834 with touch and an iPad user agent first, 393 and 360 on an iPhone one). Each rule reads the live page and lists every offender: card text blocks have no slack, no line runs past 78 characters, no paragraph ends on one word, post headers and card badges never truncate or wrap, section leads sit on one measure, phone pairs are centred when stacked, the trust checks fill their card, footer links and text-style buttons share the page's left edge, and every control shows a pointer, a hover change and a focus ring. The scroll scenes and the fashion weeks section are other lanes' and are left out.
import { expect, test, type Page } from "@playwright/test";
import { motionOff } from "./slideshow-helpers";

const OPEN_SOURCE = process.env.NEXT_PUBLIC_EDITION === "open-source";
const WIDTHS = [744, 834, 1440, 1280, 1024, 393, 360] as const;
const THEMES = ["light", "dark"] as const;
const IPAD =
  "Mozilla/5.0 (iPad; CPU OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1";
const IPHONE =
  "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1";
const MAX_LINE = 78;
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
function measure({
  maxLine,
  tol,
  openSource,
}: {
  maxLine: number;
  tol: number;
  openSource: boolean;
}) {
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
    const rects: { top: number; chars: number }[] = [];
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
        const box = r.getClientRects()[0];
        if (box)
          rects.push({ top: Math.round(box.top / 6), chars: m[0].length });
      }
    }
    if (rects.length === 0) continue;
    const lines = new Map<number, { words: number; chars: number }>();
    for (const w of rects) {
      const l = lines.get(w.top) ?? { words: 0, chars: -1 };
      l.words += 1;
      l.chars += w.chars + 1;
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
    if (
      list.length > 1 &&
      rects.length >= 4 &&
      list[list.length - 1].words === 1
    )
      out.push(`"${label}" ends on a single word`);
  }
  if (readLines < 40) out.push(`only ${readLines} text lines read`);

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
        el.scrollWidth > el.clientWidth + 1
      )
        out.push(`card line "${el.textContent}" is cut short at ${width}px`);

  // 5. the phone pair of For Designers is centred while stacked
  const strip = landing.querySelector<HTMLElement>("[data-strip='designers']");
  if (!strip) out.push("designer phones not found");
  else if (width < 1280) {
    const parent = strip.getBoundingClientRect();
    const items = [...strip.children].map((c) => c.getBoundingClientRect());
    const left = items[0].left - parent.left;
    const right = parent.right - items[items.length - 1].right;
    if (Math.abs(left - right) > tol)
      out.push(
        `designer phones sit off-centre (left ${left.toFixed(0)}, right ${right.toFixed(0)})`,
      );
  }

  // 6. the trust checks share their card's height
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
  }

  // 7. a section lead has one measure
  const leads = [
    ...landing.querySelectorAll<HTMLElement>("[data-section] h2 ~ p"),
  ].filter((p) => !skip(p));
  const px = (el: HTMLElement) => parseFloat(getComputedStyle(el).fontSize);
  for (const p of leads)
    if (p.getBoundingClientRect().width > px(p) * 31 + 1)
      out.push(
        `lead "${(p.textContent ?? "").slice(0, 24)}" is wider than 31em`,
      );

  // 8. link text and text-style buttons share the page's left edge
  const logo = landing.querySelector<HTMLElement>(
    "footer a[aria-label^='Apparule']",
  );
  const firstLink = landing.querySelector<HTMLElement>("footer nav ul a");
  if (!logo || !firstLink) out.push("footer links not read");
  else if (width < 1024) {
    const textLeft =
      firstLink.getBoundingClientRect().left +
      parseFloat(getComputedStyle(firstLink).paddingLeft);
    if (Math.abs(textLeft - logo.getBoundingClientRect().left) > tol)
      out.push(
        `footer links start at ${textLeft.toFixed(0)}, the logo at ${logo.getBoundingClientRect().left.toFixed(0)}`,
      );
  }
  const ghosts = [
    ...landing.querySelectorAll<HTMLElement>("a[data-variant='ghost']"),
  ];
  if (openSource && ghosts.length < 4)
    out.push(`${ghosts.length} text buttons read`);
  if (!openSource && ghosts.length !== 0)
    out.push("text buttons in the commercial edition");
  const edge = landing
    .querySelector<HTMLElement>("[data-section] h2")!
    .getBoundingClientRect().left;
  for (const g of ghosts) {
    const textLeft =
      g.getBoundingClientRect().left +
      parseFloat(getComputedStyle(g).paddingLeft);
    if (
      textLeft > edge - 1 &&
      textLeft < edge + 24 &&
      Math.abs(textLeft - edge) > tol
    )
      out.push(
        `text button "${(g.textContent ?? "").trim().slice(0, 20)}" starts at ${textLeft.toFixed(0)}, the page edge is ${edge.toFixed(0)}`,
      );
  }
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
          openSource: OPEN_SOURCE,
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
