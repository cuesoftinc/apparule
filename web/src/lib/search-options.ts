// Searching and ordering a pick list by name: case, accents and punctuation
// never matter ("us virgin" finds "U.S. Virgin Islands").

/** The text a name is matched on: lower case, no accents, no punctuation. */
export function searchKey(text: string): string {
  return text
    .normalize("NFD")
    .replace(/\p{M}/gu, "")
    .toLowerCase()
    .replace(/[-–—/]/g, " ")
    .replace(/[^\p{L}\p{N}\s]/gu, "")
    .replace(/\s+/g, " ")
    .trim();
}

/** Alphabetical by name in [locale], punctuation ignored ("Uganda" before "U.S. Virgin Islands"). */
export function compareNames(
  locale?: string,
): (a: string, b: string) => number {
  const collator = new Intl.Collator(locale, {
    ignorePunctuation: true,
    sensitivity: "base",
    numeric: true,
  });
  return (a, b) => collator.compare(a, b);
}

export interface Searchable {
  label: string;
  /** Other texts the option is found by, such as a country's code. */
  keywords?: string;
}

/**
 * The options [query] finds, best matches first: an exact name or keyword,
 * then names that start with it, then names with a word that starts with it,
 * then names that contain it. Equal matches keep their order.
 */
export function filterOptions<T extends Searchable>(
  options: readonly T[],
  query: string,
): T[] {
  const q = searchKey(query);
  if (!q) return [...options];
  const ranked: { option: T; rank: number; index: number }[] = [];
  options.forEach((option, index) => {
    const name = searchKey(option.label);
    const words = searchKey(option.keywords ?? "").split(" ");
    let rank = -1;
    if (name === q || words.includes(q)) rank = 0;
    else if (name.startsWith(q)) rank = 1;
    else if (name.split(" ").some((word) => word.startsWith(q))) rank = 2;
    else if (name.includes(q)) rank = 3;
    if (rank >= 0) ranked.push({ option, rank, index });
  });
  return ranked
    .sort((a, b) => a.rank - b.rank || a.index - b.index)
    .map((r) => r.option);
}
