import { beforeEach, describe, expect, it, vi } from "vitest";
import { useState } from "react";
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

// flows/vault.md §5, M-12: the dashboard takes no camera; two files are picked, one per pose, and both go up together.
function Journey({ upload }: { upload: ReturnType<typeof vi.fn> }) {
  const [stage, setStage] = useState<"photos" | "height" | "checking" | null>(
    "photos",
  );
  return (
    <CaptureFlow
      stage={stage}
      onStageChange={setStage as never}
      capture={
        {
          qcFailure: null,
          repick: vi.fn(),
          dismiss: vi.fn(),
          upload,
        } as unknown as React.ComponentProps<typeof CaptureFlow>["capture"]
      }
      system="metric"
      onSystemChange={vi.fn()}
      initialHeightCm={170}
      onHeightChosen={vi.fn()}
      onEnterManually={vi.fn()}
    />
  );
}

describe("CaptureFlow upload-only journey", () => {
  it("two picked files, one per pose, are sent together with the height", async () => {
    luma.value = 120;
    const upload = vi.fn(async () => "results");
    render(<Journey upload={upload} />);
    const front = new File(["f"], "front.jpg", { type: "image/jpeg" });
    const side = new File(["s"], "side.jpg", { type: "image/jpeg" });
    fireEvent.change(screen.getByTestId("capture-file-front"), {
      target: { files: [front] },
    });
    fireEvent.change(screen.getByTestId("capture-file-side"), {
      target: { files: [side] },
    });
    for (const pose of ["front", "side"]) {
      const input = screen.getByTestId(`capture-file-${pose}`);
      expect(input).toHaveAttribute("type", "file");
      expect(input).not.toHaveAttribute("capture");
    }
    fireEvent.click(await screen.findByTestId("measure-me"));
    fireEvent.click(await screen.findByRole("button", { name: "Continue" }));
    expect(upload).toHaveBeenCalledTimes(1);
    expect(upload).toHaveBeenCalledWith(front, side, 170, null);
  });

  it("one file alone cannot be measured", () => {
    luma.value = 120;
    render(<Journey upload={vi.fn()} />);
    fireEvent.change(screen.getByTestId("capture-file-front"), {
      target: { files: [new File(["f"], "f.jpg", { type: "image/jpeg" })] },
    });
    expect(screen.getByTestId("measure-me")).toBeDisabled();
  });
});
