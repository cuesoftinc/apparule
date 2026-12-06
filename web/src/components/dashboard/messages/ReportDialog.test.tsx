// Report dialog: reasons as radio rows, Send Report once one is picked.
import { describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { ReportDialog } from "./ReportDialog";

const target = { kind: "message" as const, id: "m1", title: "Report Message" };

describe("ReportDialog", () => {
  it("needs a reason before it sends", async () => {
    const onSubmit = vi.fn();
    render(
      <ReportDialog
        target={target}
        submitting={false}
        onSubmit={onSubmit}
        onClose={vi.fn()}
      />,
    );
    const send = screen.getByRole("button", { name: "Send Report" });
    expect(send).toBeDisabled();
    await userEvent.click(screen.getByRole("radio", { name: "Harassment" }));
    expect(screen.getByRole("radio", { name: "Harassment" })).toBeChecked();
    await userEvent.click(send);
    expect(onSubmit).toHaveBeenCalledWith(target, "harassment");
  });

  it("Cancel closes", async () => {
    const onClose = vi.fn();
    render(
      <ReportDialog
        target={target}
        submitting={false}
        onSubmit={vi.fn()}
        onClose={onClose}
      />,
    );
    await userEvent.click(screen.getByRole("button", { name: "Cancel" }));
    expect(onClose).toHaveBeenCalledOnce();
  });

  it("is closed without a target", () => {
    render(
      <ReportDialog
        target={null}
        submitting={false}
        onSubmit={vi.fn()}
        onClose={vi.fn()}
      />,
    );
    expect(screen.queryByRole("dialog")).toBeNull();
  });
});
