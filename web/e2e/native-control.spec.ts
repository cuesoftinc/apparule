// The walker's <video> paints nothing of its own. WebKit lays a native
// start-playback disc over a bare video that is not hidden while scripts are off
// (and before hydration), so the proof is rendered: the pixels of the walker's
// box with the video as shipped must equal the pixels with the video removed,
// in Chromium and WebKit, with scripts off, in the gap before hydration, and
// once the clip is live, and with no canvas at all (the poster stays up and the
// bare video is never shown). The page is also scanned for any native select,
// datalist, date, time or date-time control.
import { expect, test, type Browser, type Page } from "@playwright/test";
import sharp from "sharp";

const VIEWS = [
  { name: "phone 390", width: 390, height: 844, touch: true },
  { name: "desktop 1440", width: 1440, height: 900, touch: false },
];
const BASE_CSS = "nextjs-portal{display:none !important}";
const NO_VIDEO = `${BASE_CSS}[data-testid="fashion-walker"] video{display:none !important}`;
const SHOW_VIDEO = `${BASE_CSS}[data-testid="fashion-walker"] video{visibility:visible !important}`;

// Pixels of the walker's box, as raw RGB.
async function walkerPixels(page: Page) {
  const box = await page.getByTestId("fashion-walker").boundingBox();
  expect(box, "walker box").not.toBeNull();
  const { x, y, width, height } = box!;
  const view = page.viewportSize()!;
  const clip = {
    x: Math.max(0, Math.floor(x)),
    y: Math.max(0, Math.floor(y)),
    width:
      Math.min(view.width, Math.ceil(x + width)) - Math.max(0, Math.floor(x)),
    height:
      Math.min(view.height, Math.ceil(y + height)) - Math.max(0, Math.floor(y)),
  };
  const shot = await page.screenshot({ type: "png", clip });
  const { data, info } = await sharp(shot)
    .removeAlpha()
    .raw()
    .toBuffer({ resolveWithObject: true });
  return { data, width: info.width, height: info.height };
}

// Pixels that differ by more than 8 levels between two renders of the same box.
function changed(
  a: { data: Buffer; width: number; height: number },
  b: { data: Buffer; width: number; height: number },
): { count: number; top: number } {
  expect([a.width, a.height]).toEqual([b.width, b.height]);
  let count = 0;
  // the head box: the top quarter of the walker's box, where the disc sat
  let top = 0;
  for (let y = 0; y < a.height; y++) {
    for (let x = 0; x < a.width; x++) {
      const k = (y * a.width + x) * 3;
      const d = Math.max(
        Math.abs(a.data[k] - b.data[k]),
        Math.abs(a.data[k + 1] - b.data[k + 1]),
        Math.abs(a.data[k + 2] - b.data[k + 2]),
      );
      if (d > 8) {
        count += 1;
        if (y < a.height / 4) top += 1;
      }
    }
  }
  return { count, top };
}

async function render(
  browser: Browser,
  baseURL: string | undefined,
  view: (typeof VIEWS)[number],
  options: { script: boolean; style: string; gap?: boolean },
) {
  const context = await browser.newContext({
    baseURL,
    viewport: { width: view.width, height: view.height },
    deviceScaleFactor: 1,
    javaScriptEnabled: options.script,
  });
  const page = await context.newPage();
  // With scripts off or held back the style rides in the server HTML; once the
  // page has hydrated it is added to the document (editing the HTML would
  // break hydration).
  const inHtml = !options.script || options.gap;
  if (inHtml) {
    await page.route("**/", async (route) => {
      const response = await route.fetch();
      const html = (await response.text()).replace(
        "</head>",
        `<style>${options.style}</style></head>`,
      );
      await route.fulfill({ response, body: html });
    });
  }
  if (options.gap) {
    // hold the scripts back: the page is server HTML only, as before hydration
    await page.route("**/_next/static/**/*.js", async (route) => {
      await new Promise((done) => setTimeout(done, 30_000));
      await route.abort().catch(() => {});
    });
  }
  const poster = page.waitForResponse(/walker-poster\.webp/);
  await page.goto("/", { waitUntil: options.gap ? "commit" : "load" });
  await poster;
  await page.getByTestId("fashion-walker").waitFor({ state: "attached" });
  if (!inHtml) {
    await page.getByTestId("fashion-track").waitFor();
    await page.addStyleTag({ content: options.style });
  }
  await page.waitForTimeout(options.gap ? 1200 : 600);
  await page
    .getByTestId("fashion-walker")
    .scrollIntoViewIfNeeded()
    .catch(() => {});
  return { context, page };
}

// With scripts off the page cannot scroll the pin; the walker box is at the top of the stage, below the fold on a phone, so the page is scrolled to it by a fragment-free reload of the screenshot's clip.
async function pixelsAt(page: Page, script: boolean) {
  const stage = page.getByTestId("fashion-stage");
  await stage.scrollIntoViewIfNeeded();
  await page.waitForTimeout(script ? 400 : 200);
  return walkerPixels(page);
}

for (const view of VIEWS) {
  test.describe(`${view.name}`, () => {
    test("with scripts off the video paints no pixel of its own", async ({
      browser,
      baseURL,
    }) => {
      const shipped = await render(browser, baseURL, view, {
        script: false,
        style: BASE_CSS,
      });
      const bare = await render(browser, baseURL, view, {
        script: false,
        style: NO_VIDEO,
      });
      const a = await pixelsAt(shipped.page, false);
      const b = await pixelsAt(bare.page, false);
      const diff = changed(a, b);
      expect(diff.count, "pixels the video adds").toBe(0);
      expect(diff.top, "pixels the video adds in the head box").toBe(0);
      await shipped.context.close();
      await bare.context.close();
    });

    test("in the gap before hydration the video paints no pixel of its own", async ({
      browser,
      baseURL,
    }) => {
      const shipped = await render(browser, baseURL, view, {
        script: true,
        gap: true,
        style: BASE_CSS,
      });
      const bare = await render(browser, baseURL, view, {
        script: true,
        gap: true,
        style: NO_VIDEO,
      });
      const a = await pixelsAt(shipped.page, false);
      const b = await pixelsAt(bare.page, false);
      expect(changed(a, b).count).toBe(0);
      await shipped.context.close();
      await bare.context.close();
    });

    test("once the clip is live the video still paints nothing of its own", async ({
      browser,
      baseURL,
    }) => {
      const shipped = await render(browser, baseURL, view, {
        script: true,
        style: BASE_CSS,
      });
      const bare = await render(browser, baseURL, view, {
        script: true,
        style: NO_VIDEO,
      });
      for (const { page } of [shipped, bare]) {
        await page
          .locator("video source")
          .first()
          .waitFor({ state: "attached" });
        // the canvas has taken over from the poster once it shows her
        await page.waitForFunction(
          () =>
            document.querySelector<HTMLCanvasElement>(
              '[data-testid="fashion-walker-canvas"]',
            )?.style.opacity === "1",
          undefined,
          { timeout: 20_000 },
        );
      }
      const a = await pixelsAt(shipped.page, true);
      const b = await pixelsAt(bare.page, true);
      // both play the same frame (the pin is at the first slide): only grain's frame could differ, and it does not
      expect(changed(a, b).count).toBe(0);
      await shipped.context.close();
      await bare.context.close();
    });

    test("the check can fail: a visible video is seen by it where the browser paints a control over it", async ({
      browser,
      baseURL,
      browserName,
    }) => {
      test.skip(
        browserName !== "webkit",
        "only WebKit paints a native control over a bare video",
      );
      const shown = await render(browser, baseURL, view, {
        script: false,
        style: SHOW_VIDEO,
      });
      const bare = await render(browser, baseURL, view, {
        script: false,
        style: NO_VIDEO,
      });
      const a = await pixelsAt(shown.page, false);
      const b = await pixelsAt(bare.page, false);
      expect(changed(a, b).count, "the disc is seen").toBeGreaterThan(200);
      await shown.context.close();
      await bare.context.close();
    });

    test("with no canvas the poster stays up and the bare clip is never shown", async ({
      browser,
      baseURL,
    }) => {
      const open = async (style: string) => {
        const context = await browser.newContext({
          baseURL,
          viewport: { width: view.width, height: view.height },
          deviceScaleFactor: 1,
        });
        await context.addInitScript(() => {
          HTMLCanvasElement.prototype.getContext = () => null;
        });
        const page = await context.newPage();
        const poster = page.waitForResponse(/walker-poster\.webp/);
        await page.goto("/");
        await poster;
        await page.getByTestId("fashion-track").waitFor();
        await page
          .locator("video source")
          .first()
          .waitFor({ state: "attached" });
        await page.addStyleTag({ content: style });
        await page.getByTestId("fashion-stage").scrollIntoViewIfNeeded();
        await page.evaluate(() => window.scrollBy(0, 40));
        await page.waitForTimeout(1500);
        return { context, page };
      };
      const shipped = await open(BASE_CSS);
      const bare = await open(NO_VIDEO);
      const noPoster = await open(
        `${BASE_CSS}[data-testid="fashion-walker-poster"]{visibility:hidden !important}`,
      );
      const state = await shipped.page.evaluate(() => ({
        canvas: document.querySelector<HTMLCanvasElement>(
          '[data-testid="fashion-walker-canvas"]',
        )!.style.opacity,
        poster: getComputedStyle(
          document.querySelector('[data-testid="fashion-walker-poster"]')!,
        ).opacity,
        video: getComputedStyle(
          document.querySelector('[data-testid="fashion-walker"] video')!,
        ).visibility,
      }));
      expect(state.canvas, "no canvas drew her").not.toBe("1");
      expect(state.poster, "poster is up").toBe("1");
      expect(state.video, "video is hidden").toBe("hidden");
      const a = await walkerPixels(shipped.page);
      const b = await walkerPixels(bare.page);
      const c = await walkerPixels(noPoster.page);
      expect(changed(a, b).count, "pixels the video adds").toBe(0);
      expect(
        changed(a, c).count,
        "pixels the poster adds (the check can fail)",
      ).toBeGreaterThan(500);
      for (const { context } of [shipped, bare, noPoster])
        await context.close();
    });
  });
}

test("the home page draws no native select, datalist, date, time or date-time control, and its language control is the designed one", async ({
  page,
}) => {
  await page.goto("/");
  await page.getByTestId("fashion-track").waitFor();
  // after hydration: Radix writes a hidden form shim into the server HTML and takes it out once it knows the trigger is in no form
  await page.waitForLoadState("networkidle");
  const language = page.getByRole("combobox", { name: "Language" });
  await language.scrollIntoViewIfNeeded();
  await expect(language).toBeVisible();
  await page.waitForTimeout(500);
  const native = await page.evaluate(
    () =>
      document.querySelectorAll(
        'select, datalist, input[type="date"], input[type="time"], input[type="datetime-local"], input[type="month"], input[type="week"]',
      ).length,
  );
  expect(native, "native controls on the page").toBe(0);
  await expect(language).toHaveCSS("cursor", "pointer");
});
