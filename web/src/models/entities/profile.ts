import type { PictureRung } from "@/lib/picture";
// Public profile + social-list projections (pages.md B6: profiles ×2,
// followers/following sheets; B2 search-results Designers section).
// api.md §5 has no profile-read group yet — the mock implements these ahead
// of the contract (deviation noted in the stage report).
import type { DesignerProfile } from "./designer";

/** One UserRow in a followers/following/suggestions/search list. */
export interface UserSummary {
  username: string;
  display_name: string;
  avatar_url: string | null;
  verified: boolean;
  /** Only designers can be followed (data-model §5 follow graph). */
  is_designer: boolean;
  /** Meta line for the row (bio lead or location). */
  meta: string | null;
  /** The designer's city, written before the meta line. */
  city?: string | null;
  /** Viewer's follow state — drives the MI-7 Follow/Following morph. */
  viewer_follows: boolean;
}

/** `GET /profiles/{username}` — designer profile or regular-user profile. */
export type PublicProfile =
  | {
      kind: "designer";
      designer: DesignerProfile;
      viewer_follows: boolean;
      viewer_is_self: boolean;
      /** A private account the viewer does not follow lists nothing. */
      is_private?: boolean;
    }
  | {
      kind: "user";
      account: {
        /** The account id a signed-in reader opens a chat with. */
        id?: string;
        username: string;
        display_name: string;
        avatar_url: string | null;
        /** Staff verified this account's press or buyer role (R122); omitted when false. */
        press_verified?: boolean;
        buyer_verified?: boolean;
        bio?: string;
        followers_count?: number;
        following_count?: number;
        posts_count?: number;
      };
      viewer_is_self: boolean;
      is_private?: boolean;
    };

/** The four profile tabs (Figma Profile Tabs): Looks, Reels, Reposts, Tagged. */
export type ProfileTab = "looks" | "reels" | "reposts" | "tagged" | "shop";

/** One tile of a profile grid: a look, a Reel, or a repost of either. */
export interface ProfileTileData {
  id: string;
  kind: "post" | "reel";
  src: string | null;
  /** The ladder of a post tile's picture. */
  variants?: PictureRung[];
  alt: string;
  /** A Reel's view count (the Views chip, bottom left). */
  views?: number;
  reposted?: boolean;
  carousel?: boolean;
  /** A Shop item opens this address on the store's storefront. */
  href?: string;
  likeCount?: number;
  commentCount?: number;
}

/** Paystack account-resolution result (pages.md B8 resolution states). */
export interface BankResolution {
  account_name: string;
  bank_code: string;
  account_number: string;
}
