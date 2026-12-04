import { describe, expect, it } from "vitest";
import {
  ALL_MONTHS,
  FASHION_EVENTS,
  MONTH_NAMES,
  eventDateLine,
  eventLocation,
  featuredEvents,
  groupByMonth,
  isPreviewEvent,
} from "./fashion-events";

const COPY_BANS = /partner|official|endorsed|sponsor/i;

function copyOf(event: (typeof FASHION_EVENTS)[number]): string {
  return [
    event.name,
    event.city,
    event.state ?? "",
    event.kind,
    eventLocation(event),
    eventDateLine(event),
  ].join(" ");
}

describe("fashion events data", () => {
  it("holds the catalogue rows", () => {
    expect(FASHION_EVENTS.length).toBeGreaterThanOrEqual(11);
  });

  it("gives every event an https organiser URL", () => {
    for (const event of FASHION_EVENTS) {
      const url = new URL(event.organiserUrl);
      expect(url.protocol, event.name).toBe("https:");
      expect(url.hostname, event.name).toContain(".");
    }
  });

  it("gives every event a valid typical month", () => {
    for (const event of FASHION_EVENTS) {
      expect(ALL_MONTHS, event.name).toContain(event.month);
    }
    expect(ALL_MONTHS).toHaveLength(12);
    expect(MONTH_NAMES).toHaveLength(12);
  });

  it("has no duplicate names or organiser URLs", () => {
    const names = FASHION_EVENTS.map((event) => event.name.toLowerCase());
    expect(new Set(names).size).toBe(names.length);
    const urls = FASHION_EVENTS.map((event) => event.organiserUrl);
    expect(new Set(urls).size).toBe(urls.length);
  });

  it("never says partner, official, endorsed or sponsor", () => {
    for (const event of FASHION_EVENTS) {
      expect(copyOf(event), event.name).not.toMatch(COPY_BANS);
    }
  });

  it("keeps every field filled", () => {
    for (const event of FASHION_EVENTS) {
      expect(event.name.trim(), event.name).not.toBe("");
      expect(event.city.trim(), event.name).not.toBe("");
      if (event.countryCode === "NG") {
        expect(event.state, event.name).toBeTruthy();
      } else {
        expect(event.state, event.name).toBeNull();
      }
      if (event.editionLabel !== null) {
        expect(event.editionLabel.trim(), event.name).not.toBe("");
      }
    }
  });

  it("features a strip of events and leaves the rest to the calendar", () => {
    const featured = featuredEvents();
    expect(featured.length).toBeGreaterThanOrEqual(1);
    expect(featured.length).toBeLessThan(FASHION_EVENTS.length);
  });

  it("labels a missing edition as the typical month", () => {
    const [pending] = FASHION_EVENTS.filter((e) => e.editionLabel === null);
    expect(eventDateLine(pending)).toMatch(/^Typically [A-Z][a-z]{2}$/);
    const [dated] = FASHION_EVENTS.filter((e) => e.editionLabel !== null);
    expect(eventDateLine(dated)).toMatch(/^Latest edition /);
  });

  it("names the country outside Nigeria", () => {
    const london = FASHION_EVENTS.find((e) => e.countryCode === "GB");
    expect(london && eventLocation(london)).toBe("London, UK");
  });

  it("groups by month, January first, keeping row order", () => {
    const groups = groupByMonth(FASHION_EVENTS);
    const months = groups.map((g) => g.month);
    expect(months).toEqual([...months].sort((a, b) => a - b));
    expect(groups.reduce((n, g) => n + g.events.length, 0)).toBe(
      FASHION_EVENTS.length,
    );
    for (const group of groups) {
      expect(group.name).toBe(MONTH_NAMES[group.month - 1]);
    }
  });

  it("previews runway events and holds trade fairs back", () => {
    for (const event of FASHION_EVENTS) {
      expect(isPreviewEvent(event), event.name).toBe(
        event.kind !== "trade fair",
      );
    }
    for (const event of featuredEvents()) {
      expect(isPreviewEvent(event), event.name).toBe(true);
    }
  });
});
