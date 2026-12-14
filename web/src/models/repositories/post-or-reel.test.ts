// GET /v1/posts/{id} of a Reel answers api/common model.Reel, which has no
// media, base_price_cents, currency or turnaround_days. Every reader takes it
// through asPost; a Post field left undefined crashed /p/{id} and /reels/{id}.
import { afterEach, describe, expect, it, vi } from "vitest";
import { asPost, isReelShape } from "./post-or-reel";
import { postsRepo } from "./posts-repo";
import { reelsRepo } from "./reels-repo";

/** A Reel exactly as the Go API marshals it (no price: quote on request). */
const goReel = {
  id: "9b2f8a5e-1c3d-4e5f-8a7b-0c1d2e3f4a5b",
  kind: "reel",
  designer: {
    id: "acc-1",
    username: "apparule.guest",
    display_name: "Apparule Guest",
    avatar_url: null,
  },
  caption: "",
  style_tags: [],
  duration_ms: 9000,
  playback: {
    state: "ready",
    manifest_url: "https://api.example/hls/master.m3u8",
    poster_url: "https://cdn.example/poster.jpg",
  },
  like_count: 0,
  comment_count: 0,
  repost_count: 0,
  save_count: 0,
  share_count: 0,
  view_count: 0,
  liked: false,
  saved: false,
  reposted: false,
  created_at: "2026-12-14T06:00:00Z",
  try_on_ready: false,
} as const;

const fetchJson = (body: unknown) =>
  vi.stubGlobal(
    "fetch",
    vi.fn().mockResolvedValue(
      new Response(JSON.stringify(body), {
        status: 200,
        headers: { "content-type": "application/json" },
      }),
    ),
  );

afterEach(() => {
  vi.unstubAllGlobals();
});

describe("a Reel read as a post", () => {
  it("fills every field a Post reader reads", () => {
    const post = asPost(goReel as never);
    expect(post).toMatchObject({
      kind: "reel",
      caption: "",
      style_tags: [],
      base_price_cents: null,
      currency: "",
      turnaround_days: 0,
      playback: goReel.playback,
    });
    expect(post.media).toEqual([
      expect.objectContaining({ url: goReel.playback.poster_url }),
    ]);
    expect(post.designer.verified).toBe(false);
    for (const [key, value] of Object.entries(post))
      if (!["reposted_by", "try_on_ready"].includes(key))
        expect(value, key).not.toBeUndefined();
  });

  it("carries a price as base_price_cents in its currency", () => {
    const post = asPost({
      ...goReel,
      price: { amount_minor: 8500, currency: "GBP" },
    } as never);
    expect(post.base_price_cents).toBe(8500);
    expect(post.currency).toBe("GBP");
  });

  it("postsRepo.get answers a Post for a Reel id", async () => {
    fetchJson(goReel);
    const post = await postsRepo.get(goReel.id);
    expect(isReelShape(post)).toBe(false);
    expect(post.media).toHaveLength(1);
  });

  it("reelsRepo.get answers the Reel, and null for a photo look", async () => {
    fetchJson(goReel);
    expect(await reelsRepo.get(goReel.id)).toMatchObject({ id: goReel.id });
    fetchJson(asPost(goReel as never));
    expect(await reelsRepo.get(goReel.id)).toBeNull();
  });
});
