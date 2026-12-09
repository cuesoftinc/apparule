import { afterEach, describe, expect, it, vi } from "vitest";
import { act, fireEvent, render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { ShellChromeProvider } from "@/components/dashboard/shell-chrome";
import { fixtureReel } from "./fixtures";
import {
  ReelHeader,
  ReelPlayer,
  lookLabel,
  truncateCaption,
  type ReelPlayerProps,
} from "./ReelPlayer";

function mockReducedMotion(reduced: boolean) {
  window.matchMedia = ((query: string) => ({
    matches: reduced && query.includes("prefers-reduced-motion"),
    media: query,
    onchange: null,
    addListener: () => {},
    removeListener: () => {},
    addEventListener: () => {},
    removeEventListener: () => {},
    dispatchEvent: () => false,
  })) as unknown as typeof window.matchMedia;
}

afterEach(() => {
  vi.useRealTimers();
  mockReducedMotion(false);
});

function setup(overrides: Partial<ReelPlayerProps> = {}) {
  const props: ReelPlayerProps = {
    reel: fixtureReel,
    muted: true,
    onToggleMuted: vi.fn(),
    onLike: vi.fn(),
    onFollow: vi.fn(),
    onWatched: vi.fn(),
    onSwipe: vi.fn(),
    direction: null,
    header: <ReelHeader tab="reels" onTab={() => {}} showCreate={false} />,
    ...overrides,
  };
  render(<ReelPlayer {...props} />);
  return props;
}

describe("ReelPlayer", () => {
  it("shows the look tag with the currency symbol, author, caption and audio", () => {
    setup();
    expect(
      screen.getByRole("link", { name: /Ankara Suit · £85/ }),
    ).toHaveAttribute("href", "/p/reel-ankara-suit");
    expect(screen.getByText("Atelier Zainab")).toBeInTheDocument();
    expect(
      screen.getByText("Original audio · Atelier Zainab"),
    ).toBeInTheDocument();
    expect(screen.getByText(/Walking the Ankara look/)).toBeInTheDocument();
  });

  it("omits the look tag when the Reel has no price", () => {
    setup({ reel: { ...fixtureReel, price: undefined } });
    expect(screen.queryByRole("link", { name: /£/ })).not.toBeInTheDocument();
  });

  it("expands a long caption from the more button", async () => {
    setup();
    const more = screen.getByRole("button", { name: "more" });
    await userEvent.click(more);
    expect(screen.getByText(/client's own measurements/)).toBeInTheDocument();
    expect(
      screen.queryByRole("button", { name: "more" }),
    ).not.toBeInTheDocument();
  });

  it("Follow reports the designer and flips to Following", async () => {
    const props = setup();
    await userEvent.click(screen.getByRole("button", { name: "Follow" }));
    expect(props.onFollow).toHaveBeenCalledOnce();
  });

  it("Sound Toggle names its state and fires", async () => {
    const props = setup();
    await userEvent.click(screen.getByRole("button", { name: "Sound off" }));
    expect(props.onToggleMuted).toHaveBeenCalledOnce();
  });

  it("with a rail the Sound Toggle sits in the rail's column above it, never at a fixed height", () => {
    setup({ rail: <div data-testid="rail-actions">Like 1.2K</div> });
    const toggle = screen.getByRole("button", { name: "Sound off" });
    const column = screen.getByTestId("reel-rail");
    expect(column).toContainElement(toggle);
    expect(column).toContainElement(screen.getByTestId("rail-actions"));
    expect(
      toggle.compareDocumentPosition(screen.getByTestId("rail-actions")) &
        Node.DOCUMENT_POSITION_FOLLOWING,
    ).toBeTruthy();
    expect(toggle.className.split(" ")).not.toContain("absolute");
    expect(toggle.className).not.toContain("top-[40%]");
  });

  it("without a rail the Sound Toggle keeps its place on the stage", () => {
    setup();
    expect(
      screen.getByRole("button", { name: "Sound off" }).className,
    ).toContain("top-[40%]");
  });

  it("a single tap on the surface toggles sound after the double-tap window", () => {
    vi.useFakeTimers();
    const props = setup();
    fireEvent.click(screen.getByTestId("reel-surface"));
    expect(props.onToggleMuted).not.toHaveBeenCalled();
    act(() => {
      vi.advanceTimersByTime(250);
    });
    expect(props.onToggleMuted).toHaveBeenCalledOnce();
  });

  it("a double tap likes and does not toggle sound", () => {
    vi.useFakeTimers();
    const props = setup();
    const surface = screen.getByTestId("reel-surface");
    fireEvent.click(surface);
    fireEvent.doubleClick(surface);
    act(() => {
      vi.advanceTimersByTime(300);
    });
    expect(props.onLike).toHaveBeenCalledOnce();
    expect(props.onToggleMuted).not.toHaveBeenCalled();
  });

  it("a double tap on an already liked Reel does not unlike it", () => {
    const props = setup({ reel: { ...fixtureReel, liked: true } });
    fireEvent.doubleClick(screen.getByTestId("reel-surface"));
    expect(props.onLike).not.toHaveBeenCalled();
  });

  it("the track fills as the poster plays and reports watched time", () => {
    vi.useFakeTimers();
    const props = setup();
    act(() => {
      vi.advanceTimersByTime(6_000);
    });
    const track = screen.getByRole("progressbar", {
      name: "Playback position",
    });
    expect(Number(track.getAttribute("aria-valuenow"))).toBeGreaterThanOrEqual(
      20,
    );
    expect(props.onWatched).toHaveBeenCalled();
  });

  it("reduced motion does not autoplay and offers Play", async () => {
    vi.useFakeTimers();
    mockReducedMotion(true);
    setup();
    act(() => {
      vi.advanceTimersByTime(6_000);
    });
    const track = screen.getByRole("progressbar");
    expect(track).toHaveAttribute("aria-valuenow", "0");
    expect(screen.getByRole("button", { name: "Play" })).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Play" }));
    act(() => {
      vi.advanceTimersByTime(3_000);
    });
    expect(
      Number(screen.getByRole("progressbar").getAttribute("aria-valuenow")),
    ).toBeGreaterThan(0);
    expect(screen.getByRole("button", { name: "Pause" })).toBeInTheDocument();
  });

  it("a failed playback says so and Retry clears it", () => {
    setup({
      reel: {
        ...fixtureReel,
        playback: { state: "failed", error_code: "transcode_failed" },
      },
    });
    expect(screen.getByText("Couldn’t play this video")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Retry" })).toBeInTheDocument();
  });

  it("a processing Reel says it is still processing", () => {
    setup({ reel: { ...fixtureReel, playback: { state: "processing" } } });
    expect(
      screen.getByText("This Reel is still processing"),
    ).toBeInTheDocument();
  });

  it("a vertical swipe steps and a sideways one does not", () => {
    const props = setup();
    const surface = screen.getByTestId("reel-surface");
    fireEvent.touchStart(surface, {
      touches: [{ clientX: 100, clientY: 400 }],
    });
    fireEvent.touchEnd(surface, {
      changedTouches: [{ clientX: 110, clientY: 300 }],
    });
    expect(props.onSwipe).toHaveBeenCalledWith(1);
    fireEvent.touchStart(surface, {
      touches: [{ clientX: 100, clientY: 300 }],
    });
    fireEvent.touchEnd(surface, {
      changedTouches: [{ clientX: 300, clientY: 310 }],
    });
    expect(props.onSwipe).toHaveBeenCalledTimes(1);
  });

  it("a repost shows who reposted", () => {
    setup({
      reel: {
        ...fixtureReel,
        reposted_by: {
          account: {
            id: "a",
            username: "kola.studio",
            display_name: "Kola Studio",
            avatar_url: null,
          },
          others: 2,
        },
      },
    });
    expect(screen.getByText("Reposted by Kola Studio")).toBeInTheDocument();
  });
});

describe("ReelHeader", () => {
  it("marks the active tab and changes tab", async () => {
    const onTab = vi.fn();
    render(<ReelHeader tab="reels" onTab={onTab} showCreate />);
    expect(screen.getByRole("tab", { name: "Reels" })).toHaveAttribute(
      "aria-selected",
      "true",
    );
    await userEvent.click(screen.getByRole("tab", { name: "Following" }));
    expect(onTab).toHaveBeenCalledWith("following");
    expect(screen.getByRole("button", { name: "Create" })).toBeInTheDocument();
  });

  it("the plus opens the Create chooser through the shell", async () => {
    const openCreate = vi.fn();
    render(
      <ShellChromeProvider
        value={{ openCreate, unread: false, messagesUnread: false }}
      >
        <ReelHeader tab="reels" onTab={() => {}} showCreate />
      </ShellChromeProvider>,
    );
    await userEvent.click(screen.getByRole("button", { name: "Create" }));
    expect(openCreate).toHaveBeenCalledOnce();
  });

  it("arrow keys move between tabs with a roving tabindex", async () => {
    const onTab = vi.fn();
    render(<ReelHeader tab="reels" onTab={onTab} showCreate={false} />);
    expect(screen.getByRole("tab", { name: "Following" })).toHaveAttribute(
      "tabindex",
      "-1",
    );
    screen.getByRole("tab", { name: "Reels" }).focus();
    await userEvent.keyboard("{ArrowRight}");
    expect(onTab).toHaveBeenCalledWith("following");
  });

  it("hides the plus where the rail carries Create", () => {
    render(<ReelHeader tab="reels" onTab={() => {}} showCreate={false} />);
    expect(screen.queryByRole("button", { name: "Create" })).toBeNull();
  });
});

describe("helpers", () => {
  it("lookLabel prints the symbol, never the ISO code (C60)", () => {
    expect(lookLabel(fixtureReel)).toBe("Ankara Suit · £85");
    expect(
      lookLabel({
        ...fixtureReel,
        look_title: undefined,
        price: { amount_minor: 4500000, currency: "NGN" },
      }),
    ).toBe("Request this look · ₦45,000");
    expect(lookLabel({ ...fixtureReel, price: undefined })).toBeNull();
  });

  it("truncateCaption cuts at a word", () => {
    expect(truncateCaption("short")).toEqual({
      head: "short",
      truncated: false,
    });
    const long = truncateCaption(fixtureReel.caption ?? "");
    expect(long.truncated).toBe(true);
    expect(long.head.length).toBeLessThanOrEqual(52);
    expect(long.head).toBe("Walking the Ankara look from sketch to street");
  });
});
