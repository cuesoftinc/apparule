// The fit: ask for the shopper's body wearing the garment, and while the
// answer is 202 ask again, backing off from 3 s to 12 s, for at most
// FIT_TIMEOUT_MS: past it the shopper gets "Fitting Took Too Long" with Try
// Again, which joins the job still running rather than starting another. A 502,
// 503 or 504 (the fitter restarting or busy) is a late answer, asked again.
import { ApiError } from "@/lib/api";
import type { FitAnswer } from "@/models";

export const FIT_POLL_MS = 3_000;
export const FIT_TIMEOUT_MS = 240_000;

/** The statuses of a fitter that is restarting or busy: the fit is late, not failed. */
const LATE_STATUSES = [502, 503, 504];

/** Every 10 asks the pause grows by one interval, up to four. */
export function fitPauseMs(ask: number, intervalMs = FIT_POLL_MS): number {
  return intervalMs * (1 + Math.min(Math.floor(ask / 10), 3));
}

export type FitOutcome =
  | { kind: "ready"; glbUrl: string }
  | { kind: "no_measurements" }
  | { kind: "unavailable" }
  | { kind: "timeout" }
  | { kind: "error"; offline: boolean }
  | { kind: "cancelled" };

export interface FitOptions {
  intervalMs?: number;
  timeoutMs?: number;
  signal?: AbortSignal;
  now?: () => number;
  wait?: (ms: number) => Promise<void>;
}

const sleep = (ms: number) =>
  new Promise<void>((resolve) => setTimeout(resolve, ms));

export async function runFit(
  fit: () => Promise<FitAnswer>,
  {
    intervalMs = FIT_POLL_MS,
    timeoutMs = FIT_TIMEOUT_MS,
    signal,
    now = Date.now,
    wait = sleep,
  }: FitOptions = {},
): Promise<FitOutcome> {
  const deadline = now() + timeoutMs;
  for (let ask = 1; ; ask++) {
    if (signal?.aborted) return { kind: "cancelled" };
    let answer: FitAnswer;
    try {
      answer = await fit();
    } catch (error) {
      if (signal?.aborted) return { kind: "cancelled" };
      if (error instanceof ApiError) {
        if (error.status === 409 && error.code === "no_measurements") {
          return { kind: "no_measurements" };
        }
        if (error.status === 404) return { kind: "unavailable" };
        if (LATE_STATUSES.includes(error.status)) {
          const pause = fitPauseMs(ask, intervalMs);
          if (now() + pause > deadline) return { kind: "timeout" };
          await wait(pause);
          continue;
        }
        return { kind: "error", offline: false };
      }
      return { kind: "error", offline: true };
    }
    if (signal?.aborted) return { kind: "cancelled" };
    if (answer.status === "ready" && answer.glb_url) {
      return { kind: "ready", glbUrl: answer.glb_url };
    }
    const pause = fitPauseMs(ask, intervalMs);
    if (now() + pause > deadline) return { kind: "timeout" };
    await wait(pause);
  }
}
