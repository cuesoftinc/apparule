import { describe, expect, it } from "vitest";
import { weekChart } from "./ad-report";

describe("weekChart", () => {
  it("places days Monday first and names the peak day", () => {
    const chart = weekChart([
      { day: "2026-11-30", reach: 90 },
      { day: "2026-12-01", reach: 130 },
      { day: "2026-12-02", reach: 190 },
      { day: "2026-12-03", reach: 150 },
      { day: "2026-12-04", reach: 210 },
      { day: "2026-12-05", reach: 70 },
      { day: "2026-12-06", reach: 40 },
    ]);
    expect(chart.values).toEqual([90, 130, 190, 150, 210, 70, 40]);
    expect(chart.summary).toBe("Fri 4 Dec · 210 people");
  });

  it("an empty report has no summary", () => {
    const chart = weekChart([]);
    expect(chart.values).toEqual([0, 0, 0, 0, 0, 0, 0]);
    expect(chart.summary).toBeNull();
  });

  it("keeps the last seven rows of a longer report", () => {
    const rows = Array.from({ length: 9 }, (_, i) => ({
      day: `2026-12-${String(i + 1).padStart(2, "0")}`,
      reach: i + 1,
    }));
    expect(weekChart(rows).values.reduce((a, b) => a + b, 0)).toBe(
      3 + 4 + 5 + 6 + 7 + 8 + 9,
    );
  });
});
