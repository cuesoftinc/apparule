"use client";

// The designer's garment sketches: listed, and read again every 4 s while one
// is still being made into 3D.
import { useEffect, useState } from "react";
import type { GarmentSketch } from "@/models";
import { tryOnRepo } from "@/models/repositories/try-on-repo";

export const SKETCH_POLL_MS = 4_000;

export const isMaking = (s: Pick<GarmentSketch, "status">) =>
  s.status === "queued" || s.status === "processing";

export type SketchesState =
  | { status: "loading" }
  | { status: "ready"; sketches: GarmentSketch[] }
  | { status: "error" };

export function useSketches(enabled: boolean) {
  const [attempt, setAttempt] = useState(0);
  const [answer, setAnswer] = useState<{
    attempt: number;
    state: SketchesState;
  } | null>(null);
  const state: SketchesState =
    answer?.attempt === attempt ? answer.state : { status: "loading" };
  const making =
    state.status === "ready" && state.sketches.some((s) => isMaking(s));

  useEffect(() => {
    if (!enabled) return;
    let live = true;
    let timer: ReturnType<typeof setTimeout> | null = null;
    const read = () =>
      tryOnRepo.sketches().then(
        (page) => {
          if (!live) return;
          setAnswer({
            attempt,
            state: { status: "ready", sketches: page.items },
          });
          if (page.items.some((s) => isMaking(s))) {
            timer = setTimeout(() => void read(), SKETCH_POLL_MS);
          }
        },
        () => {
          if (live) setAnswer({ attempt, state: { status: "error" } });
        },
      );
    void read();
    return () => {
      live = false;
      if (timer) clearTimeout(timer);
    };
  }, [enabled, attempt]);

  return { state, making, reload: () => setAttempt((n) => n + 1) };
}
