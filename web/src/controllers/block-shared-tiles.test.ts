// The post-block step on a look shared in a chat and on a profile's Reels and
// Reposts tabs: a block or unblock reads them again, so the blocked person's
// content leaves at once and comes back after Unblock.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { act, renderHook, waitFor } from "@testing-library/react";
import type { Post, Reel } from "@/models";

const get = vi.fn();
const reposts = vi.fn();
const reels = vi.fn();

vi.mock("@/models/repositories/posts-repo", () => ({
  postsRepo: { get: (id: string) => get(id) },
}));
vi.mock("@/models/repositories/profiles-repo", () => ({
  profilesRepo: {
    reposts: (u: string) => reposts(u),
    reels: (u: string) => reels(u),
  },
}));

import { announceBlockChange } from "./block-events";
import { useProfileTiles } from "./use-public-profile";
import { useSharedPost } from "./use-shared-post";

const BLOCKED = "kente.house";
const server = { blocked: new Set<string>() };

function look(id: string, designer: string): Post {
  return {
    id,
    caption: id,
    media: [{ url: `/demo/${id}.jpg`, alt_text: id }],
    like_count: 0,
    comment_count: 0,
    designer: { username: designer },
  } as unknown as Post;
}

function reel(id: string, designer: string): Reel {
  return {
    id,
    kind: "reel",
    caption: id,
    playback: { poster_url: null },
    view_count: 0,
    like_count: 0,
    comment_count: 0,
    designer: { username: designer },
  } as unknown as Reel;
}

const hidden = (designer: string) => server.blocked.has(designer);

beforeEach(() => {
  server.blocked.clear();
  get.mockImplementation(async (id: string) => {
    const designer = id === "theirs" ? BLOCKED : "adire.lab";
    if (hidden(designer)) throw new Error("not found");
    return look(id, designer);
  });
  reposts.mockImplementation(async () => ({
    items: [look("p1", BLOCKED), look("p2", "adire.lab")].filter(
      (p) => !hidden(p.designer.username),
    ),
    next_cursor: null,
  }));
  reels.mockImplementation(async () => ({
    items: [reel("r1", BLOCKED), reel("r2", "adire.lab")].filter(
      (r) => !hidden((r as unknown as Post).designer.username),
    ),
    next_cursor: null,
  }));
});

async function block(username: string, blocked: boolean) {
  if (blocked) server.blocked.add(username);
  else server.blocked.delete(username);
  await act(async () => announceBlockChange({ username, blocked }));
}

describe("content that re-reads on a block", () => {
  it("a look shared in a chat leaves once its designer is blocked, and comes back after Unblock", async () => {
    const { result } = renderHook(() => useSharedPost("theirs"));
    await waitFor(() => expect(result.current.post?.id).toBe("theirs"));

    await block(BLOCKED, true);
    await waitFor(() => expect(result.current.loading).toBe(false));
    expect(result.current.post).toBeNull();

    await block(BLOCKED, false);
    await waitFor(() => expect(result.current.post?.id).toBe("theirs"));
  });

  it("a profile's Reposts and Reels tabs drop the blocked designer's tiles", async () => {
    const tiles = (tab: "reposts" | "reels") =>
      renderHook(() => useProfileTiles("ada.okafor", tab, true));
    const ids = (r: ReturnType<typeof tiles>) => {
      const s = r.result.current.state;
      return s.status === "ready" ? s.tiles.map((t) => t.id) : null;
    };
    const reposted = tiles("reposts");
    const own = tiles("reels");
    await waitFor(() => expect(ids(reposted)).toEqual(["p1", "p2"]));
    await waitFor(() => expect(ids(own)).toEqual(["r1", "r2"]));

    await block(BLOCKED, true);
    await waitFor(() => expect(ids(reposted)).toEqual(["p2"]));
    await waitFor(() => expect(ids(own)).toEqual(["r2"]));

    await block(BLOCKED, false);
    await waitFor(() => expect(ids(reposted)).toEqual(["p1", "p2"]));
  });
});
