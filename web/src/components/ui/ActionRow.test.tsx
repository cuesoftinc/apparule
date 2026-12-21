import { describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { ActionRow } from "./ActionRow";

describe("ActionRow (§8.2 as built, MI-1/2/3)", () => {
  it("renders liked/saved axes via data attributes", () => {
    const { container } = render(
      <ActionRow
        liked
        saved={false}
        likeCount={214}
        onToggleLike={() => {}}
        onToggleSave={() => {}}
      />,
    );
    const row = container.firstElementChild!;
    expect(row).toHaveAttribute("data-liked", "true");
    expect(row).toHaveAttribute("data-saved", "false");
  });

  it("like toggles + announces via aria-live (design.md §5)", async () => {
    const onToggleLike = vi.fn();
    render(
      <ActionRow
        liked={false}
        saved={false}
        likeCount={214}
        onToggleLike={onToggleLike}
        onToggleSave={() => {}}
      />,
    );
    await userEvent.click(screen.getByRole("button", { name: /^Like(,|$)/ }));
    expect(onToggleLike).toHaveBeenCalledOnce();
    expect(screen.getByText("214 likes")).toBeInTheDocument();
  });
});
