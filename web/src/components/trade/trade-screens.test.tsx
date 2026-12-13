// The event press, collection and replay screens draw what their hooks load.
import { noMorePages } from "@/components/ui/fixtures";
import { fireEvent, render, screen } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { CollectionScreen } from "./CollectionScreen";
import { EventPressScreen } from "./EventPressScreen";
import { ReplaysScreen } from "./ReplaysScreen";

vi.mock("next/navigation", () => ({
  useRouter: () => ({ push: vi.fn(), back: vi.fn() }),
}));

const hooks = vi.hoisted(() => ({
  useEventPress: vi.fn(),
  useCollection: vi.fn(),
  usePressReplays: vi.fn(),
}));
vi.mock("@/controllers/use-trade", () => hooks);
vi.mock("@/components/media/use-hls", () => ({
  useHlsSupported: () => false,
}));

const ready = <T,>(data: T) => ({ status: "ready" as const, data });

beforeEach(() => vi.clearAllMocks());

describe("EventPressScreen", () => {
  it("lets the host approve and decline a request", () => {
    const decide = vi.fn();
    hooks.useEventPress.mockReturnValue({
      state: ready([]),
      reload: vi.fn(),
      isHost: true,
      busy: false,
      failure: null,
      decide,
      items: [
        {
          id: "a1",
          state: "requested",
          note: "Covering the show",
          press: {
            outlet: "Vogue Africa",
            person: { display_name: "Ada" },
            verification: { status: "unverified" },
          },
        },
      ],
    });
    render(<EventPressScreen id="e1" />);
    expect(screen.getByText("Vogue Africa")).toBeTruthy();
    expect(
      screen.getByText("Ada · Not verified · Covering the show"),
    ).toBeTruthy();
    fireEvent.click(screen.getByRole("button", { name: "Approve" }));
    expect(decide).toHaveBeenCalledWith("a1", true);
    fireEvent.click(screen.getByRole("button", { name: "Decline" }));
    expect(decide).toHaveBeenCalledWith("a1", false);
  });

  it("lets a press account send a request", () => {
    const request = vi.fn().mockResolvedValue(true);
    hooks.useEventPress.mockReturnValue({
      state: ready(null),
      reload: vi.fn(),
      isHost: false,
      busy: false,
      failure: null,
      items: [],
      request,
    });
    render(<EventPressScreen id="e1" />);
    fireEvent.change(screen.getByLabelText("Note for the Organiser"), {
      target: { value: " hello " },
    });
    fireEvent.click(screen.getByRole("button", { name: "Send Request" }));
    expect(request).toHaveBeenCalledWith("hello");
  });
});

describe("CollectionScreen", () => {
  it("locks prices and starts an inquiry", () => {
    const start = vi.fn().mockResolvedValue({});
    hooks.useCollection.mockReturnValue({
      state: ready({
        designer: { username: "kiki", display_name: "Kiki" },
        terms: {
          enabled: true,
          min_order_units: 6,
          lead_time_days: 30,
          terms: "",
        },
        looks: [
          {
            post_id: "l1",
            caption: "Wrap Dress",
            price_minor: null,
            currency: "USD",
            min_units: 6,
          },
        ],
        prices_locked: true,
      }),
      reload: vi.fn(),
      busy: false,
      failure: null,
      start,
    });
    render(<CollectionScreen username="kiki" />);
    expect(screen.getByText("Wrap Dress")).toBeTruthy();
    expect(
      screen.getByText("Prices show once your buyer account is verified"),
    ).toBeTruthy();
    fireEvent.change(screen.getByLabelText("Subject"), {
      target: { value: "Minimums" },
    });
    fireEvent.change(screen.getByLabelText("Your Message"), {
      target: { value: "What are they?" },
    });
    fireEvent.click(screen.getByRole("button", { name: /send/i }));
    expect(start).toHaveBeenCalledWith("Minimums", "What are they?");
  });
});

describe("ReplaysScreen", () => {
  const replay = (state: string) => ({
    id: "r1",
    caption: "Opening Night",
    designer: { username: "kiki", display_name: "Kiki" },
    duration_ms: 1000,
    playback: {
      state,
      manifest_url: state === "ready" ? "https://x/index.m3u8" : undefined,
    },
  });

  it("says a processing replay is not ready", () => {
    hooks.usePressReplays.mockReturnValue({
      state: ready([replay("processing")]),
      reload: vi.fn(),
      more: noMorePages,
    });
    render(<ReplaysScreen />);
    fireEvent.click(screen.getByText("Opening Night"));
    expect(screen.getByText("This replay is still processing")).toBeTruthy();
  });

  it("says a browser without HLS cannot play it", () => {
    hooks.usePressReplays.mockReturnValue({
      state: ready([replay("ready")]),
      reload: vi.fn(),
      more: noMorePages,
    });
    render(<ReplaysScreen />);
    fireEvent.click(screen.getByText("Opening Night"));
    expect(screen.queryByTestId("replay-video")).toBeNull();
    expect(screen.getByText(/can’t play replays yet/)).toBeTruthy();
  });

  it("shows the locked line to unverified press", () => {
    hooks.usePressReplays.mockReturnValue({
      state: { status: "denied", reason: "designer_required" },
      reload: vi.fn(),
      more: noMorePages,
    });
    render(<ReplaysScreen />);
    expect(
      screen.getByText(
        "Early access opens once staff verify your press account",
      ),
    ).toBeTruthy();
  });
});
