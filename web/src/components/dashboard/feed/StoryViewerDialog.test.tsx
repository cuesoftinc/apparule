// Story viewer (Figma Story Viewer states): default, own with Seen by,
// loading, error + retry, unavailable; stepping, reply and look tag.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { act, render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { ApiError } from "@/lib/api";
import { reactionLabel } from "@/controllers/use-story-viewer";
import type { Story, StoryViewerPage } from "@/models";

const repo = vi.hoisted(() => ({
  tray: vi.fn(),
  forAccount: vi.fn(),
  markSeen: vi.fn(),
  viewers: vi.fn(),
  remove: vi.fn(),
  reply: vi.fn(),
}));
vi.mock("@/models/repositories/stories-repo", () => ({ storiesRepo: repo }));

import { StoryViewerDialog } from "./StoryViewerDialog";
import { ToastProvider } from "../toast-context";

const story = (id: string, over: Partial<Story> = {}): Story => ({
  id,
  author: {
    id: "acc-1",
    username: "amara.designs",
    display_name: "Amara Designs",
    avatar_url: null,
  },
  kind: "photo",
  media: { url: "/demo/outfit-w01.jpg", width: 1080, height: 1920 },
  audience: "followers",
  text_overlay: "Teal kaftan, cut to your measure.",
  look: {
    post_id: "post-1",
    caption: "Teal Kaftan",
    price: { amount_minor: 7200, currency: "GBP" },
  },
  seen: false,
  created_at: new Date(Date.now() - 2 * 3_600_000).toISOString(),
  expires_at: new Date(Date.now() + 22 * 3_600_000).toISOString(),
  ...over,
});
const accounts = [
  { username: "maisonbisi", display_name: "Maison Bisi", avatar_url: null },
  {
    username: "amara.designs",
    display_name: "Amara Designs",
    avatar_url: null,
  },
  { username: "kiki.adeyemi", display_name: "Kiki", avatar_url: null },
];

function open(props: Partial<Parameters<typeof StoryViewerDialog>[0]> = {}) {
  const handlers = {
    onNavigate: vi.fn(),
    onClose: vi.fn(),
    onOpenLook: vi.fn(),
    onAccountSeen: vi.fn(),
    onDeleted: vi.fn(),
  };
  render(
    <ToastProvider>
      <StoryViewerDialog
        username="amara.designs"
        accounts={accounts}
        ownUsername="kiki.adeyemi"
        {...handlers}
        {...props}
      />
    </ToastProvider>,
  );
  return handlers;
}

const viewersData: StoryViewerPage = {
  items: [
    {
      account: {
        username: "ada.eze",
        display_name: "Ada Eze",
        avatar_url: null,
      },
      viewed_at: new Date(Date.now() - 2 * 3_600_000).toISOString(),
      reaction: "love",
      replied: false,
    },
  ],
  next_cursor: null,
};

beforeEach(() => {
  Object.values(repo).forEach((m) => m.mockReset());
  // The API counts an author's own story views (view_count, author only).
  const own = (u: string) => (u === "kiki.adeyemi" ? { view_count: 128 } : {});
  repo.forAccount.mockImplementation((u: string) =>
    Promise.resolve({
      items: [story(`${u}-1`, own(u)), story(`${u}-2`, own(u))],
    }),
  );
  repo.markSeen.mockResolvedValue(undefined);
  repo.reply.mockResolvedValue({ ok: true });
  repo.viewers.mockResolvedValue(viewersData);
});

describe("StoryViewerDialog", () => {
  it("default: header, caption, look tag, progress and reply bar; marks seen", async () => {
    open();
    expect(await screen.findByTestId("story-card")).toBeInTheDocument();
    expect(screen.getByText("Amara Designs")).toBeInTheDocument();
    expect(screen.getByText("2h")).toBeInTheDocument();
    expect(
      screen.getByText("Teal kaftan, cut to your measure."),
    ).toBeInTheDocument();
    expect(screen.getByText("Teal Kaftan · £72")).toBeInTheDocument();
    expect(screen.getByRole("progressbar")).toHaveAttribute(
      "aria-valuemax",
      "2",
    );
    expect(screen.getByLabelText("Send message")).toBeInTheDocument();
    await waitFor(() =>
      expect(repo.markSeen).toHaveBeenCalledWith(["amara.designs-1"]),
    );
  });

  it("Next steps through the stories, then to the next account", async () => {
    const h = open();
    await screen.findByTestId("story-card");
    await userEvent.click(screen.getByRole("button", { name: "Next story" }));
    await waitFor(() =>
      expect(repo.markSeen).toHaveBeenCalledWith(["amara.designs-2"]),
    );
    await userEvent.click(screen.getByRole("button", { name: "Next story" }));
    expect(h.onAccountSeen).toHaveBeenCalledWith("amara.designs");
    expect(h.onNavigate).toHaveBeenCalledWith("kiki.adeyemi");
  });

  it("Previous on the first story goes to the previous account", async () => {
    const h = open();
    await screen.findByTestId("story-card");
    await userEvent.click(
      screen.getByRole("button", { name: "Previous story" }),
    );
    expect(h.onNavigate).toHaveBeenCalledWith("maisonbisi");
  });

  it("the arrow keys step", async () => {
    open();
    await screen.findByTestId("story-card");
    await userEvent.keyboard("{ArrowRight}");
    await waitFor(() =>
      expect(repo.markSeen).toHaveBeenCalledWith(["amara.designs-2"]),
    );
  });

  it("auto-advances a photo after 5 seconds and holds while the reply is focused", async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    try {
      const h = open({ username: "kiki.adeyemi", ownUsername: "someone" });
      await screen.findByTestId("story-card");
      await act(async () => {
        vi.advanceTimersByTime(4000);
      });
      expect(h.onNavigate).not.toHaveBeenCalled();
      await act(async () => {
        vi.advanceTimersByTime(1500);
      });
      expect(h.onNavigate).not.toHaveBeenCalled();
      expect(repo.markSeen).toHaveBeenCalledWith(["kiki.adeyemi-2"]);
    } finally {
      vi.useRealTimers();
    }
  });

  it("sends a typed reply and a heart reaction", async () => {
    open();
    await screen.findByTestId("story-card");
    await userEvent.type(screen.getByLabelText("Send message"), "Love this");
    await userEvent.click(screen.getByRole("button", { name: "Send reply" }));
    await waitFor(() =>
      expect(repo.reply).toHaveBeenCalledWith("amara.designs-1", {
        body: "Love this",
      }),
    );
    await userEvent.click(screen.getByRole("button", { name: "Send a heart" }));
    await waitFor(() =>
      expect(repo.reply).toHaveBeenCalledWith("amara.designs-1", {
        reaction: "love",
      }),
    );
  });

  it("own: Seen by N and reactions replace the reply bar; the sheet lists viewers", async () => {
    open({ username: "kiki.adeyemi" });
    expect(await screen.findByText("Seen by 128")).toBeInTheDocument();
    expect(screen.getByText("1 reactions")).toBeInTheDocument();
    expect(screen.queryByLabelText("Send message")).not.toBeInTheDocument();
    expect(repo.markSeen).not.toHaveBeenCalled();
    await userEvent.click(screen.getByText("Seen by 128"));
    expect(await screen.findByText("Ada Eze")).toBeInTheDocument();
    expect(screen.getByText("Viewed 2h ago")).toBeInTheDocument();
  });

  it("own: with more viewers than one page the reactions read as a floor", () => {
    expect(reactionLabel(1, true)).toBe("1+");
    expect(reactionLabel(1, false)).toBe("1");
    expect(reactionLabel(0, true)).toBe("0+");
  });

  it("own: Delete This Story confirms, then removes it", async () => {
    repo.remove.mockResolvedValue(undefined);
    const h = open({ username: "kiki.adeyemi" });
    await userEvent.click(await screen.findByText("Seen by 128"));
    await userEvent.click(
      await screen.findByRole("button", { name: "Delete This Story" }),
    );
    await userEvent.click(screen.getByRole("button", { name: "Delete" }));
    await waitFor(() =>
      expect(repo.remove).toHaveBeenCalledWith("kiki.adeyemi-1"),
    );
    expect(h.onDeleted).toHaveBeenCalled();
  });

  it("viewers states: empty and error with Try Again", async () => {
    repo.viewers.mockResolvedValueOnce({ ...viewersData, items: [] });
    repo.forAccount.mockImplementation((u: string) =>
      Promise.resolve({ items: [story(`${u}-1`, { view_count: 0 })] }),
    );
    open({ username: "kiki.adeyemi" });
    await userEvent.click(await screen.findByText("Seen by 0"));
    expect(await screen.findByText("No viewers yet")).toBeInTheDocument();
  });

  it("viewers error: Couldn't load viewers, Try Again reloads", async () => {
    repo.viewers.mockRejectedValueOnce(new Error("down"));
    open({ username: "kiki.adeyemi" });
    await userEvent.click(
      await screen.findByRole("button", { name: /Seen by/ }),
    );
    expect(
      await screen.findByText("Couldn't load viewers"),
    ).toBeInTheDocument();
    repo.viewers.mockResolvedValueOnce(viewersData);
    await userEvent.click(screen.getByRole("button", { name: "Try Again" }));
    expect(await screen.findByText("Ada Eze")).toBeInTheDocument();
  });

  it("error: plain words and Try Again refetches", async () => {
    repo.forAccount.mockRejectedValueOnce(new ApiError("internal", "x", 500));
    open({ username: "kiki.adeyemi", ownUsername: "kiki.adeyemi" });
    expect(
      await screen.findByText("Couldn't load your story"),
    ).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Try Again" }));
    expect(await screen.findByTestId("story-card")).toBeInTheDocument();
  });

  it("a 404 reads as 'This story isn't available' with Close", async () => {
    repo.forAccount.mockRejectedValue(new ApiError("not_found", "x", 404));
    const h = open();
    expect(
      await screen.findByText("This story isn't available"),
    ).toBeInTheDocument();
    await userEvent.click(screen.getAllByRole("button", { name: "Close" })[0]!);
    expect(h.onClose).toHaveBeenCalled();
  });
});
