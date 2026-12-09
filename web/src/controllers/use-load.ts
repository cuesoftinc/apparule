"use client";

// One load state for a screen: loading, ready, error (offline or not) or
// denied. A new key or a reload starts again from loading.
import { useCallback, useEffect, useRef, useState } from "react";
import { ApiError } from "@/lib/api";

export type Load<T> =
  | { status: "loading" }
  | { status: "ready"; data: T }
  | { status: "error"; offline: boolean }
  | { status: "denied"; reason: "designer_required" | "minor" | "not_found" };

/** Sorts a failure into the state a screen draws. */
export function classifyError(error: unknown): Load<never> {
  if (error instanceof ApiError) {
    if (error.status === 403) {
      return {
        status: "denied",
        reason:
          error.details?.reason === "minor" ? "minor" : "designer_required",
      };
    }
    if (error.status === 404) return { status: "denied", reason: "not_found" };
    return { status: "error", offline: false };
  }
  return { status: "error", offline: true };
}

export function useLoad<T>(load: () => Promise<T>, key = "") {
  const [attempt, setAttempt] = useState(0);
  const token = `${key}#${attempt}`;
  const [result, setResult] = useState<{
    token: string;
    state: Load<T>;
  } | null>(null);
  const loadRef = useRef(load);
  useEffect(() => {
    loadRef.current = load;
  });
  useEffect(() => {
    let alive = true;
    loadRef.current().then(
      (data) => alive && setResult({ token, state: { status: "ready", data } }),
      (error: unknown) =>
        alive && setResult({ token, state: classifyError(error) }),
    );
    return () => {
      alive = false;
    };
  }, [token]);

  const state: Load<T> =
    result && result.token === token ? result.state : { status: "loading" };

  /** Changes a ready value in place (an optimistic edit, a polled reread). */
  const update = useCallback(
    (change: (data: T) => T) =>
      setResult((prev) =>
        prev && prev.token === token && prev.state.status === "ready"
          ? { token, state: { status: "ready", data: change(prev.state.data) } }
          : prev,
      ),
    [token],
  );
  const reload = useCallback(() => setAttempt((n) => n + 1), []);
  return { state, update, reload };
}
