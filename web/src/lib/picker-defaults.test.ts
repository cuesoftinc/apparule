// Build check: no country, currency, bank or dial-code picker may start on its
// first item. A choice that was never made must stay empty (the select shows
// its placeholder, the form refuses to submit, the API refuses a missing
// country). Two production designer profiles saved Afghanistan and Albania,
// the first two countries by name, because nobody had chosen one.
import { readdirSync, readFileSync, statSync } from "node:fs";
import { join, relative } from "node:path";
import { describe, expect, it } from "vitest";

const SRC = join(__dirname, "..");

function sources(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) return sources(path);
    return /\.(ts|tsx)$/.test(name) && !/\.test\.|\/mocks\//.test(path)
      ? [path]
      : [];
  });
}

// A first-item read of a list that names countries, currencies, banks or dial codes.
const FIRST_ITEM =
  /\b\w*(countr|currenc|bank|dial)\w*(\([^)]*\))?\s*(\?\.|\.)?(\[0\]|\.at\(0\))|\b\w*(countr|currenc|bank|dial)\w*\s*\.(first|find\(\s*\(\)\s*=>\s*true)/i;

// File: why a first item is right there. Keep this list short.
const ALLOWED: Record<string, string> = {
  "components/trade/OrderBuilder.tsx":
    "wholesale terms read the currency of the looks being ordered; no picker",
};

describe("pickers never start on their first item", () => {
  it("has no first-item default for countries, currencies, banks or dial codes", () => {
    const offenders: string[] = [];
    for (const file of sources(SRC)) {
      const rel = relative(SRC, file);
      if (ALLOWED[rel]) continue;
      readFileSync(file, "utf8")
        .split("\n")
        .forEach((line, i) => {
          if (/^\s*(\/\/|\*)/.test(line)) return;
          if (FIRST_ITEM.test(line))
            offenders.push(`${rel}:${i + 1}  ${line.trim()}`);
        });
    }
    expect(offenders, offenders.join("\n")).toEqual([]);
  });
});
