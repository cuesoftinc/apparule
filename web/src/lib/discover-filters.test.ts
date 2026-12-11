// Discover filters (pages.md B2, ruling D93): chip row semantics, the sheet's
// narrowing and the band copy written with the currency symbol (C60).
import { describe, expect, it } from "vitest";
import type { Post } from "@/models";
import { formatMoney } from "./format";
import { exploreQuery } from "@/controllers/use-explore";
import { readFxTable, type FxTable } from "@/models/entities/fx";
import { MOCK_FX_RATES } from "@/mocks/fx-rates";
import {
  applyFilters,
  CATEGORY_PARAM,
  bandCurrencyFor,
  bandEdges,
  bandLabel,
  chipLabel,
  chipSelection,
  DEFAULT_FILTERS,
  priceCurrencies,
  sheetActive,
  tapChip,
  wantsProximity,
} from "./discover-filters";

/** The API's indicative rates (GET /fx-rates), as TEST_MODE serves them. */
const rates: FxTable = readFxTable(MOCK_FX_RATES);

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

  it("leaves the category to the server and keeps every loaded post", () => {
    const f = { ...DEFAULT_FILTERS, category: "ankara" as const };
    expect(applyFilters(posts, f, { rates }).map((p) => p.id)).toEqual([
      "a",
      "b",
      "c",
    ]);
  });

  it("sends each chip as the category the API takes", () => {
    expect(CATEGORY_PARAM).toEqual({
      women: "women",
      men: "men",
      ankara: "ankara",
      asoOke: "aso_oke",
    });
  });

  it("narrows by city and by price band in the chosen currency", () => {
    expect(
      applyFilters(posts, { ...DEFAULT_FILTERS, city: "Abuja" }, { rates }).map(
        (p) => p.id,
      ),
    ).toEqual(["b"]);
    expect(
      applyFilters(
        posts,
        { ...DEFAULT_FILTERS, band: "mid", currency: "NGN" },
        { rates },
      ).map((p) => p.id),
    ).toEqual(["b"]);
    expect(
      applyFilters(
        posts,
        { ...DEFAULT_FILTERS, band: "mid", currency: "USD" },
        { rates },
      ),
    ).toEqual([]);
    // With no rates known a band keeps nothing: no edges are assumed.
    expect(
      applyFilters(
        posts,
        { ...DEFAULT_FILTERS, band: "mid", currency: "NGN" },
        { rates: null },
      ),
    ).toEqual([]);
  });

  it("sorts, with quote-on-request posts last for price", () => {
    const run = (sort: typeof DEFAULT_FILTERS.sort) =>
      applyFilters(posts, { ...DEFAULT_FILTERS, sort }, { rates }).map(
        (p) => p.id,
      );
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
    expect(bandLabel("budget", "NGN", formatMoney, rates)).toBe(
      "Under ₦25,000",
    );
    expect(bandLabel("mid", "NGN", formatMoney, rates)).toBe(
      "₦25,000 to ₦100,000",
    );
    expect(bandLabel("premium", "GBP", formatMoney, rates)).toBe("Over £61");
    expect(bandLabel("budget", "USD", formatMoney, rates)).toBe("Under $17");
  });
});

describe("band edges and currencies follow the API's rates", () => {
  it("are the API's naira edges at its rates, two significant figures", () => {
    expect(bandEdges("NGN", rates)).toEqual([2_500_000, 10_000_000]);
    expect(bandEdges("USD", rates)).toEqual([1_700, 6_700]);
    expect(bandEdges("JPY", rates)).toEqual([2_400, 9_700]);
    // Another table moves every edge with it.
    const dear: FxTable = { base: "NGN", perUnit: { NGN: 1, USD: 1000 } };
    expect(bandEdges("USD", dear)).toEqual([2_500, 10_000]);
  });

  it("are unknown without rates, or for a currency the rates leave out", () => {
    expect(bandEdges("NGN", null)).toBeNull();
    expect(bandEdges("CHF", rates)).toBeNull();
    expect(bandLabel("budget", "NGN", formatMoney, null)).toBeNull();
  });

  it("the price row offers every currency the rates price, the viewer's own first", () => {
    expect(priceCurrencies(rates, "GBP")[0]).toBe("GBP");
    expect([...priceCurrencies(rates, "GBP")].sort()).toEqual(
      Object.keys(rates.perUnit).sort(),
    );
    expect(priceCurrencies(rates, "CHF")).toEqual(Object.keys(rates.perUnit));
    expect(priceCurrencies(null, "GBP")).toEqual([]);
  });
});

describe("no currency is assumed (C72)", () => {
  it("the filters start on no band currency, and the viewer's own when bands offer it", () => {
    expect(DEFAULT_FILTERS.currency).toBeNull();
    expect(bandCurrencyFor("GBP", rates)).toBe("GBP");
    expect(bandCurrencyFor("CHF", rates)).toBeNull();
    expect(bandCurrencyFor("GBP", null)).toBeNull();
    expect(bandCurrencyFor(null, rates)).toBeNull();
  });

  it("a currency with no bands draws no band copy, never naira's", () => {
    expect(bandLabel("budget", "CHF", formatMoney, rates)).toBeNull();
  });

  it("the city chip reads Near Me when the viewer has no city", () => {
    expect(chipLabel("city", false, null)).toBe("Near Me");
  });

  it("GET /explore is never sent band edges of its own; the band narrows at the API's rates", () => {
    const query = exploreQuery(null, {
      ...DEFAULT_FILTERS,
      band: "mid",
      currency: "USD",
    });
    expect(query).not.toHaveProperty("price_band");
    expect(query).not.toHaveProperty("price_currency");
    expect(exploreQuery("gown", DEFAULT_FILTERS)).toEqual({
      q: "gown",
      near_me: true,
    });
  });

  it("GET /explore is sent the category chip, and none while a search is on", () => {
    const men = {
      ...DEFAULT_FILTERS,
      fitsYou: false,
      category: "men" as const,
    };
    expect(exploreQuery(null, men)).toEqual({
      q: undefined,
      category: "men",
      near_me: undefined,
    });
    const aso = { ...men, category: "asoOke" as const };
    expect(exploreQuery(null, aso).category).toBe("aso_oke");
    expect(exploreQuery("gown", men).category).toBeUndefined();
    expect(exploreQuery(null, DEFAULT_FILTERS).category).toBeUndefined();
  });
});
