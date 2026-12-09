// The landing's third scroll scene (the runway walk): candidate B, a rigged 3D
// model, walks down the rendered venue in the browser. Sampled on the scene's
// canvas on a phone and on an iPad in portrait, in Chromium and WebKit: she is
// drawn (her blue Ankara gown), the scene never shows a black slab, she grows
// as the scroll walks her towards the camera, and at the end her bodice is
// still well under the frame's top, so she stands in the venue rather than
// filling it. The venue plate, the hall's light and the model all load, and
// WebGL reports no error.
import { expect, test, type Page } from "@playwright/test";

const VIEWS = [
  { name: "phone", width: 390, height: 844 },
  { name: "iPad portrait", width: 744, height: 1133 },
] as const;
// Pure black cannot come from the lit venue or from her, only from a slab.
const SLAB_MAX_SHARE = 0.002;
// Her gown's blue: enough of it in the canvas to know she was drawn (the venue plates
// alone read 0, she reads 0.0016 far down the runway on a phone).
const WALKER_MIN_SHARE = 0.0008;
// The top of her gown at the end of the walk, as a share of the canvas height.
const BODICE_TOP_MIN = 0.16;

test.setTimeout(180_000);

async function scrollTo(page: Page, progress: number) {
  await page.evaluate((to) => {
    const track = document.querySelector<HTMLElement>('[data-scene="runway"]');
    if (!track) throw new Error("no runway scene");
    const stage = track.firstElementChild as HTMLElement;
    const pin = parseFloat(getComputedStyle(stage).top);
    const rect = track.getBoundingClientRect();
    const travel = rect.height - stage.offsetHeight;
    window.scrollTo(0, window.scrollY + rect.top - pin + travel * to);
  }, progress);
}

async function measure(page: Page) {
  return page.evaluate(() => {
    const canvas = document.querySelector<HTMLCanvasElement>(
      '[data-scene="runway"] canvas',
    );
    const ctx = canvas?.getContext("2d");
    if (!canvas || !ctx || canvas.width < 2) return null;
    const { width, height } = canvas;
    const { data } = ctx.getImageData(0, 0, width, height);
    let black = 0;
    let blue = 0;
    let top = height;
    for (let y = 0; y < height; y++) {
      for (let x = 0; x < width; x++) {
        const i = (y * width + x) * 4;
        const [r, g, b] = [data[i], data[i + 1], data[i + 2]];
        if (Math.max(r, g, b) <= 3) black++;
        if (b > 70 && b > r * 1.45 && b > g * 1.15) {
          blue++;
          if (y < top) top = y;
        }
      }
    }
    const total = width * height;
    return { black: black / total, blue: blue / total, top: top / height };
  });
}

for (const view of VIEWS) {
  test.describe(view.name, () => {
    test("she walks down the venue towards the camera, drawn in 3D with no slab", async ({
      browser,
    }) => {
      const context = await browser.newContext({
        viewport: { width: view.width, height: view.height },
        deviceScaleFactor: 1,
        hasTouch: true,
        isMobile: true,
      });
      const page = await context.newPage();
      const loaded = new Set<string>();
      const errors: string[] = [];
      page.on("requestfinished", (request) => {
        const match = /\/landing\/runway\/([^?]+)/.exec(request.url());
        if (match) loaded.add(match[1]);
      });
      page.on("console", (message) => {
        if (
          message.type() === "error" &&
          /WebGL|THREE|GL_/i.test(message.text())
        )
          errors.push(message.text());
      });
      await page.goto("/", { waitUntil: "load" });
      const samples: { blue: number; top: number; black: number }[] = [];
      for (const progress of [0, 0.5, 1]) {
        await scrollTo(page, progress);
        await expect
          .poll(async () => (await measure(page))?.blue ?? 0, {
            message: `her gown never reached the scene's canvas at ${progress}`,
            timeout: 90_000,
          })
          .toBeGreaterThan(WALKER_MIN_SHARE);
        await page.waitForTimeout(800);
        const sample = await measure(page);
        expect(sample).not.toBeNull();
        expect(sample!.black, `black share at ${progress}`).toBeLessThan(
          SLAB_MAX_SHARE,
        );
        samples.push(sample!);
      }
      expect(
        samples[2].blue,
        "she grows as she walks towards the camera",
      ).toBeGreaterThan(samples[0].blue * 3);
      expect(
        samples[2].top,
        "her gown's top stays well under the frame's top",
      ).toBeGreaterThan(BODICE_TOP_MIN);
      expect(loaded.has("walker.glb"), "the model was never loaded").toBe(true);
      expect(
        [...loaded].some((name) => /^venue-(light|dark)\.webp$/.test(name)),
        "no venue plate",
      ).toBe(true);
      expect(
        [...loaded].some((name) => /^venue-(light|dark)-env\.hdr$/.test(name)),
        "no hall light",
      ).toBe(true);
      expect(errors).toEqual([]);
      await context.close();
    });
  });
}
