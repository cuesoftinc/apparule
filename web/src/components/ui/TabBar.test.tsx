import { describe, expect, it } from "vitest";
import { render, screen } from "@testing-library/react";
import { TabBar, DEFAULT_TAB_ITEMS } from "./TabBar";

describe("TabBar (§8.2)", () => {

  it("landmark label defaults to Tabs and is overridable (landmark rules)", () => {
    const { rerender } = render(<TabBar activeKey="home" />);
    expect(screen.getByRole("navigation", { name: "Tabs" })).toBeVisible();
    rerender(<TabBar activeKey="home" ariaLabel="Tabs (explore thumb)" />);
    expect(
      screen.getByRole("navigation", { name: "Tabs (explore thumb)" }),
    ).toBeVisible();
  });

  it("Orders badge: none by default", () => {
    render(<TabBar activeKey="home" />);
    expect(screen.queryByTestId("tab-badge")).not.toBeInTheDocument();
  });

  it("Orders badge: count renders on the Orders tab (MI-16)", () => {
    render(<TabBar activeKey="home" ordersBadge={3} />);
    const badge = screen.getByTestId("tab-badge");
    expect(badge).toHaveTextContent("3");
    expect(screen.getByLabelText("Orders")).toContainElement(badge);
  });
});
