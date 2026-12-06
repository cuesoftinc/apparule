// LiveTile (Figma "Live Tile" 170 × 260): the three kinds, the viewer chip and
// the host line.
import { describe, expect, it } from "vitest";
import { render, screen } from "@testing-library/react";
import { LiveTile } from "./LiveTile";

describe("LiveTile", () => {
  it("live: red LIVE badge, viewer count, host and title as one link", () => {
    render(
      <LiveTile
        kind="live"
        hostName="Atelier Zainab"
        title="Ankara Fittings Live"
        viewers={1200}
        href="/dashboard/live/1"
      />,
    );
    const tile = screen.getByTestId("live-tile");
    expect(tile).toHaveAttribute("href", "/dashboard/live/1");
    expect(tile).toHaveAccessibleName(
      "Live now: Ankara Fittings Live by Atelier Zainab",
    );
    expect(screen.getByText("LIVE")).toBeInTheDocument();
    expect(screen.getByText("1.2k")).toBeInTheDocument();
    expect(screen.getByText("Atelier Zainab")).toBeInTheDocument();
  });

  it("upcoming: the start time replaces the badge and no viewers show", () => {
    render(
      <LiveTile
        kind="upcoming"
        hostName="Ade Couture"
        title="Lagos Runway Preview"
        startsLabel="Sat 5 Dec · 7 PM"
        viewers={0}
      />,
    );
    expect(screen.getByText("Sat 5 Dec · 7 PM")).toBeInTheDocument();
    expect(screen.queryByText("LIVE")).toBeNull();
    expect(screen.queryByText("0")).toBeNull();
  });

  it("replay: Replay badge with the view count", () => {
    render(
      <LiveTile
        kind="replay"
        hostName="Kente House"
        title="Studio Walkthrough"
        viewers={3400}
      />,
    );
    expect(screen.getByText("Replay")).toBeInTheDocument();
    expect(screen.getByText("3.4k")).toBeInTheDocument();
  });

  it("skeleton renders a shimmer block and no link", () => {
    render(<LiveTile skeleton />);
    expect(screen.queryByTestId("live-tile")).toBeNull();
  });
});
