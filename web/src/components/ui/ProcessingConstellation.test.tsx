import { describe, expect, it } from "vitest";
import { render, screen } from "@testing-library/react";
import { ProcessingConstellation } from "./ProcessingConstellation";

describe("ProcessingConstellation (§8.2b)", () => {
  // The owner's "Measuring…" screen drew this fixed pose (arms down) over
  // their own photo (arms out): it read as landmarks in the wrong places.
  it("shows the photo with no drawn pose over the body", () => {
    render(
      <ProcessingConstellation
        state="processing"
        imageSrc="/demo/outfit-w00.jpg"
      />,
    );
    // next/image src is loader-transformed (custom variant loader in the
    // app, default loader under vitest) — assert the asset identity, not
    // the exact pipeline URL.
    expect(screen.getByRole("img").getAttribute("src")).toContain("outfit-w00");
    expect(screen.queryByTestId("constellation")).toBeNull();
    expect(screen.queryAllByTestId("landmark")).toHaveLength(0);
  });

  it("draws the landmark constellation on the bare card", () => {
    render(<ProcessingConstellation state="processing" />);
    expect(screen.getAllByTestId("landmark").length).toBeGreaterThanOrEqual(13);
  });

  it("processing: landmarks pulse staggered, reduced-motion safe", () => {
    render(<ProcessingConstellation state="processing" />);
    const dots = screen.getAllByTestId("landmark");
    expect(dots[0].getAttribute("class")).toContain("landmark-pulse");
    expect(dots[0].getAttribute("class")).toContain(
      "motion-reduce:animate-none",
    );
    expect(dots[1].getAttribute("style")).toContain("animation-delay");
  });

  // Figma master (64:748): status caption below the photo.
  it("success / failed announce their status", () => {
    const { rerender } = render(<ProcessingConstellation state="success" />);
    expect(screen.getByRole("status")).toHaveTextContent("Done");
    rerender(<ProcessingConstellation state="failed" />);
    expect(screen.getByRole("status")).toHaveTextContent(
      "Couldn't measure — retake",
    );
  });
});
