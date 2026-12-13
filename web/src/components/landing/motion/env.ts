// What the visitor's device allows. Read at event time so a changed setting
// (Reduce Motion toggled, a mouse plugged in) takes effect without a reload.
// "off" is for tests and screenshot tools: `<html data-ln-motion="off">` (set
// before the page loads, so the stylesheet stops the entrance too) or `?motion=off`.
export type MotionMode = "on" | "reduced" | "off";

const REDUCED = "(prefers-reduced-motion: reduce)";
const FINE_HOVER = "(hover: hover) and (pointer: fine)";
/** The `still:` variant in globals.css: pinned stages lay out stacked, not pinned. */
export const STILL_LAYOUT =
  "(prefers-reduced-motion: reduce), (orientation: landscape) and (max-height: 540px)";

function matches(query: string): boolean {
  return typeof window.matchMedia === "function"
    ? window.matchMedia(query).matches
    : false;
}

export function supportsMotion(): boolean {
  return (
    typeof window !== "undefined" &&
    typeof window.matchMedia === "function" &&
    typeof IntersectionObserver === "function"
  );
}

export function prefersReducedMotion(): boolean {
  return typeof window !== "undefined" && matches(REDUCED);
}

/** Pinned stages lay out still: Reduce Motion, or a screen too short to pin one (a phone in landscape). */
export function stillLayout(): boolean {
  return typeof window !== "undefined" && matches(STILL_LAYOUT);
}

/** Calls `onChange` when the still layout starts or ends (Reduce Motion, a phone turned); returns the disposer. */
export function watchStillLayout(onChange: () => void): () => void {
  if (typeof window === "undefined" || typeof window.matchMedia !== "function")
    return () => {};
  const query = window.matchMedia(STILL_LAYOUT);
  query.addEventListener?.("change", onChange);
  return () => query.removeEventListener?.("change", onChange);
}

/** A mouse or trackpad that can hover (tilt needs one). */
export function hasFineHover(): boolean {
  return typeof window !== "undefined" && matches(FINE_HOVER);
}

export function motionMode(): MotionMode {
  if (!supportsMotion()) return "off";
  if (
    document.documentElement.dataset.lnMotion === "off" ||
    new URLSearchParams(window.location.search).get("motion") === "off"
  )
    return "off";
  return prefersReducedMotion() ? "reduced" : "on";
}

/** Pointer-driven effects (tilt): fine hover and no Reduce Motion. */
export function canPointerMotion(): boolean {
  return motionMode() === "on" && hasFineHover();
}

/** Calls `onChange` when Reduce Motion flips; returns the disposer. */
export function watchReducedMotion(onChange: () => void): () => void {
  if (typeof window === "undefined" || typeof window.matchMedia !== "function")
    return () => {};
  const query = window.matchMedia(REDUCED);
  query.addEventListener?.("change", onChange);
  return () => query.removeEventListener?.("change", onChange);
}

interface NetworkInformation {
  saveData?: boolean;
  effectiveType?: string;
}

/** Save-Data or a 2g connection only: the show walks still play on the 3g a browser reports from a high round-trip time. */
export function constrainedConnection(): boolean {
  if (typeof navigator === "undefined") return false;
  const connection = (
    navigator as Navigator & { connection?: NetworkInformation }
  ).connection;
  if (!connection) return false;
  return (
    connection.saveData === true ||
    /^(slow-2g|2g)$/.test(connection.effectiveType ?? "")
  );
}

/** Save-Data, or a 2g or 3g connection: recordings wait for a press. */
export function slowConnection(): boolean {
  if (typeof navigator === "undefined") return false;
  const connection = (
    navigator as Navigator & { connection?: NetworkInformation }
  ).connection;
  if (!connection) return false;
  return (
    connection.saveData === true ||
    /^(slow-2g|2g|3g)$/.test(connection.effectiveType ?? "")
  );
}
