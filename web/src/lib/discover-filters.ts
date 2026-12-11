// Discover filters (pages.md B2, ruling D93): the chip row and the Filters
// dialog share one state. Category, band, city and sort narrow the loaded
// grid on the client as the phone app does; Fits You and Near Me rank
// through `GET /explore?near_me` (never a gate).
import type { Post } from "@/models";
import type { FxTable } from "@/models/entities/fx";
import { currencyExponent } from "./format";
import { N_ } from "@/i18n/marker";
import { tNow } from "@/i18n/marker";

export type ExploreCategory = "all" | "women" | "men" | "ankara" | "asoOke";
export type PriceBand = "budget" | "mid" | "premium";
export type ExploreSort =
  "bestMatch" | "newest" | "mostLiked" | "priceLow" | "priceHigh";

/** Chip row order: Fits You, then the categories, then the city chip. */
export const CHIP_ORDER = [
  "fitsYou",
  "all",
  "women",
  "men",
  "ankara",
  "asoOke",
  "city",
] as const;
export type ChipKey = (typeof CHIP_ORDER)[number];

export const CHIP_LABELS: Record<ChipKey, string> = {
  fitsYou: N_("Fits You"),
  all: N_("All"),
  women: N_("Women"),
  men: N_("Men"),
  ankara: N_("Ankara"),
  asoOke: N_("Aso Oke"),
  city: N_("Lagos"),
};

/** The city chip names the viewer's city until tapped, then reads Near Me. */
export function chipLabel(
  key: ChipKey,
  lit: boolean,
  city: string | null,
): string {
  if (key !== "city") return CHIP_LABELS[key];
  return lit || !city ? tNow("Near Me") : city;
}

/** Style tags each category keeps; "all" keeps everything. */
export const CATEGORY_TAGS: Record<
  ExploreCategory,
  ReadonlySet<string> | null
> = {
  all: null,
  women: new Set([
    "bridal",
    "bridesmaids",
    "weddingdress",
    "gown",
    "eveningwear",
    "evening",
    "ballgown",
    "mermaid",
    "asoebi",
    "silkslip",
    "redgown",
    "dress",
    "skirt",
  ]),
  men: new Set([
    "menswear",
    "groom",
    "groomsmen",
    "weddingmenswear",
    "senator",
  ]),
  ankara: new Set(["ankara"]),
  asoOke: new Set(["asooke"]),
};

/**
 * The currency GET /explore's price bands are read in, and their edges in its
 * minor units (api.md §5: budget under 25,000, mid up to 100,000, premium
 * above). A contract fact, never anyone's default: every other currency's
 * edges are these at the API's exchange rates, as on the phone.
 */
const API_BANDS: { currency: string; edges: readonly [number, number] } = {
  currency: "NGN",
  edges: [2_500_000, 10_000_000],
};

/** [value] rounded to two significant figures. */
function twoFigures(value: number): number {
  if (value <= 0) return 0;
  const step = 10 ** (Math.floor(Math.log10(value)) - 1);
  return Math.round(value / step) * step;
}

/**
 * Band edges in [currency]'s minor units: below the first is budget, from the
 * first up to the second is mid, above the second is premium. The API's edges
 * at [rates], two significant figures; null while the rates are unknown or
 * [currency] has none.
 */
export function bandEdges(
  currency: string,
  rates: FxTable | null,
): readonly [number, number] | null {
  const code = currency.trim().toUpperCase();
  const from = rates?.perUnit[API_BANDS.currency];
  const to = rates?.perUnit[code];
  if (!from || !to) return null;
  const convert = (minor: number) =>
    Math.round(
      twoFigures(
        (minor / 10 ** currencyExponent(API_BANDS.currency)) * (from / to),
      ) *
        10 ** currencyExponent(code),
    );
  return [convert(API_BANDS.edges[0]), convert(API_BANDS.edges[1])];
}

/** The currencies the price row offers: every one the API's rates price, the viewer's own first. */
export function priceCurrencies(
  rates: FxTable | null,
  viewer: string | null,
): string[] {
  const codes = Object.keys(rates?.perUnit ?? {});
  const own = viewer?.toUpperCase() ?? null;
  return own && codes.includes(own)
    ? [own, ...codes.filter((c) => c !== own)]
    : codes;
}

export const SORT_LABELS: Record<ExploreSort, string> = {
  bestMatch: N_("Best Match"),
  newest: N_("Newest"),
  mostLiked: N_("Most Liked"),
  priceLow: N_("Price: Low to High"),
  priceHigh: N_("Price: High to Low"),
};

export interface DiscoverFilters {
  /** Rank by the viewer's measurements and city. */
  fitsYou: boolean;
  /** The city chip: rank by proximity to the viewer's city. */
  nearMe: boolean;
  category: Exclude<ExploreCategory, "all"> | null;
  band: PriceBand | null;
  /**
   * The currency the band is read in; only posts priced in it match. Null
   * until the viewer's currency or a pick names one (C72).
   */
  currency: string | null;
  city: string | null;
  sort: ExploreSort;
}

export const DEFAULT_FILTERS: DiscoverFilters = {
  fitsYou: true,
  nearMe: false,
  category: null,
  band: null,
  currency: null,
  city: null,
  sort: "bestMatch",
};

/** Chips that are lit: Fits You, a category or the city chip; All when nothing narrows. */
export function chipSelection(f: DiscoverFilters): Set<ChipKey> {
  const on = new Set<ChipKey>();
  if (f.fitsYou) on.add("fitsYou");
  if (f.category) on.add(f.category);
  if (f.nearMe) on.add("city");
  if (!f.fitsYou && !f.category && !f.nearMe) on.add("all");
  return on;
}

/**
 * The chip row tap: Fits You toggles, a category or the city chip replaces
 * Fits You, All clears them, tapping the lit one goes back to Fits You.
 */
export function tapChip(f: DiscoverFilters, key: ChipKey): DiscoverFilters {
  if (key === "fitsYou") return { ...f, fitsYou: !f.fitsYou };
  if (key === "all") {
    return { ...f, fitsYou: false, nearMe: false, category: null };
  }
  if (key === "city") {
    return f.nearMe
      ? { ...f, fitsYou: true, nearMe: false }
      : { ...f, fitsYou: false, nearMe: true, category: null };
  }
  return f.category === key
    ? { ...f, fitsYou: true, category: null }
    : { ...f, fitsYou: false, nearMe: false, category: key };
}

/** True when the dialog's own fields narrow or reorder the grid. */
export function sheetActive(f: DiscoverFilters): boolean {
  return f.band !== null || f.city !== null || f.sort !== "bestMatch";
}

/** `near_me` for GET /explore: both the chip and the Fits You switch rank by proximity. */
export function wantsProximity(f: DiscoverFilters): boolean {
  return f.fitsYou || f.nearMe;
}

/** The band currency the dialog starts on: the viewer's own when the API's rates price it. */
export function bandCurrencyFor(
  viewer: string | null,
  rates: FxTable | null,
): string | null {
  const own = viewer?.toUpperCase() ?? null;
  return own && rates?.perUnit[own] ? own : null;
}

function inBand(
  post: Post,
  f: DiscoverFilters,
  rates: FxTable | null,
): boolean {
  const edges = f.currency ? bandEdges(f.currency, rates) : null;
  if (
    f.band === null ||
    post.base_price_cents === null ||
    !edges ||
    post.currency !== f.currency
  ) {
    return false;
  }
  const price = post.base_price_cents;
  if (f.band === "budget") return price < edges[0];
  if (f.band === "mid") return price >= edges[0] && price <= edges[1];
  return price > edges[1];
}

/** Quote-on-request posts sort last either way. */
const priceKey = (post: Post, high: boolean): number =>
  post.base_price_cents ?? (high ? -1 : Number.MAX_SAFE_INTEGER);

/** The posts the filters keep, ordered by sort; a search skips the category tags, and a band reads its edges at the API's rates. */
export function applyFilters(
  posts: readonly Post[],
  f: DiscoverFilters,
  { searching, rates }: { searching: boolean; rates: FxTable | null },
): Post[] {
  const tags = f.category ? CATEGORY_TAGS[f.category] : null;
  const kept = posts.filter(
    (post) =>
      (searching ||
        tags === null ||
        post.style_tags.some((t) => tags.has(t))) &&
      (f.city === null || post.designer.city === f.city) &&
      (f.band === null || inBand(post, f, rates)),
  );
  switch (f.sort) {
    case "newest":
      kept.sort((a, b) => b.created_at.localeCompare(a.created_at));
      break;
    case "mostLiked":
      kept.sort((a, b) => b.like_count - a.like_count);
      break;
    case "priceLow":
      kept.sort((a, b) => priceKey(a, false) - priceKey(b, false));
      break;
    case "priceHigh":
      kept.sort((a, b) => priceKey(b, true) - priceKey(a, true));
      break;
    default:
      break;
  }
  return kept;
}

/** The Figma band chip copy with the currency's own symbol (C60); null for a currency with no bands. */
export function bandLabel(
  band: PriceBand,
  currency: string,
  money: (minor: number, currency: string) => string,
  rates: FxTable | null,
): string | null {
  const edges = bandEdges(currency, rates);
  if (!edges) return null;
  if (band === "budget")
    return tNow("Under {price}", { price: money(edges[0], currency) });
  if (band === "mid") {
    return tNow("{from} to {to}", {
      from: money(edges[0], currency),
      to: money(edges[1], currency),
    });
  }
  return tNow("Over {price}", { price: money(edges[1], currency) });
}
