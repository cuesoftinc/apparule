// The post dialog opened from a grid carries its own More options: Edit Tags
// and Copy Link on your look, Report on someone else's; a screen that passes
// its own onOverflow keeps it and the dialog adds no second sheet.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { Post } from "@/models";
import { ToastProvider } from "../toast-context";

const author = vi.hoisted(() => ({ username: "kiki.adeyemi" }));
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({
    status: "signed_in",
    account: { username: "kiki.adeyemi", display_name: "Kiki" },
  }),
}));
vi.mock("@/models/repositories/models-repo", () => ({
  modelsRepo: {
    list: vi.fn().mockResolvedValue({ items: [], next_cursor: null }),
  },
  modelTagsRepo: { set: vi.fn() },
}));
vi.mock("./PostDetailView", () => ({
  PostDetailView: ({ onOverflow }: { onOverflow?: (post: Post) => void }) => (
    <button
      type="button"
      aria-label="More options"
      onClick={() =>
        onOverflow?.({
          id: "p1",
          designer: {
            id: "d1",
            username: author.username,
            display_name: "Designer",
            avatar_url: null,
            verified: false,
          },
          caption: "",
          media: [],
        } as unknown as Post)
      }
    />
  ),
}));

import { PostDialog } from "./PostDialog";

function mount(onOverflow?: (post: Post) => void) {
  render(
    <ToastProvider>
      <PostDialog
        postId="p1"
        onOpenChange={() => undefined}
        onOverflow={onOverflow}
      />
    </ToastProvider>,
  );
}

beforeEach(() => {
  author.username = "kiki.adeyemi";
});

describe("PostDialog More options", () => {
  it("offers Tag Models and Copy Link on your own look, and no Report", async () => {
    mount();
    await userEvent.click(screen.getByRole("button", { name: "More options" }));
    expect(
      await screen.findByRole("menuitem", { name: "Tag Models" }),
    ).toBeInTheDocument();
    expect(
      screen.getByRole("menuitem", { name: "Copy Link" }),
    ).toBeInTheDocument();
    expect(screen.queryByRole("menuitem", { name: "Report Post" })).toBeNull();
  });

  it("offers Report and Copy Link on someone else's look, and no Tag Models", async () => {
    author.username = "amara.designs";
    mount();
    await userEvent.click(screen.getByRole("button", { name: "More options" }));
    expect(
      await screen.findByRole("menuitem", { name: "Report Post" }),
    ).toBeInTheDocument();
    expect(screen.queryByRole("menuitem", { name: "Tag Models" })).toBeNull();
  });

  it("hands the post to the screen's own handler when it has one", async () => {
    const onOverflow = vi.fn();
    mount(onOverflow);
    await userEvent.click(screen.getByRole("button", { name: "More options" }));
    expect(onOverflow).toHaveBeenCalledTimes(1);
    expect(screen.queryByRole("menuitem", { name: "Copy Link" })).toBeNull();
  });
});
