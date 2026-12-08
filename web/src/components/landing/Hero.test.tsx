import { describe, expect, it } from "vitest";
import { render, screen, within } from "@testing-library/react";
import { Hero } from "./Hero";
import { HERO } from "./landing-content";

// The hero (spec C85 P2, decision 1): the copy beside the runway film alone,
// whose poster is the clip's own first frame and which never loops.
describe("Hero", () => {
  it("holds the copy, the badges, See How It Works and the film, and no sample card", () => {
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
      within(hero).getAllByRole("img", { name: /App Store|Google Play/ }),
    ).toHaveLength(2);
    expect(hero.querySelectorAll("article, [data-photo]")).toHaveLength(0);
    expect(
      hero.querySelectorAll("img[src*='/landing/'][loading]"),
    ).toHaveLength(0);
    const art = screen.getByTestId("hero-art");
    expect(art.querySelectorAll("[data-hero-film]")).toHaveLength(1);
    expect(art.querySelectorAll("video")).toHaveLength(1);
  });

  it("plays the runway clip once from its own first frame, named by its description", () => {
    render(<Hero />);
    const video = screen.getByTestId("runway-video");
    expect(video).toHaveAttribute(
      "poster",
      "/landing/runway/runway-first.avif",
    );
    expect(video).not.toHaveAttribute("loop");
    expect(video).not.toHaveAttribute("autoplay");
    expect(video).toHaveAttribute("preload", "none");
    expect(video).toHaveAccessibleName(
      "A model in a long red gown walking down a red carpet",
    );
    expect(video.className).not.toMatch(/opacity|transition/);
  });

  it("lays the copy and the film on the grid's columns per band", () => {
    const { container } = render(<Hero />);
    const grid = container.querySelector("[data-grid='hero']")!;
    expect(grid).toHaveClass("ln-grid");
    const copy = grid.querySelector("[data-hero-copy]")!;
    const art = grid.querySelector("[data-testid='hero-art']")!;
    for (const cls of [
      "col-span-4",
      "min-[744px]:col-[1/5]",
      "min-[1180px]:col-[1/7]",
    ])
      expect(copy).toHaveClass(cls);
    for (const cls of [
      "col-span-4",
      "min-[744px]:col-[5/9]",
      "min-[1180px]:col-[8/13]",
    ])
      expect(art).toHaveClass(cls);
  });
});
