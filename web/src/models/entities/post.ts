import type { PictureRung } from "@/lib/picture";
import type { AccountRef, Playback } from "./reel";
// POST / POST_MEDIA / COMMENT entities — data-model.md §5, §6.5.

export interface PostMedia {
  id: string;
  post_id: string;
  /** Web mock serves from /demo/… (public dir); production uses object storage URLs. */
  url: string;
  position: number;
  /** Required at publish; default "Outfit by {designer}" (design.md §5). */
  alt_text: string;
  width: number;
  height: number;
  /** Smaller copies of `url` (WebP), narrowest first; Picture picks one per slot. */
  variants?: PictureRung[];
}

export interface PostDesigner {
  id: string;
  username: string;
  display_name: string;
  avatar_url: string | null;
  verified: boolean;
  /** City shown in the post header ("Abuja · Made to Measure"). */
  city?: string;
}

export interface Post {
  id: string;
  /** "reel" or "replay" for a video post; absent or "image" for a photo look. */
  kind?: "image" | "reel" | "replay";
  /** A replay its host hid; only the host reads it then. */
  host_hidden?: boolean;
  designer: PostDesigner;
  caption: string;
  style_tags: string[];
  /** null = "quote on request" */
  base_price_cents: number | null;
  currency: string;
  turnaround_days: number;
  media: PostMedia[];
  /** A video post (a Reel in the feed): its HLS manifest and poster. */
  playback?: Playback;
  like_count: number;
  comment_count: number;
  /** Reposts and shares (feed action row, C43); absent counts read as 0. */
  repost_count?: number;
  /** Accounts that saved it (the Reels rail and any save count). */
  save_count?: number;
  share_count?: number;
  /** The post fits the viewer's latest measurements (Fits You badge). */
  fits_you?: boolean;
  /** The post's 3D garment is ready: Try On shows (R10, R16). */
  try_on_ready?: boolean;
  /** The garment length in cm the seller gave (20 to 300); null when not given. */
  garment_length_cm?: number | null;
  /** The 3D garment's reader saw the photo cut off the hem and no length is given: the author is asked for it. */
  garment_length_wanted?: boolean;
  /** Every picture shows only the back of the garment, so it has no 3D garment or Try On: the author is asked for a photo of the front. */
  front_photo_wanted?: boolean;
  /** Following tab: reposted by a followed account (api.md §2.3, C43). */
  reposted_by?: {
    account: { username: string; display_name: string };
    others: number;
  };
  /** Ad serve (D77): sponsored cards carry no repost control. */
  sponsored?: Sponsored;
  /** Models tagged in the look; absent when none. */
  model_tags?: {
    id: string;
    username: string;
    display_name: string;
    avatar_url: string | null;
    is_designer?: boolean;
  }[];
  /** Viewer state (optimistic toggles, MI-18). */
  liked: boolean;
  saved: boolean;
  reposted?: boolean;
  created_at: string;
}

export interface Sponsored {
  serve_id: string;
  label: "Sponsored";
  advertiser: AccountRef;
  cta: string;
  expires_at: string;
}

export interface Comment {
  id: string;
  post_id: string;
  author: {
    id: string;
    username: string;
    avatar_url: string | null;
    /** Staff verified this author's press or buyer role (R122); omitted when false. */
    press_verified?: boolean;
    buyer_verified?: boolean;
  };
  /** ≤ 500 chars (api.md §5). */
  body: string;
  like_count: number;
  liked: boolean;
  /** A reply names its top-level comment; null or absent for a top-level one. */
  parent_id?: string | null;
  hidden_by_moderation: boolean;
  created_at: string;
}
