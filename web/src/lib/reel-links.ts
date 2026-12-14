// Where a Reel opens. Every tile, card and link that opens one comes here, so
// a tap always opens the Reel tapped (mobile `reelLocation`), never the feed.
import { siteUrl } from "./site";

/** The query that names the Reel the Reels player opens on. */
export const REEL_PARAM = "reel";

/** The in-app Reels player, the named Reel first. */
export const reelHref = (id: string): string =>
  `/dashboard/reels?${REEL_PARAM}=${encodeURIComponent(id)}`;

/** The public link of a Reel, as the app shares it (R32). */
export const reelShareUrl = (id: string): string =>
  `${siteUrl()}/reels/${encodeURIComponent(id)}`;
