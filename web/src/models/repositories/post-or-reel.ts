// GET /v1/posts/{id} answers two shapes (api/common PostOrReel): a photo look
// as a Post, and a Reel or replay as a Reel, which has no media, no
// base_price_cents, no currency and no turnaround_days. Every reader goes
// through here, so none reads a Post field a video post does not have.
import type { Post } from "../entities/post";
import type { Reel } from "../entities/reel";

/** The body of GET /v1/posts/{id}. */
export type PostOrReel = Post | Reel;

/** Whether the answer is a Reel's shape (a Post always carries its media). */
export function isReelShape(item: PostOrReel): item is Reel {
  return !Array.isArray((item as Partial<Post>).media);
}

/** Reels are 9:16; the poster stands in as the post's one picture. */
const POSTER_WIDTH = 1080;
const POSTER_HEIGHT = 1920;

/** A Reel read as a Post: the poster as its picture, the price as base_price_cents, the playback kept. */
export function asPost(item: PostOrReel): Post {
  if (!isReelShape(item)) return item;
  const poster = item.playback.poster_url;
  const caption = item.caption ?? "";
  return {
    id: item.id,
    kind: item.kind,
    designer: {
      id: item.designer.id,
      username: item.designer.username,
      display_name: item.designer.display_name || item.designer.username,
      avatar_url: item.designer.avatar_url,
      verified: item.designer.verified ?? false,
    },
    caption,
    style_tags: item.style_tags ?? [],
    base_price_cents: item.price?.amount_minor ?? null,
    currency: item.price?.currency ?? "",
    turnaround_days: 0,
    media: poster
      ? [
          {
            id: `${item.id}-poster`,
            post_id: item.id,
            url: poster,
            position: 0,
            alt_text: caption,
            width: POSTER_WIDTH,
            height: POSTER_HEIGHT,
          },
        ]
      : [],
    playback: item.playback,
    like_count: item.like_count,
    comment_count: item.comment_count,
    repost_count: item.repost_count,
    save_count: item.save_count,
    share_count: item.share_count,
    try_on_ready: item.try_on_ready,
    reposted_by: item.reposted_by,
    liked: item.liked,
    saved: item.saved,
    reposted: item.reposted,
    created_at: item.created_at,
  };
}
