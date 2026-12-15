import { describe, expect, it } from "vitest";
import {
  dateBlock,
  eventCardLine,
  eventDayYear,
  eventPhase,
  eventPlace,
  eventRowLine,
  isOnNow,
  formatClock,
  formatClockExact,
  formatDay,
  formatStamp,
  liveDuration,
  weekCounts,
  weekLine,
  weekRange,
} from "./live-format";
import { event, week } from "./fixtures";

describe("live-format", () => {
  it("reads an instant in the event's own zone", () => {
    // 18:00 UTC is 7 PM in Lagos and 6 PM in London.
    expect(formatClock("2026-12-05T18:00:00Z", "Africa/Lagos")).toBe("7 PM");
    expect(formatClock("2026-12-05T18:00:00Z", "Europe/London")).toBe("6 PM");
    expect(formatClockExact("2026-12-05T18:30:00Z", "Africa/Lagos")).toBe(
      "7:30 PM",
    );
    expect(formatClock("2026-12-05T18:30:00Z", "Africa/Lagos")).toBe("7:30 PM");
  });

  it("writes days, stamps and the Date Block", () => {
    expect(formatDay("2026-12-05T18:00:00Z")).toBe("Sat 5 Dec");
    expect(formatStamp("2026-12-12T18:00:00Z")).toBe("Sat 12 Dec · 7 PM");
    expect(dateBlock("2026-12-05T18:00:00Z")).toEqual({
      month: "DEC",
      day: "5",
    });
  });

  it("builds the card and row lines", () => {
    const e = event({ starts_at: "2026-12-05T18:00:00Z" });
    const before = Date.parse("2026-12-01T00:00:00Z");
    expect(eventCardLine(e, before)).toBe("Landmark Centre · Sat 5 Dec, 7 PM");
    expect(eventRowLine(e, before)).toBe("Kola Studio · Lagos · Sat 5 Dec");
    expect(eventPlace(e)).toBe("Landmark Centre, Lagos");
    expect(eventPlace(event({ venue: undefined, online: true }))).toBe(
      "Online",
    );
  });

  it("says an event that started and has not ended is on now", () => {
    const e = event({
      starts_at: "2026-12-13T08:00:00Z",
      ends_at: "2026-12-26T20:00:00Z",
      timezone: "Africa/Lagos",
    });
    const day14 = Date.parse("2026-12-14T10:00:00Z");
    expect(isOnNow(e, day14)).toBe(true);
    expect(eventCardLine(e, day14)).toBe(
      "Landmark Centre · On now · until Sat 26 Dec",
    );
    expect(eventRowLine(e, day14)).toBe(
      "Kola Studio · Lagos · On now · until Sat 26 Dec",
    );
    const before = Date.parse("2026-12-12T10:00:00Z");
    expect(isOnNow(e, before)).toBe(false);
    expect(eventCardLine(e, before)).toBe("Landmark Centre · Sun 13 Dec, 9 AM");
    // A ticket or an invite carries only the times: the same line.
    const { starts_at, ends_at, timezone } = e;
    expect(eventDayYear({ starts_at, ends_at, timezone }, day14)).toBe(
      "On now · until Sat 26 Dec",
    );
    expect(eventDayYear(e, before)).toBe("Sun 13 Dec 2026");
  });

  it("writes a week's range", () => {
    expect(weekRange(week())).toBe("12 to 13 Dec 2099");
    expect(
      weekRange(week({ starts_on: "2099-12-30", ends_on: "2100-01-02" })),
    ).toBe("30 Dec 2099 to 2 Jan 2100");
    expect(
      weekRange(week({ starts_on: "2099-12-12", ends_on: "2099-12-12" })),
    ).toBe("12 Dec 2099");
    expect(weekLine(week())).toBe("Lagos · 12 to 13 Dec 2099");
    expect(weekCounts(week())).toBe("4 runways · 3 events");
    expect(weekCounts(week({ runway_count: 1, event_count: 1 }))).toBe(
      "1 runway · 1 event",
    );
  });

  it("writes the time live with hours only when needed", () => {
    expect(liveDuration(2538)).toBe("42:18");
    expect(liveDuration(3738)).toBe("1:02:18");
    expect(liveDuration(-5)).toBe("00:00");
  });

  it("reads where an event stands", () => {
    const before = Date.parse("2099-12-01T00:00:00Z");
    const after = Date.parse("2099-12-06T00:00:00Z");
    expect(eventPhase(event(), before)).toBe("upcoming");
    expect(eventPhase(event(), after)).toBe("ended");
    expect(
      eventPhase(event({ live: { stream_id: "s", status: "live" } }), before),
    ).toBe("live");
    expect(eventPhase(event({ status: "cancelled" }), before)).toBe(
      "cancelled",
    );
  });
});
