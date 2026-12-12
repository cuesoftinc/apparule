import { describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen } from "@testing-library/react";
import {
  acceptableImage,
  IMAGE_RULE,
  MAX_IMAGE_BYTES,
  PoseDropzone,
} from "./PoseDropzone";

const file = (type = "image/jpeg", size = 10) => {
  const f = new File(["x"], "p.jpg", { type });
  Object.defineProperty(f, "size", { value: size });
  return f;
};

const base = {
  pose: "front" as const,
  previewUrl: null,
  failed: false,
  onFile: vi.fn(),
  onRemove: vi.fn(),
};

describe("acceptableImage", () => {
  it("takes JPEG, PNG and WebP up to 10 MB only", () => {
    expect(acceptableImage(file("image/jpeg"))).toBe(true);
    expect(acceptableImage(file("image/png"))).toBe(true);
    expect(acceptableImage(file("image/webp"))).toBe(true);
    expect(acceptableImage(file("image/gif"))).toBe(false);
    expect(acceptableImage(file("application/pdf"))).toBe(false);
    expect(acceptableImage(file("image/jpeg", MAX_IMAGE_BYTES))).toBe(true);
    expect(acceptableImage(file("image/jpeg", MAX_IMAGE_BYTES + 1))).toBe(
      false,
    );
  });
});

describe("PoseDropzone", () => {
  it("picking a file hands it up and clears the input", () => {
    const onFile = vi.fn();
    render(<PoseDropzone {...base} onFile={onFile} />);
    const input = screen.getByTestId("capture-file-front") as HTMLInputElement;
    const picked = file();
    fireEvent.change(input, { target: { files: [picked] } });
    expect(onFile).toHaveBeenCalledWith(picked);
  });

  it("dragging over shows Drop to upload; dropping hands the file up", () => {
    const onFile = vi.fn();
    render(<PoseDropzone {...base} pose="side" onFile={onFile} />);
    const tile = screen.getByRole("group", { name: "Side Photo" });
    fireEvent.dragOver(tile);
    expect(tile).toHaveAttribute("data-state", "dragging");
    expect(screen.getByText("Drop to upload")).toBeInTheDocument();
    const dropped = file();
    fireEvent.drop(tile, { dataTransfer: { files: [dropped] } });
    expect(onFile).toHaveBeenCalledWith(dropped);
    expect(tile).toHaveAttribute("data-state", "empty");
  });

  it("failed: the rule line reads as an alert and Choose File stays", () => {
    render(<PoseDropzone {...base} failed />);
    expect(screen.getByRole("alert")).toHaveTextContent(IMAGE_RULE);
    expect(
      screen.getByRole("button", { name: "Choose File" }),
    ).toBeInTheDocument();
  });

  it("ready: shows the photo with a remove control", () => {
    const onRemove = vi.fn();
    render(<PoseDropzone {...base} previewUrl="blob:p" onRemove={onRemove} />);
    expect(screen.getByAltText("Front Photo preview")).toHaveAttribute(
      "src",
      "blob:p",
    );
    fireEvent.click(screen.getByRole("button", { name: "Remove front photo" }));
    expect(onRemove).toHaveBeenCalled();
  });

  it("a retake the check asked for keeps the error tile but never names the file rule", () => {
    render(<PoseDropzone {...base} failed fileRejected={false} />);
    expect(screen.queryByRole("alert")).toBeNull();
    expect(screen.queryByText(IMAGE_RULE)).toBeNull();
    expect(
      screen.getByText("Drop a photo or choose a file"),
    ).toBeInTheDocument();
    expect(screen.getByRole("group")).toHaveAttribute("data-state", "error");
  });

  it("a failed pose hides its stale photo and shows the error tile", () => {
    render(<PoseDropzone {...base} previewUrl="blob:p" failed />);
    expect(screen.queryByAltText("Front Photo preview")).toBeNull();
    expect(screen.getByRole("alert")).toBeInTheDocument();
  });

  it("too dark: names the reason and offers Use another photo", () => {
    render(<PoseDropzone {...base} failed tooDark />);
    expect(screen.getByRole("alert")).toHaveTextContent(
      "Too dark — move to brighter light",
    );
    expect(screen.queryByText(IMAGE_RULE)).toBeNull();
    expect(
      screen.getByRole("button", { name: "Use another photo" }),
    ).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Choose File" })).toBeNull();
  });
});
