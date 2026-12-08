// Text laid over a picture (a photo, a video frame or a drawn canvas) reads against what is actually behind it. The page is walked a step at a time; each line over a picture is shot as drawn and again with its glyphs made transparent, and the glyph pixels (where the two differ) must hold 4.5:1 (3:1 for large text) against the pixels behind them, measured on the strongest quarter of the glyph pixels, so a line that is pale or lost in a light picture fails; a line is read once its fade has settled. Light and Dark at 1440, 834 (touch) and 393. The page-wide contrast audit reads CSS colours only, so it cannot see this.
import { expect, test, type Page } from "@playwright/test";
import sharp from "sharp";
import { IPAD_UA, IPHONE_UA, motionOff, noWebGL } from "./slideshow-helpers";

const VIEWS = [
  { width: 1440, touch: false },
  { width: 834, touch: true },
  { width: 393, touch: true },
] as const;
const THEMES = ["light", "dark"] as const;
const CORE = 0.25;

const lum = ([r, g, b]: number[]) => {
  const c = [r, g, b].map((v) => {
    const s = v / 255;
    return s <= 0.04045 ? s / 12.92 : ((s + 0.055) / 1.055) ** 2.4;
  });
  return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2];
};
const ratio = (a: number, b: number) =>
  (Math.max(a, b) + 0.05) / (Math.min(a, b) + 0.05);

async function open(page: Page, theme: string) {
  await page.addInitScript(
    (t) => localStorage.setItem("apparule.theme", t),
    theme,
  );
  await motionOff(page);
  await noWebGL(page);
  await page.goto("/");
  await page.evaluate(() => document.fonts.ready);
  await page.addStyleTag({
    content:
      "nextjs-portal{display:none!important}[data-tp-hide],[data-tp-hide] *{color:transparent!important;-webkit-text-fill-color:transparent!important;caret-color:transparent!important}",
  });
}

// Marks every line of text whose middle lies over a picture with no opaque box between them, and returns its size.
function markTextOverPictures() {
  const opaque = (el: Element) => {
    const cs = getComputedStyle(el);
    const bg = cs.backgroundColor;
    const alpha = /rgba?\(([^)]+)\)/.exec(bg)?.[1].split(/[ ,/]+/)[3];
    return (
      bg !== "transparent" &&
      !(alpha !== undefined && parseFloat(alpha) < 0.85) &&
      !/rgba\(0, 0, 0, 0\)/.test(bg)
    );
  };
  const out: {
    i: number;
    large: boolean;
    label: string;
  }[] = [];
  const els = [
    ...document.querySelectorAll<HTMLElement>(
      ".landing p, .landing h1, .landing h2, .landing h3, .landing h4, .landing span, .landing figcaption, .landing time",
    ),
  ].filter((el) =>
    [...el.childNodes].some(
      (n) => n.nodeType === Node.TEXT_NODE && n.textContent!.trim() !== "",
    ),
  );
  let i = 0;
  for (const el of els) {
    const r = el.getBoundingClientRect();
    if (r.width < 4 || r.height < 4) continue;
    const cs = getComputedStyle(el);
    if (cs.visibility === "hidden" || parseFloat(cs.opacity) === 0) continue;
    if (el.closest("[aria-hidden='true']")) continue;
    if (opaque(el)) continue;
    window.scrollTo(0, r.top + scrollY - innerHeight / 2);
    const box = el.getBoundingClientRect();
    const stack = document.elementsFromPoint(
      box.left + box.width / 2,
      box.top + box.height / 2,
    );
    let over = false;
    for (const below of stack) {
      if (below === el || el.contains(below)) continue;
      if (["IMG", "VIDEO", "CANVAS", "PICTURE"].includes(below.tagName)) {
        over = true;
        break;
      }
      if (/url\(/.test(getComputedStyle(below).backgroundImage)) {
        over = true;
        break;
      }
      if (opaque(below)) break;
    }
    if (!over) continue;
    const size = parseFloat(cs.fontSize);
    const bold = parseInt(cs.fontWeight, 10) >= 700;
    el.setAttribute("data-tp", String(i));
    out.push({
      i,
      large: size >= 24 || (bold && size >= 18.66),
      label: (el.textContent ?? "").trim().slice(0, 40),
    });
    i += 1;
  }
  return out;
}

for (const theme of THEMES)
  for (const view of VIEWS)
    test.describe(`${theme} ${view.width}`, () => {
      test.use({
        viewport: { width: view.width, height: 900 },
        hasTouch: view.touch,
        isMobile: view.touch,
        userAgent: view.touch
          ? view.width >= 744
            ? IPAD_UA
            : IPHONE_UA
          : undefined,
        colorScheme: theme,
      });
      test("text over pictures holds its contrast against the picture", async ({
        page,
      }) => {
        test.slow();
        await open(page, theme);
        const marked = await page.evaluate(markTextOverPictures);
        const bad: string[] = [];
        let read = 0;
        // walk the page a step at a time, so sections that change with the scroll (the fashion weeks slideshow) show each of their lines: a caption is at full strength for 0.68 of its 30svh step (C85 P7, about 180 px at 900 tall), so the walk steps 120 px to land in every caption's window
        const left = new Map(marked.map((m) => [m.i, m]));
        const height = await page.evaluate(
          () => document.documentElement.scrollHeight,
        );
        for (let y = 0; y < height && left.size > 0; y += 120) {
          await page.evaluate(async (top) => {
            window.scrollTo(0, top);
            for (let f = 0; f < 3; f += 1)
              await new Promise((done) => requestAnimationFrame(done));
            await new Promise((done) => setTimeout(done, 120));
          }, y);
          // the lines on screen that are the topmost thing at their middle and settled at full strength: a line part way through its fade in or out is a transition, so it is read once it has arrived (the Fashion Weeks captions' shown states are also held glyph by glyph by caption-glyph-contrast.spec.ts)
          const ready = await page.evaluate(
            (ids) => {
              const out: number[] = [];
              for (const i of ids) {
                const el = document.querySelector<HTMLElement>(
                  `[data-tp="${i}"]`,
                );
                if (!el) continue;
                const r = el.getBoundingClientRect();
                if (r.top < 0 || r.bottom > innerHeight || r.width < 4)
                  continue;
                const top = document.elementFromPoint(
                  r.left + r.width / 2,
                  r.top + r.height / 2,
                );
                if (!top || !(top === el || el.contains(top))) continue;
                let opacity = 1;
                for (let n: Element | null = el; n; n = n.parentElement)
                  opacity *= parseFloat(getComputedStyle(n).opacity);
                if (opacity >= 0.98) out.push(i);
              }
              return out;
            },
            [...left.keys()],
          );
          for (const i of ready) {
            const m = left.get(i)!;
            const clip = await page.evaluate((id) => {
              const r = document
                .querySelector<HTMLElement>(`[data-tp="${id}"]`)!
                .getBoundingClientRect();
              return {
                x: Math.max(0, r.left),
                y: r.top,
                width: Math.min(r.width, innerWidth - Math.max(0, r.left)),
                height: r.height,
              };
            }, i);
            // the line as drawn, then the same box with its glyphs made transparent: the pixels that differ are the glyphs, and each is compared with what lies behind it
            const drawn = await page.screenshot({
              clip,
              animations: "disabled",
            });
            await page.evaluate((id) => {
              document
                .querySelector(`[data-tp="${id}"]`)
                ?.setAttribute("data-tp-hide", "");
            }, i);
            const behind = await page.screenshot({
              clip,
              animations: "disabled",
            });
            // the line must still be the topmost thing once shot, or the shots show something else
            const still = await page.evaluate((id) => {
              const el = document.querySelector<HTMLElement>(
                `[data-tp="${id}"]`,
              );
              if (!el) return false;
              el.removeAttribute("data-tp-hide");
              const r = el.getBoundingClientRect();
              const top = document.elementFromPoint(
                r.left + r.width / 2,
                r.top + r.height / 2,
              );
              return !!top && (top === el || el.contains(top));
            }, i);
            if (!still) continue;
            left.delete(i);
            const [a, b] = await Promise.all(
              [drawn, behind].map((png) =>
                sharp(png).removeAlpha().raw().toBuffer(),
              ),
            );
            const ratios: number[] = [];
            for (let p = 0; p < a.length; p += 3) {
              const pa = [a[p], a[p + 1], a[p + 2]];
              const pb = [b[p], b[p + 1], b[p + 2]];
              if (
                Math.abs(pa[0] - pb[0]) +
                  Math.abs(pa[1] - pb[1]) +
                  Math.abs(pa[2] - pb[2]) >
                24
              )
                ratios.push(ratio(lum(pa), lum(pb)));
            }
            read += 1;
            const need = m.large ? 3 : 4.5;
            // the glyphs' cores: the strongest quarter of the glyph pixels (edges blend into the ground); a line with almost no glyph pixels left has faded into its picture
            ratios.sort((x, y) => x - y);
            const held =
              ratios.length < 12
                ? 1
                : ratios[Math.floor(ratios.length * (1 - CORE))];
            if (held < need)
              bad.push(
                `"${m.label}" holds ${held.toFixed(2)}:1 over its picture, under ${need}:1`,
              );
          }
        }
        console.info(
          `text over pictures ${theme} ${view.width}: ${marked.length} lines over a picture (${marked.map((m) => m.label).join(" | ")}), ${read} read, ${bad.length} findings`,
        );
        expect(read, "lines of text over pictures read").toBeGreaterThan(0);
        expect(bad).toEqual([]);
      });
    });
