// Every line that says when capture photos are deleted says what the code
// does: SaveSession sets retention_until 30 days after a save, and the sweep
// deletes the photos then (flows/vault.md, Save row); none says they go as
// soon as they are processed.
import { existsSync, readFileSync, readdirSync, statSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";

const SRC = join(__dirname, "../../..");
const ARB = join(SRC, "../../mobile/flutter/lib/l10n/app_en.arb");

function sources(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) return sources(path);
    return /\.tsx?$/.test(name) && !/\.test\.tsx?$/.test(name) ? [path] : [];
  });
}

/** Sentences, with JSX line wrapping folded, that say capture photos are deleted. */
function retentionLines(text: string): string[] {
  return (text.replace(/\s+/g, " ").match(/[^.>"]*photos[^.<"]*\./gi) ?? [])
    .map((s) => s.trim())
    .filter((s) => /capture photos/i.test(s) && /delet/i.test(s));
}

describe("capture photo retention copy", () => {
  const files = [...sources(SRC), ...(existsSync(ARB) ? [ARB] : [])];
  const lines = files.flatMap((file) =>
    retentionLines(readFileSync(file, "utf8")).map((line) => ({ file, line })),
  );

  it("finds the lines it checks", () => {
    // The vault results note, Settings Privacy and the app's Photo Retention.
    expect(lines.length).toBeGreaterThanOrEqual(3);
  });

  it.each(lines.map(({ file, line }) => [file.slice(SRC.length), line]))(
    "%s says photos go after 30 days: %s",
    (_file, line) => {
      expect(line).toMatch(/30 days/);
      expect(line).not.toMatch(/after (processing|measuring)|once processed/i);
    },
  );
});
