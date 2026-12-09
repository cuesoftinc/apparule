// The caption scrim has no visible edge: laid over flat white, the strongest
// scrim the events carry steps by no more luminance per 8 px, up or sideways,
// than the model draws (src/data/caption-scrim.ts) plus the dither a gradient
// adds, in Chromium and WebKit, in Light and Dark, at five widths, with nothing
// of it left at the top of the stage.
import { appendFileSync } from "node:fs";
import { expect, test, type Page } from "@playwright/test";
import {
  CAPTION_SCRIM_STRENGTH,
  GRADIENT_DITHER_LEVELS,
  scrimStepOverWhite,
} from "../src/data/caption-scrim";
import { SCRIM_DARK, SCRIM_LIGHT } from "../src/data/fashion-legibility";
import { slideshowEvents, todayIso } from "../src/data/fashion-events";
import { WIDTHS, open, raw, scrollToStep } from "./slideshow-helpers";

const TOP = Math.max(...Object.values(CAPTION_SCRIM_STRENGTH));
const HIDE = `[data-testid="fashion-picture"],[data-testid="fashion-walker"],[data-testid="fashion-meta"],[data-testid="fashion-caption"],nextjs-portal{visibility:hidden !important}[data-testid="fashion-stage"]{background:#fff !important}[data-testid="fashion-scrim"]{--scrim-a:${TOP} !important}`;

async function stageRect(page: Page) {
  return page.getByTestId("fashion-stage").evaluate((node) => {
    const r = node.getBoundingClientRect();
    return { top: r.top, bottom: r.bottom, left: r.left, right: r.right };
  });
}

for (const view of WIDTHS) {
  for (const scheme of ["light", "dark"] as const) {
    test(`${view.name}, ${scheme}: the strongest scrim steps over flat white by no more than the model plus ${GRADIENT_DITHER_LEVELS} dither levels per 8 px, up or sideways, and leaves nothing at the top`, async ({
      browser,
      baseURL,
    }, info) => {
      const { context, page } = await open(
        browser,
        baseURL,
        view,
        scheme,
        HIDE,
      );
      const order = slideshowEvents(todayIso());
      for (const i of [0, 12, order.length - 1]) {
        await scrollToStep(page, i);
        await page.waitForTimeout(200);
        const stage = await stageRect(page);
        const shot = await raw(page, {
          x: 0,
          y: 0,
          width: view.width,
          height: view.height,
        });
        const lum = (x: number, y: number) => {
          const k = (y * shot.width + x) * 3;
          return (
            0.2126 * shot.data[k] +
            0.7152 * shot.data[k + 1] +
            0.0722 * shot.data[k + 2]
          );
        };
        const top = Math.round(stage.top);
        const bottom = Math.round(stage.bottom) - 40;
        const left = Math.round(stage.left);
        const right = Math.round(stage.right);
        let up = 0;
        let across = 0;
        let reads = 0;
        for (const frac of [0.08, 0.3, 0.5]) {
          const x = Math.round(left + (right - left) * frac);
          for (let y = top + 8; y < bottom; y++) {
            up = Math.max(up, Math.abs(lum(x, y) - lum(x, y - 8)));
            reads += 1;
          }
        }
        for (const rise of [60, 120, 40]) {
          const y = Math.round(stage.bottom) - rise;
          for (let x = left + 8; x < right - 8; x++) {
            across = Math.max(across, Math.abs(lum(x, y) - lum(x - 8, y)));
            reads += 1;
          }
        }
        const model = scrimStepOverWhite(
          stage.right - stage.left,
          stage.bottom - stage.top,
          TOP,
          scheme === "light" ? SCRIM_LIGHT : SCRIM_DARK,
        );
        const label = `${order[i].name} ${view.name} ${scheme} ${info.project.name}`;
        if (process.env.STEP_OUT) {
          appendFileSync(
            process.env.STEP_OUT,
            `${info.project.name} ${scheme} ${view.width} ${i} up ${up.toFixed(2)} across ${across.toFixed(2)} model ${model.toFixed(2)} extra ${(Math.max(up, across) - model).toFixed(2)}\n`,
          );
        }
        expect(reads, label).toBeGreaterThan(1000);
        expect(up, `${label} up`).toBeLessThanOrEqual(
          model + GRADIENT_DITHER_LEVELS,
        );
        expect(across, `${label} across`).toBeLessThanOrEqual(
          model + GRADIENT_DITHER_LEVELS,
        );
        expect(lum(left + 30, top + 2), `${label} top`).toBeGreaterThanOrEqual(
          254,
        );
      }
      await context.close();
    });
  }
}
