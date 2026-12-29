import { beforeEach, describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen } from "@testing-library/react";
import { useState } from "react";
import type { UnitSystem } from "@/lib/height";
import type { MeasurementTemplate } from "@/models/entities/measurement";
import { manualAdvisory, ManualEntryDialog } from "./ManualEntryDialog";

function Dialog({
  onSave = vi.fn().mockResolvedValue(undefined),
  template = "women" as MeasurementTemplate,
  start = "imperial" as UnitSystem,
  values = { shoulder: 38.1, bust: 92.7 } as Record<string, number>,
  height = 172.7 as number | null,
  toFloor = [] as string[],
}) {
  const [system, setSystem] = useState<UnitSystem>(start);
  return (
    <ManualEntryDialog
      open
      onOpenChange={vi.fn()}
      template={template}
      system={system}
      onSystemChange={setSystem}
      initialValuesCm={values}
      initialHeightCm={height}
      initialToFloor={toFloor}
      draftScope="me"
      onSave={onSave}
    />
  );
}

describe("manualAdvisory", () => {
  it("speaks the unit the person types and never blocks", () => {
    expect(manualAdvisory(10, 30, 60, "metric")).toBe(
      "Double-check this one — outside the usual 30–60 cm.",
    );
    expect(manualAdvisory(10, 30, 60, "imperial")).toBe(
      "Double-check this one — outside the usual 11.8–23.6 in.",
    );
    expect(manualAdvisory(40, 30, 60, "metric")).toBeUndefined();
    expect(manualAdvisory(null, 30, 60, "metric")).toBeUndefined();
  });
});

describe("ManualEntryDialog", () => {
  beforeEach(() => window.localStorage.clear());

  it("asks for what is not measured yet first, each with how to take it", () => {
    render(<Dialog />);
    const names = screen
      .getAllByTestId(/^manual-(?!height|weight|save|entry)/)
      .map((field) => field.getAttribute("data-testid"));
    expect(names[0]).toBe("manual-under_bust");
    expect(names.slice(-2)).toEqual(["manual-shoulder", "manual-bust"]);
    expect(screen.getByTestId("howto-shoulder")).toHaveTextContent(
      "Across the back, from the tip of one shoulder to the tip of the other.",
    );
  });

  it("keeps what was typed until it is saved", async () => {
    const { unmount } = render(<Dialog />);
    fireEvent.change(screen.getByTestId("manual-waist"), {
      target: { value: "32" },
    });
    unmount();
    const { unmount: close } = render(<Dialog />);
    expect(screen.getByTestId("manual-waist")).toHaveValue("32.0");
    fireEvent.click(screen.getByTestId("manual-save"));
    await vi.waitFor(() => expect(window.localStorage).toHaveLength(0));
    close();
    render(<Dialog />);
    expect(screen.getByTestId("manual-waist")).toHaveValue("");
  });

  it("a mistake taken back does not return with the draft", () => {
    const { unmount } = render(<Dialog />);
    const bust = screen.getByTestId("manual-bust");
    fireEvent.change(bust, { target: { value: "63.5" } });
    fireEvent.change(bust, { target: { value: "36.5" } });
    unmount();
    render(<Dialog />);
    expect(screen.getByTestId("manual-bust")).toHaveValue("36.5");
  });

  it("a change of a millimetre is saved", async () => {
    const onSave = vi.fn().mockResolvedValue(undefined);
    render(<Dialog start="metric" onSave={onSave} values={{ waist: 98 }} />);
    fireEvent.change(screen.getByTestId("manual-waist"), {
      target: { value: "98.1" },
    });
    fireEvent.click(screen.getByTestId("manual-save"));
    await vi.waitFor(() => expect(onSave).toHaveBeenCalled());
    expect(onSave.mock.calls[0]![0].measurements).toEqual([
      { name: "waist", value_cm: 98.1 },
    ]);
  });

  it("a value left alone goes back as it came, through both units", async () => {
    const onSave = vi.fn().mockResolvedValue(undefined);
    render(<Dialog start="metric" onSave={onSave} values={{ bust: 98.2 }} />);
    fireEvent.click(screen.getByRole("radio", { name: "ft in" }));
    expect(screen.getByTestId("manual-bust")).toHaveValue("38.7");
    fireEvent.click(screen.getByRole("radio", { name: "cm" }));
    fireEvent.click(screen.getByTestId("manual-save"));
    await vi.waitFor(() => expect(onSave).toHaveBeenCalled());
    expect(onSave.mock.calls[0]![0].measurements).toEqual([
      { name: "bust", value_cm: 98.2 },
    ]);
  });

  it("says to the floor only of lengths typed under the line that asks for it", async () => {
    const onSave = vi.fn().mockResolvedValue(undefined);
    render(
      <Dialog
        onSave={onSave}
        values={{ skirt_length: 95.2, gown_length: 131.1 }}
        toFloor={["gown_length"]}
      />,
    );
    fireEvent.change(screen.getByTestId("manual-trouser_length"), {
      target: { value: "41" },
    });
    fireEvent.click(screen.getByTestId("manual-save"));
    await vi.waitFor(() => expect(onSave).toHaveBeenCalled());
    expect(onSave.mock.calls[0]![0].measurements).toEqual([
      { name: "trouser_length", value_cm: 104.1, to_floor: true },
      { name: "gown_length", value_cm: 131.1, to_floor: true },
      { name: "skirt_length", value_cm: 95.2 },
    ]);
  });

  it("fills in what the vault holds, in inches, with the template's fields", () => {
    render(<Dialog />);
    expect(
      screen.getByRole("dialog", { name: "Enter Measurements" }),
    ).toBeInTheDocument();
    expect(screen.getByTestId("manual-shoulder")).toHaveValue("15.0");
    expect(screen.getByTestId("manual-bust")).toHaveValue("36.5");
    expect(screen.getByTestId("manual-under_bust")).toHaveValue("");
    expect(screen.getByLabelText("Shoulder to bust point")).toBeInTheDocument();
    expect(screen.getByTestId("manual-height-ft")).toHaveValue("5");
  });

  it("the men's set lists the men's fields", () => {
    render(<Dialog template="men" values={{}} />);
    expect(screen.getByLabelText("Chest")).toBeInTheDocument();
    expect(screen.getByLabelText("Trouser inseam")).toBeInTheDocument();
    expect(screen.queryByLabelText("Bust")).toBeNull();
  });

  it("saves the entered values as canonical centimetres with the height", async () => {
    const onSave = vi.fn().mockResolvedValue(undefined);
    render(<Dialog onSave={onSave} />);
    fireEvent.change(screen.getByTestId("manual-waist"), {
      target: { value: "32" },
    });
    fireEvent.click(screen.getByTestId("manual-save"));
    await vi.waitFor(() => expect(onSave).toHaveBeenCalled());
    const entry = onSave.mock.calls[0]![0];
    expect(entry.heightCm).toBe(172.7);
    expect(entry.weightKg).toBeNull();
    expect(entry.measurements).toEqual(
      expect.arrayContaining([
        { name: "waist", value_cm: 81.3 },
        { name: "shoulder", value_cm: 38.1 },
      ]),
    );
  });

  it("switching to cm converts what was typed and keeps the same body", async () => {
    const onSave = vi.fn().mockResolvedValue(undefined);
    render(<Dialog onSave={onSave} />);
    fireEvent.click(screen.getByRole("radio", { name: "cm" }));
    expect(screen.getByTestId("manual-shoulder")).toHaveValue("38.1");
    expect(screen.getByTestId("manual-height-cm")).toHaveValue("173");
    fireEvent.click(screen.getByTestId("manual-save"));
    await vi.waitFor(() => expect(onSave).toHaveBeenCalled());
    expect(onSave.mock.calls[0]![0].measurements).toContainEqual({
      name: "shoulder",
      value_cm: 38.1,
    });
  });

  it("a bad height reads as an error and turns Save off", () => {
    render(<Dialog />);
    fireEvent.change(screen.getByTestId("manual-height-ft"), {
      target: { value: "8" },
    });
    fireEvent.change(screen.getByTestId("manual-height-in"), {
      target: { value: "2" },
    });
    expect(screen.getByRole("alert")).toHaveTextContent(
      "Enter a height from 3 ft 3 in to 7 ft 7 in.",
    );
    expect(screen.getByTestId("manual-save")).toBeDisabled();
  });

  it("an unusual value asks for a double-check and still saves", () => {
    render(<Dialog values={{}} />);
    fireEvent.change(screen.getByTestId("manual-waist"), {
      target: { value: "3" },
    });
    expect(screen.getByRole("status")).toHaveTextContent(
      "Double-check this one",
    );
    expect(screen.getByTestId("manual-save")).toBeEnabled();
  });

  it("nothing entered keeps Save off; a failed save says so and stays open", async () => {
    const onSave = vi.fn().mockRejectedValue(new Error("x"));
    render(<Dialog values={{}} onSave={onSave} />);
    expect(screen.getByTestId("manual-save")).toBeDisabled();
    fireEvent.change(screen.getByTestId("manual-hip"), {
      target: { value: "40" },
    });
    fireEvent.click(screen.getByTestId("manual-save"));
    expect(
      await screen.findByText("Couldn’t save the session — try again."),
    ).toBeInTheDocument();
  });

  it("a height is required: Save stays off until one is typed (R130)", async () => {
    const onSave = vi.fn().mockResolvedValue(undefined);
    render(<Dialog height={null} onSave={onSave} />);
    expect(screen.getByTestId("manual-save")).toBeDisabled();
    fireEvent.change(screen.getByTestId("manual-height-ft"), {
      target: { value: "5" },
    });
    fireEvent.change(screen.getByTestId("manual-height-in"), {
      target: { value: "8" },
    });
    expect(screen.getByTestId("manual-save")).toBeEnabled();
    fireEvent.click(screen.getByTestId("manual-save"));
    await vi.waitFor(() => expect(onSave).toHaveBeenCalled());
    expect(onSave.mock.calls[0]![0].heightCm).toBe(172.7);
  });

  it("the weight is optional and saves as canonical kilograms", async () => {
    const onSave = vi.fn().mockResolvedValue(undefined);
    render(<Dialog onSave={onSave} />);
    expect(screen.getByTestId("manual-weight")).toHaveTextContent(
      "Weight (Optional)",
    );
    fireEvent.change(screen.getByTestId("manual-weight-input"), {
      target: { value: "150" },
    });
    fireEvent.click(screen.getByTestId("manual-save"));
    await vi.waitFor(() => expect(onSave).toHaveBeenCalled());
    expect(onSave.mock.calls[0]![0].weightKg).toBe(68);
  });

  it("a weight outside 25 to 300 kg reads as an error and turns Save off", () => {
    render(<Dialog />);
    fireEvent.change(screen.getByTestId("manual-weight-input"), {
      target: { value: "20" },
    });
    expect(screen.getByRole("alert")).toHaveTextContent(
      "Enter a weight from 55 to 661 lb.",
    );
    expect(screen.getByTestId("manual-save")).toBeDisabled();
  });

  it("switching to cm keeps the same weight in kilograms", async () => {
    const onSave = vi.fn().mockResolvedValue(undefined);
    render(<Dialog onSave={onSave} />);
    fireEvent.change(screen.getByTestId("manual-weight-input"), {
      target: { value: "150" },
    });
    fireEvent.click(screen.getByRole("radio", { name: "cm" }));
    expect(screen.getByTestId("manual-weight-input")).toHaveValue("68");
    fireEvent.click(screen.getByTestId("manual-save"));
    await vi.waitFor(() => expect(onSave).toHaveBeenCalled());
    expect(onSave.mock.calls[0]![0].weightKg).toBe(68);
  });
});
