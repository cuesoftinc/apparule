// "Add to Calendar": the event as an iCalendar file the browser saves.
import type { EventItem } from "@/models/entities/live";
import { tNow } from "@/i18n/marker";
import { joinPlace } from "@/lib/format";

const stamp = (iso: string) =>
  new Date(iso)
    .toISOString()
    .replace(/[-:]/g, "")
    .replace(/\.\d{3}/, "");

const escape = (text: string) =>
  text.replace(/\\/g, "\\\\").replace(/[,;]/g, "\\$&").replace(/\n/g, "\\n");

export function eventIcs(event: EventItem): string {
  const where = event.venue
    ? joinPlace([event.venue.name, event.venue.city])
    : tNow("Online");
  return [
    "BEGIN:VCALENDAR",
    "VERSION:2.0",
    "PRODID:-//Apparule//Events//EN",
    "BEGIN:VEVENT",
    `UID:${event.id}@apparule`,
    `DTSTAMP:${stamp(new Date().toISOString())}`,
    `DTSTART:${stamp(event.starts_at)}`,
    `DTEND:${stamp(event.ends_at)}`,
    `SUMMARY:${escape(event.title)}`,
    `LOCATION:${escape(where)}`,
    `DESCRIPTION:${escape(event.description)}`,
    "END:VEVENT",
    "END:VCALENDAR",
  ].join("\r\n");
}

/** Saves the event's calendar file; returns the file's name. */
export function downloadEventIcs(event: EventItem): string {
  const name = `${event.title.toLowerCase().replace(/[^a-z0-9]+/g, "-")}.ics`;
  const url = URL.createObjectURL(
    new Blob([eventIcs(event)], { type: "text/calendar" }),
  );
  const link = document.createElement("a");
  link.href = url;
  link.download = name;
  link.click();
  setTimeout(() => URL.revokeObjectURL(url), 0);
  return name;
}
