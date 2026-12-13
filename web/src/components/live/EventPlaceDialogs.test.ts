import { describe, expect, it } from "vitest";
import type { FashionWeek } from "@/models/entities/live";
import { joinableWeeks } from "./EventPlaceDialogs";

const week = (slug: string, starts_on: string, ends_on: string) =>
  ({ slug, starts_on, ends_on }) as FashionWeek;

describe("joinableWeeks", () => {
  const weeks = [
    week("sa", "2027-04-01", "2027-04-05"),
    week("accra", "2025-12-01", "2025-12-05"),
    week("afw", "2026-12-12", "2026-12-13"),
    week("dakar", "2026-12-01", "2026-12-06"),
  ];
  it("drops ended weeks and lists the rest soonest first", () => {
    expect(joinableWeeks(weeks, null, "2026-12-12").map((w) => w.slug)).toEqual(
      ["afw", "sa"],
    );
  });
  it("keeps the week an event already belongs to", () => {
    expect(
      joinableWeeks(weeks, "dakar", "2026-12-12").map((w) => w.slug),
    ).toEqual(["dakar", "afw", "sa"]);
  });
});
