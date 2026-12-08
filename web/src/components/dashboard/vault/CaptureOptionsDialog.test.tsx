import { describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen } from "@testing-library/react";
import { CapabilitiesProvider } from "@/controllers/use-capabilities";
import { ALL_CAPABILITIES } from "@/models/entities/capabilities";
import { CaptureOptionsDialog } from "./CaptureOptionsDialog";

describe("CaptureOptionsDialog", () => {
  it("offers both ways in and the app hint", () => {
    render(
      <CaptureOptionsDialog open onOpenChange={vi.fn()} onPick={vi.fn()} />,
    );
    expect(
      screen.getByRole("dialog", { name: "Take Measurements" }),
    ).toBeInTheDocument();
    expect(screen.getByText("Upload Two Photos")).toBeInTheDocument();
    expect(
      screen.getByText("A front and a side photo, checked before we measure"),
    ).toBeInTheDocument();
    expect(screen.getByText("Enter Manually")).toBeInTheDocument();
    expect(
      screen.getByText(
        "For the best fit, use guided capture in the Apparule app.",
      ),
    ).toBeInTheDocument();
  });

  it("each way in has its own glyph, the note an information glyph and no rule under it", () => {
    render(
      <CaptureOptionsDialog open onOpenChange={vi.fn()} onPick={vi.fn()} />,
    );
    const glyph = (el: Element) =>
      [...el.querySelector("svg")!.classList].find(
        (c) => c.startsWith("lucide-") && c !== "lucide-icon",
      );
    const upload = glyph(screen.getByTestId("capture-option-photo-upload"));
    const manual = glyph(screen.getByTestId("capture-option-manual-entry"));
    expect(upload).toBeTruthy();
    expect(manual).toBeTruthy();
    expect(upload).not.toBe(manual);
    const note = screen.getByTestId("capture-options-note");
    expect(glyph(note)).toMatch(/info/);
    expect(note.className).not.toMatch(/\bborder-b\b/);
  });

  it("picking a way hands its mode up", () => {
    const onPick = vi.fn();
    render(
      <CaptureOptionsDialog open onOpenChange={vi.fn()} onPick={onPick} />,
    );
    fireEvent.click(screen.getByTestId("capture-option-photo-upload"));
    fireEvent.click(screen.getByTestId("capture-option-manual-entry"));
    expect(onPick.mock.calls).toEqual([["photo-upload"], ["manual-entry"]]);
  });

  it("the close control closes", () => {
    const onOpenChange = vi.fn();
    render(
      <CaptureOptionsDialog
        open
        onOpenChange={onOpenChange}
        onPick={vi.fn()}
      />,
    );
    fireEvent.click(screen.getByRole("button", { name: "Close" }));
    expect(onOpenChange).toHaveBeenCalledWith(false);
  });

  it("without photo uploads the photo option is not drawn and tape entry stays", () => {
    const onPick = vi.fn();
    render(
      <CapabilitiesProvider
        initial={{ ...ALL_CAPABILITIES, uploads_images: false }}
      >
        <CaptureOptionsDialog open onOpenChange={vi.fn()} onPick={onPick} />
      </CapabilitiesProvider>,
    );
    expect(screen.queryByTestId("capture-option-photo-upload")).toBeNull();
    expect(screen.queryByText("Upload Two Photos")).toBeNull();
    expect(
      screen.queryByText(
        "For the best fit, use guided capture in the Apparule app.",
      ),
    ).toBeNull();
    expect(screen.getByTestId("capture-uploads-unavailable")).toHaveTextContent(
      "Photo uploads aren’t available on this site yet",
    );
    fireEvent.click(screen.getByTestId("capture-option-manual-entry"));
    expect(onPick).toHaveBeenCalledWith("manual-entry");
  });
});
