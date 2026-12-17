import { describe, expect, it } from "vitest";
import { render, screen } from "@testing-library/react";
import { MeasurementCard } from "./MeasurementCard";

describe("MeasurementCard (§8.2)", () => {
  it("renders name, tabular value (inches by default, A-9), and source chip", () => {
    render(<MeasurementCard name="shoulder" valueCm={42.5} source="scan" />);
    expect(screen.getByText("Shoulder")).toBeInTheDocument();
    // valueCm stays canonical cm; the DEFAULT display unit is inches.
    expect(screen.getByText("16.7 in")).toBeInTheDocument();
    // Figma master (48:208): sentence-case source chip
    expect(screen.getByText("Scan")).toBeInTheDocument();
  });

  it("shows the low-confidence chip under 0.7", () => {
    render(
      <MeasurementCard
        name="hip"
        valueCm={36.8}
        source="scan"
        confidence={0.62}
      />,
    );
    expect(screen.getByTestId("low-confidence")).toBeInTheDocument();
  });

  it("hides the chip at normal confidence", () => {
    render(
      <MeasurementCard
        name="hip"
        valueCm={36.8}
        source="scan"
        confidence={0.92}
      />,
    );
    expect(screen.queryByTestId("low-confidence")).not.toBeInTheDocument();
  });

  it("scores a manual row never: null confidence shows no chip, 0.7 is not low", () => {
    const { rerender } = render(
      <MeasurementCard
        name="hip"
        valueCm={36.8}
        source="manual"
        confidence={null}
      />,
    );
    expect(screen.queryByTestId("low-confidence")).not.toBeInTheDocument();
    rerender(
      <MeasurementCard
        name="hip"
        valueCm={36.8}
        source="scan"
        confidence={0.7}
      />,
    );
    expect(screen.queryByTestId("low-confidence")).not.toBeInTheDocument();
  });

  it("renders a sparkline only with history", () => {
    const { rerender } = render(
      <MeasurementCard
        name="shoulder"
        valueCm={42.5}
        source="scan"
        history={[41.8, 42.0, 42.5]}
      />,
    );
    expect(screen.getByTestId("sparkline")).toBeInTheDocument();
    rerender(<MeasurementCard name="shoulder" valueCm={42.5} source="scan" />);
    expect(screen.queryByTestId("sparkline")).not.toBeInTheDocument();
  });

  it("renders cm when the unit toggle flips (cm stays available)", () => {
    render(
      <MeasurementCard
        name="shoulder"
        valueCm={50.8}
        unit="cm"
        source="manual"
      />,
    );
    expect(screen.getByText("50.8 cm")).toBeInTheDocument();
  });
});
