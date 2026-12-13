// The shape of a JSON answer, and where two answers differ in shape. Values never matter (ids, times and copy differ by run), keys and
// types do. A null on either side matches anything (a nullable field), and an array is read by its first item.

export type Json =
  null | boolean | number | string | Json[] | { [key: string]: Json };

export function typeOf(v: unknown): string {
  if (v === null) return "null";
  if (Array.isArray(v)) return "array";
  return typeof v;
}

/** The differences between the mock's answer and the stack's, as `path: what` lines; empty when the shapes agree. */
export function shapeDiff(
  mock: unknown,
  stack: unknown,
  path = "$",
  ignore: readonly string[] = [],
): string[] {
  if (ignore.includes(path)) return [];
  const m = typeOf(mock);
  const s = typeOf(stack);
  if (m === "null" || s === "null") return [];
  if (m !== s) return [`${path}: mock ${m}, stack ${s}`];
  if (m === "array") {
    const a = mock as unknown[];
    const b = stack as unknown[];
    if (!a.length || !b.length) return [];
    return shapeDiff(a[0], b[0], `${path}[]`, ignore);
  }
  if (m !== "object") return [];
  const a = mock as Record<string, unknown>;
  const b = stack as Record<string, unknown>;
  const out: string[] = [];
  for (const key of [
    ...new Set([...Object.keys(a), ...Object.keys(b)]),
  ].sort()) {
    const here = `${path}.${key}`;
    if (ignore.includes(here)) continue;
    if (!(key in a)) out.push(`${here}: only on the stack`);
    else if (!(key in b)) out.push(`${here}: only on the mock`);
    else out.push(...shapeDiff(a[key], b[key], here, ignore));
  }
  return out;
}
