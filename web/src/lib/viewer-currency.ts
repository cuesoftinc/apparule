// C72: money follows the viewer's own region. The account's own country
// names the viewer's currency, then the browser's region; when neither does,
// no currency is assumed and the viewer picks one.
import { REGION_CURRENCIES } from "./currencies.generated";

/** The currency a country (ISO 3166-1 alpha-2) prices in, or null. */
export function currencyForRegion(country?: string | null): string | null {
  const code = country?.trim().toUpperCase();
  if (!code) return null;
  return REGION_CURRENCIES[code] ?? null;
}

/** The region a locale names ("en-GB" is GB); null when it names none. */
export function localeRegion(locale?: string | null): string | null {
  if (!locale) return null;
  try {
    return new Intl.Locale(locale).region ?? null;
  } catch {
    return null;
  }
}

/** The viewer's currency: the account's country, then the locale's region. */
export function viewerCurrency(
  country?: string | null,
  locale?: string | null,
): string | null {
  return currencyForRegion(country) ?? currencyForRegion(localeRegion(locale));
}
