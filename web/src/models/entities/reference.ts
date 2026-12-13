import { activeLocale } from "@/i18n/active";
import { compareNames } from "@/lib/search-options";
// Reference data (api.md §2.12): every country the API knows, with the
// currency each uses.

export interface Country {
  /** ISO 3166-1 alpha-2. */
  code: string;
  name: string;
  /** ISO 4217; empty when the country has none of its own. */
  currency: string;
}

/** The country with [code] (or that English name) in [countries]. */
export function countryOf(
  countries: readonly Country[] | null | undefined,
  code: string | null | undefined,
): Country | null {
  const key = (code ?? "").trim().toLowerCase();
  if (!key || !countries) return null;
  return (
    countries.find(
      (c) => c.code.toLowerCase() === key || c.name.toLowerCase() === key,
    ) ?? null
  );
}

/** The currency of the country [code] names, or null when unknown. */
export function currencyOfCountry(
  countries: readonly Country[] | null | undefined,
  code: string | null | undefined,
): string | null {
  return countryOf(countries, code)?.currency || null;
}

/** Codes CLDR names that are not countries: the UN, the EU and the Eurozone, and ISO's reserved island codes. */
const NOT_COUNTRIES = new Set([
  "UN",
  "EU",
  "EZ",
  "AC",
  "CP",
  "DG",
  "EA",
  "IC",
  "TA",
]);

/**
 * Select options for [countries], alphabetical by name (punctuation
 * ignored), each also found by its code. A [current] code the list does not
 * carry yet (still loading, or unknown to it) stays an option under its own
 * name, so a saved country always reads as itself.
 */
export function countryOptions(
  countries: readonly Country[] | null | undefined,
  current?: string | null,
): { value: string; label: string; keywords: string }[] {
  const byName = compareNames(activeLocale());
  const options = (countries ?? [])
    .filter((c) => !NOT_COUNTRIES.has(c.code.toUpperCase()))
    .map((c) => ({
      value: c.code,
      label: regionName(c.code),
      keywords: c.code,
    }))
    .sort((a, b) => byName(a.label, b.label));
  const code = (current ?? "").trim().toUpperCase();
  if (code && !options.some((o) => o.value === code)) {
    options.unshift({ value: code, label: regionName(code), keywords: code });
  }
  return options;
}

/** A region's English name from the browser's own data, else its code. */
export function regionName(code: string): string {
  try {
    return (
      new Intl.DisplayNames([activeLocale()], { type: "region" }).of(code) ??
      code
    );
  } catch {
    return code;
  }
}

let namesToCodes: Map<string, string> | null = null;

/**
 * The ISO 3166-1 alpha-2 code a country text names: a code as it is (upper
 * case), an English name ("Nigeria") as its code; any other text unchanged.
 */
export function isoCountryCode(text: string): string {
  const value = text.trim();
  if (/^[a-z]{2}$/i.test(value)) return value.toUpperCase();
  if (!namesToCodes) {
    namesToCodes = new Map();
    try {
      const names = new Intl.DisplayNames(["en"], { type: "region" });
      for (let a = 65; a <= 90; a++) {
        for (let b = 65; b <= 90; b++) {
          const code = String.fromCharCode(a, b);
          const name = names.of(code);
          if (name && name !== code) namesToCodes.set(name.toLowerCase(), code);
        }
      }
    } catch {
      // no region names in this runtime: the text stays as typed
    }
  }
  return namesToCodes.get(value.toLowerCase()) ?? text;
}
