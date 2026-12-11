// AvatarCropper: the photo moves (drag, arrow keys) and scales (slider,
// wheel) under a square stage; Choose hands back the encoded square, sized
// from the source's own pixels.
import { describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { AvatarCropper, CROP_STAGE } from "./AvatarCropper";

const PICTURE = new Blob(["jpeg"], { type: "image/jpeg" });

function setup(overrides: Partial<Parameters<typeof AvatarCropper>[0]> = {}) {
  const encode = vi.fn().mockResolvedValue(PICTURE);
  const onChoose = vi.fn();
  const onCancel = vi.fn();
  render(
    <AvatarCropper
      src="blob:photo"
      encode={encode}
      onChoose={onChoose}
      onCancel={onCancel}
      {...overrides}
    />,
  );
  const stage = screen.getByTestId("crop-stage");
  const image = stage.querySelector("img") as HTMLImageElement;
  const load = (width: number, height: number) => {
    Object.defineProperty(image, "naturalWidth", {
      value: width,
      configurable: true,
    });
    Object.defineProperty(image, "naturalHeight", {
      value: height,
      configurable: true,
    });
    fireEvent.load(image);
  };
  const choose = () =>
    userEvent.click(screen.getByRole("button", { name: "Choose" }));
  return { encode, onChoose, onCancel, stage, image, load, choose };
}

describe("AvatarCropper", () => {
  it("holds Choose back until the photo has loaded", () => {
    const { load } = setup();
    expect(screen.getByRole("button", { name: "Choose" })).toBeDisabled();
    expect(screen.getByLabelText("Zoom")).toBeDisabled();
    load(2000, 1000);
    expect(screen.getByRole("button", { name: "Choose" })).toBeEnabled();
  });

  it("writes the middle square of a landscape photo, at its own pixels", async () => {
    const { load, choose, encode, onChoose } = setup();
    load(2000, 1000);
    await choose();
    await waitFor(() => expect(onChoose).toHaveBeenCalledWith(PICTURE));
    const request = encode.mock.calls[0]![0];
    expect(request.side).toBeCloseTo(1000);
    expect(request.sx).toBeCloseTo(500);
    expect(request.sy).toBeCloseTo(0);
    expect(request.size).toBe(1000);
  });

  it("caps a large photo at 1024 and never upscales a small one", async () => {
    const big = setup();
    big.load(4000, 3000);
    await big.choose();
    await waitFor(() => expect(big.encode).toHaveBeenCalled());
    expect(big.encode.mock.calls[0]![0].size).toBe(1024);
  });

  it("does not enlarge a photo smaller than the limit", async () => {
    const small = setup();
    small.load(200, 300);
    await small.choose();
    await waitFor(() => expect(small.encode).toHaveBeenCalled());
    const request = small.encode.mock.calls[0]![0];
    expect(request.side).toBeCloseTo(200);
    expect(request.size).toBe(200);
  });

  it("scales with the slider: twice the zoom takes half the side", async () => {
    const { load, choose, encode } = setup();
    load(2000, 1000);
    fireEvent.change(screen.getByLabelText("Zoom"), { target: { value: "2" } });
    await choose();
    await waitFor(() => expect(encode).toHaveBeenCalled());
    const request = encode.mock.calls[0]![0];
    expect(request.side).toBeCloseTo(500);
    expect(request.size).toBe(500);
  });

  it("scales with the wheel", async () => {
    const { load, stage } = setup();
    load(2000, 1000);
    fireEvent.wheel(stage, { deltaY: -500 });
    await waitFor(() => expect(screen.getByLabelText("Zoom")).toHaveValue("2"));
  });

  it("moves under the pointer and stops at the photo's edge", async () => {
    const { load, stage, choose, encode } = setup();
    load(2000, 1000);
    fireEvent.pointerDown(stage, { clientX: 200, clientY: 100, pointerId: 1 });
    fireEvent.pointerMove(stage, { clientX: 100, clientY: 100, pointerId: 1 });
    fireEvent.pointerUp(stage, { pointerId: 1 });
    await choose();
    await waitFor(() => expect(encode).toHaveBeenCalledTimes(1));
    const scale = CROP_STAGE / 1000;
    expect(encode.mock.calls[0]![0].sx).toBeCloseTo(500 + 100 / scale);
  });

  it("will not move past the edge", async () => {
    const { load, stage, choose, encode } = setup();
    load(2000, 1000);
    fireEvent.pointerDown(stage, { clientX: 2000, clientY: 0, pointerId: 1 });
    fireEvent.pointerMove(stage, { clientX: -2000, clientY: 0, pointerId: 1 });
    fireEvent.pointerUp(stage, { pointerId: 1 });
    await choose();
    await waitFor(() => expect(encode).toHaveBeenCalled());
    const request = encode.mock.calls[0]![0];
    expect(request.sx + request.side).toBeCloseTo(2000);
  });

  it("moves with the arrow keys and zooms with plus", async () => {
    const { load, stage, choose, encode } = setup();
    load(2000, 1000);
    fireEvent.keyDown(stage, { key: "ArrowRight" });
    fireEvent.keyDown(stage, { key: "+" });
    expect(screen.getByLabelText("Zoom")).toHaveValue("1.1");
    await choose();
    await waitFor(() => expect(encode).toHaveBeenCalled());
    const request = encode.mock.calls[0]![0];
    expect(request.side).toBeCloseTo(1000 / 1.1);
    // The photo moved 8 px right under the stage, so the square sits 8 px left.
    expect(request.sx).toBeCloseTo(1000 - (CROP_STAGE / 2 + 8) / (0.288 * 1.1));
  });

  it("cancels", async () => {
    const { onCancel } = setup();
    await userEvent.click(screen.getByRole("button", { name: "Cancel" }));
    expect(onCancel).toHaveBeenCalledTimes(1);
  });

  it("says so when the photo cannot be opened", () => {
    const { image } = setup();
    fireEvent.error(image);
    expect(screen.getByRole("alert")).toHaveTextContent(
      "That photo couldn’t be opened. Choose another.",
    );
    expect(screen.getByRole("button", { name: "Choose" })).toBeDisabled();
  });

  it("reports a picture that could not be drawn and chooses nothing", async () => {
    const { load, choose, onChoose } = setup({
      encode: vi.fn().mockRejectedValue(new Error("encode_failed")),
    });
    load(500, 500);
    await choose();
    expect(await screen.findByRole("alert")).toHaveTextContent(
      "Couldn’t prepare your photo. Try again.",
    );
    expect(onChoose).not.toHaveBeenCalled();
  });
});
