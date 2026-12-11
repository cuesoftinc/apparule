import { describe, expect, it } from "vitest";
import { render, screen } from "@testing-library/react";
import { StoryRing } from "./StoryRing";

describe("StoryRing (Figma Story Ring)", () => {
  it("draws the violet ring for unseen and a hairline for seen", () => {
    const { container, rerender } = render(
      <StoryRing kind="unseen" name="Kola Studio" />,
    );
    expect(container.querySelector(".border-accent")).not.toBeNull();
    rerender(<StoryRing kind="seen" name="Kola Studio" />);
    expect(container.querySelector(".border-accent")).toBeNull();
    expect(container.querySelector(".border-border")).not.toBeNull();
  });

  it("live carries the LIVE badge", () => {
    render(<StoryRing kind="live" name="House of Adé" />);
    expect(screen.getByText("LIVE")).toBeInTheDocument();
  });

  it("own-add has the plus badge and no ring", () => {
    const { container } = render(<StoryRing kind="own-add" name="Kiki" />);
    expect(container.querySelector(".border-accent")).toBeNull();
    expect(container.querySelector('svg[data-app-icon="Plus"]')).not.toBeNull();
  });

  it("sizes follow the Figma set (L 72, M 56, S 32)", () => {
    const { container } = render(
      <StoryRing kind="unseen" size={56} name="x" />,
    );
    expect(container.firstElementChild).toHaveStyle({ width: "56px" });
  });
});
