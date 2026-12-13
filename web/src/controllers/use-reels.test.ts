// Reels controller: list per tab, optimistic like, save, repost and follow
// with rollback (MI-18), batched views, preloading and tab reset.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { act, renderHook, waitFor } from "@testing-library/react";
import type { Reel } from "@/models/entities/reel";

const list = vi.fn();
const like = vi.fn();
const unlike = vi.fn();
const save = vi.fn();
const unsave = vi.fn();
const repost = vi.fn();
const unrepost = vi.fn();
const share = vi.fn();
const follow = vi.fn();
const unfollow = vi.fn();
const views = vi.fn();
vi.mock("@/models/repositories/reels-repo", () => ({
  reelsRepo: {
    list: (...a: unknown[]) => list(...a),
    like: (...a: unknown[]) => like(...a),
    unlike: (...a: unknown[]) => unlike(...a),
    save: (...a: unknown[]) => save(...a),
    unsave: (...a: unknown[]) => unsave(...a),
    repost: (...a: unknown[]) => repost(...a),
    unrepost: (...a: unknown[]) => unrepost(...a),
    share: (...a: unknown[]) => share(...a),
    follow: (...a: unknown[]) => follow(...a),
    unfollow: (...a: unknown[]) => unfollow(...a),
    views: (...a: unknown[]) => views(...a),
  },
}));

import { useReels } from "./use-reels";

function reel(id: string, overrides: Partial<Reel> = {}): Reel {
  return {
    id,
    kind: "reel",
    designer: {
      id: "d1",
      username: "atelier.zainab",
      display_name: "Atelier Zainab",
      avatar_url: null,
      viewer_follows: false,
    },
    caption: id,
    duration_ms: 20_000,
    playback: { state: "ready" },
    like_count: 10,
    comment_count: 2,
    repost_count: 3,
    view_count: 100,
    liked: false,
    saved: false,
    reposted: false,
    created_at: "2026-12-06T00:00:00Z",
    ...overrides,
  };
}

const page = (ids: string[], next: string | null = null) => ({
  items: ids.map((id) => reel(id)),
  next_cursor: next,
});

beforeEach(() => {
  for (const fn of [
    list,
    like,
    unlike,
    save,
    unsave,
    repost,
    unrepost,
    share,
    follow,
    unfollow,
    views,
  ]) {
    fn.mockReset();
  }
  like.mockResolvedValue(undefined);
  unlike.mockResolvedValue(undefined);
  save.mockResolvedValue(undefined);
  unsave.mockResolvedValue(undefined);
  follow.mockResolvedValue(undefined);
  unfollow.mockResolvedValue(undefined);
  views.mockResolvedValue(undefined);
});

describe("useReels", () => {
  it("loads the For You list and starts on the first Reel", async () => {
    list.mockResolvedValue(page(["a", "b", "c", "d"]));
    const { result } = renderHook(() => useReels("reels"));
    expect(result.current.loading).toBe(true);
    await waitFor(() => expect(result.current.loading).toBe(false));
    expect(list).toHaveBeenCalledWith("reels", null, 6);
    expect(result.current.current?.id).toBe("a");
    expect(result.current.error).toBe(false);
  });

  it("an empty list is not an error", async () => {
    list.mockResolvedValue(page([]));
    const { result } = renderHook(() => useReels("following"));
    await waitFor(() => expect(result.current.loading).toBe(false));
    expect(result.current.current).toBeNull();
    expect(result.current.error).toBe(false);
  });

  it("a failed list reports the error and retry loads again", async () => {
    list.mockRejectedValueOnce(new Error("x"));
    list.mockResolvedValueOnce(page(["a", "b", "c", "d"]));
    const { result } = renderHook(() => useReels("reels"));
    await waitFor(() => expect(result.current.error).toBe(true));
    act(() => result.current.retry());
    await waitFor(() => expect(result.current.current?.id).toBe("a"));
    expect(result.current.error).toBe(false);
  });

  it("go moves within bounds only", async () => {
    list.mockResolvedValue(page(["a", "b", "c", "d"]));
    const { result } = renderHook(() => useReels("reels"));
    await waitFor(() => expect(result.current.loading).toBe(false));
    act(() => result.current.go(-1));
    expect(result.current.index).toBe(0);
    act(() => result.current.go(1));
    expect(result.current.current?.id).toBe("b");
    act(() => result.current.setIndex(99));
    expect(result.current.current?.id).toBe("d");
  });

  it("preloads the next page two Reels from the end", async () => {
    list.mockResolvedValueOnce(page(["a", "b", "c", "d"], "n1"));
    list.mockResolvedValueOnce(page(["e", "f"], null));
    const { result } = renderHook(() => useReels("reels"));
    await waitFor(() => expect(result.current.loading).toBe(false));
    expect(list).toHaveBeenCalledTimes(1);
    act(() => result.current.setIndex(2));
    await waitFor(() => expect(result.current.reels).toHaveLength(6));
    expect(list).toHaveBeenLastCalledWith("reels", "n1", 6);
  });

  it("a new tab starts from loading and loads that tab", async () => {
    list.mockResolvedValue(page(["a", "b", "c", "d"]));
    const { result, rerender } = renderHook(({ tab }) => useReels(tab), {
      initialProps: { tab: "reels" as "reels" | "following" },
    });
    await waitFor(() => expect(result.current.loading).toBe(false));
    list.mockResolvedValue(page(["z"]));
    rerender({ tab: "following" });
    expect(result.current.loading).toBe(true);
    await waitFor(() => expect(result.current.current?.id).toBe("z"));
    expect(list).toHaveBeenLastCalledWith("following", null, 6);
  });

  it("like flips at once and keeps the count in step", async () => {
    list.mockResolvedValue(page(["a", "b", "c", "d"]));
    const { result } = renderHook(() => useReels("reels"));
    await waitFor(() => expect(result.current.loading).toBe(false));
    act(() => result.current.toggleLike("a"));
    expect(result.current.current?.liked).toBe(true);
    expect(result.current.current?.like_count).toBe(11);
    expect(like).toHaveBeenCalledWith("a");
    act(() => result.current.toggleLike("a"));
    expect(result.current.current?.liked).toBe(false);
    expect(result.current.current?.like_count).toBe(10);
    await waitFor(() => expect(unlike).toHaveBeenCalledWith("a"));
  });

  it("a failed like rolls back and raises a notice that retries", async () => {
    list.mockResolvedValue(page(["a", "b", "c", "d"]));
    like.mockRejectedValueOnce(new Error("x"));
    const onNotice = vi.fn();
    const { result } = renderHook(() => useReels("reels", { onNotice }));
    await waitFor(() => expect(result.current.loading).toBe(false));
    act(() => result.current.toggleLike("a"));
    await waitFor(() => expect(onNotice).toHaveBeenCalled());
    expect(result.current.current?.liked).toBe(false);
    expect(result.current.current?.like_count).toBe(10);
    const notice = onNotice.mock.calls[0][0];
    expect(notice).toMatchObject({
      kind: "error",
      message: "Couldn’t like this Reel",
    });
    act(() => notice.retry());
    await waitFor(() => expect(result.current.current?.liked).toBe(true));
  });

  it("save toggles and rolls back on failure", async () => {
    list.mockResolvedValue(page(["a", "b", "c", "d"]));
    save.mockRejectedValueOnce(new Error("x"));
    const { result } = renderHook(() => useReels("reels"));
    await waitFor(() => expect(result.current.loading).toBe(false));
    act(() => result.current.toggleSave("a"));
    expect(result.current.current?.saved).toBe(true);
    await waitFor(() => expect(result.current.current?.saved).toBe(false));
  });

  it("save moves save_count at once and puts it back on failure", async () => {
    list.mockResolvedValue(page(["a", "b", "c", "d"]));
    save.mockRejectedValueOnce(new Error("x"));
    const { result } = renderHook(() => useReels("reels"));
    await waitFor(() => expect(result.current.loading).toBe(false));
    const before = result.current.current?.save_count ?? 0;
    act(() => result.current.toggleSave("a"));
    expect(result.current.current?.save_count).toBe(before + 1);
    await waitFor(() =>
      expect(result.current.current?.save_count).toBe(before),
    );
    act(() => result.current.toggleSave("a"));
    await waitFor(() => expect(result.current.current?.saved).toBe(true));
    expect(result.current.current?.save_count).toBe(before + 1);
  });

  it("repost fills at once, takes the server count and offers Undo", async () => {
    list.mockResolvedValue(page(["a", "b", "c", "d"]));
    repost.mockResolvedValue({ reposted: true, repost_count: 4 });
    unrepost.mockResolvedValue({ reposted: false, repost_count: 3 });
    const onNotice = vi.fn();
    const { result } = renderHook(() => useReels("reels", { onNotice }));
    await waitFor(() => expect(result.current.loading).toBe(false));
    act(() => result.current.toggleRepost("a"));
    expect(result.current.current?.reposted).toBe(true);
    await waitFor(() => expect(onNotice).toHaveBeenCalled());
    expect(onNotice.mock.calls[0][0]).toMatchObject({
      kind: "success",
      message: "Reposted to your profile",
    });
    expect(result.current.current?.repost_count).toBe(4);
    act(() => onNotice.mock.calls[0][0].undo());
    await waitFor(() => expect(result.current.current?.reposted).toBe(false));
    expect(unrepost).toHaveBeenCalledWith("a");
    expect(result.current.current?.repost_count).toBe(3);
  });

  it("a failed repost rolls back with Couldn’t repost and Try Again", async () => {
    list.mockResolvedValue(page(["a", "b", "c", "d"]));
    repost.mockRejectedValue(new Error("x"));
    const onNotice = vi.fn();
    const { result } = renderHook(() => useReels("reels", { onNotice }));
    await waitFor(() => expect(result.current.loading).toBe(false));
    act(() => result.current.toggleRepost("a"));
    await waitFor(() => expect(onNotice).toHaveBeenCalled());
    expect(onNotice.mock.calls[0][0]).toMatchObject({
      kind: "error",
      message: "Couldn’t repost",
    });
    expect(result.current.current?.reposted).toBe(false);
    expect(result.current.current?.repost_count).toBe(3);
  });

  it("follow updates every Reel by that designer", async () => {
    list.mockResolvedValue(page(["a", "b", "c", "d"]));
    const { result } = renderHook(() => useReels("reels"));
    await waitFor(() => expect(result.current.loading).toBe(false));
    act(() => result.current.toggleFollow("atelier.zainab"));
    expect(result.current.reels.every((r) => r.designer.viewer_follows)).toBe(
      true,
    );
    expect(follow).toHaveBeenCalledWith("atelier.zainab");
    act(() => result.current.toggleFollow("atelier.zainab"));
    await waitFor(() =>
      expect(unfollow).toHaveBeenCalledWith("atelier.zainab"),
    );
  });

  it("share stores the new share count", async () => {
    list.mockResolvedValue(page(["a", "b", "c", "d"]));
    share.mockResolvedValue({ share_count: 12 });
    const { result } = renderHook(() => useReels("reels"));
    await waitFor(() => expect(result.current.loading).toBe(false));
    act(() => result.current.share("a"));
    await waitFor(() => expect(result.current.current?.share_count).toBe(12));
  });

  it("sends watched time as one batch when the Reel changes", async () => {
    list.mockResolvedValue(page(["a", "b", "c", "d"]));
    const { result } = renderHook(() => useReels("reels"));
    await waitFor(() => expect(result.current.loading).toBe(false));
    act(() => result.current.recordWatched("a", 4_000));
    act(() => result.current.recordWatched("a", 2_000));
    act(() => result.current.go(1));
    expect(views).toHaveBeenCalledWith([{ post_id: "a", watched_ms: 4000 }]);
  });

  it("flushes pending views when it unmounts", async () => {
    list.mockResolvedValue(page(["a", "b", "c", "d"]));
    const { result, unmount } = renderHook(() => useReels("reels"));
    await waitFor(() => expect(result.current.loading).toBe(false));
    act(() => result.current.recordWatched("a", 5_000));
    unmount();
    expect(views).toHaveBeenCalledWith([{ post_id: "a", watched_ms: 5000 }]);
  });

  it("bumpComments follows the thread", async () => {
    list.mockResolvedValue(page(["a", "b", "c", "d"]));
    const { result } = renderHook(() => useReels("reels"));
    await waitFor(() => expect(result.current.loading).toBe(false));
    act(() => result.current.bumpComments("a", 1));
    expect(result.current.current?.comment_count).toBe(3);
  });
});
