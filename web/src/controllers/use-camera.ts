"use client";

// The host's camera and microphone preview (LV3, LV4). Without a device or a
// permission the room keeps the host's still, and the controls say so.
import { useCallback, useEffect, useState } from "react";

export type CameraStatus = "starting" | "on" | "unavailable";

export function useCameraPreview() {
  const [media, setMedia] = useState<MediaStream | null>(null);
  const [failed, setFailed] = useState(false);
  const [facing, setFacing] = useState<"user" | "environment">("user");
  const [muted, setMuted] = useState(false);
  const [cameraOff, setCameraOff] = useState(false);

  useEffect(() => {
    let alive = true;
    let current: MediaStream | null = null;
    const devices = navigator.mediaDevices;
    if (!devices?.getUserMedia) {
      queueMicrotask(() => alive && setFailed(true));
      return;
    }
    devices.getUserMedia({ video: { facingMode: facing }, audio: true }).then(
      (next) => {
        if (!alive) {
          next.getTracks().forEach((t) => t.stop());
          return;
        }
        current = next;
        setMedia(next);
      },
      () => alive && setFailed(true),
    );
    return () => {
      alive = false;
      current?.getTracks().forEach((t) => t.stop());
    };
  }, [facing]);

  const toggleMute = useCallback(() => {
    media?.getAudioTracks().forEach((t) => (t.enabled = muted));
    setMuted(!muted);
  }, [media, muted]);

  const toggleCamera = useCallback(() => {
    media?.getVideoTracks().forEach((t) => (t.enabled = cameraOff));
    setCameraOff(!cameraOff);
  }, [media, cameraOff]);

  const flip = useCallback(
    () => setFacing((f) => (f === "user" ? "environment" : "user")),
    [],
  );

  const status: CameraStatus = media
    ? "on"
    : failed
      ? "unavailable"
      : "starting";
  return {
    media,
    status,
    facing,
    muted,
    cameraOff,
    toggleMute,
    toggleCamera,
    flip,
  };
}
