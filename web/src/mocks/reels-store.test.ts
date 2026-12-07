// Reels mock: the §2.7 surface the web talks to in TEST_MODE.
import { beforeEach, describe, expect, it } from "vitest";
import { MockApiError } from "./http";
import { getReelsStore, isReelId, resetReelsStore } from "./reels-store";

beforeEach(() => {
  resetReelsStore();
});

describe("reels mock store", () => {
  it("recognises Reel ids by prefix", () => {
    expect(isReelId("reel-ankara-suit")).toBe(true);
    expect(isReelId("post-1")).toBe(false);
  });

  it("pages For You with a cursor and prices in their own currency", () => {
    const first = getReelsStore().list("reels", null, 2);
    expect(first.items).toHaveLength(2);
    expect(first.next_cursor).not.toBeNull();
    const second = getReelsStore().list("reels", first.next_cursor, 2);
    expect(second.items[0].id).not.toBe(first.items[0].id);
    const currencies = new Set(
      getReelsStore()
        .list("reels", null, 10)
        .items.map((r) => r.price?.currency),
    );
    expect(currencies.size).toBeGreaterThan(1);
  });

  it("Following lists only followed designers and follows move Reels in and out", () => {
    const store = getReelsStore();
    const before = store
      .list("following", null, 10)
      .items.map((r) => r.designer.username);
    expect(before).not.toContain("atelier.zainab");
    store.setFollow("atelier.zainab", true);
    const after = store
      .list("following", null, 10)
      .items.map((r) => r.designer.username);
    expect(after).toContain("atelier.zainab");
  });

  it("like is an idempotent toggle that moves the count once", () => {
    const store = getReelsStore();
    const base = store.list("reels", null, 1).items[0];
    store.setEngagement(base.id, "like", true);
    store.setEngagement(base.id, "like", true);
    expect(store.list("reels", null, 1).items[0].like_count).toBe(
      base.like_count + 1,
    );
    store.setEngagement(base.id, "like", false);
    expect(store.list("reels", null, 1).items[0].like_count).toBe(
      base.like_count,
    );
  });

  it("save is an idempotent toggle that moves save_count once", () => {
    const store = getReelsStore();
    const base = store.list("reels", null, 1).items[0];
    expect(base.save_count).toBeGreaterThan(0);
    store.setEngagement(base.id, "save", true);
    store.setEngagement(base.id, "save", true);
    expect(store.list("reels", null, 1).items[0].save_count).toBe(
      (base.save_count ?? 0) + 1,
    );
    store.setEngagement(base.id, "save", false);
    store.setEngagement(base.id, "save", false);
    expect(store.list("reels", null, 1).items[0].save_count).toBe(
      base.save_count,
    );
  });

  it("repost answers {reposted, repost_count} and is idempotent", () => {
    const store = getReelsStore();
    const base = store.list("reels", null, 1).items[0];
    expect(store.setRepost(base.id, true)).toEqual({
      reposted: true,
      repost_count: base.repost_count + 1,
    });
    expect(store.setRepost(base.id, true).repost_count).toBe(
      base.repost_count + 1,
    );
    expect(store.setRepost(base.id, false)).toEqual({
      reposted: false,
      repost_count: base.repost_count,
    });
  });

  it("comments keep a reply under its parent and count one more", () => {
    const store = getReelsStore();
    const id = "reel-ankara-suit";
    const before = store.list("reels", null, 1).items[0].comment_count;
    const reply = store.addComment(
      id,
      { id: "acc", username: "kiki.adeyemi", avatar_url: null },
      "  Gorgeous  ",
      "rc-1",
    );
    expect(reply.parent_id).toBe("rc-1");
    expect(reply.body).toBe("Gorgeous");
    expect(store.commentsFor(id).at(-1)?.id).toBe(reply.id);
    expect(store.list("reels", null, 1).items[0].comment_count).toBe(
      before + 1,
    );
  });

  it("rejects an empty or over-long comment and unknown ids", () => {
    const store = getReelsStore();
    const me = { id: "a", username: "u", avatar_url: null };
    expect(() => store.addComment("reel-ankara-suit", me, "  ", null)).toThrow(
      MockApiError,
    );
    expect(() =>
      store.addComment("reel-ankara-suit", me, "x".repeat(501), null),
    ).toThrow(MockApiError);
    expect(() => store.setRepost("reel-nope", true)).toThrow(MockApiError);
    expect(() => store.setFollow("nobody", true)).toThrow(MockApiError);
  });

  it("comment likes toggle once and share counts one", () => {
    const store = getReelsStore();
    const before = store.commentsFor("reel-ankara-suit")[0].like_count;
    expect(store.setCommentLike("rc-1", true).like_count).toBe(before + 1);
    expect(store.setCommentLike("rc-1", true).like_count).toBe(before + 1);
    expect(store.share("reel-ankara-suit").share_count).toBe(472);
  });

  it("a qualifying view (3 s or half the clip) counts, a short one does not", () => {
    const store = getReelsStore();
    const base = store.list("reels", null, 1).items[0];
    store.recordViews([{ post_id: base.id, watched_ms: 500 }]);
    expect(store.list("reels", null, 1).items[0].view_count).toBe(
      base.view_count,
    );
    store.recordViews([{ post_id: base.id, watched_ms: 3500 }]);
    expect(store.list("reels", null, 1).items[0].view_count).toBe(
      base.view_count + 1,
    );
  });

  it("reset restores the seed", () => {
    getReelsStore().setRepost("reel-ankara-suit", true);
    resetReelsStore();
    expect(getReelsStore().list("reels", null, 1).items[0].reposted).toBe(
      false,
    );
  });
});
