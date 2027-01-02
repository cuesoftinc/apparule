#!/usr/bin/env node
/**
 * First-load guard. The root layout, the root error and not-found pages and the home page ship in the first load of the
 * site's front door, and the
 * bundler keeps every glyph of an icon barrel a file imports, so one icon from "@/components/icons" put 70 KB of
 * gzip script in front of the home page's largest contentful paint (Lighthouse mobile, issue 458). Nothing reachable from
 * those files by a static import may import the whole icon set; they take what they draw from
 * src/components/icons/first-load.tsx. A dynamic import() is a separate chunk and is allowed.
 */
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const root = path.join(
  path.dirname(fileURLToPath(import.meta.url)),
  "..",
  "src",
);
const ENTRIES = [
  "app/layout.tsx",
  "app/page.tsx",
  "app/error.tsx",
  "app/global-error.tsx",
  "app/not-found.tsx",
];
const FORBIDDEN = new Set([
  "components/icons/index.ts",
  "components/icons/glyphs.tsx",
]);
const EXTENSIONS = ["", ".ts", ".tsx", "/index.ts", "/index.tsx"];

function resolve(spec, from) {
  const base = spec.startsWith("@/")
    ? path.join(root, spec.slice(2))
    : spec.startsWith(".")
      ? path.resolve(path.dirname(from), spec)
      : null;
  if (!base) return null;
  for (const extension of EXTENSIONS) {
    const file = base + extension;
    if (fs.existsSync(file) && fs.statSync(file).isFile()) return file;
  }
  return null;
}

const STATIC_IMPORT =
  /^\s*(?:import|export)\s+(?!type\b)(?:[^'"]*?\sfrom\s+)?["']([^"']+)["']/gm;
const parent = new Map(ENTRIES.map((entry) => [path.join(root, entry), null]));
const queue = [...parent.keys()];
const failures = [];
while (queue.length) {
  const file = queue.shift();
  const relative = path.relative(root, file).split(path.sep).join("/");
  if (FORBIDDEN.has(relative)) {
    const chain = [];
    for (let at = file; at; at = parent.get(at))
      chain.push(path.relative(root, at));
    failures.push(chain.reverse().join(" > "));
    continue;
  }
  const source = fs.readFileSync(file, "utf8");
  for (const match of source.matchAll(STATIC_IMPORT)) {
    const target = resolve(match[1], file);
    if (!target || parent.has(target)) continue;
    parent.set(target, file);
    queue.push(target);
  }
}

if (failures.length) {
  console.error(
    "check-first-load: the first load of every route reaches the whole icon set:",
  );
  for (const failure of failures) console.error(`  ${failure}`);
  console.error(
    'Import the glyph from "@/components/icons/first-load" (add it there), or load the view with import().',
  );
  process.exit(1);
}
console.log(
  "check-first-load: the root layout, home page and error pages reach no icon barrel",
);
