// The landing hero is the whole first screen (owner, 8 Dec 2026, C106): it
// starts at y=0 under the floating nav, is one window tall whenever its
// content with its breathing room fits the room under the nav (taller only when
// it does not), nothing of the next section shows under it, the nav is clear
// over it at the top, its row fits the window, and the hero's text starts below
// the nav. Each size runs with motion off, with motion on, and the large ones
// again at 200% text (the browser's default font size at 32 px). The hero's
// height is CSS alone: the server HTML and the hydrated page give it the same
// height.
import { expect, test, type Browser } from "@playwright/test";
import {
  HIDE_BADGE,
  IPAD_UA,
  IPHONE_UA,
  motionOff,
  viewOptions,
  type ViewSpec,
} from "./slideshow-helpers";

type View = ViewSpec & { name: string };
const phone = (name: string, width: number, height: number): View => ({
  name,
  width,
  height,
  touch: true,
  userAgent: IPHONE_UA,
});
const ipad = (name: string, width: number, height: number): View => ({
  name,
  width,
  height,
  touch: true,
  userAgent: IPAD_UA,
});
const desk = (name: string, width: number, height: number): View => ({
  name,
  width,
  height,
  touch: false,
});
const VIEWS: View[] = [
  phone("phone 390x844", 390, 844),
  ipad("iPad 744x1133", 744, 1133),
  ipad("iPad 820x1180", 820, 1180),
  ipad("iPad 834x1194", 834, 1194),
  desk("laptop 1024x768", 1024, 768),
  desk("window 1190x773", 1190, 773),
  desk("laptop 1280x720", 1280, 720),
  desk("desktop 1440x900", 1440, 900),
  desk("desktop 1920x1080", 1920, 1080),
  desk("tall 1440x1400", 1440, 1400),
];
const LARGE_TEXT_VIEWS: View[] = [
  phone("phone 360x640", 360, 640),
  phone("phone 390x844", 390, 844),
  phone("phone landscape 844x390", 844, 390),
  desk("window 1190x773", 1190, 773),
  desk("laptop 1280x720", 1280, 720),
  desk("laptop 1366x600", 1366, 600),
  desk("desktop 1440x900", 1440, 900),
  desk("wide 2560x1440", 2560, 1440),
];
const THEMES = ["light", "dark"] as const;
type Mode = "motion off" | "motion on" | "200% text";
const NAV = "nav[aria-label='Home']";

async function openLanding(
  browser: Browser,
  baseURL: string | undefined,
  view: ViewSpec,
  theme: (typeof THEMES)[number],
  mode: Mode = "motion off",
) {
  const context = await browser.newContext(
    viewOptions(baseURL, view, { colorScheme: theme }),
  );
  if (mode !== "motion on") await motionOff(context);
  await context.addInitScript((t) => {
    try {
      localStorage.setItem("apparule.theme", t);
    } catch {
      // storage blocked: the colour scheme still applies
    }
  }, theme);
  const page = await context.newPage();
  if (mode === "200% text") {
    const cdp = await context.newCDPSession(page);
    await cdp.send("Page.enable");
    await cdp.send("Page.setFontSizes", {
      fontSizes: { standard: 32, fixed: 26 },
    });
  }
  await page.goto("/");
  await page.addStyleTag({ content: HIDE_BADGE });
  await page.locator(".landing[data-motion]").waitFor({ state: "attached" });
  await page.evaluate(() => document.fonts.ready);
  if (mode === "motion on") {
    // the load reveals run once; looping and scroll-linked effects are left out
    await page.waitForFunction(
      () =>
        document
          .getAnimations()
          .every(
            (a) =>
              a.playState !== "running" ||
              !(a.timeline instanceof DocumentTimeline) ||
              a.effect?.getTiming().iterations === Infinity,
          ),
      undefined,
      { timeout: 10_000 },
    );
    await page.waitForTimeout(300);
  }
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

// The breathing room above and below the hero's content: the --ap-space-24
// spacing token at every width (read from the page, the token the hero's
// padding uses).
const ROOM_TOKEN = "--ap-space-24";
const roomPx = (_width: number, _rootPx: number, tokenPx: number) => tokenPx;

async function measureFirstScreen(
  browser: Browser,
  baseURL: string | undefined,
  view: View,
  mode: Mode,
) {
  let read = 0;
  for (const theme of THEMES) {
    const { context, page } = await openLanding(
      browser,
      baseURL,
      view,
      theme,
      mode,
    );
    const m = await page.evaluate((navSel) => {
      const hero = document.getElementById("top")!;
      const nav = document.querySelector(navSel) as HTMLElement;
      const next = hero.nextElementSibling as HTMLElement | null;
      const h = hero.getBoundingClientRect();
      const n = nav.getBoundingClientRect();
      const grid = hero.querySelector("[data-grid='hero']")!.parentElement!;
      const c = grid.getBoundingClientRect();
      const firstText = hero
        .querySelector("p, h1, h2")!
        .getBoundingClientRect();
      const hit = document.elementFromPoint(
        n.left + n.width / 2,
        n.top + n.height / 2,
      );
      // the nav's own parts never overlap, wrap or spill out of it or the window
      const parts = [
        ...nav.querySelectorAll<HTMLElement>(
          ":scope > div > a, :scope > div > ul > li, :scope > div > div > *",
        ),
      ]
        .filter((el) => el.getClientRects().length > 0)
        .map((el) => el.getBoundingClientRect())
        .sort((a, b) => a.left - b.left);
      let navOverlaps = 0;
      for (let i = 1; i < parts.length; i++) {
        if (parts[i].left < parts[i - 1].right - 0.5) navOverlaps++;
      }
      const navOut = parts.filter(
        (r) =>
          r.left < -0.5 ||
          r.right > window.innerWidth + 0.5 ||
          r.top < n.top - 0.5 ||
          r.bottom > n.bottom + 0.5,
      ).length;
      const wrapped = [
        ...nav.querySelectorAll<HTMLElement>(":scope > div > ul a"),
      ].filter(
        (a) =>
          a.getClientRects().length > 0 &&
          a.getBoundingClientRect().height >
            parseFloat(getComputedStyle(a).lineHeight) +
              parseFloat(getComputedStyle(a).paddingTop) +
              parseFloat(getComputedStyle(a).paddingBottom) +
              0.5,
      ).length;
      const inner = nav.firstElementChild as HTMLElement;
      return {
        innerHeight: window.innerHeight,
        rootPx: parseFloat(getComputedStyle(document.documentElement).fontSize),
        heroTop: h.top,
        heroBottom: h.bottom,
        heroLeft: h.left,
        heroRight: h.right,
        contentTop: c.top,
        contentBottom: c.bottom,
        nextTop: next ? next.getBoundingClientRect().top : null,
        nav: { top: n.top, bottom: n.bottom, left: n.left, right: n.right },
        navBg: getComputedStyle(nav).backgroundColor,
        navOver: nav.dataset.over,
        navHit: !!hit && nav.contains(hit),
        firstTextTop: firstText.top,
        navParts: parts.length,
        navOverlaps,
        navOut,
        wrapped,
        navSpill: inner.scrollWidth - inner.clientWidth,
        docWidth: document.documentElement.scrollWidth,
        winWidth: window.innerWidth,
      };
    }, NAV);
    const tokenPx = await page.evaluate(
      (token) =>
        parseFloat(
          getComputedStyle(document.getElementById("top")!).getPropertyValue(
            token,
          ),
        ),
      ROOM_TOKEN,
    );
    const at = `${mode} ${view.name} ${theme}`;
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
    // Read from the content's own box, never the hero's padding: a hero kept
    // taller by padding alone fails here.
    expect(tokenPx, `${at}: ${ROOM_TOKEN} was read`).toBeGreaterThan(0);
    const room = roomPx(view.width, m.rootPx, tokenPx);
    const contentH = m.contentBottom - m.contentTop;
    const above = m.contentTop - m.nav.bottom;
    const below = m.heroBottom - m.contentBottom;
    if (m.nav.bottom + room + contentH + room <= H + 0.5) {
      expect(
        Math.abs(m.heroBottom - H),
        `${at}: the ${Math.round(contentH)} px of content with ${room} px of breathing room above and below fit the ${Math.round(H - m.nav.bottom)} px under the nav, so the hero's bottom is the window bottom`,
      ).toBeLessThanOrEqual(1);
      expect(
        Math.abs(above - below),
        `${at}: the content is centred under the nav (${Math.round(above)} above, ${Math.round(below)} below)`,
      ).toBeLessThanOrEqual(1);
    } else {
      expect(
        Math.abs(above - room),
        `${at}: taller content starts its breathing room under the nav (${Math.round(above)} px)`,
      ).toBeLessThanOrEqual(1);
      expect(
        Math.abs(below - room),
        `${at}: taller content grows the hero by its breathing room only (${Math.round(below)} px below)`,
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
    expect(m.navOver, `${at}: the nav knows the hero is under it`).toBe("hero");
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
      m.navOut,
      `${at}: every nav part lies inside the bar and the window`,
    ).toBe(0);
    expect(m.wrapped, `${at}: no nav link wraps`).toBe(0);
    expect(
      m.navSpill,
      `${at}: the nav's row fits its width`,
    ).toBeLessThanOrEqual(0);
    expect(m.docWidth, `${at}: no horizontal overflow`).toBe(m.winWidth);
    read += 1;
    await context.close();
  }
  console.log(
    `hero-first-screen ${mode} ${view.name}: ${read} of ${THEMES.length} themes read`,
  );
  expect(read, "every theme was measured").toBe(THEMES.length);
}

for (const mode of ["motion off", "motion on"] as const) {
  for (const view of VIEWS) {
    test(`${mode}, ${view.name}: the hero is the first screen, under the floating nav, in Light and Dark`, async ({
      browser,
      baseURL,
    }) => {
      await measureFirstScreen(browser, baseURL, view, mode);
    });
  }
}

for (const view of LARGE_TEXT_VIEWS) {
  test(`200% text, ${view.name}: the hero grows to its content and the nav row fits, in Light and Dark`, async ({
    browser,
    baseURL,
  }) => {
    await measureFirstScreen(browser, baseURL, view, "200% text");
  });
}

const HYDRATION_VIEWS: View[] = [
  ipad("iPad 744x1133", 744, 1133),
  ipad("iPad 820x1180", 820, 1180),
  desk("laptop 1280x720", 1280, 720),
];

for (const view of HYDRATION_VIEWS) {
  test(`${view.name}: the hero has the same height before and after hydration`, async ({
    browser,
    baseURL,
  }) => {
    const heroBox = () => {
      const hero = document.getElementById("top")!.getBoundingClientRect();
      return { top: hero.top + window.scrollY, height: hero.height };
    };
    const off = await browser.newContext({
      ...viewOptions(baseURL, view),
      javaScriptEnabled: false,
    });
    const serverPage = await off.newPage();
    await serverPage.goto("/", { waitUntil: "load" });
    await serverPage.evaluate(() => document.fonts.ready);
    await serverPage.waitForTimeout(500);
    const server = await serverPage.evaluate(heroBox);
    await off.close();

    const on = await browser.newContext(viewOptions(baseURL, view));
    const page = await on.newPage();
    await page.goto("/", { waitUntil: "load" });
    await page.addStyleTag({ content: HIDE_BADGE });
    await page.locator(".landing[data-motion]").waitFor({ state: "attached" });
    await page.evaluate(() => document.fonts.ready);
    await page.waitForTimeout(1500);
    const hydrated = await page.evaluate(heroBox);
    await on.close();

    console.log(
      `hero-first-screen hydration ${view.name}: ${server.height.toFixed(2)} px server, ${hydrated.height.toFixed(2)} px hydrated, window ${view.height}`,
    );
    expect(
      server.height,
      `${view.name}: the server hero was read`,
    ).toBeGreaterThan(0);
    expect(
      Math.abs(hydrated.top - server.top),
      `${view.name}: the hero starts where the server HTML put it`,
    ).toBeLessThanOrEqual(0.5);
    expect(
      Math.abs(hydrated.height - server.height),
      `${view.name}: the hero keeps its server height (${server.height.toFixed(2)} -> ${hydrated.height.toFixed(2)})`,
    ).toBeLessThanOrEqual(0.5);
  });
}

test("1440x900: scrolled, over the hero and past it, the nav is the floating glass: the ground at 80% over a blur and a saturation lift, a hairline at its foot", async ({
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
      `${theme}: the veil is 80% (${veil.bg})`,
    ).toBeCloseTo(0.8, 2);
    expect(veil.filter, `${theme}: the veil blurs what is under it`).toContain(
      "blur",
    );
    expect(
      veil.filter,
      `${theme}: the veil lifts the saturation of what is under it`,
    ).toContain("saturate");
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
      return {
        bg: cs.backgroundColor,
        line: cs.borderBottomColor,
        filter:
          cs.backdropFilter || cs.getPropertyValue("-webkit-backdrop-filter"),
      };
    });
    expect(
      alpha(past.bg),
      `${theme}: past the hero the bar is still glass (${past.bg})`,
    ).toBeCloseTo(0.8, 2);
    expect(
      past.filter,
      `${theme}: past the hero the bar still blurs what is under it`,
    ).toContain("blur");
    expect(
      alpha(past.line),
      `${theme}: past the hero the bar carries its hairline`,
    ).toBeGreaterThan(0);
    read += 1;
    await context.close();
  }
  console.log(
    `hero-first-screen scrolled 1440x900: ${read} of ${THEMES.length} themes read`,
  );
  expect(read).toBe(THEMES.length);
});
