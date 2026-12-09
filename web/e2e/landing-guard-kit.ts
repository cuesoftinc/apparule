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
  // G4: the Fashion Weeks stage and its still.
  "g4.stage.fashion-weeks": "P7",
  "g4.fashion-weeks.still": "P7",
  "g4.fashion-weeks.gallery-without-motion": "P7",
  // See It First: the runway scene draws its own venue until candidate B's
  // walk replaces it on the page ground.
  "scenes.clear.runway": "P5b",
  // See It First D4: the finished body scene's figure boxes come from A3's
  // bounding-box file, rendered with candidate B's scene.
  "scenes.d4": "P5b",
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
  // single: 340, or what the viewport under the 64 px nav holds with the
  // frame's 56 px control row and 16 px above and below (frame 411 by 869)
  return size === "single"
    ? Math.min(340, ((height - 64 - 56 - 32) * 411) / 869)
    : 300;
}

/**
 * The length budget (§1.11, L74), px of the commercial edition: the heights
 * measured on the merged redesign (9 Dec 2026, check/redesign-web: Fashion
 * Weeks at 30svh per event, decision 2, and the hero one screen tall, C106),
 * against the spec's estimates of 22,050, 24,480 and 23,840. G5 fails on more
 * than 5% over. The open-source edition's lock adds the chapter's measured
 * height (Developers to the end of the Final call): the open-source page less
 * the commercial one, with the architecture map under the code card at every
 * width.
 */
export const LENGTH_BUDGET = {
  locked: true,
  commercial: { 1440: 22489, 834: 23792, 393: 23670 } as Record<number, number>,
  // measured on the merged page: the open-source page less the commercial one
  openSourceChapter: { 1440: 4728, 834: 4913, 393: 5413 } as Record<
    number,
    number
  >,
  tolerance: 0.05,
};

/** The sticky and pinned tracks (§1.11, P4, P5, P7): height in svh at a viewport width; a scene track is 170svh less the nav (its stage plus 70svh of scrub). */
export const TRACKS: Record<
  string,
  (width: number, events: number) => number | null
> = {
  "how-it-works": (w) => (w >= 1180 ? 5 * 55 : w >= 744 ? 5 * 50 : null),
  "scene-garment": () => 170,
  "scene-body": () => 170,
  "scene-runway": () => 170,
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
