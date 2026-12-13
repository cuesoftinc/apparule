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
import { isSafetyCheckUnavailable } from "@/models/repositories/upload";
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

/**
 * Why photos were not measured, when no quality check names it: each has its
 * own state that says what happened and what to do (flows/upload-gate.md).
 */
export type CaptureProblem =
  /** Several refusals paused this account's uploads; the message says until when. */
  | { kind: "paused"; message: string }
  /** A capture limit or the daily upload quota (429 rate_limited); the message says when. */
  | { kind: "limited"; message: string }
  /** The safety check did not answer, even after waiting for it to start. */
  | { kind: "safety_unavailable" }
  /** This deployment takes no photos (503 capability_unavailable). */
  | { kind: "uploads_off" }
  /** The photos uploaded but were not measured: Try Again sends them as a new attempt. */
  | { kind: "measuring" }
  /** The photos uploaded but their result could not be read; Try Again reads it. */
  | { kind: "results_unreachable" }
  /** The API answered with an error no other state names. */
  | { kind: "server" }
  /** The connection dropped before the photos were in. */
  | { kind: "network" };

export function captureProblem(error: unknown): CaptureProblem {
  if (error instanceof ApiError) {
    if (error.code === "uploads_paused")
      return { kind: "paused", message: error.message };
    if (error.code === "rate_limited")
      return { kind: "limited", message: error.message };
    if (error.code === "capability_unavailable") return { kind: "uploads_off" };
    if (isSafetyCheckUnavailable(error)) return { kind: "safety_unavailable" };
    if (error.code === "pipeline_busy") return { kind: "measuring" };
    if (error.code === "results_unreachable")
      return { kind: "results_unreachable" };
    return { kind: "server" };
  }
  return { kind: "network" };
}

function delay(ms: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

/** A lost connection is sent again with the same key, 1, 2 then 4 s apart. */
export const NETWORK_RETRY_MS = [1000, 2000, 4000] as const;

/** fetch and XHR reject with a TypeError when the connection drops. */
function isNetworkError(error: unknown): boolean {
  return error instanceof TypeError;
}

async function withNetworkRetries<T>(send: () => Promise<T>): Promise<T> {
  for (let attempt = 0; ; attempt++) {
    try {
      return await send();
    } catch (error) {
      const wait = NETWORK_RETRY_MS[attempt];
      if (!isNetworkError(error) || wait === undefined) throw error;
      await delay(wait);
    }
  }
}

/** `clientId` takes the capture on a client's behalf (R21). */
export function useCapture(
  onSaved: (session: MeasurementSession) => void,
  clientId?: string,
) {
  const [phase, setPhase] = useState<CapturePhase>("idle");
  const [pending, setPending] = useState<MeasurementSession | null>(null);
  const [qcFailure, setQcFailure] = useState<QcFailure | null>(null);
  const [previewUrl, setPreviewUrl] = useState<string | null>(null);
  const [problem, setProblem] = useState<CaptureProblem | null>(null);
  const [safetyStarting, setSafetyStarting] = useState(false);
  const keyRef = useRef<string>("");
  // The last attempt that was not measured: Try Again with the same photos
  // and height keeps its key, so the API answers the same session, unless
  // the measuring itself failed.
  const lastRef = useRef<{
    front: File;
    side: File;
    heightCm: number;
    weightKg: number | null;
  } | null>(null);

  const upload = useCallback(
    async (
      imageFront: File,
      imageSide: File,
      heightCm: number,
      weightKg: number | null = null,
    ): Promise<CaptureOutcome> => {
      // One idempotency key per capture attempt (flows/vault.md upload row:
      // both images ride one request with one key); sending the same photos
      // and height again is the same attempt.
      const last = lastRef.current;
      const same =
        last !== null &&
        last.front === imageFront &&
        last.side === imageSide &&
        last.heightCm === heightCm &&
        last.weightKg === weightKg;
      if (!same || keyRef.current === "") keyRef.current = uuid();
      lastRef.current = {
        front: imageFront,
        side: imageSide,
        heightCm,
        weightKg,
      };
      setQcFailure(null);
      setProblem(null);
      setSafetyStarting(false);
      setPhase("processing");
      setPreviewUrl(URL.createObjectURL(imageFront));
      const [outcome] = await Promise.allSettled([
        withNetworkRetries(() =>
          vaultRepo.createCaptureSession(
            imageFront,
            imageSide,
            heightCm,
            keyRef.current,
            () => setSafetyStarting(true),
            weightKg,
            ...(clientId ? [{ clientId }] : []),
          ),
        ),
        delay(PROCESSING_MS),
      ]);
      // Both settle together; the delay only paces the constellation.
      await delay(0);
      setSafetyStarting(false);
      if (outcome.status === "fulfilled") {
        lastRef.current = null;
        setPending(outcome.value);
        setPhase("results");
        return "results";
      }
      const e = outcome.reason;
      // Anything but a quality-check refusal: the photos were not measured,
      // and the state says why and what the person can do.
      if (!(e instanceof ApiError) || !isQcCode(e.code)) {
        const problem = captureProblem(e);
        // Photos that were in but not measured go again as a new attempt
        // with a new key; the API would answer the old key with the
        // finished session and take no photos.
        if (problem.kind === "measuring") lastRef.current = null;
        setProblem(problem);
        setPhase("idle");
        setPreviewUrl(null);
        return "error";
      }
      // The photos were read: the next upload is a new attempt.
      lastRef.current = null;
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
    [clientId],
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

  /** An unsaved result the server still holds comes back after a reload; it stays until saved or retaken. */
  const restore = useCallback((session: MeasurementSession) => {
    setPending((held) => held ?? session);
    setPhase((p) => (p === "idle" ? "results" : p));
  }, []);

  /** Retake discards the pending session immediately (flows/vault.md). */
  const retake = useCallback(async () => {
    const stale = pending;
    setPending(null);
    setQcFailure(null);
    setProblem(null);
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
    setProblem(null);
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
    problem,
    safetyStarting,
    previewUrl,
    upload,
    save,
    restore,
    retake,
    repick,
    dismiss,
  };
}
