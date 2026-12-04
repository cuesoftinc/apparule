import { describe, expect, it } from "vitest";
import {
  ALL_MONTHS,
  FASHION_EVENTS,
  FEATURED_NAMES,
  MONTH_NAMES,
  PREVIEW_MONTH_COUNT,
  eventDateLines,
  eventLocation,
  eventTitle,
  featuredEvents,
  groupByMonth,
  organiserLinkLabel,
} from "./fashion-events";

const COPY_BANS = /partner|official|endorsed|sponsor/i;
const HELD_BACK =
  /source textile|nigeriatex|port harcourt|the fashion games|l'afrique/i;

function copyOf(event: (typeof FASHION_EVENTS)[number]): string {
  return [
    event.name,
    eventTitle(event),
    event.city,
    event.state,
    event.kind,
    eventLocation(event),
    organiserLinkLabel(event),
    ...eventDateLines(event),
  ].join(" ");
}

describe("fashion events data", () => {
  it("holds the 33 confirmed-active events", () => {
    expect(FASHION_EVENTS).toHaveLength(33);
  });

  it("gives every event an https organiser URL", () => {
    for (const event of FASHION_EVENTS) {
      const url = new URL(event.url);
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
    const urls = FASHION_EVENTS.map((event) => event.url);
    expect(new Set(urls).size).toBe(urls.length);
  });

  it("never says partner, official, endorsed or sponsor in shown copy", () => {
    for (const event of FASHION_EVENTS) {
      expect(copyOf(event), event.name).not.toMatch(COPY_BANS);
    }
  });

  it("keeps every field filled except the optional dates", () => {
    for (const event of FASHION_EVENTS) {
      expect(event.name.trim(), event.name).not.toBe("");
      expect(event.city.trim(), event.name).not.toBe("");
      expect(event.state.trim(), event.name).not.toBe("");
      expect(event.kind.trim(), event.name).not.toBe("");
    }
  });

  it("shows a latest-edition label only when latest is filled", () => {
    for (const event of FASHION_EVENTS) {
      const [first] = eventDateLines(event);
      if (event.latest !== "") {
        expect(first, event.name).toBe(`Latest edition ${event.latest}`);
      } else {
        expect(first, event.name).toBe(
          `Typically ${MONTH_NAMES[event.month - 1]}`,
        );
        expect(first, event.name).not.toMatch(/Latest edition/);
      }
    }
    expect(FASHION_EVENTS.some((e) => e.latest === "")).toBe(true);
    expect(FASHION_EVENTS.some((e) => e.latest !== "")).toBe(true);
  });

  it("shows a next-edition line only when next is filled", () => {
    for (const event of FASHION_EVENTS) {
      const lines = eventDateLines(event);
      expect(lines.length, event.name).toBe(event.next === "" ? 1 : 2);
      if (event.next !== "") {
        expect(lines[1], event.name).toBe(`Next edition ${event.next}`);
      }
    }
  });

  it("shows no date line that is not built from its own data fields", () => {
    for (const event of FASHION_EVENTS) {
      for (const line of eventDateLines(event)) {
        const allowed = [
          `Latest edition ${event.latest}`,
          `Next edition ${event.next}`,
          `Typically ${MONTH_NAMES[event.month - 1]}`,
        ];
        expect(allowed, event.name).toContain(line);
      }
    }
  });

  it("lists no trade fairs or held-back events", () => {
    for (const event of FASHION_EVENTS) {
      expect(event.kind as string, event.name).not.toBe("trade fair");
      expect(event.name, event.name).not.toMatch(HELD_BACK);
    }
  });

  it("labels a social profile Organiser Profile and a website Organiser Site", () => {
    const profiles = FASHION_EVENTS.filter(
      (e) => e.urlKind === "official social profile",
    );
    expect(profiles.map((e) => e.name)).toEqual([
      "African Fashion Week Ottawa (AFWO)",
    ]);
    for (const event of FASHION_EVENTS) {
      expect(organiserLinkLabel(event), event.name).toBe(
        event.urlKind === "official social profile"
          ? "Organiser Profile"
          : "Organiser Site",
      );
    }
  });

  it("features seven listed events and leaves the rest to the calendar", () => {
    const featured = featuredEvents();
    expect(featured).toHaveLength(7);
    expect(featured.map((e) => e.name)).toEqual([...FEATURED_NAMES]);
    expect(featured.length).toBeLessThan(FASHION_EVENTS.length);
  });

  it("names the country outside Nigeria", () => {
    const find = (name: string) =>
      FASHION_EVENTS.find((e) => e.name.startsWith(name))!;
    expect(eventLocation(find("Africa Fashion Week London"))).toBe(
      "London, UK",
    );
    expect(eventLocation(find("Dakar Fashion Week"))).toBe("Dakar, Senegal");
    expect(eventLocation(find("Accra Fashion Week"))).toBe("Accra, Ghana");
    expect(eventLocation(find("Lagos Fashion Week"))).toBe("Lagos");
  });

  it("drops the bracketed note from a heading only", () => {
    expect(eventTitle(FASHION_EVENTS[1])).toBe("Green Access");
    expect(eventTitle(FASHION_EVENTS[0])).toBe("Lagos Fashion Week");
  });

  it("groups by month, January first, keeping row order", () => {
    const groups = groupByMonth(FASHION_EVENTS);
    const months = groups.map((g) => g.month);
    expect(months).toEqual([...months].sort((a, b) => a - b));
    expect(groups.reduce((n, g) => n + g.events.length, 0)).toBe(
      FASHION_EVENTS.length,
    );
    expect(groups.length).toBeGreaterThan(PREVIEW_MONTH_COUNT);
    for (const group of groups) {
      expect(group.name).toBe(MONTH_NAMES[group.month - 1]);
    }
  });
});
