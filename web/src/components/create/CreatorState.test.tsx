import { describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { CreatorState } from "./CreatorState";

describe("CreatorState", () => {
  it("an error is an alert with a violet Try Again", async () => {
    const onAction = vi.fn();
    render(
      <CreatorState
        kind="error"
        state="camera-error"
        title="Couldn’t open the camera"
        body="Close other apps."
        actionLabel="Try Again"
        onAction={onAction}
        primary
      />,
    );
    expect(screen.getByRole("alert")).toHaveAttribute(
      "data-state",
      "camera-error",
    );
    await userEvent.click(screen.getByRole("button", { name: "Try Again" }));
    expect(onAction).toHaveBeenCalledOnce();
  });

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
