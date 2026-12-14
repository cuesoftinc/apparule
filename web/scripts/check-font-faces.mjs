#!/usr/bin/env node
// Fails the build when a font stack lists the generated "<family> Fallback" face
// of a font that covers only a few characters (next/font's size-adjusted local
// Arial, which covers every character) before another web font: the browser draws everything in that fallback and never
// loads the faces after it (v1.2.10 drew the whole site in Arial this way).
// Run after `next build`: node scripts/check-font-faces.mjs [.next]
import { readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";

const root = join(process.argv[2] ?? ".next", "static");

function cssFiles(dir) {
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) return cssFiles(path);
    return name.endsWith(".css") ? [path] : [];
  });
}

const css = cssFiles(root)
  .map((file) => readFileSync(file, "utf8"))
  .join("\n");

const faceRules = [...css.matchAll(/@font-face\s*\{([^}]*)\}/g)].map(
  (m) => m[1],
);
const familyOf = (body) =>
  /font-family:\s*["']?([^;"'}]+)/.exec(body)?.[1].trim() ?? "";
const webFonts = new Set(
  faceRules.map(familyOf).filter((f) => f && !f.endsWith(" Fallback")),
);

// Code points a unicode-range covers ("U+20A6", "U+0000-00FF", "U+4??").
function rangeSize(body) {
  const range = /unicode-range:\s*([^;}]+)/.exec(body)?.[1];
  if (!range) return Infinity;
  return range.split(",").reduce((sum, part) => {
    const [a, b] = part.trim().replace(/^U\+/i, "").split("-");
    if (a.includes("?")) return sum + 16 ** (a.match(/\?/g)?.length ?? 0);
    return sum + (b ? parseInt(b, 16) - parseInt(a, 16) + 1 : 1);
  }, 0);
}

// A family whose faces together cover only a few characters (the naira sign):
// its generated fallback must never stand in front of the real text faces.
const narrow = new Set(
  [...webFonts].filter((family) => {
    const sizes = faceRules
      .filter((b) => familyOf(b) === family)
      .map(rangeSize);
    return Math.max(...sizes) < 256;
  }),
);

const vars = new Map();
for (const [, name, value] of css.matchAll(/(--[\w-]+)\s*:\s*([^;}]+)/g)) {
  if (!vars.has(name) || !vars.get(name).includes(value)) {
    vars.set(name, [...(vars.get(name) ?? []), value]);
  }
}

function expand(value, depth = 0) {
  if (depth > 8) return [value];
  const m = /var\((--[\w-]+)(?:,[^)]*)?\)/.exec(value);
  if (!m) return [value];
  return (vars.get(m[1]) ?? [""]).flatMap((v) =>
    expand(value.replace(m[0], v), depth + 1),
  );
}

const stacks = [
  ...[...css.matchAll(/font-family\s*:\s*([^;}]+)/g)].map((m) => m[1]),
  ...[...vars.entries()]
    .filter(([name]) => /font/.test(name))
    .flatMap(([, values]) => values),
].flatMap((v) => expand(v));

const problems = new Set();
for (const stack of stacks) {
  const names = stack
    .split(",")
    .map((s) => s.trim().replace(/^["']|["']$/g, ""))
    .filter(Boolean);
  const fallback = names.findIndex(
    (n) =>
      n.endsWith(" Fallback") && narrow.has(n.slice(0, -" Fallback".length)),
  );
  if (fallback < 0) continue;
  const later = names.slice(fallback + 1).find((n) => webFonts.has(n));
  if (later)
    problems.add(
      `"${names[fallback]}" comes before "${later}" in: ${names.slice(0, 6).join(", ")}`,
    );
}

if (problems.size) {
  for (const p of problems) console.error(p);
  console.error(
    "A fallback face covers every character; set adjustFontFallback: false on its font or move it last.",
  );
  process.exit(1);
}
console.log(
  `checked ${stacks.length} font stacks: no fallback face ahead of a web font`,
);
