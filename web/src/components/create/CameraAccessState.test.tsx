import { describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen } from "@testing-library/react";
import { CameraAccessState } from "./CameraAccessState";

const states = ["prompt", "denied", "unavailable", "insecure"] as const;

describe("CameraAccessState", () => {
  for (const status of states) {
    it(`${status}: offers an upload and never Open Settings`, () => {
      render(
        <CameraAccessState
          status={status}
          videoAvailable
          limitNote={null}
          onRequest={vi.fn()}
          onPicked={vi.fn()}
          onPickError={vi.fn()}
        />,
      );
      expect(
        screen.getByRole("button", { name: "Upload From Your Device" }),
      ).toBeVisible();
      expect(screen.queryByText("Open Settings")).toBeNull();
      expect(screen.getByTestId("creator-gallery-input")).toHaveAttribute(
        "accept",
        expect.stringContaining("video/mp4"),
      );
    });
  }

  it("the press asks the browser; a blocked camera explains the lock icon", () => {
    const onRequest = vi.fn();
    const { rerender } = render(
      <CameraAccessState
        status="prompt"
        videoAvailable
        limitNote={null}
        onRequest={onRequest}
        onPicked={vi.fn()}
        onPickError={vi.fn()}
      />,
    );
    fireEvent.click(screen.getByRole("button", { name: "Turn On Camera" }));
    expect(onRequest).toHaveBeenCalledTimes(1);
    rerender(
      <CameraAccessState
        status="denied"
        videoAvailable
        limitNote={null}
        onRequest={onRequest}
        onPicked={vi.fn()}
        onPickError={vi.fn()}
      />,
    );
    expect(screen.getByText(/lock icon in the address bar/)).toBeVisible();
  });
});
