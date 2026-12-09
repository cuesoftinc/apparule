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

  it("desktop width follows the size axis (default 480px modal, wide post-detail)", () => {
    const { rerender } = render(
      <Sheet open onOpenChange={() => {}} title="Post">
        <p>Body</p>
      </Sheet>,
    );
    // default: the 480px secondary-flow modal
    expect(screen.getByRole("dialog").className).toContain("md:w-[480px]");
    rerender(
      <Sheet open onOpenChange={() => {}} title="Post" size="wide">
        <p>Body</p>
      </Sheet>,
    );
    // wide: a real md width (not a max-width fighting the base md:w-*),
    // viewport-clamped — the two-column PostDetailView needs the room
    const wide = screen.getByRole("dialog").className;
    expect(wide).not.toContain("md:w-[480px]");
    expect(wide).toContain("md:w-[min(56rem,calc(100vw-4rem))]");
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
});

describe("Sheet compact (the followers and following dialog)", () => {
  it("is a centred card, the tablet width to 1023 then 420px, with no phone grabber", () => {
    render(
      <Sheet open onOpenChange={() => {}} title="ibukun" size="compact">
        <p>Body</p>
      </Sheet>,
    );
    const dialog = screen.getByRole("dialog");
    expect(dialog.className).toContain("md:w-[var(--sheet-card-w)]");
    expect(dialog.className).toContain("lg:w-[420px]");
    expect(dialog.className).toContain("left-[calc(50%+var(--rail-half))]");
    expect(dialog.className).not.toContain("bottom-0");
    expect(screen.getByText("ibukun").className).toContain("text-left");
  });
});
