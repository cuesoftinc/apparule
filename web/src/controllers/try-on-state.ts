// What the Try On screen shows for a look: the state machine's first step.
// The fit (try-on-fit.ts) carries it on from there.
import type { TryOnLook } from "@/models";

export type TryOnState =
  | { kind: "loading" }
  | { kind: "error"; offline: boolean }
  | { kind: "not_found" }
  /** The 3D garment is still being made. */
  | { kind: "garment_pending" }
  /** No 3D garment, or its conversion failed: nothing to try on. */
  | { kind: "unavailable"; reason: "none" | "failed" }
  | { kind: "no_measurements" }
  | { kind: "fitting" }
  | { kind: "fit_failed"; reason: "timeout" | "error" }
  | { kind: "ready"; glbUrl: string };

/** The state a freshly read look leads to; "fitting" means the fit call is next. */
export function stateForLook(look: TryOnLook): TryOnState {
  const garment = look.garment_3d;
  if (!garment) return { kind: "unavailable", reason: "none" };
  if (garment.status === "failed") {
    return { kind: "unavailable", reason: "failed" };
  }
  if (garment.status !== "ready") return { kind: "garment_pending" };
  return { kind: "fitting" };
}
