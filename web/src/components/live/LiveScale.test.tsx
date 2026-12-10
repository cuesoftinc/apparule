import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { LiveHighlight, LiveLook } from "@/models/entities/live";
import { ade, zainab } from "./fixtures";

const tryOn = vi.hoisted(() => ({ on: false }));
vi.mock("@/lib/try-on-link", () => ({
  get WEB_TRY_ON_ROUTE() {
    return tryOn.on;
  },
  tryOnHref: (id: string) => `/dashboard/try-on/${id}`,
}));

const looksRead = vi.fn();
const showLook = vi.fn();
const clip = vi.fn();
const highlights = vi.fn();
const postHighlight = vi.fn();
const discardHighlight = vi.fn();
vi.mock("@/models/repositories/live-scale-repo", () => ({
  liveScaleRepo: {
    looks: (...a: unknown[]) => looksRead(...a),
    showLook: (...a: unknown[]) => showLook(...a),
    clip: (...a: unknown[]) => clip(...a),
    highlights: (...a: unknown[]) => highlights(...a),
    postHighlight: (...a: unknown[]) => postHighlight(...a),
    discardHighlight: (...a: unknown[]) => discardHighlight(...a),
  },
}));

vi.mock("next/navigation", () => ({
  useRouter: () => ({ push: vi.fn(), back: vi.fn(), replace: vi.fn() }),
}));

import { useHostRunway } from "@/controllers/use-live-scale";
import {
  HighlightsPanel,
  LoadNotice,
  LiveLookCard,
  LookRail,
  RunwayControls,
  RunwayNote,
  TicketGate,
} from "./LiveScale";

function Runway({ startedAt }: { startedAt: string | null }) {
  const runway = useHostRunway("live-1", startedAt);
  return (
    <>
      <RunwayControls runway={runway} />
      <RunwayNote runway={runway} />
    </>
  );
}

const look = (n: number, patch: Partial<LiveLook> = {}): LiveLook => ({
  id: `look-${n}`,
  post_id: `post-${n}`,
  position: n - 1,
  shown_at: null,
  current: false,
  caption: `Look ${n}`,
  cover_url: null,
  designer: zainab,
  price_minor: 8500,
  currency: "GBP",
  orderable: true,
  try_on_ready: true,
  ...patch,
});

const clipOf = (
  n: number,
  patch: Partial<LiveHighlight> = {},
): LiveHighlight => ({
  id: `hl-${n}`,
  source: "host",
  start_s: 60 * n,
  end_s: 60 * n + 30,
  caption: "",
  status: "ready",
  post_id: null,
  created_at: "2026-12-09T12:00:00.000Z",
  ...patch,
});

beforeEach(() => {
  [
    looksRead,
    showLook,
    clip,
    highlights,
    postHighlight,
    discardHighlight,
  ].forEach((m) => m.mockReset());
  looksRead.mockResolvedValue([]);
  showLook.mockResolvedValue(undefined);
  clip.mockResolvedValue(clipOf(1));
  highlights.mockResolvedValue([]);
  postHighlight.mockResolvedValue(clipOf(1, { status: "posted" }));
  discardHighlight.mockResolvedValue(undefined);
});
afterEach(() => vi.useRealTimers());

describe("LookRail and LiveLookCard", () => {
  it("lists the running order and marks the look on the runway", () => {
    render(
      <LookRail
        looks={[
          look(1),
          look(2, { current: true }),
          look(3, { price_minor: null, currency: null, orderable: false }),
        ]}
        onOpen={() => undefined}
      />,
    );
    const items = screen.getAllByTestId("live-look");
    expect(items).toHaveLength(3);
    expect(items[1]).toHaveAttribute("aria-current", "true");
    expect(items[1]).toHaveTextContent("On the runway now");
    expect(items[0]).toHaveTextContent("£85");
    expect(items[2]).toHaveTextContent("Look");
  });

  it("draws nothing for an empty running order", () => {
    render(<LookRail looks={[]} onOpen={() => undefined} />);
    expect(screen.queryByTestId("live-look-rail")).toBeNull();
  });

  it("opens the tapped look", async () => {
    const onOpen = vi.fn();
    render(<LookRail looks={[look(1), look(2)]} onOpen={onOpen} />);
    await userEvent.click(screen.getAllByTestId("live-look")[1]);
    expect(onOpen).toHaveBeenCalledWith(
      expect.objectContaining({ id: "look-2" }),
    );
  });

  it("offers Order This for a priced look and the look's page for any", () => {
    render(<LiveLookCard look={look(1)} onClose={() => undefined} />);
    expect(screen.getByRole("link", { name: "Order This" })).toHaveAttribute(
      "href",
      "/p/post-1",
    );
    expect(screen.getByRole("link", { name: "Open Look" })).toHaveAttribute(
      "href",
      "/p/post-1",
    );
    expect(screen.getByText("£85")).toBeInTheDocument();
  });

  it("offers Try On only once the web Try On route exists and the look has a garment", () => {
    tryOn.on = false;
    const { rerender } = render(
      <LiveLookCard look={look(1)} onClose={() => undefined} />,
    );
    expect(screen.queryByRole("link", { name: "Try On" })).toBeNull();
    tryOn.on = true;
    rerender(<LiveLookCard look={look(1)} onClose={() => undefined} />);
    expect(screen.getByRole("link", { name: "Try On" })).toHaveAttribute(
      "href",
      "/dashboard/try-on/post-1",
    );
    rerender(
      <LiveLookCard
        look={look(1, { try_on_ready: false })}
        onClose={() => undefined}
      />,
    );
    expect(screen.queryByRole("link", { name: "Try On" })).toBeNull();
    tryOn.on = false;
  });

  it("offers no Order This for a look with no price", () => {
    render(
      <LiveLookCard
        look={look(3, { price_minor: null, currency: null, orderable: false })}
        onClose={() => undefined}
      />,
    );
    expect(screen.queryByRole("link", { name: "Order This" })).toBeNull();
    expect(screen.getByText("Not for sale yet")).toBeInTheDocument();
  });
});

describe("LoadNotice", () => {
  const load = (
    level: "normal" | "busy" | "heavy" | "overflow",
    chat: "open" | "followers" | "closed",
  ) => ({
    level,
    chat,
    poll_comments_ms: 3000,
    slow_mode_s: 3,
  });
  it("says nothing in a normal room", () => {
    render(<LoadNotice load={load("normal", "open")} />);
    expect(screen.queryByTestId("live-load-notice")).toBeNull();
  });
  it.each([
    ["busy", "open", "chat is slower"],
    ["heavy", "followers", "only followers and ticket holders"],
    ["overflow", "closed", "chat is closed"],
  ] as const)("says how a %s room narrows", (level, chat, text) => {
    render(<LoadNotice load={load(level, chat)} />);
    expect(screen.getByTestId("live-load-notice")).toHaveTextContent(text);
  });
});

describe("TicketGate", () => {
  it("sends the viewer to the event for a ticket", () => {
    render(
      <TicketGate
        title="Opening Night"
        eventId="event-9"
        back={{ label: "Back to runways", href: "/dashboard/live" }}
      />,
    );
    expect(screen.getByText("This show needs a ticket")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Get Ticket" })).toHaveAttribute(
      "href",
      "/dashboard/events/event-9",
    );
  });
});

describe("RunwayControls", () => {
  it("shows the look after the current one and wraps round", async () => {
    looksRead.mockResolvedValue([look(1), look(2, { current: true }), look(3)]);
    render(<Runway startedAt={null} />);
    await waitFor(() =>
      expect(screen.getByTestId("runway-note")).toHaveTextContent(
        "On the runway: Look 2",
      ),
    );
    await userEvent.click(
      screen.getByRole("button", { name: "Show next look" }),
    );
    expect(showLook).toHaveBeenCalledWith("live-1", "look-3");
    await waitFor(() =>
      expect(screen.getByTestId("runway-note")).toHaveTextContent(
        "Look shown to viewers",
      ),
    );
  });

  it("has nothing to show when the show lists no looks", () => {
    render(<Runway startedAt={null} />);
    expect(
      screen.getByRole("button", { name: "Show next look" }),
    ).toBeDisabled();
  });

  it("clips the last 30 seconds of a stream that began a minute ago", async () => {
    vi.spyOn(Date, "now").mockReturnValue(
      Date.parse("2026-12-09T12:01:00.000Z"),
    );
    render(<Runway startedAt="2026-12-09T12:00:00.000Z" />);
    await userEvent.click(
      screen.getByRole("button", { name: "Clip the last 30 seconds" }),
    );
    expect(clip).toHaveBeenCalledWith("live-1", 30, 60);
    await waitFor(() =>
      expect(screen.getByTestId("runway-note")).toHaveTextContent(
        "Clipping the last 30 seconds",
      ),
    );
    vi.restoreAllMocks();
  });

  it("says so when a clip fails", async () => {
    clip.mockRejectedValue(new Error("no"));
    render(<Runway startedAt={null} />);
    await userEvent.click(
      screen.getByRole("button", { name: "Clip the last 30 seconds" }),
    );
    await waitFor(() =>
      expect(screen.getByTestId("runway-note")).toHaveTextContent(/work/),
    );
  });
});

describe("HighlightsPanel", () => {
  it("draws nothing without highlights", async () => {
    render(<HighlightsPanel id="live-1" />);
    await waitFor(() => expect(highlights).toHaveBeenCalled());
    expect(screen.queryByTestId("live-highlights")).toBeNull();
  });

  it("posts a ready clip as a reel and keeps a clip still being cut from posting", async () => {
    highlights.mockResolvedValue([
      clipOf(1),
      clipOf(2, { status: "requested" }),
      clipOf(3, { status: "posted", post_id: "p" }),
    ]);
    render(<HighlightsPanel id="live-1" />);
    const buttons = await screen.findAllByRole("button", {
      name: "Post as Reel",
    });
    expect(buttons).toHaveLength(2);
    expect(buttons[0]).toBeEnabled();
    expect(buttons[1]).toBeDisabled();
    expect(screen.getByText(/Posted as a Reel/)).toBeInTheDocument();
    await userEvent.click(buttons[0]);
    expect(postHighlight).toHaveBeenCalledWith("live-1", "hl-1");
  });

  it("discards a clip and reports a failure", async () => {
    highlights.mockResolvedValue([clipOf(1)]);
    discardHighlight.mockRejectedValue(new Error("no"));
    render(<HighlightsPanel id="live-1" />);
    await userEvent.click(
      await screen.findByRole("button", { name: /Discard highlight/ }),
    );
    expect(await screen.findByRole("alert")).toHaveTextContent(/work/);
  });

  it("names an automatic pick", async () => {
    highlights.mockResolvedValue([clipOf(1, { source: "auto" })]);
    render(<HighlightsPanel id="live-1" />);
    expect(await screen.findByText("Picked for you")).toBeInTheDocument();
    expect(screen.getByText(/1:00 to 1:30/)).toBeInTheDocument();
  });
});

void ade;
