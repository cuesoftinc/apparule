import { describe, expect, it } from "vitest";
import { render, screen, within } from "@testing-library/react";
import { Hero } from "./Hero";
import { HERO, HERO_DESIGNER, HERO_POST } from "./landing-content";

// The hero (D13 restored, C106): the copy beside the Runway Tile, the Feed
// Post and the Designer Card; the tile's film plays once from its own first frame.
describe("Hero", () => {
  it("holds the copy, the badges, See How It Works, the film, the Feed Post and the Designer Card", () => {
    const { container } = render(<Hero />);
    const hero = container.querySelector("section#top") as HTMLElement;
    expect(
      within(hero).getByRole("heading", { level: 1, name: HERO.headline }),
    ).toHaveAttribute("id", "hero-heading");
    expect(hero).toHaveTextContent(HERO.eyebrow);
    expect(hero).toHaveTextContent(HERO.lead);
    expect(
      within(hero).getByRole("link", { name: HERO.secondary.label }),
    ).toHaveAttribute("href", HERO.secondary.href);
    expect(
      within(hero).queryAllByRole("img", { name: /App Store|Google Play/ })
        .length +
        within(hero).queryAllByRole("link", { name: /App Store|Google Play/ })
          .length,
    ).toBe(2);
    const art = screen.getByTestId("hero-art");
    expect(art.querySelectorAll("[data-hero-film]")).toHaveLength(1);
    expect(art.querySelectorAll("video")).toHaveLength(1);
    expect(art.querySelectorAll("article")).toHaveLength(2);
    expect(art).toHaveTextContent(HERO_POST.designer);
    expect(art).toHaveTextContent(HERO_POST.place);
    expect(art).toHaveTextContent(HERO_DESIGNER.name);
    expect(
      art.querySelector(`img[src*='${HERO_POST.picture}']`),
    ).not.toBeNull();
    expect(
      art.querySelector(`img[src*='${HERO_DESIGNER.picture}']`),
    ).not.toBeNull();
  });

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

  it("lays the copy and the art on the grid's columns per band", () => {
    const { container } = render(<Hero />);
    const grid = container.querySelector("[data-grid='hero']")!;
    expect(grid).toHaveClass("ln-grid");
    const copy = grid.querySelector("[data-hero-copy]")!;
    const art = grid.querySelector("[data-testid='hero-art']")!;
    for (const cls of [
      "col-span-4",
      "min-[744px]:col-[1/9]",
      "min-[1180px]:col-[1/7]",
    ])
      expect(copy).toHaveClass(cls);
    for (const cls of [
      "col-span-4",
      "min-[744px]:col-[1/9]",
      "min-[1180px]:col-[7/13]",
      "min-[744px]:grid-cols-2",
    ])
      expect(art).toHaveClass(cls);
  });

  it("is one screen tall in CSS alone", () => {
    const { container } = render(<Hero />);
    const hero = container.querySelector("section#top")!;
    expect(hero).toHaveClass(
      "min-h-screen",
      "supports-[height:100svh]:min-h-svh",
    );
  });
});
