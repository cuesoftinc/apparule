// A page's painted layout as sorted lines: every visible element that paints
// something (its own text, a picture or icon, a field, a fill, a border or a
// shadow) with its box, type and colours. Wrappers that paint nothing are
// left out, so moving markup around without changing what is drawn keeps the
// fingerprint; any moved, resized or recoloured paint changes it. Digits and
// relative-time words are masked so the seed's "2h ago" does not drift it,
// and every run of digits is drawn as one "0" before the boxes are read, so
// a stamp relative to the clock ("9 Dec 2026, 03:20") keeps its width.
import type { Page } from "@playwright/test";

export const fingerprint = (page: Page) =>
  page.evaluate(() => {
    const texts = document.createTreeWalker(
      document.body,
      NodeFilter.SHOW_TEXT,
    );
    for (let n = texts.nextNode(); n; n = texts.nextNode()) {
      const t = n.textContent ?? "";
      if (n.parentElement?.closest("script, style, noscript, textarea"))
        continue;
      if (/\d/.test(t)) n.textContent = t.replace(/\d+/g, "0");
    }
    const mask = (s: string) =>
      s
        .replace(/\s+/g, " ")
        .trim()
        .replace(/\d+/g, "#")
        .replace(
          /\b(second|minute|hour|day|week|month|year)s?\b|\b#\s?(s|m|h|d|w|mo|y)\b/g,
          "T",
        )
        .slice(0, 48);
    const lines: string[] = [];
    for (const el of Array.from(document.body.querySelectorAll("*"))) {
      const tag = el.tagName.toLowerCase();
      if (tag.includes("-") || tag === "script" || tag === "style") continue;
      const r = el.getBoundingClientRect();
      if (r.width <= 1 || r.height <= 1) continue;
      if (
        !el.checkVisibility({ opacityProperty: true, visibilityProperty: true })
      )
        continue;
      const cs = getComputedStyle(el);
      const own = Array.from(el.childNodes)
        .filter((n) => n.nodeType === Node.TEXT_NODE)
        .map((n) => n.textContent ?? "")
        .join("");
      const text = mask(own);
      const media = /^(img|svg|video|canvas|input|textarea|picture)$/.test(tag);
      if (el.closest("svg") && tag !== "svg") continue;
      const fill =
        cs.backgroundColor !== "rgba(0, 0, 0, 0)" ||
        cs.backgroundImage !== "none";
      const border = (["Top", "Right", "Bottom", "Left"] as const).some(
        (s) =>
          parseFloat(cs.getPropertyValue(`border-${s.toLowerCase()}-width`)) >
            0 &&
          cs.getPropertyValue(`border-${s.toLowerCase()}-style`) !== "none",
      );
      const shadow = cs.boxShadow !== "none";
      if (!text && !media && !fill && !border && !shadow) continue;
      lines.push(
        [
          // a heading's level is semantics, not paint
          /^h[1-6]$/.test(tag) ? "h" : tag,
          text,
          Math.round(r.left),
          Math.round(r.top + window.scrollY),
          Math.round(r.width),
          Math.round(r.height),
          text
            ? `${cs.fontSize}/${cs.lineHeight}/${cs.fontWeight}/${cs.color}`
            : "",
          fill
            ? `${cs.backgroundColor} ${cs.backgroundImage.slice(0, 60)}`
            : "",
          border ? `${cs.borderStyle} ${cs.borderWidth} ${cs.borderColor}` : "",
          shadow ? cs.boxShadow : "",
          cs.borderRadius === "0px" ? "" : cs.borderRadius,
        ].join(" | "),
      );
    }
    return lines.sort();
  });

/** Lines in one fingerprint and not the other, both ways. */
export function compare(expected: string[], actual: string[]) {
  const count = (xs: string[]) => {
    const m = new Map<string, number>();
    for (const x of xs) m.set(x, (m.get(x) ?? 0) + 1);
    return m;
  };
  const e = count(expected);
  const a = count(actual);
  const missing: string[] = [];
  const extra: string[] = [];
  for (const [k, n] of e)
    for (let i = a.get(k) ?? 0; i < n; i++) missing.push(k);
  for (const [k, n] of a) for (let i = e.get(k) ?? 0; i < n; i++) extra.push(k);
  // A box within 1 px of its baseline is the same paint (sub-pixel rounding).
  const BOX = [2, 3, 4, 5];
  // Arabic and Hebrew text is set in each platform's own system face (a language's own name in the language list), so its width is the platform's, not the design's.
  const OWN_FACE = /[\u0590-\u08FF]/;
  const near = (x: string, y: string) => {
    const p = x.split(" | ");
    const q = y.split(" | ");
    return (
      p.length === q.length &&
      p.every((v, i) =>
        i === 4 && OWN_FACE.test(p[1])
          ? true
          : BOX.includes(i)
            ? Math.abs(Number(v) - Number(q[i])) <= 1
            : v === q[i],
      )
    );
  };
  for (let i = missing.length - 1; i >= 0; i--) {
    const j = extra.findIndex((x) => near(missing[i], x));
    if (j < 0) continue;
    missing.splice(i, 1);
    extra.splice(j, 1);
  }
  return { missing, extra };
}
