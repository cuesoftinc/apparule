// Measurement vault repository — api.md §2 (self-customer alias routes,
// data-model §6.1: the vault IS the self-customer's sessions).
import { env } from "@/config/env";
import { ApiError, apiFetch, type Page } from "@/lib/api";
import type {
  BodyLook,
  BodyLookInput,
  BodyModel,
} from "../entities/body-model";
import type { Measurement, MeasurementSession } from "../entities/measurement";
import { afterConsent } from "./consent";
import {
  pollUntil,
  throughColdStart,
  uploadWithTicket,
  type UploadTicket,
} from "./upload";

/**
 * api/common's answer to a capture create or a retake ticket (§6.1). A retried
 * create of a session past awaiting_upload carries no ticket.
 */
interface CaptureStarted extends MeasurementSession {
  upload?: UploadTicket;
}

/** A capture still being measured, as GET /sessions/{id} reports it. */
interface CaptureStatus extends Omit<MeasurementSession, "status"> {
  status:
    | MeasurementSession["status"]
    | "awaiting_upload"
    | "processing"
    | "failed_qc";
  qc?: {
    code: string;
    pose: "front" | "side";
    message: string;
    guidance: string;
  };
  error_code?: string;
}

/**
 * The session whose last attempt failed QC: the next upload retakes only its
 * failing pose (flows/vault.md §1: an accepted pose is never re-sent). A
 * refusal about both photos together (not_measurable, capture-qc.md §4)
 * leaves nothing to retake: the next capture starts fresh with both photos.
 */
let retake: { sessionId: string; pose: "front" | "side" } | null = null;

const MEASURED = new Set(["pending_save", "complete", "failed_qc", "failed"]);

/** common fails a capture still processing after 180 s; the wait sits above it. */
export const MEASURING_WAIT_MS = 200_000;

/** Reads of a measuring capture that may fail in a row before it is given up. */
export const RESULT_READ_FAILURES = 5;

/** A capture whose photos are in is deleted once it can no longer be measured. */
function discardQuietly(id: string): void {
  void apiFetch<void>(`/v1/sessions/${id}`, { method: "DELETE" }).catch(
    () => undefined, // the sweep removes what a failed delete leaves
  );
}

/** A designer capturing on a client's behalf (R21): the session joins that client's book. */
export interface CaptureTarget {
  clientId: string;
}

async function captureOnBackend(
  imageFront: File,
  imageSide: File,
  inputHeightCm: number,
  idempotencyKey: string,
  onSafetyCheckStarting?: () => void,
  inputWeightKg: number | null = null,
  target?: CaptureTarget,
): Promise<MeasurementSession> {
  let started: CaptureStarted | null = null;
  let files: [string, File][] = [
    ["image_front", imageFront],
    ["image_side", imageSide],
  ];
  if (retake) {
    const { sessionId, pose } = retake;
    started = await apiFetch<CaptureStarted>(
      `/v1/sessions/${sessionId}/poses/${pose}/ticket`,
      {
        method: "POST",
      },
    ).catch(() => null); // expired or gone: start over with both photos
    if (started) files = files.filter(([field]) => field === `image_${pose}`);
  }
  retake = null;
  if (!started) {
    started = await afterConsent(() =>
      apiFetch<CaptureStarted>(
        target
          ? `/v1/designer/clients/${target.clientId}/sessions`
          : "/v1/me/sessions",
        {
          method: "POST",
          json: {
            method: "capture",
            input_height_cm: inputHeightCm,
            ...(inputWeightKg !== null
              ? { input_weight_kg: inputWeightKg }
              : {}),
          },
          headers: { "Idempotency-Key": idempotencyKey },
        },
      ),
    );
  }
  // A retried create of a session already past its upload has no ticket:
  // its photos are in, so only the result is read.
  if (started.upload) {
    const upload = started.upload;
    await throughColdStart(
      () => uploadWithTicket(upload, files),
      onSafetyCheckStarting,
    );
  }
  const id = started.id;
  // The photos are in from here: a read that fails is a lost result, not a
  // lost upload, and is read again before it is given up.
  let failures = 0;
  const read = async (): Promise<CaptureStatus | null> => {
    try {
      const status = await apiFetch<CaptureStatus>(`/v1/sessions/${id}`);
      failures = 0;
      return status;
    } catch {
      if (++failures < RESULT_READ_FAILURES) return null;
      throw new ApiError(
        "results_unreachable",
        "Couldn’t read the result of your photos",
        0,
      );
    }
  };
  const result = await pollUntil(
    read,
    (s) => s !== null && MEASURED.has(s.status),
    { timeoutMs: MEASURING_WAIT_MS },
  );
  if (result === null) {
    throw new ApiError(
      "results_unreachable",
      "Couldn’t read the result of your photos",
      0,
    );
  }
  if (result.status === "failed_qc" && result.qc) {
    // The same 422 shape the mock answers with, so use-capture is unchanged.
    retake =
      result.qc.code === "not_measurable"
        ? null
        : { sessionId: id, pose: result.qc.pose };
    throw new ApiError(result.qc.code, result.qc.guidance, 422, {
      guidance: result.qc.guidance,
      pose: result.qc.pose,
    });
  }
  if (result.status !== "pending_save" && result.status !== "complete") {
    // Failed or still not measured: this session is done with, and the next
    // try is a new attempt with a new key (flows/vault.md, pipeline down).
    discardQuietly(id);
    throw new ApiError(
      "pipeline_busy",
      "Measuring took too long — try again",
      503,
    );
  }
  return result as MeasurementSession;
}

export interface ManualSessionCreate {
  method: "manual";
  measurements: { name: string; value_cm: number; to_floor?: boolean }[];
  /** R130: the form requires it; the API accepts a session without one. */
  input_height_cm?: number;
  input_weight_kg?: number;
}

/** The length unit an export is written in. */
export type ExportUnit = "cm" | "in";

export const vaultRepo = {
  /** GET /api/v1/me/body — the 3D body fitted to the newest saved measurements. */
  body: () => apiFetch<BodyModel>("/v1/me/body"),

  /** PUT /api/v1/me/body/look — the hair, hair colour and skin tone the body wears; the next read builds it again. */
  setBodyLook: (input: BodyLookInput) =>
    apiFetch<BodyLook>("/v1/me/body/look", {
      method: "PUT",
      json: input,
    }),

  /** GET /api/v1/me/sessions — own measurement history. */
  sessions: (cursor?: string) =>
    apiFetch<Page<MeasurementSession>>(
      `/v1/me/sessions${cursor ? `?cursor=${cursor}` : ""}`,
    ),

  /**
   * POST /api/v1/me/sessions — manual entry from the web vault (MI-13).
   * Photo-upload capture posts multipart to the same route; the mock
   * accepts JSON manual sessions (capture kit is mobile-first).
   */
  createManualSession: (input: ManualSessionCreate, idempotencyKey: string) =>
    afterConsent(() =>
      apiFetch<MeasurementSession>("/v1/me/sessions", {
        method: "POST",
        json: input,
        headers: { "Idempotency-Key": idempotencyKey },
      }),
    ),

  /** GET /api/v1/sessions/{id} */
  session: (id: string) => apiFetch<MeasurementSession>(`/v1/sessions/${id}`),

  /** PATCH /api/v1/sessions/{id}/measurements — append-only corrections. */
  appendCorrections: (
    id: string,
    corrections: { name: string; value_cm: number; to_floor?: boolean }[],
  ) =>
    apiFetch<MeasurementSession>(`/v1/sessions/${id}/measurements`, {
      method: "PATCH",
      json: { measurements: corrections },
    }),

  /**
   * DELETE /api/v1/sessions/{id} — delete a session from the history sheet
   * (pages.md B4). Not yet in openapi.yaml; mock implements it ahead of the
   * contract (deviation noted in the stage report).
   */
  deleteSession: (id: string) =>
    apiFetch<void>(`/v1/sessions/${id}`, { method: "DELETE" }),

  /**
   * Two-photo upload capture (B4, M-10/M-12). Resolves a `pending_save`
   * session with per-measurement confidence; QC failures surface as 422
   * with the capture-qc.md code + guidance + failing pose (per-pose QC).
   *
   * TEST_MODE: one multipart POST to the mock. Real backend (§6.1): create
   * the session (JSON + Idempotency-Key) → upload both photos to api/uploads
   * with its ticket → poll until measured; after a QC failure the next call
   * retakes only the failing pose with a per-pose ticket.
   */
  createCaptureSession: (
    imageFront: File,
    imageSide: File,
    inputHeightCm: number,
    idempotencyKey: string,
    onSafetyCheckStarting?: () => void,
    inputWeightKg: number | null = null,
    target?: CaptureTarget,
  ) => {
    if (!env.testMode) {
      return captureOnBackend(
        imageFront,
        imageSide,
        inputHeightCm,
        idempotencyKey,
        onSafetyCheckStarting,
        inputWeightKg,
        target,
      );
    }
    const form = new FormData();
    form.set("image_front", imageFront);
    form.set("image_side", imageSide);
    form.set("input_height_cm", String(inputHeightCm));
    if (inputWeightKg !== null)
      form.set("input_weight_kg", String(inputWeightKg));
    return throughColdStart(
      () =>
        afterConsent(() =>
          apiFetch<MeasurementSession>(
            target
              ? `/v1/designer/clients/${target.clientId}/sessions`
              : "/v1/me/sessions",
            {
              method: "POST",
              body: form,
              headers: { "Idempotency-Key": idempotencyKey },
            },
          ),
        ),
      onSafetyCheckStarting,
    );
  },

  /** POST /api/v1/sessions/{id}/save — pending_save → complete. */
  saveSession: (id: string) =>
    apiFetch<MeasurementSession>(`/v1/sessions/${id}/save`, {
      method: "POST",
    }),

  /**
   * POST /api/v1/sessions/{id}/exports — pdf/csv → signed URL (PLAT-004).
   * The PDF writes every value in `unit`, the length unit the person picked.
   */
  exportSession: (
    id: string,
    format: "csv" | "pdf" = "csv",
    unit: ExportUnit = "in",
  ) =>
    apiFetch<{ url: string; format: string }>(`/v1/sessions/${id}/exports`, {
      method: "POST",
      json: { format, unit },
    }),
};

/** Latest value per measurement name across complete sessions (vault grid). */
export function latestMeasurements(
  sessions: MeasurementSession[],
): Measurement[] {
  const byName = new Map<string, Measurement>();
  const ordered = [...sessions]
    .filter((s) => s.status === "complete")
    .sort(
      (a, b) =>
        new Date(a.created_at).getTime() - new Date(b.created_at).getTime(),
    );
  for (const session of ordered) {
    for (const m of session.measurements) {
      byName.set(m.name, m);
    }
  }
  return [...byName.values()];
}
