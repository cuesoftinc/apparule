// The Send Quote dialog sends the due date the designer picked, as their own calendar day.
import { describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";

process.env.TZ = "Africa/Lagos";

vi.mock("@/components/ui/DateInput", () => ({
  minDueDate: () => new Date(2026, 11, 1),
  DateInput: ({ onChange }: { onChange: (date: Date) => void }) => (
    <button type="button" onClick={() => onChange(new Date(2026, 11, 28))}>
      Pick 28 Dec
    </button>
  ),
}));

import { QuoteDialog } from "./OrderDialogs";

describe("QuoteDialog", () => {
  it("sends the picked calendar day, not its UTC date, east of Greenwich", async () => {
    const onSubmit = vi.fn().mockResolvedValue(undefined);
    render(
      <QuoteDialog
        open
        onOpenChange={vi.fn()}
        onSubmit={onSubmit}
        currency="NGN"
      />,
    );
    await userEvent.type(screen.getByLabelText("Quote amount"), "45000");
    await userEvent.click(screen.getByRole("button", { name: "Pick 28 Dec" }));
    await userEvent.click(screen.getByRole("button", { name: /Send Quote/ }));
    expect(onSubmit).toHaveBeenCalledWith({
      quoteCents: 4_500_000,
      dueAt: "2026-12-28",
    });
  });
});
