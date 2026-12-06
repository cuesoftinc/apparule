import { describe, expect, it } from "vitest";
import { render, screen } from "@testing-library/react";
import type { AdStatus } from "@/models/entities/ads";
import { AdsStatusBadge } from "./AdsStatusBadge";

const LABELS: [AdStatus, string][] = [
  ["active", "Active"],
  ["scheduled", "Scheduled"],
  ["paused", "Paused"],
  ["in_review", "In Review"],
  ["rejected", "Rejected"],
  ["budget_used", "Budget Used"],
  ["ended", "Ended"],
  ["approved", "Approved"],
];

describe("AdsStatusBadge", () => {
  it.each(LABELS)("%s reads %s and carries its status", (status, label) => {
    render(<AdsStatusBadge status={status} />);
    const badge = screen.getByText(label);
    expect(badge).toBeInTheDocument();
    expect(badge).toHaveAttribute("data-status", status);
  });

  it("paints Active green and Rejected with the error colour", () => {
    const { rerender } = render(<AdsStatusBadge status="active" />);
    expect(screen.getByText("Active")).toHaveClass("text-success-text");
    rerender(<AdsStatusBadge status="rejected" />);
    expect(screen.getByText("Rejected")).toHaveClass("text-error");
  });
});
