// @vitest-environment node
// Rulings C37 and C72: money follows the currency the server names and the
// viewer's own region, so no web code assumes a currency. A currency code is
// written only in the tables that list currencies (each listed with how many
// lines name one) and in sample content (the mocks, fixtures and the dev
// gallery); anywhere else, and any line beyond a listed count, fails. Every
// file, sample content included, fails on the shapes of an assumed currency.
import { readdirSync, readFileSync, statSync } from "node:fs";
import { join, relative, sep } from "node:path";
import { describe, expect, it } from "vitest";
import { CURRENCIES } from "./currencies.generated";

const CODES = Object.keys(CURRENCIES).join("|");
const NAMED = new RegExp(`\\b(?:${CODES})\\b`);
const Q = `["'\`]`;
const LIT = `${Q}(?:${CODES})${Q}`;

const TABLES: Record<string, number> = {
  // The money table and the region table, generated from the contract.
  "src/lib/currencies.generated.ts": -1,
  // Explore's band currencies and edges.
  "src/lib/discover-filters.ts": 6,
  // Static display rates for the "about ₦1.2m" hint.
  "src/lib/format.ts": 8,
  // The names the ads currency picker shows.
  "src/components/ads/ads-format.ts": 4,
  // The names Discover's currency chips announce.
  "src/components/dashboard/explore/DiscoverFiltersDialog.tsx": 5,
};

const SAMPLE = [/^src\/mocks\//, /\/fixtures\.ts$/, /^src\/app\/dev\//];

const SHAPES: Record<string, RegExp> = {
  "fallback currency": new RegExp(`(?:\\?\\?|\\|\\|)\\s*${LIT}`),
  "default currency": new RegExp(
    `(?:\\b(?:const|let|var|readonly|private|public|protected|static)\\s+\\w+|[(,]\\s*\\w+\\??)(?:\\s*:\\s*string)?\\s*=\\s*${LIT}`,
  ),
  "ternary currency": new RegExp(
    `\\?\\s*${LIT}\\s*:|\\?\\s*[^?:;]+:\\s*${LIT}\\s*[;,)]`,
  ),
  "currency table fallback": new RegExp(
    `\\]\\s*(?:\\?\\?|\\|\\|)\\s*\\w+\\.(?:${CODES})\\b`,
  ),
};

function isComment(line: string): boolean {
  const t = line.trimStart();
  return t.startsWith("//") || t.startsWith("*") || t.startsWith("/*");
}

function scan(path: string, lines: string[]): string[] {
  const findings: string[] = [];
  const named: number[] = [];
  lines.forEach((line, i) => {
    if (isComment(line)) return;
    for (const [rule, pattern] of Object.entries(SHAPES)) {
      if (pattern.test(line)) {
        findings.push(`${path}:${i + 1} [${rule}] ${line.trim()}`);
      }
    }
    if (NAMED.test(line.replace(/\s\/\/.*$/, ""))) named.push(i);
  });
  if (SAMPLE.some((p) => p.test(path))) return findings;
  const allowed = TABLES[path];
  if (allowed === undefined) {
    for (const i of named) {
      findings.push(
        `${path}:${i + 1} [currency outside a table] ${lines[i].trim()}`,
      );
    }
  } else if (allowed >= 0 && named.length !== allowed) {
    findings.push(
      `${path} [table count] ${named.length} lines name a currency, ${allowed} are listed: ${named.map((i) => i + 1).join(", ")}`,
    );
  }
  return findings;
}

/** Build output, ignored by git (src/generated is written by generate:openapi). */
const SKIP_DIRS = new Set(["generated"]);

function walk(dir: string, out: string[]) {
  for (const name of readdirSync(dir)) {
    const full = join(dir, name);
    if (SKIP_DIRS.has(name)) continue;
    if (statSync(full).isDirectory()) walk(full, out);
    else if (/\.(ts|tsx)$/.test(name) && !/\.(test|spec)\./.test(name)) {
      out.push(full);
    }
  }
}

describe("no web code assumes a currency (C37, C72)", () => {
  it("the rules catch every assumed-currency form", () => {
    for (const bad of [
      'currency: "NGN",',
      'const currency = account?.country === "NG" ? "NGN" : "USD";',
      'formatAmountPlain(minMinor, currency || "NGN")',
      'const c = code ?? "NGN";',
      'function rateCard(username: string, currency = "NGN") {}',
      'const FALLBACK = "EUR";',
      "const edges = BAND_EDGES[currency] ?? BAND_EDGES.NGN;",
      'price_band: filters.currency === "NGN" ? band : undefined,',
    ]) {
      expect(scan("src/x.ts", [bad]), bad).not.toHaveLength(0);
    }
    // Sample content may name currencies, never assume one.
    expect(scan("src/mocks/x.ts", ['currency: "NGN",'])).toHaveLength(0);
    expect(
      scan("src/mocks/x.ts", ['const code = RATES[c] ? c : "NGN";']),
    ).not.toHaveLength(0);
    for (const good of [
      'const code = currency ?? "";',
      "currency: post.currency,",
      "// Falls back to NGN nowhere.",
    ]) {
      expect(scan("src/x.ts", [good]), good).toHaveLength(0);
    }
  });

  it("a table file fails on a line beyond its count", () => {
    const path = "src/lib/discover-filters.ts";
    const source = readFileSync(path, "utf8").split("\n");
    expect(scan(path, source)).toHaveLength(0);
    expect(
      scan(path, [...source, "  formatMoney(1, CURRENCY_OF.NGN);"]),
    ).not.toHaveLength(0);
  });

  it("scans src and finds none", () => {
    const files: string[] = [];
    walk("src", files);
    const findings: string[] = [];
    let lines = 0;
    for (const file of files) {
      const path = relative(".", file).split(sep).join("/");
      const source = readFileSync(file, "utf8").split("\n");
      lines += source.length;
      findings.push(...scan(path, source));
    }
    console.log(
      `currency default guard: ${files.length} files, ${lines} lines`,
    );
    expect(files.length).toBeGreaterThan(200);
    for (const table of Object.keys(TABLES)) {
      expect(files.map((f) => relative(".", f).split(sep).join("/"))).toContain(
        table,
      );
    }
    expect(findings, findings.join("\n")).toHaveLength(0);
  });
});
