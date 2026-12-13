// Not interested: the post leaves every list at once, one send says the final
// wish, Undo brings it back, and a failure restores it.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { act, renderHook, waitFor } from "@testing-library/react";
import type { Post } from "@/models";

const feed = vi.fn();
vi.mock("@/models/repositories/feed-repo", () => ({
  feedRepo: { feed: (...a: unknown[]) => feed(...a), explore: vi.fn() },
}));

const notInterested = vi.fn();
const undoNotInterested = vi.fn();
vi.mock("@/models/repositories/posts-repo", () => ({
  postsRepo: {
    notInterested: (...a: unknown[]) => notInterested(...a),
    undoNotInterested: (...a: unknown[]) => undoNotInterested(...a),
  },
}));

import { hiddenStore } from "@/lib/optimistic";
import { hidePost, unhidePost } from "./not-interested";
import { useFeed } from "./use-feed";

const post = (id: string): Post => ({
  id,
  designer: {
    id: "des-1",
    username: "amara.designs",
    display_name: "Amara Designs",
    avatar_url: null,
    verified: true,
  },
  caption: id,
  style_tags: [],
  base_price_cents: 4_500_000,
  currency: "NGN",
  turnaround_days: 14,
  media: [],
  like_count: 0,
  comment_count: 0,
  liked: false,
  saved: false,
  created_at: new Date().toISOString(),
});

beforeEach(() => {
  hiddenStore.reset();
  vi.clearAllMocks();
  feed.mockResolvedValue({
    items: [post("p1"), post("p2")],
    next_cursor: null,
  });
  notInterested.mockResolvedValue(undefined);
  undoNotInterested.mockResolvedValue(undefined);
});

describe("Not interested", () => {
  it("drops the post from the feed before the server answers, and Undo brings it back", async () => {
    let answer: () => void = () => {};
    notInterested.mockReturnValue(new Promise<void>((r) => (answer = r)));
    const { result } = renderHook(() => useFeed("feed"));
    await waitFor(() => expect(result.current.posts).toHaveLength(2));

    let sent: Promise<void> = Promise.resolve();
    act(() => {
      sent = hidePost("p1");
    });
    expect(result.current.posts.map((p) => p.id)).toEqual(["p2"]);
    expect(notInterested).toHaveBeenCalledWith("p1");
    await act(async () => {
      answer();
      await sent;
    });
    expect(result.current.posts.map((p) => p.id)).toEqual(["p2"]);

    await act(async () => {
      await unhidePost("p1");
    });
    expect(undoNotInterested).toHaveBeenCalledWith("p1");
    expect(result.current.posts.map((p) => p.id)).toEqual(["p1", "p2"]);
  });

  it("a failed send puts the post back", async () => {
    notInterested.mockRejectedValue(new Error("offline"));
    const { result } = renderHook(() => useFeed("feed"));
    await waitFor(() => expect(result.current.posts).toHaveLength(2));
    await act(async () => {
      await hidePost("p1").catch(() => undefined);
    });
    expect(result.current.posts.map((p) => p.id)).toEqual(["p1", "p2"]);
  });

  it("an Undo tapped while the first send is out sends once more and ends shown", async () => {
    let answer: () => void = () => {};
    notInterested.mockReturnValue(new Promise<void>((r) => (answer = r)));
    const { result } = renderHook(() => useFeed("feed"));
    await waitFor(() => expect(result.current.posts).toHaveLength(2));
    let first: Promise<void> = Promise.resolve();
    let second: Promise<void> = Promise.resolve();
    act(() => {
      first = hidePost("p1");
      second = unhidePost("p1");
    });
    expect(result.current.posts).toHaveLength(2);
    await act(async () => {
      answer();
      await Promise.all([first, second]);
    });
    expect(notInterested).toHaveBeenCalledTimes(1);
    expect(undoNotInterested).toHaveBeenCalledTimes(1);
    expect(result.current.posts.map((p) => p.id)).toEqual(["p1", "p2"]);
  });
});
