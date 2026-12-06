// Post comments in the mock store: replies stored under their top-level
// comment, per-viewer comment likes (idempotent), post shares, and the live
// board the Discover rail reads.
import { beforeEach, describe, expect, it } from "vitest";
import { MockApiError } from "./http";
import { liveBoard } from "./live-board";
import { resetStore, type MockStore } from "./store";

const POST = "post-ankara-gown";
let store: MockStore;

beforeEach(() => {
  store = resetStore();
});

describe("replies", () => {
  it("serves parent_id on every comment, null for a top-level one", () => {
    const rows = store.commentsFor(POST, "kiki.adeyemi");
    expect(rows.find((c) => c.id === "cmt-3")?.parent_id).toBeNull();
    expect(rows.find((c) => c.id === "cmt-3r")?.parent_id).toBe("cmt-3");
  });

  it("a reply to a reply is stored under the top-level comment", () => {
    const reply = store.addComment(POST, "kiki.adeyemi", "yes", "cmt-3r");
    expect(reply.parent_id).toBe("cmt-3");
    const count = store.commentsFor(POST).length;
    expect(count).toBeGreaterThanOrEqual(6);
  });

  it("a parent from another post is not found", () => {
    expect(() =>
      store.addComment("post-asooke-set", "kiki.adeyemi", "hi", "cmt-3"),
    ).toThrow(MockApiError);
  });
});

describe("comment likes", () => {
  it("is idempotent, per viewer, and answers the comment as the viewer sees it", () => {
    const before = store
      .commentsFor(POST, "kiki.adeyemi")
      .find((c) => c.id === "cmt-3")!;
    const liked = store.setCommentLike("cmt-3", "kiki.adeyemi", true);
    expect(liked.liked).toBe(true);
    expect(liked.like_count).toBe(before.like_count + 1);
    expect(store.setCommentLike("cmt-3", "kiki.adeyemi", true).like_count).toBe(
      before.like_count + 1,
    );
    const mine = store
      .commentsFor(POST, "kiki.adeyemi")
      .find((c) => c.id === "cmt-3")!;
    const theirs = store
      .commentsFor(POST, "amara.designs")
      .find((c) => c.id === "cmt-3")!;
    expect(mine.liked).toBe(true);
    expect(theirs.liked).toBe(false);
    expect(
      store.setCommentLike("cmt-3", "kiki.adeyemi", false).like_count,
    ).toBe(before.like_count);
  });

  it("an unknown comment is not found", () => {
    expect(() => store.setCommentLike("nope", "kiki.adeyemi", true)).toThrow(
      MockApiError,
    );
  });
});

describe("shares and the live board", () => {
  it("counts every share and answers the total", () => {
    const first = store.sharePost(POST).share_count;
    expect(store.sharePost(POST).share_count).toBe(first + 1);
  });

  it("the board has a live stream, a scheduled one and a replay", () => {
    const board = liveBoard(new Date("2026-12-06T10:00:00Z"));
    expect(board.now[0]).toMatchObject({ status: "live", viewers: 1200 });
    expect(board.upcoming[0]).toMatchObject({ status: "scheduled" });
    expect(board.upcoming[0].scheduled_at).toBeTruthy();
    expect(board.replays[0].kind).toBe("replay");
  });
});
