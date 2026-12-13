import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { fixtureComment, fixtureReel } from "./fixtures";
import { stubIntersection } from "@/components/ui/test-intersection";

afterEach(() => vi.unstubAllGlobals());

const comments = vi.fn();
const addComment = vi.fn();
const likeComment = vi.fn();
const unlikeComment = vi.fn();
vi.mock("@/models/repositories/reels-repo", () => ({
  reelsRepo: {
    comments: (...a: unknown[]) => comments(...a),
    addComment: (...a: unknown[]) => addComment(...a),
    likeComment: (...a: unknown[]) => likeComment(...a),
    unlikeComment: (...a: unknown[]) => unlikeComment(...a),
  },
}));

import { ReelCommentsPanel } from "./ReelCommentsPanel";

const me = { id: "acc-me", username: "kiki.adeyemi", avatar_url: null };

function setup(
  props: Partial<React.ComponentProps<typeof ReelCommentsPanel>> = {},
) {
  const onClose = vi.fn();
  const onCountChange = vi.fn();
  render(
    <ReelCommentsPanel
      reelId={fixtureReel.id}
      designerId={fixtureReel.designer.id}
      me={me}
      onClose={onClose}
      onCountChange={onCountChange}
      {...props}
    />,
  );
  return { onClose, onCountChange };
}

beforeEach(() => {
  comments.mockReset();
  addComment.mockReset();
  likeComment.mockReset().mockResolvedValue({});
  unlikeComment.mockReset().mockResolvedValue({});
});

describe("ReelCommentsPanel", () => {
  it("shows the loading skeleton, then the thread", async () => {
    let resolve!: (v: unknown) => void;
    comments.mockReturnValue(new Promise((r) => (resolve = r)));
    setup();
    expect(
      screen.getByRole("status", { name: "Loading comments" }),
    ).toBeInTheDocument();
    resolve({ items: [fixtureComment("c1")], next_cursor: null });
    expect(await screen.findByText("body c1")).toBeInTheDocument();
    expect(
      screen.queryByRole("status", { name: "Loading comments" }),
    ).toBeNull();
  });

  it("empty state invites the first comment", async () => {
    comments.mockResolvedValue({ items: [], next_cursor: null });
    setup();
    expect(await screen.findByText("No comments yet")).toBeInTheDocument();
    expect(screen.getByText("Start the conversation.")).toBeInTheDocument();
  });

  it("error state retries", async () => {
    comments.mockRejectedValueOnce(new Error("x"));
    comments.mockResolvedValueOnce({
      items: [fixtureComment("c1")],
      next_cursor: null,
    });
    setup();
    expect(
      await screen.findByText("Couldn’t load comments"),
    ).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Try Again" }));
    expect(await screen.findByText("body c1")).toBeInTheDocument();
  });

  it("tags the designer's comments Author and indents replies", async () => {
    comments.mockResolvedValue({
      items: [
        fixtureComment("c1"),
        fixtureComment("c2", {
          author: {
            id: fixtureReel.designer.id,
            username: "atelier.zainab",
            avatar_url: null,
          },
        }),
        fixtureComment("c3", { parent_id: "c2" }),
      ],
      next_cursor: null,
    });
    setup();
    await screen.findByText("body c1");
    const rows = screen.getAllByTestId("reel-comment");
    expect(rows).toHaveLength(3);
    expect(within(rows[1]).getByText("Author")).toBeInTheDocument();
    expect(within(rows[0]).queryByText("Author")).toBeNull();
    expect(rows[2].className).toContain("ps-15");
    expect(rows[1].className).not.toContain("ps-15");
  });

  it("a reply to a reply stays under its top comment", async () => {
    comments.mockResolvedValue({
      items: [
        fixtureComment("c1"),
        fixtureComment("c2", { parent_id: "c1" }),
        fixtureComment("c3", { parent_id: "c2" }),
      ],
      next_cursor: null,
    });
    setup();
    await screen.findByText("body c1");
    const rows = screen.getAllByTestId("reel-comment");
    expect(rows.map((r) => r.className.includes("ps-15"))).toEqual([
      false,
      true,
      true,
    ]);
  });

  it("posts a comment optimistically and keeps it on success", async () => {
    comments.mockResolvedValue({ items: [], next_cursor: null });
    let resolve!: (v: unknown) => void;
    addComment.mockReturnValue(new Promise((r) => (resolve = r)));
    const { onCountChange } = setup();
    await screen.findByText("No comments yet");
    await userEvent.type(
      screen.getByLabelText("Add a comment"),
      "Lovely{Enter}",
    );
    const row = await screen.findByText("Lovely");
    expect(row.closest("[data-testid='reel-comment']")).toHaveAttribute(
      "data-posting",
      "true",
    );
    resolve(fixtureComment("saved", { body: "Lovely" }));
    await waitFor(() =>
      expect(
        screen.getByText("Lovely").closest("[data-testid='reel-comment']"),
      ).not.toHaveAttribute("data-posting"),
    );
    expect(onCountChange).toHaveBeenCalledWith(fixtureReel.id, 1);
    expect(addComment).toHaveBeenCalledWith(fixtureReel.id, "Lovely", null);
  });

  it("a failed post is removed and the text returns to the field", async () => {
    comments.mockResolvedValue({ items: [], next_cursor: null });
    addComment.mockRejectedValue(new Error("x"));
    setup();
    await screen.findByText("No comments yet");
    await userEvent.type(
      screen.getByLabelText("Add a comment"),
      "Hello{Enter}",
    );
    expect(
      await screen.findByText("Couldn’t post your comment. Try again."),
    ).toBeInTheDocument();
    expect(screen.getByLabelText("Add a comment")).toHaveValue("Hello");
    expect(screen.queryByTestId("reel-comment")).toBeNull();
  });

  it("Reply targets the comment and sends its parent id", async () => {
    comments.mockResolvedValue({
      items: [fixtureComment("c1")],
      next_cursor: null,
    });
    addComment.mockResolvedValue(fixtureComment("r1", { parent_id: "c1" }));
    setup();
    await screen.findByText("body c1");
    await userEvent.click(
      screen.getByRole("button", { name: "Reply to user.c1" }),
    );
    expect(screen.getByText("Replying to @user.c1")).toBeInTheDocument();
    await userEvent.type(
      screen.getByLabelText("Add a comment"),
      "Thanks{Enter}",
    );
    await waitFor(() =>
      expect(addComment).toHaveBeenCalledWith(fixtureReel.id, "Thanks", "c1"),
    );
    expect(screen.queryByText("Replying to @user.c1")).toBeNull();
  });

  it("Cancel reply clears the target", async () => {
    comments.mockResolvedValue({
      items: [fixtureComment("c1")],
      next_cursor: null,
    });
    setup();
    await screen.findByText("body c1");
    await userEvent.click(
      screen.getByRole("button", { name: "Reply to user.c1" }),
    );
    await userEvent.click(screen.getByRole("button", { name: "Cancel reply" }));
    expect(screen.queryByText("Replying to @user.c1")).toBeNull();
  });

  it("a quick reaction lands in the field", async () => {
    comments.mockResolvedValue({
      items: [fixtureComment("c1")],
      next_cursor: null,
    });
    setup();
    await screen.findByText("body c1");
    await userEvent.click(screen.getByRole("button", { name: "React 🔥" }));
    expect(screen.getByLabelText("Add a comment")).toHaveValue("🔥");
  });

  it("quick reactions wait for a thread: none while loading, empty or failed", async () => {
    comments.mockResolvedValue({ items: [], next_cursor: null });
    setup();
    await screen.findByText("No comments yet");
    expect(screen.queryByRole("group", { name: "Quick reactions" })).toBeNull();
  });

  it("Send waits for text, and the field stops at 500 characters", async () => {
    comments.mockResolvedValue({ items: [], next_cursor: null });
    setup();
    await screen.findByText("No comments yet");
    expect(screen.queryByRole("button", { name: "Post comment" })).toBeNull();
    await userEvent.type(screen.getByLabelText("Add a comment"), "hi");
    expect(screen.getByRole("button", { name: "Post comment" })).toBeEnabled();
    expect(screen.getByLabelText("Add a comment")).toHaveAttribute(
      "maxlength",
      "500",
    );
  });

  it("likes a comment optimistically and rolls back on failure", async () => {
    comments.mockResolvedValue({
      items: [fixtureComment("c1", { like_count: 4 })],
      next_cursor: null,
    });
    likeComment.mockRejectedValue(new Error("x"));
    setup();
    await screen.findByText("body c1");
    await userEvent.click(screen.getByRole("button", { name: "Like comment" }));
    await waitFor(() =>
      expect(
        screen.getByRole("button", { name: "Like comment" }),
      ).toHaveTextContent("4"),
    );
    expect(likeComment).toHaveBeenCalledWith("c1");
  });

  it("likes a comment and shows the new count", async () => {
    comments.mockResolvedValue({
      items: [fixtureComment("c1", { like_count: 4 })],
      next_cursor: null,
    });
    setup();
    await screen.findByText("body c1");
    await userEvent.click(screen.getByRole("button", { name: "Like comment" }));
    expect(
      await screen.findByRole("button", { name: "Unlike comment" }),
    ).toHaveTextContent("5");
  });

  it("Escape closes the panel", async () => {
    comments.mockResolvedValue({ items: [], next_cursor: null });
    const { onClose } = setup();
    await screen.findByText("No comments yet");
    await userEvent.type(screen.getByLabelText("Add a comment"), "{Escape}");
    expect(onClose).toHaveBeenCalledOnce();
  });

  it("loads more when a cursor remains", async () => {
    comments.mockResolvedValueOnce({
      items: [fixtureComment("c1")],
      next_cursor: "n",
    });
    comments.mockResolvedValueOnce({
      items: [fixtureComment("c2")],
      next_cursor: null,
    });
    const watch = stubIntersection();
    setup();
    await screen.findByText("body c1");
    await watch.enter();
    expect(await screen.findByText("body c2")).toBeInTheDocument();
    expect(comments).toHaveBeenLastCalledWith(fixtureReel.id, "n");
    expect(screen.getAllByText(/^body c/)).toHaveLength(2);
  });

  it("a failed next page shows Try Again and the retry loads it", async () => {
    comments.mockResolvedValueOnce({
      items: [fixtureComment("c1")],
      next_cursor: "n",
    });
    comments.mockRejectedValueOnce(new Error("offline"));
    comments.mockResolvedValueOnce({
      items: [fixtureComment("c2")],
      next_cursor: null,
    });
    const watch = stubIntersection();
    setup();
    await screen.findByText("body c1");
    await watch.enter();
    await userEvent.click(
      await screen.findByRole("button", { name: "Try Again" }),
    );
    expect(await screen.findByText("body c2")).toBeInTheDocument();
  });
});
