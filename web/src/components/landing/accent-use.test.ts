import { readFileSync, readdirSync } from "node:fs";
import { join, relative } from "node:path";
import { describe, expect, it } from "vitest";

// The brand purple is for the primary buttons and the section grounds only: hovers, the active nav item, list marks,
// icon circles, text links and player controls are neutral ink and grey; the scroll progress line stays purple (owner, 13 Dec 2026).
const ROOT = __dirname;
const SMALL_PART_ACCENT =
  /hover:bg-ln-accent-tint|active:bg-ln-accent-tint|aria-\[current[^\]]*\]:(bg|text)-ln-accent|INK\.accent|text-ln-accent-pressed|rounded-full bg-ln-accent/;
/** Where the colour means something: the app's own screens drawn on the landing, the diagram's request legend. */
const ALLOWED = [
  /^device\//,
  /^landing-type\.ts:\d+: accent: /,
  /^open-source\/ArchitectureDiagram\.tsx:.*request:/,
];

function files(dir: string): string[] {
  return readdirSync(dir, { withFileTypes: true }).flatMap((d) =>
    d.isDirectory()
      ? files(join(dir, d.name))
      : /\.(css|tsx?)$/.test(d.name) && !/\.test\./.test(d.name)
        ? [join(dir, d.name)]
        : [],
  );
}

describe("brand colour on the landing", () => {
  it("no small part is painted in the brand purple", () => {
    const bad: string[] = [];
    for (const file of files(ROOT)) {
      const rel = relative(ROOT, file);
      readFileSync(file, "utf8")
        .split("\n")
        .forEach((line, i) => {
          const at = `${rel}:${i + 1}: ${line.trim()}`;
          if (SMALL_PART_ACCENT.test(line) && !ALLOWED.some((a) => a.test(at)))
            bad.push(at);
        });
    }
    expect(bad).toEqual([]);
  });
});

// A card is its own surface on the ground, never outlined (owner, 13 Dec 2026: "get rid of the white border outlines of every card").
describe("landing cards", () => {
  it("no card is drawn with an outline", () => {
    const CARD_OUTLINE =
      /rounded-(?:2xl|3xl|xl|\[20px\]|\(--ln-radius-card\)|\(--ap-radius-xl\))[^"]*\bborder\b(?!-dashed)[^"]*bg-ln-(?:surface|raised|ground)|ln-card-edge/;
    const bad: string[] = [];
    for (const file of files(ROOT)) {
      const rel = relative(ROOT, file);
      if (rel.startsWith("device/")) continue;
      readFileSync(file, "utf8")
        .split("\n")
        .forEach((line, i) => {
          if (CARD_OUTLINE.test(line) && !/border-dashed/.test(line))
            bad.push(`${rel}:${i + 1}: ${line.trim()}`);
        });
    }
    expect(bad).toEqual([]);
  });
});
