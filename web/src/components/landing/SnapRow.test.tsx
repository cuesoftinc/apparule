import { fireEvent, render, screen } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import { SnapRow } from "./SnapRow";

/** Lays the row out `scroll` px wide in a `client` px box (jsdom has no layout). */
function layout(scroll: number, client: number) {
  vi.spyOn(HTMLElement.prototype, "scrollWidth", "get").mockReturnValue(scroll);
  vi.spyOn(HTMLElement.prototype, "clientWidth", "get").mockReturnValue(client);
}

afterEach(() => vi.restoreAllMocks());

describe("SnapRow", () => {
  it("while its items are wider than the row: a focusable region, not a control, and the arrow keys move one item", () => {
    layout(600, 361);
    render(
      <SnapRow label="Designer screens" row="devices">
        <div style={{ width: 260 }}>a</div>
        <div style={{ width: 260 }}>b</div>
      </SnapRow>,
    );
    const row = screen.getByRole("region", { name: "Designer screens" });
    expect(row).toHaveAttribute("tabindex", "0");
    expect(row).toHaveAttribute("data-row", "devices");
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

  it("while its items fit: a plain row, never a tab stop, centred when asked", () => {
    layout(600, 1200);
    const { container } = render(
      <SnapRow label="Devices" centred>
        <div>a</div>
        <div>b</div>
      </SnapRow>,
    );
    expect(screen.queryByRole("region")).toBeNull();
    const row = container.firstElementChild as HTMLElement;
    expect(row).not.toHaveAttribute("tabindex");
    expect(row.dataset.snapRow).toBe("fits");
    expect(row.className).toContain("[&>:first-child]:ms-auto");
    expect(row.className).toContain("[&>:last-child]:me-auto");
  });

  it("a mouse drag scrolls the row", () => {
    layout(600, 361);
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
