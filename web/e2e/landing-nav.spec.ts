// P1 Nav (spec C85 §2 P1): in the edition the server was built for, Light
// and Dark, the bar is 64 tall from 744 and 56 under, with the wordmark and
// the last control on the page container's edges (20 px on phones, 32 from
// 744, 1200 wide at most); from 834 the text links show,
// under 834 Menu does (in the open-source edition up to 1279, so its four
// extra sections stay reachable: C84, C87). Menu is drawn 40 tall with the
// button's corners, top and bottom on Get the App's, and hit over 44 by 44.
// Wherever Menu shows, every nav link is reached through the Menu sheet and
// lands its section's top at the nav's height (±1); the sheet's top row is
// the wordmark and Close only, its rows' fill ends on their hairlines, its
// Get the App is 48 tall; it traps focus, the page behind is inert, Escape
// and Tab work also after a click on empty sheet space, Escape returns focus
// to Menu, and the page holds still while it is open. Every bar and sheet
// control shows the pointer, changes colour on hover (mouse, also under 834)
// and on press, draws its ring after a real Tab, and never moves, shadows or
// filters (a pressed button may shrink to 0.98). Exactly one element on the
// page has a backdrop filter once it scrolls (the floating glass bar, over the
// hero and past it, R127), none at the top. Every rule prints what it read and fails when it reads nothing.
import { expect, test, type Locator, type Page } from "@playwright/test";
import {
  EDITION,
  THEMES,
  VIEWS,
  band,
  containerMargin,
  newView,
  openLanding,
} from "./landing-guard-kit";
import { IPAD_UA, noWebGL } from "./slideshow-helpers";

const COMMERCIAL_LINKS = [
  ["How It Works", "how-it-works"],
  ["Scenes", "scenes"],
  ["For Designers", "designers"],
  ["Trust", "trust"],
] as const;
const OPEN_SOURCE_LINKS = [
  ["Self-Host", "self-host"],
  ["Developers", "developers"],
  ["Community", "community"],
  ["FAQ", "faq"],
] as const;
const LINKS =
  EDITION === "open-source"
    ? [...COMMERCIAL_LINKS, ...OPEN_SOURCE_LINKS]
    : COMMERCIAL_LINKS;

const NAV = "nav[aria-label='Home']";

/** The widths where the bar shows Menu: under 834, and in the open-source edition up to 1279. */
const menuAt = (width: number) =>
  width < (EDITION === "open-source" ? 1280 : 834);

/** The widths where the sheet is checked: the phone and narrow tablet, and the open-source edition's iPad widths. */
const SHEET_WIDTHS: number[] =
  EDITION === "open-source" ? [393, 744, 834, 1180] : [393, 744];

/** In the page: the bar's height, its container's edges and where its first and last controls sit. */
function bar() {
  const nav = document.querySelector<HTMLElement>("nav[aria-label='Home']")!;
  const container = nav.firstElementChild as HTMLElement;
  const cs = getComputedStyle(container);
  const box = container.getBoundingClientRect();
  const left = box.left + parseFloat(cs.paddingLeft);
  const right = box.right - parseFloat(cs.paddingRight);
  const shown = [
    ...container.querySelectorAll<HTMLElement>("a, button"),
  ].filter((el) => el.getClientRects().length > 0);
  const first = shown[0].getBoundingClientRect();
  const last = shown[shown.length - 1].getBoundingClientRect();
  const links = [...nav.querySelectorAll<HTMLElement>("ul a")].filter(
    (el) => el.getClientRects().length > 0,
  );
  const menu = nav.querySelector<HTMLElement>("button[aria-label='Menu']");
  const cta = [...nav.querySelectorAll<HTMLElement>("a")].find(
    (el) =>
      el.textContent?.trim() === "Get the App" && el.getClientRects().length,
  );
  // Menu answers 2 px outside its fill (a 44 by 44 target) and not 4 px out
  const hit = (() => {
    if (!menu || menu.getClientRects().length === 0) return null;
    const r = menu.getBoundingClientRect();
    const cx = r.left + r.width / 2;
    const cy = r.top + r.height / 2;
    const at = (x: number, y: number) =>
      document.elementFromPoint(x, y)?.closest("button") === menu;
    return {
      inside: [
        at(r.left - 1.75, cy),
        at(r.right + 1.75, cy),
        at(cx, r.top - 1.75),
        at(cx, r.bottom + 1.75),
      ].every(Boolean),
      outside: [at(r.left - 4, cy), at(cx, r.bottom + 4)].some(Boolean),
    };
  })();
  return {
    height: nav.getBoundingClientRect().height,
    left,
    right,
    first: first.left,
    last: last.right,
    lastName: shown[shown.length - 1].getAttribute("aria-label") ?? "",
    links: links.length,
    linkHeights: links.map((el) => el.getBoundingClientRect().height),
    menu: menu !== null && menu.getClientRects().length > 0,
    menuBox: menu ? menu.getBoundingClientRect().toJSON() : null,
    menuRadius: menu ? getComputedStyle(menu).borderTopLeftRadius : "",
    ctaBox: cta ? cta.getBoundingClientRect().toJSON() : null,
    ctaRadius: cta ? getComputedStyle(cta).borderTopLeftRadius : "",
    hit,
  };
}

/** In the page: every element whose computed backdrop filter is set. */
function backdrops() {
  return (
    [...document.querySelectorAll<HTMLElement>("*")]
      .filter((el) => {
        const cs = getComputedStyle(el);
        const f =
          cs.backdropFilter ||
          (cs as unknown as { webkitBackdropFilter?: string })
            .webkitBackdropFilter ||
          "none";
        return f !== "none";
      })
      .map(
        (el) =>
          el.tagName.toLowerCase() +
          (el.getAttribute("aria-label")
            ? `[${el.getAttribute("aria-label")}]`
            : ""),
      )
      // the film's control cue over the hero is glass too (R127); this rule counts the page's bars
      .filter((name) => name !== "div[Runway Walk controls]")
  );
}

async function openMenu(page: Page) {
  await page.locator(NAV).getByRole("button", { name: "Menu" }).click();
  const sheet = page.getByRole("dialog", { name: "Menu" });
  await expect(sheet).toBeVisible();
  return sheet;
}

const BAR_WIDTHS = [1440, 1180, 834, 744, 393] as const;

for (const width of BAR_WIDTHS)
  for (const theme of THEMES)
    test(`P1 ${EDITION} ${VIEWS[width].name} ${theme}: the bar's height, edges and controls`, async ({
      browser,
    }) => {
      const view = VIEWS[width];
      const { context, page } = await newView(browser, view, theme);
      await noWebGL(page);
      await openLanding(page);
      const b = await page.evaluate(bar);
      console.info(
        `P1 bar ${width} ${theme}: height ${b.height}, content ${b.left} to ${b.right}, first ${b.first}, last ${b.last} (${b.lastName}), ${b.links} links, menu ${b.menu}`,
      );
      expect(b.height, "bar height").toBeCloseTo(width < 744 ? 56 : 64, 0);
      expect(
        Math.abs(
          b.left - (Math.max(width - 1264, 0) / 2 + containerMargin(width)),
        ),
      ).toBeLessThanOrEqual(1);
      expect(
        Math.abs(b.first - b.left),
        "wordmark on the left edge",
      ).toBeLessThanOrEqual(1);
      expect(
        Math.abs(b.last - b.right),
        "last control on the right edge",
      ).toBeLessThanOrEqual(1);
      if (width >= 834) {
        const shown =
          EDITION === "open-source" && width >= 1280 ? LINKS.length : 4;
        expect(b.links, "text links in the bar").toBe(shown);
        for (const h of b.linkHeights) expect(h).toBeCloseTo(44, 0);
      } else {
        expect(b.links, "no text links under 834").toBe(0);
      }
      if (menuAt(width)) {
        expect(b.menu, "Menu shows").toBe(true);
        expect(b.lastName).toBe("Menu");
        // drawn as Get the App is: 40 tall, the same corners, the same top and bottom
        expect(b.menuBox!.width).toBeCloseTo(40, 0);
        expect(b.menuBox!.height).toBeCloseTo(40, 0);
        expect(b.ctaBox, "Get the App beside Menu").not.toBeNull();
        expect(Math.abs(b.menuBox!.top - b.ctaBox!.top)).toBeLessThanOrEqual(
          0.5,
        );
        expect(
          Math.abs(b.menuBox!.bottom - b.ctaBox!.bottom),
        ).toBeLessThanOrEqual(0.5);
        expect(b.menuRadius, "Menu takes the button's corners").toBe(
          b.ctaRadius,
        );
        expect(b.hit, "Menu's 44 by 44 target").toEqual({
          inside: true,
          outside: false,
        });
      } else {
        expect(b.menu, "no Menu where the bar shows every link").toBe(false);
        expect(b.lastName).toBe("");
      }

      // one backdrop filter, on the bar once it scrolls: over the hero and
      // past it the bar is the floating glass (R127)
      const atTop = await page.evaluate(backdrops);
      await page.evaluate(() => window.scrollTo(0, 320));
      await expect(page.locator(NAV)).toHaveAttribute("data-state", "scrolled");
      await expect(page.locator(NAV)).toHaveAttribute("data-over", "hero");
      await page.waitForTimeout(300);
      const scrolled = await page.evaluate(backdrops);
      await page.evaluate(() => {
        const hero = document.getElementById("top")!;
        window.scrollTo(0, hero.getBoundingClientRect().bottom + scrollY + 200);
      });
      await expect(page.locator(NAV)).toHaveAttribute("data-over", "page");
      await page.waitForTimeout(300);
      const past = await page.evaluate(backdrops);
      console.info(
        `P1 backdrop ${width} ${theme}: at the top ${atTop.length}, over the hero ${scrolled.join(", ")}, past it ${past.join(", ")}`,
      );
      expect(atTop).toEqual([]);
      expect(scrolled).toEqual(["nav[Home]"]);
      expect(past).toEqual(["nav[Home]"]);
      await context.close();
    });

const NARROW = [
  320, 340, 360, 375, 393, 414, 600, 744, 833, 834, 1024, 1180, 1280,
];

test(`P1 ${EDITION}: from 320 to 1280 every bar control keeps its own size, on one line, and none overlaps another`, async ({
  browser,
}) => {
  const findings: string[] = [];
  let read = 0;
  for (const width of NARROW) {
    const view =
      width < 744 ? VIEWS[393] : width < 1180 ? VIEWS[834] : VIEWS[1440];
    const { context, page } = await newView(
      browser,
      { ...view, width, name: `${width}` },
      "light",
    );
    await noWebGL(page);
    await openLanding(page);
    const out = await page.evaluate(() => {
      const nav = document.querySelector("nav[aria-label='Home']")!;
      const right = (
        nav.firstElementChild as HTMLElement
      ).getBoundingClientRect().right;
      const shown = [...nav.querySelectorAll<HTMLElement>("a, button")].filter(
        (el) => el.getClientRects().length > 0,
      );
      const boxes = shown.map((el) => ({
        name: (el.getAttribute("aria-label") ?? el.textContent ?? "").trim(),
        r: el.getBoundingClientRect(),
        // its contents against its box (a hit band drawn outside the box is not content)
        squashed: (() => {
          const range = document.createRange();
          range.selectNodeContents(el);
          return range.getBoundingClientRect().width > el.clientWidth + 0.5;
        })(),
        lines: (() => {
          const range = document.createRange();
          range.selectNodeContents(el);
          return new Set(
            [...range.getClientRects()]
              .filter((q) => q.width > 0 && q.height > 0)
              .map((q) => Math.round(q.top)),
          ).size;
        })(),
      }));
      const found: string[] = [];
      boxes.forEach((b, i) => {
        if (b.squashed) found.push(`${b.name} is narrower than its content`);
        if (b.lines > 1) found.push(`${b.name} wraps`);
        if (b.r.right > right + 1)
          found.push(`${b.name} runs past the container`);
        const next = boxes[i + 1];
        if (next && next.r.left < b.r.right - 0.5)
          found.push(`${b.name} overlaps ${next.name}`);
      });
      return { found, read: boxes.length };
    });
    read += out.read;
    findings.push(...out.found.map((f) => `${width}: ${f}`));
    await context.close();
  }
  console.info(
    `P1 bar controls from 320: read ${read}; ${findings.length} findings`,
  );
  expect(read).toBeGreaterThan(0);
  expect(findings).toEqual([]);
});

for (const width of SHEET_WIDTHS)
  for (const theme of THEMES) {
    test(`P1 ${EDITION} ${VIEWS[width].name} ${theme}: every nav link through the Menu sheet lands its section under the bar`, async ({
      browser,
    }) => {
      test.setTimeout(5 * 60_000);
      const view = VIEWS[width];
      const { context, page } = await newView(browser, view, theme);
      await noWebGL(page);
      await openLanding(page);
      const menu = page.locator(NAV).getByRole("button", { name: "Menu" });
      let read = 0;
      for (const [name, id] of LINKS) {
        const sheet = await openMenu(page);
        const box = await sheet.boundingBox();
        expect(box, "the sheet covers the viewport").toEqual({
          x: 0,
          y: 0,
          width: view.width,
          height: view.height,
        });
        await sheet.getByRole("link", { name, exact: true }).click();
        await expect(sheet).toBeHidden();
        await expect
          .poll(
            () =>
              page.evaluate((target) => {
                const top = document
                  .getElementById(target)!
                  .getBoundingClientRect().top;
                const nav = document
                  .querySelector("nav[aria-label='Home']")!
                  .getBoundingClientRect().height;
                return Math.abs(top - nav);
              }, id),
            { message: `${id} lands under the nav` },
          )
          .toBeLessThanOrEqual(1);
        await expect(menu, "focus returns to Menu").toBeFocused();
        read += 1;
      }
      console.info(`P1 sheet links ${width} ${theme}: read ${read}`);
      expect(read).toBe(LINKS.length);
      await context.close();
    });

    test(`P1 ${EDITION} ${VIEWS[width].name} ${theme}: the sheet's rows, focus trap, Escape and scroll lock`, async ({
      browser,
    }) => {
      const view = VIEWS[width];
      const { context, page } = await newView(browser, view, theme);
      await noWebGL(page);
      await openLanding(page);
      await page.evaluate(() => window.scrollTo(0, 900));
      const menu = page.locator(NAV).getByRole("button", { name: "Menu" });
      const menuBox = await menu.boundingBox();
      const sheet = await openMenu(page);
      await expect(sheet).toHaveAttribute("aria-modal", "true");

      // Close sits where Menu was; rows in the section role, 64 tall on phones with
      // the text on the margin, 80 tall from 744 in two columns, text on the column edges
      const closeBox = await sheet
        .getByRole("button", { name: "Close" })
        .boundingBox();
      expect(Math.abs(closeBox!.x - menuBox!.x)).toBeLessThanOrEqual(0.5);
      expect(Math.abs(closeBox!.y - menuBox!.y)).toBeLessThanOrEqual(0.5);
      expect(closeBox!.height).toBeCloseTo(menuBox!.height, 1);
      // the top row is the wordmark and Close, nothing else
      const topRow = await sheet.evaluate((el) =>
        [...el.firstElementChild!.querySelectorAll("a, button")]
          .filter((c) => c.getClientRects().length > 0)
          .map((c) => c.getAttribute("aria-label") ?? c.textContent),
      );
      expect(topRow, "the sheet's top row").toEqual([
        "Apparule, back to the top",
        "Close",
      ]);
      expect(
        await sheet.getByRole("link", { name: "Get the App" }).count(),
        "one Get the App in the sheet",
      ).toBe(1);
      const rows = await sheet.locator("[data-menu-link]").evaluateAll((els) =>
        els.map((el) => {
          const r = el.getBoundingClientRect();
          const range = document.createRange();
          range.selectNodeContents(el);
          // the hairlines are the rows' top borders: the fill ends where they do and never covers them
          const row = el.parentElement!;
          const box = row.getBoundingClientRect();
          const border = parseFloat(getComputedStyle(row).borderTopWidth);
          return {
            height: r.height,
            text: range.getBoundingClientRect().left,
            font: getComputedStyle(el).fontFamily,
            size: parseFloat(getComputedStyle(el).fontSize),
            fill: {
              left: r.left,
              right: r.right,
              top: r.top,
              bottom: r.bottom,
            },
            line: {
              left: box.left,
              right: box.right,
              top: box.top + border,
              bottom: box.bottom,
              border,
            },
          };
        }),
      );
      const { margin, gutter } = band(width);
      const wide = width >= 744;
      const content = Math.min(1200, view.width - 2 * margin);
      const left = (view.width - content) / 2;
      const half = Math.ceil(rows.length / 2);
      const edge = (i: number) =>
        !wide || i < half ? left : left + (content + gutter) / 2;
      console.info(
        `P1 sheet rows ${width} ${theme}: ${rows.length} rows, text at ${rows.map((r) => r.text.toFixed(1)).join(", ")}, ${rows.map((r) => r.size).join("/")} px`,
      );
      expect(rows.length).toBe(LINKS.length);
      rows.forEach((r, i) => {
        expect(r.height).toBeCloseTo(wide ? 80 : 64, 0);
        expect(
          Math.abs(r.text - edge(i)),
          `row ${i + 1}'s text on its edge`,
        ).toBeLessThanOrEqual(1);
        expect(r.font).toMatch(/Space Grotesk|ln-display|space/i);
        expect(r.size, "the section role: 26, 34 from 744, 40 from 1024").toBe(
          width >= 1024 ? 40 : width >= 744 ? 34 : 26,
        );
        expect(r.line.border, "a hairline between rows").toBe(
          i === 0 || (wide && i === half) ? 0 : 1,
        );
        expect(
          Math.abs(r.fill.left - r.line.left) +
            Math.abs(r.fill.right - r.line.right),
          `row ${i + 1}'s fill ends on its hairline's ends`,
        ).toBeLessThanOrEqual(0.5);
        expect(
          r.fill.top >= r.line.top - 0.5 &&
            r.fill.bottom <= r.line.bottom + 0.5,
          `row ${i + 1}'s fill stays between its hairlines`,
        ).toBe(true);
        if (wide) {
          // from 744 each row is its column: the hairline and fill never hang past the margin or into the gutter
          const colLeft = edge(i);
          const colRight = colLeft + (content - gutter) / 2;
          expect(
            Math.abs(r.line.left - colLeft) + Math.abs(r.line.right - colRight),
            `row ${i + 1}'s hairline runs ${r.line.left.toFixed(1)} to ${r.line.right.toFixed(1)}, its column ${colLeft.toFixed(1)} to ${colRight.toFixed(1)}`,
          ).toBeLessThanOrEqual(1);
        }
      });
      const cta = sheet.getByRole("link", { name: "Get the App" });
      const ctaBox = await cta.boundingBox();
      expect(Math.abs(ctaBox!.x - left)).toBeLessThanOrEqual(1);
      if (wide)
        expect(
          ctaBox!.width,
          "from 744 Get the App keeps its own width",
        ).toBeLessThan(content / 2);
      else expect(Math.abs(ctaBox!.width - content)).toBeLessThanOrEqual(1);
      expect(ctaBox!.height, "the sheet's Get the App is 48 tall").toBeCloseTo(
        48,
        0,
      );

      // focus starts on the first link and stays in the sheet both ways
      await expect(sheet.locator("[data-menu-link]").first()).toBeFocused();
      const stops = await sheet.locator("a[href], button").count();
      for (let i = 0; i < stops + 2; i += 1) {
        await page.keyboard.press("Tab");
        expect(
          await page.evaluate(
            () => !!document.activeElement?.closest("[role='dialog']"),
          ),
          "Tab stays in the sheet",
        ).toBe(true);
      }
      for (let i = 0; i < stops + 2; i += 1) {
        await page.keyboard.press("Shift+Tab");
        expect(
          await page.evaluate(
            () => !!document.activeElement?.closest("[role='dialog']"),
          ),
          "Shift+Tab stays in the sheet",
        ).toBe(true);
      }

      // the page behind is inert while the sheet is open
      expect(
        await page.evaluate(() => ({
          nav: !!document
            .querySelector("nav[aria-label='Home']")!
            .closest("[inert]"),
          main: !!document.querySelector("main")!.closest("[inert]"),
          sheet: !!document
            .querySelector("[role='dialog']")!
            .closest("[inert]"),
        })),
        "the page behind is inert, the sheet is not",
      ).toEqual({ nav: true, main: true, sheet: false });

      // a click on empty sheet space drops focus: Tab, Shift+Tab and Escape still work
      const blank = { x: view.width / 2, y: view.height - 24 };
      const blankHit = await page.evaluate(({ x, y }) => {
        const el = document.elementFromPoint(x, y);
        return !!el?.closest("[role='dialog']") && !el.closest("a, button");
      }, blank);
      expect(blankHit, "empty sheet space under the click").toBe(true);
      const inSheet = () =>
        page.evaluate(
          () => !!document.activeElement?.closest("[role='dialog']"),
        );
      await page.mouse.click(blank.x, blank.y);
      console.info(
        `P1 blank click ${width} ${theme}: focus on ${await page.evaluate(() => document.activeElement?.tagName)}`,
      );
      await page.keyboard.press("Tab");
      expect(await inSheet(), "Tab after a blank click").toBe(true);
      await page.mouse.click(blank.x, blank.y);
      await page.keyboard.press("Shift+Tab");
      expect(await inSheet(), "Shift+Tab after a blank click").toBe(true);

      // the page holds still while the sheet is open
      const before = await page.evaluate(() => window.scrollY);
      await page.mouse.move(view.width / 2, view.height - 40);
      await page.mouse.wheel(0, 800);
      await page.keyboard.press("PageDown");
      await page.waitForTimeout(300);
      expect(await page.evaluate(() => window.scrollY)).toBe(before);
      expect(
        await page.evaluate(
          () => getComputedStyle(document.documentElement).overflowY,
        ),
        "the page's scroller is locked",
      ).toBe("hidden");
      // the sheet adds no backdrop filter: only the bar's
      expect(await page.evaluate(backdrops)).toEqual(["nav[Home]"]);

      // Escape, pressed after a blank click, closes it and returns focus to Menu; the page scrolls again
      await page.mouse.click(blank.x, blank.y);
      await page.keyboard.press("Escape");
      await expect(sheet).toBeHidden();
      await expect(menu).toBeFocused();
      expect(await page.evaluate(() => window.scrollY)).toBe(before);
      expect(
        await page.evaluate(
          () => getComputedStyle(document.documentElement).overflowY,
        ),
      ).not.toBe("hidden");
      await page.mouse.wheel(0, 400);
      await expect
        .poll(() => page.evaluate(() => window.scrollY))
        .toBeGreaterThan(before);
      await context.close();
    });
  }

test(`P1 ${EDITION} iPhone 393: under Reduce Motion the sheet opens and closes at once`, async ({
  browser,
}) => {
  const { context, page } = await newView(browser, VIEWS[393], "light", {
    reducedMotion: "reduce",
  });
  await noWebGL(page);
  await openLanding(page);
  const sheet = await openMenu(page);
  const motion = await sheet.evaluate((el) => {
    const cs = getComputedStyle(el);
    return { property: cs.transitionProperty, duration: cs.transitionDuration };
  });
  expect(
    motion.property === "none" ||
      motion.duration.split(",").every((d) => parseFloat(d) === 0),
    `no transition under Reduce Motion (${motion.property} ${motion.duration})`,
  ).toBe(true);
  await page.keyboard.press("Escape");
  await expect(sheet).toHaveCount(0, { timeout: 50 });
  await context.close();
});

/** In the page: a control's cursor, its colours (fill, overlay, ink, ring) and its pose (transform, shadow, filter). */
function controlStyle(el: Element) {
  const cs = getComputedStyle(el);
  return {
    cursor: cs.cursor,
    colours: [
      cs.color,
      cs.backgroundColor,
      cs.backgroundImage,
      cs.borderTopColor,
    ].join("|"),
    ring: cs.outlineStyle !== "none" && parseFloat(cs.outlineWidth) >= 2,
    still: [
      cs.transform,
      cs.boxShadow,
      cs.filter,
      cs.translate,
      cs.rotate,
    ].join("|"),
    scale: cs.scale,
  };
}

const STATE_WIDTHS: number[] =
  EDITION === "open-source" ? [393, 744, 834, 1180] : [393, 744];

for (const width of STATE_WIDTHS)
  for (const input of ["touch", "mouse"] as const)
    for (const theme of THEMES)
      test(`P1 ${EDITION} ${width} ${input} ${theme}: every bar and sheet control shows the pointer, answers hover and press in colour, draws its ring, and never moves`, async ({
        browser,
      }) => {
        test.setTimeout(5 * 60_000);
        const base = VIEWS[width];
        const view =
          input === "touch"
            ? { ...base, touch: true, userAgent: base.userAgent ?? IPAD_UA }
            : { ...base, touch: false, userAgent: undefined };
        const { context, page } = await newView(browser, view, theme);
        await noWebGL(page);
        // a press under test never navigates or fires an action, unless the test asks for the click
        await page.addInitScript(() => {
          const w = window as unknown as { __letClicks?: boolean };
          window.addEventListener(
            "click",
            (event) => {
              if (w.__letClicks) return;
              event.preventDefault();
              event.stopImmediatePropagation();
            },
            true,
          );
        });
        await openLanding(page);
        const findings: string[] = [];
        let read = 0;
        let rings = 0;

        /** Rest, hover (mouse), press: cursor, colour change, and no movement; returns the pose at rest. */
        const states = async (where: string, control: Locator) => {
          const name = `${where} "${(await control.getAttribute("aria-label")) ?? (await control.textContent())?.trim()}"`;
          await page.mouse.move(1, view.height - 1);
          await page.waitForTimeout(250);
          const rest = await control.evaluate(controlStyle);
          if (rest.cursor !== "pointer")
            findings.push(`${name}: cursor ${rest.cursor}, not pointer`);
          const box = (await control.boundingBox())!;
          const x = box.x + box.width / 2;
          const y = box.y + box.height / 2;
          let before = rest.colours;
          let hoverScale = rest.scale;
          if (input === "mouse") {
            await page.mouse.move(x, y);
            await page.waitForTimeout(250);
            const hover = await control.evaluate(controlStyle);
            if (hover.colours === rest.colours)
              findings.push(`${name}: no colour change on hover`);
            if (hover.still !== rest.still)
              findings.push(`${name}: moves, shadows or filters on hover`);
            hoverScale = hover.scale;
            before = hover.colours;
          }
          await page.mouse.move(x, y);
          await page.mouse.down();
          await page.waitForTimeout(150);
          const pressed = await control.evaluate(controlStyle);
          if (pressed.colours === before)
            findings.push(`${name}: no colour change on press`);
          if (pressed.still !== rest.still)
            findings.push(`${name}: moves, shadows or filters on press`);
          // a button shrinks to 0.98 under the press and nothing else scales
          if (pressed.scale !== rest.scale && pressed.scale !== "0.98")
            findings.push(`${name}: scales to ${pressed.scale} on press`);
          if (hoverScale !== rest.scale)
            findings.push(`${name}: scales on hover`);
          await page.mouse.move(1, view.height - 1);
          await page.mouse.up();
          await page.waitForTimeout(200);
          read += 1;
          return { name, still: rest.still };
        };

        /** Real Tab presses: every stop in `scope` draws its ring and rests as it did at rest. */
        const tabs = async (
          scope: string,
          poses: Map<string, string>,
          max: number,
        ) => {
          const seen = new Set<string>();
          for (let i = 0; i < max; i += 1) {
            await page.keyboard.press("Tab");
            const f = await page.evaluate((sel) => {
              const el = document.activeElement;
              if (!el || !el.closest(sel)) return null;
              const cs = getComputedStyle(el);
              return {
                key: `${el.getAttribute("aria-label") ?? el.textContent?.trim()}`,
                ring:
                  cs.outlineStyle !== "none" &&
                  parseFloat(cs.outlineWidth) >= 2,
                still: [
                  cs.transform,
                  cs.boxShadow,
                  cs.filter,
                  cs.translate,
                  cs.scale,
                  cs.rotate,
                ].join("|"),
              };
            }, scope);
            if (!f) continue;
            if (seen.has(f.key)) break;
            seen.add(f.key);
            rings += 1;
            if (!f.ring)
              findings.push(`${scope} "${f.key}": no ring after Tab`);
            const atRest = poses.get(f.key);
            if (atRest !== undefined && atRest !== f.still)
              findings.push(
                `${scope} "${f.key}": moves, shadows or filters on focus`,
              );
          }
          return seen.size;
        };

        // the bar: the wordmark, the links it shows, Get the App and Menu
        const nav = page.locator(NAV);
        const barPoses = new Map<string, string>();
        const barControls = nav.locator("a:visible, button:visible");
        for (let i = 0; i < (await barControls.count()); i += 1) {
          const c = barControls.nth(i);
          const { still } = await states("bar", c);
          barPoses.set(
            (await c.getAttribute("aria-label")) ??
              (await c.textContent())!.trim(),
            still,
          );
        }
        // Tab from the top-left corner of the bar, as a visitor starts
        await page.evaluate(() => window.scrollTo(0, 0));
        await page.mouse.click(1, 1);
        const barStops = await tabs(NAV, barPoses, barPoses.size + 2);

        // the sheet: the wordmark, Close, every link and Get the App
        await page.evaluate(() => {
          (window as unknown as { __letClicks?: boolean }).__letClicks = true;
        });
        const sheet = await openMenu(page);
        await page.evaluate(() => {
          (window as unknown as { __letClicks?: boolean }).__letClicks = false;
        });
        await page.waitForTimeout(300);
        const sheetPoses = new Map<string, string>();
        const sheetControls = sheet.locator("a, button");
        const count = await sheetControls.count();
        for (let i = 0; i < count; i += 1) {
          const c = sheetControls.nth(i);
          const { still } = await states("sheet", c);
          sheetPoses.set(
            (await c.getAttribute("aria-label")) ??
              (await c.textContent())!.trim(),
            still,
          );
        }
        await expect(sheet, "the presses left the sheet open").toBeVisible();
        const sheetStops = await tabs("[role='dialog']", sheetPoses, count + 2);

        console.info(
          `P1 states ${EDITION} ${width} ${input} ${theme}: read ${read} controls (${barPoses.size} bar, ${count} sheet), ${rings} rings (${barStops} bar, ${sheetStops} sheet); ${findings.length} findings`,
        );
        expect(barPoses.size, "bar controls read").toBeGreaterThanOrEqual(3);
        expect(count, "sheet controls read").toBe(LINKS.length + 3);
        expect(barStops, "bar tab stops").toBe(barPoses.size);
        expect(sheetStops, "sheet tab stops").toBe(count);
        expect(findings).toEqual([]);
        await context.close();
      });
