// P1 Nav (spec C85 §2 P1): in the edition the server was built for, on the
// desktop in Light, the bar is 64 tall, with the wordmark and the last control
// on the container's edges, the text links showing; every rule prints what it
// read and fails when it reads nothing.
import { expect, test } from "@playwright/test";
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

/** The widths where the bar shows Menu: under 834, and in the open-source edition up to 1279. */
const menuAt = (width: number) =>
  width < (EDITION === "open-source" ? 1280 : 834);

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

const BAR_WIDTHS = [1440] as const;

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

      // one backdrop filter, on the bar scrolled over the hero; past the
      // hero the bar is the page's ground with none (D100); no progress element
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
        `P1 backdrop ${width} ${theme}: at the top ${atTop.length}, over the hero ${scrolled.join(", ")}, past it ${past.length}`,
      );
      expect(atTop).toEqual([]);
      expect(scrolled).toEqual(["nav[Home]"]);
      expect(past).toEqual([]);
      expect(
        await page
          .locator(".ln-progress, [data-progress], [data-scroll-progress]")
          .count(),
        "no progress element",
      ).toBe(0);
      await context.close();
    });
