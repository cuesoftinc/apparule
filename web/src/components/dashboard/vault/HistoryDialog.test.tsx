import { describe, expect, it, vi } from "vitest";
import {
  fireEvent,
  render,
  screen,
  waitFor,
  within,
} from "@testing-library/react";
import type { MeasurementSession } from "@/models";
import { formatSessionDate, HistoryDialog } from "./HistoryDialog";

const session = (
  id: string,
  method: MeasurementSession["method"],
  created: string,
  shoulder: number,
  bust: number,
): MeasurementSession => ({
  id,
  customer_id: "acc",
  method,
  input_height_cm: null,
  status: "complete",
  measurements: [
    {
      id: `${id}-s`,
      session_id: id,
      name: "shoulder",
      value_cm: shoulder,
      source: "pipeline",
      confidence: null,
    },
    {
      id: `${id}-b`,
      session_id: id,
      name: "bust",
      value_cm: bust,
      source: "pipeline",
      confidence: null,
    },
  ],
  pipeline_meta: {},
  created_at: created,
});

const sessions = [
  session("a", "mediapipe_2d_v2", "2026-11-22T10:00:00Z", 38.1, 92.7),
  session("b", "manual", "2026-10-12T10:00:00Z", 37.9, 92.4),
];

function setup(over: Partial<React.ComponentProps<typeof HistoryDialog>> = {}) {
  const props: React.ComponentProps<typeof HistoryDialog> = {
    open: true,
    onOpenChange: vi.fn(),
    sessions,
    loading: false,
    system: "metric",
    activeId: "a",
    selectedId: "a",
    onSelect: vi.fn(),
    onDelete: vi.fn(),
    onExport: vi.fn(),
    ...over,
  };
  render(<HistoryDialog {...props} />);
  return props;
}

const correctedScan: MeasurementSession = {
  ...sessions[0]!,
  measurements: [
    ...sessions[0]!.measurements,
    {
      id: "a-b2",
      session_id: "a",
      name: "bust",
      value_cm: 94.5,
      source: "manual_correction",
      confidence: null,
    },
  ],
};

describe("formatSessionDate", () => {
  it("writes the UTC date as Nov 22, 2026", () => {
    expect(formatSessionDate("2026-11-22T23:30:00Z")).toBe("Nov 22, 2026");
  });
});

describe("HistoryDialog", () => {
  it("lists each session as a radio row with date, method, count and headline values", () => {
    setup();
    const rows = within(screen.getByTestId("history-list")).getAllByRole(
      "radio",
    );
    expect(rows).toHaveLength(2);
    expect(rows[0]).toHaveTextContent("Nov 22, 2026");
    expect(rows[0]).toHaveTextContent(
      "Scan · 2 measurements · shoulder 38.1 cm · bust 92.7 cm",
    );
    expect(rows[0]).toHaveAttribute("aria-checked", "true");
    expect(rows[1]).toHaveTextContent("Manual · 2 measurements");
    expect(rows[1]).toHaveAttribute("aria-checked", "false");
    expect(rows[0]).toHaveTextContent("Active");
  });

  it("only the session the vault uses carries Active, whichever is chosen", () => {
    setup({ selectedId: "b" });
    const rows = within(screen.getByTestId("history-list")).getAllByRole(
      "radio",
    );
    expect(screen.getAllByTestId("history-active")).toHaveLength(1);
    expect(rows[0]).toHaveTextContent("Active");
    expect(rows[1]).not.toHaveTextContent("Active");
  });

  it("the headline values read in the page's unit", () => {
    setup({ system: "imperial" });
    expect(screen.getAllByRole("radio")[0]).toHaveTextContent(
      "Scan · 2 measurements · shoulder 15.0 in · bust 36.5 in",
    );
  });

  it("Delete This Session removes the selected one; exports name the format", () => {
    const onDelete = vi.fn();
    const onExport = vi.fn();
    setup({ onDelete, onExport, selectedId: "b" });
    fireEvent.click(
      screen.getByRole("button", { name: "Delete This Session" }),
    );
    expect(onDelete).toHaveBeenCalledWith(sessions[1]);
    fireEvent.click(screen.getByRole("button", { name: "Export CSV" }));
    fireEvent.click(screen.getByRole("button", { name: "Export PDF" }));
    expect(onExport.mock.calls).toEqual([
      [sessions[1], "csv"],
      [sessions[1], "pdf"],
    ]);
  });
});

describe("HistoryDialog corrections", () => {
  const onCorrect = vi.fn().mockResolvedValue(undefined);
  const open = (name: string) =>
    fireEvent.click(screen.getByRole("button", { name }));

  it("a scan's measure offers Correct; a tape entry's does not", () => {
    setup({ onCorrect });
    const values = within(screen.getByTestId("history-values"));
    expect(values.getAllByRole("button", { name: /^Correct / })).toHaveLength(
      2,
    );
  });

  it("a tape session lists its values with no Correct", () => {
    setup({ onCorrect, selectedId: "b" });
    const values = within(screen.getByTestId("history-values"));
    expect(values.queryByRole("button", { name: /^Correct / })).toBeNull();
    expect(screen.getByTestId("history-value-shoulder")).toHaveTextContent(
      "37.9 cm",
    );
  });

  it("shows nothing about values when no correction handler is given", () => {
    setup();
    expect(screen.queryByTestId("history-values")).toBeNull();
  });

  it("a corrected measure shows the corrected value, a Corrected chip and the original", () => {
    setup({ onCorrect, sessions: [correctedScan, sessions[1]!] });
    const bust = screen.getByTestId("history-value-bust");
    expect(bust).toHaveTextContent("94.5 cm");
    expect(screen.getByTestId("corrected-chip-bust")).toHaveTextContent(
      "Corrected",
    );
    expect(screen.getByTestId("original-bust")).toHaveTextContent(
      "Original 92.7 cm",
    );
    expect(screen.queryByTestId("corrected-chip-shoulder")).toBeNull();
    // the corrected measure counts once in the session line
    expect(screen.getAllByRole("radio")[0]).toHaveTextContent(
      "Scan · 2 measurements · shoulder 38.1 cm · bust 94.5 cm",
    );
  });

  it("saves a tape value in cm, as the unit shown", async () => {
    onCorrect.mockClear();
    setup({ onCorrect, system: "imperial" });
    open("Correct Bust");
    const field = screen.getByTestId("correct-bust");
    expect(field).toHaveValue("36.5");
    fireEvent.change(field, { target: { value: "37" } });
    fireEvent.click(screen.getByTestId("correct-save-bust"));
    await waitFor(() => expect(onCorrect).toHaveBeenCalledTimes(1));
    expect(onCorrect).toHaveBeenCalledWith(sessions[0], {
      name: "bust",
      value_cm: 94,
    });
    await waitFor(() =>
      expect(screen.queryByTestId("correct-form-bust")).toBeNull(),
    );
  });

  it("an older length saved as it stood does not become one to the floor; a new one does", async () => {
    onCorrect.mockClear();
    const skirt = {
      ...sessions[0]!,
      measurements: [
        {
          ...sessions[0]!.measurements[0]!,
          name: "skirt_length",
          value_cm: 95,
        },
      ],
    };
    setup({ onCorrect, sessions: [skirt] });
    open("Correct Skirt length");
    fireEvent.click(screen.getByTestId("correct-save-skirt_length"));
    await waitFor(() => expect(onCorrect).toHaveBeenCalledTimes(1));
    expect(onCorrect.mock.lastCall![1]).toEqual({
      name: "skirt_length",
      value_cm: 95,
    });
    await waitFor(() =>
      expect(screen.queryByTestId("correct-form-skirt_length")).toBeNull(),
    );
    open("Correct Skirt length");
    fireEvent.change(screen.getByTestId("correct-skirt_length"), {
      target: { value: "101" },
    });
    fireEvent.click(screen.getByTestId("correct-save-skirt_length"));
    await waitFor(() => expect(onCorrect).toHaveBeenCalledTimes(2));
    expect(onCorrect.mock.lastCall![1]).toEqual({
      name: "skirt_length",
      value_cm: 101,
      to_floor: true,
    });
  });

  it("blocks a value the API would refuse and says the range", () => {
    onCorrect.mockClear();
    setup({ onCorrect });
    open("Correct Bust");
    fireEvent.change(screen.getByTestId("correct-bust"), {
      target: { value: "5" },
    });
    expect(screen.getByRole("alert")).toHaveTextContent(
      "Enter a value between 10 cm and 200 cm.",
    );
    expect(screen.getByTestId("correct-save-bust")).toBeDisabled();
    fireEvent.change(screen.getByTestId("correct-bust"), {
      target: { value: "abc" },
    });
    expect(screen.getByTestId("correct-save-bust")).toBeDisabled();
    expect(onCorrect).not.toHaveBeenCalled();
  });

  it("a value outside the usual range asks for a double-check and still saves", async () => {
    onCorrect.mockClear();
    setup({ onCorrect });
    open("Correct Bust");
    fireEvent.change(screen.getByTestId("correct-bust"), {
      target: { value: "170" },
    });
    expect(screen.getByRole("status")).toHaveTextContent(
      "Double-check this one — outside the usual 60–160 cm.",
    );
    fireEvent.click(screen.getByTestId("correct-save-bust"));
    await waitFor(() =>
      expect(onCorrect).toHaveBeenCalledWith(sessions[0], {
        name: "bust",
        value_cm: 170,
      }),
    );
  });

  it("keeps the form open and says so when the correction is not saved", async () => {
    const failing = vi.fn().mockRejectedValue(new Error("down"));
    setup({ onCorrect: failing });
    open("Correct Bust");
    fireEvent.click(screen.getByTestId("correct-save-bust"));
    expect(
      await screen.findByText("Couldn’t save the correction — try again."),
    ).toBeInTheDocument();
    expect(screen.getByTestId("correct-form-bust")).toBeInTheDocument();
  });

  it("Cancel closes the form without saving", () => {
    onCorrect.mockClear();
    setup({ onCorrect });
    open("Correct Bust");
    fireEvent.click(screen.getByRole("button", { name: "Cancel" }));
    expect(screen.queryByTestId("correct-form-bust")).toBeNull();
    expect(onCorrect).not.toHaveBeenCalled();
  });
});
