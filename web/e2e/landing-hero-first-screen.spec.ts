// The landing hero is the whole first screen (owner, 8 Dec 2026, C106): it
// starts at y=0 under the floating nav, is one window tall (taller only when
// its content is), nothing of the next section shows under it, the nav is
// clear over it at the top, and the hero's text starts below the nav.
import { expect, test, type Browser } from "@playwright/test";
import {
  HIDE_BADGE,
  IPAD_UA,
  IPHONE_UA,
  motionOff,
  viewOptions,
  type ViewSpec,
} from "./slideshow-helpers";

const VIEWS: (ViewSpec & { name: string })[] = [
  {
    name: "phone 390x844",
    width: 390,
    height: 844,
    touch: true,
    userAgent: IPHONE_UA,
  },
  {
    name: "iPad 744x1133",
    width: 744,
    height: 1133,
    touch: true,
    userAgent: IPAD_UA,
  },
  {
    name: "iPad 834x1194",
    width: 834,
    height: 1194,
    touch: true,
    userAgent: IPAD_UA,
  },
  { name: "laptop 1024x768", width: 1024, height: 768, touch: false },
  { name: "window 1190x773", width: 1190, height: 773, touch: false },
  { name: "laptop 1280x720", width: 1280, height: 720, touch: false },
  { name: "desktop 1440x900", width: 1440, height: 900, touch: false },
  { name: "desktop 1920x1080", width: 1920, height: 1080, touch: false },
  { name: "tall 1440x1400", width: 1440, height: 1400, touch: false },
];
const THEMES = ["light", "dark"] as const;
const NAV = "nav[aria-label='Home']";

async function openLanding(
  browser: Browser,
  baseURL: string | undefined,
  view: ViewSpec,
  theme: (typeof THEMES)[number],
) {
  const context = await browser.newContext(
    viewOptions(baseURL, view, { colorScheme: theme }),
  );
  await motionOff(context);
  await context.addInitScript((t) => {
    try {
      localStorage.setItem("apparule.theme", t);
    } catch {
      // storage blocked: the colour scheme still applies
    }
  }, theme);
  const page = await context.newPage();
  await page.goto("/");
  await page.addStyleTag({ content: HIDE_BADGE });
  await page.locator("#top").waitFor();
  await page.evaluate(() => document.fonts.ready);
  return { context, page };
}

/** The alpha of a computed CSS colour (rgb, rgba, oklab, color()). */
function alpha(colour: string): number {
  if (colour === "transparent") return 0;
  const m = colour.match(/^[a-z-]+\(([^)]+)\)$/);
  if (!m) return Number.NaN;
  const slash = m[1].split("/");
  if (slash.length === 2) return parseFloat(slash[1]);
  const parts = m[1].split(",").map((p) => p.trim());
  return parts.length === 4 ? parseFloat(parts[3]) : 1;
}

for (const view of VIEWS) {
  test(`${view.name}: the hero is the first screen, under the floating nav, in Light and Dark`, async ({
    browser,
    baseURL,
  }) => {
    let read = 0;
    for (const theme of THEMES) {
      const { context, page } = await openLanding(
        browser,
        baseURL,
        view,
        theme,
      );
      const m = await page.evaluate((navSel) => {
        const hero = document.getElementById("top")!;
        const nav = document.querySelector(navSel) as HTMLElement;
        const next = hero.nextElementSibling as HTMLElement | null;
        const h = hero.getBoundingClientRect();
        const n = nav.getBoundingClientRect();
        const cs = getComputedStyle(hero);
        const container = [...hero.children].find(
          (c) => getComputedStyle(c).position !== "absolute",
        ) as HTMLElement;
        const natural =
          parseFloat(cs.paddingTop) +
          parseFloat(cs.paddingBottom) +
          container.getBoundingClientRect().height;
        const firstText = hero
          .querySelector("p, h1, h2")!
          .getBoundingClientRect();
        const hit = document.elementFromPoint(
          n.left + n.width / 2,
          n.top + n.height / 2,
        );
        // the nav's own parts never overlap or spill out of it
        const parts = [
          ...nav.querySelectorAll<HTMLElement>(
            ":scope > div > a, :scope > div > ul > li",
          ),
        ]
          .filter((el) => el.getClientRects().length > 0)
          .map((el) => el.getBoundingClientRect())
          .sort((a, b) => a.left - b.left);
        let navOverlaps = 0;
        for (let i = 1; i < parts.length; i++) {
          if (parts[i].left < parts[i - 1].right - 0.5) navOverlaps++;
        }
        const inner = nav.firstElementChild as HTMLElement;
        return {
          innerHeight: window.innerHeight,
          heroTop: h.top,
          heroBottom: h.bottom,
          heroLeft: h.left,
          heroRight: h.right,
          natural,
          nextTop: next ? next.getBoundingClientRect().top : null,
          nav: { top: n.top, bottom: n.bottom, left: n.left, right: n.right },
          navBg: getComputedStyle(nav).backgroundColor,
          navOver: nav.dataset.over,
          navHit: !!hit && nav.contains(hit),
          firstTextTop: firstText.top,
          navParts: parts.length,
          navOverlaps,
          navSpill: inner.scrollWidth - inner.clientWidth,
          docWidth: document.documentElement.scrollWidth,
          winWidth: window.innerWidth,
        };
      }, NAV);
      const at = `${view.name} ${theme}`;
      const H = m.innerHeight;
      expect(H, `${at}: window height`).toBe(view.height);
      expect(
        Math.abs(m.heroTop),
        `${at}: the hero starts at y=0`,
      ).toBeLessThanOrEqual(0.5);
      expect(
        m.heroBottom,
        `${at}: the hero reaches the window bottom`,
      ).toBeGreaterThanOrEqual(H - 0.5);
      if (m.natural <= H) {
        expect(
          Math.abs(m.heroBottom - H),
          `${at}: the content fits, so the hero is exactly one screen`,
        ).toBeLessThanOrEqual(1);
      } else {
        expect(
          Math.abs(m.heroBottom - m.natural),
          `${at}: taller content grows the hero to fit it`,
        ).toBeLessThanOrEqual(1);
      }
      expect(m.nextTop, `${at}: a section follows the hero`).not.toBeNull();
      expect(
        m.nextTop!,
        `${at}: no strip of the next section`,
      ).toBeGreaterThanOrEqual(H - 0.5);
      expect(
        m.nav.top,
        `${at}: the nav sits over the hero`,
      ).toBeGreaterThanOrEqual(m.heroTop - 0.5);
      expect(
        m.nav.bottom,
        `${at}: the nav sits over the hero`,
      ).toBeLessThanOrEqual(m.heroBottom + 0.5);
      expect(
        m.nav.left,
        `${at}: the nav sits over the hero`,
      ).toBeGreaterThanOrEqual(m.heroLeft - 0.5);
      expect(
        m.nav.right,
        `${at}: the nav sits over the hero`,
      ).toBeLessThanOrEqual(m.heroRight + 0.5);
      expect(m.navHit, `${at}: the nav is on top of the hero`).toBe(true);
      expect(m.navOver, `${at}: the nav knows the hero is under it`).toBe(
        "hero",
      );
      expect(
        alpha(m.navBg),
        `${at}: the nav is clear at the top (${m.navBg})`,
      ).toBe(0);
      expect(
        m.firstTextTop,
        `${at}: the hero's first text starts below the nav`,
      ).toBeGreaterThanOrEqual(m.nav.bottom);
      expect(
        m.navParts,
        `${at}: the nav's parts were read`,
      ).toBeGreaterThanOrEqual(2);
      expect(m.navOverlaps, `${at}: the nav's parts do not overlap`).toBe(0);
      expect(
        m.navSpill,
        `${at}: the nav's row fits its width`,
      ).toBeLessThanOrEqual(0);
      expect(m.docWidth, `${at}: no horizontal overflow`).toBe(m.winWidth);
      read += 1;
      await context.close();
    }
    console.log(
      `hero-first-screen ${view.name}: ${read} of ${THEMES.length} themes read`,
    );
    expect(read, "every theme was measured").toBe(THEMES.length);
  });
}

test("1440x900: scrolled over the hero the nav is the surface at 85% over a blur, past it the surface and a hairline", async ({
  browser,
  baseURL,
}) => {
  let read = 0;
  for (const theme of THEMES) {
    const { context, page } = await openLanding(
      browser,
      baseURL,
      { width: 1440, height: 900, touch: false },
      theme,
    );
    const nav = page.locator(NAV);
    await page.evaluate(() => window.scrollTo(0, 320));
    await expect(nav).toHaveAttribute("data-state", "scrolled");
    await expect(nav).toHaveAttribute("data-over", "hero");
    await page.waitForTimeout(350);
    const veil = await nav.evaluate((el) => {
      const cs = getComputedStyle(el);
      return {
        bg: cs.backgroundColor,
        filter:
          cs.backdropFilter || cs.getPropertyValue("-webkit-backdrop-filter"),
      };
    });
    expect(
      alpha(veil.bg),
      `${theme}: the veil is 85% (${veil.bg})`,
    ).toBeCloseTo(0.85, 2);
    expect(veil.filter, `${theme}: the veil blurs what is under it`).toContain(
      "blur",
    );
    await page.evaluate(() => {
      const hero = document.getElementById("top")!;
      window.scrollTo(
        0,
        hero.getBoundingClientRect().bottom + window.scrollY + 200,
      );
    });
    await expect(nav).toHaveAttribute("data-over", "page");
    await page.waitForTimeout(350);
    const past = await nav.evaluate((el) => {
      const cs = getComputedStyle(el);
      return { bg: cs.backgroundColor, line: cs.borderBottomColor };
    });
    expect(
      alpha(past.bg),
      `${theme}: past the hero the bar is the surface (${past.bg})`,
    ).toBe(1);
    expect(
      alpha(past.line),
      `${theme}: past the hero the bar carries its hairline`,
    ).toBe(1);
    read += 1;
    await context.close();
  }
  console.log(
    `hero-first-screen scrolled 1440x900: ${read} of ${THEMES.length} themes read`,
  );
  expect(read).toBe(THEMES.length);
});
