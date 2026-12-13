import { beforeEach, describe, expect, it, vi } from "vitest";
import { act, renderHook, waitFor } from "@testing-library/react";
import type { Post } from "@/models";

const get = vi.fn();
vi.mock("@/models/repositories/posts-repo", () => ({
  postsRepo: { get: (...a: unknown[]) => get(...a) },
}));
const feed = vi.fn();
vi.mock("@/models/repositories/feed-repo", () => ({
  feedRepo: { feed: (...a: unknown[]) => feed(...a), explore: vi.fn() },
}));

import { announceModelTags, withModelTags } from "./model-tag-events";
import { useFeed } from "./use-feed";
import { usePost } from "./use-post";

const post = (id: string, tags: Post["model_tags"] = []): Post =>
  ({ id, caption: "", model_tags: tags, media: [] }) as unknown as Post;
const ada = {
  id: "acc-ada",
  username: "ada.eze",
  display_name: "Ada",
  avatar_url: null,
};

beforeEach(() => {
  get.mockReset();
  feed.mockReset();
});

describe("model tag step", () => {
  it("changes only the post it names", () => {
    expect(
      withModelTags(post("a"), { postId: "a", modelTags: [ada] }).model_tags,
    ).toEqual([ada]);
    expect(
      withModelTags(post("b"), { postId: "a", modelTags: [ada] }).model_tags,
    ).toEqual([]);
  });

  it("updates an open post in place", async () => {
    get.mockResolvedValue(post("p1"));
    const { result } = renderHook(() => usePost("p1"));
    await waitFor(() => expect(result.current.post?.id).toBe("p1"));
    act(() => announceModelTags({ postId: "p1", modelTags: [ada] }));
    expect(result.current.post?.model_tags).toEqual([ada]);
    expect(get).toHaveBeenCalledTimes(1);
  });

  it("updates the post in a feed without reloading it", async () => {
    feed.mockResolvedValue({
      items: [post("p1"), post("p2")],
      next_cursor: null,
    });
    const { result } = renderHook(() => useFeed("feed"));
    await waitFor(() => expect(result.current.posts).toHaveLength(2));
    act(() => announceModelTags({ postId: "p2", modelTags: [ada] }));
    expect(result.current.posts.map((p) => p.model_tags?.length ?? 0)).toEqual([
      0, 1,
    ]);
    expect(feed).toHaveBeenCalledTimes(1);
  });
});
