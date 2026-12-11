import { describe, expect, it, vi } from "vitest";
import { render, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { PhotoState } from "@/controllers/try-on-photo-state";
import { TRY_ON_PHOTO_BOX } from "./TryOnLayout";
import { CONSENT_COPY } from "./TryOnPhotoDialogs";
import { RATE_LIMITED_COPY, TryOnPhoto } from "./TryOnPhoto";
import { TryOnPhotoSkeleton } from "./TryOnSkeleton";

const PICTURE = {
  imageUrl: "https://signed.example/a.jpg",
  personKind: "photo" as const,
};

function setup(
  state: PhotoState,
  over: Partial<Parameters<typeof TryOnPhoto>[0]> = {},
) {
  const props = {
    state,
    onRetry: vi.fn(),
    onAllow: vi.fn().mockResolvedValue(undefined),
    onNotNow: vi.fn().mockResolvedValue(undefined),
    onDelete: vi.fn().mockResolvedValue(undefined),
    ...over,
  };
  return { props, ...render(<TryOnPhoto {...props} />) };
}

describe("TryOnPhoto", () => {
  it("draws the picture in the 4:5 box with the generated-picture note and no download or share", () => {
    setup({ kind: "ready", picture: PICTURE });
    const img = screen.getByTestId("try-on-photo-picture");
    expect(img).toHaveAttribute("src", PICTURE.imageUrl);
    expect(screen.getByText("Realistic preview")).toBeInTheDocument();
    expect(screen.getByText(/Judge the fit in 3D/)).toBeInTheDocument();
    expect(screen.queryByRole("link")).toBeNull();
    expect(
      screen.queryByRole("button", { name: /download|share|save/i }),
    ).toBeNull();
    expect(img.closest("a")).toBeNull();
  });

  it("the Rendering skeleton box is the picture's box (same size classes), with the plain line", () => {
    const ready = setup({ kind: "ready", picture: PICTURE });
    const pictureBox = screen.getByTestId("try-on-photo-box").className;
    ready.unmount();
    const making = setup({ kind: "rendering", previous: null });
    const skeletonBox = screen.getByTestId("try-on-photo-box").className;
    expect(skeletonBox).toBe(pictureBox);
    expect(skeletonBox).toContain(TRY_ON_PHOTO_BOX);
    expect(screen.getByText("Rendering…")).toBeInTheDocument();
    expect(
      screen.getByText("Making your picture, about 20 seconds"),
    ).toBeInTheDocument();
    making.unmount();
    const view = render(<TryOnPhotoSkeleton />);
    expect(screen.getByTestId("try-on-photo-box").className).toBe(pictureBox);
    view.unmount();
    setup({ kind: "failed", reason: "error", offline: false });
    expect(screen.getByTestId("try-on-photo-box").className).toBe(pictureBox);
  });

  it("keeps the previous picture dimmed under the skeleton", () => {
    setup({ kind: "rendering", previous: PICTURE });
    const prev = screen.getByTestId("try-on-photo-previous");
    expect(prev).toHaveAttribute("src", PICTURE.imageUrl);
    expect(prev.className).toContain("opacity-40");
    expect(screen.getByText("Rendering…")).toBeInTheDocument();
  });

  it("opens the one-time consent in plain words; Allow and Not Now answer it", async () => {
    const { props } = setup({ kind: "consent" });
    const dialog = await screen.findByRole("dialog");
    expect(within(dialog).getByText(CONSENT_COPY)).toBeInTheDocument();
    expect(CONSENT_COPY).toBe(
      "Your photo is sent to our try-on provider to make this picture. Only you can see it, and you can delete it any time.",
    );
    await userEvent.click(
      within(dialog).getByRole("button", { name: "Not Now" }),
    );
    expect(props.onNotNow).toHaveBeenCalledTimes(1);
    await userEvent.click(
      within(dialog).getByRole("button", { name: "Allow" }),
    );
    expect(props.onAllow).toHaveBeenCalledTimes(1);
  });

  it("a closed consent question is asked again from the box", async () => {
    setup({ kind: "consent" });
    await userEvent.click(
      within(await screen.findByRole("dialog")).getByRole("button", {
        name: "Close",
      }),
    );
    await waitFor(() => expect(screen.queryByRole("dialog")).toBeNull());
    await userEvent.click(screen.getByRole("button", { name: "Continue" }));
    expect(await screen.findByRole("dialog")).toBeInTheDocument();
  });

  it("says a rate limit plainly with Try Again, never a dead end", async () => {
    const { props } = setup({ kind: "rate_limited", previous: null });
    expect(screen.getByText(RATE_LIMITED_COPY)).toBeInTheDocument();
    expect(RATE_LIMITED_COPY).toBe("Try again in a few minutes.");
    await userEvent.click(screen.getByRole("button", { name: "Try Again" }));
    expect(props.onRetry).toHaveBeenCalledTimes(1);
  });

  it("hands off to the vault with no photo and no body", () => {
    setup({ kind: "no_person" });
    expect(
      screen.getByRole("link", { name: "Take Measurements" }),
    ).toHaveAttribute("href", "/dashboard/vault?capture=1");
  });

  it("offers Try Again after a failure and Make Again after a delete", async () => {
    const failed = setup({ kind: "failed", reason: "timeout", offline: false });
    await userEvent.click(screen.getByRole("button", { name: "Try Again" }));
    expect(failed.props.onRetry).toHaveBeenCalled();
    failed.unmount();
    const deleted = setup({ kind: "deleted" });
    await userEvent.click(screen.getByRole("button", { name: "Make Again" }));
    expect(deleted.props.onRetry).toHaveBeenCalled();
  });

  it("Delete This Picture asks to confirm before it deletes", async () => {
    const { props } = setup({ kind: "ready", picture: PICTURE });
    await userEvent.click(
      screen.getByRole("button", { name: "Delete This Picture" }),
    );
    const dialog = await screen.findByRole("dialog");
    expect(props.onDelete).not.toHaveBeenCalled();
    await userEvent.click(
      within(dialog).getByRole("button", { name: "Cancel" }),
    );
    expect(props.onDelete).not.toHaveBeenCalled();
    await userEvent.click(
      screen.getByRole("button", { name: "Delete This Picture" }),
    );
    await userEvent.click(
      within(await screen.findByRole("dialog")).getByRole("button", {
        name: "Delete",
      }),
    );
    await waitFor(() => expect(props.onDelete).toHaveBeenCalledTimes(1));
  });
});
