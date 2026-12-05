// The header is Liquid Glass (ruling C61): a floating bar the page shows through,
// never a slab. Measured on rendered pixels, in Chromium and WebKit, in Light and
// Dark, at 390 and 1440 px: (1) the glass material is translucent, with no
// gradient and no blur; (2) what lies under the bar changes the bar's pixels;
// (3) every label on the bar, and the menu icon on a phone, keeps its contrast
// against the worst pixel of the glass behind it, at every scroll position down
// the page (the Fashion Weeks pictures included). WebKit paints no backdrop
// blur here; the tint alone carries legibility, so the numbers hold there too.
import { expect, test, type Page } from "@playwright/test";
import { WIDTHS, frames, raw, viewOptions } from "./slideshow-helpers";

const BAR_HEIGHT = 64;
// What the page under the glass must change in the bar, in levels of one channel.
const MIN_SHOW_THROUGH = 60;
const MAX_TINT_ALPHA = 0.8;
const TEXT_CONTRAST = 4.5;
const ICON_CONTRAST = 3;
const SCROLL_STEP = 300;
const VIEWS = WIDTHS.filter(
  (view) => view.width === 390 || view.width === 1440,
);
const HIDE_BADGE = "nextjs-portal{display:none !important}";
const NO_FILL =
  'nav[aria-label="Home"]{background:transparent !important;backdrop-filter:none !important;-webkit-backdrop-filter:none !important}';
const CLEAR_UNDER = "main{visibility:hidden !important}";
const NO_TEXT = 'nav[aria-label="Home"] *{color:transparent !important}';

const channel = (value: number) => {
  const c = value / 255;
  return c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4;
};
const luminance = (r: number, g: number, b: number) =>
  0.2126 * channel(r) + 0.7152 * channel(g) + 0.0722 * channel(b);

async function openHome(
  browser: import("@playwright/test").Browser,
  baseURL: string | undefined,
  view: (typeof VIEWS)[number],
  scheme: "light" | "dark",
) {
  const context = await browser.newContext(
    viewOptions(baseURL, view, { colorScheme: scheme }),
  );
  await context.addInitScript((theme) => {
    try {
      localStorage.setItem("apparule.theme", theme);
    } catch {
      // storage blocked: the colour scheme still applies
    }
  }, scheme);
  const page = await context.newPage();
  await page.goto("/");
  await page.locator("#fashion-weeks").waitFor({ state: "attached" });
  await page.addStyleTag({ content: HIDE_BADGE });
  return { context, page };
}

/** Scrolls so a line of body text sits under the bar. */
async function textUnderBar(page: Page) {
  await page.evaluate((bar) => {
    const line = [...document.querySelectorAll("p")].find((p) =>
      /Escrow held/.test(p.textContent ?? ""),
    );
    if (!line) throw new Error("no text line to put under the header");
    window.scrollTo(
      0,
      line.getBoundingClientRect().top + window.scrollY - bar / 2,
    );
  }, BAR_HEIGHT);
  await page.waitForTimeout(700);
  await frames(page);
}

/** Largest channel difference between the bar's render with the page under it and with the page cleared away. */
async function showThrough(page: Page, extraCss: string) {
  const style = await page.addStyleTag({ content: extraCss });
  await page.waitForTimeout(450);
  await frames(page);
  const clip = {
    x: 0,
    y: 0,
    width: page.viewportSize()!.width,
    height: BAR_HEIGHT - 1,
  };
  const over = await raw(page, clip);
  const clear = await page.addStyleTag({ content: CLEAR_UNDER });
  await frames(page);
  const bare = await raw(page, clip);
  await clear.evaluate((node) => (node as HTMLElement).remove());
  await style.evaluate((node) => (node as HTMLElement).remove());
  await page.waitForTimeout(450);
  let worst = 0;
  for (let k = 0; k < over.data.length; k += 1) {
    worst = Math.max(worst, Math.abs(over.data[k] - bare.data[k]));
  }
  return worst;
}

interface Label {
  name: string;
  x: number;
  y: number;
  width: number;
  height: number;
  rgb: number[];
  icon: boolean;
}

/** Every label on the bar that sits straight on the glass (the wordmark and the gradient button carry their own fill). */
async function labels(page: Page): Promise<Label[]> {
  return page.evaluate(() => {
    const canvas = document.createElement("canvas");
    canvas.width = 1;
    canvas.height = 1;
    const ctx = canvas.getContext("2d", { willReadFrequently: true })!;
    const out: Label[] = [];
    const nav = document.querySelector('nav[aria-label="Home"]')!;
    for (const el of nav.querySelectorAll("a, button")) {
      const box = el.getBoundingClientRect();
      const icon = (el as HTMLElement).dataset.testid === "nav-menu-button";
      const name = icon ? "menu icon" : (el.textContent ?? "").trim();
      if (!box.width || !box.height || !name) continue;
      if (name === "Apparule" || name === "Try Cloud") continue;
      ctx.clearRect(0, 0, 1, 1);
      ctx.fillStyle = getComputedStyle(el).color;
      ctx.fillRect(0, 0, 1, 1);
      const px = ctx.getImageData(0, 0, 1, 1).data;
      out.push({
        name,
        x: box.x,
        y: box.y,
        width: box.width,
        height: box.height,
        rgb: [px[0], px[1], px[2]],
        icon,
      });
    }
    return out;
  });
}

for (const view of VIEWS) {
  for (const scheme of ["light", "dark"] as const) {
    test(`the header is glass the page shows through, ${view.name}, ${scheme}`, async ({
      browser,
      baseURL,
    }) => {
      const { context, page } = await openHome(browser, baseURL, view, scheme);
      await textUnderBar(page);

      const material = await page.evaluate(() => {
        const bar = getComputedStyle(
          document.querySelector('nav[aria-label="Home"]')!,
        );
        const filter =
          bar.backdropFilter ||
          (bar as unknown as Record<string, string>).webkitBackdropFilter ||
          "none";
        return {
          fill: bar.backgroundColor,
          image: bar.backgroundImage,
          filter,
        };
      });
      const alpha = Number(
        material.fill.match(/\/\s*([\d.]+)\)/)?.[1] ??
          material.fill.match(/rgba\([^)]*,\s*([\d.]+)\)/)?.[1] ??
          1,
      );
      expect(alpha, `tint ${material.fill}`).toBeGreaterThan(0);
      expect(alpha, `tint ${material.fill}`).toBeLessThanOrEqual(
        MAX_TINT_ALPHA,
      );
      expect(material.image, "no gradient or scrim fill").toBe("none");
      expect(material.filter, "backdrop filter").toContain("saturate(");
      expect(material.filter, "no blur behind the bar").not.toContain("blur(");

      // the control: with the glass taken off, the page text under the bar is plain to see
      const plain = await showThrough(page, NO_FILL);
      expect(plain, "text under a bare bar").toBeGreaterThan(100);
      // content moving under the bar changes the bar's pixels
      const shown = await showThrough(page, HIDE_BADGE);
      expect(
        shown,
        "levels of the page showing through the glass",
      ).toBeGreaterThanOrEqual(MIN_SHOW_THROUGH);
      await context.close();
    });

    test(`the bar's labels stay legible over the worst page content, ${view.name}, ${scheme}`, async ({
      browser,
      baseURL,
    }) => {
      test.setTimeout(240_000);
      const { context, page } = await openHome(browser, baseURL, view, scheme);
      const total = await page.evaluate(
        () => document.documentElement.scrollHeight,
      );
      const height = page.viewportSize()!.height;
      const width = page.viewportSize()!.width;
      let worst = { ratio: Infinity, at: 0, name: "", need: 0 };
      let measured = 0;
      for (let y = 0; y <= total - height; y += SCROLL_STEP) {
        await page.evaluate((to) => window.scrollTo(0, to), y);
        await page.waitForTimeout(120);
        const found = await labels(page);
        const hidden = await page.addStyleTag({ content: NO_TEXT });
        await frames(page);
        const glass = await raw(page, {
          x: 0,
          y: 0,
          width,
          height: BAR_HEIGHT,
        });
        await hidden.evaluate((node) => (node as HTMLElement).remove());
        for (const label of found) {
          const text = luminance(label.rgb[0], label.rgb[1], label.rgb[2]);
          const need = label.icon ? ICON_CONTRAST : TEXT_CONTRAST;
          for (
            let row = Math.max(0, Math.floor(label.y));
            row < Math.min(BAR_HEIGHT, Math.ceil(label.y + label.height));
            row += 1
          ) {
            for (
              let col = Math.max(0, Math.floor(label.x));
              col < Math.min(width, Math.ceil(label.x + label.width));
              col += 1
            ) {
              const k = (row * glass.width + col) * 3;
              const back = luminance(
                glass.data[k],
                glass.data[k + 1],
                glass.data[k + 2],
              );
              const ratio =
                (Math.max(text, back) + 0.05) / (Math.min(text, back) + 0.05);
              if (ratio / need < worst.ratio / (worst.need || need)) {
                worst = { ratio, at: y, name: label.name, need };
              }
            }
          }
          measured += 1;
        }
      }
      expect(measured, "labels measured").toBeGreaterThan(20);
      console.log(
        `${view.name} ${scheme}: ${measured} labels, worst ${worst.ratio.toFixed(2)}:1 (${worst.name} at scroll ${worst.at}, needs ${worst.need})`,
      );
      expect(
        worst.ratio,
        `${worst.name} at scroll ${worst.at} against the glass`,
      ).toBeGreaterThanOrEqual(worst.need);
      await context.close();
    });
  }
}
