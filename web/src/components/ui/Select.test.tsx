import { describe, expect, it } from "vitest";
import { render, screen } from "@testing-library/react";
import { Select } from "./Select";

const options = [
  { value: "workload", label: "Fully booked right now" },
  { value: "budget_too_low", label: "Budget too low" },
];

describe("Select / OptionRow (§8.2b)", () => {
  it("error state renders the message + aria-invalid", () => {
    render(
      <Select
        aria-label="State"
        options={options}
        value={undefined}
        onValueChange={() => {}}
        error="Pick a state"
      />,
    );
    expect(screen.getByText("Pick a state")).toBeInTheDocument();
    expect(screen.getByRole("combobox")).toHaveAttribute(
      "aria-invalid",
      "true",
    );
  });

  it("disabled state blocks opening", () => {
    render(
      <Select
        aria-label="Bank"
        options={options}
        value={undefined}
        onValueChange={() => {}}
        disabled
      />,
    );
    expect(screen.getByRole("combobox")).toBeDisabled();
  });
});
