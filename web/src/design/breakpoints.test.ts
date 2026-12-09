// @vitest-environment node
// One tablet edge (C84, 7 Dec 2026): the web app's tablet band starts at md,
// 744 px, the iPad portrait width, so an iPad never gets the phone layout and
// the rail, the pages and their scripts switch at the same width. Tailwind's
// stock 768 edge, written as an arbitrary value or a media query, splits the
// band and is refused everywhere in src.
import { readdirSync, readFileSync } from "node:fs";
import { join, relative } from "node:path";
import { describe, expect, it } from "vitest";

const SRC = join(__dirname, "..");
const STALE_EDGE =
  /(?:min|max)-\[76[78]px\]:|\((?:min|max)-width:\s*76[78]px\)|max-width:\s*767px|min-width:\s*768px/;

function sources(dir: string): string[] {
  const out: string[] = [];
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    const path = join(dir, entry.name);
    if (entry.isDirectory()) {
      if (entry.name !== "generated") out.push(...sources(path));
    } else if (
      /\.(tsx?|css)$/.test(entry.name) &&
      !/\.test\./.test(entry.name)
    ) {
      out.push(path);
    }
  }
  return out;
}

/** Lines that use the 767 or 768 edge, as `file:line: text`. */
function staleEdges(files: string[]): string[] {
  const found: string[] = [];
  for (const file of files) {
    readFileSync(file, "utf8")
      .split("\n")
      .forEach((line, i) => {
        if (STALE_EDGE.test(line)) {
          found.push(`${relative(SRC, file)}:${i + 1}: ${line.trim()}`);
        }
      });
  }
  return found;
}

describe("the tablet edge is 744", () => {
  const files = sources(SRC);

  it("reads the sources", () => {
    expect(files.length).toBeGreaterThan(300);
  });

  it("md is 744 px and every breakpoint is in px", () => {
    const css = readFileSync(join(SRC, "app/globals.css"), "utf8");
    expect(css).toMatch(/--breakpoint-md:\s*744px;/);
    const points = [...css.matchAll(/--breakpoint-([a-z0-9]+):\s*([^;]+);/g)];
    expect(points.map((p) => p[1])).toEqual(["sm", "md", "lg", "xl", "2xl"]);
    // one unit with min-[880px] and the rest, so variants order by width
    for (const p of points) expect(p[2]).toMatch(/^\d+px$/);
  });

  it("no source splits the band at 767 or 768", () => {
    expect(staleEdges(files)).toEqual([]);
  });

  it("the scan finds a stale edge", () => {
    const probe = [
      'className="min-[768px]:w-80"',
      'className="max-[767px]:hidden"',
      'useMediaQuery("(max-width: 767px)")',
      'sizes="(max-width: 768px) 100vw"',
    ];
    for (const line of probe) expect(STALE_EDGE.test(line)).toBe(true);
    expect(STALE_EDGE.test('className="md:w-80 max-md:hidden"')).toBe(false);
  });
});
