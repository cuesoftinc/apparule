"use client";

// The host's camera and microphone preview (LV3, LV4). Without a device or a
// permission the room keeps the host's still, and the controls say so; the
// browser is asked on a press of Turn On Camera, unless it was allowed before.
import { useCallback, useEffect, useState } from "react";
import { isDenied, useCameraGate } from "./camera-access";

export type CameraStatus =
  "prompt" | "starting" | "on" | "denied" | "unavailable" | "insecure";

export function useCameraPreview() {
  const { gate, ask } = useCameraGate(true);
  const [facing, setFacing] = useState<"user" | "environment">("user");
  const [attempt, setAttempt] = useState(0);
  const tryKey = `${facing}:${attempt}`;
  const [outcome, setOutcome] = useState<{
    key: string;
    media: MediaStream | null;
    failure: "denied" | "unavailable" | null;
  } | null>(null);
  const [muted, setMuted] = useState(false);
  const [cameraOff, setCameraOff] = useState(false);
  const open = gate === "open";

  useEffect(() => {
    if (!open) return;
    let alive = true;
    let current: MediaStream | null = null;
    navigator.mediaDevices
      .getUserMedia({ video: { facingMode: facing }, audio: true })
      .then(
        (next) => {
          if (!alive) {
            next.getTracks().forEach((t) => t.stop());
            return;
          }
          current = next;
          setOutcome({ key: tryKey, media: next, failure: null });
        },
        (error: unknown) => {
          if (!alive) return;
          setOutcome({
            key: tryKey,
            media: null,
            failure: isDenied(error) ? "denied" : "unavailable",
          });
        },
      );
    return () => {
      alive = false;
      current?.getTracks().forEach((t) => t.stop());
    };
  }, [open, facing, tryKey]);

  const request = useCallback(() => {
    ask();
    setAttempt((n) => n + 1);
  }, [ask]);

  const current = open && outcome?.key === tryKey ? outcome : null;
  const media = current?.media ?? null;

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

  let status: CameraStatus = "starting";
  if (open) {
    if (current)
      status = current.media ? "on" : (current.failure ?? "starting");
  } else if (gate !== "checking") {
    status = gate;
  }
  return {
    media,
    status,
    request,
    facing,
    muted,
    cameraOff,
    toggleMute,
    toggleCamera,
    flip,
  };
}
