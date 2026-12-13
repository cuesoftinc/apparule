import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { act, renderHook, waitFor } from "@testing-library/react";
import { isDenied } from "./camera-access";
import { useCamera } from "./use-creator-camera";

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
function permissionIs(state: "prompt" | "granted" | "denied" | "throws") {
  Object.defineProperty(navigator, "permissions", {
    configurable: true,
    value: {
      query: () =>
        state === "throws"
          ? Promise.reject(new TypeError("camera"))
          : Promise.resolve({ state, onchange: null }),
    },
  });
}
beforeEach(() => {
  getUserMedia.mockReset();
  permissionIs("prompt");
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
  it("waits for a press, asks the browser once, then is ready", async () => {
    getUserMedia.mockResolvedValue(stream().value);
    const { result } = hook();
    await waitFor(() => expect(result.current.status).toBe("prompt"));
    expect(getUserMedia).not.toHaveBeenCalled();
    act(() => result.current.request());
    await waitFor(() => expect(result.current.status).toBe("ready"));
    expect(getUserMedia).toHaveBeenCalledTimes(1);
  });

  it("opens by itself where the person already allowed the camera", async () => {
    permissionIs("granted");
    getUserMedia.mockResolvedValue(stream().value);
    const { result } = hook();
    await waitFor(() => expect(result.current.status).toBe("ready"));
  });

  it("a blocked camera is denied without asking, and Try Again asks", async () => {
    permissionIs("denied");
    getUserMedia.mockRejectedValue(new DOMException("no", "NotAllowedError"));
    const { result } = hook();
    await waitFor(() => expect(result.current.status).toBe("denied"));
    expect(getUserMedia).not.toHaveBeenCalled();
    act(() => result.current.request());
    await waitFor(() => expect(getUserMedia).toHaveBeenCalledTimes(1));
    await waitFor(() => expect(result.current.status).toBe("denied"));
  });

  it("a refusal at the prompt is denied", async () => {
    getUserMedia.mockRejectedValue(new DOMException("no", "NotAllowedError"));
    const { result } = hook();
    await waitFor(() => expect(result.current.status).toBe("prompt"));
    act(() => result.current.request());
    await waitFor(() => expect(result.current.status).toBe("denied"));
  });

  it("a browser that cannot report the permission still prompts on the press", async () => {
    permissionIs("throws");
    getUserMedia.mockResolvedValue(stream().value);
    const { result } = hook();
    await waitFor(() => expect(result.current.status).toBe("prompt"));
    act(() => result.current.request());
    await waitFor(() => expect(result.current.status).toBe("ready"));
  });

  it("any other failure is unavailable, and Try Again asks again", async () => {
    getUserMedia.mockRejectedValue(
      new DOMException("busy", "NotReadableError"),
    );
    const { result } = hook();
    await waitFor(() => expect(result.current.status).toBe("prompt"));
    act(() => result.current.request());
    await waitFor(() => expect(result.current.status).toBe("unavailable"));
    getUserMedia.mockResolvedValue(stream().value);
    act(() => result.current.request());
    expect(result.current.status).toBe("starting");
    await waitFor(() => expect(result.current.status).toBe("ready"));
  });

  it("a device with no microphone still opens without audio", async () => {
    permissionIs("granted");
    getUserMedia
      .mockRejectedValueOnce(new DOMException("none", "NotFoundError"))
      .mockResolvedValue(stream().value);
    const { result } = hook();
    await waitFor(() => expect(result.current.status).toBe("ready"));
    expect(getUserMedia.mock.calls[1]![0].audio).toBe(false);
  });

  it("no camera API is unavailable, and an insecure page says so", async () => {
    Object.defineProperty(navigator, "mediaDevices", {
      configurable: true,
      value: undefined,
    });
    const { result, unmount } = hook();
    await waitFor(() => expect(result.current.status).toBe("unavailable"));
    unmount();
    Object.defineProperty(window, "isSecureContext", {
      configurable: true,
      value: false,
    });
    const view = hook();
    await waitFor(() => expect(view.result.current.status).toBe("insecure"));
    Object.defineProperty(window, "isSecureContext", {
      configurable: true,
      value: true,
    });
  });

  it("does not ask while disabled and stops the tracks when it ends", async () => {
    permissionIs("granted");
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
    permissionIs("granted");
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
