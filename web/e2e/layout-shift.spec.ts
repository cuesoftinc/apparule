// Nothing on the landing page moves once it has painted: the server HTML and the
// hydrated page lay out every section to the same height at 390, 744, 1024 and
// 1440 px, and a walk of the whole page, top to bottom, adds no layout shift
// (Chromium's observer; WebKit has none, so there the sections' geometry is
// watched frame by frame from the first paint).
import { expect, test } from "@playwright/test";

const VIEWS = [
  { name: "phone 390", width: 390, height: 844, touch: true },
  { name: "iPad 744", width: 744, height: 1133, touch: true },
  { name: "iPad Pro 1024", width: 1024, height: 1366, touch: true },
  { name: "desktop 1440", width: 1440, height: 900, touch: false },
];
const HIDE_BADGE = "nextjs-portal{display:none !important}";

// Top and height of every block of the page's main column and of the blocks inside each.
const SNAPSHOT = `() => [...document.querySelectorAll('main > *, main > * > *')].map((el) => { const r = el.getBoundingClientRect(); return [el.tagName + '#' + (el.id || '') + '.' + String(el.className).slice(0, 28), Math.round(r.top + scrollY), Math.round(r.height)]; })`;

for (const view of VIEWS) {
  test.describe(view.name, () => {
    test("the hydrated page keeps the height the server HTML gave every section", async ({
      browser,
      baseURL,
    }) => {
      const options = {
        baseURL,
        viewport: { width: view.width, height: view.height },
        deviceScaleFactor: 1,
        hasTouch: view.touch,
        isMobile: view.touch,
      };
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

      expect(hydrated.length, "blocks read").toBeGreaterThan(30);
      expect(hydrated.length).toBe(server.length);
      const moved = server.flatMap(([name, top, height], index) =>
        top !== hydrated[index][1] || height !== hydrated[index][2]
          ? [
              `${name} ${top}/${height} -> ${hydrated[index][1]}/${hydrated[index][2]}`,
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
      const context = await browser.newContext({
        baseURL,
        viewport: { width: view.width, height: view.height },
        deviceScaleFactor: 1,
        hasTouch: view.touch,
        isMobile: view.touch,
      });
      const page = await context.newPage();
      await page.addInitScript(() => {
        const w = window as unknown as {
          __cls: number;
          __moves: number;
        };
        w.__cls = 0;
        w.__moves = 0;
        try {
          new PerformanceObserver((list) => {
            for (const entry of list.getEntries()) {
              const shift = entry as unknown as {
                value: number;
                hadRecentInput: boolean;
              };
              if (!shift.hadRecentInput) w.__cls += shift.value;
            }
          }).observe({ type: "layout-shift", buffered: true });
        } catch {
          // no layout-shift entries here (WebKit): the geometry watch below stands in
        }
        // every section's height, frame by frame, from the first frame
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
