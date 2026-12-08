// Shared by the landing's browser guards G2 to G5 (spec C85 §1.9): the views
// they open, the band values they hold the page to, the length budget, and
// the PENDING list: the checks a section's piece switches on when it lands.
// A piece adds itself to the guards by deleting its lines from PENDING (and,
// for G5, by giving its track its `data-track` id); a guard prints what is
// still pending on every run, so nothing is skipped silently.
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

export const PENDING: Record<string, string> = {
  // G2: the Fashion Weeks slideshow's mirror, meter bar and floor shadows
  // scale and blur by design until the 3D runway replaces it.
  "g2.transforms.fashion-weeks": "P7",
  // G3: no row of like cards with pictures (`[data-row]` items holding a
  // `[data-photo]`) is marked yet: the Marketplace tiles are the first.
  "g3.photoRows": "P3",
  // G4: the Fashion Weeks stage and its still.
  "g4.stage.fashion-weeks": "P7",
  "g4.fashion-weeks.still": "P7",
  "g4.fashion-weeks.gallery-without-motion": "P7",
  // G5: the sticky and pinned tracks, and the locked length (P10 measures it).
  "g5.track.how-it-works": "P4",
  "g5.track.fashion-weeks": "P7",
  "g5.length.locked": "P10",
  // See It First: the runway scene draws its own venue until candidate B's
  // walk replaces it on the page ground.
  "scenes.clear.runway": "P5b",
  // See It First at 1180 × 820: "A Runway Walk" and its one sentence fill
  // 27% of the 660 px canvas, under the 30% of P5's check: the chapter role
  // scales to 48 px at 1180 (§1.3), so the title holds one line. Closes with
  // owner copy or a chapter size that does not drop below 56 (C88).
  "scenes.text-share.1180.scene-runway": "owner",
  // G5: the hero headline is the largest paint once the hero drops its cards.
  "g5.lcp-h1": "P2",
};

export function pending(id: string): boolean {
  return id in PENDING;
}

/**
 * Every rule of a guard reads at least one item (§1.9): the rules that read
 * none and are not PENDING, as findings. A PENDING rule that reads items is
 * named too, so its line is deleted when its piece lands.
 */
export function floors(
  prefix: string,
  counts: Record<string, number>,
): { empty: string[]; stale: string[] } {
  const empty: string[] = [];
  const stale: string[] = [];
  for (const [rule, n] of Object.entries(counts)) {
    const id = `${prefix}.${rule}`;
    if (n === 0 && !pending(id)) empty.push(`${id} read 0 items`);
    if (n > 0 && pending(id))
      stale.push(`${id} reads ${n} items: delete its PENDING line`);
  }
  return { empty, stale };
}

/** One line naming what a guard still leaves to later pieces. */
export function pendingLine(prefix: string): string {
  const left = Object.entries(PENDING).filter(([id]) => id.startsWith(prefix));
  return left.length === 0
    ? `${prefix}: nothing pending`
    : `${prefix}: pending ${left.map(([id, piece]) => `${id} (${piece})`).join(", ")}`;
}

/** The band of a viewport width (§1.1). */
export function band(width: number) {
  if (width < 744) return { cols: 4, gutter: 16, margin: 16 };
  if (width < 1180) return { cols: 8, gutter: 20, margin: 40 };
  return { cols: 12, gutter: 24, margin: 40 };
}

/** The narrowest a device may be in its band (§1.7). */
export function deviceMin(
  size: "single" | "pair",
  width: number,
  height: number,
): number {
  if (width < 744) return 260;
  if (width < 1180) return size === "single" ? 300 : 280;
  return size === "single" ? Math.min(340, (height - 112) / 2.1) : 300;
}

/**
 * The length budget (§1.11), px of the commercial edition. These are the
 * spec's design estimates; P10 replaces them with the measured heights and
 * sets `locked`, from when G5 fails on more than 5% over. The open-source
 * edition's lock adds the chapter's height measured when P11 lands.
 */
export const LENGTH_BUDGET = {
  locked: false,
  commercial: { 1440: 22050, 834: 24480, 393: 23840 } as Record<number, number>,
  openSourceChapter: { 1440: 3800 } as Record<number, number>,
  tolerance: 0.05,
};

/** The sticky and pinned tracks (§1.11, P4, P5, P7): height in svh at a viewport width. */
export const TRACKS: Record<
  string,
  (width: number, events: number) => number | null
> = {
  "how-it-works": (w) => (w >= 1180 ? 5 * 55 : w >= 744 ? 5 * 50 : null),
  "scene-garment": (w) => (w >= 744 ? 130 : 120),
  "scene-body": (w) => (w >= 744 ? 130 : 120),
  "scene-runway": (w) => (w >= 744 ? 130 : 120),
  "fashion-weeks": (_w, n) => n * 30 + 60,
};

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

/** Scroll positions in half-viewport steps from the top to the end of the page. */
export async function stops(page: Page): Promise<number[]> {
  const { total, view } = await page.evaluate(() => ({
    total: document.documentElement.scrollHeight,
    view: window.innerHeight,
  }));
  const out: number[] = [];
  for (let y = 0; y < total - view; y += Math.round(view / 2)) out.push(y);
  out.push(total - view);
  return out;
}
