import { describe, expect, it } from "vitest";
import { render, screen } from "@testing-library/react";
import { GridTile } from "./GridTile";

describe("GridTile (§8.2b)", () => {
  it("renders the 1:1 tile with hover-stats overlay", () => {
    render(
      <GridTile
        src="/demo/outfit-w19.jpg"
        alt="Outfit"
        likeCount={519}
        commentCount={6}
      />,
    );
    const stats = screen.getByTestId("hover-stats");
    expect(stats).toHaveTextContent("519");
    expect(stats).toHaveTextContent("6");
  });

  it("corner badge renders only for carousels", () => {
    const { rerender } = render(
      <GridTile src="/demo/outfit-w19.jpg" carousel />,
    );
    expect(screen.getByTestId("carousel-badge")).toBeInTheDocument();
    rerender(<GridTile src="/demo/outfit-w19.jpg" />);
    expect(screen.queryByTestId("carousel-badge")).not.toBeInTheDocument();
  });

  it("skeleton state renders the media placeholder", () => {
    const { container } = render(<GridTile skeleton />);
    expect(container.querySelector('[data-kind="media"]')).not.toBeNull();
  });
});

describe("GridTile profile tile (Figma Reel Grid Tile)", () => {
  it("the portrait tile uses the 129.67 x 172 ratio", () => {
    render(<GridTile src="/demo/outfit-w19.jpg" alt="Look" portrait />);
    expect(screen.getByRole("button", { name: "Look" }).className).toContain(
      "aspect-[129.667/172]",
    );
  });

  it("a Reel shows its compact view count in the chip", () => {
    render(<GridTile src="/demo/outfit-w19.jpg" alt="Reel" views={21000} />);
    expect(screen.getByTestId("views-chip")).toHaveTextContent("21k");
  });

  it("no chip without a view count, no repost glyph unless reposted", () => {
    render(<GridTile src="/demo/outfit-w19.jpg" alt="Look" />);
    expect(screen.queryByTestId("views-chip")).not.toBeInTheDocument();
    expect(screen.queryByTestId("repost-badge")).not.toBeInTheDocument();
  });

  it("a reposted carousel keeps both marks", () => {
    render(
      <GridTile src="/demo/outfit-w19.jpg" alt="Look" reposted carousel />,
    );
    expect(screen.getByTestId("repost-badge")).toBeInTheDocument();
    expect(screen.getByTestId("carousel-badge")).toBeInTheDocument();
  });

  it("the portrait skeleton is the tile kind", () => {
    const { container } = render(<GridTile skeleton portrait />);
    expect(container.querySelector('[data-kind="tile"]')).not.toBeNull();
  });
});
