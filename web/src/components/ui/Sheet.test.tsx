import { describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { useState } from "react";
import { Sheet } from "./Sheet";

describe("Sheet (§8.2)", () => {
  it("renders title + body when open", () => {
    render(
      <Sheet open onOpenChange={() => {}} title="Request this outfit">
        <p>Body</p>
      </Sheet>,
    );
    expect(screen.getByRole("dialog")).toBeInTheDocument();
    expect(screen.getByText("Request this outfit")).toBeInTheDocument();
    expect(screen.getByText("Body")).toBeInTheDocument();
  });

  it("stays unmounted when closed", () => {
    render(
      <Sheet open={false} onOpenChange={() => {}} title="Hidden">
        <p>Body</p>
      </Sheet>,
    );
    expect(screen.queryByRole("dialog")).not.toBeInTheDocument();
  });

  it("renders the MI-10 stepper header with progress", () => {
    render(
      <Sheet
        open
        onOpenChange={() => {}}
        title="Request"
        stepper={{
          steps: ["Measurements", "Notes & budget", "Review"],
          current: 1,
        }}
      >
        <p>Body</p>
      </Sheet>,
    );
    // Figma request dialog: segmented progress + a "Step · n of N" caption
    // (the step name stays in the accessible text).
    const stepper = screen.getByTestId("sheet-stepper");
    expect(stepper).toHaveTextContent("Step · 2 of 3 · Notes & budget");
    expect(screen.getByText(/Step · 2 of 3/)).toHaveAttribute(
      "aria-current",
      "step",
    );
  });

  it("is announced as modal (aria-modal)", () => {
    render(
      <Sheet open onOpenChange={() => {}} title="Request">
        <p>Body</p>
      </Sheet>,
    );
    expect(screen.getByRole("dialog")).toHaveAttribute("aria-modal", "true");
  });

  it("returns focus to the opener on close (2026-07-21 a11y audit)", async () => {
    // Sheets are controlled with no RadixDialog.Trigger, so Radix's default
    // close autofocus has no trigger to return to — the Sheet must capture
    // and restore the opener itself, even after focus moved inside.
    function Harness() {
      const [open, setOpen] = useState(false);
      return (
        <>
          <button onClick={() => setOpen(true)}>Open sheet</button>
          <Sheet open={open} onOpenChange={setOpen} title="Request">
            <button>Inside action</button>
          </Sheet>
        </>
      );
    }
    render(<Harness />);
    const opener = screen.getByRole("button", { name: "Open sheet" });
    await userEvent.click(opener);
    expect(screen.getByRole("dialog")).toBeInTheDocument();
    await userEvent.tab();
    await userEvent.keyboard("{Escape}");
    expect(screen.queryByRole("dialog")).not.toBeInTheDocument();
    expect(opener).toHaveFocus();
  });

  it("close affordance fires onOpenChange(false)", async () => {
    const onOpenChange = vi.fn();
    render(
      <Sheet open onOpenChange={onOpenChange} title="Request">
        <p>Body</p>
      </Sheet>,
    );
    await userEvent.click(screen.getByRole("button", { name: "Close" }));
    expect(onOpenChange).toHaveBeenCalledWith(false);
  });

  // Owner rule: a click or tap outside a sheet closes it, at every size.
  it.each(["default", "compact", "menu"] as const)(
    "a click on the scrim fires onOpenChange(false) (%s)",
    async (size) => {
      const onOpenChange = vi.fn();
      render(
        <Sheet open onOpenChange={onOpenChange} title="Request" size={size}>
          <p>Body</p>
        </Sheet>,
      );
      await userEvent.click(screen.getByText("Body"));
      expect(onOpenChange).not.toHaveBeenCalled();
      const scrim = screen.getByRole("dialog").previousElementSibling;
      expect(scrim).toBeInstanceOf(HTMLElement);
      await userEvent.click(scrim as HTMLElement);
      expect(onOpenChange).toHaveBeenCalledWith(false);
    },
  );
});
