import { describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen } from "@testing-library/react";
import { SketchCanvas } from "./SketchCanvas";

// jsdom has no 2D canvas.
HTMLCanvasElement.prototype.getContext = vi.fn(() => ({
  fillRect: vi.fn(),
  beginPath: vi.fn(),
  moveTo: vi.fn(),
  lineTo: vi.fn(),
  stroke: vi.fn(),
  arc: vi.fn(),
  fill: vi.fn(),
})) as never;

const rect = {
  left: 0,
  top: 0,
  width: 512,
  height: 640,
  right: 512,
  bottom: 640,
  x: 0,
  y: 0,
  toJSON: () => ({}),
};

function pad(onStroke = vi.fn(), disabled = false) {
  render(
    <SketchCanvas
      strokes={[]}
      colour="#4F7FC4"
      width={7}
      onStroke={onStroke}
      disabled={disabled}
    />,
  );
  const canvas = screen.getByTestId("sketch-canvas");
  canvas.getBoundingClientRect = () => rect as DOMRect;
  return { canvas, onStroke };
}

describe("SketchCanvas pointer drawing", () => {
  it("reports one stroke per press, drag and release, in the chosen ink", () => {
    const { canvas, onStroke } = pad();
    fireEvent.pointerDown(canvas, { pointerId: 1, clientX: 0, clientY: 0 });
    fireEvent.pointerMove(canvas, { pointerId: 1, clientX: 256, clientY: 320 });
    fireEvent.pointerUp(canvas, { pointerId: 1, clientX: 256, clientY: 320 });
    expect(onStroke).toHaveBeenCalledTimes(1);
    expect(onStroke.mock.calls[0]![0]).toEqual({
      colour: "#4F7FC4",
      width: 7,
      points: [
        [0, 0],
        [512, 640],
      ],
    });
  });

  it("hints at drawing or uploading while empty and steps aside once drawn on", () => {
    const { canvas } = pad();
    expect(screen.getByTestId("sketch-hint")).toHaveTextContent(
      "Draw here, or upload a sketch",
    );
    fireEvent.pointerDown(canvas, { pointerId: 1, clientX: 0, clientY: 0 });
    expect(screen.queryByTestId("sketch-hint")).toBeNull();
  });

  it("ignores moves with no press and a second finger", () => {
    const { canvas, onStroke } = pad();
    fireEvent.pointerMove(canvas, { pointerId: 1, clientX: 10, clientY: 10 });
    fireEvent.pointerDown(canvas, { pointerId: 1, clientX: 0, clientY: 0 });
    fireEvent.pointerDown(canvas, { pointerId: 2, clientX: 5, clientY: 5 });
    fireEvent.pointerUp(canvas, { pointerId: 2 });
    expect(onStroke).not.toHaveBeenCalled();
    fireEvent.pointerCancel(canvas, { pointerId: 1 });
    fireEvent.pointerUp(canvas, { pointerId: 1 });
    expect(onStroke).not.toHaveBeenCalled();
  });

  it("takes nothing while disabled", () => {
    const { canvas, onStroke } = pad(vi.fn(), true);
    fireEvent.pointerDown(canvas, { pointerId: 1, clientX: 0, clientY: 0 });
    fireEvent.pointerUp(canvas, { pointerId: 1 });
    expect(onStroke).not.toHaveBeenCalled();
  });
});
