import { beforeEach, describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen } from "@testing-library/react";
import { CaptureFlow } from "./CaptureFlow";

const luma = vi.hoisted(() => ({ value: 12 as number | null }));
vi.mock("@/lib/photo-brightness", async (importOriginal) => ({
  ...(await importOriginal<typeof import("@/lib/photo-brightness")>()),
  photoLuma: vi.fn(async () => luma.value),
}));

const capture = {
  qcFailure: null,
  repick: vi.fn(),
  dismiss: vi.fn(),
  upload: vi.fn(),
} as unknown as React.ComponentProps<typeof CaptureFlow>["capture"];

function setup() {
  render(
    <CaptureFlow
      stage="photos"
      onStageChange={vi.fn()}
      capture={capture}
      system="metric"
      onSystemChange={vi.fn()}
      initialHeightCm={170}
      onHeightChosen={vi.fn()}
      onEnterManually={vi.fn()}
    />,
  );
}

const pick = (pose: "front" | "side") =>
  fireEvent.change(screen.getByTestId(`capture-file-${pose}`), {
    target: { files: [new File(["x"], "p.jpg", { type: "image/jpeg" })] },
  });

beforeEach(() => {
  URL.createObjectURL = vi.fn(() => "blob:p");
  URL.revokeObjectURL = vi.fn();
});

describe("CaptureFlow brightness", () => {
  it("refuses a dark photo with the reason and Use another photo", async () => {
    luma.value = 12;
    setup();
    pick("front");
    expect(await screen.findByRole("alert")).toHaveTextContent(
      "Too dark — move to brighter light",
    );
    expect(
      screen.getByRole("button", { name: "Use another photo" }),
    ).toBeInTheDocument();
    expect(screen.queryByAltText("Front Photo preview")).toBeNull();
    expect(screen.getByTestId("measure-me")).toBeDisabled();
  });

  it("takes a well-lit photo and clears an earlier dark refusal", async () => {
    luma.value = 12;
    setup();
    pick("front");
    await screen.findByRole("alert");
    luma.value = 120;
    pick("front");
    expect(screen.getByAltText("Front Photo preview")).toBeInTheDocument();
    expect(screen.queryByRole("alert")).toBeNull();
  });
});
