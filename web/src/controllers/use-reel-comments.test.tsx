// Deleting a comment: it and its replies leave at once, the post's count drops
// by as many, and a refusal puts them back.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { act, renderHook, waitFor } from "@testing-library/react";
import type { ReelComment } from "@/models/entities/reel";

const comments = vi.fn();
const deleteComment = vi.fn();
vi.mock("@/models/repositories/reels-repo", () => ({
  reelsRepo: {
    comments: (...a: unknown[]) => comments(...a),
    deleteComment: (...a: unknown[]) => deleteComment(...a),
  },
}));

import { useReelComments } from "./use-reel-comments";

function row(id: string, parent: string | null): ReelComment {
  return {
    id,
    post_id: "p1",
    parent_id: parent,
    author: { id: "a", username: "kiki", avatar_url: null },
    body: id,
    like_count: 0,
    liked: false,
    hidden_by_moderation: false,
    created_at: "2026-12-01T10:00:00Z",
  };
}

beforeEach(() => {
  vi.clearAllMocks();
  comments.mockResolvedValue({
    items: [row("c1", null), row("c2", "c1"), row("c3", null)],
    next_cursor: null,
  });
});

describe("useReelComments remove", () => {
  it("drops the comment with its replies and lowers the count by both", async () => {
    deleteComment.mockResolvedValue(undefined);
    const onCount = vi.fn();
    const { result } = renderHook(() => useReelComments("p1", null, onCount));
    await waitFor(() => expect(result.current.status).toBe("ready"));
    await act(() => result.current.remove("c1"));
    expect(deleteComment).toHaveBeenCalledWith("c1");
    expect(result.current.threads.map((t) => t.comment.id)).toEqual(["c3"]);
    expect(onCount).toHaveBeenCalledWith("p1", -2);
  });

  it("puts the comment back when the delete is refused", async () => {
    deleteComment.mockRejectedValue(new Error("403"));
    const onCount = vi.fn();
    const { result } = renderHook(() => useReelComments("p1", null, onCount));
    await waitFor(() => expect(result.current.status).toBe("ready"));
    let ok = true;
    await act(async () => {
      ok = await result.current.remove("c3");
    });
    expect(ok).toBe(false);
    expect(result.current.threads.map((t) => t.comment.id)).toContain("c3");
    expect(onCount).toHaveBeenLastCalledWith("p1", 1);
  });
});
