import { describe, expect, it, vi } from "vitest";
import { createRef } from "react";
import { fireEvent, render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { ComposerPhoto } from "@/controllers/use-composer";
import { ComposerMedia, type ComposerMediaHandle } from "./ComposerMedia";

const photo = (id: string): ComposerPhoto => ({
  localId: id,
  file: new File(["x"], `${id}.jpg`, { type: "image/jpeg" }),
  previewUrl: `blob:${id}`,
  uploaded: null,
  refusal: null,
});

function setup(photos: ComposerPhoto[], over = {}) {
  const props = {
    photos,
    dropError: null,
    onFiles: vi.fn(),
    onRemove: vi.fn(),
    onMove: vi.fn(),
    ...over,
  };
  const ref = createRef<ComposerMediaHandle>();
  render(<ComposerMedia ref={ref} {...props} />);
  return { ...props, ref };
}

describe("ComposerMedia", () => {
  it("empty: the dropzone is a button that opens the picker with Enter", async () => {
    setup([]);
    const zone = screen.getByTestId("composer-dropzone");
    expect(zone).toHaveAttribute("role", "button");
    const input = screen.getByTestId("media-input") as HTMLInputElement;
    const click = vi.spyOn(input, "click");
    zone.focus();
    await userEvent.keyboard("{Enter}");
    expect(click).toHaveBeenCalled();
  });

  it("lights while a file is dragged over, and drops files", () => {
    const { onFiles } = setup([]);
    const zone = screen.getByTestId("composer-dropzone");
    const file = new File(["x"], "a.jpg", { type: "image/jpeg" });
    const dataTransfer = { types: ["Files"], files: [file] };
    fireEvent.dragEnter(zone, { dataTransfer });
    expect(zone).toHaveAttribute("data-state", "dragging");
    fireEvent.drop(zone, { dataTransfer });
    expect(zone).toHaveAttribute("data-state", "idle");
    expect(onFiles).toHaveBeenCalledWith([file]);
  });

  it("the picker takes JPEG, PNG and WebP, several at once", () => {
    setup([]);
    const input = screen.getByTestId("media-input");
    expect(input).toHaveAttribute("accept", "image/jpeg,image/png,image/webp");
    expect(input).toHaveAttribute("multiple");
  });

  it("shows tiles with the count and an Add Photos tile", () => {
    setup([photo("a"), photo("b")]);
    expect(screen.getAllByTestId("composer-tile")).toHaveLength(2);
    expect(screen.getByTestId("composer-add")).toBeInTheDocument();
    expect(screen.getByText(/2 of 10/)).toBeInTheDocument();
  });

  it("no Add Photos tile at 10", () => {
    setup(Array.from({ length: 10 }, (_, i) => photo(`p${i}`)));
    expect(screen.queryByTestId("composer-add")).toBeNull();
  });

  it("Remove reports the photo", async () => {
    const { onRemove } = setup([photo("a"), photo("b")]);
    await userEvent.click(
      screen.getByRole("button", { name: "Remove photo 2" }),
    );
    expect(onRemove).toHaveBeenCalledWith("b");
  });

  it("Alt and an arrow key move a photo and say so", () => {
    const { onMove } = setup([photo("a"), photo("b")]);
    const handle = screen.getByRole("button", { name: /Photo 1: press Alt/ });
    fireEvent.keyDown(handle, { key: "ArrowRight", altKey: true });
    expect(onMove).toHaveBeenCalledWith(0, 1);
    expect(screen.getByRole("status")).toHaveTextContent(
      "Photo moved to position 2",
    );
  });

  it("an arrow key without Alt moves nothing", () => {
    const { onMove } = setup([photo("a"), photo("b")]);
    fireEvent.keyDown(
      screen.getByRole("button", { name: /Photo 1: press Alt/ }),
      {
        key: "ArrowRight",
      },
    );
    expect(onMove).not.toHaveBeenCalled();
  });

  it("drag reorder moves a photo onto another", () => {
    const { onMove } = setup([photo("a"), photo("b")]);
    const [first, second] = screen.getAllByTestId("composer-tile");
    const dataTransfer = { setData: vi.fn(), effectAllowed: "", types: [] };
    fireEvent.dragStart(first!, { dataTransfer });
    fireEvent.dragOver(second!, { dataTransfer });
    fireEvent.drop(second!, { dataTransfer });
    expect(onMove).toHaveBeenCalledWith(0, 1);
  });

  it("shows a drop error as an alert", () => {
    setup([], { dropError: "Images must be 10 MB or smaller" });
    expect(screen.getByRole("alert")).toHaveTextContent("10 MB");
  });

  it("open() from outside opens the picker", () => {
    const { ref } = setup([]);
    const input = screen.getByTestId("media-input") as HTMLInputElement;
    const click = vi.spyOn(input, "click");
    ref.current?.open();
    expect(click).toHaveBeenCalled();
  });
});
