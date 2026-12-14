// The Measure tab's portrait (R60): a photo-realistic picture of the caller
// made from their front capture photo (TEST_MODE answers from the mock server).
import { apiFetch } from "@/lib/api";
import type { RenderAnswer, TryOnRender } from "../entities/try-on";
import { parseRender, parseRenderAnswer } from "./try-on-repo";

/** The newer answers a client can act on; an app built before one gets the older answer. */
export const HANDLES_HEADER = "X-Apparule-Handles";

export const portraitRepo = {
  /** GET /api/v1/me/measure/portrait — the latest picture, or null. */
  latest: async (): Promise<TryOnRender | null> =>
    parseRender(await apiFetch<unknown>("/v1/me/measure/portrait")),

  /**
   * POST /api/v1/me/measure/portrait — 200 ready, 202 rendering (ask again);
   * 409 no_person, consent_required and body_choice_required (asked for with
   * X-Apparule-Handles: the web asks which body to show), 429 and 503
   * capability_unavailable arrive as ApiError.
   */
  render: async (signal?: AbortSignal): Promise<RenderAnswer> =>
    parseRenderAnswer(
      await apiFetch<unknown>("/v1/me/measure/portrait", {
        method: "POST",
        headers: { [HANDLES_HEADER]: "body_choice_required" },
        signal,
      }),
    ),

  /** DELETE /api/v1/me/measure/portrait — removes the caller's portraits. */
  remove: () => apiFetch<void>("/v1/me/measure/portrait", { method: "DELETE" }),
};
