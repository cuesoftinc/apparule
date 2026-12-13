import { describe, expect, it } from "vitest";
import {
  campaignMeta,
  currencyFieldLabel,
  currencyRowTitle,
  formatClock,
  formatDateSpan,
  formatMoneyExact,
  formatReach,
  matchesFilter,
  nameFromCaption,
  placementSummary,
  remainderMinor,
  spendPercent,
} from "./ads-format";
import type { AdCampaign } from "@/models/entities/ads";

const base: AdCampaign = {
  id: "c1",
  name: "Ankara Suit Promotion",
  status: "active",
  placements: ["feed", "story"],
  audience: { kind: "everyone" },
  creative: { kind: "promoted_post", post_id: "p1" },
  currency: "NGN",
  budget_minor: 1_250_000,
  spent_minor: 840_000,
  starts_at: "2026-12-10T09:00:00Z",
  ends_at: "2026-12-17T09:00:00Z",
};

describe("ads formats", () => {
  it("writes every minor digit with the symbol", () => {
    expect(formatMoneyExact(1_250_000, "NGN")).toBe("₦12,500.00");
    expect(formatMoneyExact(93_750, "NGN")).toBe("₦937.50");
    expect(formatMoneyExact(1_343_750, "NGN")).toBe("₦13,437.50");
  });

  it("reads reach short with one decimal from a thousand", () => {
    expect(formatReach(680)).toBe("680");
    expect(formatReach(1000)).toBe("1.0k");
    expect(formatReach(3700)).toBe("3.7k");
  });

  it("names currencies without showing a bare code as a price", () => {
    expect(currencyFieldLabel("NGN")).toBe("Nigerian Naira (₦)");
    expect(currencyRowTitle("GBP")).toBe("Pound (GBP)");
  });

  it("summarises placements", () => {
    expect(placementSummary(["feed", "story"])).toBe("Feed and Stories");
    expect(placementSummary(["story"])).toBe("Stories");
  });

  it("filters the way the chips read", () => {
    expect(matchesFilter("paused", "active")).toBe(true);
    expect(matchesFilter("scheduled", "scheduled")).toBe(true);
    expect(matchesFilter("budget_used", "ended")).toBe(true);
    expect(matchesFilter("ended", "active")).toBe(false);
    expect(matchesFilter("ended", "all")).toBe(true);
  });

  it("writes the row meta line per status", () => {
    expect(campaignMeta(base)).toBe("₦8,400 of ₦12,500");
    expect(campaignMeta({ ...base, status: "scheduled" })).toBe(
      "Starts 10 Dec",
    );
    expect(campaignMeta({ ...base, status: "budget_used" })).toBe(
      "₦8,400 spent",
    );
  });

  it("measures spend and the remainder", () => {
    expect(spendPercent(base)).toBe(67);
    expect(spendPercent({ spent_minor: 0, budget_minor: 0 })).toBe(0);
    expect(remainderMinor(base)).toBe(410_000);
  });

  it("writes date spans and the clock in UTC", () => {
    expect(formatDateSpan(base.starts_at, base.ends_at)).toBe(
      "10 to 17 Dec 2026",
    );
    expect(formatDateSpan("2026-11-28T09:00:00Z", "2026-12-03T09:00:00Z")).toBe(
      "28 Nov to 3 Dec 2026",
    );
    expect(formatClock(base.starts_at)).toBe("09:00");
  });
});

describe("nameFromCaption", () => {
  it("keeps a short caption and cuts a long one at a word with an ellipsis", () => {
    expect(nameFromCaption("Emerald gown")).toBe("Emerald gown");
    const long = nameFromCaption("Duchess satin, hand finished ".repeat(6));
    expect(long.length).toBeLessThanOrEqual(80);
    expect(long.endsWith("…")).toBe(true);
    expect(long.endsWith(" …")).toBe(false);
  });
});
