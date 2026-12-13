import { describe, expect, it } from "vitest";
import { render, screen } from "@testing-library/react";
import { Avatar } from "./Avatar";

describe("Avatar (§8.2)", () => {
  it("falls back to the default silhouette, labelled with the name", () => {
    render(<Avatar name="Kiki Adeyemi" />);
    const avatar = screen.getByRole("img", { name: "Kiki Adeyemi" });
    expect(avatar.querySelector("[data-default-avatar]")).not.toBeNull();
    expect(avatar).toHaveTextContent("");
  });

  it("keeps the silhouette under the picture, so a slow or missing one is never a blank disc", () => {
    const { container } = render(
      <Avatar name="Kiki Adeyemi" src="/missing.jpg" />,
    );
    expect(
      container.querySelector("[data-default-avatar][aria-hidden]"),
    ).not.toBeNull();
    expect(screen.getByAltText("Kiki Adeyemi")).toBeInTheDocument();
  });

  it("shows the designer-verified badge", () => {
    render(<Avatar name="Amara Designs" verified />);
    expect(screen.getByTestId("verified-badge")).toBeInTheDocument();
  });
});
