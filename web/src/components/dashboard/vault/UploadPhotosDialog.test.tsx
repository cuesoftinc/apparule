import { describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen, within } from "@testing-library/react";
import { UploadPhotosDialog, type PickedPhoto } from "./UploadPhotosDialog";

const photo = (name: string): PickedPhoto => ({
  file: new File(["x"], name, { type: "image/jpeg" }),
  previewUrl: `blob:${name}`,
});

function setup(
  over: Partial<React.ComponentProps<typeof UploadPhotosDialog>> = {},
) {
  const props: React.ComponentProps<typeof UploadPhotosDialog> = {
    open: true,
    onOpenChange: vi.fn(),
    photos: { front: null, side: null },
    rejected: { front: false, side: false },
    qcFailure: null,
    onFile: vi.fn(),
    onRemove: vi.fn(),
    onMeasure: vi.fn(),
    ...over,
  };
  render(<UploadPhotosDialog {...props} />);
  return props;
}

describe("UploadPhotosDialog", () => {
  it("empty: the instruction, two tiles, Cancel and a disabled Measure Me", () => {
    setup();
    expect(
      screen.getByRole("dialog", { name: "Upload Two Photos" }),
    ).toBeInTheDocument();
    expect(
      screen.getByText(/Stand 2 to 3 metres from the camera/),
    ).toHaveTextContent(
      "Keep your clothes on — a photo that shows nudity can't be used.",
    );
    expect(screen.getByText("Front Photo")).toBeInTheDocument();
    expect(screen.getByText("Side Photo")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Cancel" })).toBeEnabled();
    expect(screen.getByTestId("measure-me")).toBeDisabled();
  });

  it("Measure Me wakes once both photos are in", () => {
    const onMeasure = vi.fn();
    setup({
      photos: { front: photo("f.jpg"), side: photo("s.jpg") },
      onMeasure,
    });
    fireEvent.click(screen.getByTestId("measure-me"));
    expect(onMeasure).toHaveBeenCalled();
  });

  it("a rejected file keeps Measure Me off and shows the rule", () => {
    setup({
      photos: { front: photo("f.jpg"), side: null },
      rejected: { front: false, side: true },
    });
    expect(screen.getByTestId("measure-me")).toBeDisabled();
    expect(screen.getByRole("alert")).toHaveTextContent(
      "Use a JPEG, PNG or WebP under 10 MB",
    );
  });

  it("Fix: the front photo stays, the side tile fails, the rows say what to do", () => {
    setup({
      photos: { front: photo("f.jpg"), side: null },
      qcFailure: {
        code: "arms_position",
        guidance: "Let your arms hang relaxed at your sides",
        pose: "side",
        poses: ["side"],
      },
    });
    expect(screen.queryByText(/Stand 2 to 3 metres/)).toBeNull();
    expect(screen.getByAltText("Front Photo preview")).toBeInTheDocument();
    const rows = within(screen.getByTestId("qc-rows")).getAllByRole("listitem");
    expect(rows).toHaveLength(2);
    expect(rows[0]).toHaveTextContent("Whole body in frame");
    expect(rows[0]).toHaveTextContent("Front photo");
    expect(rows[1]).toHaveTextContent("Arms are hiding your waist line");
    expect(rows[1]).toHaveTextContent("then upload the side photo again");
    expect(screen.getByTestId("measure-me")).toBeDisabled();
    // The check asked for a retake: the tile does not blame the file type.
    expect(screen.queryByRole("alert")).toBeNull();
  });

  it("removing a ready photo and cancelling call back", () => {
    const onRemove = vi.fn();
    const onOpenChange = vi.fn();
    setup({
      photos: { front: photo("f.jpg"), side: null },
      onRemove,
      onOpenChange,
    });
    fireEvent.click(screen.getByRole("button", { name: "Remove front photo" }));
    expect(onRemove).toHaveBeenCalledWith("front");
    fireEvent.click(screen.getByRole("button", { name: "Cancel" }));
    expect(onOpenChange).toHaveBeenCalledWith(false);
  });
});
