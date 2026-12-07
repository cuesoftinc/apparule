import { fireEvent, render, screen } from "@testing-library/react";
import { describe, expect, it, vi } from "vitest";
import { SnapRow } from "./SnapRow";

describe("SnapRow", () => {
  it("is a focusable region, not a control, and the arrow keys move one item", () => {
    render(
      <SnapRow label="Designer screens">
        <div style={{ width: 260 }}>a</div>
        <div style={{ width: 260 }}>b</div>
      </SnapRow>,
    );
    const row = screen.getByRole("region", { name: "Designer screens" });
    expect(row).toHaveAttribute("tabindex", "0");
    expect(row.className).not.toMatch(/cursor-pointer|hover:/);
    expect(row.className).toContain("focus-visible:outline");
    const first = row.firstElementChild as HTMLElement;
    Object.defineProperty(first, "offsetWidth", { value: 260 });
    const scrollBy = vi.fn();
    row.scrollBy = scrollBy as unknown as typeof row.scrollBy;
    fireEvent.keyDown(row, { key: "ArrowRight" });
    fireEvent.keyDown(row, { key: "ArrowLeft" });
    expect(scrollBy.mock.calls.map(([o]) => o.left)).toEqual([260, -260]);
  });

  it("a mouse drag scrolls the row", () => {
    render(
      <SnapRow label="Rows">
        <div>a</div>
      </SnapRow>,
    );
    const row = screen.getByRole("region", { name: "Rows" });
    row.scrollLeft = 100;
    fireEvent.pointerDown(row, { pointerType: "mouse", clientX: 300 });
    fireEvent.pointerMove(row, { pointerType: "mouse", clientX: 240 });
    expect(row.scrollLeft).toBe(160);
    fireEvent.pointerUp(row, { pointerType: "mouse" });
  });
});
