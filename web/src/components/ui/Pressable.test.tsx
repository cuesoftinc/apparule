import { describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen } from "@testing-library/react";
import { Pressable } from "./Pressable";

describe("Pressable", () => {
  it("is a type=button with the pointer cursor and forwards clicks", () => {
    const onClick = vi.fn();
    render(<Pressable onClick={onClick}>Open</Pressable>);
    const el = screen.getByRole("button", { name: "Open" });
    expect(el).toHaveAttribute("type", "button");
    expect(el.className).toContain("cursor-pointer");
    fireEvent.click(el);
    expect(onClick).toHaveBeenCalledTimes(1);
  });

  it("keeps not-allowed on disabled and allows type=submit", () => {
    render(
      <Pressable type="submit" disabled>
        Go
      </Pressable>,
    );
    const el = screen.getByRole("button", { name: "Go" });
    expect(el).toBeDisabled();
    expect(el).toHaveAttribute("type", "submit");
    expect(el.className).toContain("disabled:cursor-not-allowed");
  });
});
