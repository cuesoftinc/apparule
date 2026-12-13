/**
 * Marks an English string held in a constant (a label table, a status map) as
 * catalog text. It returns the text unchanged and remembers it; the JSX
 * runtime (jsx-runtime.ts) shows the catalog's text for it when the language
 * is not English, and the i18n check reads the marked text against the catalog.
 */
const marked = new Map<string, string>();
let translate:
  ((text: string, args?: Record<string, string | number>) => string) | null =
  null;

/** `key` names the catalog entry when the same English text has several. */
export const N_ = <T extends string>(text: T, key?: string): T => {
  if (key !== undefined || !marked.has(text)) marked.set(text, key ?? text);
  return text;
};

/** The provider sets this to the active language's `t`; null shows English. */
export function setRenderTranslator(
  fn: ((text: string, args?: Record<string, string | number>) => string) | null,
): void {
  translate = fn;
  translateRaw = fn;
}

/** The catalog text for a marked string; anything else comes back unchanged. */
export function translateMarked<T>(value: T): T {
  if (translate === null || typeof value !== "string" || !marked.has(value))
    return value;
  return translate(marked.get(value) as string) as T;
}

/** For a helper outside any component: the catalog text now, in the active language. */
export function tNow(
  text: string,
  args?: Record<string, string | number>,
): string {
  return translateRaw ? translateRaw(text, args) : fill(text, args);
}

let translateRaw:
  ((text: string, args?: Record<string, string | number>) => string) | null =
  null;

function fill(text: string, args?: Record<string, string | number>): string {
  return args
    ? text.replace(/\{(\w+)\}/g, (whole, name: string) =>
        name in args ? String(args[name]) : whole,
      )
    : text;
}

/** Props that never carry words for the reader; a marked string in one stays as it is. */
export const NON_TEXT_PROPS =
  /^(className|class|href|src|srcSet|id|key|type|name|role|htmlFor|rel|target|method|autoComplete|inputMode|tone|kind|variant|size|color|icon|as|style|d|fill|stroke|viewBox|xmlns|data-.*|aria-(?!label$|description$).*|value|pattern|accept|sizes|loading|decoding|fetchPriority|crossOrigin|referrerPolicy|testId|context|align|side|mode|layout|shape|status|phase|state|position|placement|direction|orientation|format|locale|lang|dir|inputType|enterKeyHint|capture|media|profile|surface|density|tab|route|pane|scope|field|unit|currency|country|code|slot|ref|width|height|transform|points|cx|cy|r|x|y|x1|x2|y1|y2|rx|ry|offset|stopColor|gradientUnits|preserveAspectRatio|clipRule|fillRule|strokeLinecap|strokeLinejoin|strokeWidth|opacity|filter|mask|clipPath|marker.*|font.*|text.*|dominantBaseline|textAnchor)$/;
