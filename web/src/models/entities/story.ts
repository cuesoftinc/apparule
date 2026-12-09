// STORY entities — api.md §2.6 (tray, items, viewers); D67 rules.

export interface StoryAccount {
  username: string;
  display_name: string;
  avatar_url: string | null;
}

/** One ring in the tray: GET /stories/tray. */
export interface StoryTrayItem {
  account: StoryAccount;
  unseen: boolean;
  latest_at: string;
  /** The account is live now: the ring carries the LIVE badge. */
  has_live: boolean;
  /** The viewer's own ring (first in the tray). */
  own?: boolean;
}

/** The look a story tags: a chip under the caption opens that post. */
export interface StoryLook {
  post_id: string;
  title: string;
  price_minor: number | null;
  currency: string;
}

/** One story of an account: GET /profiles/{username}/stories. */
export interface Story {
  id: string;
  media_url: string;
  media_kind: "photo" | "video";
  text_overlay: string | null;
  look: StoryLook | null;
  seen: boolean;
  created_at: string;
  expires_at: string;
}

export interface StoryViewer {
  account: StoryAccount;
  viewed_at: string;
  /** The quick reaction the viewer sent (a heart), if any. */
  reaction?: string;
  /** The viewer replied; the row opens the direct conversation. */
  replied: boolean;
}

export interface StoryViewers {
  items: StoryViewer[];
  seen_count: number;
  reaction_count: number;
  next_cursor: string | null;
}
