// The words and urls behind every title, link card and structured-data node; the landing's own copy, never new claims.
import { publicAsset } from "@/lib/public-asset";
import type { Metadata } from "next";
import { HERO } from "@/components/landing/landing-content";
import { isOpenSourceEdition } from "@/lib/edition";
import { COMMERCIAL_URL, OPEN_SOURCE_URL, absoluteUrl } from "@/lib/site";

export const SITE_NAME = "Apparule";
export const SITE_TITLE = `${SITE_NAME} — ${HERO.headline}`;
export const SITE_DESCRIPTION = HERO.lead;

export const REPOSITORY_URL = "https://github.com/cuesoftinc/apparule";
export const LICENSE_URL = "https://opensource.org/licenses/MIT";
export const CUESOFT_URL = "https://cuesoft.io";
export const CUELABS_URL = "https://cuelabs.cuesoft.io";
export const TWITTER_HANDLE = "@cuesoftinc";

export const CUESOFT_PROFILES = [
  "https://github.com/cuesoftinc",
  "https://linkedin.com/company/cuesoft",
  "https://x.com/cuesoftinc",
  "https://instagram.com/cuesoftinc",
  "https://facebook.com/cuesoft",
] as const;

/** The link card of this edition, rendered by web/tools/og-card (npm run og there). */
export function ogImage() {
  const openSource = isOpenSourceEdition();
  return {
    url: openSource
      ? publicAsset("/og-image-open-source.png")
      : publicAsset("/og-image.png"),
    width: 1200,
    height: 630,
    alt: openSource
      ? `${SITE_NAME}, an open-source product by CueLABS™: ${HERO.headline}. Self host it from ${new URL(OPEN_SOURCE_URL).host}`
      : `${SITE_NAME}: ${HERO.headline}. Get the app at ${new URL(COMMERCIAL_URL).host}`,
  };
}

/** The dynamic link card of a public profile (u), look (p), Reel (r) or event (e): src/app/og/[kind]/[id]/route.tsx. */
export function cardImage(
  kind: "u" | "p" | "r" | "e",
  id: string,
  alt: string,
) {
  return {
    url: absoluteUrl(`/og/${kind}/${encodeURIComponent(id)}`),
    width: 1200,
    height: 630,
    alt,
  };
}

/** A page that sets openGraph replaces the layout's block whole, so every page builds its own from here. */
export function openGraph(
  path: string,
  title: string,
  description: string,
  locale = "en_GB",
): NonNullable<Metadata["openGraph"]> {
  return {
    type: "website",
    siteName: SITE_NAME,
    locale,
    url: absoluteUrl(path),
    title,
    description,
    images: [ogImage()],
  };
}

// No images entry: Next mirrors openGraph.images here, dimensions and alt included, so the two blocks can never disagree.
export function twitter(
  title: string,
  description: string,
): NonNullable<Metadata["twitter"]> {
  return {
    card: "summary_large_image",
    site: TWITTER_HANDLE,
    creator: TWITTER_HANDLE,
    title,
    description,
  };
}

/** Title, description, canonical and both cards of one public page. */
export function pageMetadata(
  path: string,
  title: string,
  description: string,
): Metadata {
  return {
    title,
    description,
    alternates: { canonical: path },
    openGraph: openGraph(path, title, description),
    twitter: twitter(title, description),
  };
}
