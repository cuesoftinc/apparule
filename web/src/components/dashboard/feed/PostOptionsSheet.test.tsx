// The ⋯ sheet on a post: a person never sees Report on their own look; anyone
// else's offers Report, and a block from its Sent state reaches the page.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { Post } from "@/models";
import { ToastProvider } from "../toast-context";
import { PostOptionsSheet } from "./PostOptionsSheet";

const fileReport = vi.fn();
const block = vi.fn();
vi.mock("@/models/repositories/moderation-repo", () => ({
  moderationRepo: {
    fileReport: (...a: unknown[]) => fileReport(...a),
    block: (...a: unknown[]) => block(...a),
  },
}));
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({
    status: "signed_in",
    account: { username: "kiki.adeyemi", display_name: "Kiki Adeyemi" },
  }),
}));

function post(username: string): Post {
  return {
    id: "p1",
    designer: {
      id: "d1",
      username,
      display_name: "Amara Designs",
      avatar_url: null,
      verified: true,
    },
    caption: "A look",
    style_tags: [],
    base_price_cents: null,
    currency: "NGN",
    turnaround_days: 14,
    media: [],
    like_count: 0,
    comment_count: 0,
    liked: false,
    saved: false,
    created_at: new Date().toISOString(),
  };
}

function mountSheet(p: Post, onBlocked = vi.fn()) {
  render(
    <ToastProvider>
      <PostOptionsSheet
        post={p}
        onOpenChange={() => undefined}
        onBlocked={onBlocked}
      />
    </ToastProvider>,
  );
  return onBlocked;
}

beforeEach(() => {
  fileReport.mockReset().mockResolvedValue({ id: "r1" });
  block.mockReset().mockResolvedValue(undefined);
});

describe("PostOptionsSheet", () => {
  it("has no Report on your own post", () => {
    mountSheet(post("kiki.adeyemi"));
    expect(
      screen.getByRole("menuitem", { name: "Copy Link" }),
    ).toBeInTheDocument();
    expect(screen.queryByRole("menuitem", { name: "Report Post" })).toBeNull();
  });

  it("reports someone else's post, and Block from Sent reaches the page with the post as its source", async () => {
    const onBlocked = mountSheet(post("amara.designs"));
    await userEvent.click(
      screen.getByRole("menuitem", { name: "Report Post" }),
    );
    await userEvent.click(screen.getByRole("radio", { name: "Spam or scam" }));
    await userEvent.click(
      screen.getByRole("button", { name: "Submit Report" }),
    );
    await userEvent.click(
      await screen.findByRole("button", { name: "Block Amara Designs" }),
    );
    await userEvent.click(
      within(
        screen.getByRole("dialog", { name: "Block Amara Designs?" }),
      ).getByRole("button", { name: "Block Amara Designs" }),
    );
    await waitFor(() => expect(onBlocked).toHaveBeenCalledTimes(1));
    expect(block).toHaveBeenCalledWith("amara.designs", {
      kind: "post",
      id: "p1",
    });
    expect(
      await screen.findByText("You blocked @amara.designs"),
    ).toBeInTheDocument();
  });
});

describe("Send in Message", () => {
  it("opens the Send To picker for this post", async () => {
    const onSend = vi.fn();
    const p = post("amara.designs");
    render(
      <ToastProvider>
        <PostOptionsSheet
          post={p}
          onOpenChange={() => undefined}
          onSend={onSend}
        />
      </ToastProvider>,
    );
    await userEvent.click(
      screen.getByRole("menuitem", { name: "Send in Message" }),
    );
    expect(onSend).toHaveBeenCalledWith(p);
  });

  it("is absent where the screen has no picker", () => {
    mountSheet(post("amara.designs"));
    expect(
      screen.queryByRole("menuitem", { name: "Send in Message" }),
    ).toBeNull();
  });
});
