// P1 Nav (spec C85 §2 P1): in the edition the server was built for, Light
// and Dark, the bar is 64 tall from 744 and 56 under, with the wordmark and
// the last control on the container's edges; from 834 the text links show,
// under 834 Menu does. Under 834 every nav link is reached through the Menu
// sheet and lands its section's top at the nav's height (±1), the sheet traps
// focus, Escape closes it and returns focus to Menu, and the page holds still
// while it is open. Exactly one element on the page has a backdrop filter
// (the scrolled bar) and no progress element exists. Every rule prints what
// it read and fails when it reads nothing.
import { expect, test, type Page } from "@playwright/test";
import {
  EDITION,
  THEMES,
  VIEWS,
  band,
  newView,
  openLanding,
} from "./landing-guard-kit";
import { noWebGL } from "./slideshow-helpers";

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

/** In the page: the bar's height, its container's edges and where its first and last controls sit. */
function bar() {
  const nav = document.querySelector<HTMLElement>("nav[aria-label='Home']")!;
  const container = nav.querySelector<HTMLElement>("[data-container]")!;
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
  };
}

/** In the page: every element whose computed backdrop filter is set. */
function backdrops() {
  return [...document.querySelectorAll<HTMLElement>("*")]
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
      const { margin } = band(width);
      console.info(
        `P1 bar ${width} ${theme}: height ${b.height}, content ${b.left} to ${b.right}, first ${b.first}, last ${b.last} (${b.lastName}), ${b.links} links, menu ${b.menu}`,
      );
      expect(b.height, "bar height").toBeCloseTo(width < 744 ? 56 : 64, 0);
      expect(
        Math.abs(b.left - (width >= 1440 ? (width - 1200) / 2 : margin)),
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
        expect(b.menu, "no Menu from 834").toBe(false);
        expect(b.lastName).toBe("");
      } else {
        expect(b.links, "no text links under 834").toBe(0);
        expect(b.menu, "Menu under 834").toBe(true);
        expect(b.lastName).toBe("Menu");
        expect(b.menuBox!.width).toBeCloseTo(44, 0);
        expect(b.menuBox!.height).toBeCloseTo(44, 0);
      }

      // one backdrop filter, on the scrolled bar; no progress element
      const atTop = await page.evaluate(backdrops);
      await page.evaluate(() => window.scrollTo(0, 1200));
      await expect(page.locator(NAV)).toHaveAttribute("data-state", "scrolled");
      await page.waitForTimeout(300);
      const scrolled = await page.evaluate(backdrops);
      console.info(
        `P1 backdrop ${width} ${theme}: at the top ${atTop.length}, scrolled ${scrolled.join(", ")}`,
      );
      expect(atTop).toEqual([]);
      expect(scrolled).toEqual(["nav[Home]"]);
      expect(
        await page
          .locator(".ln-progress, [data-progress], [data-scroll-progress]")
          .count(),
        "no progress element",
      ).toBe(0);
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
      const right = nav
        .querySelector<HTMLElement>("[data-container]")!
        .getBoundingClientRect().right;
      const shown = [...nav.querySelectorAll<HTMLElement>("a, button")].filter(
        (el) => el.getClientRects().length > 0,
      );
      const boxes = shown.map((el) => ({
        name: (el.getAttribute("aria-label") ?? el.textContent ?? "").trim(),
        r: el.getBoundingClientRect(),
        squashed: el.scrollWidth > el.clientWidth + 0.5,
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

for (const width of [393, 744] as const)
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

      // Close sits where Menu was; rows are 56 tall in the item role, text on the margin
      const closeBox = await sheet
        .getByRole("button", { name: "Close" })
        .boundingBox();
      expect(Math.abs(closeBox!.x - menuBox!.x)).toBeLessThanOrEqual(0.5);
      expect(Math.abs(closeBox!.y - menuBox!.y)).toBeLessThanOrEqual(0.5);
      const rows = await sheet.locator("[data-menu-link]").evaluateAll((els) =>
        els.map((el) => {
          const r = el.getBoundingClientRect();
          const range = document.createRange();
          range.selectNodeContents(el);
          return {
            height: r.height,
            text: range.getBoundingClientRect().left,
            font: getComputedStyle(el).fontFamily,
          };
        }),
      );
      const { margin } = band(width);
      console.info(
        `P1 sheet rows ${width} ${theme}: ${rows.length} rows, text at ${rows.map((r) => r.text.toFixed(1)).join(", ")}`,
      );
      expect(rows.length).toBe(LINKS.length);
      for (const r of rows) {
        expect(r.height).toBeCloseTo(56, 0);
        expect(Math.abs(r.text - margin)).toBeLessThanOrEqual(1);
        expect(r.font).toMatch(/Space Grotesk|ln-display|space/i);
      }
      const cta = sheet.getByRole("link", { name: "Get the App" }).last();
      const ctaBox = await cta.boundingBox();
      expect(Math.abs(ctaBox!.x - margin)).toBeLessThanOrEqual(1);
      expect(
        Math.abs(ctaBox!.width - (view.width - 2 * margin)),
      ).toBeLessThanOrEqual(1);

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
      expect(await page.evaluate(backdrops)).toEqual(["nav[Home]"]);

      // Escape closes it and returns focus to Menu; the page scrolls again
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
