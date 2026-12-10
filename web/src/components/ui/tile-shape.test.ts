// R34: a grid tile, card or cover keeps one shape at every width. Scans every
// class string under src (the landing page, its scenes and the capture
// editors in components/create are capture frames, not grids) for a tile whose
// aspect or height changes per breakpoint.
import { readdirSync, readFileSync, statSync } from "node:fs";
import { join, relative } from "node:path";
import { describe, expect, it } from "vitest";
import { TILE_ASPECT } from "./tile-shape";

const SRC = join(__dirname, "..", "..");
const SKIPPED = [
  "components/landing/",
  "components/home/",
  "components/create/",
  "legacy/",
];

function sources(dir: string, out: string[] = []): string[] {
  for (const name of readdirSync(dir)) {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) sources(path, out);
    else if (/\.tsx?$/.test(name) && !/\.test\.tsx?$/.test(name))
      out.push(path);
  }
  return out;
}

const files = sources(SRC).filter((f) => {
  const rel = relative(SRC, f);
  return !SKIPPED.some((s) => rel.startsWith(s)) && !rel.includes("scenes");
});

const BREAKPOINT =
  /^(?:sm|md|lg|xl|2xl|max-[a-z0-9]+|min-\[[^\]]+\]|max-\[[^\]]+\]):/;

export interface Finding {
  file: string;
  line: number;
  rule: string;
  text: string;
}

/** Every quoted or template string of a source file, with its line. */
function strings(source: string): { line: number; text: string }[] {
  const found: { line: number; text: string }[] = [];
  const pattern = /"((?:[^"\\\n]|\\.)*)"|`((?:[^`\\]|\\.)*)`/g;
  for (const m of source.matchAll(pattern)) {
    const text = m[1] ?? m[2] ?? "";
    const line = source.slice(0, m.index).split("\n").length;
    found.push({ line, text });
  }
  return found;
}

export function scan(file: string, source: string): Finding[] {
  const findings: Finding[] = [];
  for (const { line, text } of strings(source)) {
    if (!text.includes("aspect-") && !/\bh-\[/.test(text)) continue;
    const tokens = text.split(/\s+/).filter(Boolean);
    const aspects = tokens.filter((t) => /(^|:)aspect-/.test(t));
    const prefixedAspect = aspects.filter((t) => BREAKPOINT.test(t));
    if (prefixedAspect.length > 0) {
      findings.push({
        file,
        line,
        rule: "aspect changes per breakpoint",
        text: prefixedAspect.join(" "),
      });
    }
    // A tile with a fixed pixel height and another height from a breakpoint
    // (or an aspect from one) is a different shape at each width.
    const fixedHeight = tokens.some((t) => /^h-\[\d{3,}px\]$/.test(t));
    const wideHeight = tokens.filter(
      (t) =>
        BREAKPOINT.test(t) &&
        /:(h|min-h)-/.test(t) &&
        !/:h-(auto|full)$/.test(t),
    );
    const tile =
      tokens.includes("overflow-hidden") &&
      tokens.some((t) =>
        /^bg-(raised|border\/30|immersive-card|immersive|media-track)$/.test(t),
      );
    if (fixedHeight && tile && wideHeight.length > 0) {
      findings.push({
        file,
        line,
        rule: "cover height changes per breakpoint",
        text: wideHeight.join(" "),
      });
    }
    if (
      fixedHeight &&
      aspects.length > 0 &&
      tokens.some((t) => /^(sm|md|lg|xl|min-\[[^\]]+\]):h-auto$/.test(t))
    ) {
      findings.push({
        file,
        line,
        rule: "fixed height and an aspect from a breakpoint",
        text: text.slice(0, 80),
      });
    }
  }
  return findings;
}

describe("tile shape at every width (R34)", () => {
  it("reads the source it is meant to read", () => {
    expect(files.length).toBeGreaterThan(100);
    const aspectStrings = files.flatMap((f) =>
      strings(readFileSync(f, "utf8")).filter((s) =>
        s.text.includes("aspect-"),
      ),
    );
    expect(aspectStrings.length).toBeGreaterThan(5);
    expect(TILE_ASPECT).toBe("aspect-[129.667/172]");
  });

  it("no tile, card or cover changes aspect or height per breakpoint", () => {
    const findings = files.flatMap((f) =>
      scan(relative(SRC, f), readFileSync(f, "utf8")),
    );
    expect(findings).toEqual([]);
  });

  it("the scanner catches each way a tile changes shape", () => {
    const cases = [
      'x = "h-[260px] md:aspect-[4/5] md:h-auto overflow-hidden rounded-2xl"',
      'x = "relative aspect-square md:aspect-video w-full"',
      'x = "relative h-[220px] overflow-hidden bg-raised md:h-[280px]"',
      'x = "h-[200px] min-[900px]:aspect-video"',
    ];
    for (const c of cases)
      expect(scan("probe.tsx", c).length).toBeGreaterThan(0);
    expect(
      scan(
        "probe.tsx",
        'x = "aspect-[129.667/172] w-full overflow-hidden bg-raised"',
      ),
    ).toEqual([]);
  });
});
