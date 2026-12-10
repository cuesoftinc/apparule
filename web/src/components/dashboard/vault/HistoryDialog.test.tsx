import { describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen, within } from "@testing-library/react";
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

  it("choosing a row selects that session", () => {
    const onSelect = vi.fn();
    setup({ onSelect });
    fireEvent.click(screen.getAllByRole("radio")[1]!);
    expect(onSelect).toHaveBeenCalledWith("b");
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

  it("loading shows three skeleton rows and no list", () => {
    setup({ loading: true });
    expect(screen.getByTestId("history-loading")).toHaveAttribute(
      "aria-busy",
      "true",
    );
    expect(screen.getByTestId("history-loading").children).toHaveLength(3);
    expect(screen.queryByTestId("history-list")).toBeNull();
  });

  it("no sessions says so", () => {
    setup({ sessions: [], selectedId: null });
    expect(screen.getByText("No sessions yet.")).toBeInTheDocument();
  });
});
