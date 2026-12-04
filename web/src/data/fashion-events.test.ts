import { describe, expect, it } from "vitest";
import {
  ALL_MONTHS,
  COLLAPSED_MONTH_COUNT,
  FASHION_EVENTS,
  FEATURED_NAMES,
  MONTH_NAMES,
  collapsedGroups,
  eventLinkName,
  eventLocation,
  featuredEvents,
  groupByMonth,
  monthOf,
} from "./fashion-events";

const TODAY = new Date(2026, 11, 4);
const START = monthOf(TODAY);
const COPY_BANS = /partner|official|endorsed|sponsor/i;
const HELD_BACK =
  /canex|noir fashion week|african fashion week ottawa|source textile|nigeriatex/i;
const LINK_LABELS = ["Organiser Site", "Organiser Profile", "Event Page"];

function copyOf(event: (typeof FASHION_EVENTS)[number]): string {
  return [
    event.name,
    event.city,
    event.region,
    event.country,
    event.kind,
    eventLocation(event),
    event.linkLabel,
    event.dateLine,
  ].join(" ");
}

describe("fashion events data", () => {
  it("holds the 27 confirmed events", () => {
    expect(FASHION_EVENTS).toHaveLength(27);
  });

  it("gives every event an https link and a valid typical month", () => {
    for (const event of FASHION_EVENTS) {
      const url = new URL(event.linkUrl);
      expect(url.protocol, event.name).toBe("https:");
      expect(url.hostname, event.name).toContain(".");
      expect(ALL_MONTHS, event.name).toContain(event.month);
    }
    expect(MONTH_NAMES).toHaveLength(12);
  });

  it("has no duplicate names or links", () => {
    const names = FASHION_EVENTS.map((event) => event.name.toLowerCase());
    expect(new Set(names).size).toBe(names.length);
    const urls = FASHION_EVENTS.map((event) => event.linkUrl);
    expect(new Set(urls).size).toBe(urls.length);
  });

  it("keeps every field filled", () => {
    for (const event of FASHION_EVENTS) {
      for (const value of [
        event.name,
        event.city,
        event.region,
        event.country,
        event.kind,
        event.dateLine,
      ]) {
        expect(value.trim(), event.name).not.toBe("");
      }
    }
  });

  it("keeps each date line short and in one of the three forms", () => {
    for (const event of FASHION_EVENTS) {
      expect(event.dateLine.length, event.name).toBeLessThanOrEqual(36);
      expect(event.dateLine, event.name).toMatch(
        /^(Next edition|Latest edition|Typically) /,
      );
    }
  });

  it("puts no brackets in a date line or a heading", () => {
    for (const event of FASHION_EVENTS) {
      expect(event.dateLine, event.name).not.toMatch(/[()[\]]/);
      expect(event.name, event.name).not.toMatch(/[()[\]]/);
    }
  });

  it("uses only the three link labels", () => {
    for (const event of FASHION_EVENTS) {
      expect(LINK_LABELS, event.name).toContain(event.linkLabel);
    }
  });

  it("reads the long name only as the link's accessible name", () => {
    for (const event of FASHION_EVENTS) {
      expect(eventLinkName(event)).toBe(event.accessibleName ?? event.name);
    }
    const kafart = FASHION_EVENTS.find((e) => e.name === "KAFART")!;
    expect(eventLinkName(kafart)).toBe(
      "KAFART (Kaduna Fashion and Art Festival)",
    );
  });

  it("never says partner, official, endorsed or sponsor in shown copy", () => {
    for (const event of FASHION_EVENTS) {
      expect(copyOf(event), event.name).not.toMatch(COPY_BANS);
    }
  });

  it("lists no trade fairs, awards nights or held-back events", () => {
    for (const event of FASHION_EVENTS) {
      expect(event.kind as string, event.name).not.toMatch(
        /trade|awards|conference/i,
      );
      expect(event.name, event.name).not.toMatch(HELD_BACK);
    }
  });

  it("features the flagged events in the set order", () => {
    const featured = featuredEvents();
    expect(featured).toHaveLength(7);
    expect(featured.map((e) => e.name)).toEqual([...FEATURED_NAMES]);
    expect(FASHION_EVENTS.filter((e) => e.featured)).toHaveLength(7);
  });

  it("names the country outside Nigeria", () => {
    const find = (name: string) => FASHION_EVENTS.find((e) => e.name === name)!;
    expect(eventLocation(find("Africa Fashion Week London"))).toBe(
      "London, United Kingdom",
    );
    expect(eventLocation(find("Dakar Fashion Week"))).toBe("Dakar, Senegal");
    expect(eventLocation(find("Accra Fashion Week"))).toBe("Accra, Ghana");
    expect(eventLocation(find("Lagos Fashion Week"))).toBe("Lagos");
  });

  it("counts months from the current month and wraps", () => {
    const months = (today: Date) =>
      groupByMonth(FASHION_EVENTS, monthOf(today)).map((g) => g.month);
    expect(months(TODAY)).toEqual([12, 3, 4, 5, 6, 8, 9, 10, 11]);
    expect(collapsedGroups(groupByMonth(FASHION_EVENTS, START))).toHaveLength(
      COLLAPSED_MONTH_COUNT,
    );
    expect(
      collapsedGroups(groupByMonth(FASHION_EVENTS, START)).map((g) => g.month),
    ).toEqual([12, 3, 4, 5]);
    expect(months(new Date(2026, 5, 15))).toEqual([
      6, 8, 9, 10, 11, 12, 3, 4, 5,
    ]);
    expect(
      collapsedGroups(
        groupByMonth(FASHION_EVENTS, monthOf(new Date(2026, 0, 10))),
      ).map((g) => g.month),
    ).toEqual([3, 4, 5, 6]);
  });

  it("keeps every event once and row order inside a month", () => {
    const groups = groupByMonth(FASHION_EVENTS, START);
    expect(groups.reduce((n, g) => n + g.events.length, 0)).toBe(
      FASHION_EVENTS.length,
    );
    for (const group of groups) {
      expect(group.name).toBe(MONTH_NAMES[group.month - 1]);
      const order = group.events.map((e) => FASHION_EVENTS.indexOf(e));
      expect(order).toEqual([...order].sort((a, b) => a - b));
    }
  });
});
