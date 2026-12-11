// Shared by the landing's browser guards (G3 geometry, G4 fallbacks, G5
// lengths, P1 nav, P11 open-source chapter): the views they open, the band
// values they hold the page to, and the page opener.
import type { Browser, BrowserContext, Page } from "@playwright/test";
import { IPAD_UA, IPHONE_UA } from "./slideshow-helpers";

/** The edition the served build was made for (NEXT_PUBLIC_EDITION is build-time). */
export const EDITION =
  process.env.NEXT_PUBLIC_EDITION === "open-source"
    ? "open-source"
    : "commercial";

export const THEMES = ["light", "dark"] as const;
export type Theme = (typeof THEMES)[number];

export interface View {
  name: string;
  width: number;
  height: number;
  touch: boolean;
  userAgent?: string;
}

/** The spec's order of looks (§0.2): iPad portrait first, then 744, 1440, 1180 and 393. */
export const VIEWS: Record<number, View> = {
  834: {
    name: "iPad 834",
    width: 834,
    height: 1112,
    touch: true,
    userAgent: IPAD_UA,
  },
  744: {
    name: "iPad 744",
    width: 744,
    height: 1133,
    touch: true,
    userAgent: IPAD_UA,
  },
  1440: { name: "desktop 1440", width: 1440, height: 900, touch: false },
  1180: { name: "desktop 1180", width: 1180, height: 820, touch: false },
  393: {
    name: "iPhone 393",
    width: 393,
    height: 852,
    touch: true,
    userAgent: IPHONE_UA,
  },
};

/** The band of a viewport width (§1.1). */
export function band(width: number) {
  if (width < 744) return { cols: 4, gutter: 16, margin: 16 };
  if (width < 1180) return { cols: 8, gutter: 20, margin: 40 };
  return { cols: 12, gutter: 24, margin: 40 };
}

/**
 * The side margin of the content column on the page's own sections: the
 * Container's gutter, 16 px on phones and 32 px from 744 (parts.tsx). The nav
 * sheet's rows sit on the band margin instead (`band().margin`, 40 from 744).
 */
export function containerMargin(width: number): number {
  return width < 744 ? 16 : 32;
}

export async function newView(
  browser: Browser,
  view: View,
  theme: Theme,
  options: {
    reducedMotion?: "reduce" | "no-preference";
    motionOff?: boolean;
  } = {},
): Promise<{ context: BrowserContext; page: Page }> {
  const context = await browser.newContext({
    viewport: { width: view.width, height: view.height },
    deviceScaleFactor: 1,
    hasTouch: view.touch,
    isMobile: view.touch,
    userAgent: view.userAgent,
    reducedMotion: options.reducedMotion ?? "no-preference",
  });
  await context.addInitScript((t) => {
    try {
      localStorage.setItem("apparule.theme", t);
    } catch {
      // storage refused: the system theme stays
    }
  }, theme);
  if (options.motionOff)
    await context.addInitScript(() => {
      const off = () =>
        document.documentElement?.setAttribute("data-ln-motion", "off");
      off();
      new MutationObserver(off).observe(document, { childList: true });
    });
  const page = await context.newPage();
  return { context, page };
}

/** Opens the landing and waits until it has hydrated: the page has set its motion mode, so every part has measured itself. */
export async function openLanding(page: Page) {
  await page.goto("/", { waitUntil: "load" });
  await page.evaluate(() => document.fonts.ready);
  await page.locator(".landing[data-motion]").waitFor({ state: "attached" });
  await page.evaluate(
    () => new Promise((done) => requestAnimationFrame(() => done(null))),
  );
}

/**
 * Scroll positions in half-viewport steps from the top to the end of the page, and an eighth of a viewport apart through the pinned
 * Fashion Weeks track, where each show is reachable for about a fifth of a viewport of scroll.
 */
export async function stops(page: Page): Promise<number[]> {
  const { total, view, track } = await page.evaluate(() => {
    const el = document.querySelector('[data-track="fashion-weeks"]');
    const box = el?.getBoundingClientRect();
    return {
      total: document.documentElement.scrollHeight,
      view: window.innerHeight,
      track: box ? { top: box.top + window.scrollY, height: box.height } : null,
    };
  });
  const out = new Set<number>();
  for (let y = 0; y < total - view; y += Math.round(view / 2)) out.add(y);
  out.add(total - view);
  if (track) {
    const end = Math.min(track.top + track.height, total - view);
    for (let y = Math.max(track.top, 0); y < end; y += Math.round(view / 8))
      out.add(Math.round(y));
  }
  return [...out].sort((a, b) => a - b);
}
