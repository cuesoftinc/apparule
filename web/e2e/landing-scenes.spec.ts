// See It First stages (Figma "Stage · …" frames, C85 P5a, §1.8). At 1440,
// 1180, 834, 744 and 393, Light and Dark, in the edition the server was built
// for, every scene stage is the site's own card (the raised fill, the hairline
// border and the card radius, nothing on the track, the stage or the slot's
// holder) holding a rounded picture slot (16 px, the page ground inside) and
// the text; its track is the stage plus 70svh of scrub, and the slot keeps
// its band's poster shape at its spec size (58% of the card's inside from
// 1180, half of it from 744, the full inside on phones), centred in the card
// and in the stage from 744. The section lead sits one header gap above the
// first card and the cards one block gap apart. The text is centred on the
// slot within 8 px and fills at least 30% of its height from 744 up, starts
// below it on phones, and no title or sentence ends on one word. At
// non-design viewports the slot keeps its poster's shape too.
// With WebGL (the headless software renderer): each scene clears to the page
// ground; a poster never changes while its stage is within a viewport of the
// screen; the finished poster frames the figure as the live canvas does; and
// every 10% of a track changes the picture.
// Each test prints what each rule read and fails when a rule reads nothing,
// unless the rule is PENDING.
import { existsSync, readFileSync } from "node:fs";
import path from "node:path";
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
  type View,
} from "./landing-guard-kit";
import { IPAD_UA, IPHONE_UA, noWebGL } from "./slideshow-helpers";

const WIDTHS = [1440, 1180, 834, 744, 393] as const;
const SCENE_IDS = ["garment", "body", "runway"] as const;
/** The scenes drawn on a canvas; the runway is a video the scroll scrubs. */
const CANVAS_IDS = ["garment", "body"] as const;
/** The runway clip's shape: 720 × 1280. */
const VIDEO_ASPECT = 720 / 1280;

/** The band's canvas shape: the poster's width over its height (§1.8, A3). */
const ASPECT = { phone: 722 / 902, tablet: 928 / 1160, desktop: 1380 / 1480 };

interface StageRead {
  id: string;
  track: { top: number; height: number };
  stage: { top: number; height: number; stickyTop: number };
  span: { left: number; right: number };
  card: { left: number; right: number; top: number; bottom: number };
  canvas: { left: number; right: number; top: number; bottom: number };
  slot: string[];
  text: { top: number; bottom: number };
  poster: { natural: number } | null;
  boxed: string[];
  lines: { what: string; words: number; last: string }[];
  scrolled: number;
}

/** In the page: the geometry, the computed boxes and the line breaks of every scene stage. */
function readStages(): StageRead[] {
  const boxOf = (el: Element, label: string): string[] => {
    const cs = getComputedStyle(el);
    const out: string[] = [];
    for (const side of ["top", "right", "bottom", "left"] as const)
      if (
        parseFloat(cs.getPropertyValue(`border-${side}-width`)) > 0 &&
        cs.getPropertyValue(`border-${side}-style`) !== "none"
      )
        out.push(`${label} has a ${side} border`);
    const bg = cs.backgroundColor;
    if (bg !== "rgba(0, 0, 0, 0)" && bg !== "transparent")
      out.push(`${label} has the fill ${bg}`);
    if (cs.backgroundImage !== "none") out.push(`${label} has a background`);
    if (parseFloat(cs.borderTopLeftRadius) > 0)
      out.push(`${label} has a radius`);
    if (cs.boxShadow !== "none") out.push(`${label} has a shadow`);
    return out;
  };
  // the words of an element, grouped by the line they sit on
  const linesOf = (el: Element) => {
    const words: { top: number; word: string }[] = [];
    const walker = document.createTreeWalker(el, NodeFilter.SHOW_TEXT);
    for (let node = walker.nextNode(); node; node = walker.nextNode()) {
      const text = node.textContent ?? "";
      for (const m of text.matchAll(/\S+/g)) {
        const range = document.createRange();
        range.setStart(node, m.index);
        range.setEnd(node, m.index + m[0].length);
        words.push({ top: range.getBoundingClientRect().top, word: m[0] });
      }
    }
    const lines: string[][] = [];
    let top = 0;
    for (const w of words) {
      if (lines.length === 0 || Math.abs(w.top - top) > 4) {
        lines.push([]);
        top = w.top;
      }
      lines[lines.length - 1].push(w.word);
    }
    return lines;
  };
  // the card is the site's card, the slot a rounded picture on the page ground
  const cardRead = (card: Element, slot: Element): string[] => {
    const out: string[] = [];
    const cs = getComputedStyle(card);
    const probe = (name: string) => {
      const el = document.createElement("span");
      el.style.color = `var(${name})`;
      document.querySelector(".landing")!.appendChild(el);
      const color = getComputedStyle(el).color;
      el.remove();
      return color;
    };
    const radius = (name: string) => {
      const el = document.createElement("span");
      el.style.borderTopLeftRadius = `var(${name})`;
      document.querySelector(".landing")!.appendChild(el);
      const value = getComputedStyle(el).borderTopLeftRadius;
      el.remove();
      return value;
    };
    if (cs.backgroundColor !== probe("--ln-raised"))
      out.push(`card fill ${cs.backgroundColor}, not the raised fill`);
    if (
      cs.borderTopColor !== probe("--ln-line") ||
      parseFloat(cs.borderTopWidth) !== 1
    )
      out.push("card border is not the 1 px hairline");
    if (cs.borderTopLeftRadius !== radius("--ln-radius-card"))
      out.push(`card radius ${cs.borderTopLeftRadius}, not the card radius`);
    const ss = getComputedStyle(slot);
    if (ss.borderTopLeftRadius !== "16px")
      out.push(`slot radius ${ss.borderTopLeftRadius}, not 16px`);
    if (ss.backgroundColor !== probe("--ln-ground"))
      out.push(`slot fill ${ss.backgroundColor}, not the page ground`);
    if (ss.maskImage !== "none" && ss.maskImage !== "")
      out.push("slot still fades its edges");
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
    const span = box.parentElement!;
    const text = stage.querySelector<HTMLElement>("[data-scene-text]")!;
    const r = track.getBoundingClientRect();
    const s = stage.getBoundingClientRect();
    const sp = span.getBoundingClientRect();
    const c = box.getBoundingClientRect();
    const cardRect = grid.getBoundingClientRect();
    const t = text.getBoundingClientRect();
    const img = [
      ...box.querySelectorAll<HTMLImageElement>("img[data-scene-poster]"),
    ].find((i) => i.offsetWidth > 0 && i.naturalWidth > 0);
    const lines = [...text.querySelectorAll("h3, p")].map((el) => {
      const ls = linesOf(el);
      return {
        what: el.tagName === "H3" ? "title" : "sentence",
        words: ls.flat().length,
        last: ls.length > 1 ? ls[ls.length - 1].join(" ") : "",
      };
    });
    return {
      id: track.dataset.track ?? "",
      track: { top: r.top, height: r.height },
      stage: {
        top: s.top,
        height: s.height,
        stickyTop: parseFloat(getComputedStyle(stage).top) || 0,
      },
      span: { left: sp.left, right: sp.right },
      card: {
        left: cardRect.left,
        right: cardRect.right,
        top: cardRect.top,
        bottom: cardRect.bottom,
      },
      canvas: { left: c.left, right: c.right, top: c.top, bottom: c.bottom },
      slot: cardRead(grid, box),
      text: { top: t.top, bottom: t.bottom },
      poster: img ? { natural: img.naturalWidth / img.naturalHeight } : null,
      boxed: [
        ...boxOf(track, "track"),
        ...boxOf(stage, "stage"),
        ...boxOf(span, "span"),
      ],
      lines,
      scrolled: scrollY,
    };
  });
}

/** The spec's slot at a viewport: its holder, its shape, and its size there (P5, §1.8). */
function canvasSpec(
  width: number,
  height: number,
  flip: boolean,
  video = false,
) {
  const nav = width < 744 ? 56 : 64;
  const stage = height - nav;
  const desktop = width >= 1180;
  const margin = desktop
    ? Math.max(40, (width - 1200) / 2)
    : width < 744
      ? 16
      : 40;
  const cardLeft = margin;
  const cardW = desktop ? Math.min(1200, width - 80) : width - 2 * margin;
  const pad = width < 744 ? 16 : 24;
  const inside = cardW - 2 * pad - 2;
  if (width < 744) {
    const hmax = Math.min(451, Math.max(240, stage - 312));
    const aspect = video ? VIDEO_ASPECT : ASPECT.phone;
    const w = Math.min(inside, hmax * aspect);
    return {
      band: "phone" as const,
      cardLeft,
      cardW,
      left: cardLeft + 1 + pad + (inside - w) / 2,
      width: w,
      height: w / aspect,
    };
  }
  const aspect = video
    ? VIDEO_ASPECT
    : desktop
      ? ASPECT.desktop
      : ASPECT.tablet;
  const frac = desktop ? 0.58 : 0.5;
  const w = Math.min(inside * frac, (stage - 74) * aspect);
  return {
    band: desktop ? ("desktop" as const) : ("tablet" as const),
    cardLeft,
    cardW,
    left: flip ? cardLeft + cardW - 1 - pad - w : cardLeft + 1 + pad,
    width: w,
    height: w / aspect,
  };
}

/** The ground colour of the page in its theme, as [r, g, b]. */
async function groundOf(page: Page): Promise<number[]> {
  return page.evaluate(() => {
    const probe = document.createElement("span");
    probe.style.color = "var(--ln-ground)";
    document.querySelector(".landing")!.appendChild(probe);
    const ground = getComputedStyle(probe).color;
    probe.remove();
    return (ground.match(/\d+(\.\d+)?/g) ?? []).slice(0, 3).map(Number);
  });
}

/** Puts a scene's stage at a progress of its track (0 pins it, 1 is its last pinned frame). */
async function toProgress(page: Page, id: string, progress: number) {
  await page.evaluate(
    ([sid, p]) => {
      const el = document.querySelector<HTMLElement>(
        `[data-track="scene-${sid}"]`,
      )!;
      const stage = el.querySelector<HTMLElement>("[data-stage]")!;
      const top =
        el.getBoundingClientRect().top +
        scrollY -
        (parseFloat(getComputedStyle(stage).top) || 0);
      window.scrollTo(
        0,
        top + Math.max(0, el.offsetHeight - stage.offsetHeight) * Number(p),
      );
    },
    [id, progress] as const,
  );
}

/** Waits until a scene's canvas stops changing: the smoothing has reached the scroll position (the software renderer draws slowly). */
async function settled(page: Page, id: string) {
  let last = "";
  for (let i = 0; i < 120; i += 1) {
    await page.waitForTimeout(250);
    const now = await page.evaluate((sid) => {
      const c = document.querySelector<HTMLCanvasElement>(
        `[data-track="scene-${sid}"] canvas`,
      );
      if (!c) return "";
      const o = document.createElement("canvas");
      o.width = 48;
      o.height = 48;
      const ctx = o.getContext("2d")!;
      ctx.drawImage(c, 0, 0, 48, 48);
      return Array.from(ctx.getImageData(0, 0, 48, 48).data).join(",");
    }, id);
    if (now && now === last) return;
    last = now;
  }
  throw new Error(`scene-${id} never settled`);
}

for (const width of WIDTHS)
  for (const theme of THEMES)
    test(`See It First ${EDITION} ${VIEWS[width].name} ${theme}: stages as the site's framed card, the slot at the spec size and shape, text beside or below it`, async ({
      browser,
    }) => {
      test.setTimeout(3 * 60_000);
      const view = VIEWS[width];
      const { context, page } = await newView(browser, view, theme, {
        motionOff: true,
      });
      await noWebGL(page);
      await openLanding(page);
      console.info(pendingLine("scenes"));
      const out: string[] = [];
      const counts = {
        stages: 0,
        boxes: 0,
        tracks: 0,
        sizes: 0,
        shapes: 0,
        texts: 0,
        wraps: 0,
        gaps: 0,
      };
      const svh = view.height / 100;
      const nav = width < 744 ? 56 : 64;
      const reads: StageRead[] = [];
      for (const [index, id] of SCENE_IDS.entries()) {
        // pin the stage, wait for its poster, then read it
        await toProgress(page, id, 0.02);
        await page
          .locator(
            `[data-track="scene-${id}"] img[data-scene-poster="end"]:visible`,
          )
          .evaluate((img: HTMLImageElement) => img.decode().catch(() => {}));
        await page.waitForTimeout(100);
        const s = (await page.evaluate(readStages)).find(
          (x) => x.id === `scene-${id}`,
        );
        if (!s) {
          out.push(`scene-${id}: no stage`);
          continue;
        }
        reads.push(s);
        counts.stages += 1;
        counts.boxes += 1;
        out.push(...s.boxed.map((b) => `scene-${id}: ${b}`));
        out.push(...s.slot.map((b) => `scene-${id}: ${b}`));
        // the track
        counts.tracks += 1;
        // the track is its stage (the card's own height) and 70svh of scrub
        const track = s.stage.height + 70 * svh;
        if (Math.abs(s.track.height - track) > 1)
          out.push(
            `scene-${id}: track ${s.track.height.toFixed(1)} px, not ${track.toFixed(1)}`,
          );
        // the stage is the card's height, and pins under the nav: centred in the screen from 744, 12 px under the nav on phones
        if (Math.abs(s.stage.height - (s.card.bottom - s.card.top)) > 1)
          out.push(
            `scene-${id}: stage ${s.stage.height.toFixed(1)} tall, its card ${(s.card.bottom - s.card.top).toFixed(1)}`,
          );
        const pin =
          width < 744
            ? nav + 12
            : nav + Math.max(12, (view.height - nav - s.stage.height) / 2);
        if (Math.abs(s.stage.stickyTop - pin) > 1)
          out.push(
            `scene-${id}: stage pins at ${s.stage.stickyTop}, not ${pin.toFixed(1)}`,
          );
        // the canvas box at its spec size, centred in its span and, from 744, in the stage
        counts.sizes += 1;
        const spec = canvasSpec(
          width,
          view.height,
          index === 1,
          id === "runway",
        );
        const cw = s.canvas.right - s.canvas.left;
        const ch = s.canvas.bottom - s.canvas.top;
        if (
          Math.abs(s.card.left - spec.cardLeft) > 1 ||
          Math.abs(s.card.right - s.card.left - spec.cardW) > 1
        )
          out.push(
            `scene-${id}: card ${s.card.left.toFixed(1)} to ${s.card.right.toFixed(1)}, not ${spec.cardLeft.toFixed(1)} to ${(spec.cardLeft + spec.cardW).toFixed(1)}`,
          );
        if (Math.abs(s.canvas.left - spec.left) > 1)
          out.push(
            `scene-${id}: canvas starts at ${s.canvas.left.toFixed(1)}, not ${spec.left.toFixed(1)}`,
          );
        if (Math.abs(cw - spec.width) > 1 || Math.abs(ch - spec.height) > 1)
          out.push(
            `scene-${id}: canvas ${cw.toFixed(1)} × ${ch.toFixed(1)}, not ${spec.width.toFixed(1)} × ${spec.height.toFixed(1)}`,
          );
        // the box keeps its poster's shape, so the poster frames the figure as the canvas does
        if (s.poster) {
          counts.shapes += 1;
          const shape = cw / ch;
          if (Math.abs(shape / s.poster.natural - 1) > 0.005)
            out.push(
              `scene-${id}: canvas shape ${shape.toFixed(4)}, its poster ${s.poster.natural.toFixed(4)}`,
            );
          const posterShape =
            id === "runway" ? VIDEO_ASPECT : ASPECT[spec.band];
          if (Math.abs(s.poster.natural - posterShape) > 0.005)
            out.push(
              `scene-${id}: the ${spec.band} poster is ${s.poster.natural.toFixed(4)}, not ${posterShape.toFixed(4)}`,
            );
        } else out.push(`scene-${id}: no poster shows`);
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
        // no title or sentence leaves one word on its last line (a title of
        // three words or fewer may break two and one)
        for (const line of s.lines) {
          counts.wraps += 1;
          if (!line.last) continue;
          const alone = line.last.split(" ").length === 1;
          if (alone && (line.what === "sentence" || line.words > 3))
            out.push(
              `scene-${id}: its ${line.what} ends on "${line.last}" alone`,
            );
        }
      }
      // the lead one header gap above the first canvas, the canvases one block gap apart
      const rhythm = await page.evaluate(() => {
        const header = document.querySelector("#scenes header")!;
        const tokens = getComputedStyle(document.querySelector(".landing")!);
        return {
          header: header.getBoundingClientRect().bottom + scrollY,
          headerGap: parseFloat(tokens.getPropertyValue("--ln-header-gap")),
          blockGap: parseFloat(tokens.getPropertyValue("--ln-block-gap")),
        };
      });
      const doc = reads.map((s) => {
        // where the canvas sits in its stage, at the track's start and end
        const inStage = s.card.top - s.stage.top;
        const top = s.track.top + s.scrolled;
        return {
          first: top + inStage,
          last:
            top +
            s.track.height -
            s.stage.height +
            inStage +
            (s.card.bottom - s.card.top),
          textBottom:
            top +
            s.track.height -
            s.stage.height +
            (s.card.bottom - s.stage.top),
        };
      });
      if (doc.length === 3) {
        counts.gaps += 1;
        const lead = doc[0].first - rhythm.header;
        if (Math.abs(lead - rhythm.headerGap) > 1)
          out.push(
            `the first card is ${lead.toFixed(1)} under the section lead, not the header gap ${rhythm.headerGap}`,
          );
        for (let i = 1; i < doc.length; i += 1) {
          counts.gaps += 1;
          // on phones the text under the canvas comes first
          const above = width < 744 ? doc[i - 1].textBottom : doc[i - 1].last;
          const gap = doc[i].first - above;
          const ok =
            width < 744
              ? gap >= rhythm.blockGap - 1 && gap <= rhythm.blockGap + 120
              : Math.abs(gap - rhythm.blockGap) <= 1;
          if (!ok)
            out.push(
              `scene ${i + 1}'s card is ${gap.toFixed(1)} under scene ${i}, not the block gap ${rhythm.blockGap}`,
            );
        }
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

// Away from the design viewports the canvas box still has its band's poster
// shape and size, and fits its span and the stage.
const ODD_VIEWS: View[] = [
  { name: "laptop 1280 × 720", width: 1280, height: 720, touch: false },
  { name: "desktop 1920 × 1080", width: 1920, height: 1080, touch: false },
  {
    name: "iPad landscape 1024 × 768",
    width: 1024,
    height: 768,
    touch: true,
    userAgent: IPAD_UA,
  },
  {
    name: "iPhone 375 × 667",
    width: 375,
    height: 667,
    touch: true,
    userAgent: IPHONE_UA,
  },
];
for (const view of ODD_VIEWS)
  test(`See It First ${EDITION} ${view.name}: every canvas box keeps its poster's shape`, async ({
    browser,
  }) => {
    const { context, page } = await newView(browser, view, "light", {
      motionOff: true,
    });
    await noWebGL(page);
    await openLanding(page);
    const out: string[] = [];
    let read = 0;
    for (const [index, id] of SCENE_IDS.entries()) {
      await toProgress(page, id, 0.02);
      await page
        .locator(
          `[data-track="scene-${id}"] img[data-scene-poster="end"]:visible`,
        )
        .evaluate((img: HTMLImageElement) => img.decode().catch(() => {}));
      const s = (await page.evaluate(readStages)).find(
        (x) => x.id === `scene-${id}`,
      );
      if (!s?.poster) {
        out.push(`scene-${id}: no poster shows`);
        continue;
      }
      read += 1;
      const spec = canvasSpec(
        view.width,
        view.height,
        index === 1,
        id === "runway",
      );
      const cw = s.canvas.right - s.canvas.left;
      const ch = s.canvas.bottom - s.canvas.top;
      if (Math.abs(cw / ch / s.poster.natural - 1) > 0.005)
        out.push(
          `scene-${id}: canvas ${cw.toFixed(1)} × ${ch.toFixed(1)}, its poster's shape ${s.poster.natural.toFixed(4)}`,
        );
      if (
        Math.abs(cw - spec.width) > 1 ||
        Math.abs(s.canvas.left - spec.left) > 1
      )
        out.push(
          `scene-${id}: canvas ${s.canvas.left.toFixed(1)} + ${cw.toFixed(1)}, not ${spec.left.toFixed(1)} + ${spec.width.toFixed(1)}`,
        );
      if (
        s.canvas.top < s.stage.top - 0.5 ||
        s.canvas.bottom > s.stage.top + s.stage.height + 0.5
      )
        out.push(`scene-${id}: the canvas leaves its stage`);
    }
    console.info(
      `See It First shapes ${EDITION} ${view.name}: read ${read} canvases; ${out.length} findings`,
    );
    expect(read, "canvases read").toBe(3);
    expect(out).toEqual([]);
    await context.close();
  });

// D4 (P5): the finished body scene's figure boxes keep their clearances, read
// from A3's bounding-box file beside the posters.
test("See It First: the finished body scene keeps the D4 clearances", () => {
  const file = path.join(
    process.cwd(),
    "public/landing/scenes/body-end-bounds.json",
  );
  console.info(pendingLine("scenes.d4"));
  const out: string[] = [];
  const counts = { d4: 0 };
  if (existsSync(file)) {
    const bands = JSON.parse(readFileSync(file, "utf8")) as Record<
      string,
      {
        width: number;
        height: number;
        boxes: { name: string; x: number; y: number; w: number; h: number }[];
        photos: { x: number; y: number; w: number; h: number }[];
      }
    >;
    for (const [band, b] of Object.entries(bands)) {
      counts.d4 += 1;
      const front = b.boxes.find((x) => x.name === "front");
      if (!front || Math.abs(front.h / b.height - 0.7) > 0.03)
        out.push(`${band}: the front body is not 70% of the height`);
      for (const [i, a] of b.boxes.entries()) {
        if (
          a.x < 16 ||
          a.y < 16 ||
          a.x + a.w > b.width - 16 ||
          a.y + a.h > b.height - 16
        )
          out.push(`${band}: ${a.name} is within 16 px of the edge`);
        for (const c of b.boxes.slice(i + 1))
          if (
            a.x < c.x + c.w + 16 &&
            c.x < a.x + a.w + 16 &&
            a.y < c.y + c.h + 16 &&
            c.y < a.y + a.h + 16
          )
            out.push(`${band}: ${a.name} and ${c.name} are closer than 16 px`);
      }
      for (const p of b.photos)
        if (p.x < 0 || p.y < 0 || p.x + p.w > b.width || p.y + p.h > b.height)
          out.push(`${band}: an input photo leaves the canvas`);
    }
  }
  const { empty, stale } = floors("scenes", counts);
  out.push(...empty, ...stale);
  console.info(
    `See It First D4: read ${JSON.stringify(counts)}; ${out.length} findings`,
  );
  expect(out).toEqual([]);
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
      const ground = await groundOf(page);
      for (const id of CANVAS_IDS) {
        const stageId = `scene-${id}`;
        await page.evaluate((track) => {
          const el = document.querySelector<HTMLElement>(
            `[data-track="${track}"]`,
          )!;
          window.scrollTo(
            0,
            el.getBoundingClientRect().top + scrollY - innerHeight * 2.5,
          );
        }, stageId);
        await page.waitForTimeout(300);
        // far below the screen, the start poster waits under the transparent canvas
        const before = await page.evaluate((sid) => {
          const stage = document.querySelector<HTMLElement>(
            `[data-stage="${sid}"]`,
          )!;
          return {
            phase: stage.dataset.phase,
            canvas: !!stage.querySelector("canvas"),
            poster: stage.querySelector<HTMLElement>("[data-scene-canvas]")!
              .dataset.poster,
          };
        }, stageId);
        if (!before.canvas) out.push(`${stageId}: no canvas with WebGL`);
        if (before.phase !== "drawn" && before.poster !== "start")
          out.push(
            `${stageId}: the ${before.poster} poster, not the start, while the scene loads far below`,
          );
        await page.evaluate((track) => {
          const el = document.querySelector<HTMLElement>(
            `[data-track="${track}"]`,
          )!;
          window.scrollTo(
            0,
            el.getBoundingClientRect().top + scrollY - innerHeight * 1.5,
          );
        }, stageId);
        await page
          .locator(`[data-stage="${stageId}"][data-phase="drawn"]`)
          .waitFor({ state: "attached", timeout: 180_000 });
        await toProgress(page, id, 0);
        await settled(page, id);
        const pixel = await page.evaluate((sid) => {
          const stage = document.querySelector<HTMLElement>(
            `[data-stage="${sid}"]`,
          )!;
          const canvas = stage.querySelector("canvas")!;
          const ctx = canvas.getContext("2d")!;
          const [r, g, b] = ctx.getImageData(2, 2, 1, 1).data;
          return {
            corner: [r, g, b],
            opacity: getComputedStyle(canvas).opacity,
          };
        }, stageId);
        read += 1;
        if (pixel.opacity !== "1")
          out.push(`${stageId}: the drawn canvas has opacity ${pixel.opacity}`);
        const off = pixel.corner.some(
          (v, i) => Math.abs(v - (ground[i] ?? -99)) > 2,
        );
        const key = `scenes.clear.${id}`;
        if (off && !pending(key))
          out.push(
            `${stageId}: clears to rgb(${pixel.corner.join(", ")}), not the ground rgb(${ground.join(", ")})`,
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

/** Records, in the page, every change of a scene's poster with where its stage was. */
async function watchPosters(page: Page) {
  await page.addInitScript(() => {
    const log: {
      id: string;
      poster: string;
      top: number;
      bottom: number;
      vh: number;
    }[] = [];
    (window as unknown as { __posters: typeof log }).__posters = log;
    const seen = new WeakMap<Element, string>();
    const note = () => {
      for (const box of document.querySelectorAll<HTMLElement>(
        "[data-scene-canvas]",
      )) {
        const shown = box.querySelector("img[data-scene-poster='start']")
          ? `start:${box.dataset.poster}`
          : `end:${box.dataset.poster}`;
        if (seen.get(box) === shown) continue;
        const first = !seen.has(box);
        seen.set(box, shown);
        if (first && shown === "end:end") continue;
        const stage = box.closest<HTMLElement>("[data-stage]")!;
        const r = stage.getBoundingClientRect();
        log.push({
          id: stage.dataset.stage ?? "",
          poster: shown,
          top: r.top,
          bottom: r.bottom,
          vh: innerHeight,
        });
      }
    };
    new MutationObserver(note).observe(document, {
      subtree: true,
      childList: true,
      attributes: true,
      attributeFilter: ["data-poster"],
    });
  });
}

/** The poster changes that happened while the stage was within one viewport of the screen. */
async function rewinds(page: Page): Promise<{ all: number; near: string[] }> {
  const log = await page.evaluate(
    () =>
      (
        window as unknown as {
          __posters: {
            id: string;
            poster: string;
            top: number;
            bottom: number;
            vh: number;
          }[];
        }
      ).__posters,
  );
  return {
    all: log.length,
    near: log
      .filter((e) => e.bottom > -e.vh && e.top < 2 * e.vh)
      .map(
        (e) =>
          `${e.id}: the poster became ${e.poster} with the stage at ${e.top.toFixed(0)} to ${e.bottom.toFixed(0)} of a ${e.vh} screen`,
      ),
  };
}

// A poster never changes on screen (§1.8): the start poster goes in only while
// the stage is more than one viewport away, so the dressed figure never jumps
// back to the sketch. Landing on #scenes, reloading in the middle of a track,
// and walking the page from the top each record every poster change.
for (const width of [1440, 834] as const)
  test(`See It First ${EDITION} ${VIEWS[width].name}: no poster changes while its stage is within a viewport`, async ({
    browser,
  }) => {
    test.setTimeout(6 * 60_000);
    const view = VIEWS[width];
    const out: string[] = [];
    let changes = 0;
    let walks = 0;
    {
      const { context, page } = await newView(browser, view, "light");
      await watchPosters(page);
      await page.goto("/#scenes", { waitUntil: "load" });
      await page
        .locator(".landing[data-motion]")
        .waitFor({ state: "attached" });
      await page.waitForTimeout(4000);
      const r = await rewinds(page);
      changes += r.all;
      walks += 1;
      out.push(...r.near.map((n) => `on #scenes, ${n}`));
      // reload at 30% of the garment track
      await toProgress(page, "garment", 0.3);
      await page.waitForTimeout(500);
      await page.reload({ waitUntil: "load" });
      await page
        .locator(".landing[data-motion]")
        .waitFor({ state: "attached" });
      await page.waitForTimeout(4000);
      const again = await rewinds(page);
      changes += again.all;
      walks += 1;
      out.push(...again.near.map((n) => `reloaded at 30%, ${n}`));
      await context.close();
    }
    {
      const { context, page } = await newView(browser, view, "light");
      await watchPosters(page);
      await openLanding(page);
      const end = await page.evaluate(() => {
        const s = document.querySelector<HTMLElement>("#scenes")!;
        return s.getBoundingClientRect().bottom + scrollY;
      });
      for (let y = 0; y < end; y += Math.round(view.height / 2)) {
        await page.evaluate((top) => window.scrollTo(0, top), y);
        await page.waitForTimeout(250);
      }
      await page.waitForTimeout(1500);
      const r = await rewinds(page);
      changes += r.all;
      walks += 1;
      out.push(...r.near.map((n) => `walking down, ${n}`));
      await context.close();
    }
    console.info(
      `See It First posters ${EDITION} ${view.name}: ${walks} walks, ${changes} poster changes read; ${out.length} findings`,
    );
    expect(changes, "poster changes read").toBeGreaterThan(0);
    expect(out).toEqual([]);
  });

/** The box around the pixels of an RGBA image that are not the ground, as fractions of its size. */
function figureBox(
  data: number[],
  w: number,
  h: number,
  ground: number[],
): { left: number; top: number; right: number; bottom: number } | null {
  let left = w;
  let top = h;
  let right = -1;
  let bottom = -1;
  for (let y = 0; y < h; y += 1)
    for (let x = 0; x < w; x += 1) {
      const i = (y * w + x) * 4;
      const d =
        Math.abs(data[i] - ground[0]) +
        Math.abs(data[i + 1] - ground[1]) +
        Math.abs(data[i + 2] - ground[2]);
      if (d < 60) continue;
      left = Math.min(left, x);
      right = Math.max(right, x);
      top = Math.min(top, y);
      bottom = Math.max(bottom, y);
    }
  if (right < 0) return null;
  return { left: left / w, top: top / h, right: right / w, bottom: bottom / h };
}

// The finished poster frames the figure as the live canvas does (§1.8), away
// from the design viewports too, so the fade-in never shows a double image
// and every fallback shows the figure the visitor would have seen.
const FRAMING_VIEWS: View[] = [
  ODD_VIEWS[0],
  ODD_VIEWS[2],
  ODD_VIEWS[3],
  VIEWS[744],
];
for (const view of FRAMING_VIEWS)
  test(`See It First ${EDITION} ${view.name}: the finished poster frames each figure as the canvas does`, async ({
    browser,
  }) => {
    test.setTimeout(8 * 60_000);
    const { context, page } = await newView(browser, view, "light");
    await openLanding(page);
    const ground = await groundOf(page);
    const out: string[] = [];
    let read = 0;
    for (const id of CANVAS_IDS) {
      const sel = `[data-track="scene-${id}"]`;
      await page.evaluate((s) => {
        const el = document.querySelector<HTMLElement>(s)!;
        window.scrollTo(
          0,
          el.getBoundingClientRect().top + scrollY - innerHeight * 1.5,
        );
      }, sel);
      await page
        .locator(`${sel} [data-stage][data-phase="drawn"]`)
        .waitFor({ state: "attached", timeout: 180_000 });
      await toProgress(page, id, 1);
      await settled(page, id);
      const pixels = await page.evaluate(async (s) => {
        const root = document.querySelector<HTMLElement>(s)!;
        const canvas = root.querySelector("canvas")!;
        const w = 160;
        const h = Math.round((w * canvas.height) / canvas.width);
        const read = (src: CanvasImageSource) => {
          const c = document.createElement("canvas");
          c.width = w;
          c.height = h;
          const ctx = c.getContext("2d")!;
          ctx.drawImage(src, 0, 0, w, h);
          return Array.from(ctx.getImageData(0, 0, w, h).data);
        };
        const theme = document.documentElement.dataset.theme ?? "light";
        const img = [
          ...root.querySelectorAll<HTMLImageElement>(
            "img[data-scene-poster='end']",
          ),
        ].find((i) => i.closest(`[data-ln-theme='${theme}']`))!;
        const poster = new Image();
        poster.src = img.currentSrc || img.src;
        await poster.decode();
        return {
          w,
          h,
          live: read(canvas),
          poster: read(poster),
          file: poster.src.split("/").pop(),
        };
      }, sel);
      const boxes = {
        live: figureBox(pixels.live, pixels.w, pixels.h, ground),
        poster: figureBox(pixels.poster, pixels.w, pixels.h, ground),
        file: pixels.file,
      };
      read += 1;
      if (!boxes.live || !boxes.poster) {
        out.push(`scene-${id}: no figure in the canvas or its poster`);
        continue;
      }
      for (const edge of ["left", "top", "right", "bottom"] as const) {
        const d = Math.abs(boxes.live[edge] - boxes.poster[edge]);
        if (d > 0.03)
          out.push(
            `scene-${id}: the figure's ${edge} edge is at ${(boxes.live[edge] * 100).toFixed(1)}% of the canvas, ${(boxes.poster[edge] * 100).toFixed(1)}% of ${boxes.file}`,
          );
      }
    }
    console.info(
      `See It First framing ${EDITION} ${view.name}: read ${read} scenes; ${out.length} findings`,
    );
    expect(read, "scenes read").toBe(3);
    expect(out).toEqual([]);
    await context.close();
  });

// Every 10% of a track changes the picture (§1.8): no stretch of scroll where
// the scene stands still. Read on the drawn canvas, downsampled, at each
// tenth of each track; at least 0.5% of the picture changes in every step.
for (const width of [1440, 393] as const)
  test(`See It First ${EDITION} ${VIEWS[width].name}: every 10% of each track changes the scene`, async ({
    browser,
  }) => {
    test.setTimeout(10 * 60_000);
    const view = VIEWS[width];
    const { context, page } = await newView(browser, view, "light");
    await openLanding(page);
    const out: string[] = [];
    let steps = 0;
    for (const id of CANVAS_IDS) {
      const sel = `[data-track="scene-${id}"]`;
      await page.evaluate((s) => {
        const el = document.querySelector<HTMLElement>(s)!;
        window.scrollTo(
          0,
          el.getBoundingClientRect().top + scrollY - innerHeight * 1.5,
        );
      }, sel);
      await page
        .locator(`${sel} [data-stage][data-phase="drawn"]`)
        .waitFor({ state: "attached", timeout: 180_000 });
      let before: number[] | null = null;
      for (let k = 0; k <= 10; k += 1) {
        await toProgress(page, id, k / 10);
        await settled(page, id);
        const frame = await page.evaluate((s) => {
          const c = document.querySelector<HTMLCanvasElement>(`${s} canvas`)!;
          const w = 120;
          const h = Math.round((w * c.height) / c.width);
          const o = document.createElement("canvas");
          o.width = w;
          o.height = h;
          const ctx = o.getContext("2d")!;
          ctx.drawImage(c, 0, 0, w, h);
          return Array.from(ctx.getImageData(0, 0, w, h).data);
        }, sel);
        if (before) {
          steps += 1;
          let changed = 0;
          for (let i = 0; i < frame.length; i += 4) {
            const d =
              (Math.abs(frame[i] - before[i]) +
                Math.abs(frame[i + 1] - before[i + 1]) +
                Math.abs(frame[i + 2] - before[i + 2])) /
              3;
            if (d > 12) changed += 1;
          }
          const share = changed / (frame.length / 4);
          if (share < 0.005)
            out.push(
              `scene-${id}: ${((k - 1) * 10).toFixed(0)}% to ${(k * 10).toFixed(0)}% of its track changes ${(share * 100).toFixed(2)}% of the picture`,
            );
        }
        before = frame;
      }
    }
    console.info(
      `See It First steps ${EDITION} ${view.name}: read ${steps} tenths; ${out.length} findings`,
    );
    expect(steps, "tenths read").toBe(30);
    expect(out).toEqual([]);
    await context.close();
  });

// The runway scene is a video the scroll scrubs (C126): the track's progress
// is the video's time, so scrolling down walks her forward and up walks her
// back, one frame at a time, with the poster under it until a frame shows.
for (const width of [1440, 393] as const)
  test(`See It First ${EDITION} ${VIEWS[width].name}: the runway video's time follows the scroll forward and back, over its poster`, async ({
    browser,
  }) => {
    test.setTimeout(2 * 60_000);
    const { context, page } = await newView(browser, VIEWS[width], "light", {
      motionOff: true,
    });
    await openLanding(page);
    const video = page.locator("[data-scene='runway'] video[data-scene-video]");
    await expect(video).toHaveCount(1);
    await toProgress(page, "runway", 0.02);
    await page
      .locator("[data-stage='scene-runway'][data-phase='drawn']")
      .waitFor({ state: "attached", timeout: 60_000 });
    const read = async (progress: number) => {
      await toProgress(page, "runway", progress);
      // the follow settles within a second; the time is the progress of the clip
      await page.waitForTimeout(1200);
      return video.evaluate((el: HTMLVideoElement) => ({
        time: el.currentTime,
        duration: el.duration,
      }));
    };
    const forward = [await read(0.1), await read(0.5), await read(0.9)];
    const at = forward.map((r) => r.time);
    const back = await read(0.3);
    const duration = forward[0].duration;
    const out: string[] = [];
    if (!(duration > 1)) out.push(`the clip reports ${duration} s`);
    if (!(at[0] < at[1] && at[1] < at[2]))
      out.push(`scrolling down gave times ${at.join(", ")}, not rising`);
    if (!(back.time < at[2]))
      out.push(`scrolling back to 30% gave ${back.time}, not under ${at[2]}`);
    for (const [p, t] of [
      [0.1, at[0]],
      [0.5, at[1]],
      [0.9, at[2]],
      [0.3, back.time],
    ] as const)
      if (Math.abs(t / duration - p) > 0.06)
        out.push(`at ${p * 100}% of the track the clip is at ${t / duration}`);
    console.info(
      `runway scrub ${VIEWS[width].name}: times ${at.join(", ")}, back ${back.time}, of ${duration}; ${out.length} findings`,
    );
    expect(out).toEqual([]);
    await context.close();
  });

// A scene that waits at 0% past the first-frame clock still scrubs: the
// video shows its first frame there (no seek happens at the start) and
// follows the scroll when it moves on.
test(`See It First ${EDITION}: the runway video arrived at 0% for 10 s still follows the scroll to 50%`, async ({
  browser,
}) => {
  test.setTimeout(2 * 60_000);
  const { context, page } = await newView(browser, VIEWS[1440], "light", {
    motionOff: true,
  });
  await openLanding(page);
  const video = page.locator("[data-scene='runway'] video[data-scene-video]");
  await expect(video).toHaveCount(1);
  await toProgress(page, "runway", 0);
  await page.waitForTimeout(10_000);
  const stage = page.locator("[data-stage='scene-runway']");
  expect(await stage.getAttribute("data-phase")).toBe("drawn");
  expect(
    await video.evaluate((el: HTMLVideoElement) => el.readyState),
  ).toBeGreaterThanOrEqual(2);
  await toProgress(page, "runway", 0.5);
  await page.waitForTimeout(1500);
  const read = await video.evaluate((el: HTMLVideoElement) => ({
    time: el.currentTime,
    duration: el.duration,
    opacity: getComputedStyle(el).opacity,
  }));
  console.info(`runway at 0% then 50%: ${JSON.stringify(read)}`);
  expect(Math.abs(read.time / read.duration - 0.5)).toBeLessThan(0.06);
  expect(read.opacity).toBe("1");
  await context.close();
});
