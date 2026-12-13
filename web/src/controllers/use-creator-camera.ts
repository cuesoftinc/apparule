"use client";

// Camera controller for the story and Reel creators: the live stream (prompt,
// starting, ready, denied, unavailable, insecure), a still, and a recording
// with its own timer. Views render from it; nothing here touches the network.
import { useCallback, useEffect, useRef, useState } from "react";
import { isDenied, useCameraGate } from "./camera-access";

export type CameraStatus =
  "prompt" | "starting" | "ready" | "denied" | "unavailable" | "insecure";
export type Facing = "user" | "environment";

export interface CapturedMedia {
  file: File;
  /** Object URL the edit screen and the posting card show. */
  previewUrl: string;
  kind: "photo" | "video";
  /** 0 for a photo. */
  durationMs: number;
  /** A still of the clip: the cover and the posting card's picture. */
  posterUrl: string;
}

const RECORDER_TYPES = [
  "video/webm;codecs=vp9,opus",
  "video/webm;codecs=vp8,opus",
  "video/webm",
  "video/mp4",
];

async function openStream(facing: Facing): Promise<MediaStream> {
  const devices = navigator.mediaDevices;
  if (!devices?.getUserMedia) throw new Error("no camera API");
  const video: MediaTrackConstraints = {
    facingMode: facing,
    width: { ideal: 1080 },
    height: { ideal: 1920 },
  };
  try {
    return await devices.getUserMedia({ video, audio: true });
  } catch (error) {
    // A device with no microphone still takes photos and silent clips.
    if (error instanceof DOMException && error.name === "NotFoundError") {
      return devices.getUserMedia({ video, audio: false });
    }
    throw error;
  }
}

function frameOf(video: HTMLVideoElement): Promise<Blob> {
  const canvas = document.createElement("canvas");
  canvas.width = video.videoWidth || 720;
  canvas.height = video.videoHeight || 1280;
  const context = canvas.getContext("2d");
  if (!context) return Promise.reject(new Error("no canvas"));
  context.drawImage(video, 0, 0, canvas.width, canvas.height);
  return new Promise((resolve, reject) =>
    canvas.toBlob(
      (blob) => (blob ? resolve(blob) : reject(new Error("no frame"))),
      "image/jpeg",
      0.92,
    ),
  );
}

export function useCamera({
  enabled,
  session,
  maxRecordMs,
  onRecorded,
}: {
  enabled: boolean;
  /** The creator is open (on any step): a press of Turn On Camera lasts that long. */
  session?: boolean;
  maxRecordMs: number;
  /** A recording ended: stopped by the person or by the length limit. */
  onRecorded: (media: CapturedMedia) => void;
}) {
  const onRecordedRef = useRef(onRecorded);
  useEffect(() => {
    onRecordedRef.current = onRecorded;
  }, [onRecorded]);
  const videoRef = useRef<HTMLVideoElement | null>(null);
  const streamRef = useRef<MediaStream | null>(null);
  const recorderRef = useRef<MediaRecorder | null>(null);
  const [facing, setFacing] = useState<Facing>("user");
  const [attempt, setAttempt] = useState(0);
  const { gate, ask } = useCameraGate(enabled, session);
  const open = enabled && gate === "open";
  // The outcome belongs to one try (a facing and an attempt); another try is
  // "starting" until it answers.
  const tryKey = `${facing}:${attempt}`;
  const [outcome, setOutcome] = useState<{
    key: string;
    status: "ready" | "denied" | "unavailable";
  } | null>(null);
  let status: CameraStatus = "starting";
  if (enabled && gate === "open") {
    if (outcome?.key === tryKey) status = outcome.status;
  } else if (enabled && gate !== "checking" && gate !== "open") {
    status = gate;
  }
  const [recording, setRecording] = useState(false);
  const [elapsedMs, setElapsedMs] = useState(0);
  const [torchOn, setTorchOn] = useState(false);
  const [torchSupported, setTorchSupported] = useState(false);

  useEffect(() => {
    if (!open) return;
    let cancelled = false;
    let stream: MediaStream | null = null;
    openStream(facing).then(
      (opened) => {
        if (cancelled) {
          opened.getTracks().forEach((t) => t.stop());
          return;
        }
        stream = opened;
        streamRef.current = opened;
        const track = opened.getVideoTracks()[0];
        const capabilities = track?.getCapabilities?.() as
          (MediaTrackCapabilities & { torch?: boolean }) | undefined;
        setTorchSupported(capabilities?.torch === true);
        setTorchOn(false);
        const video = videoRef.current;
        if (video) {
          video.srcObject = opened;
          void video.play().catch(() => undefined);
        }
        setOutcome({ key: tryKey, status: "ready" });
      },
      (error: unknown) => {
        if (cancelled) return;
        setOutcome({
          key: tryKey,
          status: isDenied(error) ? "denied" : "unavailable",
        });
      },
    );
    return () => {
      cancelled = true;
      stream?.getTracks().forEach((t) => t.stop());
      streamRef.current = null;
    };
  }, [open, facing, attempt, tryKey]);

  // The video element mounts after the stream may already be open.
  const attachVideo = useCallback((node: HTMLVideoElement | null) => {
    videoRef.current = node;
    if (node && streamRef.current && node.srcObject !== streamRef.current) {
      node.srcObject = streamRef.current;
      void node.play().catch(() => undefined);
    }
  }, []);

  /** Turn On Camera and Try Again: asks the browser, on the person's press. */
  const request = useCallback(() => {
    ask();
    setAttempt((n) => n + 1);
  }, [ask]);
  const flip = useCallback(
    () => setFacing((f) => (f === "user" ? "environment" : "user")),
    [],
  );

  const toggleTorch = useCallback(async () => {
    const track = streamRef.current?.getVideoTracks()[0];
    if (!track || !torchSupported) return;
    const next = !torchOn;
    try {
      await track.applyConstraints({
        advanced: [{ torch: next } as MediaTrackConstraintSet],
      });
      setTorchOn(next);
    } catch {
      setTorchSupported(false);
    }
  }, [torchOn, torchSupported]);

  const takePhoto = useCallback(async (): Promise<CapturedMedia> => {
    const video = videoRef.current;
    if (!video) throw new Error("no video");
    const blob = await frameOf(video);
    const url = URL.createObjectURL(blob);
    return {
      file: new File([blob], `story-${Date.now()}.jpg`, {
        type: "image/jpeg",
      }),
      previewUrl: url,
      kind: "photo",
      durationMs: 0,
      posterUrl: url,
    };
  }, []);

  const startedAt = useRef(0);
  const chunks = useRef<Blob[]>([]);
  const stopTimer = useRef<ReturnType<typeof setTimeout> | null>(null);
  const stopRecordingRef = useRef<() => Promise<CapturedMedia | null>>(() =>
    Promise.resolve(null),
  );

  const startRecording = useCallback(() => {
    const stream = streamRef.current;
    if (!stream || recorderRef.current) return false;
    const type = RECORDER_TYPES.find((t) => MediaRecorder.isTypeSupported(t));
    const recorder = new MediaRecorder(stream, type ? { mimeType: type } : {});
    chunks.current = [];
    recorder.ondataavailable = (event) => {
      if (event.data.size > 0) chunks.current.push(event.data);
    };
    recorderRef.current = recorder;
    startedAt.current = Date.now();
    setElapsedMs(0);
    setRecording(true);
    recorder.start(250);
    stopTimer.current = setTimeout(
      () => void stopRecordingRef.current(),
      maxRecordMs,
    );
    return true;
  }, [maxRecordMs]);

  const stopRecording = useCallback((): Promise<CapturedMedia | null> => {
    const recorder = recorderRef.current;
    const video = videoRef.current;
    if (!recorder) return Promise.resolve(null);
    if (stopTimer.current) clearTimeout(stopTimer.current);
    recorderRef.current = null;
    const durationMs = Math.min(Date.now() - startedAt.current, maxRecordMs);
    setRecording(false);
    return new Promise((resolve) => {
      recorder.onstop = async () => {
        const mime = (recorder.mimeType || "video/webm").split(";")[0]!;
        const blob = new Blob(chunks.current, { type: mime });
        const ext = mime === "video/mp4" ? "mp4" : "webm";
        let posterUrl = "";
        try {
          if (video) posterUrl = URL.createObjectURL(await frameOf(video));
        } catch {
          posterUrl = "";
        }
        const media: CapturedMedia = {
          file: new File([blob], `clip-${Date.now()}.${ext}`, { type: mime }),
          previewUrl: URL.createObjectURL(blob),
          kind: "video",
          durationMs,
          posterUrl,
        };
        onRecordedRef.current(media);
        resolve(media);
      };
      recorder.stop();
    });
  }, [maxRecordMs]);

  useEffect(() => {
    stopRecordingRef.current = stopRecording;
  }, [stopRecording]);

  // The timer chip counts up while a clip is recorded.
  useEffect(() => {
    if (!recording) return;
    const tick = setInterval(
      () => setElapsedMs(Math.min(Date.now() - startedAt.current, maxRecordMs)),
      100,
    );
    return () => clearInterval(tick);
  }, [recording, maxRecordMs]);

  // A recording never outlives the screen.
  useEffect(
    () => () => {
      if (stopTimer.current) clearTimeout(stopTimer.current);
      const recorder = recorderRef.current;
      if (recorder && recorder.state !== "inactive") {
        recorder.onstop = null;
        recorder.stop();
      }
      recorderRef.current = null;
    },
    [],
  );

  return {
    status,
    facing,
    recording,
    elapsedMs,
    torchOn,
    torchSupported,
    attachVideo,
    request,
    flip,
    toggleTorch,
    takePhoto,
    startRecording,
    stopRecording,
  };
}
