import type { MetadataRoute } from "next";
import { LOCALES } from "@/i18n/config";
import { absoluteUrl, languageUrls, localeUrl } from "@/lib/site";
import {
  CHILD_SAFETY_PATH,
  DELETE_ACCOUNT_PATH,
  PRIVACY_PATH,
  SUPPORT_PATH,
} from "@/lib/support";

type Entry = MetadataRoute.Sitemap[number];

/** A page with one address per language: each address is listed, and each names all of them (hreflang). */
function inEveryLanguage(
  path: string,
  changeFrequency: Entry["changeFrequency"],
  priority: number,
): Entry[] {
  const languages = languageUrls(path, localeUrl);
  return LOCALES.map((locale) => ({
    url: languages[locale],
    changeFrequency,
    priority,
    alternates: { languages },
  }));
}

/**
 * Public surface only: the home page, the public Scalar API reference, and
 * the support, account-deletion, privacy and child safety pages the store listings link to. The pages written in
 * every language list one address per language; the API reference is English only. Auth (/signin) and app (/dashboard/*) routes stay out by design;
 * /p/* permalinks are runtime content, not build-time marketing routes.
 */
export default function sitemap(): MetadataRoute.Sitemap {
  return [
    ...inEveryLanguage("/", "weekly", 1),
    { url: absoluteUrl("/docs/api"), changeFrequency: "weekly", priority: 0.5 },
    ...inEveryLanguage(SUPPORT_PATH, "monthly", 0.4),
    ...inEveryLanguage(DELETE_ACCOUNT_PATH, "monthly", 0.3),
    ...inEveryLanguage(PRIVACY_PATH, "monthly", 0.3),
    ...inEveryLanguage(CHILD_SAFETY_PATH, "monthly", 0.3),
  ];
}
