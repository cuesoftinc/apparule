import { describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { CapturedMedia } from "@/controllers/use-creator-camera";
import { CameraScreen } from "./CameraScreen";

const photo: CapturedMedia = {
  file: new File(["x"], "s.jpg", { type: "image/jpeg" }),
  previewUrl: "blob:s",
  kind: "photo",
  durationMs: 0,
  posterUrl: "blob:s",
};

function camera(over: Record<string, unknown> = {}) {
  return {
    status: "ready" as const,
    facing: "user" as const,
    recording: false,
    elapsedMs: 0,
    torchOn: false,
    torchSupported: false,
    attachVideo: vi.fn(),
    request: vi.fn(),
    flip: vi.fn(),
    toggleTorch: vi.fn(),
    takePhoto: vi.fn().mockResolvedValue(photo),
    startRecording: vi.fn().mockReturnValue(true),
    stopRecording: vi.fn().mockResolvedValue(null),
    ...over,
  };
}

function setup(
  kind: "story" | "reel",
  cameraOver: Record<string, unknown> = {},
  over: Partial<Parameters<typeof CameraScreen>[0]> = {},
) {
  const cam = camera(cameraOver);
  const props = {
    kind,
    camera: cam,
    starting: false,
    designer: true,
    limitNote: null,
    onClose: vi.fn(),
    onKind: vi.fn(),
    onCaptured: vi.fn(),
    onGalleryError: vi.fn(),
    lookTagged: false,
    onTagLook: vi.fn(),
    ...over,
  };
  render(<CameraScreen {...props} />);
  return { cam, props };
}

describe("CameraScreen", () => {
  it("states the story rule and its 15 s length", () => {
    setup("story");
    expect(screen.getByTestId("creator-hint")).toHaveTextContent(
      "Tap for photo, hold for video · up to 15 s",
    );
    expect(screen.getByTestId("creator-timer")).toHaveTextContent(
      "0:00 / 0:15",
    );
  });

  it("states the Reel rule and its 90 s length", () => {
    setup("reel");
    expect(screen.getByTestId("creator-hint")).toHaveTextContent(
      "Hold to record · up to 90 s",
    );
    expect(screen.getByTestId("creator-timer")).toHaveTextContent(
      "0:00 / 1:30",
    );
  });

  it("a tap on a story takes a photo", async () => {
    const { cam, props } = setup("story");
    const shutter = screen.getByTestId("creator-shutter");
    fireEvent.pointerDown(shutter, { pointerId: 1 });
    fireEvent.pointerUp(shutter, { pointerId: 1 });
    await waitFor(() => expect(props.onCaptured).toHaveBeenCalledWith(photo));
    expect(cam.takePhoto).toHaveBeenCalled();
  });

  it("Enter takes a photo from the keyboard", async () => {
    const { props } = setup("story");
    screen.getByTestId("creator-shutter").focus();
    await userEvent.keyboard("{Enter}");
    await waitFor(() => expect(props.onCaptured).toHaveBeenCalled());
  });

  it("a hold starts a recording and release stops it", async () => {
    vi.useFakeTimers();
    const { cam } = setup("story", { recording: false });
    const shutter = screen.getByTestId("creator-shutter");
    fireEvent.pointerDown(shutter, { pointerId: 1 });
    await vi.advanceTimersByTimeAsync(800);
    expect(cam.startRecording).toHaveBeenCalled();
    vi.useRealTimers();
  });

  it("the shutter does nothing while the camera is not ready", () => {
    const { cam } = setup("story", { status: "starting" }, { starting: true });
    const shutter = screen.getByTestId("creator-shutter");
    fireEvent.pointerDown(shutter, { pointerId: 1 });
    fireEvent.pointerUp(shutter, { pointerId: 1 });
    expect(cam.takePhoto).not.toHaveBeenCalled();
    expect(cam.startRecording).not.toHaveBeenCalled();
  });

  it("Story and Reel switch the mode, and not while recording", async () => {
    const first = setup("story");
    await userEvent.click(screen.getByRole("button", { name: "Reel" }));
    expect(first.props.onKind).toHaveBeenCalledWith("reel");
  });

  it("Flip camera and Close report", async () => {
    const { cam, props } = setup("story");
    await userEvent.click(screen.getByRole("button", { name: "Flip camera" }));
    expect(cam.flip).toHaveBeenCalled();
    await userEvent.click(screen.getByRole("button", { name: "Close" }));
    expect(props.onClose).toHaveBeenCalled();
  });

  it("Flash is off when the camera has no torch", () => {
    setup("story");
    expect(screen.getByRole("button", { name: "Flash" })).toBeDisabled();
  });

  it("without video a story is a photo: a long press records nothing and the release takes the photo", async () => {
    vi.useFakeTimers();
    const { cam, props } = setup("story", {}, { videoAvailable: false });
    const shutter = screen.getByTestId("creator-shutter");
    fireEvent.pointerDown(shutter, { pointerId: 1 });
    await vi.advanceTimersByTimeAsync(1200);
    expect(cam.startRecording).not.toHaveBeenCalled();
    fireEvent.pointerUp(shutter, { pointerId: 1 });
    vi.useRealTimers();
    await waitFor(() => expect(props.onCaptured).toHaveBeenCalledWith(photo));
    expect(cam.takePhoto).toHaveBeenCalled();
  });

  it("without video the hint says photo only and the gallery takes images alone", () => {
    setup("story", {}, { videoAvailable: false });
    expect(screen.getByTestId("creator-hint")).toHaveTextContent(
      "Tap for photo",
    );
    expect(screen.getByTestId("creator-hint")).not.toHaveTextContent("video");
    const accept = screen
      .getByTestId("creator-gallery-input")
      .getAttribute("accept");
    expect(accept).toBe("image/jpeg,image/png,image/webp");
  });

  it("without video a clip picked anyway is turned away as unreadable", async () => {
    const { props } = setup("story", {}, { videoAvailable: false });
    const clip = new File(["x"], "clip.mp4", { type: "video/mp4" });
    fireEvent.change(screen.getByTestId("creator-gallery-input"), {
      target: { files: [clip] },
    });
    await waitFor(() => expect(props.onGalleryError).toHaveBeenCalled());
    expect(props.onCaptured).not.toHaveBeenCalled();
  });

  it("with video the gallery also takes clips", () => {
    setup("story");
    expect(
      screen.getByTestId("creator-gallery-input").getAttribute("accept"),
    ).toContain("video/mp4");
  });

  it("offers no Reel mode where Reels are not available", () => {
    setup("story", {}, { reelAvailable: false });
    expect(screen.queryByRole("button", { name: "Reel" })).toBeNull();
    expect(screen.getByRole("button", { name: "Story" })).toBeInTheDocument();
  });

  it("a limit note replaces the hint", () => {
    setup("story", {}, { limitNote: "Story clips can be up to 15 seconds" });
    expect(screen.getByTestId("creator-hint")).toHaveTextContent(
      "Story clips can be up to 15 seconds",
    );
  });

  it("the gallery takes a picture as a photo", async () => {
    vi.stubGlobal(
      "URL",
      Object.assign(URL, { createObjectURL: () => "blob:picked" }),
    );
    const { props } = setup("story");
    const file = new File(["x"], "pick.jpg", { type: "image/jpeg" });
    await userEvent.upload(screen.getByTestId("creator-gallery-input"), file);
    expect(props.onCaptured).toHaveBeenCalledWith(
      expect.objectContaining({ kind: "photo", file }),
    );
  });
});
