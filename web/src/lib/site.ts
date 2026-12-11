// The public origin of this deployment: one source for every canonical, sitemap entry, card and JSON-LD url.
import {
  DEFAULT_LOCALE,
  LANG_PARAM,
  LOCALES,
  type Locale,
} from "@/i18n/config";
import { isOpenSourceEdition } from "@/lib/edition";

export const OPEN_SOURCE_URL = "https://apparule.cuesoft.io";
export const COMMERCIAL_URL = "https://apparule.com";

// apparule.com is not serving yet: robots.txt refuses crawlers there until this is true.
export const COMMERCIAL_LIVE = false;

/** NEXT_PUBLIC_SITE_URL (build-time) overrides the edition's origin, for a self-hosted deployment on its own host. */
export function siteUrl(): string {
  const override = process.env.NEXT_PUBLIC_SITE_URL?.trim();
  if (!override)
    return isOpenSourceEdition() ? OPEN_SOURCE_URL : COMMERCIAL_URL;
  const origin = new URL(override);
  if (origin.protocol !== "https:" && origin.protocol !== "http:") {
    throw new Error(`NEXT_PUBLIC_SITE_URL must be an http(s) url: ${override}`);
  }
  return origin.origin;
}

export function siteHost(): string {
  return new URL(siteUrl()).host;
}

/** A path on this deployment, absolute; "/" is the origin itself. */
export function absoluteUrl(path = "/"): string {
  return path === "/" ? siteUrl() : `${siteUrl()}${path}`;
}

/** One language's address of a public page: English is the bare path, the rest carry ?lang=. */
export function localePath(path: string, locale: Locale): string {
  return locale === DEFAULT_LOCALE ? path : `${path}?${LANG_PARAM}=${locale}`;
}

/** `localePath`, absolute. */
export function localeUrl(path: string, locale: Locale): string {
  return absoluteUrl(localePath(path, locale));
}

/** Every language's address of a page, plus x-default (English), as hreflang lists them. */
export function languageUrls(
  path: string,
  resolve: (path: string, locale: Locale) => string,
): Record<string, string> {
  return {
    ...Object.fromEntries(
      LOCALES.map((locale) => [locale, resolve(path, locale)]),
    ),
    "x-default": resolve(path, DEFAULT_LOCALE),
  };
}

/** Whether this deployment invites crawlers. */
export function isSiteLive(): boolean {
  return isOpenSourceEdition() || COMMERCIAL_LIVE;
}
