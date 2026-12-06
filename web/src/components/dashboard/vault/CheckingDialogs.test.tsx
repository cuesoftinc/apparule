import { describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen } from "@testing-library/react";
import { CheckingDialog, UploadErrorDialog } from "./CheckingDialogs";

describe("CheckingDialog", () => {
  it("says what it is doing, with the front photo beside it", () => {
    render(
      <CheckingDialog open onOpenChange={vi.fn()} previewUrl="blob:front" />,
    );
    expect(
      screen.getByRole("dialog", { name: "Checking Your Photos" }),
    ).toBeInTheDocument();
    expect(screen.getByRole("status")).toHaveTextContent(
      "Checking your photos",
    );
    expect(screen.getByRole("status")).toHaveTextContent(
      "Checking it follows our rules",
    );
  });
});

describe("UploadErrorDialog", () => {
  it("explains the failure and offers Try Again", () => {
    const onRetry = vi.fn();
    render(<UploadErrorDialog open onOpenChange={vi.fn()} onRetry={onRetry} />);
    expect(screen.getByRole("alert")).toHaveTextContent(
      "Couldn’t upload your photos",
    );
    expect(screen.getByRole("alert")).toHaveTextContent(
      "Your photos stay on this device until they upload.",
    );
    fireEvent.click(screen.getByRole("button", { name: "Try Again" }));
    expect(onRetry).toHaveBeenCalled();
  });
});
