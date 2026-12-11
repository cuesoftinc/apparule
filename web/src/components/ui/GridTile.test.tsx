import { describe, expect, it } from "vitest";
import { render, screen } from "@testing-library/react";
import { GridTile } from "./GridTile";

describe("GridTile (§8.2b)", () => {

  it("corner badge renders only for carousels", () => {
    const { rerender } = render(
      <GridTile src="/demo/outfit-w19.jpg" carousel />,
    );
    expect(screen.getByTestId("carousel-badge")).toBeInTheDocument();
    rerender(<GridTile src="/demo/outfit-w19.jpg" />);
    expect(screen.queryByTestId("carousel-badge")).not.toBeInTheDocument();
  });

  it("skeleton state renders the tile placeholder in the tile's shape", () => {
    const { container } = render(<GridTile skeleton />);
    const skeleton = container.querySelector('[data-kind="tile"]');
    expect(skeleton).not.toBeNull();
    expect(skeleton!.className).toContain("aspect-[129.667/172]");
  });
});

describe("GridTile profile tile (Figma Reel Grid Tile)", () => {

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
});
