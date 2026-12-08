// G2, calm motion in the browser (spec C85 §1.9, §1.6): the landing is walked
// in half-viewport steps at 1440 (mouse), 834 (touch, iPad) and 393 (touch,
// iPhone), in Light and Dark, in the edition the server was built for; 800 ms
// after each stop nothing may loop forever, nothing in the page may be
// rotated, skewed, scaled or blurred, nothing may still be moving 400 ms
// later, and no control, display part, device or finished entrance may rest
// off its place (a translate); no display-only element or device may move,
// shadow or filter when hovered or tapped; and every link and button must
// show the pointer, change colour on hover (mouse) and on press and never
// move, shadow or filter on hover, press or focus, and draw a visible
// outline after a real Tab press. It prints how much it read and fails if
// it read nothing.
import { expect, test, type Page } from "@playwright/test";
import {
  EDITION,
  PENDING,
  THEMES,
  VIEWS,
  newView,
  openLanding,
  pending,
  pendingLine,
  stops,
} from "./landing-guard-kit";
import { noWebGL } from "./slideshow-helpers";

const SETTLE_MS = 800;
/** Read again this much later: anything that changed is still moving at rest. */
const DRIFT_MS = 400;
const HOVER_MS = 220;
const PRESS_MS = 120;

/** Subtrees whose transforms a later piece removes (PENDING). */
const EXEMPT = pending("g2.transforms.fashion-weeks") ? ["#fashion-weeks"] : [];

interface Box {
  key: string;
  x: number;
  y: number;
}

/** In the page: everything at this stop that breaks the calm rules, and what it read. */
function scanStop(exempt: string[]) {
  const out: string[] = [];
  let elements = 0;
  for (const a of document.getAnimations()) {
    const target = (a.effect as KeyframeEffect | null)
      ?.target as Element | null;
    if (target?.closest?.("nextjs-portal")) continue;
    if (a.effect?.getComputedTiming().iterations === Infinity)
      out.push(`an animation loops forever on ${target?.tagName ?? "?"}`);
  }
  const root = document.querySelector(".landing");
  if (!root) return { out: ["no .landing"], elements };
  let backdrops = 0;
  for (const el of root.querySelectorAll<Element>("*")) {
    elements += 1;
    if (exempt.some((sel) => el.closest(sel))) continue;
    // an element with no box (a video's <source>, anything not displayed)
    // draws nothing to tilt, scale or blur
    if (el.getClientRects().length === 0) continue;
    const cs = getComputedStyle(el);
    if (cs.backdropFilter && cs.backdropFilter !== "none") backdrops += 1;
    const label = `${el.tagName.toLowerCase()}${el.id ? `#${el.id}` : ""}.${String(el.getAttribute("class") ?? "").slice(0, 50)}`;
    // an element the engine draws no style for (a video's <source>) reads ""
    if (cs.rotate && cs.rotate !== "none" && cs.rotate !== "0deg")
      out.push(`${label} rotate ${cs.rotate}`);
    if (cs.scale && cs.scale !== "none" && cs.scale !== "1")
      out.push(`${label} scale ${cs.scale}`);
    if (/blur\(/.test(cs.filter)) out.push(`${label} filter ${cs.filter}`);
    // controls, display parts, devices and finished entrances rest in place
    // (an entrance still waiting or running is on its way there)
    if (
      el.matches("a, button, [data-display], [data-device], [data-reveal]") &&
      !el.closest("[data-reveal]:not([data-state='done'])")
    ) {
      // half a pixel is at rest: an entrance ends on a sub-pixel frame
      const off = (cs.translate === "none" ? "" : cs.translate)
        .split(" ")
        .map(parseFloat)
        .some((v) => Math.abs(v) > 0.5);
      if (off)
        out.push(`${label} rests off its place: translate ${cs.translate}`);
      const m = cs.transform.match(/^matrix\(([^)]*)\)$/);
      const n = m ? m[1].split(",").map(Number) : [];
      if (n.length === 6 && (Math.abs(n[4]) > 0.5 || Math.abs(n[5]) > 0.5))
        out.push(`${label} rests off its place: transform ${cs.transform}`);
    }
    const t = cs.transform;
    if (t && t !== "none") {
      const n = (t.match(/-?[\d.e]+/g) ?? []).map(Number);
      const [a, b, c, d] = t.startsWith("matrix3d")
        ? [n[1], n[2], n[5], n[6]]
        : [n[0], n[1], n[2], n[3]];
      const persp = t.startsWith("matrix3d") && Math.abs(n[12]) > 1e-6;
      if (
        Math.abs(a - 1) > 1e-3 ||
        Math.abs(d - 1) > 1e-3 ||
        Math.abs(b) > 1e-3 ||
        Math.abs(c) > 1e-3 ||
        persp
      )
        out.push(`${label} transform ${t}`);
    }
  }
  if (backdrops > 1) out.push(`${backdrops} elements carry a backdrop filter`);
  return { out, elements };
}

/** In the page: each element's transform, translate, scale, rotate and filter, outside entrances still running. */
function pose(exempt: string[]): string[] {
  const root = document.querySelector(".landing");
  if (!root) return [];
  // its lengths to the half pixel: a sub-pixel end frame is at rest
  const poseOf = (cs: CSSStyleDeclaration) => {
    const half = (v: string) =>
      v.replace(/-?\d+(?:\.\d+)?(?:e-?\d+)?/g, (n) =>
        String(Math.round(Number(n) * 2) / 2),
      );
    return [
      cs.transform === "none" ? "none" : half(cs.transform),
      cs.translate === "none" ? "none" : half(cs.translate),
      cs.scale,
      cs.rotate,
      cs.filter,
    ]
      .join("|")
      .replace(/\|0px( 0px)*\|/, "|none|");
  };
  return [...root.querySelectorAll<Element>("*")].map((el) => {
    if (exempt.some((sel) => el.closest(sel))) return "";
    if (el.closest("[data-reveal]:not([data-state='done'])")) return "";
    return poseOf(getComputedStyle(el));
  });
}

/** In the page: the elements whose pose changed since `before`, at rest. */
function drift(args: { before: string[]; exempt: string[] }): string[] {
  const root = document.querySelector(".landing");
  if (!root) return [];
  // its lengths to the half pixel: a sub-pixel end frame is at rest
  const poseOf = (cs: CSSStyleDeclaration) => {
    const half = (v: string) =>
      v.replace(/-?\d+(?:\.\d+)?(?:e-?\d+)?/g, (n) =>
        String(Math.round(Number(n) * 2) / 2),
      );
    return [
      cs.transform === "none" ? "none" : half(cs.transform),
      cs.translate === "none" ? "none" : half(cs.translate),
      cs.scale,
      cs.rotate,
      cs.filter,
    ]
      .join("|")
      .replace(/\|0px( 0px)*\|/, "|none|");
  };
  const els = [...root.querySelectorAll<Element>("*")];
  const out: string[] = [];
  // the markup changed in between (a still became a recording): nothing to pair
  if (els.length !== args.before.length) return out;
  els.forEach((el, i) => {
    if (!args.before[i]) return;
    if (args.exempt.some((sel) => el.closest(sel))) return;
    if (el.closest("[data-reveal]:not([data-state='done'])")) return;
    const now = poseOf(getComputedStyle(el));
    if (now !== args.before[i])
      out.push(
        `${el.tagName.toLowerCase()}.${String(el.getAttribute("class") ?? "").slice(0, 50)} still moves at rest (${args.before[i]} to ${now})`,
      );
  });
  return out;
}

/** In the page: the controls and display-only parts fully on screen and hittable, not yet checked. */
function targets(done: string[]) {
  const seen = new Set(done);
  const nav =
    document.querySelector("nav")?.getBoundingClientRect().bottom ?? 0;
  const pick = (selector: string, kind: string) => {
    const out: Box[] = [];
    document.querySelectorAll<HTMLElement>(selector).forEach((el, i) => {
      const key = `${kind}${i}`;
      if (seen.has(key) || el.getClientRects().length === 0) return;
      // read at rest: an entrance still running is not a state of the element
      if (el.closest("[data-reveal]:not([data-state='done'])")) {
        const root = document.querySelector<HTMLElement>(".landing");
        if (root?.dataset.motion === "on") return;
      }
      const r = el.getBoundingClientRect();
      if (r.width < 2 || r.height < 2) return;
      const inNav = el.closest("nav[aria-label='Home']") !== null;
      if ((!inNav && r.top < nav + 2) || r.bottom > window.innerHeight - 2)
        return;
      if (r.left < 0 || r.right > window.innerWidth) return;
      // a link that wraps is hit on its first line
      const first = el.getClientRects()[0];
      const x = first.left + first.width / 2;
      const y = first.top + first.height / 2;
      const hit = document.elementFromPoint(x, y);
      if (!hit || !(el === hit || el.contains(hit))) return;
      out.push({ key, x, y });
    });
    return out;
  };
  return {
    controls: pick(".landing a, .landing button", "c"),
    displays: pick(".landing [data-display], .landing [data-device]", "d"),
  };
}

function style(key: string) {
  const [kind, index] = [key[0], Number(key.slice(1))];
  const list =
    kind === "c"
      ? document.querySelectorAll<HTMLElement>(".landing a, .landing button")
      : document.querySelectorAll<HTMLElement>(
          ".landing [data-display], .landing [data-device]",
        );
  const el = list[index];
  const cs = getComputedStyle(el);
  return {
    name: `${el.tagName.toLowerCase()} "${(el.getAttribute("aria-label") ?? el.textContent ?? "").trim().slice(0, 40)}"`,
    cursor: cs.cursor,
    colours: [
      cs.color,
      cs.backgroundColor,
      cs.backgroundImage,
      cs.borderTopColor,
      cs.outlineStyle,
      cs.outlineColor,
    ].join("|"),
    still: [
      cs.transform,
      cs.boxShadow,
      cs.filter,
      cs.translate,
      cs.scale,
      cs.rotate,
    ].join("|"),
  };
}

/** In the page: wait for the control's own state transitions to end (at most 1 s), so a slow machine reads the state, not a frame of the change. */
async function settle(key: string) {
  const [kind, index] = [key[0], Number(key.slice(1))];
  const list =
    kind === "c"
      ? document.querySelectorAll<HTMLElement>(".landing a, .landing button")
      : document.querySelectorAll<HTMLElement>(
          ".landing [data-display], .landing [data-device]",
        );
  const el = list[index];
  if (!el) return;
  await Promise.race([
    Promise.all(el.getAnimations().map((a) => a.finished.catch(() => null))),
    new Promise((done) => setTimeout(done, 1000)),
  ]);
}

async function pressAt(page: Page, x: number, y: number) {
  await page.mouse.move(x, y);
  await page.mouse.down();
}

async function release(page: Page) {
  await page.mouse.move(1, 1);
  await page.mouse.up();
}

const CONFIGS = [1440, 834, 393] as const;

for (const width of CONFIGS)
  for (const theme of THEMES)
    test(`G2 ${EDITION} ${VIEWS[width].name} ${theme}: nothing loops, tilts, scales or blurs; every control answers`, async ({
      browser,
    }) => {
      test.setTimeout(15 * 60_000);
      const view = VIEWS[width];
      const { context, page } = await newView(browser, view, theme);
      await noWebGL(page);
      // a press under test never navigates or fires an action
      await page.addInitScript(() => {
        window.addEventListener(
          "dragstart",
          (event) => event.preventDefault(),
          true,
        );
        window.addEventListener(
          "click",
          (event) => {
            event.preventDefault();
            event.stopImmediatePropagation();
          },
          true,
        );
      });
      await openLanding(page);
      console.info(pendingLine("g2"));
      const findings: string[] = [];
      const checked: string[] = [];
      let elements = 0;
      let posed = 0;
      let controls = 0;
      let displays = 0;
      /** Each control's transform, shadow and filter at rest, by key. */
      const resting = new Map<string, string>();

      for (const y of await stops(page)) {
        await page.evaluate((to) => window.scrollTo(0, to), y);
        await page.waitForTimeout(SETTLE_MS);
        const scan = await page.evaluate(scanStop, EXEMPT);
        elements += scan.elements;
        findings.push(...scan.out.map((f) => `y ${y}: ${f}`));
        const before = await page.evaluate(pose, EXEMPT);
        await page.waitForTimeout(DRIFT_MS);
        const moving = await page.evaluate(drift, { before, exempt: EXEMPT });
        posed += before.filter(Boolean).length;
        findings.push(...moving.map((f) => `y ${y}: ${f}`));
        const found = await page.evaluate(targets, checked);
        for (const box of found.controls) {
          checked.push(box.key);
          controls += 1;
          const rest = await page.evaluate(style, box.key);
          resting.set(box.key, rest.still);
          if (rest.cursor !== "pointer")
            findings.push(`${rest.name}: cursor ${rest.cursor}, not pointer`);
          let before = rest.colours;
          if (!view.touch) {
            await page.mouse.move(box.x, box.y);
            await page.waitForTimeout(HOVER_MS);
            await page.evaluate(settle, box.key);
            const hover = await page.evaluate(style, box.key);
            if (hover.colours === rest.colours)
              findings.push(`${rest.name}: no colour change on hover`);
            if (hover.still !== rest.still)
              findings.push(
                `${rest.name}: moves, shadows or filters on hover (${rest.still} to ${hover.still})`,
              );
            before = hover.colours;
          }
          await pressAt(page, box.x, box.y);
          await page.waitForTimeout(PRESS_MS);
          await page.evaluate(settle, box.key);
          const pressed = await page.evaluate(style, box.key);
          if (pressed.colours === before)
            findings.push(`${rest.name}: no colour change on press`);
          if (pressed.still !== rest.still)
            findings.push(
              `${rest.name}: moves, shadows or filters on press (${rest.still} to ${pressed.still})`,
            );
          await release(page);
          await page.waitForTimeout(200);
        }
        for (const box of found.displays) {
          checked.push(box.key);
          displays += 1;
          const rest = await page.evaluate(style, box.key);
          if (view.touch) await pressAt(page, box.x, box.y);
          else await page.mouse.move(box.x, box.y);
          await page.waitForTimeout(HOVER_MS);
          const after = await page.evaluate(style, box.key);
          if (after.still !== rest.still)
            findings.push(
              `${rest.name}: moves, shadows or filters under the pointer (${after.still})`,
            );
          if (after.cursor === "pointer")
            findings.push(`${rest.name}: display only, but shows the pointer`);
          if (view.touch) await release(page);
          else await page.mouse.move(1, 1);
        }
      }

      // every link and button on the page was reached and checked
      const all = await page.evaluate(() =>
        [
          ...document.querySelectorAll<HTMLElement>(
            ".landing a, .landing button",
          ),
        ]
          .map((el, i) => ({
            key: `c${i}`,
            shown: el.getClientRects().length > 0,
            name: (el.getAttribute("aria-label") ?? el.textContent ?? "")
              .trim()
              .slice(0, 40),
          }))
          .filter((c) => c.shown),
      );
      for (const c of all)
        if (!checked.includes(c.key))
          findings.push(
            `"${c.name}" was never reachable for the pointer checks`,
          );

      // a real Tab press draws a visible outline on every stop
      await page.evaluate(() => window.scrollTo(0, 0));
      await page.mouse.click(1, 1);
      let tabbed = 0;
      let focusCompared = 0;
      const rings = new Set<string>();
      for (let i = 0; i < 260; i += 1) {
        await page.keyboard.press("Tab");
        const focus = await page.evaluate(() => {
          const el = document.activeElement as HTMLElement | null;
          if (!el || !el.closest(".landing") || el === document.body)
            return null;
          const cs = getComputedStyle(el);
          const index = [
            ...document.querySelectorAll(".landing a, .landing button"),
          ].indexOf(el);
          return {
            name: `${el.tagName.toLowerCase()} "${(el.getAttribute("aria-label") ?? el.textContent ?? "").trim().slice(0, 40)}"`,
            ring:
              cs.outlineStyle !== "none" && parseFloat(cs.outlineWidth) >= 2,
            id: [...document.querySelectorAll("*")].indexOf(el),
            key: index >= 0 ? `c${index}` : null,
            still: [
              cs.transform,
              cs.boxShadow,
              cs.filter,
              cs.translate,
              cs.scale,
              cs.rotate,
            ].join("|"),
          };
        });
        if (!focus) {
          if (tabbed > 0) break;
          continue;
        }
        if (rings.has(String(focus.id))) break;
        rings.add(String(focus.id));
        tabbed += 1;
        if (!focus.ring)
          findings.push(`${focus.name}: no visible outline after Tab`);
        const atRest = focus.key ? resting.get(focus.key) : undefined;
        if (atRest !== undefined) {
          focusCompared += 1;
          if (atRest !== focus.still)
            findings.push(
              `${focus.name}: moves, shadows or filters on focus (${atRest} to ${focus.still})`,
            );
        }
      }

      console.info(
        `G2 ${EDITION} ${view.name} ${theme}: read ${elements} elements, ${posed} poses twice, ${controls} controls at rest, hover and press, ${displays} display parts, ${tabbed} tab stops (${focusCompared} compared with rest); ${findings.length} findings; pending ${Object.keys(PENDING).filter((k) => k.startsWith("g2")).length}`,
      );
      expect(elements, "elements read").toBeGreaterThan(0);
      expect(posed, "poses read").toBeGreaterThan(0);
      expect(controls, "controls read").toBeGreaterThan(5);
      expect(tabbed, "tab stops read").toBeGreaterThan(5);
      expect(focusCompared, "focused controls compared").toBeGreaterThan(5);
      expect(findings).toEqual([]);
      await context.close();
    });
