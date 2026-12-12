"use client";

// Whether a screen may open the camera, shared by the creators and the live
// preview: the browser's own answer (prompt, granted, denied), a secure page
// and a camera API. A camera opens only after a press on "Turn On Camera",
// unless the person already allowed it for this site.
import { useCallback, useEffect, useState } from "react";

export type CameraSupport = "ok" | "insecure" | "unavailable";
export type CameraPermission = "unknown" | "prompt" | "granted" | "denied";
export type CameraGate =
  "checking" | "prompt" | "denied" | "unavailable" | "insecure" | "open";

export function cameraSupport(): CameraSupport {
  if (window.isSecureContext === false) return "insecure";
  return typeof navigator.mediaDevices?.getUserMedia === "function"
    ? "ok"
    : "unavailable";
}

/** Where the camera stands: `open` means the stream may be asked for now. */
export function cameraGate({
  support,
  permission,
  asked,
}: {
  support: CameraSupport;
  permission: CameraPermission;
  /** The person pressed Turn On Camera or Try Again. */
  asked: boolean;
}): CameraGate {
  if (support !== "ok") return support;
  if (permission === "unknown") return "checking";
  if (asked || permission === "granted") return "open";
  return permission === "denied" ? "denied" : "prompt";
}

/** Whether a getUserMedia failure means the person said no. */
export function isDenied(error: unknown): boolean {
  const name = error instanceof DOMException ? error.name : "";
  return name === "NotAllowedError" || name === "SecurityError";
}

const START = { support: "ok", permission: "unknown" } as const;

/**
 * `session` is how long a press of Turn On Camera is remembered: a person who
 * allowed the camera is not asked again when the creator leaves capture and
 * comes back to it (Choose Another), only after the creator closes.
 */
export function useCameraGate(enabled: boolean, session = enabled) {
  const [env, setEnv] = useState<{
    support: CameraSupport;
    permission: CameraPermission;
  }>(START);
  const [asked, setAsked] = useState(false);

  useEffect(() => {
    if (!enabled) return;
    let alive = true;
    let watched: PermissionStatus | null = null;
    const support = cameraSupport();
    const set = (permission: CameraPermission) => {
      if (alive) setEnv({ support, permission });
    };
    if (support !== "ok" || !navigator.permissions?.query) {
      queueMicrotask(() => set("prompt"));
    } else {
      // Firefox does not know the "camera" name: the browser asks on the press.
      navigator.permissions.query({ name: "camera" as PermissionName }).then(
        (status) => {
          watched = status;
          status.onchange = () => set(status.state);
          set(status.state);
        },
        () => set("prompt"),
      );
    }
    return () => {
      alive = false;
      if (watched) watched.onchange = null;
      setEnv(START);
    };
  }, [enabled]);

  useEffect(() => {
    if (!session) return;
    return () => setAsked(false);
  }, [session]);

  const ask = useCallback(() => setAsked(true), []);
  return { gate: cameraGate({ ...env, asked }), ask };
}
