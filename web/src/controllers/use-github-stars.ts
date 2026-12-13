"use client";

// GitHub star-count controller (pages.md A1/A7b): fetched once client-side
// and shared between the nav badge and the developer badge. The count renders
// at its final value the moment it lands, never counting up (spec C85 §1.5:
// no counters, every number renders final). Failures resolve to null, so the
// badge keeps its neutral "Star" label.
import { useEffect, useState } from "react";
import { githubRepo } from "@/models/repositories/github-repo";

// Module-level cache: one fetch per session, however many components subscribe.
let cached: number | null | undefined;
let inflight: Promise<number | null> | null = null;

/** Test hook: reset the module cache between cases. */
export function resetGithubStarsCache(): void {
  cached = undefined;
  inflight = null;
}

/** Displayed star count (null until fetched, or on failure). */
export function useGithubStars(): number | null {
  const [display, setDisplay] = useState<number | null>(
    typeof cached === "number" ? cached : null,
  );

  useEffect(() => {
    // setDisplay only runs in the promise callback; a warm cache resolves at once
    const source =
      cached !== undefined
        ? Promise.resolve(cached)
        : (inflight ??= githubRepo.stars());
    let cancelled = false;
    void source.then((value) => {
      cached = value;
      if (!cancelled) setDisplay(value);
    });
    return () => {
      cancelled = true;
    };
  }, []);

  return display;
}
