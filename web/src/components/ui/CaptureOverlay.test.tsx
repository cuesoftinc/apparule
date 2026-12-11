import { describe, expect, it } from "vitest";
import { render, screen } from "@testing-library/react";
import { CaptureOverlay, outlinePlacement } from "./CaptureOverlay";
import { CAPTURE_OUTLINES } from "./captureOutlines";
import { QC_GUIDANCE } from "./QCHintChip";

describe("CaptureOverlay (§8.2b)", () => {
  it("searching: silhouette pulses gently (MI-12), reduced-motion safe", () => {
    render(<CaptureOverlay guide="searching" />);
    const silhouette = screen.getByTestId("silhouette");
    expect(silhouette.getAttribute("class")).toContain("silhouette-pulse");
    expect(silhouette.getAttribute("class")).toContain(
      "motion-reduce:animate-none",
    );
  });

  it("aligned: guide turns success", () => {
    render(<CaptureOverlay guide="aligned" />);
    const path = screen.getByTestId("silhouette").querySelector("path");
    expect(path).toHaveAttribute("stroke", "var(--ap-success)");
  });

  it("countdown: renders the CountdownRing at the current tick", () => {
    render(<CaptureOverlay guide="countdown" countdownValue={2} />);
    expect(
      screen.getByRole("timer", { name: "Capturing in 2" }),
    ).toBeInTheDocument();
  });

  it("qc-hint: chip slot renders the code's guidance", () => {
    render(<CaptureOverlay guide="qc-hint" qcCode="arms_position" />);
    expect(screen.getByRole("status")).toHaveTextContent(
      QC_GUIDANCE.arms_position,
    );
  });

  it("hosts the camera viewport as children", () => {
    render(
      <CaptureOverlay guide="searching">
        <span data-testid="viewport" />
      </CaptureOverlay>,
    );
    expect(screen.getByTestId("viewport")).toBeInTheDocument();
  });

  it("places every traced outline inside the viewport", () => {
    for (const poses of Object.values(CAPTURE_OUTLINES)) {
      for (const { box } of Object.values(poses)) {
        const [x, y, scale] = outlinePlacement(box)
          .match(/-?\d+(?:\.\d+)?/g)!
          .map(Number);
        expect(x).toBeGreaterThanOrEqual(0);
        expect(x + box[0] * scale).toBeLessThanOrEqual(360);
        expect(y).toBeGreaterThanOrEqual(0);
        expect(y + box[1] * scale).toBeLessThanOrEqual(640);
      }
    }
  });
});
