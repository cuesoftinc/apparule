import { describe, expect, it } from "vitest";
import {
  addDaysYmd,
  clockFrom,
  clockParts,
  daysBetween,
  labelYmd,
  parseYmd,
  ymd,
} from "./calendar-days";

describe("calendar days", () => {
  it("round-trips a day", () => {
    expect(ymd(parseYmd("2026-12-10"))).toBe("2026-12-10");
  });

  it("adds days across a month end", () => {
    expect(addDaysYmd("2026-12-30", 3)).toBe("2027-01-02");
  });

  it("labels and counts days", () => {
    expect(labelYmd("2026-12-10")).toBe("10 Dec 2026");
    expect(daysBetween("2026-12-10", "2026-12-17")).toBe(7);
  });

  it("splits and joins the 24-hour clock", () => {
    expect(clockParts("09:00")).toEqual({ hour12: 9, minute: 0, pm: false });
    expect(clockParts("19:30")).toEqual({ hour12: 7, minute: 30, pm: true });
    expect(clockParts("00:15")).toEqual({ hour12: 12, minute: 15, pm: false });
    expect(clockFrom(7, 30, true)).toBe("19:30");
    expect(clockFrom(12, 0, false)).toBe("00:00");
    expect(clockFrom(12, 0, true)).toBe("12:00");
  });
});
