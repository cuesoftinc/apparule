import { activeLocale } from "@/i18n/active";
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

/**
 * Select options for [countries], by name. A [current] code the list does not
 * carry yet (still loading, or unknown to it) stays an option under its own
 * name, so a saved country always reads as itself.
 */
export function countryOptions(
  countries: readonly Country[] | null | undefined,
  current?: string | null,
): { value: string; label: string }[] {
  const options = (countries ?? [])
    .map((c) => ({ value: c.code, label: regionName(c.code) }))
    .sort((a, b) => a.label.localeCompare(b.label, activeLocale()));
  const code = (current ?? "").trim().toUpperCase();
  if (code && !options.some((o) => o.value === code)) {
    options.unshift({ value: code, label: regionName(code) });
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
