// Right-to-left reading needs start and end in class names, never left and
// right. Anything that must stay physical is listed here with its reason.
import { readdirSync, readFileSync, statSync } from "node:fs";
import { join, relative, resolve } from "node:path";
import { describe, expect, it } from "vitest";

const ROOT = resolve(process.cwd(), "src");
const PHYSICAL =
  /(?<![\w-])-?(?:pl|pr|ml|mr|left|right|scroll-pl|scroll-pr|border-l|border-r|rounded-l|rounded-r|rounded-tl|rounded-tr|rounded-bl|rounded-br)-(?:\d|\[|px\b|auto|full|1\/|0\b)|text-(?:left|right)\b/g;

/** File, then the physical class it may keep. */
const ALLOWED: [string, string][] = [];

function files(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) return files(path);
    return /\.(tsx|ts)$/.test(name) && !/\.test\./.test(name) ? [path] : [];
  });
}

describe("logical class names", () => {
  it("uses start and end, not left and right", () => {
    const found: string[] = [];
    let scanned = 0;
    for (const file of files(ROOT)) {
      if (file.includes(`${"/"}i18n${"/"}`)) continue;
      scanned += 1;
      for (const line of readFileSync(file, "utf8").split("\n")) {
        const code = line.trim();
        if (
          code.startsWith("//") ||
          code.startsWith("*") ||
          code.startsWith("/*")
        )
          continue;
        for (const m of code.matchAll(PHYSICAL)) {
          const rel = relative(ROOT, file);
          if (!ALLOWED.some(([f, c]) => f === rel && c === m[0])) {
            found.push(`${rel}: ${m[0]}`);
          }
        }
      }
    }
    expect(scanned).toBeGreaterThan(300);
    expect(found).toEqual([]);
  });
});
