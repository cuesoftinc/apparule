// The photo-realistic picture (R59): ask for it, and while the answer is 202
// ask again every 3 s for up to 120 s. Every refusal becomes one outcome.
import { ApiError } from "@/lib/api";
import type { PersonKind, RenderAnswer } from "@/models";

export const RENDER_POLL_MS = 3_000;
export const RENDER_TIMEOUT_MS = 120_000;

/** What the API says is missing: a photo or measurements, or the body look. */
export type NoPersonNext = "capture_photo" | "choose_look";

export type RenderOutcome =
  | { kind: "ready"; imageUrl: string; personKind: PersonKind }
  | { kind: "no_person"; next: NoPersonNext }
  | { kind: "consent_required" }
  /** The Measure portrait before the account chose its body: ask Women or Men. */
  | { kind: "body_choice_required" }
  | { kind: "rate_limited" }
  | { kind: "capability_off" }
  | { kind: "not_found" }
  | { kind: "timeout" }
  | { kind: "error"; offline: boolean }
  | { kind: "cancelled" };

export interface RenderOptions {
  intervalMs?: number;
  timeoutMs?: number;
  signal?: AbortSignal;
  now?: () => number;
  wait?: (ms: number) => Promise<void>;
}

const sleep = (ms: number) =>
  new Promise<void>((resolve) => setTimeout(resolve, ms));

function refusal(error: unknown): RenderOutcome {
  if (!(error instanceof ApiError)) return { kind: "error", offline: true };
  if (error.status === 409 && error.code === "no_person") {
    return {
      kind: "no_person",
      next:
        error.details?.next === "choose_look" ? "choose_look" : "capture_photo",
    };
  }
  if (error.status === 409 && error.code === "consent_required") {
    return { kind: "consent_required" };
  }
  if (error.status === 409 && error.code === "body_choice_required") {
    return { kind: "body_choice_required" };
  }
  if (error.status === 429) return { kind: "rate_limited" };
  if (error.status === 503 && error.code === "capability_unavailable") {
    return { kind: "capability_off" };
  }
  // A ready garment whose look has no picture to dress the person in: the 3D view stands alone.
  if (error.status === 404 && error.code === "garment_not_ready") {
    return { kind: "capability_off" };
  }
  if (error.status === 404) return { kind: "not_found" };
  return { kind: "error", offline: false };
}

/**
 * Asking again after the worker failed queues a new render each time, until the
 * hourly limit answers 429; `failed` reads the render's state without asking.
 */
export async function runRender(
  render: () => Promise<RenderAnswer>,
  failed: (() => Promise<boolean>) | undefined,
  {
    intervalMs = RENDER_POLL_MS,
    timeoutMs = RENDER_TIMEOUT_MS,
    signal,
    now = Date.now,
    wait = sleep,
  }: RenderOptions = {},
): Promise<RenderOutcome> {
  const deadline = now() + timeoutMs;
  for (let asked = 0; ; asked++) {
    if (signal?.aborted) return { kind: "cancelled" };
    if (asked > 0 && failed) {
      const gone = await failed().catch(() => false);
      if (signal?.aborted) return { kind: "cancelled" };
      if (gone) return { kind: "error", offline: false };
    }
    let answer: RenderAnswer;
    try {
      answer = await render();
    } catch (error) {
      if (signal?.aborted) return { kind: "cancelled" };
      return refusal(error);
    }
    if (signal?.aborted) return { kind: "cancelled" };
    if (answer.status === "ready" && answer.image_url) {
      return {
        kind: "ready",
        imageUrl: answer.image_url,
        personKind: answer.person_kind,
      };
    }
    if (now() + intervalMs > deadline) return { kind: "timeout" };
    await wait(intervalMs);
  }
}
