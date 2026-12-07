// Discover filters (pages.md B2, ruling D93): chip row semantics, the sheet's
// narrowing and the band copy written with the currency symbol (C60).
import { describe, expect, it } from "vitest";
import type { Post } from "@/models";
import { formatMoney } from "./format";
import { priceQuery } from "@/controllers/use-explore";
import {
  applyFilters,
  bandCurrencyFor,
  bandLabel,
  chipLabel,
  chipSelection,
  DEFAULT_FILTERS,
  sheetActive,
  tapChip,
  wantsProximity,
} from "./discover-filters";

function post(id: string, over: Partial<Post> = {}): Post {
  return {
    id,
    designer: {
      id: "d",
      username: "d",
      display_name: "D",
      avatar_url: null,
      verified: false,
      city: "Lagos",
    },
    caption: "",
    style_tags: ["ankara"],
    base_price_cents: 4_500_000,
    currency: "NGN",
    turnaround_days: 7,
    media: [],
    like_count: 1,
    comment_count: 0,
    liked: false,
    saved: false,
    created_at: "2026-12-01T10:00:00Z",
    ...over,
  };
}

describe("chip row", () => {
  it("starts on Fits You", () => {
    expect([...chipSelection(DEFAULT_FILTERS)]).toEqual(["fitsYou"]);
  });

  it("a category replaces Fits You and a second tap goes back to it", () => {
    const ankara = tapChip(DEFAULT_FILTERS, "ankara");
    expect([...chipSelection(ankara)]).toEqual(["ankara"]);
    expect([...chipSelection(tapChip(ankara, "ankara"))]).toEqual(["fitsYou"]);
  });

  it("All clears every narrowing chip", () => {
    const f = tapChip(tapChip(DEFAULT_FILTERS, "men"), "all");
    expect([...chipSelection(f)]).toEqual(["all"]);
  });

  it("the city chip reads the city, then Near Me once lit", () => {
    expect(chipLabel("city", false, "Abuja")).toBe("Abuja");
    const f = tapChip(DEFAULT_FILTERS, "city");
    expect(chipSelection(f).has("city")).toBe(true);
    expect(chipLabel("city", true, "Abuja")).toBe("Near Me");
    expect(wantsProximity(f)).toBe(true);
    expect(chipSelection(tapChip(f, "city")).has("fitsYou")).toBe(true);
  });

  it("Fits You toggles on its own", () => {
    const off = tapChip(DEFAULT_FILTERS, "fitsYou");
    expect(off.fitsYou).toBe(false);
    expect(wantsProximity(off)).toBe(false);
  });
});

describe("applyFilters", () => {
  const posts = [
    post("a", {
      style_tags: ["ankara"],
      like_count: 5,
      base_price_cents: 2_000_000,
    }),
    post("b", {
      style_tags: ["asooke"],
      like_count: 90,
      base_price_cents: 5_000_000,
      designer: { ...post("x").designer, city: "Abuja" },
      created_at: "2026-12-05T10:00:00Z",
    }),
    post("c", {
      style_tags: ["menswear"],
      like_count: 40,
      base_price_cents: null,
    }),
  ];

  it("keeps a category's tags and drops the rest", () => {
    const f = { ...DEFAULT_FILTERS, category: "ankara" as const };
    expect(
      applyFilters(posts, f, { searching: false }).map((p) => p.id),
    ).toEqual(["a"]);
  });

  it("a search skips the category tags", () => {
    const f = { ...DEFAULT_FILTERS, category: "ankara" as const };
    expect(applyFilters(posts, f, { searching: true })).toHaveLength(3);
  });

  it("narrows by city and by price band in the chosen currency", () => {
    expect(
      applyFilters(
        posts,
        { ...DEFAULT_FILTERS, city: "Abuja" },
        { searching: false },
      ).map((p) => p.id),
    ).toEqual(["b"]);
    expect(
      applyFilters(
        posts,
        { ...DEFAULT_FILTERS, band: "mid", currency: "NGN" },
        { searching: false },
      ).map((p) => p.id),
    ).toEqual(["b"]);
    expect(
      applyFilters(
        posts,
        { ...DEFAULT_FILTERS, band: "mid", currency: "USD" },
        { searching: false },
      ),
    ).toEqual([]);
  });

  it("sorts, with quote-on-request posts last for price", () => {
    const run = (sort: typeof DEFAULT_FILTERS.sort) =>
      applyFilters(
        posts,
        { ...DEFAULT_FILTERS, sort },
        { searching: false },
      ).map((p) => p.id);
    expect(run("mostLiked")).toEqual(["b", "c", "a"]);
    expect(run("newest")[0]).toBe("b");
    expect(run("priceLow")).toEqual(["a", "b", "c"]);
    expect(run("priceHigh")).toEqual(["b", "a", "c"]);
  });

  it("the sheet is active only for band, city or a sort other than Best Match", () => {
    expect(sheetActive(DEFAULT_FILTERS)).toBe(false);
    expect(sheetActive({ ...DEFAULT_FILTERS, sort: "newest" })).toBe(true);
    expect(sheetActive({ ...DEFAULT_FILTERS, city: "Lagos" })).toBe(true);
  });
});

describe("bandLabel", () => {
  it("writes the currency's own symbol, never an ISO code", () => {
    expect(bandLabel("budget", "NGN", formatMoney)).toBe("Under ₦25,000");
    expect(bandLabel("mid", "NGN", formatMoney)).toBe("₦25,000 to ₦100,000");
    expect(bandLabel("premium", "GBP", formatMoney)).toBe("Over £1,200");
    expect(bandLabel("budget", "USD", formatMoney)).toBe("Under $500");
  });
});

describe("no currency is assumed (C72)", () => {
  it("the filters start on no band currency, and the viewer's own when bands offer it", () => {
    expect(DEFAULT_FILTERS.currency).toBeNull();
    expect(bandCurrencyFor("GBP")).toBe("GBP");
    expect(bandCurrencyFor("JPY")).toBeNull();
    expect(bandCurrencyFor(null)).toBeNull();
  });

  it("a currency with no bands draws no band copy, never naira's", () => {
    expect(bandLabel("budget", "JPY", formatMoney)).toBeNull();
  });

  it("the city chip reads Near Me when the viewer has no city", () => {
    expect(chipLabel("city", false, null)).toBe("Near Me");
  });

  it("GET /explore gets a band only with the currency it is read in", () => {
    expect(
      priceQuery({ ...DEFAULT_FILTERS, band: "mid", currency: "USD" }),
    ).toEqual({ price_band: "mid", price_currency: "USD" });
    expect(priceQuery({ ...DEFAULT_FILTERS, band: "mid" })).toEqual({});
    expect(priceQuery({ ...DEFAULT_FILTERS, currency: "NGN" })).toEqual({});
  });
});
