// The language the formatters write in. The provider sets it; code with no
// React context (format.ts) reads it.
import { DEFAULT_LOCALE, type Locale } from "./config";

let active: Locale = DEFAULT_LOCALE;

export function setActiveLocale(locale: Locale): void {
  active = locale;
}

export function activeLocale(): Locale {
  return active;
}

/** English keeps the short forms the app has always written. */
export function isEnglish(): boolean {
  return active === "en";
}

/** The locale to format with: English keeps the regional form it was written in. */
export function pickLocale(english: string): string {
  return active === "en" ? english : active;
}
