import type { MetadataRoute } from "next";
import { LOCALES } from "@/i18n/config";
import { isOpenSourceEdition } from "@/lib/edition";
import { absoluteUrl, languageUrls, localeUrl } from "@/lib/site";
import {
  publicIndexRepo,
  type IndexEntry,
} from "@/models/repositories/public-index-repo";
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

/** One address per entry of the API's public index; the page itself answers 404 for anything that stopped being public. */
function content(
  entries: IndexEntry[],
  path: (entry: IndexEntry) => string,
  priority: number,
): Entry[] {
  return entries.map((entry) => ({
    url: absoluteUrl(path(entry)),
    lastModified: new Date(entry.at),
    changeFrequency: "weekly",
    priority,
  }));
}

/**
 * Public surface only: the home page, the public Scalar API reference, the
 * support, account-deletion, privacy and child safety pages the store
 * listings link to, and (apparule.com only) every public profile, look and Reel
 * (at its /p permalink) and event the API lists. The pages written in every language list one
 * address per language; the API reference is English only. Auth (/signin) and
 * app (/dashboard/*) routes stay out by design (src/lib/seo-routes.json). The
 * open-source edition lists the static pages only: a self-hosted or staging
 * deployment's own accounts are not for a search index. A failed or older API
 * answers an empty index, so the static pages are always listed.
 */
export default async function sitemap(): Promise<MetadataRoute.Sitemap> {
  const index = isOpenSourceEdition()
    ? { profiles: [], posts: [], events: [] }
    : await publicIndexRepo.get();
  return [
    ...inEveryLanguage("/", "weekly", 1),
    { url: absoluteUrl("/docs/api"), changeFrequency: "weekly", priority: 0.5 },
    ...inEveryLanguage(SUPPORT_PATH, "monthly", 0.4),
    ...inEveryLanguage(DELETE_ACCOUNT_PATH, "monthly", 0.3),
    ...inEveryLanguage(PRIVACY_PATH, "monthly", 0.3),
    ...inEveryLanguage(CHILD_SAFETY_PATH, "monthly", 0.3),
    ...content(index.profiles, (e) => `/u/${e.key}`, 0.7),
    // A Reel's canonical is its /p permalink (post-metadata.ts), so every post and Reel is listed there once.
    ...content(index.posts, (e) => `/p/${e.key}`, 0.6),
    ...content(index.events, (e) => `/e/${e.key}`, 0.6),
  ];
}
