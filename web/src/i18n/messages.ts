// Message catalogs. English is the source and the fallback. The home page ships
// only the part of it that route can ask for (en.landing.json, read from the
// code by scripts/extract-landing-messages.mjs); the whole catalog is a
// separate chunk that loads once the page has settled, at once on any other
// route, and before any other language is applied. Every other language loads
// when asked for.
import landing from "./messages/en.landing.json";
import type { Locale } from "./config";
import { freshImport } from "@/lib/fresh-import";

export type Messages = Record<string, string>;

/** Starts as the home page's part; `loadFullEnglish` fills in the rest (the entries keep their catalog order). */
export const ENGLISH: Messages = { ...landing };

let full: Messages | null = null;
let fullLoading: Promise<void> | null = null;

export function fullEnglishLoaded(): boolean {
  return full !== null;
}

/** The whole English catalog, as one chunk; the promise is the same on every call. */
export function loadFullEnglish(): Promise<void> {
  fullLoading ??= freshImport(() => import("./messages/en.json")).then(
    (loaded) => {
      full = loaded.default;
      Object.assign(ENGLISH, full);
      byEnglish = null;
    },
  );
  return fullLoading;
}

/** For a test: back to the home page's part alone, as the first paint of that route has it. */
export function resetEnglishToLandingPart(): void {
  for (const key of Object.keys(ENGLISH))
    if (!Object.hasOwn(landing, key)) delete ENGLISH[key];
  full = null;
  fullLoading = null;
  byEnglish = null;
}

/** A key asked for before its catalog entry is here; the screen shows the key until the full catalog lands. */
let onMissingKey: ((key: string) => void) | null = null;
export function setMissingKeyHandler(fn: ((key: string) => void) | null) {
  onMissingKey = fn;
}
export function reportMissingKey(text: string): void {
  if (full !== null || !/^[a-z][A-Za-z0-9]*$/.test(text)) return;
  if (onMissingKey) onMissingKey(text);
  else if (process.env.NODE_ENV !== "production")
    console.warn(`i18n: "${text}" is not in the landing catalog part`);
}

const loaders: Record<
  Exclude<Locale, "en">,
  () => Promise<{ default: Messages }>
> = {
  fr: () => freshImport(() => import("./messages/fr.json")),
  pt: () => freshImport(() => import("./messages/pt.json")),
  sw: () => freshImport(() => import("./messages/sw.json")),
  ar: () => freshImport(() => import("./messages/ar.json")),
};

export async function loadMessages(locale: Locale): Promise<Messages> {
  if (locale === "en") return ENGLISH;
  // a language's words are found through the English text, so the whole of it comes first
  await loadFullEnglish();
  return (await loaders[locale]()).default;
}

/** English text to catalog key, so a screen can ask for a string by its English. */
let byEnglish: Map<string, string> | null = null;
export function keyForEnglish(text: string): string | undefined {
  if (typeof text !== "string") return undefined;
  if (!byEnglish) {
    byEnglish = new Map();
    for (const [key, value] of Object.entries(full ?? ENGLISH)) {
      if (!byEnglish.has(value)) byEnglish.set(value, key);
    }
  }
  return byEnglish.get(text);
}

/** Fills {name} arguments and the {count, plural, ...} forms of a message. */
export function render(
  message: string,
  locale: Locale,
  args?: Record<string, string | number>,
): string {
  let out = message;
  if (args) {
    out = resolvePlurals(out, locale, args);
    out = out.replace(/\{(\w+)\}/g, (whole, name: string) =>
      name in args ? String(args[name]) : whole,
    );
  }
  return out;
}

function resolvePlurals(
  message: string,
  locale: Locale,
  args: Record<string, string | number>,
): string {
  const marker = /\{(\w+), plural, /g;
  let out = "";
  let last = 0;
  let match: RegExpExecArray | null;
  while ((match = marker.exec(message))) {
    const start = match.index;
    let depth = 0;
    let end = start;
    for (let i = start; i < message.length; i++) {
      if (message[i] === "{") depth++;
      else if (message[i] === "}" && --depth === 0) {
        end = i;
        break;
      }
    }
    const body = message.slice(start + match[0].length, end);
    const count = Number(args[match[1]]);
    const forms = new Map<string, string>();
    const form = /(=\d+|zero|one|two|few|many|other)\{/g;
    let f: RegExpExecArray | null;
    while ((f = form.exec(body))) {
      let d = 1;
      let i = f.index + f[0].length;
      const from = i;
      for (; i < body.length && d > 0; i++) {
        if (body[i] === "{") d++;
        else if (body[i] === "}") d--;
      }
      forms.set(f[1], body.slice(from, i - 1));
      form.lastIndex = i;
    }
    const category = new Intl.PluralRules(locale).select(count);
    const chosen =
      forms.get(`=${count}`) ?? forms.get(category) ?? forms.get("other") ?? "";
    out += message.slice(last, start) + resolvePlurals(chosen, locale, args);
    last = end + 1;
    marker.lastIndex = last;
  }
  return out + message.slice(last);
}
