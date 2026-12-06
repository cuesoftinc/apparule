import { readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { captionBoxesHash, captionFontSettings } from "./caption-boxes-source";

const FILE = join(__dirname, "fashion-caption-boxes.json");
const meta = (): { today: string; hash: string } =>
  JSON.parse(readFileSync(FILE, "utf8")).meta;

// `make caption-boxes` re-measures the boxes, then runs this file with UPDATE_CAPTION_BOXES=1 to record the hash of what it measured.
if (process.env.UPDATE_CAPTION_BOXES === "1") {
  it("records the hash of the copy and font settings the boxes were measured with", () => {
    const data = JSON.parse(readFileSync(FILE, "utf8"));
    data.meta.hash = captionBoxesHash(data.meta.today);
    writeFileSync(FILE, `${JSON.stringify(data, null, 2)}\n`);
  });
}

describe("caption boxes are current", () => {
  it("were measured with the caption copy and font settings the page ships: re-measure with `make caption-boxes` when this fails", () => {
    const { today, hash } = meta();
    expect(today).toMatch(/^\d{4}-\d{2}-\d{2}$/);
    expect(captionBoxesHash(today)).toBe(hash);
  });

  it("goes stale when a font setting or a line of copy changes", () => {
    const { today } = meta();
    const before = captionBoxesHash(today);
    // a different day can show different copy (On now, Next edition, Latest edition)
    const other = ["2026-03-15", "2026-06-15", "2026-09-15"].map(
      captionBoxesHash,
    );
    expect(other.some((hash) => hash !== before)).toBe(true);
    const font = captionFontSettings();
    expect(font).toContain("Space_Grotesk");
    expect(font).toContain("function Caption(");
    expect(font).toContain("text-[26px]/8");
  });
});
