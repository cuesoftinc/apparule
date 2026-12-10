import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { ApiError } from "@/lib/api";
import { CapabilitiesProvider } from "@/controllers/use-capabilities";
import { ALL_CAPABILITIES } from "@/models/entities/capabilities";
import { layoutOf, aspectOf, columnsOf } from "@/components/ui/test-layout";
import { ade, liveHome, stream, week } from "./fixtures";

const home = vi.fn();
const weeks = vi.fn();
vi.mock("@/models/repositories/live-repo", () => ({
  liveRepo: { home: (...a: unknown[]) => home(...a) },
  fashionWeeksRepo: { list: (...a: unknown[]) => weeks(...a) },
}));

const push = vi.fn();
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push, back: vi.fn(), replace: vi.fn() }),
}));

import { RunwaysScreen } from "./RunwaysScreen";

beforeEach(() => {
  home.mockReset().mockResolvedValue(liveHome());
  weeks.mockReset().mockResolvedValue({ items: [week()] });
});

const replay = {
  id: "reel-9",
  caption: "Aso Oke Runway Show",
  designer: ade,
  view_count: 640,
  created_at: "2026-12-04T18:00:00.000Z",
  playback: { poster_url: null },
};

const liveOff = { ...ALL_CAPABILITIES, live: false };

describe("RunwaysScreen with live off", () => {
  it("keeps the replays and the fashion week, drops Live Now and Upcoming, and says live is not available", async () => {
    home.mockResolvedValue(
      liveHome({
        upcoming: [stream({ id: "up-1", status: "scheduled" })],
        replays: [replay],
      }),
    );
    render(
      <CapabilitiesProvider initial={liveOff}>
        <RunwaysScreen />
      </CapabilitiesProvider>,
    );
    const tiles = await screen.findAllByTestId("live-tile");
    expect(tiles).toHaveLength(1);
    expect(tiles[0]).toHaveAttribute("data-kind", "replay");
    expect(tiles[0]).toHaveAttribute("href", "/p/reel-9");
    expect(
      screen.getByRole("heading", {
        name: "Live isn’t available on this site yet",
      }),
    ).toBeInTheDocument();
    expect(screen.queryByRole("region", { name: "Live Now" })).toBeNull();
    expect(screen.queryByRole("region", { name: "Upcoming" })).toBeNull();
    expect(screen.queryByRole("button", { name: "Live Now" })).toBeNull();
    expect(screen.queryByRole("button", { name: "Upcoming" })).toBeNull();
    expect(screen.getByRole("button", { name: "Replays" })).toBeInTheDocument();
    expect(screen.getByTestId("fashion-week-card")).toBeInTheDocument();
  });

  it("an address that asks for Live Now opens on All, not on a part that is off", async () => {
    home.mockResolvedValue(liveHome({ replays: [replay] }));
    render(
      <CapabilitiesProvider initial={liveOff}>
        <RunwaysScreen initial="live" />
      </CapabilitiesProvider>,
    );
    await screen.findAllByTestId("live-tile");
    expect(screen.getByRole("button", { name: "All" })).toHaveAttribute(
      "aria-pressed",
      "true",
    );
    expect(screen.queryByTestId("live-tile")).not.toHaveAttribute(
      "data-kind",
      "live",
    );
  });

  it("the Replays chip lists only replays, with no quiet state above them", async () => {
    const user = userEvent.setup();
    home.mockResolvedValue(liveHome({ replays: [replay] }));
    render(
      <CapabilitiesProvider initial={liveOff}>
        <RunwaysScreen />
      </CapabilitiesProvider>,
    );
    await screen.findAllByTestId("live-tile");
    await user.click(screen.getByRole("button", { name: "Replays" }));
    expect(screen.getAllByTestId("live-tile")).toHaveLength(1);
    expect(
      screen.queryByText("Live isn’t available on this site yet"),
    ).toBeNull();
  });

  it("with no replay and no week the page is the quiet state, not No runways right now", async () => {
    home.mockResolvedValue(liveHome());
    weeks.mockResolvedValue({ items: [] });
    render(
      <CapabilitiesProvider initial={liveOff}>
        <RunwaysScreen />
      </CapabilitiesProvider>,
    );
    expect(
      await screen.findByRole("heading", {
        name: "Live isn’t available on this site yet",
      }),
    ).toBeInTheDocument();
    expect(screen.queryByText("No runways right now")).toBeNull();
    expect(screen.queryByTestId("live-tile")).toBeNull();
  });

  it("with live on nothing changes: Live Now tiles and both chips stay", async () => {
    render(
      <CapabilitiesProvider initial={ALL_CAPABILITIES}>
        <RunwaysScreen />
      </CapabilitiesProvider>,
    );
    expect(await screen.findAllByTestId("live-tile")).toHaveLength(2);
    expect(
      screen.getByRole("button", { name: "Live Now" }),
    ).toBeInTheDocument();
    expect(
      screen.queryByText("Live isn’t available on this site yet"),
    ).toBeNull();
  });
});

describe("RunwaysScreen", () => {
  it("shows a skeleton under the chips while it loads", async () => {
    home.mockReturnValue(new Promise(() => undefined));
    render(<RunwaysScreen />);
    expect(screen.getByTestId("runways")).toHaveAttribute(
      "data-state",
      "loading",
    );
    expect(screen.getByTestId("runways-skeleton")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Live Now" })).toHaveAttribute(
      "aria-disabled",
      "true",
    );
  });

  it("lists Live Now as tiles and one fashion week", async () => {
    render(<RunwaysScreen />);
    const tiles = await screen.findAllByTestId("live-tile");
    expect(tiles).toHaveLength(2);
    expect(tiles[0]).toHaveAttribute("href", "/dashboard/live/live-1");
    expect(tiles[0]).toHaveTextContent("Atelier Zainab");
    expect(tiles[0]).toHaveTextContent("Ankara Fittings Live");
    expect(tiles[0]).toHaveTextContent("1.2k");
    expect(tiles[0]).toHaveTextContent("LIVE");
    const card = screen.getByTestId("fashion-week-card");
    expect(card).toHaveTextContent("Africa Fashion Week Nigeria");
    expect(card).toHaveTextContent("Lagos · 12 to 13 Dec 2099");
    expect(card).toHaveTextContent("4 runways · 3 events");
    expect(card).toHaveAttribute(
      "href",
      "/dashboard/fashion-weeks/africa-fashion-week-nigeria",
    );
  });

  it("a chip narrows to one kind and says so when it is empty", async () => {
    const user = userEvent.setup();
    render(<RunwaysScreen />);
    await screen.findAllByTestId("live-tile");
    await user.click(screen.getByRole("button", { name: "Upcoming" }));
    expect(screen.getByRole("button", { name: "Upcoming" })).toHaveAttribute(
      "aria-pressed",
      "true",
    );
    expect(screen.queryAllByTestId("live-tile")).toHaveLength(0);
    expect(screen.getByText("No upcoming runways yet")).toBeInTheDocument();
    expect(screen.queryByTestId("fashion-week-card")).not.toBeInTheDocument();
  });

  it("See All on a section picks that chip; upcoming tiles carry the date", async () => {
    const user = userEvent.setup();
    home.mockResolvedValue(
      liveHome({
        upcoming: [
          stream({
            id: "up-1",
            status: "scheduled",
            scheduled_at: "2099-12-12T18:00:00Z",
          }),
        ],
      }),
    );
    render(<RunwaysScreen />);
    await screen.findAllByTestId("live-tile");
    const upcoming = screen.getByRole("region", { name: "Upcoming" });
    expect(within(upcoming).getByTestId("live-tile")).toHaveTextContent(
      "Sat 12 Dec · 7 PM",
    );
    await user.click(
      within(screen.getByRole("region", { name: "Live Now" })).getByRole(
        "button",
        { name: /See All/ },
      ),
    );
    expect(screen.getByRole("button", { name: "Live Now" })).toHaveAttribute(
      "aria-pressed",
      "true",
    );
    expect(screen.queryByRole("region", { name: "Upcoming" })).toBeNull();
  });

  it("opens on the chip the address asks for", async () => {
    render(<RunwaysScreen initial="replays" />);
    expect(await screen.findByText("No replays yet")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Replays" })).toHaveAttribute(
      "aria-pressed",
      "true",
    );
  });

  it("says there is nothing when no stream and no week exists", async () => {
    home.mockResolvedValue(liveHome({ now: [] }));
    weeks.mockResolvedValue({ items: [] });
    render(<RunwaysScreen />);
    expect(await screen.findByText("No runways right now")).toBeInTheDocument();
    expect(
      screen.getByRole("link", { name: "Browse Fashion Weeks" }),
    ).toHaveAttribute("href", "/dashboard/fashion-weeks");
    expect(screen.getByTestId("runways")).toHaveAttribute(
      "data-state",
      "empty",
    );
  });

  it("an error reads in plain words and Try Again loads again", async () => {
    const user = userEvent.setup();
    home.mockRejectedValueOnce(new ApiError("internal", "x", 500));
    render(<RunwaysScreen />);
    expect(
      await screen.findByText("Couldn't load runways"),
    ).toBeInTheDocument();
    await user.click(screen.getByRole("button", { name: "Try Again" }));
    expect(await screen.findAllByTestId("live-tile")).toHaveLength(2);
    expect(home).toHaveBeenCalledTimes(2);
  });

  it("an offline failure says so with the offline kind", async () => {
    home.mockRejectedValueOnce(new TypeError("Failed to fetch"));
    render(<RunwaysScreen />);
    const alert = await screen.findByRole("alert");
    expect(alert).toHaveAttribute("data-state", "offline");
  });

  it("the page still shows the runways when the weeks fail", async () => {
    weeks.mockRejectedValue(new ApiError("internal", "x", 500));
    render(<RunwaysScreen />);
    expect(await screen.findAllByTestId("live-tile")).toHaveLength(2);
    expect(screen.queryByTestId("fashion-week-card")).not.toBeInTheDocument();
  });
});

describe("RunwaysScreen skeleton matches the loaded page (R35)", () => {
  const tileList = (list: Element) => [
    ...list.querySelectorAll('[role="listitem"]'),
  ];

  it("the tile grid, the tile shape and the week row are the loaded ones", async () => {
    home.mockReturnValue(new Promise(() => undefined));
    const loading = render(<RunwaysScreen />);
    const skeleton = screen.getByTestId("runways-skeleton");
    const skeletonGrid = layoutOf(
      skeleton.querySelector('[role="list"]'),
      tileList,
    );
    const skeletonWeeks = skeleton.querySelector("ul");
    const skeletonWeek = skeleton.querySelector(
      '[data-testid="fashion-week-card-skeleton"]',
    );
    const skeletonCover = aspectOf(skeletonWeek!.firstElementChild);
    loading.unmount();

    home
      .mockReset()
      .mockResolvedValue(
        liveHome({ upcoming: [stream({ id: "up-1", status: "scheduled" })] }),
      );
    render(<RunwaysScreen />);
    const tile = (await screen.findAllByTestId("live-tile"))[0]!;
    const loadedGrid = layoutOf(tile.closest('[role="list"]'), tileList);
    const card = (await screen.findAllByTestId("fashion-week-card"))[0]!;
    const loadedWeeks = card.closest("ul");

    expect(skeletonGrid.columns.length).toBeGreaterThan(0);
    expect(skeletonGrid.columns).toEqual(loadedGrid.columns);
    expect(skeletonGrid.aspect).toBe("aspect-[129.667/172]");
    expect(aspectOf(tile)).toBe(skeletonGrid.aspect);
    expect(columnsOf(skeletonWeeks)).toEqual(columnsOf(loadedWeeks));
    expect(skeletonCover).toBe("aspect-[129.667/172]");
    expect(aspectOf(card.querySelector("span"))).toBe(skeletonCover);
  });
});
