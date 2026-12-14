// Where the landing's large media (the Fashion Weeks walks, posters and pictures) is served from. In
// production and staging it is the R2 media host from NEXT_PUBLIC_MEDIA_URL (media.apparule.com, staging-media.apparule.com);
// unset, it is /landing under the app's own public folder, which carries the small files only.
export const MEDIA_BASE =
  (process.env.NEXT_PUBLIC_MEDIA_URL ?? "").replace(/\/+$/, "") || "/landing";

/** The folder of the show media under the media base. */
export const EVENTS_DIR = `${MEDIA_BASE}/events`;

/** Rewritten by scripts/upload-landing-media.sh on every upload, so a replaced show file is a new URL and the media edge's 30-day cache never serves the old one. */
export const EVENTS_REV = "20261211b";

/** A replaceable show file with its revision. */
export function revised(url: string): string {
  return `${url}?v=${EVENTS_REV}`;
}
