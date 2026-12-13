import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { act, render, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { ApiError } from "@/lib/api";
import { ToastProvider } from "@/components/dashboard/toast-context";
import { ROOM_POLL_MS } from "@/controllers/use-live";
import { ade, comment, stream, zainab } from "./fixtures";

const get = vi.fn();
const join = vi.fn();
const comments = vi.fn();
const send = vi.fn();
const react = vi.fn();
const follow = vi.fn();
const endLive = vi.fn();
const looksRead = vi.fn();
vi.mock("@/models/repositories/live-scale-repo", () => ({
  liveScaleRepo: { looks: (...a: unknown[]) => looksRead(...a) },
}));
vi.mock("@/models/repositories/live-repo", () => ({
  liveRepo: {
    stream: (...a: unknown[]) => get(...a),
    join: (...a: unknown[]) => join(...a),
    comments: (...a: unknown[]) => comments(...a),
    comment: (...a: unknown[]) => send(...a),
    react: (...a: unknown[]) => react(...a),
    end: (...a: unknown[]) => endLive(...a),
  },
  followRepo: { follow: (...a: unknown[]) => follow(...a), unfollow: vi.fn() },
}));
const fileReport = vi.fn();
vi.mock("@/models/repositories/moderation-repo", () => ({
  moderationRepo: {
    fileReport: (...a: unknown[]) => fileReport(...a),
    block: vi.fn(),
  },
}));
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({
    status: "signed_in",
    account: { username: "kiki.adeyemi", display_name: "Kiki Adeyemi" },
  }),
}));
const back = vi.fn();
const push = vi.fn();
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push, back, replace: vi.fn() }),
}));

import { LiveViewerScreen } from "./LiveViewerScreen";

const renderScreen = () =>
  render(
    <ToastProvider>
      <LiveViewerScreen id="live-1" />
    </ToastProvider>,
  );

const chat = () => [
  comment("c1", ade, "That Ankara suit is beautiful"),
  comment("c2"),
];

beforeEach(() => {
  looksRead.mockReset().mockResolvedValue([]);
  get.mockReset().mockResolvedValue(stream());
  join.mockReset().mockResolvedValue({ playback: { manifest_url: "/m.m3u8" } });
  comments.mockReset().mockResolvedValue({ items: chat(), next_cursor: null });
  send.mockReset();
  react.mockReset().mockResolvedValue(undefined);
  follow.mockReset().mockResolvedValue(undefined);
  back.mockReset();
  push.mockReset();
});

afterEach(() => vi.useRealTimers());

describe("LiveViewerScreen", () => {
  it("connects first: skeleton room with the Connecting banner", () => {
    get.mockReturnValue(new Promise(() => undefined));
    renderScreen();
    expect(screen.getByTestId("live-connecting")).toBeInTheDocument();
    expect(screen.getByTestId("room-banner")).toHaveTextContent(
      "Connecting to the live…",
    );
  });

  it("says the preview is unavailable on a test stream and mounts no player", async () => {
    join.mockResolvedValue({
      playback: {
        manifest_url: "https://fake.example/a.m3u8",
        unavailable: true,
      },
    });
    const { container } = renderScreen();
    expect(await screen.findByTestId("preview-unavailable")).toHaveTextContent(
      "Preview unavailable on test streams",
    );
    expect(container.ownerDocument.querySelector("video")).toBeNull();
  });

  it("shows no notice on a real stream", async () => {
    renderScreen();
    await screen.findByTestId("live-comments");
    expect(screen.queryByTestId("preview-unavailable")).toBeNull();
  });

  it("draws the live room: host, badge, count, chat, composer and the reactions", async () => {
    renderScreen();
    await screen.findByTestId("live-comments");
    const room = screen.getByTestId("live-card");
    // The host is in the header and signs the chat reply.
    expect(within(room).getAllByText("Atelier Zainab").length).toBe(2);
    expect(within(room).getByText("Ankara Fittings Live")).toBeVisible();
    expect(within(room).getByText("LIVE")).toBeVisible();
    expect(within(room).getByLabelText("1.2k watching")).toBeVisible();
    const lines = within(screen.getByTestId("live-comments")).getAllByRole(
      "listitem",
    );
    expect(lines).toHaveLength(2);
    expect(lines[1]).toHaveTextContent("Host");
    expect(lines[1]).toHaveTextContent("Five days, cut to your measurements.");
    expect(
      within(room).getByRole("textbox", { name: "Add a comment" }),
    ).toBeVisible();
    for (const name of ["Send a heart", "Send applause", "Send fire"]) {
      expect(
        within(room).getAllByRole("button", { name }).length,
      ).toBeGreaterThan(0);
    }
    expect(join).toHaveBeenCalledWith("live-1");
  });

  it("sends a comment, shows it at once and clears the box", async () => {
    const user = userEvent.setup();
    send.mockResolvedValue(comment("c3", ade, "Gorgeous"));
    renderScreen();
    const box = await screen.findByRole("textbox", { name: "Add a comment" });
    expect(screen.getByRole("button", { name: "Send comment" })).toBeDisabled();
    await user.type(box, "Gorgeous");
    await user.click(screen.getByRole("button", { name: "Send comment" }));
    expect(send).toHaveBeenCalledWith("live-1", "Gorgeous");
    expect(
      await within(screen.getByTestId("live-comments")).findByText("Gorgeous"),
    ).toBeVisible();
    expect(box).toHaveValue("");
  });

  it("says why a comment did not go", async () => {
    const user = userEvent.setup();
    send.mockRejectedValue(new ApiError("comments_off", "x", 409));
    renderScreen();
    await user.type(
      await screen.findByRole("textbox", { name: "Add a comment" }),
      "Hi",
    );
    await user.click(screen.getByRole("button", { name: "Send comment" }));
    expect(
      await screen.findByText("The host turned comments off"),
    ).toBeVisible();
  });

  it("a chat the host turned off shows no box", async () => {
    get.mockResolvedValue(stream({ comments_enabled: false }));
    renderScreen();
    expect(await screen.findByText("Comments are off")).toBeVisible();
    expect(screen.queryByRole("textbox", { name: "Add a comment" })).toBeNull();
  });

  it("the first to say hi when there is no chat yet", async () => {
    comments.mockResolvedValue({ items: [], next_cursor: null });
    renderScreen();
    expect(await screen.findByTestId("live-empty")).toHaveTextContent(
      "Be the first to say hi",
    );
  });

  it("a heart goes to the API", async () => {
    const user = userEvent.setup();
    renderScreen();
    await screen.findByTestId("live-card");
    const hearts = screen.getAllByRole("button", { name: "Send a heart" });
    await user.click(hearts[hearts.length - 1]);
    expect(react).toHaveBeenCalledWith("live-1", "heart");
    await user.click(screen.getByRole("button", { name: "Send fire" }));
    expect(react).toHaveBeenCalledWith("live-1", "fire");
  });

  it("the pinned look shows its price and opens the post", async () => {
    get.mockResolvedValue(
      stream({
        look: {
          post_id: "post-1",
          title: "Ankara Suit",
          price_minor: 8500,
          currency: "GBP",
        },
      }),
    );
    renderScreen();
    const look = await screen.findByTestId("live-look");
    expect(look).toHaveTextContent("Ankara Suit · £85");
    expect(look).toHaveAttribute("href", "/p/post-1");
  });

  it("a host you don't follow gets a Follow button, once", async () => {
    const user = userEvent.setup();
    get.mockResolvedValue(stream({ followed: false }));
    renderScreen();
    await user.click(await screen.findByRole("button", { name: "Follow" }));
    expect(follow).toHaveBeenCalledWith("atelier.zainab");
    await waitFor(() =>
      expect(screen.queryByRole("button", { name: "Follow" })).toBeNull(),
    );
  });

  it("Close leaves the room", async () => {
    const user = userEvent.setup();
    renderScreen();
    await user.click(await screen.findByRole("button", { name: "Close" }));
    expect(back.mock.calls.length + push.mock.calls.length).toBe(1);
  });

  it("reads the chat and the count again every three seconds and shows Reconnecting when that fails", async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    renderScreen();
    await screen.findByTestId("live-comments");
    get.mockResolvedValue(stream({ viewers: 1300 }));
    comments.mockResolvedValue({
      items: [...chat(), comment("c9", ade, "New line")],
      next_cursor: null,
    });
    await act(async () => {
      await vi.advanceTimersByTimeAsync(ROOM_POLL_MS + 50);
    });
    expect(await screen.findByLabelText("1.3k watching")).toBeVisible();
    expect(screen.getByText("New line")).toBeVisible();
    comments.mockRejectedValue(new TypeError("Failed to fetch"));
    await act(async () => {
      await vi.advanceTimersByTimeAsync(ROOM_POLL_MS + 50);
    });
    expect(await screen.findByTestId("room-banner")).toHaveTextContent(
      "Reconnecting…",
    );
  });

  it("the room turns into the ended screen when the stream ends", async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    renderScreen();
    await screen.findByTestId("live-comments");
    get.mockResolvedValue(stream({ status: "ended" }));
    await act(async () => {
      await vi.advanceTimersByTimeAsync(ROOM_POLL_MS + 50);
    });
    expect(await screen.findByTestId("live-ended")).toHaveTextContent(
      "This live has ended",
    );
  });

  it("an ended stream shows Replay and Back to Runways", async () => {
    get.mockResolvedValue(stream({ status: "ended" }));
    renderScreen();
    expect(await screen.findByTestId("live-ended")).toHaveTextContent(
      "This live has ended",
    );
    expect(screen.getByText("Replay")).toBeVisible();
    expect(
      screen.getByRole("link", { name: "Back to Runways" }),
    ).toHaveAttribute("href", "/dashboard/live");
    expect(join).not.toHaveBeenCalled();
  });

  it("a stream that already ended reads as ended too (410)", async () => {
    get.mockRejectedValue(new ApiError("live_ended", "x", 410));
    renderScreen();
    expect(await screen.findByText("This live has ended")).toBeVisible();
  });

  it("not live yet: a page with the start time and Remind Me that stays set", async () => {
    const user = userEvent.setup();
    get.mockResolvedValue(
      stream({
        status: "scheduled",
        scheduled_at: "2099-12-05T18:00:00Z",
        started_at: null,
      }),
    );
    renderScreen();
    expect(
      await screen.findByText("Atelier Zainab is not live yet"),
    ).toBeVisible();
    expect(
      screen.getByText(/The runway show starts Sat 5 Dec at 7 PM/),
    ).toBeVisible();
    await user.click(screen.getByRole("button", { name: "Remind Me" }));
    expect(
      await screen.findByText("We'll remind you when it begins"),
    ).toBeVisible();
    expect(screen.getByRole("button", { name: "Reminder Set" })).toBeVisible();
    expect(window.localStorage.getItem("apparule.live.remind.live-1")).toBe(
      "1",
    );
  });

  it("the host of a stream that never went live can end it from its page", async () => {
    const user = userEvent.setup();
    endLive.mockResolvedValue(undefined);
    get.mockResolvedValue(
      stream({
        status: "preparing",
        started_at: null,
        host: { ...zainab, username: "kiki.adeyemi" },
      }),
    );
    renderScreen();
    expect(await screen.findByText("Your stream is not live")).toBeVisible();
    expect(screen.queryByRole("button", { name: "Remind Me" })).toBeNull();
    await user.click(screen.getByRole("button", { name: "End Live Stream" }));
    expect(endLive).toHaveBeenCalledWith("live-1");
  });

  it("a blocked or cut stream isn't available", async () => {
    get.mockRejectedValue(new ApiError("not_found", "x", 404));
    renderScreen();
    expect(
      await screen.findByText("This stream isn't available"),
    ).toBeVisible();
    expect(
      screen.getByRole("link", { name: "Browse Runways" }),
    ).toHaveAttribute("href", "/dashboard/live");
  });

  it("More reports the live stream, then offers Block of the host", async () => {
    fileReport.mockReset().mockResolvedValue({ id: "r1" });
    renderScreen();
    await screen.findByTestId("live-comments");
    await userEvent.click(screen.getByRole("button", { name: "More" }));
    expect(
      screen.getByRole("dialog", { name: "Report Live Stream" }),
    ).toBeInTheDocument();
    await userEvent.click(screen.getByRole("radio", { name: "Spam or scam" }));
    await userEvent.click(
      screen.getByRole("button", { name: "Submit Report" }),
    );
    expect(fileReport).toHaveBeenCalledWith(
      "live",
      "live-1",
      "spam",
      undefined,
    );
    expect(
      await screen.findByRole("button", { name: "Block Atelier Zainab" }),
    ).toBeInTheDocument();
  });

  it("a viewer's chat line is reported as a live comment; the host's is not", async () => {
    fileReport.mockReset().mockResolvedValue({ id: "r2" });
    renderScreen();
    await screen.findByTestId("live-comments");
    expect(
      screen.queryByRole("button", { name: "Report Atelier Zainab's comment" }),
    ).toBeNull();
    await userEvent.click(
      screen.getByRole("button", { name: "Report House of Adé's comment" }),
    );
    expect(
      screen.getByRole("dialog", { name: "Report Comment" }),
    ).toBeInTheDocument();
    await userEvent.click(
      screen.getByRole("radio", { name: "Hate or harassment" }),
    );
    await userEvent.click(
      screen.getByRole("button", { name: "Submit Report" }),
    );
    expect(fileReport).toHaveBeenCalledWith(
      "live",
      "live_comment:c1",
      "harassment",
      undefined,
    );
    expect(
      await screen.findByRole("button", { name: "Block House of Adé" }),
    ).toBeInTheDocument();
  });

  it("Report then Block on the stream leaves the room, as Block does", async () => {
    fileReport.mockReset().mockResolvedValue({ id: "r3" });
    renderScreen();
    await screen.findByTestId("live-comments");
    await userEvent.click(screen.getByRole("button", { name: "More" }));
    await userEvent.click(screen.getByRole("radio", { name: "Spam or scam" }));
    await userEvent.click(
      screen.getByRole("button", { name: "Submit Report" }),
    );
    await userEvent.click(
      await screen.findByRole("button", { name: "Block Atelier Zainab" }),
    );
    await userEvent.click(
      within(
        screen.getByRole("dialog", { name: "Block Atelier Zainab?" }),
      ).getByRole("button", { name: "Block Atelier Zainab" }),
    );
    await waitFor(() =>
      expect(back.mock.calls.length + push.mock.calls.length).toBe(1),
    );
  });

  it("blocking a commenter takes their lines out of the chat at once", async () => {
    fileReport.mockReset().mockResolvedValue({ id: "r4" });
    renderScreen();
    await screen.findByTestId("live-comments");
    expect(
      screen.getByRole("button", { name: "Report House of Adé's comment" }),
    ).toBeInTheDocument();
    await userEvent.click(
      screen.getByRole("button", { name: "Report House of Adé's comment" }),
    );
    await userEvent.click(
      screen.getByRole("radio", { name: "Hate or harassment" }),
    );
    await userEvent.click(
      screen.getByRole("button", { name: "Submit Report" }),
    );
    await userEvent.click(
      await screen.findByRole("button", { name: "Block House of Adé" }),
    );
    await userEvent.click(
      within(
        screen.getByRole("dialog", { name: "Block House of Adé?" }),
      ).getByRole("button", { name: "Block House of Adé" }),
    );
    await waitFor(() =>
      expect(
        screen.queryByRole("button", {
          name: "Report House of Adé's comment",
        }),
      ).toBeNull(),
    );
    expect(back).not.toHaveBeenCalled();
    expect(push).not.toHaveBeenCalled();
  });

  it("sends a viewer with no ticket to the gate, with the event to buy from", async () => {
    join.mockRejectedValue(
      new ApiError("forbidden", "x", 403, {
        reason: "ticket_required",
        event_id: "event-9",
      }),
    );
    renderScreen();
    expect(await screen.findByTestId("live-ticket")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Get Ticket" })).toHaveAttribute(
      "href",
      "/dashboard/events/event-9",
    );
    expect(screen.queryByTestId("live-connecting")).toBeNull();
  });

  it("shows the running order over the room and opens a look from it", async () => {
    looksRead.mockResolvedValue([
      {
        id: "look-1",
        post_id: "post-1",
        position: 0,
        shown_at: null,
        current: true,
        caption: "Ankara Suit",
        cover_url: null,
        designer: ade,
        price_minor: 8500,
        currency: "GBP",
        orderable: true,
      },
    ]);
    renderScreen();
    await userEvent.click(await screen.findByTestId("live-look"));
    expect(screen.getByTestId("live-look-card")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Order This" })).toHaveAttribute(
      "href",
      "/p/post-1",
    );
    await userEvent.click(screen.getByRole("button", { name: "Close look" }));
    expect(screen.queryByTestId("live-look-card")).toBeNull();
  });

  it("closes the chat input when a very full room closes chat", async () => {
    get.mockResolvedValue(
      stream({
        load: {
          level: "overflow",
          chat: "closed",
          poll_comments_ms: 15000,
          slow_mode_s: 30,
        },
      }),
    );
    join.mockResolvedValue({
      playback: { manifest_url: "/m.m3u8" },
      load: {
        level: "overflow",
        chat: "closed",
        poll_comments_ms: 15000,
        slow_mode_s: 30,
      },
    });
    renderScreen();
    expect(await screen.findByTestId("live-load-notice")).toHaveTextContent(
      "chat is closed",
    );
    expect(screen.queryByLabelText("Add a comment")).toBeNull();
    expect(
      screen.getByText("Chat is closed in this full room"),
    ).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Send comment" })).toBeDisabled();
  });
});
