// Two screens showing one post agree on its counts: the feed and the post page.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { act, renderHook, waitFor } from "@testing-library/react";
import type { Post } from "@/models";

const feed = vi.fn();
vi.mock("@/models/repositories/feed-repo", () => ({
  feedRepo: { feed: (...a: unknown[]) => feed(...a), explore: vi.fn() },
}));

const get = vi.fn();
const like = vi.fn();
const unlike = vi.fn();
vi.mock("@/models/repositories/posts-repo", () => ({
  postsRepo: {
    get: (...a: unknown[]) => get(...a),
    like: (...a: unknown[]) => like(...a),
    unlike: (...a: unknown[]) => unlike(...a),
  },
}));

import { engagementStore } from "@/lib/optimistic";
import { useFeed } from "./use-feed";
import { usePost } from "./use-post";

const base: Post = {
  id: "p1",
  designer: {
    id: "des-1",
    username: "amara.designs",
    display_name: "Amara Designs",
    avatar_url: null,
    verified: true,
  },
  caption: "caption",
  style_tags: [],
  base_price_cents: 4_500_000,
  currency: "NGN",
  turnaround_days: 14,
  media: [],
  like_count: 3,
  comment_count: 1,
  liked: false,
  saved: false,
  created_at: new Date().toISOString(),
};

beforeEach(() => {
  engagementStore.reset();
  vi.clearAllMocks();
  feed.mockResolvedValue({ items: [base], next_cursor: null });
  get.mockResolvedValue(base);
});

describe("shared engagement", () => {
  it("a like on the feed shows on the post page at once, and rolls back on both", async () => {
    const { result: feedResult } = renderHook(() => useFeed("feed"));
    const { result: pageResult } = renderHook(() => usePost("p1"));
    await waitFor(() => expect(feedResult.current.posts).toHaveLength(1));
    await waitFor(() => expect(pageResult.current.post).not.toBeNull());

    let resolveLike!: () => void;
    like.mockReturnValue(new Promise<void>((r) => (resolveLike = r)));
    let done!: Promise<void>;
    act(() => {
      done = feedResult.current.toggleLike(feedResult.current.posts[0]);
    });
    expect(feedResult.current.posts[0]).toMatchObject({
      liked: true,
      like_count: 4,
    });
    expect(pageResult.current.post).toMatchObject({
      liked: true,
      like_count: 4,
    });
    await act(async () => {
      resolveLike();
      await done;
    });

    let failLike!: (e: Error) => void;
    unlike.mockReturnValue(new Promise<void>((_, rej) => (failLike = rej)));
    let undo!: Promise<void>;
    act(() => {
      undo = pageResult.current.toggleLike();
    });
    expect(feedResult.current.posts[0].like_count).toBe(3);
    await act(async () => {
      failLike(new Error("offline"));
      await expect(undo).rejects.toThrow("like_failed");
    });
    expect(feedResult.current.posts[0]).toMatchObject({
      liked: true,
      like_count: 4,
    });
    expect(pageResult.current.post).toMatchObject({
      liked: true,
      like_count: 4,
    });
  });
});
