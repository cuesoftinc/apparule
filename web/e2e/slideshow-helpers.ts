// Shared by the landing's rendered specs: the five widths, the iPhone and iPad user agents, and the motion and WebGL switches.
import type {
  BrowserContext,
  BrowserContextOptions,
  Page,
} from "@playwright/test";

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
