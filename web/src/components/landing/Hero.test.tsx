import { describe, expect, it } from "vitest";
import { render, screen, within } from "@testing-library/react";
import { Hero } from "./Hero";
import { HERO, HERO_DESIGNER, HERO_POST } from "./landing-content";

// The hero (the 8 Dec layout): the copy beside the Runway Tile, the Feed Post
// and the Designer Card; the tile's film plays once from its own first frame.
describe("Hero", () => {

  it("plays the runway clip once from its own first frame, named by its description", () => {
    render(<Hero />);
    const video = screen.getByTestId("runway-video");
    expect(video).toHaveAttribute(
      "poster",
      "/landing/runway/hero-walk-first.avif",
    );
    expect(video).not.toHaveAttribute("loop");
    expect(video).not.toHaveAttribute("autoplay");
    expect(video).toHaveAttribute("preload", "none");
    expect(video).toHaveAccessibleName(
      "A model in a blue wax-print mermaid gown walking down a runway",
    );
    expect(video.className).not.toMatch(/opacity|transition/);
  });

});
