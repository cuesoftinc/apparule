// STORY entities — api.md §2.6 (tray, items, viewers); D67 rules.

export interface StoryAccount {
  username: string;
  display_name: string;
  avatar_url: string | null;
}

/** The ad behind a sponsored tray group (api.md §2.10): it has no stories of its own. */
export interface StoryAdServe {
  serve_id: string;
  label: "Sponsored";
  advertiser: StoryAccount;
  cta?: "view_look" | "request_look" | "view_profile";
  expires_at: string;
  kind?: "promoted_post" | "story_ad";
  post_id?: string;
  /** The ad's own picture, signed. */
  media_url?: string;
  headline?: string;
}

/** The key a sponsored group carries in the viewer: its serve id, never a username. */
export const AD_KEY_PREFIX = "ad:";
export const adKey = (serveId: string): string => `${AD_KEY_PREFIX}${serveId}`;
export const isAdKey = (key: string): boolean => key.startsWith(AD_KEY_PREFIX);

/** One stop in the viewer's order: an account's stories, or a sponsored group keyed by `adKey`. */
export type StoryStop = StoryAccount & { ad?: StoryAdServe };

/** One ring in the tray: GET /stories/tray. */
export interface StoryTrayItem {
  account: StoryAccount;
  unseen: boolean;
  latest_at: string;
  /** The account is live now: the ring carries the LIVE badge. */
  has_live: boolean;
  /** The viewer's own ring (first in the tray). */
  own?: boolean;
  /** Set on a sponsored group: the ad itself; the viewer draws it. */
  sponsored?: StoryAdServe;
}

/** The look a story tags: a chip under the caption opens that post (API StoryLook). */
export interface StoryLook {
  post_id: string;
  /** The post's caption; the chip shows its start (lookTitle). */
  caption?: string;
  /** In the look's own currency; absent when it is quoted on request. */
  price?: { amount_minor: number; currency: string };
  designer?: StoryAccount & { id: string };
}

/** The picture or clip of a story, signed (API StoryMedia). */
export interface StoryMedia {
  url: string;
  poster_url?: string;
  width: number;
  height: number;
  duration_ms?: number;
}

/** One story of an account: GET /profiles/{username}/stories (API Story). */
export interface Story {
  id: string;
  author: StoryAccount & { id: string };
  kind: "photo" | "video";
  media: StoryMedia;
  audience: "followers" | "everyone";
  text_overlay: string | null;
  /** Absent when the story tags no look, or the look is hidden from the viewer. */
  look?: StoryLook;
  seen: boolean;
  /** The author's own stories only. */
  view_count?: number;
  created_at: string;
  expires_at: string;
  /** Five reporters hid it pending review; the author sees Under review. */
  under_review?: boolean;
}

/** The quick reactions a story takes (the API refuses any other name). */
export type StoryReaction = "love" | "fire" | "clap" | "laugh" | "wow" | "sad";

export interface StoryViewer {
  account: StoryAccount;
  viewed_at: string;
  /** The quick reaction the viewer sent, null when none. */
  reaction: StoryReaction | null;
  /** The viewer replied; the row opens the direct conversation. */
  replied: boolean;
}

/** GET /stories/{id}/viewers: one page of viewers, newest first. */
export interface StoryViewerPage {
  items: StoryViewer[];
  next_cursor: string | null;
}

/** The viewer page with the counts the web shows (from the story's view_count and the page). */
export interface StoryViewers extends StoryViewerPage {
  seen_count: number;
  /** Reactions on the viewers loaded so far; the API sends no total. */
  reaction_count: number;
  /** "12+" while more viewers than the first page exist, else "12". */
  reaction_label: string;
}
