// The category chips of GET /explore, with the server's rules (api.md §5,
// R120): women and men match the audience tag, and a unisex post matches
// both; a post with no audience tag falls back to the older tags a poster
// typed; ankara, aso_oke and lagos match their tags.
import { MockApiError } from "./http";

export const POST_CATEGORIES = [
  "women",
  "men",
  "ankara",
  "aso_oke",
  "lagos",
] as const;
export type PostCategory = (typeof POST_CATEGORIES)[number];

const AUDIENCES = new Set(["women", "men", "unisex"]);
const OLDER_WOMEN = new Set([
  "bridal",
  "bridesmaids",
  "weddingdress",
  "eveningwear",
  "evening",
  "ballgown",
  "mermaid",
  "asoebi",
  "silkslip",
  "redgown",
  "dress",
]);
const OLDER_MEN = new Set([
  "menswear",
  "groom",
  "groomsmen",
  "weddingmenswear",
]);

/** The category a query names; anything else is 422 validation_failed. */
export function parseCategory(raw: string | null): PostCategory | undefined {
  if (raw === null || raw === "") return undefined;
  if ((POST_CATEGORIES as readonly string[]).includes(raw)) {
    return raw as PostCategory;
  }
  throw new MockApiError("validation_failed", "Unknown category", 422);
}

/** True when a post with [styleTags] belongs to [category]. */
export function inCategory(
  styleTags: readonly string[],
  category: PostCategory,
): boolean {
  const tags = new Set(styleTags.map((t) => t.toLowerCase()));
  switch (category) {
    case "women":
    case "men": {
      const audiences = [...tags].filter((t) => AUDIENCES.has(t));
      if (audiences.length > 0) {
        return audiences.some((a) => a === category || a === "unisex");
      }
      const older = category === "women" ? OLDER_WOMEN : OLDER_MEN;
      return [...tags].some((t) => older.has(t));
    }
    case "ankara":
      return tags.has("ankara");
    case "aso_oke":
      return tags.has("aso-oke") || tags.has("asooke");
    case "lagos":
      return tags.has("lagos") || tags.has("lagosbride");
  }
}
