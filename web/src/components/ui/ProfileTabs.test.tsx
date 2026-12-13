import { describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { ProfileTabs } from "./ProfileTabs";

describe("ProfileTabs (Figma Profile Tabs)", () => {
  it("draws Looks, Reels, Reposts and Tagged with the selected one marked", () => {
    render(<ProfileTabs selected="reels" onSelect={() => {}} />);
    const tabs = screen.getAllByRole("tab");
    expect(tabs.map((tab) => tab.getAttribute("aria-label"))).toEqual([
      "Looks",
      "Reels",
      "Reposts",
      "Tagged",
    ]);
    expect(screen.getByRole("tab", { name: "Reels" })).toHaveAttribute(
      "aria-selected",
      "true",
    );
    expect(screen.getByRole("tab", { name: "Looks" })).toHaveAttribute(
      "aria-selected",
      "false",
    );
  });

  it("only the selected tab carries the accent underline", () => {
    render(<ProfileTabs selected="tagged" onSelect={() => {}} />);
    const indicators = screen.getAllByTestId("tab-indicator");
    expect(indicators).toHaveLength(1);
    expect(screen.getByRole("tab", { name: "Tagged" })).toContainElement(
      indicators[0],
    );
  });

  it("a click selects the tab", async () => {
    const onSelect = vi.fn();
    render(<ProfileTabs selected="looks" onSelect={onSelect} />);
    await userEvent.click(screen.getByRole("tab", { name: "Reposts" }));
    expect(onSelect).toHaveBeenCalledWith("reposts");
  });

  it("arrow keys move the selection and wrap; only the selected tab is in the tab order", async () => {
    const onSelect = vi.fn();
    render(<ProfileTabs selected="looks" onSelect={onSelect} />);
    expect(screen.getByRole("tab", { name: "Looks" })).toHaveAttribute(
      "tabindex",
      "0",
    );
    expect(screen.getByRole("tab", { name: "Reels" })).toHaveAttribute(
      "tabindex",
      "-1",
    );
    const looks = screen.getByRole("tab", { name: "Looks" });
    looks.focus();
    await userEvent.keyboard("{ArrowRight}");
    expect(onSelect).toHaveBeenLastCalledWith("reels");
    looks.focus();
    await userEvent.keyboard("{ArrowLeft}");
    expect(onSelect).toHaveBeenLastCalledWith("tagged");
    looks.focus();
    await userEvent.keyboard("{End}");
    expect(onSelect).toHaveBeenLastCalledWith("tagged");
    screen.getByRole("tab", { name: "Tagged" }).focus();
    await userEvent.keyboard("{Home}");
    expect(onSelect).toHaveBeenLastCalledWith("looks");
  });
});
