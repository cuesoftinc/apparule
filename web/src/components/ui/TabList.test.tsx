import { describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { TabList } from "./TabList";

const TABS = [
  { key: "following", label: "Following" },
  { key: "for_you", label: "For You" },
] as const;

describe("TabList", () => {
  it("marks the selected tab and keeps one tab stop", () => {
    render(
      <TabList label="Feed" tabs={TABS} value="for_you" onChange={() => {}} />,
    );
    expect(screen.getByRole("tab", { name: "For You" })).toHaveAttribute(
      "aria-selected",
      "true",
    );
    expect(screen.getByRole("tab", { name: "Following" })).toHaveAttribute(
      "tabindex",
      "-1",
    );
  });

  it("selects on click and with the arrow keys", async () => {
    const onChange = vi.fn();
    render(
      <TabList
        label="Feed"
        tabs={TABS}
        value="following"
        onChange={onChange}
      />,
    );
    await userEvent.click(screen.getByRole("tab", { name: "For You" }));
    expect(onChange).toHaveBeenLastCalledWith("for_you");
    screen.getByRole("tab", { name: "Following" }).focus();
    await userEvent.keyboard("{ArrowRight}");
    expect(onChange).toHaveBeenLastCalledWith("for_you");
    // focus moved to For You with the first arrow; the second goes back
    await userEvent.keyboard("{ArrowLeft}");
    expect(onChange).toHaveBeenLastCalledWith("following");
  });
});
