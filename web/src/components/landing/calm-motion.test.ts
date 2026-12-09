import { existsSync, readFileSync, readdirSync, statSync } from "node:fs";
import { join, relative } from "node:path";
import { describe, expect, it } from "vitest";

// G1, calm motion (spec C85 §1.9, §1.6): over every .css, .ts and .tsx of the
// landing, its tokens and the Fashion Weeks section, nothing loops,
// overshoots, tilts, scales, skews, blurs or springs; no transition outlasts
// 700 ms, no hover, press or focus outlasts 200 ms; no hover, press or focus
// moves, shadows or filters anything (a Tailwind state variant on a
// translate, scale, rotate, skew, transform, shadow, ring or filter utility,
// or a CSS :hover, :active or :focus rule setting one); and no removed
// motion module (§1.5) is imported or left on disk. Exits with the list of
// findings; prints how many files it read.

const WEB = join(__dirname, "../../..");
const LANDING = join(WEB, "src/components/landing");
const HOME = join(WEB, "src/components/home");
const TOKENS = join(WEB, "src/design/landing-tokens.css");

/** Properties a transition or keyframe may move (§1.5). */
const ALLOWED = new Set([
  "opacity",
  "translate",
  "background-color",
  "color",
  "border-color",
  "grid-template-rows",
]);
/** Tailwind transition utilities and what they move. */
const TAILWIND_TRANSITIONS: Record<string, string[] | null> = {
  "transition-none": [],
  "transition-opacity": ["opacity"],
  "transition-colors": ["color", "background-color", "border-color"],
  transition: null,
  "transition-all": null,
  "transition-transform": null,
  "transition-shadow": null,
};
/** Tailwind variants of a hover, press or focus state (on the element, its group or its peer). */
const STATE_VARIANT =
  /^(?:group-|peer-)?(?:hover|active|focus|focus-visible|focus-within)(?:\/[\w-]+)?$/;
/** Tailwind utilities that move, shadow or filter: never in a hover, press or focus state (§1.6). */
const MOVING_UTILITY =
  /^-?(?:translate|scale|rotate|skew|transform|shadow|inset-shadow|drop-shadow|ring|inset-ring|blur|brightness|contrast|grayscale|hue-rotate|invert|saturate|sepia|backdrop|filter|perspective)(?:-|$)|^\[(?:transform|translate|scale|rotate|box-shadow|filter|backdrop-filter):/;
/** CSS properties a hover, press or focus rule may never set. */
const MOVING_PROPERTY =
  /(?:^|[\s;{])(transform|translate|scale|rotate|box-shadow|filter|backdrop-filter|-webkit-backdrop-filter)\s*:/g;
const MAX_MS = 700;
const MAX_STATE_MS = 200;
const MAX_RISE_PX = 24;

/**
 * The modules §1.5 removes: none may be imported, none may exist. The counter,
 * the parallax layer and its scroll loop came back (owner, 9 Dec 2026: only the
 * shaking was complained about); tilt, magnetic pull and wiggle stay out.
 */
export const REMOVED_MODULES = [
  "motion/useExit",
  "motion/useTilt",
  "motion/useWiggle",
  "motion/wiggle",
  "motion/SplitWords",
  "motion/LivePhone",
  "motion/live-screens",
  "motion/live-parts",
  "motion/live-keyframes.css",
  "motion/live.css",
  "motion/live-bg.json",
  "motion/live-rects.json",
  "motion/useLiveLoop",
  "motion/controls",
  "motion/no-wobble.test",
  "PhoneScreen",
] as const;
/**
 * Removed by a later piece, added to REMOVED_MODULES when it lands: the
 * Fashion Weeks slideshow's walker (P7).
 */
export const REMOVED_LATER = ["home/walker-paint"] as const;

function walk(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) return walk(path);
    return /\.(css|ts|tsx)$/.test(name) && !/\.test\.tsx?$/.test(name)
      ? [path]
      : [];
  });
}

export function scannedFiles(): string[] {
  return [
    ...walk(LANDING),
    ...readdirSync(HOME)
      .filter((n) => /^FashionCalendar/.test(n) && !/\.test\./.test(n))
      .map((n) => join(HOME, n)),
    TOKENS,
  ];
}

/** The text with comments blanked, so prose in a comment is never read as a class. */
function stripComments(text: string): string {
  return text
    .replace(/\/\*[\s\S]*?\*\//g, (m) => m.replace(/[^\n]/g, " "))
    .replace(/(^|[^:"'`\\])\/\/[^\n]*/g, (m, lead: string) =>
      lead.padEnd(m.length, " "),
    );
}

/** A class token split at the colons outside brackets: its variants, then its utility. */
function splitVariants(token: string): string[] {
  const parts: string[] = [];
  let depth = 0;
  let part = "";
  for (const ch of token) {
    if (ch === "[") depth += 1;
    if (ch === "]") depth -= 1;
    if (ch === ":" && depth === 0) {
      parts.push(part);
      part = "";
    } else part += ch;
  }
  parts.push(part);
  return parts;
}

function isStateVariant(variant: string): boolean {
  return (
    STATE_VARIANT.test(variant) || /^\[.*:(?:hover|active|focus)/.test(variant)
  );
}

function toMs(value: string, unit: string): number {
  return unit === "s" ? Number(value) * 1000 : Number(value);
}

function line(text: string, index: number): number {
  return text.slice(0, index).split("\n").length;
}

/** Every finding in one file's text, as `file:line message`. */
export function findings(name: string, raw: string): string[] {
  const text = stripComments(raw);
  const out: string[] = [];
  const at = (index: number, message: string) =>
    out.push(`${name}:${line(text, index)} ${message}`);

  for (const m of text.matchAll(/\binfinite\b/gi))
    at(m.index, "loops forever (infinite)");

  for (const m of text.matchAll(/linear\(([^)]*)\)/g)) {
    const stops = m[1].split(",").map((s) => parseFloat(s.trim()));
    if (stops.some((v) => Number.isFinite(v) && v > 1))
      at(m.index, `overshoots: linear(${m[1].slice(0, 40)}…)`);
  }

  for (const m of text.matchAll(/cubic-bezier\(([^)]*)\)/g)) {
    const [, y1, , y2] = m[1].split(",").map((s) => parseFloat(s));
    if ([y1, y2].some((y) => !Number.isFinite(y) || y < 0 || y > 1))
      at(m.index, `overshoots: cubic-bezier(${m[1]})`);
  }

  // CSS transition and animation declarations, and transitions set from script
  for (const m of text.matchAll(
    /(?:^|[\s;{])(transition(?:-property)?|animation(?:-duration)?)\s*:\s*([^;}]*)/g,
  )) {
    const [, prop, value] = m;
    if (prop.startsWith("transition")) {
      for (const part of value.split(",")) {
        const moved = part.trim().split(/\s+/)[0];
        if (
          moved &&
          !/^\d/.test(moved) &&
          !moved.startsWith("var(") &&
          !ALLOWED.has(moved)
        )
          at(m.index, `transition moves ${moved}`);
      }
    }
    for (const d of value.matchAll(/(\d+(?:\.\d+)?)(ms|s)\b/g))
      if (toMs(d[1], d[2]) > MAX_MS)
        at(m.index, `${prop} lasts ${d[0]} (over ${MAX_MS} ms)`);
  }
  for (const m of text.matchAll(/\.style\.transition\s*=\s*[`"']([^`"']*)/g))
    for (const part of m[1].split(",")) {
      const moved = part.trim().split(/\s+/)[0];
      if (moved && !ALLOWED.has(moved))
        at(m.index, `transition moves ${moved}`);
    }

  // keyframes may move only the allowed properties
  for (const m of text.matchAll(/@keyframes\s+([\w-]+)\s*\{([\s\S]*?\})\s*\}/g))
    for (const d of m[2].matchAll(/([a-z-]+)\s*:/g))
      if (!ALLOWED.has(d[1])) at(m.index, `@keyframes ${m[1]} moves ${d[1]}`);

  // script animations
  for (const m of text.matchAll(/\.animate\(([\s\S]{0,400}?)\)/g))
    if (/rotate|skew|scale|perspective|blur|filter|transform/.test(m[1]))
      at(m.index, "animate() moves a transform or filter");

  // Tailwind utilities (the copy modules hold words, not classes)
  const copy = /(-content|landing-clips)\.ts$/.test(name);
  for (const m of copy
    ? []
    : text.matchAll(
        /(?<![\w\-[.])((?:[\w-]+:)*)(transition(?:-\[[^\]]*\]|-[a-z]+)?)(?![\w\-[:(])/g,
      )) {
    const token = m[2];
    if (token in TAILWIND_TRANSITIONS) {
      if (TAILWIND_TRANSITIONS[token] === null)
        at(m.index, `${token} moves transforms or shadows`);
      continue;
    }
    const arbitrary = /^transition-\[([^\]]*)\]$/.exec(token);
    if (arbitrary)
      for (const moved of arbitrary[1].split(","))
        if (!ALLOWED.has(moved.trim())) at(m.index, `${token} moves ${moved}`);
  }
  for (const m of copy
    ? []
    : text.matchAll(
        /(?<![\w-])([\w-]+:)*duration-(?:\[(\d+)ms\]|(\d+))(?![\w-])/g,
      )) {
    const ms = Number(m[2] ?? m[3]);
    if (ms > MAX_MS) at(m.index, `duration-${ms} (over ${MAX_MS} ms)`);
  }
  // a class string with a hover, press or focus state holds its transition to 200 ms
  for (const m of copy ? [] : text.matchAll(/(["'`])((?:(?!\1)[^\n])*)\1/g)) {
    const classes = m[2];
    if (!/(^|\s)(hover|active|focus|focus-visible):/.test(classes)) continue;
    for (const d of classes.matchAll(/duration-(?:\[(\d+)ms\]|(\d+))/g)) {
      const ms = Number(d[1] ?? d[2]);
      if (ms > MAX_STATE_MS)
        at(
          m.index,
          `a hover, press or focus lasts ${ms} ms (over ${MAX_STATE_MS})`,
        );
    }
  }
  // CSS rules for hover, press and focus
  for (const m of text.matchAll(
    /([^{}]*:(?:hover|active|focus)[^{}]*)\{([^}]*)\}/g,
  ))
    for (const d of m[2].matchAll(/(\d+(?:\.\d+)?)(ms|s)\b/g))
      if (toMs(d[1], d[2]) > MAX_STATE_MS)
        at(m.index, `a hover, press or focus lasts ${d[0]}`);

  for (const m of text.matchAll(/active:scale-/g))
    at(m.index, "a press scales");

  // no hover, press or focus moves, shadows or filters (§1.6)
  for (const m of copy ? [] : text.matchAll(/[^\s"'`{}]*:[^\s"'`{}]+/g)) {
    const parts = splitVariants(m[0]);
    const utility = parts.pop()!.replace(/^!/, "");
    if (parts.some(isStateVariant) && MOVING_UTILITY.test(utility))
      at(
        m.index,
        `a hover, press or focus moves, shadows or filters (${m[0]})`,
      );
  }
  for (const m of text.matchAll(
    /([^{}]*:(?:hover|active|focus|focus-visible|focus-within)\b[^{}]*)\{([^}]*)\}/g,
  ))
    // a CSS selector, never script that happens to hold ":hover" before a brace
    for (const d of /^[^"'`=;]*$/.test(m[1])
      ? m[2].matchAll(MOVING_PROPERTY)
      : [])
      at(
        m.index,
        `a hover, press or focus rule sets ${d[1]} (${m[1].trim().slice(0, 50)})`,
      );

  // the reveal's rise is at most 24 px
  for (const m of text.matchAll(/--ln-rise:\s*(\d+(?:\.\d+)?)px/g))
    if (Number(m[1]) > MAX_RISE_PX) at(m.index, `the rise is ${m[1]} px`);
  for (const m of text.matchAll(/translate:\s*([^;]*);/g))
    for (const d of m[1].matchAll(/(-?\d+(?:\.\d+)?)px/g))
      if (Math.abs(Number(d[1])) > MAX_RISE_PX)
        at(m.index, `translate of ${d[0]} (over ${MAX_RISE_PX} px)`);

  // nothing loops: no looping video, no progress hairline, no fast-scroll mode
  for (const m of text.matchAll(/<video\b[^>]*?\sloop(?=[\s>=/])/g))
    at(m.index, "a video loops");
  for (const m of text.matchAll(
    /ln-progress|data-scrolling|FAST_SCROLL|ln-glow|ln-backdrop/g,
  ))
    at(m.index, `${m[0]} is removed motion`);

  // removed modules
  for (const m of text.matchAll(/(?:from|import)\s*\(?\s*["']([^"']+)["']/g)) {
    const spec = m[1];
    if (
      REMOVED_MODULES.some(
        (removed) =>
          spec === `./${removed}` ||
          spec.endsWith(`/${removed}`) ||
          spec.endsWith(`/${removed.split("/").pop()}`),
      )
    )
      at(m.index, `imports removed ${spec}`);
  }
  return out;
}

describe("G1 calm motion, static", () => {
  it("finds nothing that loops, overshoots, tilts, scales, blurs or outlasts its time", () => {
    const files = scannedFiles();
    const found = files.flatMap((file) =>
      findings(relative(WEB, file), readFileSync(file, "utf8")),
    );
    console.info(`G1 read ${files.length} files, ${found.length} findings`);
    expect(files.length).toBeGreaterThan(30);
    expect(found).toEqual([]);
  });

  it("leaves no removed motion module on disk", () => {
    const left = REMOVED_MODULES.filter((m) =>
      [".ts", ".tsx", ""].some((ext) =>
        existsSync(join(LANDING, `${m}${ext}`)),
      ),
    );
    console.info(`G1 checked ${REMOVED_MODULES.length} removed modules`);
    expect(left).toEqual([]);
  });

  it("catches each kind of finding (the guard reads what it claims to)", () => {
    const bad = [
      ".a { animation: spin 1s infinite; }",
      "--ln-spring: linear(0, 1.06 40%, 1);",
      "--x: cubic-bezier(0.34, 1.32, 0.64, 1);",
      ".a { transition: transform 300ms ease; }",
      ".a { transition: opacity 900ms ease; }",
      "@keyframes k { from { rotate: 3deg; } }",
      'el.animate([{ transform: "scale(1.1)" }], 300);',
      'const c = "transition-[filter] duration-700";',
      'const c = "transition duration-150";',
      'const c = "duration-1000";',
      'const c = "hover:bg-x duration-300";',
      ".a:hover { transition: color 300ms; }",
      'const c = "active:scale-[0.98]";',
      'const c = "hover:-translate-y-0.5";',
      'const c = "active:translate-y-px";',
      'const c = "hover:shadow-lg";',
      'const c = "md:hover:scale-105";',
      'const c = "group-hover:rotate-1";',
      'const c = "focus-visible:ring-2";',
      'const c = "hover:brightness-110";',
      'const c = "hover:[transform:translateY(-2px)]";',
      'const c = "[&:hover]:scale-105";',
      'const c = "motion-safe:hover:-translate-y-1";',
      ".a:hover { transform: translateY(-2px); }",
      ".a:active { box-shadow: 0 0 0 2px red; }",
      ".a:focus-visible { filter: brightness(1.1); }",
      "--ln-rise: 32px;",
      '<video src="x" loop muted />',
      'import { useWiggle } from "./motion/useWiggle";',
      'import { useTilt } from "./motion/useTilt";',
      '<div className="ln-progress" />',
    ];
    for (const sample of bad)
      expect(findings("sample", sample).length, sample).toBeGreaterThan(0);
    const good = [
      ".a { transition: opacity 600ms var(--ln-ease), translate 700ms var(--ln-ease); }",
      'const c = "transition-[color,background-color,border-color] duration-150 active:duration-[80ms] hover:bg-ln-hover";',
      "--ln-rise: 24px;",
      "// a transition that scales, in prose only",
      "mesh.scale.setScalar(1.2);",
      'const c = "hover:bg-ln-hover active:bg-ln-pressed hover:text-ln-accent-pressed";',
      'const c = "group-hover:opacity-100 focus-visible:outline-2 -translate-x-1/2";',
      ".a:hover { background-image: linear-gradient(red, red); }",
      'const url = "https://example.com/a:hover";',
      'import { Counter } from "./motion/Counter";',
      'import { Parallax } from "./motion/Parallax";',
      "el.style.transform = `translate3d(0, ${y}px, 0)`;",
    ];
    for (const sample of good)
      expect(findings("sample", sample), sample).toEqual([]);
  });
});
