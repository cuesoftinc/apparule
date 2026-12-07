// The public origin of this deployment: one source for every canonical, sitemap entry, card and JSON-LD url.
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

/** Whether this deployment invites crawlers. */
export function isSiteLive(): boolean {
  return isOpenSourceEdition() || COMMERCIAL_LIVE;
}
