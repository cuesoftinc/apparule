import { describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { CreatorState } from "./CreatorState";

describe("CreatorState", () => {

  it("a locked state with a link goes to the href", () => {
    render(
      <CreatorState
        kind="locked"
        state="reel-no-access"
        title="Reels are for designers"
        body="Become a designer."
        actionLabel="Become a Designer"
        actionHref="/dashboard/designer/onboarding"
      />,
    );
    expect(screen.getByRole("status")).toBeInTheDocument();
    expect(
      screen.getByRole("link", { name: "Become a Designer" }),
    ).toHaveAttribute("href", "/dashboard/designer/onboarding");
  });
});
