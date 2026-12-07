"use client";

// Upload-capture controller (B4 "Retake" → photo upload, M-12 upload-only):
// two files — front + side (right profile) — plus height (M-10) upload to
// the capture endpoint; the mock's instant answer holds behind a processing
// beat (the AFTER_TIMEOUT-style async verification state, design.md §8.4)
// before showing results. QC failures surface the capture-qc.md code +
// guidance PER POSE (the 422 envelope names the failing pose): the client
// clears that pose's file only — an accepted pose is never discarded, and a
// retry never advances a pose counter (flows/vault.md §1). A refusal that
// is about both photos together (not_measurable, capture-qc.md §4) clears
// both poses: the user re-picks both and the capture starts fresh. Save
// flips pending_save → complete; Retake purges the session.
import { useCallback, useRef, useState } from "react";
import type { MeasurementSession } from "@/models";
import { ApiError } from "@/lib/api";
import { vaultRepo } from "@/models/repositories/vault-repo";
import { isQcCode } from "@/components/dashboard/vault/qc-rows";
import { uuid } from "@/lib/uuid";

/** Processing beat so the constellation reads as "AI working" (MI-12). */
const PROCESSING_MS = 1800;

export type CapturePose = "front" | "side";

/** How an upload ended: measured, refused by quality check, or never read. */
export type CaptureOutcome = "results" | "qc" | "error";

export type CapturePhase = "idle" | "processing" | "results" | "saving";

/** Codes about both photos together: the retake is both poses (capture-qc.md §4). */
const BOTH_POSES_CODES = new Set(["not_measurable"]);

export function failedPoses(code: string, pose: CapturePose): CapturePose[] {
  return BOTH_POSES_CODES.has(code) ? ["front", "side"] : [pose];
}

export interface QcFailure {
  code: string;
  guidance: string;
  /** capture-qc.md §2: QC reports per pose — the failing pose re-uploads. */
  pose: CapturePose;
  /** The poses still to be re-picked: both for not_measurable, else `pose`. */
  poses: CapturePose[];
}

function delay(ms: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

export function useCapture(onSaved: (session: MeasurementSession) => void) {
  const [phase, setPhase] = useState<CapturePhase>("idle");
  const [pending, setPending] = useState<MeasurementSession | null>(null);
  const [qcFailure, setQcFailure] = useState<QcFailure | null>(null);
  const [previewUrl, setPreviewUrl] = useState<string | null>(null);
  const [uploadFailed, setUploadFailed] = useState(false);
  const keyRef = useRef<string>("");

  const upload = useCallback(
    async (
      imageFront: File,
      imageSide: File,
      heightCm: number,
    ): Promise<CaptureOutcome> => {
      // New idempotency key per capture attempt (flows/vault.md upload row:
      // both images ride one request with one key).
      keyRef.current = uuid();
      setQcFailure(null);
      setUploadFailed(false);
      setPhase("processing");
      setPreviewUrl(URL.createObjectURL(imageFront));
      const [outcome] = await Promise.allSettled([
        vaultRepo.createCaptureSession(
          imageFront,
          imageSide,
          heightCm,
          keyRef.current,
        ),
        delay(PROCESSING_MS),
      ]);
      // Both settle together; the delay only paces the constellation.
      await delay(0);
      if (outcome.status === "fulfilled") {
        setPending(outcome.value);
        setPhase("results");
        return "results";
      }
      const e = outcome.reason;
      // Anything but a quality-check refusal is a failed upload: the photos
      // were never read, so the person tries again with the same files.
      if (!(e instanceof ApiError) || !isQcCode(e.code)) {
        setUploadFailed(true);
        setPhase("idle");
        setPreviewUrl(null);
        return "error";
      }
      const failure: Omit<QcFailure, "poses"> = {
        code: e.code,
        guidance: (e.details?.guidance as string) ?? e.message,
        pose: e.details?.pose === "side" ? "side" : "front",
      };
      setQcFailure({
        ...failure,
        poses: failedPoses(failure.code, failure.pose),
      });
      // QC failure returns to the form: the failing pose's dropzone renders
      // the error state and the user re-picks that pose's file only.
      setPhase("idle");
      setPreviewUrl(null);
      return "qc";
    },
    [],
  );

  const save = useCallback(async () => {
    if (!pending) return;
    setPhase("saving");
    try {
      const saved = await vaultRepo.saveSession(pending.id);
      setPending(null);
      setPhase("idle");
      setPreviewUrl(null);
      onSaved(saved);
    } catch {
      setPhase("results");
    }
  }, [pending, onSaved]);

  /** Retake discards the pending session immediately (flows/vault.md). */
  const retake = useCallback(async () => {
    const stale = pending;
    setPending(null);
    setQcFailure(null);
    setUploadFailed(false);
    setPhase("idle");
    setPreviewUrl(null);
    if (stale) {
      await vaultRepo.deleteSession(stale.id).catch(() => {
        // pending sessions auto-purge server-side after 24h anyway
      });
    }
  }, [pending]);

  /** The person closed the flow: the failure and its rows go away. */
  const dismiss = useCallback(() => {
    setQcFailure(null);
    setUploadFailed(false);
    setPhase("idle");
    setPreviewUrl(null);
  }, []);

  /** A failing pose was re-picked: its error clears, and the failure once no pose is left. */
  const repick = useCallback(
    (pose: CapturePose) =>
      setQcFailure((f) => {
        if (!f || !f.poses.includes(pose)) return f;
        const poses = f.poses.filter((p) => p !== pose);
        return poses.length ? { ...f, poses } : null;
      }),
    [],
  );

  return {
    phase,
    pending,
    qcFailure,
    uploadFailed,
    previewUrl,
    upload,
    save,
    retake,
    repick,
    dismiss,
  };
}
