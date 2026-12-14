// Message catalogs. English is bundled (it is the source and the fallback);
// every other language loads when asked for.
import en from "./messages/en.json";
import type { Locale } from "./config";
import { freshImport } from "@/lib/fresh-import";

export type Messages = Record<string, string>;

export const ENGLISH: Messages = en;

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
  return (await loaders[locale]()).default;
}

/** English text to catalog key, so a screen can ask for a string by its English. */
let byEnglish: Map<string, string> | null = null;
export function keyForEnglish(text: string): string | undefined {
  if (typeof text !== "string") return undefined;
  if (!byEnglish) {
    byEnglish = new Map();
    for (const [key, value] of Object.entries(ENGLISH)) {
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
