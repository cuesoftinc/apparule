// Public-profile controller — the post-modal sync seam (PR #103 review):
// modal mutations live in the modal's own usePost, so the profile grids
// re-sync the post (and the self-only saved grid) on modal close.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { act, renderHook, waitFor } from "@testing-library/react";
import type { Post } from "@/models";

const profileGet = vi.fn();
const profilePosts = vi.fn();
const profileSaved = vi.fn();
const profileReels = vi.fn();
const profileReposts = vi.fn();
const profileTagged = vi.fn();
const profileFollowers = vi.fn();
const profileFollowing = vi.fn();
vi.mock("@/models/repositories/profiles-repo", () => ({
  profilesRepo: {
    get: (...a: unknown[]) => profileGet(...a),
    posts: (...a: unknown[]) => profilePosts(...a),
    saved: (...a: unknown[]) => profileSaved(...a),
    reels: (...a: unknown[]) => profileReels(...a),
    reposts: (...a: unknown[]) => profileReposts(...a),
    tagged: (...a: unknown[]) => profileTagged(...a),
    followers: (...a: unknown[]) => profileFollowers(...a),
    following: (...a: unknown[]) => profileFollowing(...a),
  },
}));

const shopGet = vi.fn();
vi.mock("@/models/repositories/shop-repo", () => ({
  shopRepo: { get: (...a: unknown[]) => shopGet(...a) },
}));

const postGet = vi.fn();
vi.mock("@/models/repositories/posts-repo", () => ({
  postsRepo: {
    get: (...a: unknown[]) => postGet(...a),
    follow: vi.fn(),
    unfollow: vi.fn(),
  },
}));

import { ApiError } from "@/lib/api";
import {
  postTile,
  reelTile,
  useFollowList,
  useHasShop,
  useProfileTiles,
  usePublicProfile,
} from "./use-public-profile";

function post(id: string, overrides: Partial<Post> = {}): Post {
  return {
    id,
    designer: {
      id: "des-1",
      username: "amara.designs",
      display_name: "Amara Designs",
      avatar_url: null,
      verified: true,
    },
    caption: `caption-${id}`,
    style_tags: [],
    base_price_cents: null,
    currency: "NGN",
    turnaround_days: 14,
    media: [],
    like_count: 3,
    comment_count: 1,
    liked: false,
    saved: true,
    created_at: new Date().toISOString(),
    ...overrides,
  } as Post;
}

beforeEach(() => {
  profileGet.mockReset();
  profilePosts.mockReset();
  profilePosts.mockResolvedValue({ items: [], next_cursor: null });
  profileSaved.mockReset();
  profileReels.mockReset();
  profileReposts.mockReset();
  profileFollowers.mockReset();
  profileFollowing.mockReset();
  postGet.mockReset();
});

const designerProfile = {
  kind: "designer",
  designer: { username: "amara.designs" },
  viewer_follows: false,
  viewer_is_self: false,
};

function reel(id: string, views = 1200) {
  return {
    id,
    kind: "reel",
    caption: `reel-${id}`,
    playback: { state: "ready", poster_url: `/p/${id}.jpg` },
    view_count: views,
    like_count: 5,
    comment_count: 2,
  } as never;
}

describe("usePublicProfile.syncPost", () => {
  it("re-syncs the grid tile and refreshes the self saved grid on modal close", async () => {
    profileGet.mockResolvedValue({
      kind: "designer",
      designer: { username: "amara.designs" },
      viewer_follows: true,
      viewer_is_self: true,
    });
    profilePosts.mockResolvedValue({ items: [post("p1")], next_cursor: null });
    profileSaved.mockResolvedValueOnce({
      items: [post("p1")],
      next_cursor: null,
    });
    // In the modal: liked + commented + UNSAVED.
    postGet.mockResolvedValue(
      post("p1", {
        liked: true,
        like_count: 4,
        comment_count: 2,
        saved: false,
      }),
    );

    const { result } = renderHook(() => usePublicProfile("amara.designs"));
    await waitFor(() => expect(result.current.loading).toBe(false));
    expect(result.current.saved).toHaveLength(1);

    await act(() => result.current.syncPost("p1"));
    expect(result.current.posts[0].like_count).toBe(4);
    expect(result.current.posts[0].comment_count).toBe(2);
    // the unsaved tile leaves the saved grid without a manual reload
    expect(result.current.saved).toHaveLength(0);
  });

  it("keeps the rendered tiles when the refetch fails", async () => {
    profileGet.mockResolvedValue({
      kind: "designer",
      designer: { username: "amara.designs" },
      viewer_follows: false,
      viewer_is_self: false,
    });
    profilePosts.mockResolvedValue({ items: [post("p1")], next_cursor: null });
    postGet.mockRejectedValue(new Error("offline"));

    const { result } = renderHook(() => usePublicProfile("amara.designs"));
    await waitFor(() => expect(result.current.loading).toBe(false));
    await act(() => result.current.syncPost("p1"));
    expect(result.current.posts[0].like_count).toBe(3);
    expect(profileSaved).not.toHaveBeenCalled(); // not self — saved untouched
  });
});

describe("usePublicProfile load states", () => {
  it("maps a 404 to not_found and any other failure to failed", async () => {
    profileGet.mockRejectedValueOnce(new ApiError("not_found", "no", 404));
    const { result: gone } = renderHook(() => usePublicProfile("ghost"));
    await waitFor(() => expect(gone.current.loading).toBe(false));
    expect(gone.current.error).toBe("not_found");

    profileGet.mockRejectedValueOnce(new Error("offline"));
    const { result: down } = renderHook(() =>
      usePublicProfile("amara.designs"),
    );
    await waitFor(() => expect(down.current.loading).toBe(false));
    expect(down.current.error).toBe("failed");
  });

  it("retry loads the profile again after a failure", async () => {
    profileGet.mockRejectedValueOnce(new Error("offline"));
    const { result } = renderHook(() => usePublicProfile("amara.designs"));
    await waitFor(() => expect(result.current.error).toBe("failed"));

    profileGet.mockResolvedValue(designerProfile);
    profilePosts.mockResolvedValue({ items: [post("p1")], next_cursor: null });
    act(() => result.current.retry());
    await waitFor(() => expect(result.current.profile).not.toBeNull());
    expect(result.current.error).toBeNull();
    expect(result.current.posts).toHaveLength(1);
  });

  it("a failed Looks list leaves the header and flags the Looks tab", async () => {
    profileGet.mockResolvedValue(designerProfile);
    profilePosts.mockRejectedValue(new Error("offline"));
    const { result } = renderHook(() => usePublicProfile("amara.designs"));
    await waitFor(() => expect(result.current.loading).toBe(false));
    expect(result.current.profile).not.toBeNull();
    expect(result.current.looksFailed).toBe(true);
  });
});

describe("tile mapping", () => {
  it("a post is its first picture, a carousel mark for several", () => {
    const media = (id: string) => ({
      id,
      post_id: "p1",
      url: `/m/${id}.jpg`,
      position: 0,
      alt_text: `alt-${id}`,
      width: 1,
      height: 1,
    });
    expect(postTile(post("p1", { media: [media("a")] }))).toMatchObject({
      kind: "post",
      src: "/m/a.jpg",
      alt: "alt-a",
      carousel: false,
    });
    expect(
      postTile(post("p2", { media: [media("a"), media("b")] }), true),
    ).toMatchObject({ carousel: true, reposted: true });
  });

  it("a Reel is its poster and view count", () => {
    expect(reelTile(reel("r1", 12400))).toMatchObject({
      kind: "reel",
      src: "/p/r1.jpg",
      views: 12400,
    });
  });
});

describe("useProfileTiles", () => {
  it("loads the Reels tab as view-count tiles", async () => {
    profileReels.mockResolvedValue({ items: [reel("r1")], next_cursor: null });
    const { result } = renderHook(() =>
      useProfileTiles("amara.designs", "reels", true),
    );
    expect(result.current.state.status).toBe("loading");
    await waitFor(() => expect(result.current.state.status).toBe("ready"));
    expect(result.current.state).toMatchObject({
      tiles: [{ kind: "reel", views: 1200 }],
    });
  });

  it("the Reposts tab mixes Reels and posts, each marked reposted", async () => {
    profileReposts.mockResolvedValue({
      items: [reel("r1"), post("p1")],
      next_cursor: null,
    });
    const { result } = renderHook(() =>
      useProfileTiles("amara.designs", "reposts", true),
    );
    await waitFor(() => expect(result.current.state.status).toBe("ready"));
    expect(result.current.state).toMatchObject({
      tiles: [
        { kind: "reel", reposted: true },
        { kind: "post", reposted: true },
      ],
    });
  });

  it("Tagged lists the looks the account is tagged in, posts only", async () => {
    profileTagged.mockResolvedValue({
      items: [post("p-tagged"), reel("r1")],
      next_cursor: null,
    });
    const { result } = renderHook(() =>
      useProfileTiles("amara.designs", "tagged", true),
    );
    await waitFor(() => expect(result.current.state.status).toBe("ready"));
    expect(profileTagged).toHaveBeenCalledWith("amara.designs");
    if (result.current.state.status !== "ready") throw new Error("not ready");
    expect(result.current.state.tiles.map((t) => t.id)).toEqual(["p-tagged"]);
    expect(profileReels).not.toHaveBeenCalled();
  });

  it("a failed tab errors on its own and retry loads it again", async () => {
    profileReels.mockRejectedValueOnce(new Error("offline"));
    const { result } = renderHook(() =>
      useProfileTiles("amara.designs", "reels", true),
    );
    await waitFor(() => expect(result.current.state.status).toBe("error"));

    profileReels.mockResolvedValue({ items: [reel("r1")], next_cursor: null });
    act(() => result.current.retry());
    expect(result.current.state.status).toBe("loading");
    await waitFor(() => expect(result.current.state.status).toBe("ready"));
  });

  it("fetches nothing for Looks or while disabled", () => {
    renderHook(() => useProfileTiles("amara.designs", "looks", true));
    renderHook(() => useProfileTiles("amara.designs", "reels", false));
    expect(profileReels).not.toHaveBeenCalled();
  });
});

describe("useFollowList", () => {
  const row = {
    username: "ada.eze",
    display_name: "Ada",
    avatar_url: null,
    verified: false,
    is_designer: true,
    meta: null,
    viewer_follows: false,
  };

  it("loads the list when it opens and not before", async () => {
    profileFollowers.mockResolvedValue({ items: [row], next_cursor: null });
    const { result, rerender } = renderHook(
      ({ open }) => useFollowList("amara.designs", "followers", open),
      { initialProps: { open: false } },
    );
    expect(profileFollowers).not.toHaveBeenCalled();
    rerender({ open: true });
    expect(result.current.loading).toBe(true);
    await waitFor(() => expect(result.current.loading).toBe(false));
    expect(result.current.rows).toEqual([row]);
  });

  it("a failed list reports failed and retry loads it again", async () => {
    profileFollowing.mockRejectedValueOnce(new Error("offline"));
    const { result } = renderHook(() =>
      useFollowList("amara.designs", "following", true),
    );
    await waitFor(() => expect(result.current.failed).toBe(true));

    profileFollowing.mockResolvedValue({ items: [row], next_cursor: null });
    act(() => result.current.retry());
    await waitFor(() => expect(result.current.rows).toHaveLength(1));
    expect(result.current.failed).toBe(false);
  });
});

describe("profile paging", () => {
  it("the Looks grid reads its next page with no duplicate and retries a failed one", async () => {
    profileGet.mockResolvedValue(designerProfile);
    profilePosts
      .mockResolvedValueOnce({
        items: [post("p1"), post("p2")],
        next_cursor: "c2",
      })
      .mockRejectedValueOnce(new Error("offline"))
      .mockResolvedValueOnce({
        items: [post("p2"), post("p3")],
        next_cursor: null,
      });
    const { result } = renderHook(() => usePublicProfile("amara.designs"));
    await waitFor(() => expect(result.current.loading).toBe(false));
    expect(result.current.looksMore.hasMore).toBe(true);

    act(() => result.current.looksMore.loadMore());
    await waitFor(() =>
      expect(result.current.looksMore.loadMoreFailed).toBe(true),
    );
    act(() => result.current.looksMore.loadMore());
    await waitFor(() => expect(result.current.posts).toHaveLength(3));
    expect(profilePosts).toHaveBeenLastCalledWith("amara.designs", "c2");
    expect(result.current.looksMore.hasMore).toBe(false);
  });

  it("the saved grid reads its next page", async () => {
    profileGet.mockResolvedValue({
      kind: "user",
      account: { username: "me" },
      viewer_is_self: true,
    });
    profileSaved
      .mockResolvedValueOnce({ items: [post("s1")], next_cursor: "c2" })
      .mockResolvedValueOnce({ items: [post("s2")], next_cursor: null });
    const { result } = renderHook(() => usePublicProfile("me", true));
    await waitFor(() => expect(result.current.loading).toBe(false));
    act(() => result.current.savedMore.loadMore());
    await waitFor(() => expect(result.current.saved).toHaveLength(2));
    expect(profileSaved).toHaveBeenLastCalledWith("c2");
  });

  it("a tab's tiles read their next page and Try Again re-reads the first", async () => {
    profileReels
      .mockResolvedValueOnce({ items: [reel("r1")], next_cursor: "c2" })
      .mockResolvedValueOnce({
        items: [reel("r1"), reel("r2")],
        next_cursor: null,
      });
    const { result } = renderHook(() =>
      useProfileTiles("amara.designs", "reels", true),
    );
    await waitFor(() => expect(result.current.state.status).toBe("ready"));
    expect(result.current.more.hasMore).toBe(true);
    act(() => result.current.more.loadMore());
    await waitFor(() => expect(result.current.more.hasMore).toBe(false));
    expect(profileReels).toHaveBeenLastCalledWith("amara.designs", "c2");
    if (result.current.state.status !== "ready") throw new Error("not ready");
    expect(result.current.state.tiles.map((t) => t.id)).toEqual(["r1", "r2"]);
  });

  it("the follow list reads its next page when the end scrolls in", async () => {
    const row = (username: string) => ({
      username,
      display_name: username,
      avatar_url: null,
      verified: false,
      is_designer: true,
      meta: null,
      viewer_follows: false,
    });
    profileFollowers
      .mockResolvedValueOnce({ items: [row("a")], next_cursor: "c2" })
      .mockResolvedValueOnce({
        items: [row("a"), row("b")],
        next_cursor: null,
      });
    const { result } = renderHook(() =>
      useFollowList("amara.designs", "followers", true),
    );
    await waitFor(() => expect(result.current.loading).toBe(false));
    act(() => result.current.more.loadMore());
    await waitFor(() => expect(result.current.rows).toHaveLength(2));
    expect(profileFollowers).toHaveBeenLastCalledWith("amara.designs", "c2");
  });
});

describe("useHasShop", () => {
  beforeEach(() => shopGet.mockReset());

  it("never asks for the shop of an account that is not a designer", () => {
    const { result } = renderHook(() => useHasShop("shopper.one", false));
    expect(shopGet).not.toHaveBeenCalled();
    expect(result.current).toBe(false);
  });

  it("asks a designer's profile for its connected shop", async () => {
    shopGet.mockResolvedValue({ connected: true, items: [] });
    const { result } = renderHook(() => useHasShop("amara.designs", true));
    await waitFor(() => expect(result.current).toBe(true));
    expect(shopGet).toHaveBeenCalledWith("amara.designs");
  });
});
