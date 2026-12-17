// The link preview of /u/{username}: OpenGraph and Twitter tags drawn from the
// profile a visitor may read, so a shared profile shows the person's name,
// picture and bio. The canonical is /u/{username}, the address the apps share.
import type { Metadata } from "next";
import {
  SITE_DESCRIPTION,
  SITE_NAME,
  TWITTER_HANDLE,
  cardImage,
  pageMetadata,
} from "@/data/seo";
import { tNow } from "@/i18n/marker";
import { absoluteUrl } from "@/lib/site";
import type { ProfilePreview } from "@/models/repositories/profile-preview-repo";

const DESCRIPTION_MAX = 200;

const clip = (text: string): string => {
  const flat = text.replace(/\s+/g, " ").trim();
  return flat.length <= DESCRIPTION_MAX
    ? flat
    : `${flat.slice(0, DESCRIPTION_MAX - 1).trimEnd()}…`;
};

/** The public address of a profile, relative to this deployment's origin. */
export const sharedProfilePath = (username: string): string => `/u/${username}`;

/** The tags of a profile: from its preview, or by name alone when none could be read. */
export function profileMetadata(
  username: string,
  preview: ProfilePreview | null,
): Metadata {
  const path = sharedProfilePath(username);
  // A profile nobody may read is a 404: it is not indexed.
  if (!preview) {
    return {
      ...pageMetadata(path, `@${username} on Apparule`, SITE_DESCRIPTION),
      robots: { index: false, follow: false },
    };
  }
  const name =
    preview.displayName === preview.username
      ? `@${preview.username}`
      : `${preview.displayName} (@${preview.username})`;
  const title = tNow("{name} on Apparule", { name });
  const description = clip(preview.bio) || SITE_DESCRIPTION;
  // The profile's own card (name, bio, picture), drawn at /og/u/{username}; it falls back to the site's card itself.
  const images = [cardImage("u", preview.username, preview.displayName)];
  return {
    title,
    description,
    alternates: { canonical: path },
    openGraph: {
      type: "profile",
      siteName: SITE_NAME,
      locale: "en_GB",
      title,
      description,
      url: absoluteUrl(path),
      username: preview.username,
      images,
    },
    twitter: {
      card: "summary_large_image",
      site: TWITTER_HANDLE,
      creator: TWITTER_HANDLE,
      title,
      description,
      images,
    },
  };
}
