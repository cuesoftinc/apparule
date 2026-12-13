// Ads copy and number formats shared by the console screens. Amounts go
// through formatMoney (C60: symbols, never codes).
import { currencyExponent, currencySymbol, formatMoney } from "@/lib/format";
import type {
  AdCampaign,
  AdCta,
  AdPlacement,
  AdStatus,
} from "@/models/entities/ads";
import { N_, tNow } from "@/i18n/marker";
import { pickLocale } from "@/i18n/active";

/** ₦12,500.00: every minor digit shown, for the summary and receipt lines. */
export function formatMoneyExact(minor: number, currency: string): string {
  const exponent = currencyExponent(currency);
  const divisor = 10 ** exponent;
  const whole = Math.floor(Math.abs(minor) / divisor);
  const fraction = String(Math.abs(minor) % divisor).padStart(exponent, "0");
  const units = String(whole).replace(/\B(?=(\d{3})+(?!\d))/g, ",");
  const sign = minor < 0 ? "−" : "";
  return `${sign}${currencySymbol(currency)}${units}${exponent > 0 ? `.${fraction}` : ""}`;
}

/** 680, 1.0k, 3.7k: one decimal from a thousand. */
export function formatReach(value: number): string {
  if (value < 1000) return String(value);
  if (value < 1_000_000) return `${(value / 1000).toFixed(1)}k`;
  return `${(value / 1_000_000).toFixed(1)}m`;
}

/** 5k, 12,800: whole thousands read short, anything finer is written out. */
export function formatImpressions(value: number): string {
  if (value >= 1000 && value % 1000 === 0 && value < 10_000) {
    return `${value / 1000}k`;
  }
  return value.toLocaleString(pickLocale("en-US"));
}

/** Currency picker names; the code is the key, never a displayed literal. */
export const CURRENCY_NAMES: Record<
  string,
  { short: string; long: string; picker: string }
> = {
  NGN: {
    short: N_("Naira"),
    long: N_("Nigerian Naira"),
    picker: N_("Nigerian Naira"),
  },
  USD: { short: N_("Dollar"), long: N_("US Dollar"), picker: N_("US Dollar") },
  GBP: {
    short: N_("Pound"),
    long: N_("British Pound"),
    picker: N_("British Pound"),
  },
  EUR: { short: N_("Euro"), long: N_("Euro"), picker: N_("Euro") },
};

/** "Nigerian Naira (₦)" for the closed currency field. */
export function currencyFieldLabel(code: string): string {
  const long = CURRENCY_NAMES[code]?.long;
  const name = long ? tNow(long) : code;
  return `${name} (${currencySymbol(code)})`;
}

/** "Naira (NGN)" for a picker row title. */
export function currencyRowTitle(code: string): string {
  const short = CURRENCY_NAMES[code]?.short;
  return `${short ? tNow(short) : code} (${code})`;
}

export const CTA_LABELS: Record<AdCta, string> = {
  view_look: N_("Shop the Look"),
  request_look: N_("Request This Look"),
  view_profile: N_("View Profile"),
};

export const PLACEMENT_LABELS: Record<string, string> = {
  feed: N_("Feed"),
  story: N_("Stories"),
};

/** "Feed and Stories" */
export function placementSummary(placements: AdPlacement[]): string {
  const names = placements.map((p) => PLACEMENT_LABELS[p] ?? p);
  return names.join(" and ");
}

export type AdStatusTone = "success" | "accent" | "warn" | "error" | "neutral";

export interface AdStatusMeta {
  label: string;
  tone: AdStatusTone;
}

export const STATUS_META: Record<AdStatus, AdStatusMeta> = {
  draft: { label: N_("Draft"), tone: "neutral" },
  in_review: { label: N_("In Review"), tone: "warn" },
  approved: { label: N_("Approved"), tone: "success" },
  rejected: { label: N_("Rejected"), tone: "error" },
  scheduled: { label: N_("Scheduled"), tone: "accent" },
  active: { label: N_("Active"), tone: "success" },
  paused: { label: N_("Paused"), tone: "neutral" },
  budget_used: { label: N_("Budget Used"), tone: "neutral" },
  ended: { label: N_("Ended"), tone: "neutral" },
  cancelled: { label: N_("Cancelled"), tone: "neutral" },
};

export type AdStatusFilter = "all" | "active" | "scheduled" | "ended";

export const STATUS_FILTERS: { key: AdStatusFilter; label: string }[] = [
  { key: "all", label: N_("All") },
  { key: "active", label: N_("Active") },
  { key: "scheduled", label: N_("Scheduled") },
  { key: "ended", label: N_("Ended") },
];

/** Which filter chip a campaign belongs under. */
export function matchesFilter(
  status: AdStatus,
  filter: AdStatusFilter,
): boolean {
  switch (filter) {
    case "all":
      return true;
    case "active":
      return status === "active" || status === "paused";
    case "scheduled":
      return (
        status === "scheduled" ||
        status === "in_review" ||
        status === "approved"
      );
    case "ended":
      return status === "ended" || status === "budget_used";
  }
}

const MONTHS = [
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

/** "10 Dec" (UTC calendar day). */
export function formatDayMonth(iso: string): string {
  const d = new Date(iso);
  return `${d.getUTCDate()} ${MONTHS[d.getUTCMonth()]}`;
}

/** "10 Dec 2026" */
export function formatDayMonthYear(iso: string): string {
  const d = new Date(iso);
  return `${d.getUTCDate()} ${MONTHS[d.getUTCMonth()]} ${d.getUTCFullYear()}`;
}

/** "10 to 17 Dec 2026" or "28 Nov to 3 Dec 2026". */
export function formatDateSpan(startIso: string, endIso: string): string {
  const s = new Date(startIso);
  const e = new Date(endIso);
  const sameMonth =
    s.getUTCMonth() === e.getUTCMonth() &&
    s.getUTCFullYear() === e.getUTCFullYear();
  const start = sameMonth
    ? String(s.getUTCDate())
    : `${s.getUTCDate()} ${MONTHS[s.getUTCMonth()]}`;
  return tNow("{from} to {to}", {
    from: start,
    to: formatDayMonthYear(endIso),
  });
}

/** "09:00" (UTC wall clock) */
export function formatClock(iso: string): string {
  const d = new Date(iso);
  const pad = (n: number) => String(n).padStart(2, "0");
  return `${pad(d.getUTCHours())}:${pad(d.getUTCMinutes())}`;
}

/** The line under a campaign's name in a row: spend, or the start day. */
export function campaignMeta(c: AdCampaign): string {
  switch (c.status) {
    case "scheduled":
    case "approved":
      return tNow("Starts {dayMonth}", {
        dayMonth: formatDayMonth(c.starts_at),
      });
    case "in_review":
      return tNow("Checking · up to 1 day");
    case "rejected":
      return tNow("Needs changes");
    case "budget_used":
      return tNow("{money} spent", {
        money: formatMoney(c.spent_minor, c.currency),
      });
    default:
      return tNow("{index} of {total}", {
        index: formatMoney(c.spent_minor, c.currency),
        total: formatMoney(c.budget_minor, c.currency),
      });
  }
}

/** Percent of the budget spent, 0 to 100. */
export function spendPercent(
  c: Pick<AdCampaign, "spent_minor" | "budget_minor">,
) {
  if (c.budget_minor <= 0) return 0;
  return Math.min(100, Math.round((c.spent_minor / c.budget_minor) * 100));
}

/** The unspent remainder refunded when a campaign ends. */
export function remainderMinor(
  c: Pick<AdCampaign, "spent_minor" | "budget_minor" | "remaining_minor">,
): number {
  return c.remaining_minor ?? Math.max(0, c.budget_minor - c.spent_minor);
}

/** 12,500 or 937.50: the figure without its symbol, for a field's caption. */
export function formatAmountPlain(minor: number, currency: string): string {
  const exponent = currencyExponent(currency);
  return (minor / 10 ** exponent).toLocaleString(pickLocale("en-US"), {
    minimumFractionDigits: 0,
    maximumFractionDigits: exponent,
  });
}

/** A campaign name from a caption: whole words within `max`, an ellipsis where it was cut. */
export function nameFromCaption(caption: string, max = 80): string {
  const text = caption.trim().replace(/\s+/g, " ");
  if (text.length <= max) return text;
  const cut = text.slice(0, max - 1);
  const space = cut.lastIndexOf(" ");
  return `${(space > max / 2 ? cut.slice(0, space) : cut).trimEnd()}…`;
}
