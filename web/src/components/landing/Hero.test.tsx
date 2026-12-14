import { describe, expect, it } from "vitest";
import { render, screen } from "@testing-library/react";
import { Hero } from "./Hero";
import { landingAsset } from "@/lib/landing-asset";

// The hero (the 8 Dec layout): the copy beside the Runway Tile, the Feed Post
// and the Designer Card; the tile's film loops from its own first frame.
describe("Hero", () => {
  it("loops the runway clip from its own first frame, named by its description", () => {
    render(<Hero />);
    const video = screen.getByTestId("runway-video");
    expect(video).toHaveAttribute(
      "poster",
      landingAsset("/landing/runway/hero-walk-first.avif"),
    );
    expect(video).toHaveAttribute("loop");
    expect(video).not.toHaveAttribute("autoplay");
    expect(video).toHaveAttribute("preload", "none");
    expect(video).toHaveAccessibleName(
      "A model in a blue wax-print mermaid gown walking down a runway",
    );
    expect(video.className).not.toMatch(/opacity|transition/);
  });

  it("centres the copy over three tiles that stand on the hero's floor, one swipeable row under 744", () => {
    const { container } = render(<Hero />);
    const art = screen.getByTestId("hero-art");
    expect(art.dataset.grid).toBe("hero");
    expect(art).toHaveClass("flex", "snap-x", "overflow-x-auto");
    expect(
      art.parentElement!.firstElementChild!.querySelector("h1"),
    ).not.toBeNull();
    expect(container.querySelector("#top")).toHaveAttribute(
      "data-ground",
      "purple",
    );
    const cards = [
      ...art.querySelectorAll<HTMLElement>(":scope > [data-reveal]"),
    ];
    expect(cards).toHaveLength(3);
  });
});
