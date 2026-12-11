// R7: the Home nudge for someone with no measurements.
import { describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen } from "@testing-library/react";

const push = vi.fn();
vi.mock("next/navigation", () => ({ useRouter: () => ({ push }) }));

import { MeasureNudge } from "./MeasureNudge";

describe("MeasureNudge", () => {
  it("shows for a loaded, empty vault and opens the capture options", () => {
    render(<MeasureNudge loaded measured={false} />);
    expect(
      screen.getByText("Measure once and every look can be made to fit you."),
    ).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Measure Now" }));
    expect(push).toHaveBeenCalledWith("/dashboard/measure?capture=1");
  });

  it("can be dismissed", () => {
    render(<MeasureNudge loaded measured={false} />);
    fireEvent.click(screen.getByRole("button", { name: /dismiss/i }));
    expect(screen.queryByText(/Measure once/)).toBeNull();
  });

  it("stays away while loading and once measured", () => {
    const { rerender } = render(
      <MeasureNudge loaded={false} measured={false} />,
    );
    expect(screen.queryByText(/Measure once/)).toBeNull();
    rerender(<MeasureNudge loaded measured />);
    expect(screen.queryByText(/Measure once/)).toBeNull();
  });
});
