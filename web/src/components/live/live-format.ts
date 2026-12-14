// Text for the live, event and fashion week screens. Every function reads the
// instant in an explicit time zone, so the server and the browser print the
// same words.
import type {
  EventItem,
  FashionWeek,
  LiveStream,
} from "@/models/entities/live";
import { pickLocale } from "@/i18n/active";
import { tNow } from "@/i18n/marker";
import { joinPlace } from "@/lib/format";

const DEFAULT_ZONE = "Africa/Lagos";

function parts(iso: string | number, timeZone = DEFAULT_ZONE) {
  const out: Record<string, string> = {};
  for (const p of new Intl.DateTimeFormat(pickLocale("en-GB"), {
    timeZone,
    weekday: "short",
    day: "numeric",
    month: "short",
    year: "numeric",
    hour: "numeric",
    minute: "2-digit",
    hour12: true,
  }).formatToParts(new Date(iso))) {
    out[p.type] = p.value;
  }
  return {
    weekday: out.weekday,
    day: out.day,
    month: out.month,
    year: out.year,
    hour: out.hour,
    minute: out.minute,
    period: (out.dayPeriod ?? "").toUpperCase(),
  };
}

/** "7 PM", or "7:30 PM" off the hour. */
export function formatClock(iso: string, timeZone?: string): string {
  const p = parts(iso, timeZone);
  return p.minute === "00"
    ? `${p.hour} ${p.period}`
    : `${p.hour}:${p.minute} ${p.period}`;
}

/** "7:00 PM", always with minutes. */
export function formatClockExact(iso: string, timeZone?: string): string {
  const p = parts(iso, timeZone);
  return `${p.hour}:${p.minute} ${p.period}`;
}

/** "Sat 5 Dec" */
export function formatDay(iso: string, timeZone?: string): string {
  const p = parts(iso, timeZone);
  return `${p.weekday} ${p.day} ${p.month}`;
}

/** "Sat 5 Dec 2026" */
export function formatDayYear(iso: string, timeZone?: string): string {
  const p = parts(iso, timeZone);
  return `${p.weekday} ${p.day} ${p.month} ${p.year}`;
}

/** The Date Block: month over day. */
export function dateBlock(
  iso: string,
  timeZone?: string,
): { month: string; day: string } {
  const p = parts(iso, timeZone);
  return { month: p.month.toUpperCase(), day: p.day };
}

/** "Sat 12 Dec · 7 PM" (a scheduled runway's badge). */
export function formatStamp(iso: string): string {
  return `${formatDay(iso)} · ${formatClock(iso)}`;
}

/** An event's times, as the event itself, a ticket or an invite carries them. */
type EventTimes = Pick<EventItem, "starts_at" | "ends_at" | "timezone">;

/** An event that has started and not ended: it is on now. */
export function isOnNow(event: EventTimes, now = Date.now()): boolean {
  return Date.parse(event.starts_at) <= now && now < Date.parse(event.ends_at);
}

/** "On now · until Sat 26 Dec" (what an event on now shows in place of its start). */
export function onNowUntil(event: EventTimes): string {
  return tNow("On now · until {date}", {
    date: formatDay(event.ends_at, event.timezone),
  });
}

/** "Sat 5 Dec 2099", or "On now · until Sat 26 Dec" (a ticket's or an invite's line). */
export function eventDayYear(event: EventTimes, now = Date.now()): string {
  return isOnNow(event, now)
    ? onNowUntil(event)
    : formatDayYear(event.starts_at, event.timezone);
}

/** "Landmark Centre · Sat 5 Dec, 7 PM", or "Landmark Centre · On now · until Sat 26 Dec" (the event card's line). */
export function eventCardLine(event: EventItem, now = Date.now()): string {
  const place = event.venue?.name ?? (event.online ? tNow("Online") : "");
  const when = isOnNow(event, now)
    ? onNowUntil(event)
    : `${formatDay(event.starts_at, event.timezone)}, ${formatClock(event.starts_at, event.timezone)}`;
  return place ? `${place} · ${when}` : when;
}

/** "House of Adé · Ibadan · Sun 13 Dec", or "… · On now · until Sat 26 Dec" (an event row's line). */
export function eventRowLine(event: EventItem, now = Date.now()): string {
  return joinPlace(
    [
      event.host?.display_name,
      event.venue?.city,
      isOnNow(event, now)
        ? onNowUntil(event)
        : formatDay(event.starts_at, event.timezone),
    ],
    " · ",
  );
}

/** "Landmark Centre, Lagos" or "Online". */
export function eventPlace(event: EventItem): string {
  if (event.venue) {
    return joinPlace([event.venue.name, event.venue.city]);
  }
  return tNow("Online");
}

/** "12 to 13 Dec 2026", "30 Dec to 2 Jan 2027" or one day. */
export function weekRange(week: Pick<FashionWeek, "starts_on" | "ends_on">) {
  const a = new Date(`${week.starts_on}T12:00:00Z`);
  const b = new Date(`${week.ends_on}T12:00:00Z`);
  const f = (d: Date, withMonth: boolean, withYear: boolean) =>
    new Intl.DateTimeFormat(pickLocale("en-GB"), {
      timeZone: "UTC",
      day: "numeric",
      ...(withMonth ? { month: "short" } : {}),
      ...(withYear ? { year: "numeric" } : {}),
    }).format(d);
  if (week.starts_on === week.ends_on) return f(a, true, true);
  const sameMonth =
    a.getUTCMonth() === b.getUTCMonth() &&
    a.getUTCFullYear() === b.getUTCFullYear();
  const sameYear = a.getUTCFullYear() === b.getUTCFullYear();
  return tNow("{from} to {to}", {
    from: f(a, !sameMonth, !sameYear),
    to: f(b, true, true),
  });
}

/** "Lagos · 12 to 13 Dec 2026" */
export function weekLine(week: FashionWeek): string {
  return `${week.city} · ${weekRange(week)}`;
}

/** "4 runways · 3 events" */
export function weekCounts(week: FashionWeek): string {
  const r = week.runway_count ?? week.runways?.length ?? 0;
  const e = week.event_count ?? week.events?.length ?? 0;
  return `${r} ${r === 1 ? "runway" : "runways"} · ${e} ${e === 1 ? "event" : "events"}`;
}

/** The week has a runway or an event to show: the counts the card prints. */
export function weekHasShows(week: FashionWeek): boolean {
  const r = week.runway_count ?? week.runways?.length ?? 0;
  const e = week.event_count ?? week.events?.length ?? 0;
  return r + e > 0;
}

/** "42:18", or "1:02:18" past an hour. */
export function liveDuration(seconds: number): string {
  const total = Math.max(0, Math.floor(seconds));
  const h = Math.floor(total / 3600);
  const m = Math.floor((total % 3600) / 60);
  const s = total % 60;
  const pad = (n: number) => String(n).padStart(2, "0");
  return h > 0 ? `${h}:${pad(m)}:${pad(s)}` : `${pad(m)}:${pad(s)}`;
}

/** Where an event stands on its day. */
export type EventPhase = "upcoming" | "live" | "ended" | "cancelled";

export function eventPhase(event: EventItem, now = Date.now()): EventPhase {
  if (event.status === "cancelled") return "cancelled";
  if (event.live?.status === "live") return "live";
  if (Date.parse(event.ends_at) < now) return "ended";
  return "upcoming";
}

/** "Opening Runway" tile caption for a stream's host and title. */
export function tileCaption(stream: LiveStream): {
  host: string;
  title: string;
} {
  return { host: stream.host.display_name, title: stream.title };
}
