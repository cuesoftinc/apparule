// See It First stages (spec C85 P5a, §1.8): at 1440, 1180, 834, 744 and 393,
// Light and Dark, in the edition the server was built for, every scene stage
// stands on the page with no box (no border, fill, radius or shadow on the
// track, the stage, its grid or the canvas box), its track is 130svh (120svh
// under 744), its canvas box has the spec size (cols 1 to 7 by stage − 96 at
// desktop, cols 1 to 5 by min(580, stage − 96) at tablet, full width by
// clamp(240, stage − 280, 451) on phones) vertically centred in the stage,
// and its text is centred on the canvas within 8 px and at least 30% of the
// canvas height from 744 up, and starts below the canvas on phones. With
// WebGL, each scene draws on the page ground: the canvas's corner pixel is
// the theme's --ln-ground within 2 per channel. It prints what each rule
// read and fails when a rule reads nothing, unless the rule is PENDING.
import { expect, test, type Page } from "@playwright/test";
import {
  EDITION,
  THEMES,
  VIEWS,
  floors,
  newView,
  openLanding,
  pending,
  pendingLine,
} from "./landing-guard-kit";
import { noWebGL } from "./slideshow-helpers";

const WIDTHS = [1440, 1180, 834, 744, 393] as const;
const SCENE_IDS = ["garment", "body", "runway"] as const;

interface StageRead {
  id: string;
  track: number;
  stage: { top: number; height: number; stickyTop: number };
  canvas: { left: number; right: number; top: number; bottom: number };
  text: { top: number; bottom: number };
  boxed: string[];
}

/** In the page: the geometry and the computed boxes of every scene stage. */
function readStages(): StageRead[] {
  const boxOf = (el: Element, label: string): string[] => {
    const cs = getComputedStyle(el);
    const out: string[] = [];
    for (const side of ["Top", "Right", "Bottom", "Left"] as const)
      if (
        parseFloat(cs.getPropertyValue(`border-${side.toLowerCase()}-width`)) >
          0 &&
        cs.getPropertyValue(`border-${side.toLowerCase()}-style`) !== "none"
      )
        out.push(`${label} has a ${side.toLowerCase()} border`);
    const bg = cs.backgroundColor;
    if (bg !== "rgba(0, 0, 0, 0)" && bg !== "transparent")
      out.push(`${label} has the fill ${bg}`);
    if (cs.backgroundImage !== "none") out.push(`${label} has a background`);
    if (parseFloat(cs.borderTopLeftRadius) > 0)
      out.push(`${label} has a radius`);
    if (cs.boxShadow !== "none") out.push(`${label} has a shadow`);
    return out;
  };
  return [
    ...document.querySelectorAll<HTMLElement>(
      ".landing [data-track^='scene-']",
    ),
  ].map((track) => {
    const stage = track.querySelector<HTMLElement>("[data-stage]")!;
    const grid = stage.firstElementChild as HTMLElement;
    const box = stage.querySelector<HTMLElement>("[data-scene-canvas]")!;
    const text = stage.querySelector<HTMLElement>("[data-scene-text]")!;
    const s = stage.getBoundingClientRect();
    const c = box.getBoundingClientRect();
    const t = text.getBoundingClientRect();
    return {
      id: track.dataset.track ?? "",
      track: track.getBoundingClientRect().height,
      stage: {
        top: s.top,
        height: s.height,
        stickyTop: parseFloat(getComputedStyle(stage).top) || 0,
      },
      canvas: { left: c.left, right: c.right, top: c.top, bottom: c.bottom },
      text: { top: t.top, bottom: t.bottom },
      boxed: [
        ...boxOf(track, "track"),
        ...boxOf(stage, "stage"),
        ...boxOf(grid, "grid"),
        ...boxOf(box, "canvas box"),
      ],
    };
  });
}

/** The spec's canvas box at a viewport (P5): x from, width, height. */
function canvasSpec(width: number, height: number, flip: boolean) {
  const nav = width < 744 ? 56 : 64;
  const stage = height - nav;
  if (width < 744)
    return {
      left: 16,
      width: width - 32,
      height: Math.min(451, Math.max(240, stage - 280)),
    };
  const margin = width < 1180 ? 40 : Math.max(40, (width - 1200) / 2);
  const cols = width < 1180 ? 8 : 12;
  const gutter = width < 1180 ? 20 : 24;
  const content = Math.min(1200, width - 80);
  const col = (content - (cols - 1) * gutter) / cols;
  const span = (k: number) => k * col + (k - 1) * gutter;
  const at = (n: number) => margin + (n - 1) * (col + gutter);
  if (width < 1180)
    return {
      left: flip ? at(4) : at(1),
      width: span(5),
      height: Math.min(580, stage - 96),
    };
  return {
    left: flip ? at(6) : at(1),
    width: span(7),
    height: stage - 96,
  };
}

/** Scrolls one viewport and a half above a track, where its scene loads but its stage is off screen, then waits for its first frame. */
async function drawScene(page: Page, id: string) {
  await page.evaluate((track) => {
    const el = document.querySelector<HTMLElement>(`[data-track="${track}"]`)!;
    window.scrollTo(
      0,
      el.getBoundingClientRect().top + scrollY - innerHeight * 1.5,
    );
  }, id);
  await page
    .locator(`[data-stage="${id}"][data-phase="drawn"]`)
    .waitFor({ state: "attached", timeout: 180_000 });
  await page.evaluate((track) => {
    const el = document.querySelector<HTMLElement>(`[data-track="${track}"]`)!;
    const stage = el.querySelector<HTMLElement>("[data-stage]")!;
    window.scrollTo(
      0,
      el.getBoundingClientRect().top +
        scrollY -
        (parseFloat(getComputedStyle(stage).top) || 0),
    );
  }, id);
  await page.waitForTimeout(1200);
}

for (const width of WIDTHS)
  for (const theme of THEMES)
    test(`See It First ${EDITION} ${VIEWS[width].name} ${theme}: stages with no box, at the spec size, text beside or below the canvas`, async ({
      browser,
    }) => {
      const view = VIEWS[width];
      const { context, page } = await newView(browser, view, theme, {
        motionOff: true,
      });
      await noWebGL(page);
      await openLanding(page);
      console.info(pendingLine("scenes"));
      const out: string[] = [];
      const counts = { stages: 0, boxes: 0, tracks: 0, sizes: 0, texts: 0 };
      const svh = view.height / 100;
      for (const [index, id] of SCENE_IDS.entries()) {
        // pin the stage, then read it
        await page.evaluate((track) => {
          const el = document.querySelector<HTMLElement>(
            `[data-track="scene-${track}"]`,
          );
          if (!el) return;
          const stage = el.querySelector<HTMLElement>("[data-stage]")!;
          window.scrollTo(
            0,
            el.getBoundingClientRect().top +
              scrollY -
              (parseFloat(getComputedStyle(stage).top) || 0) +
              20,
          );
        }, id);
        await page.waitForTimeout(100);
        const all = await page.evaluate(readStages);
        const s = all.find((x) => x.id === `scene-${id}`);
        if (!s) {
          out.push(`scene-${id}: no stage`);
          continue;
        }
        counts.stages += 1;
        counts.boxes += 1;
        out.push(...s.boxed.map((b) => `scene-${id}: ${b}`));
        // the track
        counts.tracks += 1;
        const track = (width < 744 ? 120 : 130) * svh;
        if (Math.abs(s.track - track) > 1)
          out.push(
            `scene-${id}: track ${s.track.toFixed(1)} px, not ${track.toFixed(1)}`,
          );
        // the stage pins under the nav and is one screen minus the nav
        const nav = width < 744 ? 56 : 64;
        if (Math.abs(s.stage.stickyTop - nav) > 0.5)
          out.push(
            `scene-${id}: stage pins at ${s.stage.stickyTop}, not ${nav}`,
          );
        if (Math.abs(s.stage.height - (view.height - nav)) > 1)
          out.push(
            `scene-${id}: stage ${s.stage.height.toFixed(1)} tall, not ${view.height - nav}`,
          );
        // the canvas box at its spec size, centred in the stage from 744
        counts.sizes += 1;
        const spec = canvasSpec(width, view.height, index === 1);
        const cw = s.canvas.right - s.canvas.left;
        const ch = s.canvas.bottom - s.canvas.top;
        if (Math.abs(s.canvas.left - spec.left) > 1)
          out.push(
            `scene-${id}: canvas starts at ${s.canvas.left.toFixed(1)}, not ${spec.left.toFixed(1)}`,
          );
        if (Math.abs(cw - spec.width) > 1 || Math.abs(ch - spec.height) > 1)
          out.push(
            `scene-${id}: canvas ${cw.toFixed(1)} × ${ch.toFixed(1)}, not ${spec.width.toFixed(1)} × ${spec.height.toFixed(1)}`,
          );
        const canvasMid = (s.canvas.top + s.canvas.bottom) / 2;
        const textMid = (s.text.top + s.text.bottom) / 2;
        counts.texts += 1;
        if (width >= 744) {
          const stageMid = s.stage.top + s.stage.height / 2;
          if (Math.abs(canvasMid - stageMid) > 1)
            out.push(
              `scene-${id}: canvas centre ${canvasMid.toFixed(1)}, stage centre ${stageMid.toFixed(1)}`,
            );
          if (Math.abs(textMid - canvasMid) > 8)
            out.push(
              `scene-${id}: text centre ${textMid.toFixed(1)} is ${Math.abs(textMid - canvasMid).toFixed(1)} px off the canvas centre`,
            );
          const share = (s.text.bottom - s.text.top) / ch;
          const key = `scenes.text-share.${width}.scene-${id}`;
          if (share >= 0.3 && pending(key))
            out.push(`${key} passes: delete its PENDING line`);
          if (share < 0.3 && !pending(key))
            out.push(
              `scene-${id}: text is ${(share * 100).toFixed(0)}% of the canvas height, under 30%`,
            );
        } else if (s.text.top < s.canvas.bottom + 19)
          out.push(
            `scene-${id}: text top ${s.text.top.toFixed(1)} is not 20 below the canvas bottom ${s.canvas.bottom.toFixed(1)}`,
          );
      }
      const { empty, stale } = floors("scenes", counts);
      out.push(...empty, ...stale);
      console.info(
        `See It First ${EDITION} ${view.name} ${theme}: read ${JSON.stringify(counts)}; ${out.length} findings`,
      );
      expect(counts.stages, "stages read").toBe(3);
      expect(out).toEqual([]);
      await context.close();
    });

// The clear colour is the page ground (§1.8). WebGL here is the headless
// software renderer, which draws the clear colour exactly.
for (const width of [1440, 834, 393] as const)
  for (const theme of THEMES)
    test(`See It First ${EDITION} ${VIEWS[width].name} ${theme}: each scene clears to the page ground and fades in over its poster`, async ({
      browser,
    }) => {
      test.setTimeout(8 * 60_000);
      const view = VIEWS[width];
      const { context, page } = await newView(browser, view, theme);
      await openLanding(page);
      console.info(pendingLine("scenes.clear"));
      const out: string[] = [];
      let read = 0;
      for (const id of SCENE_IDS) {
        const stageId = `scene-${id}`;
        // before it draws, the start poster waits under the transparent canvas
        const before = await page.evaluate((sid) => {
          const stage = document.querySelector<HTMLElement>(
            `[data-stage="${sid}"]`,
          )!;
          const canvas = stage.querySelector("canvas");
          return {
            phase: stage.dataset.phase,
            canvas: !!canvas,
            start: stage.querySelectorAll("img[data-scene-poster='start']")
              .length,
          };
        }, stageId);
        if (!before.canvas) out.push(`${stageId}: no canvas with WebGL`);
        if (before.phase === "waiting" && before.start !== 2)
          out.push(`${stageId}: no start poster while the scene loads`);
        await drawScene(page, stageId);
        const pixel = await page.evaluate((sid) => {
          const stage = document.querySelector<HTMLElement>(
            `[data-stage="${sid}"]`,
          )!;
          const canvas = stage.querySelector("canvas")!;
          const ctx = canvas.getContext("2d")!;
          const [r, g, b] = ctx.getImageData(2, 2, 1, 1).data;
          const probe = document.createElement("span");
          probe.style.color = "var(--ln-ground)";
          stage.appendChild(probe);
          const ground = getComputedStyle(probe).color;
          probe.remove();
          return {
            corner: [r, g, b],
            ground: (ground.match(/\d+(\.\d+)?/g) ?? [])
              .slice(0, 3)
              .map(Number),
            opacity: getComputedStyle(canvas).opacity,
          };
        }, stageId);
        read += 1;
        if (pixel.opacity !== "1")
          out.push(`${stageId}: the drawn canvas has opacity ${pixel.opacity}`);
        const off = pixel.corner.some(
          (v, i) => Math.abs(v - (pixel.ground[i] ?? -99)) > 2,
        );
        const key = `scenes.clear.${id}`;
        if (off && !pending(key))
          out.push(
            `${stageId}: clears to rgb(${pixel.corner.join(", ")}), not the ground rgb(${pixel.ground.join(", ")})`,
          );
        if (!off && pending(key))
          out.push(`${key} passes: delete its PENDING line`);
      }
      console.info(
        `See It First clear ${EDITION} ${view.name} ${theme}: read ${read} scenes; ${out.length} findings`,
      );
      expect(read, "scenes read").toBe(3);
      expect(out).toEqual([]);
      await context.close();
    });
