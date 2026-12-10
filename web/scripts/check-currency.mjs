#!/usr/bin/env node
/**
 * check:currency — C60 gate, wired into `npm run lint`. Displayed prices use
 * the currency symbol (₦45,000, £85, $85), never an ISO code or a plain
 * letter N. Storage and APIs keep ISO codes: `currency: "NGN"` data fields
 * are fine; a code next to a number, a bare code as text, a letter-N price
 * or a spaced symbol is not.
 *
 * Usage: node scripts/check-currency.mjs [--root <dir>]
 * Exit 0 clean, 3 findings, 1 the script broke.
 */

import { readdirSync, readFileSync, statSync } from "node:fs";
import { join, relative, resolve, sep } from "node:path";
import { fileURLToPath } from "node:url";

const ISO =
  "NGN|GBP|USD|EUR|CAD|AUD|NZD|GHS|ZAR|KES|XOF|XAF|JPY|CNY|INR|AED|SAR|CHF|SEK|NOK|DKK|BRL|MXN|SGD|HKD|EGP|TZS|UGX|RWF|MAD";
const CODE = `(?:${ISO})`;
const SCAN_DIRS = ["src", "e2e", "public", "dev-assets", "scripts"];
const SCAN_FILES = ["README.md"];
const EXTENSIONS = /\.(ts|tsx|js|jsx|mjs|cjs|json|ya?ml|html|md|mdx|svg|txt)$/;
const SKIP_DIRS = new Set([
  "node_modules",
  ".next",
  "out",
  "build",
  "legacy",
  "generated",
]);
const SKIP_FILES = new Set([
  "scripts/check-currency.mjs",
  "src/lib/check-currency.test.ts",
  "src/lib/currency-default-guard.test.ts",
  "src/components/landing/landing-copy.test.ts",
]);
const SKIP_PATHS = [/^public\/.*openapi.*\.json$/];

const CUR = String.raw`[\w.?\[\]]*[cC]urrency[\w.?]*`;
const AMT = String.raw`[\w.?\[\]]*(?:[aA]mount|[pP]rice|[tT]otal|[fF]ee|[qQ]uote|[bB]udget|[bB]alance|[cC]ents|[mM]inor|[pP]ending|[nN]et)[\w.?]*`;

const RULES = [
  {
    id: "iso-code-price",
    why: "ISO code next to a number; write the symbol (£85)",
    pattern: new RegExp(
      `(?<![A-Za-z0-9_])${CODE}[ \\u00a0]?(?:\\d|\\$\\{)|\\d[ \\u00a0]?${CODE}(?![A-Za-z0-9_])`,
    ),
  },
  {
    id: "iso-code-text",
    why: "ISO code shown as text; show the symbol",
    pattern: new RegExp(
      `^\\s*${CODE}\\s*$|>\\s*${CODE}\\s*<|\\{\\s*["'\`]${CODE}["'\`]\\s*\\}|["'\`][^"'\`\\n]*[A-Za-z][^"'\`\\n]*[ \\u00a0]${CODE}(?![A-Za-z0-9_-])[^"'\`\\n]*["'\`]|["'\`]${CODE}[ \\u00a0][^"'\`\\n]*["'\`]`,
    ),
  },
  {
    id: "iso-code-display-prop",
    why: "ISO code given to a label, unit or text prop; show the symbol",
    pattern: new RegExp(
      `\\b(?:label|text|title|unit|suffix|prefix|hint|placeholder|caption|description|helper|subtitle|heading|aria-label)\\s*[=:]\\s*\\{?\\s*["'\`]${CODE}["'\`]`,
    ),
  },
  {
    id: "code-interpolation",
    why: "currency and amount side by side; use formatMoney",
    pattern: new RegExp(
      [
        String.raw`\$\{\s*${CUR}\s*\}[ \u00a0]?(?:\$\{|\d)`,
        String.raw`\$\{\s*${CUR}\s*\}[ \u00a0]["'\`]`,
        String.raw`\$\{[^}]*${AMT}[^}]*\}[ \u00a0]?\$\{\s*${CUR}\s*\}`,
        String.raw`\{\s*${CUR}\s*\}[ \u00a0]*\{[^{}]*${AMT}[^{}]*\}`,
        String.raw`\{[^{}]*${AMT}[^{}]*\}[ \u00a0]*\{\s*${CUR}\s*\}`,
      ].join("|"),
    ),
  },
  {
    id: "currency-display-code",
    why: "currency written as its code or name; use formatMoney",
    pattern: /currencyDisplay\s*[:=]\s*["'`](?:code|name)["'`]/,
  },
  {
    id: "intl-currency-style",
    why: "Intl currency style bypasses formatMoney; use formatMoney",
    pattern: /style\s*:\s*["'`]currency["'`]/,
  },
  {
    id: "letter-n-price",
    why: "plain letter N for naira; write ₦",
    pattern:
      /(?<![A-Za-z0-9_$#&%.\/@:-])N[ \u00a0]?(?:\d{1,3}(?:,\d{3})+|\d+(?:\.\d+)?[kKmM]?)(?![A-Za-z0-9_])/,
  },
  {
    id: "spaced-symbol",
    why: "symbol joined to the number, no space",
    pattern: /[£€₦¥₵][ \u00a0]+\d|(?<![\w$])\$[ \u00a0]+\d/,
  },
];

const KIND = [
  [/\.(md|mdx|txt)$/, "prose"],
  [/\.(ts|tsx|js|jsx|mjs|cjs)$/, "code"],
  [/\.ya?ml$/, "yaml"],
];

/**
 * Findings for one file's text. Markdown and text are read in full, bullets
 * and headings included; code skips comment lines and trailing // comments;
 * yaml skips # comments.
 */
export function scanText(text, path = "sample.tsx") {
  const kind = KIND.find(([pattern]) => pattern.test(path))?.[1] ?? "data";
  const findings = [];
  let inBlock = false;
  text.split("\n").forEach((raw, index) => {
    let line = raw;
    if (kind === "code") {
      if (inBlock) {
        const end = line.indexOf("*/");
        if (end === -1) return;
        inBlock = false;
        line = line.slice(end + 2);
      }
      if (/^\s*\/\//.test(line)) return;
      line = line.replace(/\/\*.*?\*\//g, "");
      const open = line.indexOf("/*");
      if (open !== -1) {
        inBlock = true;
        line = line.slice(0, open);
      }
      line = line.replace(/\s\/\/.*$/, "");
    } else if (kind === "yaml") {
      if (/^\s*#/.test(raw)) return;
      line = line.replace(/\s#.*$/, "");
    }
    for (const rule of RULES) {
      if (rule.pattern.test(line)) {
        findings.push({
          line: index + 1,
          rule: rule.id,
          why: rule.why,
          text: raw.trim(),
        });
      }
    }
  });
  return findings;
}

function walk(dir, out) {
  let entries;
  try {
    entries = readdirSync(dir);
  } catch {
    return;
  }
  for (const name of entries) {
    const full = join(dir, name);
    const info = statSync(full);
    if (info.isDirectory()) {
      if (!SKIP_DIRS.has(name)) walk(full, out);
    } else if (EXTENSIONS.test(name)) {
      out.push(full);
    }
  }
}

function main() {
  const rootIndex = process.argv.indexOf("--root");
  const root =
    rootIndex > -1
      ? resolve(process.argv[rootIndex + 1])
      : fileURLToPath(new URL("..", import.meta.url));
  const files = [];
  for (const dir of SCAN_DIRS) {
    const before = files.length;
    walk(join(root, dir), files);
    if (files.length === before) {
      console.error(`check:currency read 0 files in ${dir}`);
      process.exit(1);
    }
  }
  for (const file of SCAN_FILES) {
    try {
      statSync(join(root, file));
      files.push(join(root, file));
    } catch {
      // optional file
    }
  }
  const scanned = files
    .map((file) => relative(root, file).split(sep).join("/"))
    .filter(
      (path) => !SKIP_FILES.has(path) && !SKIP_PATHS.some((p) => p.test(path)),
    );
  if (scanned.length === 0) {
    console.error("check:currency read 0 files");
    process.exit(1);
  }
  let count = 0;
  for (const path of scanned) {
    for (const f of scanText(readFileSync(join(root, path), "utf8"), path)) {
      count += 1;
      console.error(`${path}:${f.line} [${f.rule}] ${f.why}\n    ${f.text}`);
    }
  }
  console.log(
    `check:currency scanned ${scanned.length} files, ${count} findings`,
  );
  process.exit(count === 0 ? 0 : 3);
}

if (
  process.argv[1] &&
  resolve(process.argv[1]) === fileURLToPath(import.meta.url)
) {
  main();
}
