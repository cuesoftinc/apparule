import { describe, expect, it } from "vitest";
import { render, screen } from "@testing-library/react";
import { Avatar } from "./Avatar";

describe("Avatar (§8.2)", () => {
  it("falls back to initials when there is no image", () => {
    render(<Avatar name="Kiki Adeyemi" />);
    expect(screen.getByRole("img", { name: "Kiki Adeyemi" })).toHaveAttribute(
      "data-initials",
      "KA",
    );
  });

  it("keeps the initials under the picture, so a slow or missing one is never a blank disc", () => {
    const { container } = render(
      <Avatar name="Kiki Adeyemi" src="/missing.jpg" />,
    );
    expect(
      container.querySelector('[data-initials="KA"][aria-hidden]'),
    ).not.toBeNull();
    expect(screen.getByAltText("Kiki Adeyemi")).toBeInTheDocument();
  });

  it("shows the designer-verified badge", () => {
    render(<Avatar name="Amara Designs" verified />);
    expect(screen.getByTestId("verified-badge")).toBeInTheDocument();
  });
});
