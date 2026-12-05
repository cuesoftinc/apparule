// Shared by the slideshow's rendered specs: the five widths, a page opened on the pinned stage, scrolling to a point of the slideshow, and raw pixels of a clip.
import type { Browser, Page } from "@playwright/test";
import sharp from "sharp";

export const WIDTHS = [
  { name: "phone 390", width: 390, height: 844, touch: true },
  { name: "iPad 744", width: 744, height: 1133, touch: true },
  { name: "iPad 834", width: 834, height: 1194, touch: true },
  { name: "iPad Pro 1024", width: 1024, height: 1366, touch: true },
  { name: "desktop 1440", width: 1440, height: 900, touch: false },
] as const;

export type View = (typeof WIDTHS)[number];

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
  const context = await browser.newContext({
    baseURL,
    viewport: { width: view.width, height: view.height },
    deviceScaleFactor: 1,
    hasTouch: view.touch,
    isMobile: view.touch,
    colorScheme: scheme,
  });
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
    const height = track.querySelector<HTMLElement>(
      '[data-testid="fashion-stage"]',
    )!.offsetHeight;
    for (let attempt = 0; attempt < 6; attempt += 1) {
      const wanted = at * height;
      const now = 64 - track.getBoundingClientRect().top;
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
