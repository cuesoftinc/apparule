import { describe, expect, it } from "vitest";
import { fireEvent, render, screen } from "@testing-library/react";
import { Avatar } from "./Avatar";

describe("Avatar (§8.2)", () => {
  it("falls back to initials when there is no image", () => {
    render(<Avatar name="Kiki Adeyemi" />);
    expect(screen.getByRole("img", { name: "Kiki Adeyemi" })).toHaveAttribute(
      "data-initials",
      "KA",
    );
  });

  it("falls back to initials when the picture does not load", () => {
    render(<Avatar name="Kiki Adeyemi" src="/missing.jpg" />);
    fireEvent.error(screen.getByAltText("Kiki Adeyemi"));
    expect(screen.getByRole("img", { name: "Kiki Adeyemi" })).toHaveAttribute(
      "data-initials",
      "KA",
    );
  });

  it("shows the designer-verified badge", () => {
    render(<Avatar name="Amara Designs" verified />);
    expect(screen.getByTestId("verified-badge")).toBeInTheDocument();
  });
});
