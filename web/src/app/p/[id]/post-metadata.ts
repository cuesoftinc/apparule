// The link preview of /p/{post_id}: OpenGraph and Twitter tags drawn from the
// post, so a shared link shows the look, its designer and its caption.
import type { Metadata } from "next";
import { SITE_NAME, TWITTER_HANDLE } from "@/data/seo";
import { DEFAULT_LOCALE, type Locale } from "@/i18n/config";
import { absoluteUrl, languageUrls, localePath } from "@/lib/site";
import type { PostPreview } from "@/models/repositories/post-preview-repo";
import { tNow } from "@/i18n/marker";

/** What the page says when the post cannot be read for a visitor: nothing to index. */
export const FALLBACK_METADATA: Metadata = {
  title: "Post — Apparule",
  robots: { index: false, follow: false },
};

const DESCRIPTION_MAX = 200;

const clip = (text: string): string => {
  const flat = text.replace(/\s+/g, " ").trim();
  return flat.length <= DESCRIPTION_MAX
    ? flat
    : `${flat.slice(0, DESCRIPTION_MAX - 1).trimEnd()}…`;
};

export function postMetadata(
  id: string,
  post: PostPreview,
  locale: Locale = DEFAULT_LOCALE,
): Metadata {
  const path = `/p/${id}`;
  const own = localePath(path, locale);
  const name = post.designer.display_name?.trim() || post.designer.username;
  const title = tNow("{name} on Apparule", { name: name });
  const description =
    clip(post.caption ?? "") || tNow("A look by {name}.", { name: name });
  const cover = post.media?.[0];
  const imageUrl = cover?.url || post.playback?.poster_url || null;
  const alt =
    cover?.alt_text?.trim() || tNow("A look by {name}", { name: name });
  const images = imageUrl
    ? [
        {
          url: imageUrl,
          alt,
          ...(cover?.url && cover.width && cover.height
            ? { width: cover.width, height: cover.height }
            : {}),
        },
      ]
    : undefined;
  return {
    title,
    description,
    alternates: { canonical: own, languages: languageUrls(path, localePath) },
    openGraph: {
      type: "article",
      siteName: SITE_NAME,
      locale: "en_GB",
      title,
      description,
      url: absoluteUrl(own),
      ...(images ? { images } : {}),
    },
    twitter: {
      card: images ? "summary_large_image" : "summary",
      site: TWITTER_HANDLE,
      creator: TWITTER_HANDLE,
      title,
      description,
      ...(images ? { images: [{ url: images[0].url, alt }] } : {}),
    },
  };
}
