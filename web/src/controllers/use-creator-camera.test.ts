import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { act, renderHook, waitFor } from "@testing-library/react";
import { isDenied, useCamera } from "./use-creator-camera";

function stream() {
  const stop = vi.fn();
  return {
    stop,
    value: {
      getTracks: () => [{ stop }],
      getVideoTracks: () => [{ getCapabilities: () => ({}) }],
    } as unknown as MediaStream,
  };
}

const getUserMedia = vi.fn();
beforeEach(() => {
  getUserMedia.mockReset();
  Object.defineProperty(navigator, "mediaDevices", {
    configurable: true,
    value: { getUserMedia },
  });
});
afterEach(() => vi.restoreAllMocks());

const hook = (enabled = true) =>
  renderHook(
    (props: { enabled: boolean }) =>
      useCamera({
        enabled: props.enabled,
        maxRecordMs: 15_000,
        onRecorded: vi.fn(),
      }),
    { initialProps: { enabled } },
  );

describe("isDenied", () => {
  it("a refusal by the person or the browser is denied", () => {
    expect(isDenied(new DOMException("x", "NotAllowedError"))).toBe(true);
    expect(isDenied(new DOMException("x", "SecurityError"))).toBe(true);
    expect(isDenied(new DOMException("x", "NotReadableError"))).toBe(false);
    expect(isDenied(new Error("x"))).toBe(false);
  });
});

describe("useCamera", () => {
  it("starts, then is ready once the stream opens", async () => {
    getUserMedia.mockResolvedValue(stream().value);
    const { result } = hook();
    expect(result.current.status).toBe("starting");
    await waitFor(() => expect(result.current.status).toBe("ready"));
  });

  it("a refusal is denied", async () => {
    getUserMedia.mockRejectedValue(new DOMException("no", "NotAllowedError"));
    const { result } = hook();
    await waitFor(() => expect(result.current.status).toBe("denied"));
  });

  it("any other failure is unavailable, and Try Again asks again", async () => {
    getUserMedia.mockRejectedValue(
      new DOMException("busy", "NotReadableError"),
    );
    const { result } = hook();
    await waitFor(() => expect(result.current.status).toBe("unavailable"));
    getUserMedia.mockResolvedValue(stream().value);
    act(() => result.current.retry());
    expect(result.current.status).toBe("starting");
    await waitFor(() => expect(result.current.status).toBe("ready"));
  });

  it("a device with no microphone still opens without audio", async () => {
    getUserMedia
      .mockRejectedValueOnce(new DOMException("none", "NotFoundError"))
      .mockResolvedValue(stream().value);
    const { result } = hook();
    await waitFor(() => expect(result.current.status).toBe("ready"));
    expect(getUserMedia.mock.calls[1]![0].audio).toBe(false);
  });

  it("no camera API is unavailable", async () => {
    Object.defineProperty(navigator, "mediaDevices", {
      configurable: true,
      value: undefined,
    });
    const { result } = hook();
    await waitFor(() => expect(result.current.status).toBe("unavailable"));
  });

  it("does not ask while disabled and stops the tracks when it ends", async () => {
    const opened = stream();
    getUserMedia.mockResolvedValue(opened.value);
    const { result, rerender } = hook(false);
    expect(getUserMedia).not.toHaveBeenCalled();
    rerender({ enabled: true });
    await waitFor(() => expect(result.current.status).toBe("ready"));
    rerender({ enabled: false });
    expect(opened.stop).toHaveBeenCalled();
  });

  it("flipping changes the facing and asks again", async () => {
    getUserMedia.mockResolvedValue(stream().value);
    const { result } = hook();
    await waitFor(() => expect(result.current.status).toBe("ready"));
    expect(result.current.facing).toBe("user");
    act(() => result.current.flip());
    expect(result.current.facing).toBe("environment");
    await waitFor(() => expect(result.current.status).toBe("ready"));
    expect(getUserMedia.mock.calls.at(-1)![0].video.facingMode).toBe(
      "environment",
    );
  });
});
