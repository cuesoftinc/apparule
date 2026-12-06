import { describe, expect, it } from "vitest";
import { render, screen } from "@testing-library/react";
import { ORDER_STATUSES } from "@/models";
import { StatusPill } from "./StatusPill";

describe("StatusPill (Figma Status Badge, MI-14)", () => {
  const orderLabel = (status: string) =>
    status
      .split("_")
      .map((w) => w.charAt(0).toUpperCase() + w.slice(1))
      .join(" ");

  it("renders all 10 order states in Title Case", () => {
    for (const status of ORDER_STATUSES) {
      const { container, unmount } = render(<StatusPill status={status} />);
      expect(screen.getByText(orderLabel(status))).toBeInTheDocument();
      expect(
        container.querySelector(`[data-status="${status}"]`),
      ).not.toBeNull();
      unmount();
    }
  });

  it.each([
    ["fresh", "Active"],
    ["aging", "Aging"],
    ["stale", "Stale"],
  ] as const)("renders freshness=%s as %s", (freshness, text) => {
    const { container } = render(<StatusPill status={freshness} />);
    expect(screen.getByText(text)).toBeInTheDocument();
    expect(
      container.querySelector(`[data-status="${freshness}"]`),
    ).not.toBeNull();
  });

  it("draws the Figma tint and glyph per state", () => {
    const { container, rerender } = render(<StatusPill status="in_progress" />);
    const badge = () => container.querySelector("[data-status]")!;
    expect(badge().className).toContain("bg-accent-tint");
    expect(badge().querySelector("svg")).not.toBeNull();
    rerender(<StatusPill status="delivered" />);
    expect(badge().className).toContain("bg-fits-tint");
    expect(badge().className).toContain("text-success-text");
    rerender(<StatusPill status="disputed" />);
    expect(badge().className).toContain("bg-tight-tint");
    rerender(<StatusPill status="requested" />);
    expect(badge().className).toContain("bg-raised");
    expect(badge().querySelector("svg")).toBeNull();
  });

  it("pulses once on status change (MI-14)", () => {
    const { rerender } = render(<StatusPill status="quoted" />);
    rerender(<StatusPill status="paid" />);
    expect(screen.getByText("Paid").className).toContain("status-pulse");
  });
});
