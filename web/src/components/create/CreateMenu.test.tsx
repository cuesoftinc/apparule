import { describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { CreateMenu } from "./CreateMenu";

function setup(designer: boolean) {
  const anchor = document.createElement("button");
  document.body.append(anchor);
  const onChoose = vi.fn();
  const onClose = vi.fn();
  render(
    <CreateMenu
      anchor={anchor}
      open
      designer={designer}
      onChoose={onChoose}
      onClose={onClose}
    />,
  );
  return { onChoose, onClose };
}

describe("CreateMenu", () => {
  it("shows Story, Look and Reel to a designer", () => {
    setup(true);
    expect(
      screen.getAllByRole("menuitem").map((item) => item.textContent),
    ).toEqual(["Story", "Look", "Reel"]);
  });

  it("shows one row to a buyer", () => {
    setup(false);
    expect(screen.getAllByRole("menuitem")).toHaveLength(1);
    expect(screen.getByRole("menuitem", { name: "Story" })).toBeInTheDocument();
  });

  it("a choice is reported", async () => {
    const { onChoose } = setup(true);
    await userEvent.click(screen.getByRole("menuitem", { name: "Reel" }));
    expect(onChoose).toHaveBeenCalledWith("reel");
  });

  it("arrow keys move between rows", async () => {
    setup(true);
    const items = screen.getAllByRole("menuitem");
    items[0]!.focus();
    fireEvent.keyDown(items[0]!, { key: "ArrowDown" });
    expect(items[1]).toHaveFocus();
    fireEvent.keyDown(items[1]!, { key: "ArrowUp" });
    fireEvent.keyDown(items[0]!, { key: "ArrowUp" });
    expect(items[2]).toHaveFocus();
  });

  it("Escape closes it", async () => {
    const { onClose } = setup(true);
    await userEvent.keyboard("{Escape}");
    expect(onClose).toHaveBeenCalled();
  });
});
