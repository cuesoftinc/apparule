// The walker's figure keeps 24 px from every box of the caption's text and from
// the stage's progress and label pills, and stays inside the viewport's sides,
// for all 26 events at 390, 744, 834, 1024 (iPad Pro and a 768 px tall laptop)
// and 1440 px, at the caption's centre and at both ends of its shown window. The figure is the pixels of the walker canvas
// at alpha 128 or more, in the frame of the loop the scroll shows; the caption's
// boxes are the text's own client rects. The union box of her figure over the
// loop (WALKER_BODY) is checked against the pixels too, since the layout leaves
// room by it.
import { expect, test } from "@playwright/test";
import { CAPTION_GAP_PX } from "../src/data/caption-clearance";
import { EDGE_MARGIN_PX, PILL_GAP_PX } from "../src/data/walker-clearance";
import {
  eventSlug,
  slideshowEvents,
  todayIso,
} from "../src/data/fashion-events";
import { WALKER_BODY } from "../src/data/walker-feet";
import {
  WIDTHS,
  frames,
  open,
  scrollToStep,
  waitForWalker,
} from "./slideshow-helpers";

const DRIFTS = [-0.34, 0, 0.34];
// the figure's pixels may reach this far (percent of the clip) past the loop's union box: video decode
const BODY_SLACK = 0.4;

interface Rect {
  l: number;
  t: number;
  r: number;
  b: number;
}

/** Distance between two rectangles: 0 where they touch or overlap. */
function gap(a: Rect, b: Rect): number {
  const dx = Math.max(0, a.l - b.r, b.l - a.r);
  const dy = Math.max(0, a.t - b.b, b.t - a.b);
  return Math.hypot(dx, dy);
}

test.describe("caption clearance", () => {
  test.setTimeout(1_800_000);
  for (const view of WIDTHS) {
    test(`the walker's figure keeps ${CAPTION_GAP_PX} px from the caption's text for all 26 events at ${view.name}`, async ({
      browser,
      baseURL,
    }) => {
      const order = slideshowEvents(todayIso());
      const { context, page } = await open(browser, baseURL, view, "light");
      // WebKit on Linux presents no frame of a video that is outside the viewport, so the clip is brought into view first
      await scrollToStep(page, 0);
      await waitForWalker(page);
      let cases = 0;
      let worst = Infinity;
      let worstAt = "";
      const body = { l: 100, t: 100, r: 0, b: 0 };
      for (const [i, event] of order.entries()) {
        for (const drift of DRIFTS) {
          if (i + drift < 0 || i + drift > order.length - 1) continue;
          await scrollToStep(page, i + drift);
          await waitForWalker(page);
          await page.waitForTimeout(250);
          await frames(page);
          const measured = await page.evaluate((n) => {
            const canvas = document.querySelector<HTMLCanvasElement>(
              '[data-testid="fashion-walker-canvas"]',
            )!;
            const rect = canvas.getBoundingClientRect();
            const copy = document.createElement("canvas");
            copy.width = canvas.width;
            copy.height = canvas.height;
            const ctx = copy.getContext("2d")!;
            ctx.drawImage(canvas, 0, 0);
            const data = ctx.getImageData(0, 0, copy.width, copy.height).data;
            let x0 = copy.width;
            let x1 = -1;
            let y0 = copy.height;
            let y1 = -1;
            for (let y = 0; y < copy.height; y++) {
              for (let x = 0; x < copy.width; x++) {
                if (data[(y * copy.width + x) * 4 + 3] >= 128) {
                  if (x < x0) x0 = x;
                  if (x > x1) x1 = x;
                  if (y < y0) y0 = y;
                  if (y > y1) y1 = y;
                }
              }
            }
            const sx = rect.width / copy.width;
            const sy = rect.height / copy.height;
            const caption = document.querySelectorAll(
              '[data-testid="fashion-track"] [data-testid="fashion-caption"]',
            )[n]!;
            const boxes: Rect[] = [];
            for (const el of caption.querySelectorAll(
              'h3, [data-testid="fashion-dateline"] > span',
            )) {
              const range = document.createRange();
              range.selectNodeContents(el);
              for (const q of range.getClientRects()) {
                boxes.push({
                  l: q.left,
                  t: q.top,
                  r: q.right,
                  b: q.bottom,
                });
              }
            }
            const pills: Rect[] = [];
            for (const el of document.querySelectorAll(
              '[data-testid="fashion-meter"], [data-testid="fashion-label"]',
            )) {
              const q = el.getBoundingClientRect();
              pills.push({ l: q.left, t: q.top, r: q.right, b: q.bottom });
            }
            return {
              pills,
              figure: {
                l: rect.left + x0 * sx,
                r: rect.left + (x1 + 1) * sx,
                t: rect.top + y0 * sy,
                b: rect.top + (y1 + 1) * sy,
              },
              clip: [
                (x0 / copy.width) * 100,
                ((x1 + 1) / copy.width) * 100,
                (y0 / copy.height) * 100,
                ((y1 + 1) / copy.height) * 100,
              ],
              boxes,
            };
          }, i);
          expect(measured.clip[1], "figure drawn").toBeGreaterThan(
            measured.clip[0],
          );
          body.l = Math.min(body.l, measured.clip[0]);
          body.r = Math.max(body.r, measured.clip[1]);
          body.t = Math.min(body.t, measured.clip[2]);
          body.b = Math.max(body.b, measured.clip[3]);
          const nearest = Math.min(
            ...measured.boxes.map((box) => gap(measured.figure, box)),
          );
          cases += 1;
          if (nearest < worst) {
            worst = nearest;
            worstAt = `${eventSlug(event.name)} drift ${drift}`;
          }
          expect(
            nearest,
            `${eventSlug(event.name)} ${view.name} drift ${drift}: nearest caption text box`,
          ).toBeGreaterThanOrEqual(CAPTION_GAP_PX);
          expect(measured.pills.length, "pills read").toBe(2);
          const nearestPill = Math.min(
            ...measured.pills.map((pill) => gap(measured.figure, pill)),
          );
          expect(
            nearestPill,
            `${eventSlug(event.name)} ${view.name} drift ${drift}: nearest progress or label pill`,
          ).toBeGreaterThanOrEqual(PILL_GAP_PX);
          expect(
            measured.figure.l,
            `${eventSlug(event.name)} ${view.name} drift ${drift}: figure's left against the viewport's`,
          ).toBeGreaterThanOrEqual(EDGE_MARGIN_PX - 1);
          expect(
            view.width - measured.figure.r,
            `${eventSlug(event.name)} ${view.name} drift ${drift}: figure's right against the viewport's`,
          ).toBeGreaterThanOrEqual(EDGE_MARGIN_PX - 1);
        }
      }
      expect(cases).toBe(26 * 3 - 2);
      expect(body.l, "figure left").toBeGreaterThanOrEqual(
        WALKER_BODY.left - BODY_SLACK,
      );
      expect(body.r, "figure right").toBeLessThanOrEqual(
        WALKER_BODY.right + BODY_SLACK,
      );
      expect(body.t, "figure top").toBeGreaterThanOrEqual(
        WALKER_BODY.top - BODY_SLACK,
      );
      expect(body.b, "figure bottom").toBeLessThanOrEqual(
        WALKER_BODY.bottom + BODY_SLACK,
      );
      if (process.env.CLEARANCE_OUT) {
        const { appendFileSync } = await import("node:fs");
        appendFileSync(
          process.env.CLEARANCE_OUT,
          `${view.name} cases ${cases} worst ${worst.toFixed(1)} at ${worstAt} figure ${body.l.toFixed(1)}-${body.r.toFixed(1)} x ${body.t.toFixed(1)}-${body.b.toFixed(1)}\n`,
        );
      }
      await context.close();
    });
  }
});
