// Discover filters (pages.md B2, ruling D93): the chip row and the Filters
// dialog share one state. Category, band, city and sort narrow the loaded
// grid on the client as the phone app does; Fits You and Near Me rank
// through `GET /explore?near_me` (never a gate).
import type { Post } from "@/models";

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
  fitsYou: "Fits You",
  all: "All",
  women: "Women",
  men: "Men",
  ankara: "Ankara",
  asoOke: "Aso Oke",
  city: "Lagos",
};

/** The city chip names the viewer's city until tapped, then reads Near Me. */
export function chipLabel(
  key: ChipKey,
  lit: boolean,
  city: string | null,
): string {
  if (key !== "city") return CHIP_LABELS[key];
  return lit || !city ? "Near Me" : city;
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

/** The currencies the price band offers, in the order the dialog draws them. */
export const PRICE_CURRENCIES = ["NGN", "USD", "GBP", "EUR", "GHS"] as const;

/**
 * Band edges in minor units: below the first is budget, from the first up to
 * the second is mid, above the second is premium. Naira follows the API; the
 * rest are Apparule's own until the C37 rate table lands (D93).
 */
export const BAND_EDGES: Record<string, readonly [number, number]> = {
  NGN: [2_500_000, 10_000_000],
  USD: [50_000, 150_000],
  GBP: [40_000, 120_000],
  EUR: [100_000, 300_000],
  GHS: [150_000, 500_000],
};

export const SORT_LABELS: Record<ExploreSort, string> = {
  bestMatch: "Best Match",
  newest: "Newest",
  mostLiked: "Most Liked",
  priceLow: "Price: Low to High",
  priceHigh: "Price: High to Low",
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

/** The band currency the dialog starts on: the viewer's own when the band offers it. */
export function bandCurrencyFor(viewer: string | null): string | null {
  return viewer && (PRICE_CURRENCIES as readonly string[]).includes(viewer)
    ? viewer
    : null;
}

function inBand(post: Post, f: DiscoverFilters): boolean {
  const edges = f.currency ? BAND_EDGES[f.currency] : undefined;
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

/** The posts the filters keep, ordered by sort; a search skips the category tags. */
export function applyFilters(
  posts: readonly Post[],
  f: DiscoverFilters,
  { searching }: { searching: boolean },
): Post[] {
  const tags = f.category ? CATEGORY_TAGS[f.category] : null;
  const kept = posts.filter(
    (post) =>
      (searching ||
        tags === null ||
        post.style_tags.some((t) => tags.has(t))) &&
      (f.city === null || post.designer.city === f.city) &&
      (f.band === null || inBand(post, f)),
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
): string | null {
  const edges = BAND_EDGES[currency];
  if (!edges) return null;
  if (band === "budget") return `Under ${money(edges[0], currency)}`;
  if (band === "mid") {
    return `${money(edges[0], currency)} to ${money(edges[1], currency)}`;
  }
  return `Over ${money(edges[1], currency)}`;
}
