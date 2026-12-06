// Turns a report's day rows into the Daily Chart's seven values, Monday first.
import type { AdReportRow } from "@/models/entities/ads";

const WEEKDAYS = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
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

export interface WeekChart {
  values: number[];
  labels: string[];
  /** "Fri 4 Dec · 210 people" for the peak day, or null with no reach. */
  summary: string | null;
}

export function weekChart(rows: AdReportRow[]): WeekChart {
  const values = [0, 0, 0, 0, 0, 0, 0];
  const labels = ["", "", "", "", "", "", ""];
  const last = [...rows]
    .sort((a, b) => a.day.localeCompare(b.day))
    .slice(-7);
  for (const row of last) {
    const d = new Date(`${row.day}T00:00:00Z`);
    const index = (d.getUTCDay() + 6) % 7;
    values[index] = (values[index] ?? 0) + (row.reach ?? 0);
    labels[index] =
      `${WEEKDAYS[d.getUTCDay()]} ${d.getUTCDate()} ${MONTHS[d.getUTCMonth()]}`;
  }
  const max = Math.max(0, ...values);
  if (max === 0) return { values, labels, summary: null };
  const peak = values.indexOf(max);
  return { values, labels, summary: `${labels[peak]} · ${max} people` };
}
