import { describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen } from "@testing-library/react";
import { useState } from "react";
import type { UnitSystem } from "@/lib/height";
import { EditHeightDialog, HeightStepDialog } from "./HeightDialogs";

function Step({
  onContinue = vi.fn(),
  initial = 172.7 as number | null,
  start = "imperial" as UnitSystem,
  withWeight = false,
}) {
  const [system, setSystem] = useState<UnitSystem>(start);
  return (
    <HeightStepDialog
      open
      onBack={vi.fn()}
      onOpenChange={vi.fn()}
      system={system}
      onSystemChange={setSystem}
      initialCm={initial}
      onContinue={onContinue}
      withWeight={withWeight}
      who={withWeight ? "Zainab" : undefined}
    />
  );
}

describe("HeightStepDialog weight (R38)", () => {
  it("asks for no weight on a person's own capture", () => {
    render(<Step />);
    expect(screen.queryByTestId("weight-field")).toBeNull();
    expect(screen.getByText("Your Height")).toBeInTheDocument();
  });

  it("asks for an optional weight on a client's, and hands it back in kg", () => {
    const onContinue = vi.fn();
    render(<Step withWeight start="metric" onContinue={onContinue} />);
    expect(screen.getByText("Zainab’s Height")).toBeInTheDocument();
    expect(
      screen.getByText("Without weight the result is a little less accurate."),
    ).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Continue" }));
    expect(onContinue).toHaveBeenLastCalledWith(173, null);
    fireEvent.change(screen.getByLabelText("Weight (optional)"), {
      target: { value: "68.5" },
    });
    fireEvent.click(screen.getByRole("button", { name: "Continue" }));
    expect(onContinue).toHaveBeenLastCalledWith(173, 68.5);
  });

  it("refuses a weight out of range and says the range", () => {
    const onContinue = vi.fn();
    render(<Step withWeight start="metric" onContinue={onContinue} />);
    fireEvent.change(screen.getByLabelText("Weight (optional)"), {
      target: { value: "12" },
    });
    expect(screen.getByText("Weight is 25 to 300 kg.")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Continue" }));
    expect(onContinue).not.toHaveBeenCalled();
  });

  it("reads pounds in the imperial system", () => {
    const onContinue = vi.fn();
    render(<Step withWeight onContinue={onContinue} />);
    fireEvent.change(screen.getByLabelText("Weight (optional)"), {
      target: { value: "150" },
    });
    fireEvent.click(screen.getByRole("button", { name: "Continue" }));
    expect(onContinue).toHaveBeenLastCalledWith(172.7, 68);
  });
});

describe("HeightStepDialog", () => {
  it("opens on step 1 of 2 with the stored height in feet and inches", () => {
    render(<Step />);
    expect(screen.getByText("Your Height")).toBeInTheDocument();
    expect(screen.getByText("Step 1 of 2 · Height")).toBeInTheDocument();
    expect(screen.getByTestId("height-field-ft")).toHaveValue("5");
    expect(screen.getByTestId("height-field-in")).toHaveValue("8");
    expect(
      screen.getByText("Enter a height from 3 ft 3 in to 7 ft 7 in."),
    ).toBeInTheDocument();
  });

  it("Continue hands back canonical centimetres", () => {
    const onContinue = vi.fn();
    render(<Step onContinue={onContinue} />);
    fireEvent.click(screen.getByRole("button", { name: "Continue" }));
    expect(onContinue).toHaveBeenCalledWith(172.7);
  });

  it("an out-of-range height shows the range as an error and blocks Continue", () => {
    const onContinue = vi.fn();
    render(<Step onContinue={onContinue} />);
    fireEvent.change(screen.getByTestId("height-field-ft"), {
      target: { value: "8" },
    });
    fireEvent.change(screen.getByTestId("height-field-in"), {
      target: { value: "2" },
    });
    expect(screen.getByRole("alert")).toHaveTextContent(
      "Enter a height from 3 ft 3 in to 7 ft 7 in.",
    );
    expect(screen.getByTestId("height-field-ft")).toHaveAttribute(
      "aria-invalid",
      "true",
    );
    fireEvent.click(screen.getByRole("button", { name: "Continue" }));
    expect(onContinue).not.toHaveBeenCalled();
  });

  it("the cm switch shows one box with the same height", () => {
    const onContinue = vi.fn();
    render(<Step onContinue={onContinue} />);
    fireEvent.click(screen.getByRole("button", { name: "cm" }));
    expect(screen.getByTestId("height-field-cm")).toHaveValue("173");
    expect(screen.queryByTestId("height-field-ft")).toBeNull();
    expect(
      screen.getByText("Enter a height from 100 to 230 cm."),
    ).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Continue" }));
    expect(onContinue).toHaveBeenCalledWith(173);
  });

  it("starts empty when no height is on file and asks for one", () => {
    const onContinue = vi.fn();
    render(<Step onContinue={onContinue} initial={null} />);
    expect(screen.getByTestId("height-field-ft")).toHaveValue("");
    fireEvent.click(screen.getByRole("button", { name: "Continue" }));
    expect(onContinue).not.toHaveBeenCalled();
    expect(screen.getByRole("alert")).toBeInTheDocument();
  });
});

describe("EditHeightDialog", () => {
  it("saves the new height in centimetres", () => {
    const onSave = vi.fn();
    render(
      <EditHeightDialog
        open
        onOpenChange={vi.fn()}
        system="metric"
        onSystemChange={vi.fn()}
        initialCm={173}
        onSave={onSave}
      />,
    );
    expect(screen.getByText("Edit Height")).toBeInTheDocument();
    fireEvent.change(screen.getByTestId("height-field-cm"), {
      target: { value: "180" },
    });
    fireEvent.click(screen.getByRole("button", { name: "Save Height" }));
    expect(onSave).toHaveBeenCalledWith(180);
  });
});
