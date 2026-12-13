// Metadata of the public pages that have one address per language (hreflang): the landing and the legal pages.
import type { Metadata } from "next";
import { LANG_PARAM, localeFromParam, type Locale } from "@/i18n/config";
import { translatorFor } from "@/i18n/server";
import { languageUrls, localePath } from "@/lib/site";
import { openGraph, pageMetadata } from "@/data/seo";

export type PageSearchParams = Promise<
  Record<string, string | string[] | undefined>
>;

// Open Graph names a language and a territory; the pages themselves are not territory specific.
const OG_LOCALE: Record<Locale, string> = {
  en: "en_GB",
  fr: "fr_FR",
  pt: "pt_PT",
  sw: "sw_KE",
  ar: "ar_AR",
};

/** The language of one address's metadata: its canonical is itself, and every language's address is listed. */
export async function localizedPageMetadata(
  path: string,
  title: string,
  description: string,
  searchParams: PageSearchParams,
): Promise<Metadata> {
  const locale = localeFromParam((await searchParams)[LANG_PARAM]);
  const t = await translatorFor(locale);
  const own = localePath(path, locale);
  const shown = pageMetadata(own, t(title), t(description));
  return {
    ...shown,
    alternates: {
      canonical: own,
      languages: languageUrls(path, localePath),
    },
    openGraph: openGraph(own, t(title), t(description), OG_LOCALE[locale]),
  };
}
