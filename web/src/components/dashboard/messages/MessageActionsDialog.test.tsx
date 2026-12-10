// Message actions: Reply, Copy and Report on a received message, Delete for
// Everyone on your own, and the eight quick reactions.
import { describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { ChatEntry } from "@/controllers/use-conversation";
import {
  MessageActionsDialog,
  QUICK_REACTIONS,
  REACTION_BAR,
  reactionBarTop,
} from "./MessageActionsDialog";

const rect = {
  top: 200,
  left: 40,
  right: 300,
  bottom: 240,
  width: 260,
  height: 40,
} as DOMRect;
const entry = (mine: boolean): ChatEntry => ({
  mine,
  state: "sent",
  message: {
    id: "m1",
    conversation_id: "c1",
    kind: "text",
    body: "Ready in five days.",
    created_at: "2026-12-06T10:00:00Z",
    deleted: false,
  },
});

function setup(mine: boolean, reaction?: string) {
  const fns = {
    onClose: vi.fn(),
    onReply: vi.fn(),
    onCopy: vi.fn(),
    onDelete: vi.fn(),
    onReact: vi.fn(),
    onReport: vi.fn(),
  };
  render(
    <MessageActionsDialog
      target={{ entry: entry(mine), anchor: rect }}
      reaction={reaction}
      {...fns}
    />,
  );
  return fns;
}

describe("MessageActionsDialog", () => {
  it("a received message offers Reply, Copy and Report", async () => {
    const fns = setup(false);
    expect(screen.getByRole("dialog")).toBeInTheDocument();
    expect(screen.getByText("Message")).toBeInTheDocument();
    expect(screen.queryByText("Delete for Everyone")).toBeNull();
    await userEvent.click(screen.getByRole("button", { name: "Report" }));
    expect(fns.onReport).toHaveBeenCalledOnce();
    expect(fns.onClose).toHaveBeenCalled();
  });

  it("your own message offers Delete for Everyone and no Report", async () => {
    const fns = setup(true);
    expect(screen.queryByRole("button", { name: "Report" })).toBeNull();
    await userEvent.click(
      screen.getByRole("button", { name: "Delete for Everyone" }),
    );
    expect(fns.onDelete).toHaveBeenCalledOnce();
  });

  it("Reply and Copy act and close", async () => {
    const fns = setup(false);
    await userEvent.click(screen.getByRole("button", { name: "Reply" }));
    await userEvent.click(screen.getByRole("button", { name: "Copy" }));
    expect(fns.onReply).toHaveBeenCalledOnce();
    expect(fns.onCopy).toHaveBeenCalledOnce();
  });

  it("shows the eight quick reactions and marks the chosen one", async () => {
    const fns = setup(false, "🔥");
    const row = screen.getByRole("group", { name: "Reactions" });
    expect(row.querySelectorAll("button")).toHaveLength(QUICK_REACTIONS.length);
    expect(screen.getByRole("button", { name: "React 🔥" })).toHaveAttribute(
      "aria-pressed",
      "true",
    );
    await userEvent.click(screen.getByRole("button", { name: "React ❤️" }));
    expect(fns.onReact).toHaveBeenCalledWith(expect.anything(), "❤️");
  });

  it("Escape closes it", async () => {
    const fns = setup(false);
    await userEvent.keyboard("{Escape}");
    expect(fns.onClose).toHaveBeenCalled();
  });

  it("renders nothing while there is no target", () => {
    render(
      <MessageActionsDialog
        target={null}
        onClose={vi.fn()}
        onReply={vi.fn()}
        onCopy={vi.fn()}
        onDelete={vi.fn()}
        onReact={vi.fn()}
        onReport={vi.fn()}
      />,
    );
    expect(screen.queryByRole("dialog")).toBeNull();
  });

  describe("reactionBarTop", () => {
    const target = { left: 668, right: 1000, top: 190, bottom: 230 };
    it("sits 12 px above the message when that row is clear", () => {
      expect(reactionBarTop(target, 668, [], 768)).toBe(
        190 - REACTION_BAR.gap - REACTION_BAR.height,
      );
    });
    it("goes below the message when the row above covers another one", () => {
      // the received bubble above, its right end under the bar (21-message-actions)
      const above = { left: 430, right: 720, top: 120, bottom: 176 };
      expect(reactionBarTop(target, 668, [above], 768)).toBe(
        230 + REACTION_BAR.gap,
      );
    });
    it("keeps the row that covers less when both would cover one", () => {
      const above = { left: 430, right: 680, top: 120, bottom: 176 };
      const below = { left: 430, right: 900, top: 240, bottom: 300 };
      expect(reactionBarTop(target, 668, [above, below], 768)).toBe(
        190 - REACTION_BAR.gap - REACTION_BAR.height,
      );
    });
  });
});
