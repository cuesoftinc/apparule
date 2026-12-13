import { describe, expect, it, vi } from "vitest";
import { render, screen, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { AdsCurrencyDialog } from "./AdsCurrencyDialog";
import { AdsDateDialog } from "./AdsDateDialog";
import { AdsTimeDialog } from "./AdsTimeDialog";

describe("AdsDateDialog", () => {
  const open = (onApply = vi.fn()) => {
    render(
      <AdsDateDialog
        open
        onOpenChange={vi.fn()}
        start="2026-12-10"
        end="2026-12-17"
        today="2026-12-06"
        onApply={onApply}
      />,
    );
    return onApply;
  };

  it("opens on the month of the first day with the run marked", () => {
    open();
    expect(screen.getByText("December 2026")).toBeInTheDocument();
    expect(
      screen.getByRole("button", { name: "10 December 2026" }),
    ).toHaveAttribute("aria-pressed", "true");
    expect(
      screen.getByRole("button", { name: "17 December 2026" }),
    ).toHaveAttribute("aria-pressed", "true");
  });

  it("picks a first day, then a last day, and Done applies both", async () => {
    const user = userEvent.setup();
    const onApply = open();
    await user.click(screen.getByRole("button", { name: "12 December 2026" }));
    expect(screen.getByRole("button", { name: "Done" })).toBeDisabled();
    await user.click(screen.getByRole("button", { name: "14 December 2026" }));
    await user.click(screen.getByRole("button", { name: "Done" }));
    expect(onApply).toHaveBeenCalledWith("2026-12-12", "2026-12-14");
  });

  it("a day before today cannot be picked", () => {
    open();
    expect(
      screen.getByRole("button", { name: "5 December 2026" }),
    ).toBeDisabled();
    expect(
      screen.getByRole("button", { name: "6 December 2026" }),
    ).toBeEnabled();
  });

  it("a run longer than thirty days cannot be picked", async () => {
    const user = userEvent.setup();
    open();
    await user.click(screen.getByRole("button", { name: "10 December 2026" }));
    await user.click(screen.getByRole("button", { name: "Next month" }));
    expect(
      screen.getByRole("button", { name: "9 January 2027" }),
    ).toBeEnabled();
    expect(
      screen.getByRole("button", { name: "12 January 2027" }),
    ).toBeDisabled();
  });

  it("Cancel closes without applying", async () => {
    const user = userEvent.setup();
    const onOpenChange = vi.fn();
    const onApply = vi.fn();
    render(
      <AdsDateDialog
        open
        onOpenChange={onOpenChange}
        start="2026-12-10"
        end="2026-12-17"
        today="2026-12-06"
        onApply={onApply}
      />,
    );
    await user.click(screen.getByRole("button", { name: "Cancel" }));
    expect(onOpenChange).toHaveBeenCalledWith(false);
    expect(onApply).not.toHaveBeenCalled();
  });
});

describe("AdsTimeDialog", () => {
  it("marks the current time and Done returns the 24-hour clock", async () => {
    const user = userEvent.setup();
    const onApply = vi.fn();
    render(
      <AdsTimeDialog
        open
        onOpenChange={vi.fn()}
        value="09:00"
        onApply={onApply}
      />,
    );
    expect(screen.getByRole("option", { name: "9 o’clock" })).toHaveAttribute(
      "aria-selected",
      "true",
    );
    await user.click(screen.getByRole("option", { name: "7 o’clock" }));
    await user.click(screen.getByRole("option", { name: "30 minutes" }));
    await user.click(screen.getByRole("option", { name: "PM" }));
    await user.click(screen.getByRole("button", { name: "Done" }));
    expect(onApply).toHaveBeenCalledWith("19:30");
  });
});

describe("AdsCurrencyDialog", () => {
  const setup = (onSelect = vi.fn()) => {
    render(
      <AdsCurrencyDialog
        open
        onOpenChange={vi.fn()}
        currencies={["NGN", "USD", "GBP", "EUR"]}
        value="NGN"
        onSelect={onSelect}
      />,
    );
    return onSelect;
  };

  it("lists the currencies with the chosen one checked", () => {
    setup();
    const group = screen.getByRole("radiogroup", { name: "Currency" });
    expect(within(group).getAllByRole("radio")).toHaveLength(4);
    expect(
      screen.getByRole("radio", { name: /Naira \(NGN\)/ }),
    ).toHaveAttribute("aria-checked", "true");
    expect(screen.getByText("British Pound · £")).toBeInTheDocument();
  });

  it("search narrows the list and picking one selects it", async () => {
    const user = userEvent.setup();
    const onSelect = setup();
    await user.type(
      screen.getByRole("searchbox", { name: "Search currencies" }),
      "pou",
    );
    expect(screen.getAllByRole("radio")).toHaveLength(1);
    await user.click(screen.getByRole("radio", { name: /Pound/ }));
    expect(onSelect).toHaveBeenCalledWith("GBP");
  });

  it("a search with no match says so", async () => {
    const user = userEvent.setup();
    setup();
    await user.type(
      screen.getByRole("searchbox", { name: "Search currencies" }),
      "zzz",
    );
    expect(
      screen.getByText("No currency matches your search"),
    ).toBeInTheDocument();
  });
});
