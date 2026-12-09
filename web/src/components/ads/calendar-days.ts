// Calendar-day helpers for the date dialog: a day is "YYYY-MM-DD" (the UTC
// calendar day the campaign is stored in), compared as text.
import { addDays, format } from "date-fns";

export function ymd(date: Date): string {
  const pad = (n: number) => String(n).padStart(2, "0");
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}`;
}

export function parseYmd(day: string): Date {
  const [y, m, d] = day.split("-").map(Number);
  return new Date(y, (m ?? 1) - 1, d ?? 1);
}

export function addDaysYmd(day: string, n: number): string {
  return ymd(addDays(parseYmd(day), n));
}

/** "10 Dec 2026" */
export function labelYmd(day: string): string {
  return format(parseYmd(day), "d MMM yyyy");
}

/** Days between two calendar days, end minus start. */
export function daysBetween(start: string, end: string): number {
  return Math.round(
    (parseYmd(end).getTime() - parseYmd(start).getTime()) / 86_400_000,
  );
}

/** "09:00" to "9:00 AM" parts for the time dialog. */
export function clockParts(hhmm: string): {
  hour12: number;
  minute: number;
  pm: boolean;
} {
  const [h, m] = hhmm.split(":").map(Number);
  const hour = h ?? 9;
  return {
    hour12: hour % 12 === 0 ? 12 : hour % 12,
    minute: m ?? 0,
    pm: hour >= 12,
  };
}

export function clockFrom(hour12: number, minute: number, pm: boolean): string {
  const h = (hour12 % 12) + (pm ? 12 : 0);
  const pad = (n: number) => String(n).padStart(2, "0");
  return `${pad(h)}:${pad(minute)}`;
}
