import { readFileSync, readdirSync, statSync } from "node:fs";
import { join, relative } from "node:path";
import { describe, expect, it } from "vitest";

// Bands that meet with no gap (spec C85 §1.1): every rule written up to a
// band's edge stops where the next band's rule starts. In Tailwind v4
// `max-[Npx]` means a width under N, so `max-[743px]` beside `min-[744px]`
// leaves 743 to 744 where neither applies (at exactly 743 a button lost its
// full width and the footer columns collapsed at 833). The rule up to a band
// that starts at N is `max-[Npx]`; in CSS and matchMedia it is
// `(width < Npx)`, since `max-width: 743px` still leaves 743 to 744 to a
// zoomed or fractional window. Over every .css, .ts and .tsx of the landing,
// its tokens and the Fashion Weeks section, this fails on any max rule that
// ends one pixel or less short of a band edge the same files start.

const WEB = join(__dirname, "../../..");
const SOURCES = [
  join(WEB, "src/components/landing"),
  join(WEB, "src/components/home"),
  join(WEB, "src/design/landing-tokens.css"),
];

function files(path: string): string[] {
  if (statSync(path).isFile()) return [path];
  return readdirSync(path).flatMap((name) => {
    const child = join(path, name);
    if (statSync(child).isDirectory()) return files(child);
    return /\.(css|tsx?)$/.test(name) && !/\.test\.tsx?$/.test(name)
      ? [child]
      : [];
  });
}

/** Viewport band starts: `min-[Npx]:` (not the `@min-` container variant) and CSS `min-width: Npx` / `width >= Npx`. */
const MIN = [
  /(?<![@\w-])min-\[(\d+(?:\.\d+)?)px\]:/g,
  /min-width:\s*(\d+(?:\.\d+)?)px/g,
  /width\s*>=\s*(\d+(?:\.\d+)?)px/g,
];
/** Viewport band ends: `max-[Npx]:`, CSS `max-width: Npx` and `width <= Npx` (each up to and including N or under it). */
const MAX = [
  { re: /(?<![@\w-])max-\[(\d+(?:\.\d+)?)px\]:/g, kind: "max-[Npx]" },
  { re: /max-width:\s*(\d+(?:\.\d+)?)px/g, kind: "max-width" },
  { re: /width\s*<=\s*(\d+(?:\.\d+)?)px/g, kind: "width <=" },
];

export function readBreakpoints(paths: string[]) {
  const starts = new Set<number>();
  const ends: { file: string; line: number; kind: string; px: number }[] = [];
  for (const file of paths) {
    const text = readFileSync(file, "utf8");
    for (const re of MIN)
      for (const m of text.matchAll(re)) starts.add(Number(m[1]));
    for (const { re, kind } of MAX)
      for (const m of text.matchAll(re))
        ends.push({
          file: relative(WEB, file),
          line: text.slice(0, m.index).split("\n").length,
          kind,
          px: Number(m[1]),
        });
  }
  return { starts, ends };
}

/** The max rules that stop short of a band start: a `max-[N]` with a start in (N, N + 1], or a `max-width: N` with a start in (N, N + 1]. */
export function gaps(paths: string[]) {
  const { starts, ends } = readBreakpoints(paths);
  const out: string[] = [];
  for (const end of ends)
    for (const start of starts)
      if (start > end.px && start - end.px <= 1)
        out.push(
          `${end.file}:${end.line}: ${end.kind} ${end.px}px stops short of the band starting at ${start}px; write ${
            end.kind === "max-[Npx]"
              ? `max-[${start}px]`
              : `(width < ${start}px)`
          }`,
        );
  return { starts, ends, out };
}

describe("landing bands meet with no gap", () => {
  it("no max rule ends a pixel short of a band start", () => {
    const paths = SOURCES.flatMap(files);
    const { starts, ends, out } = gaps(paths);
    console.info(
      `breakpoints: read ${paths.length} files, ${starts.size} band starts, ${ends.length} max rules; ${out.length} findings`,
    );
    expect(paths.length).toBeGreaterThan(50);
    expect(starts.size).toBeGreaterThan(2);
    expect(ends.length).toBeGreaterThan(0);
    expect(out).toEqual([]);
  });
});
