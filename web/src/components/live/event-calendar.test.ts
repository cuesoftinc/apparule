import { describe, expect, it } from "vitest";
import { event } from "./fixtures";
import { eventIcs } from "./event-calendar";

describe("eventIcs", () => {
  it("writes one VEVENT with UTC times, place and escaped text", () => {
    const ics = eventIcs(
      event({
        title: "Ankara, Aso Oke; Bridal",
        starts_at: "2026-12-05T18:00:00.000Z",
        ends_at: "2026-12-05T21:00:00.000Z",
      }),
    );
    const lines = ics.split("\r\n");
    expect(lines[0]).toBe("BEGIN:VCALENDAR");
    expect(lines).toContain("DTSTART:20261205T180000Z");
    expect(lines).toContain("DTEND:20261205T210000Z");
    expect(lines).toContain(String.raw`SUMMARY:Ankara\, Aso Oke\; Bridal`);
    expect(lines).toContain(String.raw`LOCATION:Landmark Centre\, Lagos`);
    expect(lines.at(-1)).toBe("END:VCALENDAR");
  });

  it("names an online event's place", () => {
    expect(eventIcs(event({ venue: undefined, online: true }))).toContain(
      "LOCATION:Online",
    );
  });
});
