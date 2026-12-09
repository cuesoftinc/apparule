// No text is cut by its own box [7 Dec 2026 review: "the descender of 'g'
// in '@amara.designs' and the foot of '@' are cut off ... It reads as
// 'desiqns'"]. On every profile, settings, moderation and under-review page
// and state, at every band, each single line of text inside a box that clips
// (overflow hidden or clip, as `truncate` sets) must fit that box top to
// bottom: a line-height smaller than the font's own height cuts the glyphs.
import { expect, test } from "@playwright/test";
import { openScenario, SCENARIOS } from "./profile-settings-scenarios";
import { holdMockStore } from "./store-lock";

holdMockStore();

test.beforeEach(async ({ request }) => {
  const res = await request.post("/api/mock/v1/testing/reset");
  if (!res.ok()) throw new Error("mock store reset failed");
});

/**
 * The text box is the font's whole ascent and descent, which the Figma line
 * heights (Body/16 on 20, Title/24 on 30) overrun by up to 1 px with no ink
 * in that band; a line set tighter than its font (24 px on 22) overruns by
 * 4 px and more and cuts the descenders.
 */
const SLACK = 1.5;

/** Every clipped single line, as "text: N px cut". */
export const clippedText = (page: import("@playwright/test").Page) =>
  page.evaluate((SLACK) => {
    const out: string[] = [];
    let lines = 0;
    const walker = document.createTreeWalker(
      document.body,
      NodeFilter.SHOW_TEXT,
    );
    for (let n = walker.nextNode(); n; n = walker.nextNode()) {
      const text = n.textContent?.trim();
      const host = n.parentElement;
      if (!text || !host || !host.checkVisibility()) continue;
      const range = document.createRange();
      range.selectNodeContents(n);
      const rects = range.getClientRects();
      if (rects.length !== 1) continue;
      const line = rects[0];
      if (line.width < 1 || line.height < 1) continue;
      lines++;
      // the nearest box that clips this line vertically
      for (let el: Element | null = host; el && el !== document.body;) {
        const cs = getComputedStyle(el);
        if (/hidden|clip/.test(cs.overflowY)) {
          const box = el.getBoundingClientRect();
          // a screen-reader-only box (1 px, clipped on purpose)
          if (box.width <= 2 || box.height <= 2) break;
          const cut =
            Math.max(0, box.top - line.top) +
            Math.max(0, line.bottom - box.bottom);
          if (cut > SLACK)
            out.push(`"${text.slice(0, 40)}": ${cut.toFixed(1)} px cut`);
          break;
        }
        el = el.parentElement;
      }
    }
    return { lines, cut: out };
  }, SLACK);

const WIDTHS = [1440, 1024, 834, 744, 393] as const;

for (const width of WIDTHS) {
  const touch = width < 1024;
  test.describe(`${width}`, () => {
    test.use({
      viewport: { width, height: width === 834 ? 1112 : 900 },
      hasTouch: touch,
      isMobile: touch,
    });
    for (const s of SCENARIOS) {
      test(`${width} ${s.name}: no text cut by its box`, async ({ page }) => {
        await openScenario(page, s);
        const { lines, cut } = await clippedText(page);
        expect(lines, "read no lines of text").toBeGreaterThan(0);
        expect(cut).toEqual([]);
      });
    }
  });
}
