import { describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen } from "@testing-library/react";
import { ChoiceList } from "./ChoiceList";

const CHOICES = [
  { key: "a", label: "Not fashion" },
  { key: "b", label: "Spam or scam" },
  { key: "c", label: "Something else" },
];

describe("ChoiceList", () => {
  it("is a radio group where only the picked row (or the first) is in the tab order", () => {
    const { rerender } = render(
      <ChoiceList
        label="Reason"
        choices={CHOICES}
        value={null}
        onChange={vi.fn()}
      />,
    );
    expect(
      screen.getByRole("radiogroup", { name: "Reason" }),
    ).toBeInTheDocument();
    expect(screen.getByRole("radio", { name: "Not fashion" })).toHaveAttribute(
      "tabindex",
      "0",
    );
    expect(screen.getByRole("radio", { name: "Spam or scam" })).toHaveAttribute(
      "tabindex",
      "-1",
    );
    rerender(
      <ChoiceList
        label="Reason"
        choices={CHOICES}
        value="b"
        onChange={vi.fn()}
      />,
    );
    expect(screen.getByRole("radio", { name: "Spam or scam" })).toBeChecked();
    expect(screen.getByRole("radio", { name: "Spam or scam" })).toHaveAttribute(
      "tabindex",
      "0",
    );
  });

  it("the arrow keys pick the next and previous row and wrap", () => {
    const onChange = vi.fn();
    render(
      <ChoiceList
        label="Reason"
        choices={CHOICES}
        value="c"
        onChange={onChange}
      />,
    );
    const last = screen.getByRole("radio", { name: "Something else" });
    fireEvent.keyDown(last, { key: "ArrowDown" });
    expect(onChange).toHaveBeenLastCalledWith("a");
    fireEvent.keyDown(last, { key: "ArrowUp" });
    expect(onChange).toHaveBeenLastCalledWith("b");
  });

  it("a click picks the row", () => {
    const onChange = vi.fn();
    render(
      <ChoiceList
        label="Reason"
        choices={CHOICES}
        value={null}
        onChange={onChange}
      />,
    );
    fireEvent.click(screen.getByRole("radio", { name: "Spam or scam" }));
    expect(onChange).toHaveBeenCalledWith("b");
  });
});
