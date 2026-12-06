import { readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";

const ROOT = join(__dirname, "..");
const ALLOWED = new Set([
  "lib/uuid.ts",
  "lib/copy-text.ts",
  "controllers/use-conversation.ts",
]);

function walk(dir: string, out: string[] = []): string[] {
  for (const name of readdirSync(dir)) {
    const p = join(dir, name);
    if (statSync(p).isDirectory()) walk(p, out);
    else if (/\.(ts|tsx)$/.test(name) && !/\.test\./.test(name)) out.push(p);
  }
  return out;
}

describe("secure-context-only APIs", () => {
  const files = walk(ROOT);
  it("reads source files", () => {
    expect(files.length).toBeGreaterThan(100);
  });
  it("uses uuid() and copyText(), never the raw secure-context calls", () => {
    const bad = files
      .filter((f) => !ALLOWED.has(f.slice(ROOT.length + 1)))
      .filter((f) =>
        /crypto\.randomUUID\(|navigator\.clipboard\.writeText\(/.test(
          readFileSync(f, "utf8"),
        ),
      );
    expect(bad).toEqual([]);
  });
});
