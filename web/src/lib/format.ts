// Formatting utilities — money and measurements render with tabular
// numerals (design.md §2 Type); pair these with the `tnum` class.

import { CURRENCIES, type CurrencyInfo } from "@/lib/currencies.generated";
import type { FxTable } from "@/models/entities/fx";
import { activeLocale, isEnglish, pickLocale } from "@/i18n/active";
import { tNow } from "@/i18n/marker";

export interface MoneyOptions {
  /** Two currencies sharing a symbol on one screen: US$, CA$, A$ instead of a bare $. */
  disambiguate?: boolean;
}

const NBSP = "\u00a0";
const MINUS = "\u2212";

const normalize = (currency: string): string => currency.trim().toUpperCase();

function infoOf(currency: string): CurrencyInfo | undefined {
  return CURRENCIES[normalize(currency)];
}

/** Minor-unit digits of an ISO 4217 code (2 for pence, 0 for yen); 2 when unknown. */
export function currencyExponent(currency: string): number {
  return infoOf(currency)?.exponent ?? 2;
}

/**
 * The currency's own symbol ("₦", "£", "€", "$"); a currency CLDR has no
 * symbol for keeps its code, and so does a code outside the table. The table
 * is api/common/contract/currency/currencies.json, shared with Go and Flutter.
 */
export function currencySymbol(
  currency: string,
  { disambiguate = false }: MoneyOptions = {},
): string {
  const info = infoOf(currency);
  if (!info) return normalize(currency);
  return disambiguate ? info.disambiguated : info.symbol;
}

/**
 * True when two different currencies in `currencies` share a plain symbol (a
 * USD and a CAD price are both "$"), the case that needs `disambiguate`.
 * Compute it from the currencies actually on the screen.
 */
export function currenciesClash(currencies: readonly string[]): boolean {
  const seen = new Map<string, string>();
  for (const currency of currencies) {
    const info = infoOf(currency);
    if (!info) continue;
    const code = normalize(currency);
    const previous = seen.get(info.symbol);
    if (previous !== undefined && previous !== code) return true;
    seen.set(info.symbol, code);
  }
  return false;
}

/** The `formatMoney` options for a screen showing amounts in `currencies`. */
export function moneyOptionsFor(currencies: readonly string[]): MoneyOptions {
  return { disambiguate: currenciesClash(currencies) };
}

/**
 * Minor units → "₦45,000" / "£85" / "$85" (C60: the symbol joined to the
 * number, never an ISO code). The minor-unit exponent follows the currency
 * (yen and CFA francs have none). Whole units drop the decimals; a negative
 * amount leads with "−". `disambiguate` writes US$ / CA$ / A$ where two
 * currencies sharing a symbol are on one screen or message.
 */
export function formatMoney(
  minor: number,
  currency: string,
  { disambiguate = false }: MoneyOptions = {},
): string {
  const divisor = 10 ** currencyExponent(currency);
  const abs = Math.abs(minor);
  const fraction = abs % divisor;
  if (!isEnglish()) {
    let sym = currencySymbol(currency, { disambiguate });
    if (/\p{L}$/u.test(sym)) sym += NBSP;
    const digits = fraction === 0 ? 0 : String(divisor).length - 1;
    const text = new Intl.NumberFormat(activeLocale(), {
      minimumFractionDigits: digits,
      maximumFractionDigits: digits,
    }).format(abs / divisor);
    return `${minor < 0 ? MINUS : ""}${sym}${text}`;
  }
  let units = String(Math.floor(abs / divisor));
  for (let i = units.length - 3; i > 0; i -= 3) {
    units = `${units.slice(0, i)},${units.slice(i)}`;
  }
  const digits = String(divisor).length - 1;
  const number =
    fraction === 0
      ? units
      : `${units}.${String(fraction).padStart(digits, "0")}`;
  let symbol = currencySymbol(currency, { disambiguate });
  if (/\p{L}$/u.test(symbol)) symbol += NBSP;
  return `${minor < 0 ? MINUS : ""}${symbol}${number}`;
}

/**
 * "about ₦1.2m": a price in another currency, in the viewer's own (C72), at
 * the API's own rates (GET /fx-rates); null when the viewer's currency or the
 * rates are unknown, both are the same, or a rate is missing, and then the
 * price shows in its own currency alone.
 */
export function approxIn(
  minor: number,
  from: string,
  to: string | null,
  rates: FxTable | null,
): string | null {
  if (!to || !rates) return null;
  const source = normalize(from);
  const target = normalize(to);
  if (source === target) return null;
  const fromRate = rates.perUnit[source];
  const toRate = rates.perUnit[target];
  if (!fromRate || !toRate) return null;
  const amount = ((minor / 10 ** currencyExponent(source)) * fromRate) / toRate;
  let symbol = currencySymbol(target);
  if (/\p{L}$/u.test(symbol)) symbol += NBSP;
  if (amount >= 1_000_000) {
    return `about ${symbol}${Math.round(amount / 100_000) / 10}m`;
  }
  if (amount >= 1000) return `about ${symbol}${Math.round(amount / 1000)}k`;
  return `about ${symbol}${Math.round(amount)}`;
}

/**
 * The amount in `to`, written by `locale` ("₦45,000", "£28"), as an estimate
 * at `rates`; null where [approxIn] is. The caller labels it as an estimate.
 */
export function approxByLocale(
  minor: number,
  from: string,
  to: string | null,
  rates: FxTable | null,
  locale?: string,
): string | null {
  if (!to || !rates) return null;
  const source = normalize(from);
  const target = normalize(to);
  if (source === target) return null;
  const fromRate = rates.perUnit[source];
  const toRate = rates.perUnit[target];
  if (!fromRate || !toRate) return null;
  const amount = ((minor / 10 ** currencyExponent(source)) * fromRate) / toRate;
  let symbol = currencySymbol(target);
  if (/\p{L}$/u.test(symbol)) symbol += NBSP;
  return `${symbol}${Math.round(amount).toLocaleString(locale)}`;
}

/** Minor units → the text of an amount field ("45000", "42.5"); "" for null. */
export function minorToInput(minor: number | null, currency: string): string {
  return minor === null ? "" : String(minor / 10 ** currencyExponent(currency));
}

/** What a person typed in an amount field → minor units; null when it is not a number. */
export function inputToMinor(text: string, currency: string): number | null {
  const parsed = Number(text.replace(/[^\d.]/g, ""));
  if (text === "" || !Number.isFinite(parsed)) return null;
  return Math.round(parsed * 10 ** currencyExponent(currency));
}

/** Unit-toggle conversion canon (MI-13): storage is always cm. */
export const CM_PER_IN = 2.54;

/**
 * 42.5 → "16.7 in" (inches are the default display unit, A-9 — Nigerian
 * tailors work in inches; cm stays available via the MI-13 toggle, and
 * stored values stay canonical cm). Always one decimal — the Figma idiom
 * ("58.0 cm") keeps tabular columns aligned; "92 cm" next to "78.5 cm"
 * broke the tnum grid (audit 2026-07-20).
 */
export function formatCm(valueCm: number, unit: "cm" | "in" = "in"): string {
  if (!isEnglish()) {
    const number = new Intl.NumberFormat(activeLocale(), {
      minimumFractionDigits: 1,
      maximumFractionDigits: 1,
    }).format(unit === "in" ? valueCm / CM_PER_IN : valueCm);
    return `${number} ${unit}`;
  }
  if (unit === "in") {
    const inches = valueCm / CM_PER_IN;
    return `${inches.toFixed(1)} in`;
  }
  return tNow("{cm} cm", { cm: valueCm.toFixed(1) });
}

/** Compact social counts ("12.4k followers", IG-style — Figma 182:969). */
export function formatCount(value: number): string {
  if (!isEnglish()) {
    return new Intl.NumberFormat(activeLocale(), {
      notation: "compact",
      maximumFractionDigits: 1,
    }).format(value);
  }
  if (value < 1000) return String(value);
  if (value < 1_000_000) {
    const k = value / 1000;
    return `${k >= 100 ? Math.round(k) : Math.round(k * 10) / 10}k`;
  }
  const m = value / 1_000_000;
  return `${Math.round(m * 10) / 10}m`;
}

/**
 * Full relative phrase for prose meta lines ("2d ago", "just now",
 * "on 22 May"). formatAgo alone switches to an absolute date after 30d, so
 * templates that append " ago" produced "Updated 22 May ago" (system QA).
 */
export function formatAgoPhrase(iso: string, now: Date = new Date()): string {
  const days = Math.floor(
    (now.getTime() - new Date(iso).getTime()) / (24 * 60 * 60 * 1000),
  );
  if (days >= 30) return `on ${formatAgo(iso, now)}`;
  const label = formatAgo(iso, now);
  return label === "now" ? "just now" : `${label} ago`;
}

/** Relative day label for meta lines ("today", "3d", "2w"). */
export function formatAgo(iso: string, now: Date = new Date()): string {
  const ms = now.getTime() - new Date(iso).getTime();
  if (!isEnglish()) {
    const rtf = new Intl.RelativeTimeFormat(activeLocale(), {
      numeric: "auto",
      style: "narrow",
    });
    const mins = Math.floor(ms / 60_000);
    if (mins < 1) return rtf.format(0, "second");
    if (mins < 60) return rtf.format(-mins, "minute");
    const hrs = Math.floor(mins / 60);
    if (hrs < 24) return rtf.format(-hrs, "hour");
    const dys = Math.floor(hrs / 24);
    if (dys < 7) return rtf.format(-dys, "day");
    if (dys < 30) return rtf.format(-Math.floor(dys / 7), "week");
    return formatDateUtc(iso);
  }
  const days = Math.floor(ms / (24 * 60 * 60 * 1000));
  if (days <= 0) {
    const minutes = Math.floor(ms / 60_000);
    if (minutes < 1) return "now";
    return minutes < 60 ? `${minutes}m` : `${Math.floor(minutes / 60)}h`;
  }
  if (days < 7) return `${days}d`;
  if (days < 30) return `${Math.floor(days / 7)}w`;
  return formatDateUtc(iso);
}

// ---------------------------------------------------------------------------
// UTC-derived timestamp text. These are pure functions of the instant, so
// the server and every client render the identical string regardless of
// host timezone — hydrated <time> labels never mismatch or flip (the local
// alternative emits different calendar days/times across timezones for the
// same instant). The API speaks UTC ISO strings; these read that same
// UTC clock.
// ---------------------------------------------------------------------------

const UTC_MONTHS = [
  "Jan",
  "Feb",
  "Mar",
  "Apr",
  "May",
  "Jun",
  "Jul",
  "Aug",
  "Sep",
  "Oct",
  "Nov",
  "Dec",
];

/** "13:58" — UTC wall-clock time (per-bubble thread stamps). */
export function formatTimeUtc(iso: string): string {
  const d = new Date(iso);
  if (!isEnglish()) {
    return new Intl.DateTimeFormat(activeLocale(), {
      hour: "2-digit",
      minute: "2-digit",
      hourCycle: "h23",
      timeZone: "UTC",
    }).format(d);
  }
  const pad = (n: number) => String(n).padStart(2, "0");
  return `${pad(d.getUTCHours())}:${pad(d.getUTCMinutes())}`;
}

/** "13:58" in the viewer's own time zone (thread stamps read like the order Progress list). */
export function formatTimeLocal(iso: string): string {
  const d = new Date(iso);
  if (!isEnglish()) {
    return new Intl.DateTimeFormat(activeLocale(), {
      hour: "2-digit",
      minute: "2-digit",
      hourCycle: "h23",
    }).format(d);
  }
  const pad = (n: number) => String(n).padStart(2, "0");
  return `${pad(d.getHours())}:${pad(d.getMinutes())}`;
}

/** "Mar 4, 13:58" in the viewer's own time zone (thread stamps older than today). */
export function formatDateTimeLocal(iso: string): string {
  const d = new Date(iso);
  if (!isEnglish()) {
    return `${new Intl.DateTimeFormat(activeLocale(), {
      day: "numeric",
      month: "short",
    }).format(d)}, ${formatTimeLocal(iso)}`;
  }
  return `${UTC_MONTHS[d.getMonth()]} ${d.getDate()}, ${formatTimeLocal(iso)}`;
}

/** True when both instants fall on the same calendar day in the viewer's time zone. */
export function isSameLocalDay(a: string | Date, b: string | Date): boolean {
  const x = new Date(a);
  const y = new Date(b);
  return (
    x.getFullYear() === y.getFullYear() &&
    x.getMonth() === y.getMonth() &&
    x.getDate() === y.getDate()
  );
}

/** "22 May" — UTC calendar date (the ≥30d relative-label fallback). */
export function formatDateUtc(iso: string): string {
  const d = new Date(iso);
  if (!isEnglish()) {
    return new Intl.DateTimeFormat(activeLocale(), {
      day: "numeric",
      month: "short",
      timeZone: "UTC",
    }).format(d);
  }
  return `${d.getUTCDate()} ${UTC_MONTHS[d.getUTCMonth()]}`;
}

/** "Mar 4, 13:58" — UTC date + time (older-than-today thread bubbles). */
export function formatDateTimeUtc(iso: string): string {
  const d = new Date(iso);
  if (!isEnglish()) return `${formatDateUtc(iso)}, ${formatTimeUtc(iso)}`;
  return `${UTC_MONTHS[d.getUTCMonth()]} ${d.getUTCDate()}, ${formatTimeUtc(iso)}`;
}

/** "4 Dec 2026, 14:02" — UTC date with year + time (audit trail stamps). */
export function formatStampUtc(iso: string): string {
  const d = new Date(iso);
  if (!isEnglish()) {
    return `${new Intl.DateTimeFormat(activeLocale(), {
      day: "numeric",
      month: "short",
      year: "numeric",
      timeZone: "UTC",
    }).format(d)}, ${formatTimeUtc(iso)}`;
  }
  return `${d.getUTCDate()} ${UTC_MONTHS[d.getUTCMonth()]} ${d.getUTCFullYear()}, ${formatTimeUtc(iso)}`;
}

/** True when both instants fall on the same UTC calendar day. */
export function isSameUtcDay(a: string | Date, b: string | Date): boolean {
  return (
    new Date(a).toISOString().slice(0, 10) ===
    new Date(b).toISOString().slice(0, 10)
  );
}

/** An event start in the viewer's time zone: "Sat 5 Dec · 7 PM" (7:30 PM when off the hour). */
export function formatEventStart(iso: string): string {
  const d = new Date(iso);
  if (!isEnglish()) {
    return `${new Intl.DateTimeFormat(activeLocale(), {
      weekday: "short",
      day: "numeric",
      month: "short",
    }).format(d)} · ${new Intl.DateTimeFormat(activeLocale(), {
      hour: "numeric",
      minute: d.getMinutes() === 0 ? undefined : "2-digit",
    }).format(d)}`;
  }
  const day = new Intl.DateTimeFormat(pickLocale("en-GB"), {
    weekday: "short",
    day: "numeric",
    month: "short",
  }).format(d);
  const time = new Intl.DateTimeFormat(pickLocale("en-US"), {
    hour: "numeric",
    minute: d.getMinutes() === 0 ? undefined : "2-digit",
  }).format(d);
  return `${day.replace(",", "")} · ${time.replace(/\s/g, " ")}`;
}

/** "19 hours ago", "2 days ago", "just now"; a month or more reads "on 22 May". */
export function formatAgoLong(iso: string, now: Date = new Date()): string {
  const ms = now.getTime() - new Date(iso).getTime();
  const minutes = Math.floor(ms / 60_000);
  const unit = (n: number, word: string) =>
    `${n} ${word}${n === 1 ? "" : "s"} ago`;
  if (minutes < 1) return "just now";
  if (minutes < 60) return unit(minutes, "minute");
  const hours = Math.floor(minutes / 60);
  if (hours < 24) return unit(hours, "hour");
  const days = Math.floor(hours / 24);
  if (days < 30) return unit(days, "day");
  return `on ${formatAgo(iso, now)}`;
}

/** A place line ("Landmark Centre, Lagos"): empty parts and a part that repeats an earlier one (city equal to state) are dropped. */
export function joinPlace(
  parts: readonly (string | null | undefined)[],
  separator = ", ",
): string {
  const seen = new Set<string>();
  const out: string[] = [];
  for (const part of parts) {
    const text = part?.trim();
    if (!text) continue;
    const key = text.toLocaleLowerCase();
    if (seen.has(key)) continue;
    seen.add(key);
    out.push(text);
  }
  return out.join(separator);
}
