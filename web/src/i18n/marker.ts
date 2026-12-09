/**
 * Marks an English string held in a constant (a label table, a status map) as
 * catalog text. It returns the text unchanged and remembers it; the JSX
 * runtime (jsx-runtime.ts) shows the catalog's text for it when the language
 * is not English, and the i18n check reads the marked text against the catalog.
 */
const marked = new Map<string, string>();
let translate: ((text: string) => string) | null = null;

/** `key` names the catalog entry when the same English text has several. */
export const N_ = <T extends string>(text: T, key?: string): T => {
  if (key !== undefined || !marked.has(text)) marked.set(text, key ?? text);
  return text;
};

/** The provider sets this to the active language's `t`; null shows English. */
export function setRenderTranslator(
  fn: ((text: string) => string) | null,
): void {
  translate = fn;
}

/** The catalog text for a marked string; anything else comes back unchanged. */
export function translateMarked<T>(value: T): T {
  if (translate === null || typeof value !== "string" || !marked.has(value))
    return value;
  return translate(marked.get(value) as string) as T;
}
