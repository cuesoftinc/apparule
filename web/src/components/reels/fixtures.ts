import { publicAsset } from "@/lib/public-asset";
import type { Reel, ReelComment } from "@/models/entities/reel";

export const fixtureReel: Reel = {
  id: "reel-ankara-suit",
  kind: "reel",
  designer: {
    id: "acc-reel-zainab",
    username: "atelier.zainab",
    display_name: "Atelier Zainab",
    avatar_url: null,
    is_designer: true,
    viewer_follows: false,
  },
  caption:
    "Walking the Ankara look from sketch to street, every seam cut to the client's own measurements.",
  price: { amount_minor: 8500, currency: "GBP" },
  look_title: "Ankara Suit",
  duration_ms: 24_000,
  playback: { state: "ready", poster_url: publicAsset("/demo/outfit-w10.jpg") },
  like_count: 3800,
  comment_count: 214,
  repost_count: 96,
  view_count: 41_200,
  save_count: 52,
  share_count: 471,
  liked: false,
  saved: false,
  reposted: false,
  created_at: "2026-12-06T06:00:00Z",
};

export function fixtureComment(
  id: string,
  overrides: Partial<ReelComment> = {},
): ReelComment {
  return {
    id,
    post_id: fixtureReel.id,
    parent_id: null,
    author: { id: `acc-${id}`, username: `user.${id}`, avatar_url: null },
    body: `body ${id}`,
    like_count: 2,
    liked: false,
    hidden_by_moderation: false,
    created_at: new Date(Date.now() - 2 * 3_600_000).toISOString(),
    ...overrides,
  };
}
