import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { Reel } from "@/models/entities/reel";
import { fixtureComment, fixtureReel } from "./fixtures";

const list = vi.fn();
const get = vi.fn();
const like = vi.fn();
const repost = vi.fn();
const unrepost = vi.fn();
const comments = vi.fn();
const setReplayHidden = vi.fn();
vi.mock("@/models/repositories/live-repo", () => ({
  liveRepo: {
    setReplayHidden: (...a: unknown[]) => setReplayHidden(...a),
    deleteReplay: vi.fn().mockResolvedValue(undefined),
  },
}));
const views = vi.fn();
vi.mock("@/models/repositories/reels-repo", () => ({
  reelsRepo: {
    list: (...a: unknown[]) => list(...a),
    get: (...a: unknown[]) => get(...a),
    like: (...a: unknown[]) => like(...a),
    unlike: vi.fn().mockResolvedValue(undefined),
    save: vi.fn().mockResolvedValue(undefined),
    unsave: vi.fn().mockResolvedValue(undefined),
    repost: (...a: unknown[]) => repost(...a),
    unrepost: (...a: unknown[]) => unrepost(...a),
    share: vi.fn().mockResolvedValue({ share_count: 472 }),
    follow: vi.fn().mockResolvedValue(undefined),
    unfollow: vi.fn().mockResolvedValue(undefined),
    views: (...a: unknown[]) => views(...a),
    comments: (...a: unknown[]) => comments(...a),
    addComment: vi.fn(),
    likeComment: vi.fn(),
    unlikeComment: vi.fn(),
  },
}));
const notInterested = vi.fn();
const undoNotInterested = vi.fn();
vi.mock("@/models/repositories/posts-repo", async (original) => {
  const actual =
    await original<typeof import("@/models/repositories/posts-repo")>();
  return {
    ...actual,
    postsRepo: {
      ...actual.postsRepo,
      notInterested: (...a: unknown[]) => notInterested(...a),
      undoNotInterested: (...a: unknown[]) => undoNotInterested(...a),
    },
  };
});
const fileReport = vi.fn();
vi.mock("@/models/repositories/moderation-repo", () => ({
  moderationRepo: {
    fileReport: (...a: unknown[]) => fileReport(...a),
    block: vi.fn(),
  },
}));
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({
    account: { id: "acc-me", username: "kiki.adeyemi", avatar_url: null },
  }),
}));

import { hiddenStore } from "@/lib/optimistic";
import { ReelsScreen } from "./ReelsScreen";

const reel = (id: string, title: string): Reel => ({
  ...fixtureReel,
  id,
  look_title: title,
});
const three = () => ({
  items: [
    reel("r1", "First Look"),
    reel("r2", "Second Look"),
    reel("r3", "Third Look"),
  ],
  next_cursor: null,
});

function mockWidth(kind: "wide" | "tablet" | "phone") {
  window.matchMedia = ((query: string) => ({
    matches:
      (query.includes("max-width: 743px") && kind === "phone") ||
      (query.includes("max-width: 959px") && kind !== "wide") ||
      (query.includes("max-width: 1023px") && kind !== "wide"),
    media: query,
    onchange: null,
    addListener: () => {},
    removeListener: () => {},
    addEventListener: () => {},
    removeEventListener: () => {},
    dispatchEvent: () => false,
  })) as unknown as typeof window.matchMedia;
}

beforeEach(() => {
  hiddenStore.reset();
  list.mockReset().mockResolvedValue(three());
  get.mockReset().mockResolvedValue(null);
  like.mockReset().mockResolvedValue(undefined);
  repost.mockReset().mockResolvedValue({ reposted: true, repost_count: 97 });
  unrepost.mockReset().mockResolvedValue({ reposted: false, repost_count: 96 });
  comments.mockReset().mockResolvedValue({ items: [], next_cursor: null });
  views.mockReset().mockResolvedValue(undefined);
  mockWidth("wide");
});

afterEach(() => {
  vi.useRealTimers();
});

async function ready() {
  render(<ReelsScreen />);
  await screen.findByRole("link", { name: /First Look/ });
}

describe("ReelsScreen opened on one Reel", () => {
  it("plays the named Reel first, then the feed without it", async () => {
    get.mockResolvedValue(reel("r2", "Second Look"));
    render(<ReelsScreen initialReelId="r2" />);
    expect(
      await screen.findByRole("link", { name: /Second Look/ }),
    ).toBeInTheDocument();
    expect(get).toHaveBeenCalledWith("r2");
    await userEvent.keyboard("{ArrowDown}");
    expect(
      await screen.findByRole("link", { name: /First Look/ }),
    ).toBeInTheDocument();
    await userEvent.keyboard("{ArrowDown}");
    expect(
      await screen.findByRole("link", { name: /Third Look/ }),
    ).toBeInTheDocument();
  });

  it("plays the named Reel when the feed is empty", async () => {
    list.mockResolvedValue({ items: [], next_cursor: null });
    get.mockResolvedValue(reel("mine", "My Look"));
    render(<ReelsScreen initialReelId="mine" />);
    expect(
      await screen.findByRole("link", { name: /My Look/ }),
    ).toBeInTheDocument();
    expect(screen.queryByText("No Reels yet")).not.toBeInTheDocument();
  });

  it("leaves the feed as it is when the Reel cannot be read", async () => {
    get.mockRejectedValue(new Error("not_found"));
    render(<ReelsScreen initialReelId="gone" />);
    expect(
      await screen.findByRole("link", { name: /First Look/ }),
    ).toBeInTheDocument();
  });
});

describe("ReelsScreen navigation", () => {
  it("arrow keys and j and k move between Reels and stop at the ends", async () => {
    await ready();
    await userEvent.keyboard("{ArrowUp}");
    expect(
      screen.getByRole("link", { name: /First Look/ }),
    ).toBeInTheDocument();
    await userEvent.keyboard("{ArrowDown}");
    expect(
      await screen.findByRole("link", { name: /Second Look/ }),
    ).toBeInTheDocument();
    await userEvent.keyboard("j");
    expect(
      await screen.findByRole("link", { name: /Third Look/ }),
    ).toBeInTheDocument();
    await userEvent.keyboard("{ArrowDown}");
    expect(
      screen.getByRole("link", { name: /Third Look/ }),
    ).toBeInTheDocument();
    await userEvent.keyboard("k");
    expect(
      await screen.findByRole("link", { name: /Second Look/ }),
    ).toBeInTheDocument();
  });

  it("Previous and Next buttons follow the position", async () => {
    await ready();
    expect(
      screen.getByRole("button", { name: "Previous Reel" }),
    ).toBeDisabled();
    await userEvent.click(screen.getByRole("button", { name: "Next Reel" }));
    expect(
      await screen.findByRole("link", { name: /Second Look/ }),
    ).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Previous Reel" })).toBeEnabled();
  });

  it("M toggles sound", async () => {
    await ready();
    expect(screen.getAllByRole("button", { name: "Sound off" }).length).toBe(1);
    await userEvent.keyboard("m");
    expect(
      screen.getByRole("button", { name: "Sound on" }),
    ).toBeInTheDocument();
  });

  it("the wheel steps once per gesture", async () => {
    await ready();
    // The cooldown reads Date.now: a clock the test moves, so a stalled runner
    // cannot let it lapse between the three events of one gesture.
    vi.useFakeTimers({ toFake: ["Date"] });
    vi.setSystemTime(1_000_000);
    const screenEl = screen.getByTestId("reels-screen");
    fireEvent.wheel(screenEl, { deltaY: 120 });
    vi.setSystemTime(1_000_100);
    fireEvent.wheel(screenEl, { deltaY: 120 });
    vi.setSystemTime(1_000_200);
    fireEvent.wheel(screenEl, { deltaY: 120 });
    expect(
      await screen.findByRole("link", { name: /Second Look/ }),
    ).toBeInTheDocument();
    expect(screen.queryByRole("link", { name: /Third Look/ })).toBeNull();
    vi.setSystemTime(1_000_700);
    fireEvent.wheel(screenEl, { deltaY: 120 });
    expect(
      await screen.findByRole("link", { name: /Third Look/ }),
    ).toBeInTheDocument();
  });

  it("a small wheel nudge does not step", async () => {
    await ready();
    fireEvent.wheel(screen.getByTestId("reels-screen"), { deltaY: 5 });
    expect(
      screen.getByRole("link", { name: /First Look/ }),
    ).toBeInTheDocument();
  });

  it("the wheel over the comment list scrolls the list, not the Reels", async () => {
    await ready();
    await userEvent.click(screen.getByRole("button", { name: "Comment" }));
    const list_ = await screen.findByTestId("reel-comment-list");
    fireEvent.wheel(list_, { deltaY: 200 });
    expect(
      screen.getByRole("link", { name: /First Look/ }),
    ).toBeInTheDocument();
  });
});

describe("ReelsScreen comments", () => {
  it("Comment opens the panel beside the player and hides Reel Navigation", async () => {
    comments.mockResolvedValue({
      items: [fixtureComment("c1")],
      next_cursor: null,
    });
    await ready();
    await userEvent.click(screen.getByRole("button", { name: "Comment" }));
    expect(
      await screen.findByRole("heading", { name: "Comments" }),
    ).toBeInTheDocument();
    expect(await screen.findByText("body c1")).toBeInTheDocument();
    expect(
      screen.queryByRole("navigation", { name: "Reel navigation" }),
    ).toBeNull();
    expect(comments).toHaveBeenCalledWith("r1");
  });

  it("arrow keys in the comment field do not change Reel", async () => {
    await ready();
    await userEvent.click(screen.getByRole("button", { name: "Comment" }));
    const field = await screen.findByLabelText("Add a comment");
    await userEvent.type(field, "m{ArrowDown}j");
    expect(
      screen.getByRole("link", { name: /First Look/ }),
    ).toBeInTheDocument();
    expect(field).toHaveValue("mj");
    expect(
      screen.getByRole("button", { name: "Sound off" }),
    ).toBeInTheDocument();
  });

  it("Escape closes the panel and returns focus to the Comment button", async () => {
    await ready();
    const button = screen.getByRole("button", { name: "Comment" });
    button.focus();
    await userEvent.click(button);
    await screen.findByLabelText("Add a comment");
    await userEvent.keyboard("{Escape}");
    await waitFor(() =>
      expect(screen.queryByLabelText("Add a comment")).toBeNull(),
    );
    expect(screen.getByRole("button", { name: "Comment" })).toHaveFocus();
  });

  it("a new Reel shows its own thread", async () => {
    await ready();
    await userEvent.click(screen.getByRole("button", { name: "Comment" }));
    await screen.findByLabelText("Add a comment");
    await userEvent.click(screen.getByRole("button", { name: "Comment" }));
    await userEvent.click(screen.getByRole("button", { name: "Next Reel" }));
    await screen.findByRole("link", { name: /Second Look/ });
    await userEvent.click(screen.getByRole("button", { name: "Comment" }));
    await waitFor(() => expect(comments).toHaveBeenLastCalledWith("r2"));
  });

  it("on a narrow window the thread opens as a modal sheet that traps navigation keys", async () => {
    mockWidth("tablet");
    await ready();
    await userEvent.click(screen.getByRole("button", { name: "Comment" }));
    expect(await screen.findByRole("dialog")).toBeInTheDocument();
    await userEvent.keyboard("{ArrowDown}");
    expect(comments).toHaveBeenCalledTimes(1);
    await userEvent.click(
      screen.getByRole("button", { name: "Close comments" }),
    );
    await waitFor(() => expect(screen.queryByRole("dialog")).toBeNull());
  });
});

describe("ReelsScreen actions", () => {
  it("like flips at once and reaches the API", async () => {
    await ready();
    await userEvent.click(screen.getByRole("button", { name: "Like" }));
    expect(screen.getByRole("button", { name: "Unlike" })).toBeInTheDocument();
    expect(like).toHaveBeenCalledWith("r1");
  });

  it("repost shows the toast with Undo, and Undo removes it", async () => {
    await ready();
    await userEvent.click(screen.getByRole("button", { name: "Repost" }));
    expect(
      await screen.findByText("Reposted to your profile"),
    ).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Undo" }));
    await waitFor(() => expect(unrepost).toHaveBeenCalledWith("r1"));
    await waitFor(() =>
      expect(screen.queryByText("Reposted to your profile")).toBeNull(),
    );
  });

  it("a failed repost toasts Couldn’t repost with Try Again", async () => {
    repost.mockRejectedValue(new Error("x"));
    await ready();
    await userEvent.click(screen.getByRole("button", { name: "Repost" }));
    expect(await screen.findByText("Couldn’t repost")).toBeInTheDocument();
    expect(
      screen.getByRole("button", { name: "Try Again" }),
    ).toBeInTheDocument();
  });

  it("a phone puts the rail inside the player and the plus in the header", async () => {
    mockWidth("phone");
    await ready();
    expect(screen.getByRole("button", { name: "Create" })).toBeInTheDocument();
    expect(
      screen.queryByRole("navigation", { name: "Reel navigation" }),
    ).toBeNull();
    expect(
      screen.getByRole("group", { name: "Reel actions" }),
    ).toBeInTheDocument();
  });
  it("More reports the Reel and offers Block of its designer", async () => {
    fileReport.mockReset().mockResolvedValue({ id: "r1" });
    render(<ReelsScreen />);
    await screen.findByRole("link", { name: /First Look/ });
    await userEvent.click(screen.getByRole("button", { name: "More" }));
    await userEvent.click(
      screen.getByRole("menuitem", { name: "Report Reel" }),
    );
    expect(
      screen.getByRole("dialog", { name: "Report Reel" }),
    ).toBeInTheDocument();
    await userEvent.click(screen.getByRole("radio", { name: "Spam or scam" }));
    await userEvent.click(
      screen.getByRole("button", { name: "Submit Report" }),
    );
    expect(fileReport).toHaveBeenCalledWith("reel", "r1", "spam", undefined);
    expect(
      await screen.findByRole("button", {
        name: `Block ${fixtureReel.designer.display_name}`,
      }),
    ).toBeInTheDocument();
  });

  it("More offers Not Interested: the Reel leaves at once and Undo brings it back", async () => {
    notInterested.mockReset().mockResolvedValue(undefined);
    undoNotInterested.mockReset().mockResolvedValue(undefined);
    render(<ReelsScreen />);
    await screen.findByRole("link", { name: /First Look/ });
    await userEvent.click(screen.getByRole("button", { name: "More" }));
    await userEvent.click(
      screen.getByRole("menuitem", { name: "Not Interested" }),
    );
    expect(notInterested).toHaveBeenCalledWith("r1");
    expect(
      await screen.findByRole("link", { name: /Second Look/ }),
    ).toBeVisible();
    expect(screen.queryByRole("link", { name: /First Look/ })).toBeNull();
    await userEvent.click(screen.getByRole("button", { name: "Undo" }));
    expect(undoNotInterested).toHaveBeenCalledWith("r1");
    expect(
      await screen.findByRole("link", { name: /First Look/ }),
    ).toBeVisible();
  });

  it("your own Reel has no More", async () => {
    list.mockResolvedValue({
      items: [
        {
          ...reel("r1", "First Look"),
          designer: { ...fixtureReel.designer, username: "kiki.adeyemi" },
        },
      ],
      next_cursor: null,
    });
    render(<ReelsScreen />);
    await screen.findByRole("link", { name: /First Look/ });
    expect(screen.queryByRole("button", { name: "More" })).toBeNull();
  });
  it("your own replay offers Hide Replay and Delete Replay, not Report", async () => {
    list.mockResolvedValue({
      items: [
        {
          ...reel("r1", "Opening Night"),
          kind: "replay",
          designer: { ...fixtureReel.designer, username: "kiki.adeyemi" },
        },
      ],
      next_cursor: null,
    });
    setReplayHidden.mockResolvedValue({ post_id: "r1", hidden: true });
    render(<ReelsScreen />);
    await screen.findByRole("link", { name: /Opening Night/ });
    await userEvent.click(screen.getByRole("button", { name: "More" }));
    expect(screen.queryByRole("menuitem", { name: "Report Reel" })).toBeNull();
    expect(
      screen.getByRole("menuitem", { name: "Delete Replay" }),
    ).toBeVisible();
    await userEvent.click(
      screen.getByRole("menuitem", { name: "Hide Replay" }),
    );
    expect(setReplayHidden).toHaveBeenCalledWith("r1", true);
  });
});
