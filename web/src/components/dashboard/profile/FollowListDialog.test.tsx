// Followers and Following dialog (Figma Web 03): a centred card titled with
// the username, two tabs, UserRow lists and the list's own states.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { UserSummary } from "@/models";
import { ToastProvider } from "../toast-context";

const push = vi.fn();
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push, back: vi.fn(), replace: vi.fn() }),
}));

type ListResult = {
  rows: UserSummary[];
  loading: boolean;
  failed: boolean;
  retry: () => void;
  toggleFollow: (row: UserSummary) => Promise<void>;
};
const lists: Record<"followers" | "following", ListResult> = {
  followers: blank(),
  following: blank(),
};
function blank(): ListResult {
  return {
    rows: [],
    loading: false,
    failed: false,
    retry: vi.fn(),
    toggleFollow: vi.fn().mockResolvedValue(undefined),
  };
}
vi.mock("@/controllers/use-public-profile", () => ({
  useFollowList: (_u: string, kind: "followers" | "following") => lists[kind],
}));

import { FollowListDialog } from "./FollowListDialog";

function row(username: string, extra: Partial<UserSummary> = {}): UserSummary {
  return {
    username,
    display_name: `Name ${username}`,
    avatar_url: null,
    verified: false,
    is_designer: true,
    meta: "Abuja · Ankara",
    viewer_follows: false,
    ...extra,
  };
}

function open(
  kind: "followers" | "following" | null,
  props: Partial<Parameters<typeof FollowListDialog>[0]> = {},
) {
  const handlers = {
    onKindChange: vi.fn(),
    onClose: vi.fn(),
    onUnfollow: vi.fn(),
    onFollowChanged: vi.fn(),
  };
  render(
    <ToastProvider>
      <FollowListDialog
        username="ibukun"
        kind={kind}
        own
        {...handlers}
        {...props}
      />
    </ToastProvider>,
  );
  return handlers;
}

beforeEach(() => {
  lists.followers = blank();
  lists.following = blank();
  push.mockReset();
});

describe("FollowListDialog", () => {
  it("stays closed with no kind", () => {
    open(null);
    expect(screen.queryByRole("dialog")).toBeNull();
  });

  it("is titled with the username and marks the open tab", () => {
    open("following");
    const dialog = screen.getByRole("dialog");
    expect(within(dialog).getByText("ibukun")).toBeInTheDocument();
    expect(screen.getByRole("tab", { name: "Following" })).toHaveAttribute(
      "aria-selected",
      "true",
    );
    expect(screen.getByRole("tab", { name: "Followers" })).toHaveAttribute(
      "aria-selected",
      "false",
    );
  });

  it("switching tabs and the arrow keys change the kind", async () => {
    const { onKindChange } = open("followers");
    await userEvent.click(screen.getByRole("tab", { name: "Following" }));
    expect(onKindChange).toHaveBeenLastCalledWith("following");
    screen.getByRole("tab", { name: "Followers" }).focus();
    await userEvent.keyboard("{ArrowRight}");
    expect(onKindChange).toHaveBeenLastCalledWith("following");
  });

  it("lists rows with the display name, meta line and the Follow morph", () => {
    lists.followers.rows = [
      row("atelier.zainab"),
      row("ade.couture", { viewer_follows: true }),
      row("shopper.sam", { is_designer: false, meta: null }),
    ];
    open("followers");
    const list = screen.getByTestId("followers-list");
    expect(within(list).getAllByRole("listitem")).toHaveLength(3);
    expect(within(list).getByText("Name atelier.zainab")).toBeInTheDocument();
    expect(within(list).getAllByText("Abuja · Ankara")).toHaveLength(2);
    expect(within(list).getByRole("button", { name: "Follow" })).toBeVisible();
    expect(
      within(list).getByRole("button", { name: "Following" }),
    ).toBeVisible();
    // a shopper has nothing to follow
    expect(
      within(list).getAllByRole("button", { name: /^Follow/ }),
    ).toHaveLength(2);
  });

  it("Follow toggles the row and tells the profile to re-read its counts", async () => {
    lists.followers.rows = [row("atelier.zainab")];
    const { onFollowChanged } = open("followers");
    await userEvent.click(screen.getByRole("button", { name: "Follow" }));
    expect(lists.followers.toggleFollow).toHaveBeenCalledWith(
      expect.objectContaining({ username: "atelier.zainab" }),
    );
    await vi.waitFor(() => expect(onFollowChanged).toHaveBeenCalled());
  });

  it("Following asks the unfollow confirm instead of unfollowing", async () => {
    lists.following.rows = [row("ade.couture", { viewer_follows: true })];
    const { onUnfollow } = open("following");
    await userEvent.click(screen.getByRole("button", { name: "Following" }));
    expect(onUnfollow).toHaveBeenCalledWith(
      expect.objectContaining({ username: "ade.couture" }),
    );
    expect(lists.following.toggleFollow).not.toHaveBeenCalled();
  });

  it("a failed follow toasts and does not refresh the counts", async () => {
    lists.followers.rows = [row("atelier.zainab")];
    lists.followers.toggleFollow = vi.fn().mockRejectedValue(new Error("x"));
    const { onFollowChanged } = open("followers");
    await userEvent.click(screen.getByRole("button", { name: "Follow" }));
    expect(
      await screen.findByText("Couldn’t follow atelier.zainab"),
    ).toBeInTheDocument();
    expect(onFollowChanged).not.toHaveBeenCalled();
  });

  it("opening a row closes the dialog and goes to that profile", async () => {
    lists.followers.rows = [row("atelier.zainab")];
    const { onClose } = open("followers");
    await userEvent.click(screen.getByText("Name atelier.zainab"));
    expect(onClose).toHaveBeenCalled();
    expect(push).toHaveBeenCalledWith("/dashboard/atelier.zainab");
  });

  it("loading draws skeleton rows", () => {
    lists.followers.loading = true;
    open("followers");
    expect(
      screen.getByTestId("follow-list-skeleton").querySelectorAll("li"),
    ).toHaveLength(6);
  });

  it("an empty list speaks to you on your own profile", () => {
    open("followers");
    expect(screen.getByText("No followers yet")).toBeInTheDocument();
    expect(
      screen.getByText("People who follow you show up here."),
    ).toBeInTheDocument();
  });

  it("an empty list speaks about the account on another's profile", () => {
    open("following", { own: false });
    expect(screen.getByText("Not following anyone yet")).toBeInTheDocument();
    expect(
      screen.getByText("Accounts this person follows show up here."),
    ).toBeInTheDocument();
  });

  it("an error names the list and Try Again retries it", async () => {
    lists.followers.failed = true;
    open("followers");
    expect(screen.getByText("Couldn’t load followers")).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Try Again" }));
    expect(lists.followers.retry).toHaveBeenCalled();
  });
});
