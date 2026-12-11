// @vitest-environment node
// Dialogs centre in the dimmed room beside the nav rail (7 Dec 2026 review
// of the desktop pass: Filters, Post Options and Request This Outfit sat
// 36 px left of it). A fixed layer centred with left 50% and top 50% must
// add the rail's half width, `left-[calc(50%+var(--rail-half))]`
// (globals.css sets --rail-half to 36 px where the rail is drawn and 0
// elsewhere); a plain `left-1/2` on a fixed, vertically centred layer is
// refused everywhere in src, and so is a fixed layer spanning the window
// (`inset-x-0`) that centres itself with `mx-auto` (the Reels comments sheet
// sat 36 px off the room until 8 Dec 2026). Layers that cover the whole
// window (the story viewer, the live room) centre with flex and are not
// affected.
import { readdirSync, readFileSync } from "node:fs";
import { join, relative } from "node:path";
import { describe, expect, it } from "vitest";

const SRC = join(__dirname, "..");

function sources(dir: string): string[] {
  const out: string[] = [];
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    const path = join(dir, entry.name);
    if (entry.isDirectory()) {
      if (entry.name !== "generated") out.push(...sources(path));
    } else if (/\.tsx$/.test(entry.name) && !/\.test\./.test(entry.name)) {
      out.push(path);
    }
  }
  return out;
}

/** Class strings of fixed layers centred on the window, as `file:line`. */
function windowCentred(files: { name: string; text: string }[]) {
  const found: string[] = [];
  const string = /"[^"]*"|`[^`]*`/g;
  for (const { name, text } of files) {
    text.split("\n").forEach((line, i) => {
      for (const [chunk] of line.matchAll(string)) {
        const classes = chunk.slice(1, -1).split(/\s+/);
        const has = (c: RegExp) => classes.some((k) => c.test(k));
        // the class string may carry the rest on nearby lines (clsx arrays)
        const near = text
          .split("\n")
          .slice(Math.max(0, i - 6), i + 7)
          .join(" ");
        const fixed = /(^|[\s"'`:])fixed(\s|["'`])/.test(near);
        if (has(/^(md:)?start-1\/2$/) && has(/^(md:)?top-1\/2$/) && fixed) {
          found.push(`${name}:${i + 1}`);
        } else if (
          has(/^fixed$/) &&
          has(/^inset-x-0$/) &&
          has(/^(\w+:)?mx-auto$/)
        ) {
          found.push(`${name}:${i + 1}`);
        }
      }
    });
  }
  return found;
}

describe("dialogs centre beside the rail", () => {
  it("no fixed layer is centred on the window with start-1/2", () => {
    const files = sources(SRC).map((file) => ({
      name: relative(SRC, file),
      text: readFileSync(file, "utf8"),
    }));
    expect(files.length).toBeGreaterThan(100);
    expect(windowCentred(files)).toEqual([]);
  });

  it("the scan catches the pre-fix Sheet class", () => {
    const before =
      '"fixed z-40 flex max-h-[85vh]",\n"start-1/2 top-1/2 -translate-x-1/2 -translate-y-1/2",';
    expect(windowCentred([{ name: "Sheet.tsx", text: before }])).toEqual([
      "Sheet.tsx:2",
    ]);
    const after = before.replace(
      "start-1/2",
      "start-[calc(50%+var(--rail-half))]",
    );
    expect(windowCentred([{ name: "Sheet.tsx", text: after }])).toEqual([]);
  });

  it("the scan catches the pre-fix Reels comments sheet", () => {
    const before =
      'className="fixed inset-x-0 bottom-0 z-40 h-[62dvh] md:mx-auto md:max-w-[560px]"';
    expect(windowCentred([{ name: "ReelsScreen.tsx", text: before }])).toEqual([
      "ReelsScreen.tsx:1",
    ]);
    expect(
      windowCentred([
        {
          name: "ReelsScreen.tsx",
          text: '"fixed bottom-0 z-40 h-[62dvh]",\n"inset-x-0",',
        },
      ]),
    ).toEqual([]);
  });
});
