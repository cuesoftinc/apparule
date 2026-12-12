// The interface languages, how a visitor's language is chosen and which
// languages read right to left.
export const LOCALES = ["en", "fr", "pt", "sw", "ar"] as const;
export type Locale = (typeof LOCALES)[number];

export const DEFAULT_LOCALE: Locale = "en";
export const LOCALE_COOKIE = "apparule_lang";
export const LOCALE_STORAGE_KEY = "apparule.lang";
/** ?lang=fr opens a page in French; the one address each language of a public page has. */
export const LANG_PARAM = "lang";

/** Each language written in itself, as a language picker shows it. */
export const ENDONYMS: Record<Locale, string> = {
  en: "English",
  fr: "Français",
  pt: "Português",
  sw: "Kiswahili",
  ar: "العربية",
};

const RTL: readonly Locale[] = ["ar"];

export function isLocale(value: unknown): value is Locale {
  return (
    typeof value === "string" && (LOCALES as readonly string[]).includes(value)
  );
}

export function dirOf(locale: Locale): "ltr" | "rtl" {
  return RTL.includes(locale) ? "rtl" : "ltr";
}

/** The language a `?lang=` value names, English when it names none. */
export function localeFromParam(value: unknown): Locale {
  const first = Array.isArray(value) ? value[0] : value;
  return isLocale(first) ? first : DEFAULT_LOCALE;
}

/**
 * The best supported language for an Accept-Language header or a browser's
 * language list ("fr-CA,fr;q=0.9,en;q=0.8"), English when none is.
 */
export function negotiate(
  languages: string | readonly string[] | null | undefined,
): Locale {
  const list =
    typeof languages === "string"
      ? languages
          .split(",")
          .map((part) => {
            const [tag, q] = part.trim().split(";q=");
            return { tag, q: q === undefined ? 1 : Number(q) };
          })
          .filter((entry) => entry.tag && Number.isFinite(entry.q))
          .sort((a, b) => b.q - a.q)
          .map((entry) => entry.tag)
      : [...(languages ?? [])];
  for (const tag of list) {
    const base = tag.toLowerCase().split("-")[0];
    if (isLocale(base)) return base;
  }
  return DEFAULT_LOCALE;
}

/**
 * Runs before first paint: sets <html lang dir> from `?lang=` in the address,
 * else the pick on this device, else the browser's languages, so a right-to-left
 * page never flashes left to right. A page in another language is marked
 * `data-i18n=loading` until its catalog is in (the provider clears it), so the
 * landing never shows English words in a right-to-left or translated frame. Kept in step with `negotiate` and `dirOf`.
 */
export const localeInitScript = `(function(){try{var s=["en","fr","pt","sw","ar"],l=null,q=/[?&]${LANG_PARAM}=([a-z]+)(?:&|$)/.exec(location.search);if(q&&s.indexOf(q[1])>=0)l=q[1];else{try{l=localStorage.getItem("${LOCALE_STORAGE_KEY}")}catch(e){}}if(s.indexOf(l)<0){l="en";var n=navigator.languages||[navigator.language];for(var i=0;i<n.length;i++){var b=String(n[i]).toLowerCase().split("-")[0];if(s.indexOf(b)>=0){l=b;break}}}var d=document.documentElement;d.lang=l;d.dir=l==="ar"?"rtl":"ltr";if(l!=="en")d.setAttribute("data-i18n","loading")}catch(e){}})()`;
