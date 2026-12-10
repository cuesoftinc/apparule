// The fit: ask for the shopper's body wearing the garment, and while the
// answer is 202 ask again every 3 s for up to 90 s (R11).
import { ApiError } from "@/lib/api";
import type { FitAnswer } from "@/models";

export const FIT_POLL_MS = 3_000;
export const FIT_TIMEOUT_MS = 90_000;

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
  for (;;) {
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
        return { kind: "error", offline: false };
      }
      return { kind: "error", offline: true };
    }
    if (signal?.aborted) return { kind: "cancelled" };
    if (answer.status === "ready" && answer.glb_url) {
      return { kind: "ready", glbUrl: answer.glb_url };
    }
    if (now() + intervalMs > deadline) return { kind: "timeout" };
    await wait(intervalMs);
  }
}
