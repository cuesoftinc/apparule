// Create-then-upload plumbing for the real backend (system-design.md §6.1):
// api/common answers with an upload ticket; the files go to api/uploads
// (POST /api/v1/uploads, through the web's /api proxy) with the ticket as
// their only credential, and the client polls common for the result.
import { ApiError, apiFetch } from "@/lib/api";
import { N_, tNow } from "@/i18n/marker";
import { MEASUREMENT_FIELDS, refuseHeif, shrinkOnce } from "@/lib/shrink-photo";

/** The ticket api/common returns with a session or a media batch. */
export interface UploadTicket {
  ticket: string;
  url: string;
  fields: string[];
  max_files: number;
  max_bytes: number;
  expires_at: string;
}

/**
 * The safety check did not answer in time (it fails closed): the gateway's own
 * 503 moderation_unavailable (including starting), or the answer of Cloud Run
 * when it cannot start an instance (429, 500, 502, 503 or 504 with no error
 * envelope), or a try that gave no answer at all (UPLOAD_TRY_MS passed). A 429
 * or 500 WITH an envelope (rate_limited, uploads_paused, internal) is not this.
 */
export function isSafetyCheckUnavailable(error: unknown): boolean {
  if (error instanceof ApiError) {
    if (
      error.status === 503 &&
      error.details?.reason === "moderation_unavailable"
    )
      return true;
    return (
      [429, 500, 502, 503, 504].includes(error.status) &&
      (error.code === "unknown_error" || error.code === "backend_unavailable")
    );
  }
  return (
    error instanceof DOMException &&
    (error.name === "TimeoutError" || error.name === "AbortError")
  );
}

/**
 * The safety check scales to zero (ruling C50): the first upload after a
 * quiet spell waits for it to start. The gateway itself holds a try up to
 * about 100 s, then answers 503 moderation_unavailable (starting), and Cloud
 * Run answers with no envelope when it cannot start an instance, so the same
 * files are sent again with the same ticket, every SAFETY_RETRY_MS, until
 * SAFETY_WAIT_MS has passed since the FIRST send, so every retry starts inside
 * the five-minute upload ticket.
 */
export const SAFETY_WAIT_MS = 240_000;
export const SAFETY_RETRY_MS = 15_000;
/** One try gives up after this long (longer than the gateway's own hold), so a silent gateway never holds a spinner. */
export const UPLOAD_TRY_MS = 170_000;

const wait = (ms: number) =>
  new Promise<void>((resolve) => setTimeout(resolve, ms));

/** The line an upload shows while it waits for the safety check to start. */
export const SAFETY_STARTING_LINE = N_(
  "Starting the safety check, up to four minutes",
);

/** Wakes the safety check when an upload surface opens; fire and forget, never awaited, never throws. */
export function warmUploadGate(): void {
  void apiFetch<unknown>("/v1/media/warm", { method: "POST" }).catch(() => {});
}

/**
 * A try that has sent nothing new for this long is held by the gateway while
 * the safety check starts (a warm check answers in about a second), so the
 * waiting line shows before any refusal comes back.
 */
export const SAFETY_HOLD_LINE_MS = 15_000;

/**
 * Sends again while the safety check starts, up to SAFETY_WAIT_MS after the
 * first send; then it fails with a 503 that says so. `send` gets a `sent`
 * callback to report upload progress: the starting line shows once a try has
 * gone SAFETY_HOLD_LINE_MS with no progress and no answer.
 */
export async function throughColdStart<T>(
  send: (sent: () => void) => Promise<T>,
  onSafetyCheckStarting?: () => void,
): Promise<T> {
  const deadline = Date.now() + SAFETY_WAIT_MS;
  for (;;) {
    let hold: ReturnType<typeof setTimeout> | undefined;
    const sent = () => {
      clearTimeout(hold);
      if (onSafetyCheckStarting)
        hold = setTimeout(onSafetyCheckStarting, SAFETY_HOLD_LINE_MS);
    };
    try {
      sent();
      const answer = await send(sent);
      clearTimeout(hold);
      return answer;
    } catch (error) {
      clearTimeout(hold);
      if (!isSafetyCheckUnavailable(error)) throw error;
      if (Date.now() + SAFETY_RETRY_MS > deadline) {
        throw error instanceof ApiError ? error : safetyCheckSilent();
      }
      onSafetyCheckStarting?.();
      await wait(SAFETY_RETRY_MS);
    }
  }
}

/** What an upload throws when the safety check never answered. */
function safetyCheckSilent(): ApiError {
  return new ApiError(
    "service_unavailable",
    "The safety check isn't answering",
    503,
    { reason: "moderation_unavailable", starting: true },
  );
}

/** The browser always posts through this site's /api/v1/uploads relay; the ticket's absolute URL is for the apps. */
export function uploadPath(url: string): string {
  if (!/^https?:\/\//i.test(url)) return url;
  const { pathname, search } = new URL(url);
  return `${pathname.replace(/^\/api(?=\/v1\/)/, "")}${search}`;
}

/**
 * POST the files to the gateway: `field -> file` (one or more per field).
 * Every photo is shrunk to the gateway's bound first (shrinkPhoto); a
 * capture's measurement photos go as taken.
 */
export async function uploadWithTicket(
  upload: UploadTicket,
  files: [field: string, file: File][],
  onUploadProgress?: (fraction: number) => void,
): Promise<unknown> {
  const form = new FormData();
  for (const [field, file] of files) {
    refuseHeif(file);
    form.append(
      field,
      MEASUREMENT_FIELDS.has(field) ? file : await shrinkOnce(file),
    );
  }
  return apiFetch<unknown>(uploadPath(upload.url), {
    method: "POST",
    body: form,
    headers: { "Upload-Ticket": upload.ticket },
    signal: AbortSignal.timeout(UPLOAD_TRY_MS),
    onUploadProgress,
  });
}

/**
 * Poll `read` until `done` holds (D7: users see progress, not a hanging
 * request). Gives up after `timeoutMs` with the last value.
 */
export async function pollUntil<T>(
  read: () => Promise<T>,
  done: (value: T) => boolean,
  { intervalMs = 1500, timeoutMs = 120_000 } = {},
): Promise<T> {
  const deadline = Date.now() + timeoutMs;
  let value = await read();
  while (!done(value) && Date.now() < deadline) {
    await new Promise((resolve) => setTimeout(resolve, intervalMs));
    value = await read();
  }
  return value;
}

/**
 * What an upload's failure is, by the gateway's error code (api/uploads, and
 * the ticket call in api/common). Every code the gateway can answer is named
 * here; upload-errors.test.ts fails the build when it learns a new one.
 *
 * - refused: the gate turned the file away; its sentence is shown, no retry.
 * - paused: too many refusals; the sentence says when, no retry now.
 * - busy: the upload quota (rate_limited); the sentence says when, no retry now.
 * - starting: the safety check is still starting after the wait; retry later.
 * - file: this file can never go (type, size, length, unreadable, bad trim).
 * - capability: this site does not take this kind of upload.
 * - unavailable: ours, for now (a queue, storage).
 * - ticket: the ticket lapsed; a retry asks for a new one.
 * - offline: the request never reached us.
 */
export type UploadFailureKind =
  | "refused"
  | "paused"
  | "busy"
  | "starting"
  | "file"
  | "capability"
  | "unavailable"
  | "ticket"
  | "offline"
  | "unknown";

export const UPLOAD_ERROR_KINDS: Readonly<Record<string, UploadFailureKind>> = {
  refused_not_fashion: "refused",
  refused_unsure: "refused",
  refused_unsafe: "refused",
  uploads_paused: "paused",
  rate_limited: "busy",
  unsupported_type: "file",
  file_too_large: "file",
  video_too_long: "file",
  video_too_large: "file",
  undecodable_image: "file",
  undecodable_video: "file",
  invalid_clip_edit: "file",
  validation_failed: "file",
  capability_unavailable: "capability",
  service_unavailable: "unavailable",
  moderation_unavailable: "starting",
  backend_unavailable: "unavailable",
  internal: "unavailable",
  invalid_ticket: "ticket",
  ticket_expired: "ticket",
  not_found: "unknown",
  bad_request: "unknown",
  unknown_error: "unknown",
};

export interface UploadFailure {
  kind: UploadFailureKind;
  /** The sentence the page shows. */
  message: string;
  /** Whether sending the same file again can work. */
  retry: boolean;
}

const offline = (error: unknown) =>
  error instanceof TypeError ||
  (typeof navigator !== "undefined" && navigator.onLine === false);

/** Reads an upload's error as one of the kinds above, with its sentence. */
export function uploadFailure(error: unknown): UploadFailure {
  if (isSafetyCheckUnavailable(error)) {
    return {
      kind: "starting",
      message: tNow(
        "The safety check is still starting, so nothing was stored. Try again in a few minutes.",
      ),
      retry: true,
    };
  }
  if (!(error instanceof ApiError)) {
    return offline(error)
      ? {
          kind: "offline",
          message: tNow(
            "You’re offline, so nothing was sent. Try again when you’re back online.",
          ),
          retry: true,
        }
      : {
          kind: "unknown",
          message: tNow("Couldn’t upload your photo. Try again."),
          retry: true,
        };
  }
  const kind =
    UPLOAD_ERROR_KINDS[error.code] ??
    (error.status >= 500
      ? "unavailable"
      : error.status === 422
        ? "file"
        : "unknown");
  switch (kind) {
    case "refused":
    case "paused":
    case "file":
    case "capability":
      return { kind, message: error.message, retry: false };
    case "busy":
      return {
        kind,
        message:
          error.message ||
          tNow(
            "You’re uploading faster than we can take. Wait a minute, then try again.",
          ),
        retry: false,
      };
    case "starting":
      return {
        kind,
        message: tNow(
          "The safety check is still starting, so nothing was stored. Try again in a few minutes.",
        ),
        retry: true,
      };
    case "unavailable":
      return {
        kind,
        message: tNow(
          "Uploads are briefly unavailable, so nothing was stored. Try again in a minute.",
        ),
        retry: true,
      };
    case "ticket":
      return {
        kind,
        message: tNow("The upload took too long to start. Try again."),
        retry: true,
      };
    default:
      return {
        kind: "unknown",
        message: tNow("Couldn’t upload your photo. Try again."),
        retry: true,
      };
  }
}

/** The sentence an upload that failed shows (uploadFailure's). */
export function uploadProblem(error: unknown): string {
  return uploadFailure(error).message;
}
