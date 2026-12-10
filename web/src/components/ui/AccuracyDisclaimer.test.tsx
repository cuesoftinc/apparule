import { describe, expect, it } from "vitest";
import { render, screen } from "@testing-library/react";
import { AccuracyDisclaimer } from "./AccuracyDisclaimer";

describe("AccuracyDisclaimer", () => {
  it("says measurements are estimates and the decision is the person's", () => {
    render(<AccuracyDisclaimer />);
    expect(screen.getByTestId("accuracy-disclaimer")).toHaveTextContent(
      "Measurements are estimates, and decisions about making a garment are yours.",
    );
  });
});
