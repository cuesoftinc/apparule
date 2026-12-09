// Test helpers for R35: a skeleton and what it loads must share one layout.

const LAYOUT = /(^|:)(grid|flex|columns|gap|grid-cols|flex-col|grid-rows)(-|$)/;

const tokens = (el: Element | null): string[] =>
  (el?.getAttribute("class") ?? "").split(/\s+/).filter(Boolean);

/** The classes that decide columns and gaps, sorted. */
export function columnsOf(el: Element | null): string[] {
  return tokens(el)
    .filter((t) => LAYOUT.test(t))
    .sort();
}

/** The aspect class of a tile, or its first aspect-bearing descendant; "" when none. */
export function aspectOf(el: Element | null): string {
  if (!el) return "";
  const own = tokens(el).filter((t) => /^aspect-/.test(t));
  if (own.length > 0) return own.join(" ");
  const inner = el.querySelector('[class*="aspect-"]');
  return tokens(inner)
    .filter((t) => /^aspect-/.test(t))
    .join(" ");
}

/** Columns, tile aspect and tile count of a grid or list. */
export function layoutOf(
  list: Element | null,
  tile: (list: Element) => Element[],
) {
  const tiles = list ? tile(list) : [];
  return {
    columns: columnsOf(list),
    aspect: tiles.length > 0 ? aspectOf(tiles[0]!) : "",
    count: tiles.length,
  };
}
