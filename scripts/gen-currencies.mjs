#!/usr/bin/env node
// Writes the web and Flutter currency tables and the shared golden cases from
// api/common/contract/currency/currencies.json (ruling C60), and the countries
// that price in each currency from regions.json (C72: a viewer's currency
// follows the account's own country, then the device's region; no currency
// is assumed for a country outside it). `make gen-currencies` runs it and
// formats the output; the Go package reads the JSON directly.
import { readFileSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const dir = join(root, "api/common/contract/currency");
const table = JSON.parse(readFileSync(join(dir, "currencies.json"), "utf8")).currencies;
const regions = JSON.parse(readFileSync(join(dir, "regions.json"), "utf8")).regions;

const NBSP = " ";
const MINUS = "−";

function validate(rows) {
  const seen = new Set();
  const bySymbol = new Map();
  for (const r of rows) {
    if (!/^[A-Z]{3}$/.test(r.code)) throw new Error(`bad code ${r.code}`);
    if (seen.has(r.code)) throw new Error(`duplicate ${r.code}`);
    seen.add(r.code);
    if (!r.symbol || !r.disambiguated) throw new Error(`${r.code}: empty symbol`);
    if (![0, 2, 3].includes(r.exponent)) throw new Error(`${r.code}: exponent ${r.exponent}`);
    if ((r.symbolSource === "code") !== (r.symbol === r.code)) throw new Error(`${r.code}: symbolSource disagrees with symbol`);
    if (!bySymbol.has(r.symbol)) bySymbol.set(r.symbol, []);
    bySymbol.get(r.symbol).push(r);
  }
  for (const [symbol, group] of bySymbol) {
    const forms = group.map((r) => r.disambiguated);
    if (group.length > 1 && new Set(forms).size !== forms.length) {
      throw new Error(`symbol ${symbol}: the disambiguated forms ${forms.join(", ")} are not distinct`);
    }
  }
}

const info = (code) => table.find((r) => r.code === code.trim().toUpperCase());

function group(n) {
  let s = String(n);
  for (let i = s.length - 3; i > 0; i -= 3) s = `${s.slice(0, i)},${s.slice(i)}`;
  return s;
}

// The reference formatter the golden cases are computed from.
function reference(minor, currency, disambiguate = false) {
  const code = currency.trim().toUpperCase();
  const row = info(code);
  const exp = row ? row.exponent : 2;
  let symbol = row ? (disambiguate ? row.disambiguated : row.symbol) : code;
  if (/\p{L}$/u.test(symbol)) symbol += NBSP;
  const abs = Math.abs(minor);
  const div = 10 ** exp;
  const frac = abs % div;
  let text = group(Math.floor(abs / div));
  if (frac !== 0) text += `.${String(frac).padStart(exp, "0")}`;
  return `${minor < 0 ? MINUS : ""}${symbol}${text}`;
}

function clash(codes) {
  const seen = new Map();
  for (const c of codes) {
    const row = info(c);
    if (!row) continue;
    const prev = seen.get(row.symbol);
    if (prev && prev !== row.code) return true;
    seen.set(row.symbol, row.code);
  }
  return false;
}

// Written by hand: the reference must agree with every one of these.
const handwritten = [
  [4_500_000, "NGN", false, "₦45,000"],
  [245_000_000, "NGN", false, "₦2,450,000"],
  [8_500, "GBP", false, "£85"],
  [4_250, "GBP", false, "£42.50"],
  [12_000, "EUR", false, "€120"],
  [145_050, "EUR", false, "€1,450.50"],
  [8_500, "USD", false, "$85"],
  [8_500, "USD", true, "US$85"],
  [8_500, "CAD", false, "$85"],
  [8_500, "CAD", true, "CA$85"],
  [8_500, "AUD", true, "A$85"],
  [5, "USD", false, "$0.05"],
  [0, "GBP", false, "£0"],
  [-8_500, "GBP", false, `${MINUS}£85`],
  [-4_250, "USD", false, `${MINUS}$42.50`],
  [8_500, "GBP", true, "£85"],
  [4_500_000, "NGN", true, "₦45,000"],
  [8_500, "usd", false, "$85"],
  [8_500, " gbp ", false, "£85"],
  [8_550, "XOF", false, `F CFA${NBSP}8,550`],
  [420_000, "JPY", false, "¥420,000"],
  [420_000, "JPY", true, "JP¥420,000"],
  [950_000, "KRW", false, "₩950,000"],
  [65_000, "GHS", false, "GH₵650"],
  [1_200_000, "KES", false, `Ksh${NBSP}12,000`],
  [450_000, "ZAR", false, `R${NBSP}4,500`],
  [45_000, "AED", false, `AED${NBSP}450`],
  [8_500, "CHF", false, `CHF${NBSP}85`],
  [1_500, "KWD", false, `KWD${NBSP}1.500`],
  [1_000, "KWD", false, `KWD${NBSP}1`],
  [1_250, "INR", false, "₹12.50"],
  [8_500, "SEK", false, `kr${NBSP}85`],
  [8_500, "SEK", true, `SEK${NBSP}85`],
  [8_500, "SGD", true, "S$85"],
  [8_500, "XYZ", false, `XYZ${NBSP}85`],
  [123_456_789_012, "NGN", false, "₦1,234,567,890.12"],
];
for (const [minor, code, dis, want] of handwritten) {
  const got = reference(minor, code, dis);
  if (got !== want) throw new Error(`reference(${minor}, ${code}, ${dis}) = ${JSON.stringify(got)}, handwritten ${JSON.stringify(want)}`);
}

validate(table);

// Country (ISO 3166-1 alpha-2) to the currency it prices in.
const regionCurrency = new Map();
for (const r of regions) {
  if (!table.some((row) => row.code === r.currency)) throw new Error(`regions: ${r.currency} is not in the money table`);
  for (const country of r.countries) {
    if (!/^[A-Z]{2}$/.test(country)) throw new Error(`regions: bad country ${country}`);
    if (regionCurrency.has(country)) throw new Error(`regions: ${country} prices in ${regionCurrency.get(country)} and ${r.currency}`);
    regionCurrency.set(country, r.currency);
  }
}

const formatCases = handwritten.map(([minor, currency, disambiguate, want]) => ({ minor, currency, disambiguate, want }));
for (const r of table) {
  for (const minor of [123_456_700, 8_550, -8_550]) {
    for (const disambiguate of [false, true]) {
      formatCases.push({ minor, currency: r.code, disambiguate, want: reference(minor, r.code, disambiguate) });
    }
  }
}
const seenCase = new Set();
const dedup = formatCases.filter((c) => {
  const k = `${c.minor}|${c.currency}|${c.disambiguate}`;
  if (seenCase.has(k)) return false;
  seenCase.add(k);
  return true;
});

const clashCases = [
  [["USD", "CAD"], true],
  [["USD", "USD"], false],
  [["USD", "GBP", "EUR"], false],
  [["AUD", "usd", "NGN"], true],
  [["JPY", "CNY"], true],
  [["JPY", "KRW"], false],
  [["SEK", "NOK"], true],
  [["NGN", "KES", "ZAR"], false],
  [["XYZ", "USD"], false],
  [["JPY"], false],
  [[], false],
].map(([currencies, want]) => {
  if (clash(currencies) !== want) throw new Error(`clash ${currencies}`);
  return { currencies, want };
});

writeFileSync(join(dir, "golden.json"), `${JSON.stringify({ format: dedup, clash: clashCases }, null, 1)}\n`);

const GENERATED = "Generated by scripts/gen-currencies.mjs from api/common/contract/currency; do not edit.";

const tsString = (s) => JSON.stringify(s).replace(/\s/gu, (ch) => (ch === " " ? ch : `\\u${ch.codePointAt(0).toString(16).padStart(4, "0")}`));
const ts = `// ${GENERATED}

export interface CurrencyInfo {
  symbol: string;
  disambiguated: string;
  exponent: number;
}

export const CURRENCIES: Readonly<Record<string, CurrencyInfo>> = {
${table.map((r) => `  ${r.code}: { symbol: ${tsString(r.symbol)}, disambiguated: ${tsString(r.disambiguated)}, exponent: ${r.exponent} },`).join("\n")}
};

/** Country code to the ISO 4217 code it prices in. */
export const REGION_CURRENCIES: Readonly<Record<string, string>> = {
${[...regionCurrency].map(([country, code]) => `  ${country}: "${code}",`).join("\n")}
};
`;
writeFileSync(join(root, "web/src/lib/currencies.generated.ts"), ts);

const dartString = (s) =>
  `'${[...s]
    .map((ch) => {
      if (ch === "$" || ch === "'" || ch === "\\") return `\\${ch}`;
      return /\s/u.test(ch) ? `\\u${ch.codePointAt(0).toString(16).padStart(4, "0")}` : ch;
    })
    .join("")}'`;
const dart = `// ${GENERATED}

/// One currency's display data: [symbol] is what a screen shows alone,
/// [disambiguated] only where two currencies sharing a symbol are on one
/// screen, [exponent] the minor-unit digits.
class CurrencyInfo {
  const CurrencyInfo(this.symbol, this.disambiguated, this.exponent);

  final String symbol;
  final String disambiguated;
  final int exponent;
}

const Map<String, CurrencyInfo> kCurrencies = <String, CurrencyInfo>{
${table.map((r) => `  '${r.code}': CurrencyInfo(${dartString(r.symbol)}, ${dartString(r.disambiguated)}, ${r.exponent}),`).join("\n")}
};

/// Country code to the ISO 4217 code it prices in.
const Map<String, String> kRegionCurrencies = <String, String>{
${[...regionCurrency].map(([country, code]) => `  '${country}': '${code}',`).join("\n")}
};
`;
writeFileSync(join(root, "mobile/flutter/lib/src/core/utils/currencies.g.dart"), dart);

console.log(`currencies: ${table.length}, regions: ${regionCurrency.size}, golden format cases: ${dedup.length}, clash cases: ${clashCases.length}`);
