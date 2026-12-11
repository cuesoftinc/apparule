import { describe, expect, it } from "vitest";
import { render, screen, within } from "@testing-library/react";
import { Hero } from "./Hero";
import { HERO, HERO_DESIGNER, HERO_POST } from "./landing-content";

// The hero (the 8 Dec layout): the copy beside the Runway Tile, the Feed Post
// and the Designer Card; the tile's film plays once from its own first frame.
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
    expect(
      art.querySelectorAll("[data-span] [data-testid='runway-video']"),
    ).toHaveLength(1);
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

  it("lays the copy beside the art from 1024 and stacks them below; the art is one swipeable row under 744 and two columns from 744 (the film 58% of the art) with the film spanning both rows, all filling the height the copy leaves", () => {
    const { container } = render(<Hero />);
    const art = screen.getByTestId("hero-art");
    const grid = art.parentElement!;
    expect(grid.className).toContain(
      "lg:grid-cols-[minmax(0,5fr)_minmax(0,6fr)]",
    );
    expect(grid.className).toContain("flex-1");
    expect(grid.className).toContain("grid-rows-[auto_minmax(0,1fr)]");
    expect(grid.firstElementChild!.querySelector("h1")).not.toBeNull();
    expect(grid.firstElementChild!.className).toContain("lg:self-center");
    expect(art.dataset.grid).toBe("hero");
    expect(art).toHaveClass(
      "flex",
      "snap-x",
      "overflow-x-auto",
      "min-[744px]:grid",
      "min-[744px]:grid-cols-2",
      "min-[1280px]:grid-cols-[minmax(0,58fr)_minmax(0,42fr)]",
      "min-[744px]:overflow-visible",
    );
    const tile = container.querySelector<HTMLElement>("[data-span]")!;
    expect(tile.className).toContain("h-full");
    expect(tile.closest("[data-reveal]")).toHaveClass("min-[744px]:row-span-2");
    // the Designer Card sits under the Feed Post in the second column
    const cards = [
      ...art.querySelectorAll<HTMLElement>(":scope > [data-reveal]"),
    ];
    expect(cards).toHaveLength(3);
    expect(cards[2]).toHaveClass("min-[744px]:col-start-2");
    // under 744 each card is a snap stop of the row
    for (const card of cards) expect(card).toHaveClass("snap-start");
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
