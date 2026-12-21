import { describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { Banner } from "./Banner";

describe("Banner / InlineAlert (§8.2b)", () => {
  it("dismissable banners unmount on ✕", async () => {
    const onDismiss = vi.fn();
    render(
      <Banner tone="info" dismissable onDismiss={onDismiss}>
        Notice
      </Banner>,
    );
    await userEvent.click(screen.getByRole("button", { name: "Dismiss" }));
    expect(onDismiss).toHaveBeenCalledOnce();
    expect(screen.queryByText("Notice")).not.toBeInTheDocument();
  });

  it("persistent banners render no dismiss affordance", () => {
    render(<Banner tone="warn">Persistent</Banner>);
    expect(
      screen.queryByRole("button", { name: "Dismiss" }),
    ).not.toBeInTheDocument();
  });
});
