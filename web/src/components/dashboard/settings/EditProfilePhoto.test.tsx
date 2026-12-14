// Edit Profile's photo: Change Photo opens a sheet (Choose from Library, Take
// Photo on touch, Remove Photo when one is set); a chosen file goes to the
// square crop, then up with progress, then PATCH /me with the media id.
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import {
  act,
  fireEvent,
  render,
  screen,
  waitFor,
} from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { ApiError } from "@/lib/api";
import {
  baseAccount,
  push,
  settingsData,
  showToast,
} from "./settings-test-utils";

let data = settingsData();
vi.mock("./settings-context", () => ({ useSettingsData: () => data }));
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push, replace: vi.fn(), back: vi.fn() }),
}));
vi.mock("../toast-context", () => ({ useToasts: () => ({ showToast }) }));

const uploadMedia = vi.fn();
vi.mock("@/models/repositories/posts-repo", async (original) => {
  const actual =
    await original<typeof import("@/models/repositories/posts-repo")>();
  return {
    ...actual,
    postsRepo: {
      ...actual.postsRepo,
      uploadMedia: (...args: unknown[]) => uploadMedia(...args),
    },
  };
});
const encodeSquareJpeg = vi.fn();
vi.mock("@/lib/avatar-crop", async (original) => {
  const actual = await original<typeof import("@/lib/avatar-crop")>();
  return {
    ...actual,
    encodeSquareJpeg: (...a: unknown[]) => encodeSquareJpeg(...a),
  };
});

import { EditProfilePane } from "./EditProfilePane";

const SQUARE = new Blob(["jpeg"], { type: "image/jpeg" });
const photo = (name = "me.jpg", type = "image/jpeg") =>
  new File(["pixels"], name, { type });
const withPhoto = () =>
  baseAccount({ avatar_url: "/api/mock/v1/media/med_old" });

function touchDevice(touch: boolean) {
  window.matchMedia = ((query: string) => ({
    matches: touch && query.includes("coarse"),
    media: query,
    onchange: null,
    addEventListener: () => {},
    removeEventListener: () => {},
    addListener: () => {},
    removeListener: () => {},
    dispatchEvent: () => false,
  })) as typeof window.matchMedia;
}
const originalMatchMedia = window.matchMedia;

async function openMenu() {
  await userEvent.click(screen.getByRole("button", { name: "Change Photo" }));
  return screen.findByRole("dialog");
}

/** Picks a file, then lets the cropper's photo "load" at the given size. */
async function pickAndCrop(file = photo(), size = [800, 800]) {
  const menu = await openMenu();
  expect(menu).toHaveTextContent("Choose from Library");
  await userEvent.click(screen.getByTestId("photo-library"));
  fireEvent.change(screen.getByTestId("photo-input"), {
    target: { files: [file] },
  });
  const stage = await screen.findByTestId("crop-stage");
  const image = stage.querySelector("img") as HTMLImageElement;
  Object.defineProperty(image, "naturalWidth", {
    value: size[0],
    configurable: true,
  });
  Object.defineProperty(image, "naturalHeight", {
    value: size[1],
    configurable: true,
  });
  fireEvent.load(image);
}

const choose = () =>
  userEvent.click(screen.getByRole("button", { name: "Choose" }));
const hasPictureAvatar = (container: HTMLElement) =>
  container.querySelector('img[alt="Kiki Adeyemi"]') !== null;

beforeEach(() => {
  data = settingsData();
  push.mockReset();
  uploadMedia.mockReset().mockResolvedValue({ id: "med_new", url: "/x" });
  encodeSquareJpeg.mockReset().mockResolvedValue(SQUARE);
  URL.createObjectURL = vi.fn(() => "blob:photo");
  URL.revokeObjectURL = vi.fn();
  touchDevice(false);
});
afterEach(() => {
  window.matchMedia = originalMatchMedia;
});

describe("the photo on Edit Profile", () => {
  it("shows the default silhouette and a Change Photo action when there is no photo", () => {
    const { container } = render(<EditProfilePane />);
    expect(screen.getByRole("button", { name: "Change Photo" })).toBeEnabled();
    expect(container.querySelector("[data-default-avatar]")).not.toBeNull();
    expect(hasPictureAvatar(container)).toBe(false);
  });

  it("offers Choose from Library alone on a mouse device with no photo", async () => {
    render(<EditProfilePane />);
    await openMenu();
    expect(
      screen.getByRole("menuitem", { name: "Choose from Library" }),
    ).toBeInTheDocument();
    expect(
      screen.queryByRole("menuitem", { name: "Take Photo" }),
    ).not.toBeInTheDocument();
    expect(
      screen.queryByRole("menuitem", { name: "Remove Photo" }),
    ).not.toBeInTheDocument();
  });

  it("offers Take Photo on a touch device, through a front-camera input", async () => {
    touchDevice(true);
    render(<EditProfilePane />);
    await openMenu();
    expect(
      screen.getByRole("menuitem", { name: "Take Photo" }),
    ).toBeInTheDocument();
    expect(screen.getByTestId("photo-camera-input")).toHaveAttribute(
      "capture",
      "user",
    );
  });

  it("offers Remove Photo only when a photo is set", async () => {
    data = settingsData({ account: withPhoto() });
    render(<EditProfilePane />);
    await openMenu();
    expect(
      screen.getByRole("menuitem", { name: "Remove Photo" }),
    ).toBeInTheDocument();
  });

  it("takes only JPEG, PNG and WebP through its file picker", () => {
    render(<EditProfilePane />);
    expect(screen.getByTestId("photo-input")).toHaveAttribute(
      "accept",
      "image/jpeg,image/png,image/webp",
    );
  });

  it("goes from a picked file through the crop and the upload to the saved photo", async () => {
    let finish: (value: { id: string; url: string }) => void = () => {};
    uploadMedia.mockImplementation(
      (_file: File, options: { onProgress: (n: number) => void }) =>
        new Promise((resolve) => {
          options.onProgress(0.4);
          finish = resolve;
        }),
    );
    const { container, rerender } = render(<EditProfilePane />);
    await pickAndCrop();
    expect(
      screen.getByRole("dialog", { name: "Move and Scale" }),
    ).toBeInTheDocument();
    await choose();

    const bar = await screen.findByRole("progressbar", {
      name: "Upload progress",
    });
    expect(bar).toHaveAttribute("aria-valuenow", "40");
    expect(screen.getByText("Uploading… 40%")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Change Photo" })).toBeDisabled();
    const [file, options] = uploadMedia.mock.calls[0]!;
    expect(options.kind).toBe("avatar");
    expect(file).toBeInstanceOf(File);
    expect(file.type).toBe("image/jpeg");
    expect(data.updateAccount).not.toHaveBeenCalled();

    await act(async () => finish({ id: "med_new", url: "/x" }));
    await waitFor(() =>
      expect(data.updateAccount).toHaveBeenCalledWith({
        avatar_media_id: "med_new",
      }),
    );
    await waitFor(() =>
      expect(screen.queryByRole("progressbar")).not.toBeInTheDocument(),
    );
    data = settingsData({
      account: baseAccount({ avatar_url: "/api/mock/v1/media/med_new" }),
    });
    rerender(<EditProfilePane />);
    expect(hasPictureAvatar(container)).toBe(true);
  });

  it("shows the checking and starting lines while the gate works", async () => {
    uploadMedia.mockImplementation(
      (_f: File, options: { onChecking: () => void }) =>
        new Promise(() => options.onChecking()),
    );
    render(<EditProfilePane />);
    await pickAndCrop();
    await choose();
    expect(await screen.findByText("Checking your photo…")).toBeInTheDocument();
  });

  it("explains a refused photo and sends it again on Retry", async () => {
    uploadMedia
      .mockRejectedValueOnce(
        new ApiError(
          "validation_failed",
          "A profile photo must be square",
          422,
        ),
      )
      .mockResolvedValueOnce({ id: "med_new", url: "/x" });
    render(<EditProfilePane />);
    await pickAndCrop();
    await choose();
    expect(await screen.findByRole("alert")).toHaveTextContent(
      "A profile photo must be square",
    );
    expect(data.updateAccount).not.toHaveBeenCalled();
    await userEvent.click(screen.getByRole("button", { name: "Retry" }));
    await waitFor(() =>
      expect(data.updateAccount).toHaveBeenCalledWith({
        avatar_media_id: "med_new",
      }),
    );
    expect(uploadMedia).toHaveBeenCalledTimes(2);
    expect(encodeSquareJpeg).toHaveBeenCalledTimes(1);
    expect(screen.queryByRole("alert")).not.toBeInTheDocument();
  });

  it("says when photo uploads are off and when the network failed", async () => {
    uploadMedia.mockRejectedValueOnce(
      new ApiError("capability_unavailable", "off", 503),
    );
    render(<EditProfilePane />);
    await pickAndCrop();
    await choose();
    expect(await screen.findByRole("alert")).toHaveTextContent(
      "Photo uploads aren’t available yet",
    );
    uploadMedia.mockRejectedValueOnce(new TypeError("offline"));
    await userEvent.click(screen.getByRole("button", { name: "Retry" }));
    expect(await screen.findByRole("alert")).toHaveTextContent(
      "You’re offline, so nothing was sent. Try again when you’re back online.",
    );
  });

  it("keeps the form as typed when the upload fails", async () => {
    uploadMedia.mockRejectedValue(new ApiError("upstream", "x", 502));
    render(<EditProfilePane />);
    await userEvent.clear(screen.getByLabelText("Name"));
    await userEvent.type(screen.getByLabelText("Name"), "Kiki A");
    await pickAndCrop();
    await choose();
    await screen.findByRole("alert");
    expect(screen.getByLabelText("Name")).toHaveValue("Kiki A");
    expect(screen.getByRole("button", { name: "Save Changes" })).toBeEnabled();
  });

  it("refuses a file that is not a JPEG, PNG or WebP photo before the crop", async () => {
    render(<EditProfilePane />);
    await openMenu();
    await userEvent.click(screen.getByTestId("photo-library"));
    fireEvent.change(screen.getByTestId("photo-input"), {
      target: { files: [photo("cv.pdf", "application/pdf")] },
    });
    expect(await screen.findByRole("alert")).toHaveTextContent(
      "Use a JPEG, PNG or WebP photo up to 10 MB.",
    );
    expect(screen.queryByTestId("crop-stage")).not.toBeInTheDocument();
    expect(uploadMedia).not.toHaveBeenCalled();
  });

  it("uploads nothing when the crop is cancelled", async () => {
    render(<EditProfilePane />);
    await pickAndCrop();
    await userEvent.click(screen.getByRole("button", { name: "Cancel" }));
    await waitFor(() =>
      expect(screen.queryByTestId("crop-stage")).not.toBeInTheDocument(),
    );
    expect(uploadMedia).not.toHaveBeenCalled();
    expect(URL.revokeObjectURL).toHaveBeenCalledWith("blob:photo");
  });

  it("removes the photo with null and goes back to the default silhouette", async () => {
    data = settingsData({ account: withPhoto() });
    const { container, rerender } = render(<EditProfilePane />);
    expect(hasPictureAvatar(container)).toBe(true);
    await openMenu();
    await userEvent.click(
      screen.getByRole("menuitem", { name: "Remove Photo" }),
    );
    await waitFor(() =>
      expect(data.updateAccount).toHaveBeenCalledWith({
        avatar_media_id: null,
      }),
    );
    data = settingsData({ account: baseAccount({ avatar_url: null }) });
    rerender(<EditProfilePane />);
    expect(hasPictureAvatar(container)).toBe(false);
    expect(container.querySelector("[data-default-avatar]")).not.toBeNull();
  });

  it("reports a photo that could not be removed and tries again on Retry", async () => {
    const updateAccount = vi
      .fn()
      .mockRejectedValueOnce(new Error("offline"))
      .mockResolvedValueOnce(baseAccount());
    data = settingsData({ account: withPhoto(), updateAccount });
    render(<EditProfilePane />);
    await openMenu();
    await userEvent.click(
      screen.getByRole("menuitem", { name: "Remove Photo" }),
    );
    expect(await screen.findByRole("alert")).toHaveTextContent(
      "Couldn’t remove your photo. Try again.",
    );
    await userEvent.click(screen.getByRole("button", { name: "Retry" }));
    await waitFor(() => expect(updateAccount).toHaveBeenCalledTimes(2));
    expect(updateAccount).toHaveBeenLastCalledWith({ avatar_media_id: null });
    await waitFor(() =>
      expect(screen.queryByRole("alert")).not.toBeInTheDocument(),
    );
  });
});
