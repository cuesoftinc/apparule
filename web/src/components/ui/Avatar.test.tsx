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

  it("keeps the initials under the photo while it loads", () => {
    const { container } = render(<Avatar name="Kiki Adeyemi" src="/a.jpg" />);
    expect(screen.getByRole("img", { name: "Kiki Adeyemi" }).tagName).toBe(
      "IMG",
    );
    expect(container.querySelector('[data-initials="KA"]')).not.toBeNull();
  });

  it("shows the designer-verified badge", () => {
    render(<Avatar name="Amara Designs" verified />);
    expect(screen.getByTestId("verified-badge")).toBeInTheDocument();
  });
});
