// Shared by the slideshow's rendered specs: the five widths, a page opened on the pinned stage, scrolling to a point of the slideshow, and raw pixels of a clip.
import type {
  Browser,
  BrowserContext,
  BrowserContextOptions,
  Page,
} from "@playwright/test";
import sharp from "sharp";

// The landing's motion layer hides and moves things until they scroll in; geometry specs measure the page at rest.
export async function motionOff(target: Page | BrowserContext) {
  await target.addInitScript(() => {
    const off = () =>
      document.documentElement?.setAttribute("data-ln-motion", "off");
    off();
    new MutationObserver(off).observe(document, { childList: true });
  });
}

// The landing's scroll scenes draw with three.js; headless Chromium on a runner has no GPU and renders them in software, which starves a spec that only walks or measures the page. These specs run with no WebGL, so each scene shows its "cannot draw" state, which takes the same space as the drawn one.
export async function noWebGL(target: Page | BrowserContext) {
  await target.addInitScript(() => {
    const getContext = HTMLCanvasElement.prototype.getContext;
    HTMLCanvasElement.prototype.getContext = function (
      this: HTMLCanvasElement,
      kind: string,
      ...rest: unknown[]
    ) {
      if (/webgl/i.test(kind)) return null;
      return (getContext as (...args: unknown[]) => unknown).call(
        this,
        kind,
        ...rest,
      );
    } as typeof getContext;
  });
}

export const IPHONE_UA =
  "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1";
export const IPAD_UA =
  "Mozilla/5.0 (iPad; CPU OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1";

// Touch views carry touch emulation and the device's user agent, in every engine: coarse-pointer and tablet-range rules fire only then.
export const WIDTHS = [
  {
    name: "phone 390",
    width: 390,
    height: 844,
    touch: true,
    userAgent: IPHONE_UA,
  },
  {
    name: "iPad 744",
    width: 744,
    height: 1133,
    touch: true,
    userAgent: IPAD_UA,
  },
  {
    name: "iPad 834",
    width: 834,
    height: 1194,
    touch: true,
    userAgent: IPAD_UA,
  },
  {
    name: "iPad Pro 1024",
    width: 1024,
    height: 1366,
    touch: true,
    userAgent: IPAD_UA,
  },
  // a laptop at 1024 wide: the stage is short, so the picture crops differently under the caption and the walker stands near the progress pill
  {
    name: "laptop 1024",
    width: 1024,
    height: 768,
    touch: false,
    userAgent: undefined,
  },
  {
    name: "desktop 1440",
    width: 1440,
    height: 900,
    touch: false,
    userAgent: undefined,
  },
] as const;

export type View = (typeof WIDTHS)[number];

/** The shape every view in these specs needs for a context. */
export interface ViewSpec {
  width: number;
  height: number;
  touch: boolean;
  userAgent?: string;
}

/** Context options of a view: its size, touch emulation (`hasTouch` and `isMobile`) and, on touch views, the user agent of the device. */
export function viewOptions(
  baseURL: string | undefined,
  view: ViewSpec,
  extra: BrowserContextOptions = {},
): BrowserContextOptions {
  return {
    baseURL,
    viewport: { width: view.width, height: view.height },
    deviceScaleFactor: 1,
    hasTouch: view.touch,
    isMobile: view.touch,
    ...(view.userAgent ? { userAgent: view.userAgent } : {}),
    ...extra,
  };
}

/** Hides the dev badge; extra rules ride along. */
export const HIDE_BADGE = "nextjs-portal{visibility:hidden !important}";

export interface RawImage {
  data: Uint8Array;
  width: number;
  height: number;
  channels: number;
}

export async function open(
  browser: Browser,
  baseURL: string | undefined,
  view: View,
  scheme: "light" | "dark",
  extraCss = HIDE_BADGE,
) {
  const context = await browser.newContext(
    viewOptions(baseURL, view, { colorScheme: scheme }),
  );
  // the stage is read at rest: the scrolled nav's soft shadow would fall on its top rows
  await motionOff(context);
  await context.addInitScript((theme) => {
    try {
      localStorage.setItem("apparule.theme", theme);
    } catch {
      // storage blocked: the colour scheme still applies
    }
  }, scheme);
  const page = await context.newPage();
  await page.goto("/");
  await page.getByTestId("fashion-track").waitFor();
  await page.locator("video source").first().waitFor({ state: "attached" });
  await page.addStyleTag({ content: extraCss });
  return { context, page };
}

/** Two animation frames: whatever a scroll or a style change started has painted. */
export const frames = (page: Page) =>
  page.evaluate(
    () =>
      new Promise<void>((done) =>
        requestAnimationFrame(() => requestAnimationFrame(() => done())),
      ),
  );

/** Scrolls the page so the pinned stage is `t` slides in (0 is the first slide, 25 the last). */
export async function scrollToStep(page: Page, t: number) {
  await page.evaluate(async (at) => {
    const track = document.querySelector<HTMLElement>(
      '[data-testid="fashion-track"]',
    )!;
    const stage = track.querySelector<HTMLElement>(
      '[data-testid="fashion-stage"]',
    )!;
    // the track's travel spans the slides evenly (C85 P7: 30svh per event + 60svh)
    const slides = track.querySelectorAll('[data-testid="fashion-slide"]');
    const travel = track.offsetHeight - stage.offsetHeight;
    const step = slides.length > 1 ? travel / (slides.length - 1) : 0;
    // the stage pins under the landing nav: its sticky top is the nav height
    const pinTop = parseFloat(getComputedStyle(stage).top);
    for (let attempt = 0; attempt < 6; attempt += 1) {
      const wanted = at * step;
      const now = pinTop - track.getBoundingClientRect().top;
      if (attempt > 0 && Math.abs(now - wanted) < 0.5) break;
      window.scrollTo(0, window.scrollY + wanted - now);
      await new Promise((done) =>
        requestAnimationFrame(() => requestAnimationFrame(done)),
      );
    }
  }, t);
}

export async function raw(
  page: Page,
  clip: { x: number; y: number; width: number; height: number },
): Promise<RawImage> {
  const { data, info } = await sharp(
    await page.screenshot({ type: "png", clip }),
  )
    .removeAlpha()
    .raw()
    .toBuffer({ resolveWithObject: true });
  return { data, width: info.width, height: info.height, channels: 3 };
}

/** Waits until the walker canvas shows her and the clip has settled on the frame the scroll asked for. */
export async function waitForWalker(page: Page) {
  await page.waitForFunction(
    () => {
      const canvas = document.querySelector<HTMLCanvasElement>(
        '[data-testid="fashion-walker-canvas"]',
      );
      const video = document.querySelector<HTMLVideoElement>(
        '[data-testid="fashion-walker"] video',
      );
      return (
        canvas?.style.opacity === "1" &&
        !!video &&
        video.readyState >= 2 &&
        !video.seeking
      );
    },
    undefined,
    { timeout: 30_000 },
  );
}
