import { describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen } from "@testing-library/react";
import { useState } from "react";
import type { UnitSystem } from "@/lib/height";
import { EditHeightDialog, HeightStepDialog } from "./HeightDialogs";

function Step({
  onContinue = vi.fn(),
  initial = 172.7 as number | null,
  start = "imperial" as UnitSystem,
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
    />
  );
}

describe("HeightStepDialog weight (R38)", () => {
  it("asks for an optional weight beside the height", () => {
    render(<Step />);
    expect(screen.getByText("Weight (Optional)")).toBeInTheDocument();
    expect(
      screen.getByText("Optional. Adds accuracy to your girth measures."),
    ).toBeInTheDocument();
  });

  it("hands back the typed weight in kg", () => {
    const onContinue = vi.fn();
    render(<Step onContinue={onContinue} start="metric" />);
    fireEvent.change(screen.getByTestId("weight-field-input"), {
      target: { value: "68.5" },
    });
    fireEvent.click(screen.getByRole("button", { name: "Continue" }));
    expect(onContinue).toHaveBeenCalledWith(173, 68.5);
  });

  it("pounds are read into kg beside feet and inches", () => {
    const onContinue = vi.fn();
    render(<Step onContinue={onContinue} />);
    fireEvent.change(screen.getByTestId("weight-field-input"), {
      target: { value: "150" },
    });
    fireEvent.click(screen.getByRole("button", { name: "Continue" }));
    expect(onContinue).toHaveBeenCalledWith(172.7, 68);
  });

  it("a weight out of range blocks Continue and names the range", () => {
    const onContinue = vi.fn();
    render(<Step onContinue={onContinue} start="metric" />);
    fireEvent.change(screen.getByTestId("weight-field-input"), {
      target: { value: "10" },
    });
    expect(
      screen.getByText("Enter a weight from 25 to 300 kg."),
    ).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Continue" }));
    expect(onContinue).not.toHaveBeenCalled();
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
    expect(onContinue).toHaveBeenCalledWith(172.7, null);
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
    expect(onContinue).toHaveBeenCalledWith(173, null);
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

describe("HeightStepDialog for a client", () => {
  it("names the client and says their, never your", () => {
    render(
      <HeightStepDialog
        who="Zainab"
        open
        onBack={vi.fn()}
        onOpenChange={vi.fn()}
        system="metric"
        onSystemChange={vi.fn()}
        initialCm={null}
        onContinue={vi.fn()}
      />,
    );
    expect(
      screen.getByRole("dialog", { name: "Zainab’s Height" }),
    ).toBeInTheDocument();
    expect(
      screen.getByText("Optional. Adds accuracy to their girth measures."),
    ).toBeInTheDocument();
    expect(screen.getByRole("dialog").textContent).not.toMatch(/\byour\b/i);
  });
});
