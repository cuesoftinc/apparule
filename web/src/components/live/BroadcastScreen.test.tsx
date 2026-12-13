import { expectGlyph } from "@/components/ui/test-glyph";
import { Radio } from "@/components/icons";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { ApiError } from "@/lib/api";
import { ade, comment, kola, stream } from "./fixtures";

const get = vi.fn();
const comments = vi.fn();
const end = vi.fn();
const hideComment = vi.fn();
const mute = vi.fn();
const setLooks = vi.fn();
vi.mock("@/models/repositories/live-scale-repo", () => ({
  liveScaleRepo: {
    looks: () => Promise.resolve([]),
    showLook: vi.fn(),
    clip: vi.fn(),
    hideComment: (...a: unknown[]) => hideComment(...a),
    mute: (...a: unknown[]) => mute(...a),
    setLooks: (...a: unknown[]) => setLooks(...a),
  },
}));
vi.mock("@/models/repositories/profiles-repo", () => ({
  profilesRepo: {
    posts: () =>
      Promise.resolve({
        items: [
          { id: "p1", caption: "Ankara Suit", media: [{ url: "/a.jpg" }] },
          { id: "p2", caption: "Agbada Set", media: [{ url: "/b.jpg" }] },
        ],
      }),
  },
}));
vi.mock("@/models/repositories/live-repo", () => ({
  liveRepo: {
    stream: (...a: unknown[]) => get(...a),
    comments: (...a: unknown[]) => comments(...a),
    end: (...a: unknown[]) => end(...a),
  },
}));
const push = vi.fn();
const replace = vi.fn();
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push, back: vi.fn(), replace }),
}));

import { BroadcastScreen } from "./BroadcastScreen";

beforeEach(() => {
  get.mockReset().mockResolvedValue(stream({ reactions: { heart: 4100 } }));
  comments.mockReset().mockResolvedValue({
    items: [comment("c1", ade, "That Ankara suit is beautiful"), comment("c2")],
    next_cursor: null,
  });
  end.mockReset().mockResolvedValue(stream({ status: "ended" }));
  push.mockReset();
  replace.mockReset();
  hideComment.mockReset().mockResolvedValue(undefined);
  mute.mockReset().mockResolvedValue(undefined);
  setLooks.mockReset().mockResolvedValue([]);
});

describe("BroadcastScreen", () => {
  it("connects first with the Connecting banner", () => {
    get.mockReturnValue(new Promise(() => undefined));
    render(<BroadcastScreen id="live-1" />);
    expect(screen.getByTestId("broadcast-connecting")).toBeInTheDocument();
    expect(screen.getByTestId("room-banner")).toHaveTextContent(
      "Connecting to the live…",
    );
  });

  it("draws LIVE, the count, the chat and the control bar", async () => {
    render(<BroadcastScreen id="live-1" />);
    const bar = await screen.findByRole("toolbar", {
      name: "Broadcast controls",
    });
    expect(screen.getByText("LIVE")).toBeVisible();
    expect(screen.getByLabelText("1.2k watching")).toBeVisible();
    expect(
      within(screen.getByTestId("live-comments")).getAllByRole("listitem"),
    ).toHaveLength(2);
    for (const name of [
      "Flip camera",
      "Mute microphone",
      "Turn camera off",
      "End",
    ]) {
      expect(within(bar).getByRole("button", { name })).toBeVisible();
    }
  });

  it("the microphone and camera buttons say what they do and what is on", async () => {
    const user = userEvent.setup();
    render(<BroadcastScreen id="live-1" />);
    const mic = await screen.findByRole("button", { name: "Mute microphone" });
    await user.click(mic);
    expect(
      screen.getByRole("button", { name: "Unmute microphone" }),
    ).toHaveAttribute("aria-pressed", "true");
    await user.click(screen.getByRole("button", { name: "Turn camera off" }));
    expect(
      screen.getByRole("button", { name: "Turn camera on" }),
    ).toHaveAttribute("aria-pressed", "true");
  });

  it("shows what to do when nobody has commented yet", async () => {
    comments.mockResolvedValue({ items: [], next_cursor: null });
    render(<BroadcastScreen id="live-1" />);
    expect(await screen.findByTestId("broadcast-empty")).toHaveTextContent(
      "Comments from viewers appear here.",
    );
  });

  it("End asks first, then ends the live and opens the summary", async () => {
    const user = userEvent.setup();
    render(<BroadcastScreen id="live-1" />);
    await user.click(await screen.findByRole("button", { name: "End" }));
    const sheet = await screen.findByRole("dialog", { name: "End Your Live?" });
    expect(end).not.toHaveBeenCalled();
    await user.click(within(sheet).getByRole("button", { name: "Keep Going" }));
    await waitFor(() =>
      expect(
        screen.queryByRole("dialog", { name: "End Your Live?" }),
      ).toBeNull(),
    );
    expect(end).not.toHaveBeenCalled();
    await user.click(screen.getByRole("button", { name: "End" }));
    await user.click(
      within(
        await screen.findByRole("dialog", { name: "End Your Live?" }),
      ).getByRole("button", { name: "End Live" }),
    );
    await waitFor(() => expect(end).toHaveBeenCalledWith("live-1"));
    await waitFor(() =>
      expect(push).toHaveBeenCalledWith("/dashboard/live/go/live-1/summary"),
    );
  });

  it("a live that couldn't be ended says so and stays", async () => {
    const user = userEvent.setup();
    end.mockRejectedValue(new TypeError("Failed to fetch"));
    render(<BroadcastScreen id="live-1" />);
    await user.click(await screen.findByRole("button", { name: "End" }));
    await user.click(
      within(
        await screen.findByRole("dialog", { name: "End Your Live?" }),
      ).getByRole("button", { name: "End Live" }),
    );
    expect(await screen.findByText(/Couldn.t end your live/)).toBeVisible();
    expect(push).not.toHaveBeenCalled();
  });

  it("a live that already ended goes straight to the summary", async () => {
    get.mockResolvedValue(stream({ status: "ended" }));
    render(<BroadcastScreen id="live-1" />);
    await waitFor(() =>
      expect(replace).toHaveBeenCalledWith("/dashboard/live/go/live-1/summary"),
    );
  });

  it("someone else's stream says live is for designers", async () => {
    get.mockRejectedValue(new ApiError("not_found", "x", 404));
    render(<BroadcastScreen id="live-1" />);
    expect(
      await screen.findByText("Live is for designers and organisers"),
    ).toBeVisible();
    expectGlyph(document.body, Radio);
  });

  it("puts the next look and a clip in the control bar", async () => {
    get.mockResolvedValue(stream());
    comments.mockResolvedValue({ items: [], next_cursor: null });
    render(<BroadcastScreen id="live-1" />);
    const bar = await screen.findByRole("toolbar", {
      name: "Broadcast controls",
    });
    expect(
      within(bar).getByRole("button", { name: "Show next look" }),
    ).toBeInTheDocument();
    expect(
      within(bar).getByRole("button", { name: "Clip the last 30 seconds" }),
    ).toBeInTheDocument();
    expect(screen.getByTestId("runway-note")).toBeInTheDocument();
  });

  it("hides a comment and mutes its author", async () => {
    const user = userEvent.setup();
    comments.mockResolvedValue({
      items: [comment("c1", ade), comment("c3", kola, "Love the colours")],
      next_cursor: null,
    });
    render(<BroadcastScreen id="live-1" />);
    await user.click(
      await screen.findByRole("button", {
        name: "Hide Kola Studio’s comment",
      }),
    );
    await waitFor(() =>
      expect(hideComment).toHaveBeenCalledWith("live-1", "c3"),
    );
    expect(await screen.findByTestId("runway-note")).toHaveTextContent(
      "Comment hidden",
    );
    await user.click(screen.getByRole("button", { name: "Mute House of Adé" }));
    await waitFor(() => expect(mute).toHaveBeenCalledWith("live-1", ade.id));
    expect(await screen.findByTestId("runway-note")).toHaveTextContent(
      "Viewer muted",
    );
  });

  it("sets the running order from the host's looks", async () => {
    const user = userEvent.setup();
    render(<BroadcastScreen id="live-1" />);
    await user.click(
      await screen.findByRole("button", { name: "Running Order" }),
    );
    const sheet = await screen.findByRole("dialog", { name: "Running Order" });
    await user.click(
      await within(sheet).findByRole("button", { name: "Add Agbada Set" }),
    );
    await user.click(
      within(sheet).getByRole("button", { name: "Add Ankara Suit" }),
    );
    await user.click(
      within(sheet).getByRole("button", { name: "Move Ankara Suit up" }),
    );
    await user.click(within(sheet).getByRole("button", { name: "Save Order" }));
    await waitFor(() =>
      expect(setLooks).toHaveBeenCalledWith("live-1", ["p1", "p2"]),
    );
  });
});
