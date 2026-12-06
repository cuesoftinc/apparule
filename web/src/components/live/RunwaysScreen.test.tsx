import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { ApiError } from "@/lib/api";
import { liveHome, stream, week } from "./fixtures";

const home = vi.fn();
const weeks = vi.fn();
vi.mock("@/models/repositories/live-repo", () => ({
  liveRepo: { home: (...a: unknown[]) => home(...a) },
  fashionWeeksRepo: { list: (...a: unknown[]) => weeks(...a) },
}));

import { RunwaysScreen } from "./RunwaysScreen";

beforeEach(() => {
  home.mockReset().mockResolvedValue(liveHome());
  weeks.mockReset().mockResolvedValue({ items: [week()] });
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
