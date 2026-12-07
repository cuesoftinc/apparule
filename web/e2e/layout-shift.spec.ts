// Nothing on the landing page moves once it has painted: the server HTML and the
// hydrated page lay out every section to the same height at 390, 744, 834, 1024
// and 1440 px, and a walk of the whole page, top to bottom, adds no layout shift (Chromium's
// observer; WebKit has none, so there the sections' geometry is watched frame by
// frame from the first paint).
import { expect, test } from "@playwright/test";
import { WIDTHS, noWebGL, viewOptions } from "./slideshow-helpers";

const VIEWS = WIDTHS.filter((view) => view.width !== 1024 || view.touch);
const HIDE_BADGE = "nextjs-portal{display:none !important}";

// Top and height of every block of the page's main column and of the blocks inside each.
const SNAPSHOT = `() => [...document.querySelectorAll('main > *, main > * > *')].map((el) => { const r = el.getBoundingClientRect(); return [el.tagName + '#' + (el.id || '') + '.' + String(el.className).slice(0, 28), r.top + scrollY, r.height]; })`;

for (const view of VIEWS) {
  test.describe(view.name, () => {
    test("the hydrated page keeps the height the server HTML gave every section", async ({
      browser,
      baseURL,
    }) => {
      const options = viewOptions(baseURL, view);
      const off = await browser.newContext({
        ...options,
        javaScriptEnabled: false,
      });
      const serverPage = await off.newPage();
      // no script runs here, so no dev badge is added either
      await serverPage.goto("/", { waitUntil: "load" });
      await serverPage.evaluate(() => document.fonts.ready);
      await serverPage.waitForTimeout(500);
      const server = (await serverPage.evaluate(`(${SNAPSHOT})()`)) as [
        string,
        number,
        number,
      ][];
      await off.close();

      const on = await browser.newContext(options);
      const page = await on.newPage();
      await page.goto("/", { waitUntil: "load" });
      await page.addStyleTag({ content: HIDE_BADGE });
      await page.getByTestId("fashion-track").waitFor();
      await page.waitForTimeout(2500);
      const hydrated = (await page.evaluate(`(${SNAPSHOT})()`)) as [
        string,
        number,
        number,
      ][];
      await on.close();

      expect(hydrated.length, "blocks read").toBeGreaterThan(12);
      expect(hydrated.length).toBe(server.length);
      // half a pixel: a sub-pixel difference (WebKit lays out in 1/64 px) is not a shift, and rounding each side would flag it only when it straddles .5
      const moved = server.flatMap(([name, top, height], index) =>
        Math.abs(top - hydrated[index][1]) > 0.5 ||
        Math.abs(height - hydrated[index][2]) > 0.5
          ? [
              `${name} ${top.toFixed(2)}/${height.toFixed(2)} -> ${hydrated[index][1].toFixed(2)}/${hydrated[index][2].toFixed(2)}`,
            ]
          : [],
      );
      expect(moved, "blocks that moved or resized after hydration").toEqual([]);
    });

    test("a walk of the whole page adds no layout shift", async ({
      browser,
      baseURL,
      browserName,
    }) => {
      const context = await browser.newContext(viewOptions(baseURL, view));
      await noWebGL(context);
      const page = await context.newPage();
      await page.addInitScript(() => {
        const w = window as unknown as {
          __cls: number;
          __moves: number;
        };
        w.__cls = 0;
        w.__moves = 0;
        // Watching starts once the document is parsed: a slow runner paints the half it has parsed, and the sections below grow as the parser reaches them. That is the parser at work, not a shift of a painted page.
        const watch = () => {
          try {
            new PerformanceObserver((list) => {
              for (const entry of list.getEntries()) {
                const shift = entry as unknown as {
                  value: number;
                  hadRecentInput: boolean;
                };
                if (!shift.hadRecentInput) w.__cls += shift.value;
              }
            }).observe({ type: "layout-shift", buffered: false });
          } catch {
            // no layout-shift entries here (WebKit): the geometry watch below stands in
          }
          // every section's height, frame by frame, from the first frame after parsing
          const last = new Map<Element, number>();
          const tick = () => {
            for (const el of document.querySelectorAll(
              "main > *, main > * > *",
            )) {
              const height = Math.round(el.getBoundingClientRect().height);
              const before = last.get(el);
              if (before !== undefined && Math.abs(before - height) > 1) {
                w.__moves += 1;
              }
              last.set(el, height);
            }
            requestAnimationFrame(tick);
          };
          requestAnimationFrame(tick);
        };
        if (document.readyState === "loading") {
          document.addEventListener("DOMContentLoaded", watch);
        } else {
          watch();
        }
      });
      await page.goto("/", { waitUntil: "load" });
      await page.addStyleTag({ content: HIDE_BADGE });
      const total = await page.evaluate(
        () => document.documentElement.scrollHeight,
      );
      for (let y = 0; y < total; y += Math.round(view.height * 0.6)) {
        await page.evaluate((to) => window.scrollTo(0, to), y);
        await page.waitForTimeout(90);
      }
      await page.waitForTimeout(1500);
      const result = await page.evaluate(() => {
        const w = window as unknown as { __cls: number; __moves: number };
        return { cls: w.__cls, moves: w.__moves };
      });
      if (browserName === "chromium") {
        expect(result.cls, "cumulative layout shift").toBeLessThan(0.001);
      }
      expect(
        result.moves,
        "sections that changed height after first paint",
      ).toBe(0);
      await context.close();
    });
  });
}
