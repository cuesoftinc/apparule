"use client";

// Discover "Reels" scope: the ranked Reels, matched to the search words in
// the browser, as the phone app does. Reads only while the scope is open.
import { useCallback, useEffect, useState } from "react";
import type { Reel } from "@/models";
import { reelsRepo } from "@/models/repositories/reels-repo";
import { reelMatches } from "@/lib/discover-scopes";

const PAGE = 48;

export function useDiscoverReels(query: string, enabled: boolean) {
  const [all, setAll] = useState<Reel[] | null>(null);
  const [error, setError] = useState(false);
  const [attempt, setAttempt] = useState(0);

  useEffect(() => {
    if (!enabled) return;
    let cancelled = false;
    reelsRepo.list("reels", null, PAGE).then(
      (page) => {
        if (cancelled) return;
        setError(false);
        setAll(page.items);
      },
      () => {
        if (!cancelled) setError(true);
      },
    );
    return () => {
      cancelled = true;
    };
  }, [enabled, attempt]);

  const retry = useCallback(() => {
    setError(false);
    setAll(null);
    setAttempt((n) => n + 1);
  }, []);

  return {
    reels: (all ?? []).filter((r) => reelMatches(r, query)),
    loading: enabled && all === null && !error,
    error,
    retry,
  };
}
