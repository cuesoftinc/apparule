import { readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import * as CLIPS from "./landing-clips";
import * as CONTENT from "./landing-content";
import * as OPEN_SOURCE from "./open-source-content";

// G6, the copy lock (spec C85 §0.3, §1.9): every string the landing's copy
// modules export, word for word, against the committed list. A change to the
// copy is made with the owner's words only, and the list is rewritten in the
// same commit (`UPDATE_COPY_LOCK=1 npx vitest run landing-copy`); alt text
// changes only with its photo (A2). It also fails if a brand line names a
// country, nationality or currency (C72): sample posts, looks, designers,
// prices and picture descriptions are in-app content and may.

const LOCK = join(__dirname, "landing-copy.lock.json");
const MODULES = {
  "landing-content": CONTENT,
  "open-source-content": OPEN_SOURCE,
  "landing-clips": CLIPS,
} as const;

/** Every string under [value], keyed by its path. */
function strings(value: unknown, path: string, out: Record<string, string>) {
  if (typeof value === "string") out[path] = value;
  else if (Array.isArray(value))
    value.forEach((item, i) => strings(item, `${path}[${i}]`, out));
  else if (value && typeof value === "object")
    for (const [key, item] of Object.entries(value))
      strings(item, `${path}.${key}`, out);
  return out;
}

export function copyStrings(): Record<string, string> {
  const all: Record<string, string> = {};
  for (const [name, module] of Object.entries(MODULES))
    for (const [key, value] of Object.entries(module))
      if (typeof value !== "function") strings(value, `${name}.${key}`, all);
  // of the clips, only the words: their stages and files move as A1 lands
  const out = Object.fromEntries(
    Object.entries(all).filter(
      ([path]) => !path.startsWith("landing-clips.") || path.endsWith(".alt"),
    ),
  );
  return Object.fromEntries(
    Object.entries(out).sort(([a], [b]) => a.localeCompare(b)),
  );
}

// In-app content and links: sample posts, cards, prices, picture and clip
// descriptions, file names, ids and URLs. Everything else is a brand line.
const IN_APP =
  /^landing-content\.(HERO_POST|MARKET_POST|LOOKS|SPONSORED|HERO_DESIGNER|MARKET_DESIGNER|PROMOTED\.looks)|^landing-clips\.|\.(href|alt|picture|position|icon|id|code|url)$|_URL$|\.links\[\d+\]\.href$|\.tabs\[\d+\]\.code$/;

function brandLines(all: Record<string, string>): [string, string][] {
  return Object.entries(all).filter(
    ([path, value]) => !IN_APP.test(path) && !/^https?:\/\//.test(value),
  );
}

const DEMONYMS = [
  "African",
  "American",
  "Argentine",
  "Australian",
  "Brazilian",
  "British",
  "Canadian",
  "Chinese",
  "Congolese",
  "Dutch",
  "Egyptian",
  "English",
  "Ethiopian",
  "European",
  "French",
  "German",
  "Ghanaian",
  "Greek",
  "Indian",
  "Irish",
  "Italian",
  "Ivorian",
  "Jamaican",
  "Japanese",
  "Kenyan",
  "Korean",
  "Mexican",
  "Moroccan",
  "Nigerian",
  "Pakistani",
  "Portuguese",
  "Russian",
  "Rwandan",
  "Scottish",
  "Senegalese",
  "Spanish",
  "Swedish",
  "Tanzanian",
  "Turkish",
  "Ugandan",
  "Welsh",
  "Yoruba",
  "Igbo",
  "Hausa",
  "Zambian",
  "Zimbabwean",
];
const CURRENCY_WORDS = [
  "naira",
  "kobo",
  "dollar",
  "dollars",
  "euro",
  "euros",
  "sterling",
  "pounds",
  "yen",
  "yuan",
  "renminbi",
  "rupee",
  "rupees",
  "cedi",
  "cedis",
  "shilling",
  "shillings",
  "rand",
  "peso",
  "pesos",
  "franc",
  "francs",
  "lira",
  "dirham",
  "dinar",
  "riyal",
  "krona",
  "krone",
  "zloty",
  "ruble",
  "rouble",
  "kwacha",
  "birr",
];

/** Country names, nationalities, currency names, codes and symbols, as patterns. */
function placeAndMoneyPatterns(): RegExp[] {
  const regions = new Intl.DisplayNames(["en"], { type: "region" });
  const names = new Set<string>();
  for (let a = 65; a <= 90; a += 1)
    for (let b = 65; b <= 90; b += 1) {
      const code = String.fromCharCode(a, b);
      let name: string | undefined;
      try {
        name = regions.of(code);
      } catch {
        name = undefined;
      }
      if (name && name !== code && !/Unknown|Pseudo|Outlying/.test(name))
        names.add(name);
    }
  const currencies = Intl.supportedValuesOf("currency");
  const currencyNames = new Intl.DisplayNames(["en"], { type: "currency" });
  const symbols = new Set<string>();
  for (const code of currencies) {
    const name = currencyNames.of(code);
    if (name && name !== code) names.add(name);
    for (const display of ["symbol", "narrowSymbol"] as const) {
      const part = new Intl.NumberFormat("en", {
        style: "currency",
        currency: code,
        currencyDisplay: display,
      })
        .formatToParts(1)
        .find((p) => p.type === "currency")?.value;
      // symbols only: a letter in a symbol (R, kr, US$) would match words
      if (part && !/[A-Za-z]/.test(part)) symbols.add(part);
    }
  }
  const escape = (s: string) => s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  const words = [...names, ...DEMONYMS, ...CURRENCY_WORDS];
  return [
    new RegExp(`\\b(${words.map(escape).join("|")})\\b`, "i"),
    new RegExp(`\\b(${currencies.join("|")})\\b`),
    new RegExp(`(${[...symbols].map(escape).join("|")})`),
  ];
}

describe("G6 copy lock", () => {
  it("every exported string is the committed copy, word for word", () => {
    const now = copyStrings();
    if (process.env.UPDATE_COPY_LOCK === "1")
      writeFileSync(LOCK, `${JSON.stringify(now, null, 2)}\n`);
    const locked = JSON.parse(readFileSync(LOCK, "utf8")) as Record<
      string,
      string
    >;
    console.info(`G6 read ${Object.keys(now).length} strings`);
    expect(Object.keys(now).length).toBeGreaterThan(150);
    expect(now).toEqual(locked);
  });

  it("no brand line names a country, nationality or currency (C72)", () => {
    const lines = brandLines(copyStrings());
    const patterns = placeAndMoneyPatterns();
    const found = lines.flatMap(([path, value]) =>
      patterns
        .map((p) => p.exec(value)?.[0])
        .filter(Boolean)
        .map((hit) => `${path}: "${hit}" in "${value}"`),
    );
    console.info(`G6 read ${lines.length} brand lines`);
    expect(lines.length).toBeGreaterThan(60);
    expect(found).toEqual([]);
  });

  it("catches a brand line that names a place or a currency", () => {
    const patterns = placeAndMoneyPatterns();
    for (const sample of [
      "Where Nigerian Fashion Walks",
      "Pay in naira",
      "Made in Ghana",
      "From ₦4,000",
      "Prices in USD",
    ])
      expect(
        patterns.some((p) => p.test(sample)),
        sample,
      ).toBe(true);
    for (const sample of ["Where Fashion Walks", "Join as a Designer"])
      expect(
        patterns.some((p) => p.test(sample)),
        sample,
      ).toBe(false);
  });
});
