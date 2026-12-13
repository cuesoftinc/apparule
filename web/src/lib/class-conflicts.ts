// Finds Tailwind class lists that set one colour twice: two text-colour or two
// background-colour utilities under the same variants. The stylesheet order,
// not the class order, then decides which one shows.

const TEXT_SIZES = new Set([
  "micro",
  "caption",
  "body",
  "body-lg",
  "title",
  "title-lg",
  "display",
  "xs",
  "sm",
  "base",
  "lg",
  "xl",
  "2xl",
  "3xl",
  "4xl",
  "5xl",
  "6xl",
  "7xl",
  "8xl",
  "9xl",
]);
const TEXT_LAYOUT = new Set([
  "left",
  "center",
  "right",
  "justify",
  "start",
  "end",
  "wrap",
  "nowrap",
  "balance",
  "pretty",
  "ellipsis",
  "clip",
]);
const BG_NOT_COLOUR =
  /^(gradient|linear|radial|conic|cover|contain|auto|center|top|bottom|left|right|repeat|no-repeat|fixed|local|scroll|clip|origin|blend|none|size|position|image)/;

export type ColourKind = "text" | "bg";

export interface ColourUtility {
  kind: ColourKind;
  /** The variants the utility sits under, sorted, so `dark:hover:` equals `hover:dark:`. */
  variants: string;
  token: string;
}

function splitVariants(token: string): string[] {
  const parts: string[] = [];
  let depth = 0;
  let current = "";
  for (const ch of token) {
    if (ch === "[" || ch === "(") depth++;
    if (ch === "]" || ch === ")") depth--;
    if (ch === ":" && depth === 0) {
      parts.push(current);
      current = "";
    } else current += ch;
  }
  parts.push(current);
  return parts;
}

/** The colour utility a token is, or null for any other class (size, alignment, gradient, image). */
export function colourUtility(token: string): ColourUtility | null {
  const parts = splitVariants(token);
  const base = (parts.pop() ?? "")
    .replace(/^!/, "")
    .replace(/!$/, "")
    .replace(/\/[\w.[\]%]+$/, "");
  const variants = parts.sort().join(":");
  if (base.startsWith("text-")) {
    const rest = base.slice(5);
    if (
      TEXT_SIZES.has(rest) ||
      TEXT_LAYOUT.has(rest) ||
      rest.startsWith("shadow") ||
      rest.startsWith("size")
    ) {
      return null;
    }
    if (rest.startsWith("[")) {
      const inner = rest.slice(1, -1);
      if (
        /^(length|percentage|number):/.test(inner) ||
        /^-?[\d.]+(px|rem|em|%|vw|vh|ch)?$/.test(inner) ||
        inner.startsWith("calc(")
      ) {
        return null;
      }
    }
    if (rest.startsWith("(length:")) return null;
    return { kind: "text", variants, token };
  }
  if (base.startsWith("bg-")) {
    const rest = base.slice(3);
    if (BG_NOT_COLOUR.test(rest)) return null;
    if (
      rest.startsWith("[") &&
      /^(url|image|length|position|size|linear-gradient|radial-gradient|conic-gradient)/.test(
        rest.slice(1, -1),
      )
    ) {
      return null;
    }
    if (/^\((image|length|position|size|url)/.test(rest)) return null;
    return { kind: "bg", variants, token };
  }
  return null;
}

/** One line per colour set twice in [classes], such as `text: text-ln-text + text-ln-on-accent`. */
export function classConflicts(classes: string): string[] {
  const seen = new Map<string, string>();
  const found: string[] = [];
  for (const token of classes.split(/\s+/).filter(Boolean)) {
    const utility = colourUtility(token);
    if (!utility) continue;
    const key = `${utility.kind}|${utility.variants}`;
    const first = seen.get(key);
    if (first === undefined) seen.set(key, token);
    else if (first !== token) {
      const line = `${utility.kind}: ${first} + ${token}`;
      if (!found.includes(line)) found.push(line);
    }
  }
  return found;
}
