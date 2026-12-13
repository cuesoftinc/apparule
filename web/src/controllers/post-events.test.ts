import { beforeEach, describe, expect, it, vi } from "vitest";
import { act, renderHook, waitFor } from "@testing-library/react";
import type { Post } from "@/models";

const feed = vi.fn();
vi.mock("@/models/repositories/feed-repo", () => ({
  feedRepo: { feed: (...a: unknown[]) => feed(...a), explore: vi.fn() },
}));
const profileGet = vi.fn();
const profilePosts = vi.fn();
const profileSaved = vi.fn();
vi.mock("@/models/repositories/profiles-repo", () => ({
  profilesRepo: {
    get: (...a: unknown[]) => profileGet(...a),
    posts: (...a: unknown[]) => profilePosts(...a),
    saved: (...a: unknown[]) => profileSaved(...a),
  },
}));
vi.mock("@/models/repositories/posts-repo", () => ({ postsRepo: {} }));
vi.mock("@/models/repositories/shop-repo", () => ({ shopRepo: {} }));

import { announcePostDeleted } from "./post-events";
import { useFeed } from "./use-feed";
import { usePublicProfile } from "./use-public-profile";

const post = (id: string) =>
  ({ id, caption: "", media: [] }) as unknown as Post;

beforeEach(() => {
  feed.mockReset();
  profileGet.mockReset();
  profilePosts.mockReset();
  profileSaved.mockReset();
});

describe("post delete step", () => {
  it("drops the post from a feed without reloading it", async () => {
    feed.mockResolvedValue({
      items: [post("p1"), post("p2")],
      next_cursor: null,
    });
    const { result } = renderHook(() => useFeed("feed"));
    await waitFor(() => expect(result.current.posts).toHaveLength(2));
    act(() => announcePostDeleted("p1"));
    expect(result.current.posts.map((p) => p.id)).toEqual(["p2"]);
    expect(feed).toHaveBeenCalledTimes(1);
  });

  it("drops the post from the looks and saved grids of a profile", async () => {
    profileGet.mockResolvedValue({
      kind: "designer",
      viewer_is_self: true,
      designer: { followers_count: 0 },
    });
    profilePosts.mockResolvedValue({
      items: [post("p1"), post("p2")],
      next_cursor: null,
    });
    profileSaved.mockResolvedValue({ items: [post("p1")], next_cursor: null });
    const { result } = renderHook(() => usePublicProfile("kiki.adeyemi"));
    await waitFor(() => expect(result.current.posts).toHaveLength(2));
    profilePosts.mockResolvedValue({ items: [post("p2")], next_cursor: null });
    profileSaved.mockResolvedValue({ items: [], next_cursor: null });
    act(() => announcePostDeleted("p1"));
    expect(result.current.posts.map((p) => p.id)).toEqual(["p2"]);
    expect(result.current.saved).toEqual([]);
  });
});
