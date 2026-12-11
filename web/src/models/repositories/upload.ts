// Create-then-upload plumbing for the real backend (system-design.md §6.1):
// api/common answers with an upload ticket; the files go to api/uploads
// (POST /api/v1/uploads, through the web's /api proxy) with the ticket as
// their only credential, and the client polls common for the result.
import { ApiError, apiFetch } from "@/lib/api";
import { N_ } from "@/i18n/marker";

/** The ticket api/common returns with a session or a media batch. */
export interface UploadTicket {
  ticket: string;
  url: string;
  fields: string[];
  max_files: number;
  max_bytes: number;
  expires_at: string;
}

/** The gateway's 503 when the safety check did not answer (it fails closed). */
export function isSafetyCheckUnavailable(error: unknown): boolean {
  return (
    error instanceof ApiError &&
    error.status === 503 &&
    error.details?.reason === "moderation_unavailable"
  );
}

/**
 * The safety check scales to zero (ruling C50): the first upload after a
 * quiet spell waits for it to start, measured at 52 to 67 s on staging. The
 * gateway answers 503 moderation_unavailable at once and the instance keeps
 * starting, so the same files are sent again with the same ticket, every
 * SAFETY_RETRY_MS, until SAFETY_WAIT_MS has passed since the first refusal.
 */
export const SAFETY_WAIT_MS = 120_000;
export const SAFETY_RETRY_MS = 15_000;

const wait = (ms: number) =>
  new Promise<void>((resolve) => setTimeout(resolve, ms));

/** The line an upload shows while it waits for the safety check to start. */
export const SAFETY_STARTING_LINE = N_(
  "Starting the safety check, up to two minutes",
);

/** Sends again while the safety check starts, up to SAFETY_WAIT_MS; then the 503 stands. */
export async function throughColdStart<T>(
  send: () => Promise<T>,
  onSafetyCheckStarting?: () => void,
): Promise<T> {
  let deadline: number | null = null;
  for (;;) {
    try {
      return await send();
    } catch (error) {
      if (!isSafetyCheckUnavailable(error)) throw error;
      deadline ??= Date.now() + SAFETY_WAIT_MS;
      if (Date.now() + SAFETY_RETRY_MS > deadline) throw error;
      onSafetyCheckStarting?.();
      await wait(SAFETY_RETRY_MS);
    }
  }
}

/** The browser always posts through this site's /api/v1/uploads relay; the ticket's absolute URL is for the apps. */
export function uploadPath(url: string): string {
  if (!/^https?:\/\//i.test(url)) return url;
  const { pathname, search } = new URL(url);
  return `${pathname.replace(/^\/api(?=\/v1\/)/, "")}${search}`;
}

/** POST the files to the gateway: `field -> file` (one or more per field). */
export function uploadWithTicket(
  upload: UploadTicket,
  files: [field: string, file: File][],
  onUploadProgress?: (fraction: number) => void,
): Promise<unknown> {
  const form = new FormData();
  for (const [field, file] of files) form.append(field, file);
  return apiFetch<unknown>(uploadPath(upload.url), {
    method: "POST",
    body: form,
    headers: { "Upload-Ticket": upload.ticket },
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
