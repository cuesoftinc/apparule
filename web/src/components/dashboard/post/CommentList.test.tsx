// A comment's own controls: Delete for its author and the post's designer, no
// count on an unliked comment, and body text that is not tinted for the author.
import { describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { ReelComment } from "@/models/entities/reel";
import { CommentList } from "./CommentList";

function comment(id: string, username: string, body: string): ReelComment {
  return {
    id,
    post_id: "p1",
    parent_id: null,
    author: { id: username, username, avatar_url: null },
    body,
    like_count: 0,
    liked: false,
    hidden_by_moderation: false,
    created_at: new Date().toISOString(),
  };
}

function show(viewer: string, onDelete = vi.fn()) {
  render(
    <CommentList
      status="ready"
      threads={[
        { comment: comment("c1", "kiki", "lovely"), replies: [] },
        {
          comment: comment("c2", "amara", "@kiki we ship in 4 days"),
          replies: [],
        },
      ]}
      empty={false}
      posting={new Set()}
      designerUsername="amara"
      viewerUsername={viewer}
      hasMore={false}
      onLike={() => undefined}
      onReply={() => undefined}
      onDelete={onDelete}
      onRetry={() => undefined}
      onLoadMore={() => undefined}
    />,
  );
  return onDelete;
}

describe("CommentList", () => {
  it("offers Delete on the viewer's own comment only, and deletes it", async () => {
    const onDelete = show("kiki");
    const buttons = screen.getAllByRole("button", { name: /^Delete/ });
    expect(buttons).toHaveLength(1);
    await userEvent.click(buttons[0]!);
    expect(onDelete).toHaveBeenCalledWith("c1");
  });

  it("offers the post's designer Delete on every comment", () => {
    show("amara");
    expect(screen.getAllByRole("button", { name: /^Delete/ })).toHaveLength(2);
  });

  it("shows no like count on a comment nobody liked, and no tint on the author's text", () => {
    show("kiki");
    expect(screen.queryByText("0")).toBeNull();
    expect(screen.getByText(/we ship in 4 days/).closest("p")).toHaveClass(
      "text-text",
    );
  });
});
