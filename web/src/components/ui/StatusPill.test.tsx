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

  it("pulses once on status change (MI-14)", () => {
    const { rerender } = render(<StatusPill status="quoted" />);
    rerender(<StatusPill status="paid" />);
    expect(screen.getByText("Paid").className).toContain("status-pulse");
  });
});
