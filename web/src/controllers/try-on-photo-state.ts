// What the Photo tab shows (R59): the picture's state machine. The hook
// (use-try-on-photo.ts) moves it; this file is the pure part.
import type { PersonKind } from "@/models";
import type { RenderLimit } from "./render-limit";
import type { NoPersonNext, RenderOutcome } from "./try-on-render";

export interface Picture {
  imageUrl: string;
  personKind: PersonKind | null;
}

export type PhotoState =
  /** Nothing asked yet (the look is still being read). */
  | { kind: "idle" }
  /** Making it; a previous picture stays dimmed under the skeleton. */
  | { kind: "rendering"; previous: Picture | null }
  | { kind: "ready"; picture: Picture }
  /** The shopper's own photo needs their OK before it is sent. */
  | { kind: "consent" }
  /** The Measure portrait asks which body to show first: its clothing follows the body, never guessed. */
  | { kind: "body_choice" }
  /** Nobody to draw: hand off to the vault, to add a photo or measurements, or to choose the body look. */
  | { kind: "no_person"; next: NoPersonNext }
  | { kind: "rate_limited"; previous: Picture | null; limit?: RenderLimit }
  /** The picture provider is out of credits: calm, honest, nothing to retry now. */
  | { kind: "unavailable" }
  | { kind: "failed"; reason: "timeout" | "error"; offline: boolean }
  /** The shopper deleted their pictures of this look. */
  | { kind: "deleted" }
  /** This deployment makes no pictures: the 3D view stands alone. */
  | { kind: "off" };

/** The newest picture the state holds, if any. */
export function pictureOf(state: PhotoState): Picture | null {
  if (state.kind === "ready") return state.picture;
  if (state.kind === "rendering" || state.kind === "rate_limited") {
    return state.previous;
  }
  return null;
}

/**
 * The state a finished request leads to; `null` means the request was
 * cancelled and the state stays. A refused consent (`declined`) that is asked
 * again falls to the 3D view rather than asking twice.
 */
export function stateForOutcome(
  outcome: RenderOutcome,
  previous: Picture | null,
  declined: boolean,
): PhotoState | null {
  switch (outcome.kind) {
    case "cancelled":
      return null;
    case "ready":
      return {
        kind: "ready",
        picture: { imageUrl: outcome.imageUrl, personKind: outcome.personKind },
      };
    case "consent_required":
      return declined ? { kind: "off" } : { kind: "consent" };
    case "body_choice_required":
      return { kind: "body_choice" };
    case "no_person":
      return { kind: "no_person", next: outcome.next };
    case "rate_limited":
      return { kind: "rate_limited", previous, limit: outcome.limit };
    case "capability_off":
      return { kind: "off" };
    case "unavailable":
      return { kind: "unavailable" };
    case "not_found":
      return { kind: "failed", reason: "error", offline: false };
    case "timeout":
      return { kind: "failed", reason: "timeout", offline: false };
    case "error":
      return { kind: "failed", reason: "error", offline: outcome.offline };
  }
}
