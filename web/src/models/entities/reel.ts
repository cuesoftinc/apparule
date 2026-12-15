// REEL entity — api/openapi.yaml `Reel`, `Playback`, `RepostedBy`, `Sponsored`
// (D68, C43) and the comment shape with `parent_id` (replies).

export interface AccountRef {
  id: string;
  username: string;
  display_name: string;
  avatar_url: string | null;
  is_designer?: boolean;
  verified?: boolean;
  /** Staff verified this account's press role (R122); omitted when false. */
  press_verified?: boolean;
  /** Staff verified this account's buyer role (R122); omitted when false. */
  buyer_verified?: boolean;
  /** Viewer state; the Follow control reads it. */
  viewer_follows?: boolean;
}

export interface Money {
  amount_minor: number;
  currency: string;
}

export type PlaybackState = "processing" | "ready" | "failed";

export interface Playback {
  state: PlaybackState;
  /** Short-lived signed HLS URL; absent until ready. */
  manifest_url?: string;
  poster_url?: string;
  error_code?:
    "transcode_failed" | "unsupported_codec" | "provider_unavailable";
}

export interface RepostedBy {
  account: AccountRef;
  others: number;
}

export interface ReelSponsored {
  serve_id: string;
  label: "Sponsored";
  advertiser: AccountRef;
  cta?: "view_look" | "request_look" | "view_profile";
  expires_at: string;
}

export interface Reel {
  id: string;
  kind: "reel" | "replay";
  designer: AccountRef;
  caption?: string;
  style_tags?: string[];
  /** Absent = quote on request. */
  price?: Money;
  duration_ms: number;
  playback: Playback;
  like_count: number;
  comment_count: number;
  repost_count: number;
  view_count: number;
  /** Accounts that saved and shared it (the rail counts); absent reads as 0. */
  save_count?: number;
  share_count?: number;
  liked: boolean;
  saved: boolean;
  reposted: boolean;
  reposted_by?: RepostedBy;
  sponsored?: ReelSponsored;
  /** The look's name on the Look Tag ("Ankara Suit"). */
  look_title?: string;
  /** The look has a garment to try on. */
  try_on_ready?: boolean;
  /** A replay its host hid; only the host reads it then. */
  host_hidden?: boolean;
  created_at: string;
}

export type ReelsTab = "reels" | "following";

export interface ReelComment {
  id: string;
  post_id: string;
  parent_id: string | null;
  author: {
    id: string;
    username: string;
    avatar_url: string | null;
    press_verified?: boolean;
    buyer_verified?: boolean;
  };
  body: string;
  like_count: number;
  liked: boolean;
  hidden_by_moderation: boolean;
  created_at: string;
}

export interface RepostResult {
  reposted: boolean;
  repost_count: number;
}
